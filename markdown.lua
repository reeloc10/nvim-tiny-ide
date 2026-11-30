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

local function is_md_file(bufnr)
  local name = vim.api.nvim_buf_get_name(bufnr)
  return name:lower():match("%.md$") ~= nil
end

-- Extract cell text while stripping escape backslashes using markdown_inline AST nodes
local function get_unescaped_cell_text(cell_node, bufnr, line_text)
  local cs_row, cs_col, _, ce_col = cell_node:range()

  local skip_bytes = {}
  local ok_inline, inline_parser = pcall(vim.treesitter.get_parser, bufnr, "markdown_inline")
  if ok_inline and inline_parser then
    local inline_trees = inline_parser:parse({ cs_row, cs_row + 1 })
    local inline_root = inline_trees and inline_trees[1] and inline_trees[1]:root()
    if inline_root then
      local inline_node = inline_root:named_descendant_for_range(cs_row, cs_col, cs_row, ce_col)
      if inline_node then
        local function collect_escapes(node)
          if node:type() == "backslash_escape" then
            local erow, ecol = node:start()
            if erow == cs_row and ecol >= cs_col and ecol < ce_col then
              local char_at_pos = line_text:sub(ecol + 1, ecol + 1)
              if char_at_pos == "\\" then
                skip_bytes[ecol + 1] = true
              else
                vim.notify(
                  string.format("ReelocMarkdown: Expected '\\' at escape position (%d, %d), got '%s'", erow, ecol, char_at_pos),
                  vim.log.levels.WARN
                )
              end
            end
            return
          end
          for child in node:iter_children() do
            collect_escapes(child)
          end
        end
        collect_escapes(inline_node)
      end
    end
  end

  if next(skip_bytes) == nil then
    return vim.trim(line_text:sub(cs_col + 1, ce_col))
  end

  local chars = {}
  for b = cs_col + 1, ce_col do
    if not skip_bytes[b] then
      table.insert(chars, line_text:sub(b, b))
    end
  end
  return vim.trim(table.concat(chars))
end

-- Query capturing full pipe_table structures
local markdown_query_string = [[
  (atx_heading
    heading_content: (inline) @heading
  ) @heading_node

  (fenced_code_block) @fence

  (pipe_table
    (pipe_table_header) @header
    (pipe_table_delimiter_row) @delimiter
    (pipe_table_row)* @row
  ) @table
]]

