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
Attempting to query system repositories (`dnf search zls` or `dnf search zigtool`) returns no matches. Similar to the core Zig compiler, ZLS is unbundled from official Fedora distribution RPMs, necessitating direct source compilation to lock the exact minor version (`0.16.0`), and isolated environment is rocommended.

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
> The patch is licensed under the origin 3rd party MIT license.

Applying build patch to zls source:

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

Create an empty output folder:

```bash
mkdir --verbose /var/tmp/isolation/packages/zls_output
# mkdir: created directory '/var/tmp/isolation/packages/zls_output'
mkdir --verbose /var/tmp/isolation/packages/zls_output
# mkdir: cannot create directory ‘/var/tmp/isolation/packages/zls_output’: File exists
```

Review Files:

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
  nvim -i /tmp/nvim.shada -u /nvim-tiny-ide/init.ini <mounted filename>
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
  --bind /var/tmp/isolation/packages/zls_output /zls_output \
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

Basic zls run:

```bash
python3 /dev/shm/clones/nvim-tiny-ide/zls-json-test.py | bwrap \
  --unshare-all \
  --dev /dev \
  --proc /proc \
  --bind /var/tmp/isolation/tmp /tmp \
  --tmpfs /cache \
  --bind /var/tmp/isolation/zls_cache_output /zls_cache_output \
  --ro-bind /var/tmp/isolation/sysroot /sysroot \
  --ro-bind /var/tmp/isolation/packages/zls_output /zls_output \
  --ro-bind /var/tmp/isolation/zls_src /zls_src \
  --ro-bind /usr/lib64 /usr/lib64 \
  --ro-bind /lib64 /lib64 \
  --clearenv \
  --setenv PATH /sysroot/usr/bin \
  --setenv LD_LIBRARY_PATH /sysroot/usr/lib64:/sysroot/usr/lib64/llvm21/lib64 \
  --setenv HOME /cache \
  --setenv XDG_CACHE_HOME /cache \
  /zls_output/bin/zls --log-file /zls_cache_output/zls.log

Content-Length: 127

{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Starting ZLS      0.16.0 @ '/zls_output/bin/zls'"}}Content-Length: 129
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Log File:         /zls_cache_output/zls.log (info)"}}Content-Length: 105
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":5,"message":"Offset Encoding:  'utf-16'"}}Content-Length: 1649
{"jsonrpc":"2.0","id":1,"result":{"capabilities":{"positionEncoding":"utf-16","textDocumentSync":{"openClose":true,"change":2,"willSaveWaitUntil":true,"save":true},"completionProvider":{"triggerCharacters":[".",":","@","]","\"","/"],"resolveProvider":false,"completionItem":{"labelDetailsSupport":true}},"hoverProvider":true,"signatureHelpProvider":{"triggerCharacters":["("],"retriggerCharacters":[","]},"declarationProvider":true,"definitionProvider":true,"typeDefinitionProvider":true,"implementationProvider":false,"referencesProvider":true,"documentHighlightProvider":true,"documentSymbolProvider":true,"codeActionProvider":{"codeActionKinds":["quickfix","refactor","source","source.organizeImports","source.fixAll"]},"colorProvider":false,"workspaceSymbolProvider":true,"documentFormattingProvider":true,"documentRangeFormattingProvider":false,"renameProvider":{"prepareProvider":true},"foldingRangeProvider":true,"selectionRangeProvider":true,"semanticTokensProvider":{"legend":{"tokenTypes":["namespace","type","class","enum","interface","struct","typeParameter","parameter","variable","property","enumMember","event","function","method","macro","keyword","modifier","comment","string","escapeSequence","number","regexp","operator","decorator","errorTag","builtin","label","keywordLiteral"],"tokenModifiers":["declaration","definition","readonly","static","deprecated","abstract","async","modification","documentation","defaultLibrary","generic","mutable","_"]},"range":true,"full":true},"inlayHintProvider":true,"workspace":{"workspaceFolders":{"supported":true,"changeNotifications":true}}},"serverInfo":{"name":"zls","version":"0.16.0"}}}Content-Length: 141
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'builtin_path' to \"/cache/zls/builtin.zig\""}}Content-Length: 139
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'zig_lib_path' to \"/sysroot/usr/lib/zig\""}}Content-Length: 139
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'zig_exe_path' to \"/sysroot/usr/bin/zig\""}}Content-Length: 197
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'build_runner_path' to \"/cache/zls/build_runner/0536d83f23cda18cf0a02d9cd4e6dce4/build_runner.zig\""}}Content-Length: 134
{"jsonrpc":"2.0","method":"window/logMessage","params":{"type":3,"message":"Set config option 'global_cache_path' to \"/cache/zls\""}}error (default): EndOfStream
```
Details:
- `zig_lib_path` successfully pointed to `/sysroot/usr/lib/zig` inside the read-only sysroot mount.
- `zig_exe_path` located `/sysroot/usr/bin/zig`.
- `Cache` paths (global_cache_path and build_runner_path) initialized inside the isolated `/cache` tmpfs without touching host storage or triggering permission errors.
- `JSON-RPC` capabilities were returned cleanly before the stream reached EndOfStream.
- Zls version is `0.16.0`

## 4. Neovim LSP Configuration (`nvim-tiny-ide`)

> [!WARNING]
> TBD, untested yet

Attach `zls` natively via Neovim's built-in LSP client without external plugin managers:

```lua
vim.api.nvim_create_autocmd('FileType', {
    pattern = 'zig',
    callback = function()
        vim.lsp.start({
            name = 'zls',
            cmd = { 'zls' },
            root_dir = vim.fs.dirname(vim.fs.find({ 'build.zig', '.git' }, { upward = true })[1]),
        })
    end,
})
```
