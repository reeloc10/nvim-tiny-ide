# tiny_debugger - Tasks & TODO

## Bugfixes

## Active / In Progress

## Backlog / Planned
- [ ] Clangd C files support (additional language use case)
- [ ] Tree-sitter section folding (`za` / `zM`) for Markdown files

## Completed
- [x] Evaluating lighter Granite 4.2 official download and local use on CPU-powered Fedora 45
  * **Dependencies:** `llama.cpp` compilation
> `clang` requires `gcc`'s `libstdc++-devel` and `gcc-c++` on Fedora 45.
- [x] Timer python demo in tests
- [x] git worktree documentation, excluded from the IDE
- [x] Shift may cause GitCommitVerbose editor quirk
- [x] Status bar Normal mode quirk in first insert
- [x] Fix `vim.api` completion and omnifunc desync in Lua modules
- [x] Refactor common diff browser session helpers to reduce redundancy
- [x] Tree-sitter markdown support for md files
- [x] Native pure-lua minimal debugger hook integration
- [x] Global history mode toggle (`t`) with star (`★`) target highlighting
- [x] Dedicated left-side files navigator buffer
- [x] Add basic markdown viewer
- [x] Optimize tree-sitter node queries for faster python parsing

## On Hold

- [ ] Evaluating llama.cpp compilation with Vulkan API
  ```bash
  dnf install clang cmake ninja-build glslc spirv-headers-devel vulkan-loader-devel vulkan-tools --setopt install_weak_deps=0 --downloadonly
  ```
  * **Footprint:** Download ~120 MiB, additional footprint ~460 MiB.
  * Capability of using an isolated sysroot acquired, and using isolated clang ; However, Vulkan has no meaning with no external dGPU
  * Pending additional discrete GPU card.