local function render_extmarks(bufnr)
  vim.api.nvim_buf_clear_namespace(bufnr, ns_id, 0, -1)

  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local diagnostics = {}

  local parser = vim.treesitter.get_parser(bufnr, "markdown")
  local tree = parser and parser:parse()[1]
  local root = tree and tree:root()

  -- 2D structure: map line numbers to specific table row metadata and its isolated table col_widths
  local table_metadata = {}
  local headings = {}

  if root then
    local ok_query, query = pcall(vim.treesitter.query.parse, "markdown", markdown_query_string)
    if ok_query and query then
      -- Pass 1: Handle individual node captures (headings, fences)
      for id, node, _ in query:iter_captures(root, bufnr, 0, -1) do
        local capture_name = query.captures[id]

        -- 1. Track Headings
        if capture_name == "heading_node" then
          local start_row, _, _, _ = node:range()
          headings[start_row + 1] = true

        -- 2. Track Fenced Code Blocks
        elseif capture_name == "fence" then
          local found_delims = 0
          for child in node:iter_children() do
            if child:type() == "fenced_code_block_delimiter" then
              found_delims = found_delims + 1
            end
          end
          if found_delims < 2 then
            local start_row, _, _, _ = node:range()
            table.insert(diagnostics, {
              lnum = start_row,
              col = 0,
              severity = vim.diagnostic.severity.WARN,
              source = "reeloc-md",
              message = "Unclosed fenced code block",
            })
          end
        end
      end

      -- Pass 2: Strict AST validation for tables (discards malformed/header-less tables)
      for _, match in query:iter_matches(root, bufnr, 0, -1) do
        local table_node, header_node, delimiter_node, row_nodes = nil, nil, nil, {}

        for id, nodes in pairs(match) do
          local capture_name = query.captures[id]
          local list = type(nodes) == "table" and nodes or {nodes}
          local target_node = (type(nodes) == "userdata") and nodes or nodes[1]

          if capture_name == "table" then table_node = target_node
          elseif capture_name == "header" then header_node = target_node
          elseif capture_name == "delimiter" then delimiter_node = target_node
          elseif capture_name == "row" then
            for _, r_n in ipairs(list) do
              if type(r_n) == "userdata" then table.insert(row_nodes, r_n) end
            end
          end
        end

        -- Determine table lines and rows from AST ranges
        if table_node and header_node and delimiter_node then
          local h_start, _, _, _ = header_node:range()
          local d_start, _, _, _ = delimiter_node:range()

          -- Strict structural check: Delimiter row MUST appear after header row.
          -- If a table starts with a separator row (d_start < h_start) or lacks a true header, flag it and skip rendering.
          if d_start < h_start then
            table.insert(diagnostics, {
              lnum = h_start,
              col = 0,
              severity = vim.diagnostic.severity.WARN,
              source = "reeloc-md",
              message = "Table starts with a separator row instead of a header",
            })
          else
            -- Valid table structure: assemble rows
            local all_table_rows = { { node = header_node, is_sep = false, is_header = true } }
            table.insert(all_table_rows, { node = delimiter_node, is_sep = true, is_header = false })
            for _, r_node in ipairs(row_nodes) do
              table.insert(all_table_rows, { node = r_node, is_sep = false, is_header = false })
            end

            local expected_cols = nil
            local table_col_widths = {}
            local parsed_rows = {}

            for _, row_info in ipairs(all_table_rows) do
              local r_node = row_info.node
              local start_row, _, end_row, _ = r_node:range()

              for l = start_row, end_row do
                local line_idx = l + 1
                local line_text = lines[line_idx] or ""

                local row_cells = {}
                for child in r_node:iter_children() do
                  if child:type() == "pipe_table_cell" or child:type() == "pipe_table_delimiter_cell" then
                    local cs_row = child:range()
                    if cs_row == l then
                      table.insert(row_cells, get_unescaped_cell_text(child, bufnr, line_text))
                    end
                  end
                end

                if #row_cells > 0 then
                  if row_info.is_header then
                    expected_cols = #row_cells
                  elseif not row_info.is_sep then
                    if expected_cols and #row_cells ~= expected_cols then
                      table.insert(diagnostics, {
                        lnum = l,
                        col = 0,
                        severity = vim.diagnostic.severity.WARN,
                        source = "reeloc-md",
                        message = string.format("Table column count mismatch (expected %d, got %d)", expected_cols, #row_cells),
                      })
                    end
                  end

                  if not row_info.is_sep then
                    for c_i, cell in ipairs(row_cells) do
                      table_col_widths[c_i] = math.max(table_col_widths[c_i] or 0, vim.fn.strdisplaywidth(cell))
                    end
                  end

                  table.insert(parsed_rows, {
                    line_idx = line_idx,
                    cells = row_cells,
                    is_separator = row_info.is_sep,
                  })
                end
              end
            end

            for _, r_p in ipairs(parsed_rows) do
              table_metadata[r_p.line_idx] = {
                cells = r_p.cells,
                is_separator = r_p.is_separator,
                col_widths = table_col_widths,
              }
            end
          end
        end
      end
    end
  end

  vim.diagnostic.set(diag_ns, bufnr, diagnostics)

  -- Render extmarks for headings and valid tables
  for idx, line in ipairs(lines) do
    -- 1. Format headings via AST detection
    if headings[idx] then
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
    end

    -- 2. Render synchronized constant-width table formatting per table scope
    if table_metadata[idx] then
      local row = table_metadata[idx]
      if row.is_separator then
        local sep_cells = {}
        for i, _ in ipairs(row.cells) do
          local target_w = row.col_widths[i] or 3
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
          local target_width = row.col_widths[i] or width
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
  pcall(vim.treesitter.start, bufnr, "markdown")

  if is_md_file(bufnr) then
    vim.b[bufnr].reeloc_md_prev_spelllang = vim.api.nvim_get_option_value("spelllang", { buf = bufnr })
    vim.api.nvim_set_option_value("spelllang", "en", { buf = bufnr })

    local winid = vim.fn.bufwinid(bufnr)
    if winid ~= -1 then
      vim.b[bufnr].reeloc_md_prev_spell = vim.api.nvim_get_option_value("spell", { win = winid })
      vim.api.nvim_set_option_value("spell", true, { win = winid })
    end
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
    if vim.b[bufnr].reeloc_md_prev_spelllang ~= nil then
      vim.api.nvim_set_option_value("spelllang", vim.b[bufnr].reeloc_md_prev_spelllang, { buf = bufnr })
    end

    local winid = vim.fn.bufwinid(bufnr)
    if winid ~= -1 and vim.b[bufnr].reeloc_md_prev_spell ~= nil then
      vim.api.nvim_set_option_value("spell", vim.b[bufnr].reeloc_md_prev_spell, { win = winid })
    end
    vim.b[bufnr].reeloc_md_prev_spell = nil
    vim.b[bufnr].reeloc_md_prev_spelllang = nil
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
