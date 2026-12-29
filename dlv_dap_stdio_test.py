# File: dlv_dap_stdio_test.py
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10
"""Emit dlv dap DAP-framed JSON-RPC initialize to stdout."""

import json
import sys

msg = json.dumps({
    "seq": 1,
    "type": "request",
    "command": "initialize",
    "arguments": {
        "clientID": "smoke-test",
        "clientName": "smoke-test",
        "adapterID": "dlv",
        "pathFormat": "path",
        "linesStartAt1": True,
        "columnsStartAt1": True,
    },
})
payload = msg.encode("utf-8")
sys.stdout.write(f"Content-Length: {len(payload)}\r\n\r\n")
sys.stdout.flush()
sys.stdout.buffer.write(payload)
sys.stdout.buffer.flush()
