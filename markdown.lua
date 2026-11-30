-- SPDX-License-Identifier: Apache-2.0
-- Copyright 2026 reeloc10

local M = {}
local ns_id = vim.api.nvim_create_namespace("reeloc_markdown")
local diag_ns = vim.api.nvim_create_namespace("reeloc_markdown_diag")

-- Fedora 45 system shared object paths for Tree-sitter parsers
local SYSTEM_MARKDOWN_PARSER = "/usr/lib64/libtree-sitter-markdown.so.15"
local SYSTEM_MARKDOWN_INLINE_PARSER = "/usr/lib64/libtree-sitter-markdown-inline.so.15"

local function load_treesitter_parsers()
  local ok_block, err_block = pcall(vim.treesitter.language.add, "markdown", { path = SYSTEM_MARKDOWN_PARSER })
  local ok_inline, err_inline = pcall(vim.treesitter.language.add, "markdown_inline", { path = SYSTEM_MARKDOWN_INLINE_PARSER })

  if not ok_block or not ok_inline then
    local details = tostring(err_block or "") .. " " .. tostring(err_inline or "")
    vim.notify("ReelocMarkdown: Failed to load Tree-sitter parsers: " .. vim.trim(details), vim.log.levels.DEBUG)
  end
end

-- Helper to split a markdown table row by '|'
local function split_row(line)
  local cells = {}
  local inner = line:gsub("^%s*|%s*", ""):gsub("%s*|%s*$", "")
  for cell in (inner .. "|"):gmatch("(.-)%s*|%s*") do
    table.insert(cells, vim.trim(cell))
  end
  return cells
end

