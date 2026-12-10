# ZLS (Zig Language Server) Isolated Setup

## Architectural Philosophy: Static vs. Dynamic Tooling

| Paradigm | Core Trade-off | Tooling & Isolation Impact |
| :--- | :--- | :--- |
| **Dynamic Languages (Python)** | **Speed of expression** over deterministic control. Duck typing, dynamic attribute injection, and meta-programming make prototyping fast. | Static analysis, reliable IDE tooling, and clean sysroot sandboxing become an uphill battle due to runtime type resolution and scattered `site-packages`. |
| **Systems Languages (Zig / C)** | **Predictability** over expressiveness. Explicit types, upfront compilation, and rigid syntax structures make code more verbose. | Yields complete determinism and direct compiler-backed static tooling (`zls`, `clangd`). |

---

## 1. Package Availability & Ecosystem Trust

> [!WARNING]
> `https://github.com/zigtools/zls.git` is excluded from Fedora 45 and updates repositories.

### Fedora Packaging Status
Attempting to query system repositories (`dnf search zls` or `dnf search zigtool`) returns no matches. Similar to the core Zig compiler, ZLS is unbundled from official Fedora distribution RPMs, necessitating direct source compilation to lock the exact minor version (`0.16.0`), and an isolated environment is recommended.

### Governance: `ziglang` vs. `zigtools`
While `zigtools` (home of `zls`) collaborates closely with the core team, it is an independent community organization rather than part of the formal Zig Software Foundation (ZSF).

| Feature / Metric | Formal `ziglang` Group (`ziglang` org) | Community Ecosystem (`zigtools` org) |
| :--- | :--- | :--- |
| **Primary Scope** | Core compiler, standard library, and build system. | Developer tooling, language servers (`zls`), and LSP kits. |
| **Governance** | Backed and directed by the Zig Software Foundation (ZSF). | Independent community volunteers and core ecosystem contributors. |
| **Official Status** | The official language implementation. | De facto standard ecosystem tooling, but formally external/supplementary. |
| **Release Cadence** | Tied to official language milestones (e.g., `0.16.0`). | Mirrors minor/patch compiler releases to match internal AST APIs. |
| **Security & Trust Boundary** | Direct control over compiler source and official distribution binaries. | Community-managed; safely audited and compiled **locally** via sandboxed sysroots (`bwrap`). |

## 2. Version Locking & Source Retrieval

ZLS enforces a strict minor-version lock matching the core Zig compiler (`0.16.0`).

```bash
# At /var/tmp/isolation/zls_src (or any preferred folder)
git clone --branch 0.16.0 --depth 1 "https://github.com/zigtools/zls.git"
# Dependencies
git clone --revision b886a2b0d5cee85ecbcc3089b863f7517cc9ff7f --depth 1 "https://github.com/zigtools/lsp-kit.git"
git clone --revision b39fe07e7fdbcf56e43ba2890b9f484f16969f90 --depth 1 "https://github.com/ziglibs/diffz"
git clone --revision d6d03830968cca6b7b9f24fd97ee348346a6905d --depth 1 "https://github.com/ziglibs/known-folders"
```

> [!CAUTION]
> Check license compatibility of the license headers of `zls-remove-tracy.patch` and the upstream MIT-licensed ZLS sources before distributing or applying patches.

Applying build patch to `zls` source:

```bash
cp /dev/shm/clones/nvim-tiny-ide/3rd_party/zls/zls-remove-tracy.patch /var/tmp/isolation/zls_src/zls
bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --tmpfs /tmp \
  --bind /var/tmp/isolation/zls_src/zls /zls_src \
  --ro-bind /dev/shm/clones/nvim-tiny-ide /nvim-tiny-ide \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --ro-bind /usr/bin /usr/bin \
  --ro-bind /usr/share /usr/share \
  --clearenv \
  --setenv PATH /usr/bin \
  --chdir /zls_src \
  git apply zls-remove-tracy.patch
```

## 3. Rootless `bwrap` Compilation

Create an empty output folder (and `/var/tmp/isolation/tmp` if binding `/tmp` for test runs):

```bash
mkdir -p /var/tmp/isolation/output/zls_output /var/tmp/isolation/tmp
```

Review files:

```bash
bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --tmpfs /tmp \
  --ro-bind /var/tmp/isolation/zls_src/zls /zls_src \
  --ro-bind /dev/shm/clones/nvim-tiny-ide /nvim-tiny-ide \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --ro-bind /usr/bin /usr/bin \
  --ro-bind /usr/share /usr/share \
  --clearenv \
  --setenv PATH /usr/bin \
  nvim -i /tmp/nvim.shada -u /nvim-tiny-ide/init.lua <mounted filename>
```

Compile ZLS inside the isolated namespace using the extracted Fedora `zig` compiler and LLVM sysroot libraries, outputting the binary directly into the isolated prefix:

```bash
bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --tmpfs /tmp \
  --tmpfs /cache \
  --ro-bind /var/tmp/isolation/sysroot /sysroot \
  --bind /var/tmp/isolation/output/zls_output /zls_output \
  --ro-bind /var/tmp/isolation/zls_src /zls_src \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --clearenv \
  --setenv PATH /sysroot/usr/bin \
  --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
  --setenv HOME /cache \
  --setenv XDG_CACHE_HOME /cache \
  --chdir /zls_src/zls \
  /sysroot/usr/bin/zig build \
    -Doptimize=ReleaseSafe \
    --prefix /zls_output \
    --cache-dir /cache \
    --global-cache-dir /cache
```

Basic `zls` JSON-RPC check:

