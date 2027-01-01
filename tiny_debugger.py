# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10
"""RAM-socket Python debugger backend for Neovim."""

import atexit
import json
import os
import queue
import runpy
import socket
import sys
import threading
import types

# ANSI Color Constants
RESET = "\033[0m"
BOLD = "\033[1m"
RED = "\033[31m"
GREEN = "\033[32m"
YELLOW = "\033[33m"
CYAN = "\033[36m"
GRAY = "\033[90m"

SOCKET_PATH = None
PY_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))


def cleanup_socket():
    """Remove the UNIX domain socket file on exit if it still exists."""
    if SOCKET_PATH and os.path.exists(SOCKET_PATH):
        try:
            os.unlink(SOCKET_PATH)
        except OSError:
            pass


def print_error(msg):
    """Print an error message to standard error in red."""
    print(f"{RED}{msg}{RESET}", file=sys.stderr)


def serialize_value(val, depth=0, visited=None):
    """Safely convert dicts, lists, tuples, and objects into native JSON structures,
    protecting against circular references."""
    if visited is None:
        visited = set()

    if depth > 6:
        return repr(val)

    # Filter out modules, functions, methods, and classes to keep the globals view clean
    if isinstance(val, (types.ModuleType, types.FunctionType, types.MethodType, types.CodeType, type)):
        return None

    # Track object ID to prevent circular reference infinite loops
    val_id = id(val)
    if val_id in visited:
        return "<circular reference>"

    if isinstance(val, (str, int, float, bool, type(None))):
        return val

    visited.add(val_id)
    try:
        if isinstance(val, dict):
            result = {}
            for k, v in val.items():
                serialized = serialize_value(v, depth + 1, visited)
                if serialized is not None:
                    result[str(k)] = serialized
            return result
        if isinstance(val, (list, tuple, set)):
            return [serialize_value(item, depth + 1, visited) for item in val]
        if hasattr(val, "__dict__"):
            obj_dict = {}
            for k, v in val.__dict__.items():
                if not k.startswith("__"):
                    serialized = serialize_value(v, depth + 1, visited)
                    if serialized is not None:
                        obj_dict[str(k)] = serialized
            return obj_dict if obj_dict else repr(val)
        return repr(val)
    finally:
        visited.remove(val_id)


