# File: slang_server_json_test.py
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10
"""Emit LSP-framed JSON-RPC initialize, initialized, shutdown, and exit messages."""

import json
import sys

messages = [
    json.dumps({
        "jsonrpc": "2.0",
        "id": 1,
        "method": "initialize",
        "params": {"processId": None, "rootUri": None, "capabilities": {}},
    }),
    json.dumps({
        "jsonrpc": "2.0",
        "method": "initialized",
        "params": {},
    }),
    json.dumps({
        "jsonrpc": "2.0",
        "id": 2,
        "method": "shutdown",
        "params": None,
    }),
    json.dumps({
        "jsonrpc": "2.0",
        "method": "exit",
    }),
]

for msg in messages:
    payload_bytes = msg.encode("utf-8")
    header = f"Content-Length: {len(payload_bytes)}\r\n\r\n".encode("ascii")
    sys.stdout.buffer.write(header + payload_bytes)
    sys.stdout.buffer.flush()
