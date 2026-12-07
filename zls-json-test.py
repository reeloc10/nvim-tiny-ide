# File: zls-json-text.py
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10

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
    framed = f"Content-Length: {len(msg)}\r\n\r\n{msg}"
    sys.stdout.buffer.write(framed.encode("utf-8"))
    sys.stdout.buffer.flush()
