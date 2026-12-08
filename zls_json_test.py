# File: zls-json-test.py
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10
"""Emit LSP-framed JSON-RPC initialize and initialized messages to stdout."""

import json
import sys

# 1. Initialize request
init_payload = json.dumps({
    "jsonrpc": "2.0",
    "id": 1,
    "method": "initialize",
    "params": {"processId": None, "rootUri": None, "capabilities": {}}
})

# 2. Initialized notification (clients send this right after receiving response)
initialized_payload = json.dumps({
    "jsonrpc": "2.0",
    "method": "initialized",
    "params": {}
})

messages = [init_payload, initialized_payload]

for msg in messages:
    payload_bytes = msg.encode("utf-8")
    header = f"Content-Length: {len(payload_bytes)}\r\n\r\n".encode()
    sys.stdout.buffer.write(header + payload_bytes)
    sys.stdout.buffer.flush()