local function is_md_file(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  return name:lower():match("%.md$") ~= nil
end

local function render_extmarks(bufnr)
  vim.api.nvim_buf_clear_namespace(bufnr, ns_id, 0, -1)

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local diagnostics = {}

  -- First pass: Calculate exact max column widths for tables and collect syntax diagnostics
  local col_widths = {}
  local table_rows = {}
  local expected_cols = nil
  local table_start_idx = nil

  local open_fence_line = nil
  local open_fence_char = nil

  for idx, line in ipairs(lines) do
    -- Track fenced code blocks (``` or ~~~)
    local fence = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
    if fence then
      local char = fence:sub(1, 1)
      if not open_fence_line then
        open_fence_line = idx
        open_fence_char = char
      elseif char == open_fence_char then
        open_fence_line = nil
        open_fence_char = nil
      end
    end

    if not open_fence_line and line:match("^%s*|.*|%s*$") then
      local cells = split_row(line)
      local is_separator = true
      for _, cell in ipairs(cells) do
        if not cell:match("^:?[-:]+$") then
          is_separator = false
          break
        end
      end

      if not table_start_idx then
        table_start_idx = idx
        expected_cols = #cells
        if is_separator then
          table.insert(diagnostics, {
            lnum = idx - 1,
            col = 0,
            severity = vim.diagnostic.severity.WARN,
            source = "reeloc-md",
            message = "Table starts with a separator row instead of a header",
          })
        end
      else
        if idx == table_start_idx + 1 and not is_separator then
          table.insert(diagnostics, {
            lnum = idx - 1,
            col = 0,
            severity = vim.diagnostic.severity.WARN,
            source = "reeloc-md",
            message = "Missing table header separator row (| --- |)",
          })
        end
        if expected_cols and #cells ~= expected_cols then
          table.insert(diagnostics, {
            lnum = idx - 1,
            col = 0,
            severity = vim.diagnostic.severity.WARN,
            source = "reeloc-md",
            message = string.format("Table column count mismatch (expected %d, got %d)", expected_cols, #cells),
          })
        end
      end

      table_rows[idx] = { cells = cells, is_separator = is_separator }

      if not is_separator then
        for i, cell in ipairs(cells) do
          col_widths[i] = math.max(col_widths[i] or 0, vim.fn.strdisplaywidth(cell))
        end
      end
    else
      table_start_idx = nil
      expected_cols = nil
    end
  end

  if open_fence_line then
    table.insert(diagnostics, {
      lnum = open_fence_line - 1,
      col = 0,
      severity = vim.diagnostic.severity.WARN,
      source = "reeloc-md",
      message = "Unclosed fenced code block",
    })
  end

  vim.diagnostic.set(diag_ns, bufnr, diagnostics)

  -- Second pass: Render clean headers and fully aligned tables
  for idx, line in ipairs(lines) do
    -- 1. Format headings: Dynamically pad title
    local hashes, heading_text = line:match("^(#+)%s+(.*)$")
    if hashes and heading_text then
      local padded_title = heading_text .. string.rep(" ", math.max(0, #hashes + 1))

      vim.api.nvim_buf_set_extmark(bufnr, ns_id, idx - 1, 0, {
        end_col = #line,
        virt_text = { { padded_title, "Title" } },
        virt_text_pos = "overlay",
        hl_mode = "replace",
        priority = 200,
      })
    end

    -- 2. Render synchronized constant-width table formatting
    if table_rows[idx] then
      local row = table_rows[idx]
      if row.is_separator then
        local sep_cells = {}
        for i, _ in ipairs(row.cells) do
          local target_w = col_widths[i] or 3
          local hyphens = string.rep("-", math.max(target_w, 3))
          table.insert(sep_cells, " " .. hyphens .. " ")
        end
        local formatted_sep = "│" .. table.concat(sep_cells, "│") .. "│"
        vim.api.nvim_buf_set_extmark(bufnr, ns_id, idx - 1, 0, {
          end_col = #line,
          virt_text = { { formatted_sep, "Comment" } },
          virt_text_pos = "overlay",
          hl_mode = "replace",
        })
      else
        local formatted_cells = {}
        for i, cell in ipairs(row.cells) do
          local width = vim.fn.strdisplaywidth(cell)
          local target_width = col_widths[i] or width
          local padding = string.rep(" ", target_width - width)
          table.insert(formatted_cells, " " .. cell .. padding .. " ")
        end
        local formatted_line = "│" .. table.concat(formatted_cells, "│") .. "│"
        vim.api.nvim_buf_set_extmark(bufnr, ns_id, idx - 1, 0, {
          end_col = #line,
          virt_text = { { formatted_line, "Normal" } },
          virt_text_pos = "overlay",
          hl_mode = "replace",
        })
      end
    end
  end
end

local function enable(bufnr)
  -- Start native Neovim Tree-sitter highlighting without custom concealing
  pcall(vim.treesitter.start, bufnr, "markdown")

  -- Enable English-only spell checking for .md files.
  -- Note: Neovim may prompt to download en.utf-8.spl if the local speller file is missing.
  if is_md_file(bufnr) then
    vim.opt_local.spelllang = "en"
    vim.opt_local.spell = true
  end

  render_extmarks(bufnr)

  local refresh_group = vim.api.nvim_create_augroup("ReelocMarkdownRefresh_" .. bufnr, { clear = true })
  vim.api.nvim_create_autocmd({ "TextChanged", "InsertLeave" }, {
    group = refresh_group,
    buffer = bufnr,
    callback = function()
      if vim.b[bufnr].reeloc_md_enabled then
        render_extmarks(bufnr)
      end
    end,
  })

  vim.b[bufnr].reeloc_md_enabled = true
end

local function disable(bufnr)
  vim.api.nvim_clear_autocmds({ group = "ReelocMarkdownRefresh_" .. bufnr })
  vim.api.nvim_buf_clear_namespace(bufnr, ns_id, 0, -1)
  vim.diagnostic.reset(diag_ns, bufnr)
  if is_md_file(bufnr) then
    vim.opt_local.spell = false
  end
  vim.b[bufnr].reeloc_md_enabled = false
end

function M.toggle()
  local bufnr = vim.api.nvim_get_current_buf()
  if vim.bo[bufnr].filetype ~= "markdown" then
    vim.notify("ReelocMarkdown: Not a markdown buffer", vim.log.levels.WARN)
    return
  end

  if vim.b[bufnr].reeloc_md_enabled then
    disable(bufnr)
    vim.notify("ReelocMarkdown: Off", vim.log.levels.INFO)
  else
    enable(bufnr)
    vim.notify("ReelocMarkdown: On", vim.log.levels.INFO)
  end
end

function M.setup(opts)
  opts = vim.tbl_deep_extend("force", { auto_enable = true }, opts or {})

  load_treesitter_parsers()

  vim.api.nvim_create_user_command("ReelocMarkdown", function()
    M.toggle()
  end, { desc = "Toggle clean markdown headers, diagnostics, and table formatting" })

  vim.api.nvim_create_augroup("ReelocMarkdown", { clear = true })
  vim.api.nvim_create_autocmd("FileType", {
    group = "ReelocMarkdown",
    pattern = "markdown",
    callback = function(args)
      if opts.auto_enable and not vim.b[args.buf].reeloc_md_enabled then
        enable(args.buf)
      end
    end,
  })
end

return M