```bash
python3 /dev/shm/clones/nvim-tiny-ide/zls_json_test.py | bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --bind /var/tmp/isolation/tmp /tmp \
  --tmpfs /cache \
  --bind /var/tmp/isolation/zls_cache_output /zls_cache_output \
  --ro-bind /var/tmp/isolation/sysroot /sysroot \
  --ro-bind /var/tmp/isolation/output/zls_output /zls_output \
  --ro-bind /var/tmp/isolation/zls_src /zls_src \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --clearenv \
  --setenv PATH /sysroot/usr/bin \
  --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
  --setenv HOME /cache \
  --setenv XDG_CACHE_HOME /cache \
  /zls_output/bin/zls --log-file /zls_cache_output/zls.log
```

Example handshake output summary:

```text
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Starting ZLS      0.16.0 @ '/zls_output/bin/zls'"}}
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Log File:         /zls_cache_output/zls.log (info)"}}
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":5,"message":"Offset Encoding:  'utf-16'"}}
... "serverInfo":{"name":"zls","version":"0.16.0"} ...
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'builtin_path' to \"/cache/zls/builtin.zig\""}}
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'zig_lib_path' to \"/sysroot/usr/lib/zig\""}}
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'zig_exe_path' to \"/sysroot/usr/bin/zig\""}}
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'build_runner_path' to \"/cache/zls/build_runner/0536d83f23cda18cf0a02d9cd4e6dce4/build_runner.zig\""}}
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'global_cache_path' to \"/cache/zls\""}}
error (default): EndOfStream
```

Details:
- `zig_lib_path` points to `/sysroot/usr/lib/zig` inside the read-only sysroot mount.
- `zig_exe_path` points to `/sysroot/usr/bin/zig`.
- Cache paths (`global_cache_path` and `build_runner_path`) initialize inside the isolated `/cache` tmpfs without touching host storage or triggering permission errors.
- `JSON-RPC` capabilities return cleanly before reaching `EndOfStream`.
- `zls` version is `0.16.0`.

## 4. Neovim LSP Configuration (`nvim-tiny-ide`)

Attach `zls` natively via Neovim's built-in LSP client without external plugin managers:

```lua
vim.lsp.config("zls", {
  cmd = { "zls" },
  filetypes = { "zig" },
  root_markers = { "build.zig", ".git" },
})
vim.lsp.enable("zls")
```

> [!NOTE]
> `root_markers` resolves upward from the opened file's directory (`/build`), so `build.zig` or `.git` should exist in `/var/tmp/isolation/playgrounds/zig` alongside `sysroot_main.zig`.

> [!TIP]
> If `.zig` files show no diagnostics, run `:checkhealth vim.lsp` inside a `.zig` buffer to verify `zls` status.
> Diagnostics update on write and may lag or fall out of sync with cursor/word positions during edits in an unsaved buffer.

> [!TIP]
> Inside `nvim`, use `:Vexplore` to open a directory view in a split without replacing your current buffer, `:ls` to list buffers, and `:buffer <n>` to switch buffers (`:q` closes the current window). To keep logs or cache files after `bwrap` exits, `--bind` a host directory for `XDG_STATE_HOME` / `XDG_CACHE_HOME` instead of relying solely on `tmpfs`.

```bash
mkdir -p /var/tmp/isolation/playgrounds/zig
cp -v build.zig sysroot_main.zig /var/tmp/isolation/playgrounds/zig

# Log files live under $HOME/.local/state/nvim/ while running (tmpfs on /cache):
# /cache/.local/state/nvim/lsp.log
# /cache/.local/state/nvim/nvim.log

bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --tmpfs /tmp \
  --tmpfs /cache \
  --ro-bind /var/tmp/isolation/sysroot /sysroot \
  --bind /var/tmp/isolation/playgrounds/zig /build \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --clearenv \
  --setenv PATH /sysroot/usr/bin \
  --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
  --setenv HOME /cache \
  --setenv XDG_CACHE_HOME /cache \
  /sysroot/usr/bin/zig ast-check /build/sysroot_main.zig

bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --tmpfs /tmp \
  --tmpfs /cache \
  --ro-bind /var/tmp/isolation/sysroot /sysroot \
  --bind /var/tmp/isolation/playgrounds/zig /build \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --clearenv \
  --setenv PATH /sysroot/usr/bin \
  --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
  --setenv HOME /cache \
  --setenv XDG_CACHE_HOME /cache \
  /sysroot/usr/bin/zig build-exe -target x86_64-linux-gnu /build/sysroot_main.zig -femit-bin=/build/sysroot_main

bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --tmpfs /tmp \
  --tmpfs /cache \
  --ro-bind /var/tmp/isolation/sysroot /sysroot \
  --ro-bind /var/tmp/isolation/playgrounds/zig /build \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --clearenv \
  --setenv PATH /sysroot/usr/bin \
  --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
  --setenv HOME /cache \
  --setenv XDG_CACHE_HOME /cache \
  /build/sysroot_main

bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --tmpfs /tmp \
  --tmpfs /cache \
  --ro-bind /dev/shm/clones /origin \
  --ro-bind /var/tmp/isolation/sysroot /sysroot \
  --bind /var/tmp/isolation/playgrounds/zig /build \
  --ro-bind /var/tmp/isolation/output/zls_output /zls_output \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --ro-bind /usr/bin /usr/bin \
  --ro-bind /usr/share /usr/share \
  --clearenv \
  --setenv PATH /sysroot/usr/bin:/bin:/usr/bin:/zls_output/bin \
  --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
  --setenv HOME /cache \
  --setenv XDG_CACHE_HOME /cache \
  nvim -u /origin/nvim-tiny-ide/init.lua /build/sysroot_main.zig
```
