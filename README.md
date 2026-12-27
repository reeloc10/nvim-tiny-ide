# Tiny Debugger, Source Control & LSP Integration

A minimal dependency, modular Neovim setup combining a custom Python debugger using RAM-backed Unix domain sockets (`/dev/shm`) and `sys.settrace`, a pure-Lua Neovim config/plugin debugger (`lua_debugger.lua` / `init_debug.lua`) using `vim.uv` pipes and `debug.sethook`, a streamlined `pylsp` and `ruff` linting configuration, embedded source control tools (`git_plugin.lua`, `git_log.lua`, `git_blame.lua`, `git_stash.lua`), high-performance grep searching (`fastgrep.lua`), and syntax parsing via Tree-sitter.

## Preferred Documentation & Feedback Channel
Live demos, Q&A, and feedback: [twitch.tv/reeloc10](https://www.twitch.tv/reeloc10)

## Environment & Dependencies
Tested on Fedora 45 using system RPM packages from the official repositories:
- `python3-lsp-server-1.14.0-1.fc45.noarch`
- `ruff-0.17.4-1.fc45.x86_64`

### Optional Dependencies
Suggested though not mandatory; some functionality or terminal enhancements may be omitted if missing:
- `ripgrep-15.2.0-1.fc45.x86_64`
- `libtree-sitter-python-0.25.0-4.fc45.x86_64`
- `libtree-sitter-python-devel-0.25.0-4.fc45.x86_64`
- `libtree-sitter-markdown-0.5.4-2.fc45.x86_64`
- `wl-clipboard-2.3.0-2.fc45.x86_64` *(optional: clipboard)*
- `zsh-5.9.2-3.fc45.x86_64` *(optional: shell environment)*
- `zsh-autosuggestions-0.7.1-5.fc45.noarch` *(optional)*
- `zsh-syntax-highlighting-0.8.0-8.fc45.noarch` *(optional)*

## Core Modules & Architecture
- **Python Debugger (`tiny_debugger.lua` / `.py`):** RAM-socket tracing bypassing DAP.
- **Lua Config Debugger (`lua_debugger.lua` / `init_debug.lua`):** Zero-dependency pure-Lua Neovim debugger over `/dev/shm` Unix domain sockets (`vim.uv` + `debug.sethook`), supporting breakpoints (`●` gutter extmarks), call-depth stepping, and expandable table inspection.
- **Source Control (`git_plugin.lua`, `git_log.lua`, `git_blame.lua`, `git_stash.lua`):** Native Git integration, blame, commit history inspector, and interactive 3-window stash browser.
- **Search (`fastgrep.lua`):** Fast Ripgrep-backed text navigation.
- **Syntax (`treesitter.lua`):** Native incremental parsing.
- **LSP & Linting (`pylsp_config.lua`):** Python analysis and formatting.

## Testing

### Development

```bash
nvim -u <cloned folder>/init.lua filename.py
```
### Python Debugger
Run in two separate terminals (in any order):

```bash
nvim -u <cloned folder>/init.lua target.py
```

```bash
python3 <cloned folder>/tiny_debugger.py <nvim pid> target.py
```

### Lua Config Debugger
Run in two separate terminals:

**Debugee:**

> [!WARNING]
> Omitting `NVIM_APPNAME=nvim-dev` may interfere with your production Neovim configuration, state, and plugin data directories.

```bash
env NVIM_APPNAME=nvim-dev nvim -u <cloned folder>/init_debug.lua [filename]
```

**Debugger:**
```bash
nvim -u <cloned folder>/init.lua [code file]
```
Then run `:InitDebugAttach` inside the debugger instance.

## Keybindings & Commands

Default `<leader>` key is `Space`. Every shortcut maps directly to its corresponding Neovim Ex command.

### Python Debugger (`tiny_debugger.lua`)

| Action | Leader Shortcut | Ex Command |
| :--- | :--- | :--- |
| **Toggle breakpoint** *(max 5)* | `<leader>mb` | `:TinyBreakpoint` |
| **Launch target & debug** | *N/A* | `:TinyLaunch [args]` |
| **Continue / Start execution** | `<leader>mc` | `:TinyContinue` |
| **Step over** | `<leader>mn` | `:TinyNext` |
| **Step into** | `<leader>mS` | `:TinyStep` |
| **Inspect call stack** | `<leader>ms` | `:TinyStack` |
| **Toggle variables sidebar** | `<leader>mu` | `:TinyVariables` |
| **Inspect variable** | `<leader>mv` | `:TinyEvalCword` |
| **Evaluate expression** | `<leader>mi` | `:TinyEvalInput` |
| **List breakpoints** | `<leader>ml` | `:TinyListBreakpoints` |
| **Reset breakpoints** | `<leader>mr` | `:TinyResetBreakpoints` |
| **Terminate session** | `<leader>mq` | `:TinyQuit` |
| **Toggle Verbose Mode** | `<leader>mV` | `:TinyVerbose` |

### Lua Config Debugger (`lua_debugger.lua`)

| Action | Leader Shortcut | Ex Command | Description |
| :--- | :--- | :--- | :--- |
| **Attach to debugee socket** | — | `:InitDebugAttach [sock]` | Connect to `/dev/shm/nvim_init_dbg.sock` and sync breakpoints |
| **Toggle breakpoint** | `<leader>bb` | `:InitDebugBreakpoint` | Toggle `●` extmark breakpoint at cursor |
| **Step into** | `<leader>bs` | `:InitDebugStep` | Execute next Lua line (steps into functions) |
| **Step over** | `<leader>bn` | `:InitDebugNext` | Step over function calls at current stack depth |
| **Step out (Up)** | `<leader>bu` | `:InitDebugUp` | Continue until returning to parent stack frame |
| **Continue** | `<leader>bc` | `:InitDebugContinue` | Resume execution until next breakpoint |
| **List breakpoints** | — | `:InitDebugListBreakpoints` | Display active breakpoints |
| **Clear breakpoints** | — | `:InitDebugClearBreakpoints` | Remove all active breakpoints |
| **Toggle functions in sidebar** | — | `:InitDebugToggleFunctions` | Show/hide `<function>` entries in locals sidebar |
| **Toggle globals in sidebar** | — | `:InitDebugToggleGlobals` | Show/hide custom `_G` globals in sidebar |
| **Inspect table / variable** | `<CR>` *(in sidebar)* | — | Expand full `vim.inspect` output for variable under cursor |

### Git Integration & 3-Window Browsers

| Action | Leader Shortcut | Ex Command | Description |
| :--- | :--- | :--- | :--- |
| **Toggle GitSigns** | — | `:GitSignsToggle` | Toggle git hunk change signs in signcolumn |
| **View Git Diff** | — | `:GitSignsDiff` | View current unstaged diff |
| **Inspect Git Hunk** | — | `:GitSignsInspect` | Inspect hunk under cursor |
| **Revert File to HEAD** | — | `:GitResetFile` | Revert working file to HEAD |
| **Commit with Verbose Diff** | — | `:GitCommitVerbose` | Commit changes with split diff preview |
| **Pull Diff from Other Split** | — | `:diffget` | Pull hunk changes from adjacent diff split |
| **Push Diff to Other Split** | — | `:diffput` | Push hunk changes to adjacent diff split |
| **Toggle Git Blame Virtual Text** | `<leader>ga` | `:GitBlameToggle` | Toggle inline git blame annotations |
| **Git Blame Current Line** | `<leader>gb` | `:GitBlameLine` | Show blame details for current line in float |
| **Toggle Git Blame Split** | `<leader>gB` | `:GitBlameSplit` | Toggle left-split full-file blame sidebar |
| **Open Commit History Browser** | — | `:GitHistory` | Open interactive 3-window commit history inspector |
| **Open Interactive Stash Browser**| `<leader>gS` | `:GitStashBrowser` | Open interactive 3-window git stash browser |

#### Commit History Browser Keybindings (`git_log.lua`)

When `:GitHistory` is open on a file:
- **`<CR>`:** Inspect commit diff (parent vs selected revision) in upper side-by-side vimdiff panes.
- **`<Tab>`:** Expand/collapse full multi-line commit message body inline.
- **`q`:** Close history browser session and restore original window layout.

#### Git Stash Browser Keybindings (`git_stash.lua`)

When `:GitStashBrowser` is open on a file:
- **`<CR>`:** Inspect stashed diff (parent vs stashed state) in upper side-by-side vimdiff panes.
- **`<Esc>`:** Dismiss upper diff preview panes and restore the working file buffer above the stash list.
- **`a`:** Apply selected stash and reload buffer from disk (`e!`).
- **`p`:** Pop selected stash (applies, drops from reflog, reloads buffer, and refreshes list).
- **`d`:** Permanently drop selected stash with confirmation prompt.
- **`s`:** Store current file changes into a new stash with a user-editable message prompt and reset working copy to HEAD.
- **`q`:** Close stash browser session and restore original window layout.

### Working with Git Worktrees

For parallel checkouts, long-lived feature branches, and the decision between branches and worktrees, see [WORKTREE.md](WORKTREE.md).

### LSP & Diagnostic Keybindings & Commands

| Action | Leader Shortcut / Motion | Ex Command |
| :--- | :--- | :--- |
| **Go to definition** | `gd` (normal) | — |
| **Manual LSP completion trigger** | `<C-Space>` (insert) | — |
| **Automatic completion (as-you-type & member trigger)** | `.` / typing (insert) | — |
| **Interactive parameter completion & stubs** | `<C-j>` (insert) | — |
| **Show function documentation** | `K` (normal) | — |
| **Show function signature** | `<C-h>` / `<M-s>` (insert) | — |
| **Previous diagnostic** | `[d` | `:ReelocLspPrevDiagnostic` |
| **Next diagnostic** | `]d` | `:ReelocLspNextDiagnostic` |
| **Show / focus line diagnostics** *(passive hover opens non-focusable float after 300ms; invoking jumps into float)* | `<leader>e` (normal) | `:ReelocLspDiagnosticFloat` |
| **Workspace diagnostics to quickfix** | `<leader>qw` | `:ReelocLspWorkspaceDiagnostics` |
| **Symbol references to quickfix** | `gr` | — |
| **LSP Code Action** | `<leader>ca` | `:ReelocLspCodeAction` |
| **Ruff auto-fix & format** | `<leader>f` | `:ReelocLspRuffFix` |
| **Check attached LSP clients** | — | `:ReelocLspStatus` |

### Autopairing

Automatically closes matching brackets and quotes (`()`, `[]`, `{}`, `""`, `''`) in insert mode using native keymaps without external plugins.

| Action | Trigger | Behavior |
| :--- | :--- | :--- |
| **Auto-close pair** | `(`, `[`, `{`, `"`, `'` (insert) | Inserts matching closing character and centers cursor (skips quotes after word characters like `don't`) |
| **Step over closing delimiter** | `)`, `]`, `}`, `"`, `'` (insert) | Moves cursor past existing closing character instead of duplicating it |
| **Delete empty pair** | `<BS>` (insert) | Deletes both opening and closing characters when cursor is inside an empty pair |

### Terminal Split & Navigation

| Action | Leader Shortcut / Motion | Ex Command |
| :--- | :--- | :--- |
| **Open bottom terminal split** | `<leader>ft` | — |
| **Print AST node info** | `<leader>ni` | — |
| **Inspect live AST tree** | `<leader>nt` | `:InspectTree` |
| **Select inner function / class** | `vif` / `vic` | — |
| **Select around function / class** | `vaf` / `vac` | — |
| **Next / Previous function** | `]f` / `[f` | — |
| **Next / Previous class** | `]c` / `[c` | — |

### Markdown Folding & Tree-sitter Verification

Section and code-block folding in Markdown buffers relies on Neovim's built-in Tree-sitter integration and the system `markdown` query (`folds.scm`) provided by the runtime, paired with `libtree-sitter-markdown` (`0.5.4-2.fc45.x86_64`).

| Action | Motion / Command | Behavior |
| :--- | :--- | :--- |
| **Toggle fold under cursor** | `za` | Open/close the heading section or fenced block at cursor |
| **Open one fold level** | `zr` | Reduce `foldlevel` by one (reveal nested sections) |
| **Fold all sections** | `zM` | Set `foldlevel` to `0` and collapse top-level sections |
| **Verify parser & queries** | `:checkhealth vim.treesitter` | Confirm `markdown` parser (`ABI: 15`) and `folds` query resolve cleanly |

> [!NOTE]
> Plausible troubleshooting:
>
> If `za` / `zM` ever stop folding sections after a Neovim upgrade or `bwrap` sysroot change, check `:verbose setlocal foldmethod? foldexpr?` on the Markdown buffer and review `/usr/share/nvim/runtime/queries/markdown/folds.scm` content.

### Fast Grep & Fuzzy File Search (`fastgrep.lua`)

Native workspace search powered by `ripgrep` (`rg`) and Neovim's built-in quickfix and fuzzy `:find` menu—requiring zero third-party fuzzy-finder plugins.

| Action | Leader Shortcut / Motion | Ex Command |
| :--- | :--- | :--- |
| **Search workspace text (ripgrep)** | `<leader>fg` (normal) | `:ReelocFastGrep [pattern]` |
| **Search word under cursor** | `<leader>fw` (normal) | `:ReelocFastGrepWord` |
| **Next / previous quickfix match** | `]q` / `[q` (normal) | `:cnext` / `:cprev` |
| **Fuzzy file finder** | — | `:find <partial><Tab>` |

### Useful Ad-Hoc Diagnostic & Shell Commands

Quick reference snippets for running tests, switching shells, and inspecting mappings on the fly.

| Task | Command |
| :--- | :--- |
| **Open file in horizontal split** | `:split \| find filename.py` |
| **Open file in vertical split** | `:vsplit \| find filename.py` |
| **Toggle file explorer (working directory)** | `:ExplorerToggle` |
| **Toggle file explorer (active buffer directory)** | `:ExplorerToggleBuffer` |
| **Switch active shell to Bash** | `:lua vim.o.shell = '/bin/bash'` |
| **Switch active shell to Zsh** | `:lua vim.o.shell = '/bin/zsh'` |
| **Open terminal running Bash** | `:split \| terminal bash` |
| **Open terminal running Zsh** | `:split \| terminal zsh` |
| **Inspect mapping origin and scope** | `:verbose nmap <Space>e` |
| **View plugin, LSP, and deprecation logs** | `:messages` |
| **Copy logs to clipboard** | `:let @+ = execute('messages')` |
| **List active and hidden buffers (and terminal jobs)** | `:buffers` |
| **Switch between open buffers** | `:buffer <number>` (or `:bnext` / `:bprevious`) |

#### Zsh Configuration and Verification

> Tested on `ptyxis-50.1-6.fc45.x86_64`

##### Ptyxis New Profile Custom Command

> [!IMPORTANT]
> Creating a new profile may introduce configuration redundancy, or allow separate settings for Bash and Zsh shells.
> - Retains full multi-tab support (`+` widget) under the same primary Ptyxis process.

Set **Custom Command** to:

```bash
/usr/bin/zsh --no-rcs
```

> [!NOTE]
> Locating zsh profile uuid

```bash
dconf dump /org/gnome/Ptyxis/
# Expected: custom-command='/usr/bin/zsh --no-rcs'
```

> [!CAUTION]
> Using `wl-copy` may overwrite your existing clipboard contents.

Preload the `source` command into your clipboard (`right-click` + `Paste` once the focused tab opens) and launch a new tab using the non-default Zsh profile (from either Bash or Zsh):

```bash
echo -n "source /path/to/nvim-tiny-ide/zshrc.example" | wl-copy && ptyxis -d /dev/shm/ --tab-with-profile=<zsh profile UUID> --title "<title>"
```

> [!NOTE]
> Clicking `+` in the tab bar opens a tab with the **default** profile; use the `▾` profile dropdown or `--tab-with-profile` to open additional Zsh tabs.

**New window multiple tabs flow example without changing the default profile:**

- Open a new Ptyxis window manually from GNOME Shell; it starts with the default profile (Bash).
- Open a new tab for invocations using the Zsh profile UUID:

```bash
echo -n "source /dev/shm/clones/nvim-tiny-ide/zshrc.example" | wl-copy && ptyxis -d /dev/shm/ --tab-with-profile=<zsh profile UUID> --title "Tabs Invoker"
```

- The new tab assumes focus; paste the initial command and close the initial Bash tab.
- Invoke additional tabs from the invoker tab, pasting `source <zshrc file>` into each tab as it opens:

```zsh
echo -n "source /dev/shm/clones/nvim-tiny-ide/zshrc.example" | wl-copy && for F in "System" "Fedora Setup" "Neovim IDE" "Urllib Inspector" "Package Queries" "Ephemeral Sysroot" ; do echo $F ; ptyxis -d /dev/shm/ --tab-with-profile=<zsh profile UUID> --title "$F" ; done
```

##### Ptyxis Custom Command with No New Profile

> [!IMPORTANT]
> Using the current profile avoids configuration redundancy, however:
> - The spawned shell is still managed by the same primary Ptyxis process (while remaining isolated in its own `ptyxis-spawn-<UUID>.scope` unit).
> - New tabs (`+` widget) are disabled in `--execute` windows.

- From an existing terminal:
```bash
ptyxis --execute "/usr/bin/zsh --no-rcs"
```

##### Invoking `zshrc.example`

- Works with either the single-profile (`--execute`) or dedicated-profile workflow.
- Inside the new Zsh window:

```zsh
source /path/to/nvim-tiny-ide/zshrc.example
```

##### Isolation Review

Run in separate tabs/windows to verify cgroup scope isolation (each session spawns under a distinct `ptyxis-spawn-<UUID>.scope` unit):

- `$$`: current shell process ID

```bash
systemctl --user status $$
```

##### Zsh Initial Config Files Verification

- `-c`: command to execute after startup files are processed
- `-i`: force interactive mode so startup files are evaluated
- `--sourcetrace`: print each startup file as Zsh sources it
- `--no-rcs`: skip user and global startup files (except `/etc/zshenv`) and suppress the `zsh-newuser-install` wizard

```bash
/usr/bin/zsh --no-rcs --sourcetrace -i -c exit
```

### Built-in File Explorer (`netrw`)

Minimal dependency file browsing and management using Neovim's native `netrw` explorer.

| Task | Command |
| :--- | :--- |
| **Open file explorer in current window** | `:Explore` |
| **Open file explorer in vertical split** | `:Vexplore` |
| **Open file explorer in horizontal split** | `:Sexplore` |
| **Navigate up one directory (or open explorer)** | `-` |
| **Create a new file / directory** | `%` / `d` |
| **Rename / delete entry under cursor** | `R` / `D` |
| **Cycle view styles (thin, long, wide, tree)** | `i` |
| **Cycle sort order (name, time, size, ext)** | `s` |
| **Toggle hidden dotfiles / top help banner** | `gh` / `I` |

## License
Licensed under the [Apache License, Version 2.0](LICENSE).
