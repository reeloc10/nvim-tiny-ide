# File: lldb_json_test.py
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10
"""Emit lldb-dap LSP-framed JSON-RPC initialize to stdout."""

import json

msg = json.dumps({
    "seq": 1,
    "type": "request",
    "command": "initialize",
    "arguments": {
        "clientID": "smoke-test",
        "adapterID": "lldb-dap",
        "pathFormat": "path",
        "linesStartAt1": True,
        "columnsStartAt1": True,
    },
})
print(f"Content-Length: {len(msg.encode())}\r\n\r\n{msg}", end="", flush=True)
