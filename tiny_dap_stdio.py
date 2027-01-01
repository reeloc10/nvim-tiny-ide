# File: tiny_dap_stdio.py
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10

"""Minimal stdio DAP adapter shim wrapping tiny_debugger.py helpers."""

import io
import json
import os
import queue
import runpy
import sys
import threading

import tiny_debugger


class _DapOutputStream(io.TextIOBase):
    """Forwards target stdout/stderr writes as DAP 'output' events."""

    def __init__(self, adapter, category):
        super().__init__()
        self._adapter = adapter
        self._category = category

    def write(self, s):
        if not s:
            return 0
        text = s if isinstance(s, str) else s.decode("utf-8", errors="replace")
        if self._adapter.running:
            self._adapter.event("output", {
                "category": self._category,
                "output": text,
            })
        return len(text)

    def flush(self):
        pass


class StdioDapAdapter:
    """Speaks Content-Length JSON-RPC DAP frames over stdin/stdout."""

    def __init__(self):
        self.in_buf = sys.stdin.buffer
        self.out_buf = sys.stdout.buffer
        self._orig_stderr = sys.stderr
        self.out_lock = threading.Lock()
        self.seq_lock = threading.Lock()
        self.cmd_queue = queue.Queue()
        self.state_lock = threading.Lock()

        self.seq = 0
        self.breakpoints = {}  # abs_path -> set[int]
        self.function_breakpoints = set()
        self._hit_function_frames = set()  # (id(frame), func_name)
        self.step_mode = "continue"
        self.stop_frame = None
        self.paused = None  # dict(frame, locals, globals, stack, var_refs, next_ref)
        self.initialized_sent = False
        self.running = True
        self._launch_args = {}

    def log(self, msg):
        """Write diagnostic messages to stderr so stdout DAP framing stays clean."""
        print(f"[tiny-dap] {msg}", file=self._orig_stderr, flush=True)

    def _next_seq(self):
        with self.seq_lock:
            self.seq += 1
            return self.seq

    def send(self, msg):
        """Write a single DAP-framed JSON object to stdout."""
        payload = json.dumps(msg).encode("utf-8")
        header = f"Content-Length: {len(payload)}\r\n\r\n".encode("ascii")
        with self.out_lock:
            self.out_buf.write(header + payload)
            self.out_buf.flush()

    def reply(self, req, body=None, success=True, message=None):
        """Send a DAP response correlated to request_seq."""
        resp = {
            "seq": self._next_seq(),
            "type": "response",
            "request_seq": req["seq"],
            "success": success,
            "command": req["command"],
            "body": body or {},
        }
        if message:
            resp["message"] = message
        self.send(resp)

    def event(self, name, body=None):
        """Send a DAP event frame."""
        self.send({
            "seq": self._next_seq(),
            "type": "event",
            "event": name,
            "body": body or {},
        })

    def read_message(self):
        """Read one Content-Length framed DAP message from stdin."""
        content_length = None
        while True:
            line = self.in_buf.readline()
            if not line:
                return None
            if line in (b"\r\n", b"\n"):
                break
            lower = line.decode("ascii", errors="replace").strip().lower()
            if lower.startswith("content-length:"):
                content_length = int(lower.split(":", 1)[1].strip())
        if content_length is None:
            return None
        body = self.in_buf.read(content_length)
        if len(body) < content_length:
            return None
        return json.loads(body.decode("utf-8"))

    def _build_stack(self, frame):
        frames = []
        curr = frame
        idx = 0
        while curr:
            frames.append({
                "id": idx,
                "name": curr.f_code.co_name,
                "source": {"path": os.path.abspath(curr.f_code.co_filename)},
                "line": curr.f_lineno,
                "column": 1,
            })
            curr = curr.f_back
            idx += 1
        return frames

    def _matches_function_bp(self, frame, event):
        name = frame.f_code.co_name
        if name not in self.function_breakpoints:
            return False
        key = (id(frame), name)
        if event == "call" and key not in self._hit_function_frames:
            self._hit_function_frames.add(key)
            return True
        return False

    @staticmethod
    def _is_expandable(val):
        if isinstance(val, (dict, list, tuple, set, frozenset)):
            return True
        obj_dict = getattr(val, "__dict__", None)
        return isinstance(obj_dict, dict) and bool(obj_dict)

    @staticmethod
    def _preview_value(val):
        if isinstance(val, dict):
            return f"dict ({len(val)})"
        if isinstance(val, list):
            return f"list ({len(val)})"
        if isinstance(val, tuple):
            return f"tuple ({len(val)})"
        if isinstance(val, (set, frozenset)):
            return f"{type(val).__name__} ({len(val)})"
        obj_dict = getattr(val, "__dict__", None)
        if isinstance(obj_dict, dict):
            return f"{type(val).__name__} ({len(obj_dict)} attrs)"
        try:
            serialized = tiny_debugger.serialize_value(val)
            return json.dumps(serialized)
        except Exception:
            return repr(val)

    def _register_var_ref(self, paused, val):
        ref = paused["next_ref"]
        paused["next_ref"] += 1
        paused["var_refs"][ref] = val
        return ref

    def _build_variable_entries(self, paused, val):
        entries = []
        if isinstance(val, dict):
            items = [(str(k), v) for k, v in val.items()]
        elif isinstance(val, (list, tuple)):
            items = [(str(i), v) for i, v in enumerate(val)]
        elif isinstance(val, (set, frozenset)):
            items = [(f"[{i}]", v) for i, v in enumerate(sorted(val, key=repr))]
        else:
            obj_dict = getattr(val, "__dict__", None)
            items = list(obj_dict.items()) if isinstance(obj_dict, dict) else []

        for name, child in items:
            expandable = self._is_expandable(child)
            ref = self._register_var_ref(paused, child) if expandable else 0
            entries.append({
                "name": name,
                "value": self._preview_value(child),
                "type": type(child).__name__,
                "variablesReference": ref,
            })
        return entries

    def _resolve_frame(self, paused, frame_id):
        frame = paused.get("frame")
        if frame is None:
            return None
        if not isinstance(frame_id, int) or frame_id < 0:
            return frame
        curr = frame
        idx = 0
        while curr is not None and idx < frame_id:
            curr = curr.f_back
            idx += 1
        return curr

    def _evaluate_expression(self, expr, frame_id):
        expr = (expr or "").strip()
        if not expr:
            return "<empty expression>", 0
        with self.state_lock:
            paused = self.paused
            if not paused:
                return "<not paused>", 0
            frame = self._resolve_frame(paused, frame_id)
            if frame is not None:
                ns_globals = dict(frame.f_globals)
                ns_locals = dict(frame.f_locals)
            else:
                ns_globals = dict(paused.get("globals") or {})
                ns_locals = dict(paused.get("locals") or {})
            try:
                val = eval(expr, ns_globals, ns_locals)
                var_ref = self._register_var_ref(paused, val) if self._is_expandable(val) else 0
                return repr(val), var_ref
            except Exception as exc:
                return f"<error: {type(exc).__name__}: {exc}>", 0

    def _trace(self, frame, event, _arg):
        if not self.running:
            return None
        if event in ("return", "exception"):
            self._hit_function_frames.discard((id(frame), frame.f_code.co_name))
            return self._trace

        if event == "call":
            filename = frame.f_code.co_filename
            if filename.startswith(("<frozen", "<string>", "<builtin>")):
                return None
            abs_path = os.path.abspath(filename)
            if (
                "site-packages" in abs_path
                or "lib/python" in abs_path
                or "/usr/lib" in abs_path
                or "/usr/lib64" in abs_path
                or abs_path == os.path.abspath(__file__)
                or abs_path == os.path.abspath(tiny_debugger.__file__)
            ):
                return None
            if self._matches_function_bp(frame, event):
                reason = "function breakpoint"
                stop = True
            else:
                return self._trace
        elif event == "line":
            abs_path = os.path.abspath(frame.f_code.co_filename)
            lineno = frame.f_lineno
            stop = False
            reason = "breakpoint"
            if self.step_mode == "step":
                stop = True
                reason = "step"
            elif self.step_mode == "next" and self.stop_frame is not None:
                curr = frame
                while curr is not None and curr is not self.stop_frame:
                    curr = curr.f_back
                if curr is None:
                    self.stop_frame = frame
                    stop = True
                    reason = "step"
            if not stop and lineno in self.breakpoints.get(abs_path, ()):
                stop = True
                reason = "breakpoint"
            if not stop:
                return self._trace
        else:
            return self._trace

        local_vars, global_vars = tiny_debugger.TinyDebugger._collect_frame_state(frame)
        stack = self._build_stack(frame)
        with self.state_lock:
            self.paused = {
                "frame": frame,
                "locals": local_vars,
                "globals": global_vars,
                "stack": stack,
                "var_refs": {},
                "next_ref": 10,
            }

        self.event("stopped", {
            "reason": reason,
            "threadId": 1,
            "allThreadsStopped": True,
        })

        while self.running:
            cmd = self.cmd_queue.get()
            if cmd == "continue":
                self.step_mode = "continue"
                self.stop_frame = None
                break
            if cmd == "next":
                self.step_mode = "next"
                self.stop_frame = frame
                break
            if cmd == "stepIn":
                self.step_mode = "step"
                self.stop_frame = None
                break
            if cmd == "disconnect":
                self.running = False
                break

        with self.state_lock:
            self.paused = None

        return self._trace if self.running else None

    def _run_target(self, program, cwd, args):
        target_abs = os.path.abspath(program)
        target_dir = os.path.dirname(target_abs)
        old_cwd = os.getcwd()
        old_argv = sys.argv[:]
        old_trace = sys.gettrace()
        old_stdout, old_stderr = sys.stdout, sys.stderr
        exit_code = 0
        try:
            os.chdir(cwd or target_dir)
            if target_dir not in sys.path:
                sys.path.insert(0, target_dir)
            sys.argv = [target_abs] + list(args)
            sys.stdout = _DapOutputStream(self, "stdout")
            sys.stderr = _DapOutputStream(self, "stderr")
            sys.settrace(self._trace)
            runpy.run_path(target_abs, run_name="__main__")
        except Exception as exc:
            exit_code = 1
            self.log(f"target error: {exc}")
        finally:
            sys.settrace(old_trace)
            sys.stdout = old_stdout
            sys.stderr = old_stderr
            sys.argv = old_argv
            os.chdir(old_cwd)
            self._hit_function_frames.clear()
            if self.running:
                self.event("exited", {"exitCode": exit_code})
                self.event("terminated", {})

    def handle_request(self, req):
        """Dispatch a single DAP request."""
        cmd = req.get("command")
        args = req.get("arguments") or {}

        if cmd == "initialize":
            self.reply(req, {
                "supportsConfigurationDoneRequest": True,
                "supportsFunctionBreakpoints": True,
                "exceptionBreakpointFilters": [],
            })
            if not self.initialized_sent:
                self.event("initialized", {})
                self.initialized_sent = True
        elif cmd == "setBreakpoints":
            src = args.get("source") or {}
            path = os.path.abspath(src.get("path", ""))
            lines = [bp["line"] for bp in (args.get("breakpoints") or []) if "line" in bp]
            self.breakpoints[path] = set(lines)
            verified = [{"verified": True, "line": ln} for ln in lines]
            self.reply(req, {"breakpoints": verified})
        elif cmd == "setFunctionBreakpoints":
            funcs = args.get("functions") or []
            names = [fn["name"] for fn in funcs if isinstance(fn, dict) and fn.get("name")]
            self.function_breakpoints = set(names)
            verified = [{"verified": True} for _ in names]
            self.reply(req, {"breakpoints": verified})
        elif cmd == "setExceptionBreakpoints":
            filters = args.get("filters") or []
            if filters:
                self.reply(
                    req,
                    success=False,
                    message="Exception breakpoints are not supported",
                )
            else:
                self.reply(req, {})
        elif cmd == "launch":
            if not args.get("program"):
                self.reply(req, success=False, message="launch requires a program path")
            else:
                self._launch_args = args
                self.reply(req, {})
        elif cmd == "configurationDone":
            program = self._launch_args.get("program")
            if not program:
                self.log("launch missing program")
                self.reply(req, success=False, message="launch requires a program path")
                return
            self.reply(req, {})
            worker = threading.Thread(
                target=self._run_target,
                args=(program, self._launch_args.get("cwd"), self._launch_args.get("args") or []),
                daemon=True,
            )
            worker.start()
        elif cmd == "threads":
            self.reply(req, {"threads": [{"id": 1, "name": "MainThread"}]})
        elif cmd == "stackTrace":
            with self.state_lock:
                stack = list(self.paused["stack"]) if self.paused else []
            self.reply(req, {"stackFrames": stack, "totalFrames": len(stack)})
        elif cmd == "scopes":
            with self.state_lock:
                paused = self.paused
                frame_id = args.get("frameId")
                frame = self._resolve_frame(paused, frame_id) if paused else None
                if not paused:
                    scopes = []
                elif type(frame_id) is not int or frame_id < 0 or frame is None:
                    self.reply(req, success=False, message="Invalid frameId for scopes request")
                    return
                else:
                    local_vars, global_vars = tiny_debugger.TinyDebugger._collect_frame_state(frame)
                    scopes = [
                        {
                            "name": "Locals",
                            "variablesReference": self._register_var_ref(paused, local_vars),
                            "expensive": False,
                        },
                        {
                            "name": "Globals",
                            "variablesReference": self._register_var_ref(paused, global_vars),
                            "expensive": True,
                        },
                    ]
            self.reply(req, {"scopes": scopes})
        elif cmd == "variables":
            ref = args.get("variablesReference")
            with self.state_lock:
                paused = self.paused
                if not paused:
                    self.reply(req, {"variables": []})
                    return
                if ref in paused["var_refs"]:
                    vars_out = self._build_variable_entries(paused, paused["var_refs"][ref])
                else:
                    vars_out = []
            self.reply(req, {"variables": vars_out})
        elif cmd == "evaluate":
            result_str, var_ref = self._evaluate_expression(
                args.get("expression"),
                args.get("frameId"),
            )
            self.reply(req, {
                "result": result_str,
                "variablesReference": var_ref,
            })
        elif cmd == "continue":
            self.cmd_queue.put("continue")
            self.reply(req, {"allThreadsContinued": True})
        elif cmd == "next":
            self.cmd_queue.put("next")
            self.reply(req, {})
        elif cmd == "stepIn":
            self.cmd_queue.put("stepIn")
            self.reply(req, {})
        elif cmd == "disconnect":
            self.running = False
            self.cmd_queue.put("disconnect")
            self.reply(req, {})
        else:
            self.reply(req, success=False, message=f"Unsupported DAP request: {cmd}")

    def serve(self):
        """Main stdio DAP request loop."""
        while self.running:
            req = self.read_message()
            if req is None:
                break
            if req.get("type") == "request":
                self.handle_request(req)


if __name__ == "__main__":
    StdioDapAdapter().serve()