class TinyDebugger:
    """Interactive line/step debugger communicating with Neovim over a UNIX socket."""

    instance = None
    debugger_file = os.path.abspath(__file__)  # Store at class level safely

    def __init__(self, target):
        TinyDebugger.instance = self
        cleanup_socket()

        self.target_file = os.path.abspath(target)
        self.target_dir = os.path.dirname(self.target_file)

        self.server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.server.bind(SOCKET_PATH)
        self.server.listen(1)

        print(f"[Debugger] RAM socket active at {SOCKET_PATH}. Waiting for Neovim...")
        self.conn, _ = self.server.accept()
        print("[Debugger] Neovim connected! Waiting for start command and breakpoints...")

        self.rfile = self.conn.makefile('r')
        self.wfile = self.conn.makefile('w')

        self.command_queue = queue.Queue()
        self.lock = threading.Lock()
        self.verbose = False
        self._last_hit_bp = None

        raw_msg = ""
        while not raw_msg:
            raw_msg = self.rfile.readline().strip()

        config = json.loads(raw_msg)

        # Enforce script dir check immediately on initial handshake
        self.check_script_dir(config.get("nvim_script_dir"))

        self.breakpoints = {}
        for bp in config.get("breakpoints", []):
            self.breakpoints[(os.path.abspath(bp["file"]), bp["line"])] = bp.get("hits", 0)

        self.verbose = config.get("verbose", False)

        self.step_mode = "continue"
        self.stop_frame = None

        self.listener_thread = threading.Thread(target=self._socket_listener, daemon=True)
        self.listener_thread.start()

        print(f"[Debugger] Loaded {len(self.breakpoints)} breakpoint(s). Execution starting...")

    def check_script_dir(self, nvim_script_dir):
        """Ensure Python and Neovim debugger scripts reside in the same directory."""
        norm_py = os.path.realpath(PY_SCRIPT_DIR)
        norm_nvim = os.path.realpath(nvim_script_dir) if nvim_script_dir else ""
        if not norm_nvim or norm_py != norm_nvim:
            msg = (
                f"Fatal Script Location Mismatch! Python tiny_debugger.py is in '{norm_py}' "
                f"but Neovim tiny_debugger.lua is in '{norm_nvim or 'UNKNOWN'}'. Aborting for stability."
            )
            print_error(f"[Debugger Error] {msg}")
            self.send_event({"event": "fatal_error", "message": msg})
            os._exit(1)

    def _socket_listener(self):
        try:
            while True:
                line = self.rfile.readline()
                if not line:
                    break
                cmd_str = line.strip()
                if cmd_str:
                    try:
                        data = json.loads(cmd_str)
                        if isinstance(data, dict):
                            self.verbose = data.get("verbose", self.verbose)
                            self.check_script_dir(data.get("nvim_script_dir"))

                            cmd = data.get("command")
                            if cmd == "quit":
                                print("[Debugger] Termination requested by Neovim. Exiting...")
                                os._exit(0)
                            elif cmd == "reset_breakpoints":
                                with self.lock:
                                    self.breakpoints = {}
                                print("[Debugger] Breakpoints reset.")
                            elif cmd == "continue":
                                new_bps = {}
                                for bp in data.get("breakpoints", []):
                                    key = (os.path.abspath(bp["file"]), bp["line"])
                                    new_bps[key] = bp.get("hits", 0)
                                with self.lock:
                                    self.breakpoints = new_bps
                                self._last_hit_bp = None  # Reset hit guard on continue
                                self.command_queue.put("continue")
                            elif cmd:
                                self.command_queue.put(cmd)
                    except json.JSONDecodeError:
                        self.command_queue.put(cmd_str)
        except (OSError, RuntimeError, ValueError) as e:
            print(f"[Debugger Listener Error]: {e}")

    def send_event(self, data):
        """Serialize and send a JSON event line over the socket."""
        with self.lock:
            self.wfile.write(json.dumps(data) + "\n")
            self.wfile.flush()

    @staticmethod
    def trace_calls(frame, event, _arg):
        """Filter incoming call frames before attaching line tracers."""
        if event == 'call':
            filename = frame.f_code.co_filename

            if filename.startswith(("<frozen", "<string>", "<builtin>")):
                return None

            abs_filename = os.path.abspath(filename)

            # Block standard library, site-packages, and the debugger script itself
            if (
                "site-packages" in abs_filename or
                "lib/python" in abs_filename or
                "/usr/lib" in abs_filename or
                "/usr/lib64" in abs_filename or
                abs_filename == TinyDebugger.debugger_file
            ):
                return None

            self = TinyDebugger.instance
            if self:
                cwd = os.getcwd()
                if not abs_filename.startswith(self.target_dir) and not abs_filename.startswith(cwd):
                    return None

                if self.step_mode == "next" and frame.f_back is self.stop_frame:
                    return None

            return TinyDebugger.trace_lines
        return None

    def _should_stop_at_line(self, frame, bp_key):
        should_stop = False

        if self.step_mode == "continue":
            with self.lock:
                current_bps = dict(self.breakpoints)
            if bp_key in current_bps and self._last_hit_bp != bp_key:
                should_stop = True
                self._last_hit_bp = bp_key
        else:
            self._last_hit_bp = None

        if self.step_mode == "next":
            if frame is self.stop_frame:
                should_stop = True
            elif self.stop_frame:
                in_stack = False
                curr = frame
                while curr:
                    if curr is self.stop_frame:
                        in_stack = True
                        break
                    curr = curr.f_back
                if not in_stack:
                    self.stop_frame = frame
                    should_stop = True
        elif self.step_mode == "step":
            should_stop = True

        return should_stop

    @staticmethod
    def _collect_frame_state(frame):
        local_vars = {}
        for k, v in frame.f_locals.items():
            try:
                local_vars[k] = serialize_value(v)
            except (TypeError, ValueError, RecursionError):
                local_vars[k] = "<unserializable>"

        global_vars = {}
        for k, v in frame.f_globals.items():
            if not k.startswith("__"):
                try:
                    serialized = serialize_value(v)
                    if serialized is not None:
                        global_vars[k] = serialized
                except (TypeError, ValueError, RecursionError):
                    pass

        return local_vars, global_vars

    def _handle_paused_commands(self, frame):
        safe_builtins = {
            'abs': abs, 'len': len, 'range': range, 'str': str,
            'int': int, 'float': float, 'list': list, 'dict': dict,
            'set': set, 'tuple': tuple, 'bool': bool, 'round': round,
        }
        while True:
            try:
                cmd = self.command_queue.get(timeout=0.5)
            except queue.Empty:
                if not self.conn:
                    break
                continue

            if cmd.startswith("eval:"):
                expr = cmd[5:]
                try:
                    # pylint: disable=eval-used
                    val = eval(
                        expr,
                        {"__builtins__": safe_builtins},
                        {**frame.f_globals, **frame.f_locals},
                    )
                    res = str(val)
                except (
                    SyntaxError,
                    NameError,
                    TypeError,
                    ValueError,
                    ZeroDivisionError,
                    KeyError,
                    AttributeError,
                ) as e:
                    res = f"Error: {e!s}"
                self.send_event({"event": "eval_result", "expr": expr, "result": res})
            elif cmd == "stack":
                stack_frames = []
                curr = frame
                while curr:
                    stack_frames.append({
                        "file": os.path.abspath(curr.f_code.co_filename),
                        "name": curr.f_code.co_name,
                        "line": curr.f_lineno,
                    })
                    curr = curr.f_back
                self.send_event({"event": "stack_result", "stack": stack_frames})
            elif cmd == 'continue':
                self.step_mode = 'continue'
                break
            elif cmd == 'next':
                self.step_mode = 'next'
                self.stop_frame = frame
                break
            elif cmd == 'step':
                self.step_mode = 'step'
                break

    @staticmethod
    def trace_lines(frame, event, _arg):
        """Trace line execution, evaluate breakpoints/stepping, and handle paused commands."""
        if event == 'line':
            filename = os.path.abspath(frame.f_code.co_filename)
            lineno = frame.f_lineno

            self = TinyDebugger.instance
            if not self:
                return TinyDebugger.trace_lines

            if self.verbose:
                print(f"[Trace] Visiting {filename}:{lineno}")
                self.send_event({"event": "trace", "file": filename, "line": lineno})

            bp_key = (filename, lineno)
            if self._should_stop_at_line(frame, bp_key):
                with self.lock:
                    if bp_key in self.breakpoints:
                        self.breakpoints[bp_key] += 1
                        current_hits = self.breakpoints[bp_key]
                    else:
                        current_hits = 1

                self.step_mode = "paused"
                local_vars, global_vars = TinyDebugger._collect_frame_state(frame)

                self.send_event({
                    "event": "stopped",
                    "file": filename,
                    "line": lineno,
                    "hits": current_hits,
                    "locals": local_vars,
                    "globals": global_vars,
                })
                self._handle_paused_commands(frame)

        return TinyDebugger.trace_lines


def attach(target):
    """Instantiate TinyDebugger and attach it to sys.settrace."""
    TinyDebugger(target)
    sys.settrace(TinyDebugger.trace_calls)


def main(argv=None):
    """Run the command-line debugger without side effects when imported."""
    global SOCKET_PATH

    args = sys.argv if argv is None else argv
    if len(args) < 3:
        print("Usage: python3 tiny_debugger.py <nvim_pid> <target_script.py>")
        return 1

    nvim_pid = args[1]
    target_file = args[2]
    SOCKET_PATH = f"/dev/shm/tiny_debugger_{nvim_pid}.sock"

    if not os.path.exists(target_file):
        print_error(f"Error: Target file '{target_file}' not found.")
        return 1

    atexit.register(cleanup_socket)
    sys.argv = args[2:]
    sys.path.insert(0, os.path.dirname(os.path.abspath(target_file)))

    attach(target_file)
    try:
        runpy.run_path(target_file, run_name="__main__")
    except (OSError, RuntimeError, ValueError, TypeError, KeyError, AttributeError) as e:
        print_error(f"[Debugger] Target error: {e}")

    return 0


if __name__ == "__main__":
    sys.exit(main())
