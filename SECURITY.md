# Security Policy

## Scope
This repository covers Neovim IDE configuration and tooling, including:

- Modular Lua IDE scripts and plugins
- Debug adapter glue and test helpers (such as `tiny_dap_stdio.py`)
- Local `bubblewrap` / `vimspector` integration wrappers

Upstream vulnerabilities in external projects—including Neovim, `vimspector`,
`lldb-dap`, `delve`, `clangd`, `zls`, or distribution packages—belong with
their respective upstream maintainers or bug trackers.

## Reporting a Vulnerability
Report security issues in repository scripts, adapter handling, or wrapper
invocation via GitHub **Private vulnerability reporting** on the
**Security and quality** tab rather than in a public issue.

Include:
- Commit hash or affected file path
- Environment details (OS/version, Neovim/Python/runtime versions, sandbox flags)
- Minimal reproduction steps and expected vs. actual behavior

## Attribution & License
Copyright (c) 2026 reeloc10 <reeloc10@users.noreply.github.com>

SPDX-License-Identifier: Apache-2.0

AI assisted: Gemini
