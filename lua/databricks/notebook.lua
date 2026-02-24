local M = {}
local molten = require("databricks.molten")
local supported_magics = {
  sql = "sql",
  python = "python",
  scala = "scala",
  r = "r",
}

local function join_lines(lines)
  return table.concat(lines, "\n")
end

local function get_visual_selection()
  local mode = vim.fn.mode()
  if mode ~= "v" and mode ~= "V" then
    return nil
  end

  local start_pos = vim.fn.getpos("'<")
  local end_pos = vim.fn.getpos("'>")
  local start_line = start_pos[2]
  local end_line = end_pos[2]

  if start_line == 0 or end_line == 0 then
    return nil
  end

  if start_line > end_line then
    start_line, end_line = end_line, start_line
  end

  local lines = vim.api.nvim_buf_get_lines(0, start_line - 1, end_line, false)
  if #lines == 0 then
    return nil
  end

  return {
    code = join_lines(lines),
    start_line = start_line,
    end_line = end_line,
    source = "visual",
  }
end

local function get_markdown_fence_cell()
  local bufnr = vim.api.nvim_get_current_buf()
  local line = vim.api.nvim_win_get_cursor(0)[1]
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)

  local start_idx = nil
  for i = line, 1, -1 do
    if lines[i]:match("^```") then
      start_idx = i
      break
    end
  end

  if not start_idx then
    return nil
  end

  local end_idx = nil
  for i = start_idx + 1, #lines do
    if lines[i]:match("^```%s*$") then
      end_idx = i
      break
    end
  end

  if not end_idx then
    return nil
  end

  if line <= start_idx or line >= end_idx then
    return nil
  end

  local cell_lines = vim.list_slice(lines, start_idx + 1, end_idx - 1)
  if #cell_lines == 0 then
    return nil
  end

  return {
    code = join_lines(cell_lines),
    start_line = start_idx + 1,
    end_line = end_idx - 1,
    source = "fenced",
  }
end

local function get_percent_cell()
  local bufnr = vim.api.nvim_get_current_buf()
  local line = vim.api.nvim_win_get_cursor(0)[1]
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local marker_pattern = "^%s*#%s*%%%%"
  local found_marker = false

  local start_line = 1
  for i = line, 1, -1 do
    if lines[i]:match(marker_pattern) then
      start_line = i + 1
      found_marker = true
      break
    end
  end

  local end_line = #lines
  for i = line + 1, #lines do
    if lines[i]:match(marker_pattern) then
      end_line = i - 1
      found_marker = true
      break
    end
  end

  if not found_marker then
    return nil
  end

  if start_line > end_line then
    return nil
  end

  local cell_lines = vim.api.nvim_buf_get_lines(bufnr, start_line - 1, end_line, false)
  if #cell_lines == 0 then
    return nil
  end

  return {
    code = join_lines(cell_lines),
    start_line = start_line,
    end_line = end_line,
    source = "percent",
  }
end

local function get_molten_extmark_cell()
  local range = molten.extract_active_cell_range()
  if not range then
    return nil
  end

  local lines = vim.api.nvim_buf_get_lines(0, range.start_line - 1, range.end_line, false)
  if #lines == 0 then
    return nil
  end

  return {
    code = join_lines(lines),
    start_line = range.start_line,
    end_line = range.end_line,
    source = "molten",
  }
end

local function line_payload()
  local line = vim.api.nvim_win_get_cursor(0)[1]
  return {
    code = vim.api.nvim_get_current_line(),
    start_line = line,
    end_line = line,
    source = "line",
  }
end

function M.current_cell_payload(opts)
  local molten_opts = (opts and opts.molten) or {}

  if type(molten_opts.cell_extractor) == "function" then
    local ok, value = pcall(molten_opts.cell_extractor)
    if ok and type(value) == "table" and type(value.code) == "string" and value.code ~= "" then
      value.source = value.source or "custom"
      return value
    end
    if ok and type(value) == "string" and value ~= "" then
      local line = vim.api.nvim_win_get_cursor(0)[1]
      return {
        code = value,
        start_line = line,
        end_line = line,
        source = "custom",
      }
    end
  end

  local molten_cell = get_molten_extmark_cell()
  if molten_cell then
    return molten_cell
  end

  local visual = get_visual_selection()
  if visual then
    return visual
  end

  local percent = get_percent_cell()
  if percent then
    return percent
  end

  local fenced = get_markdown_fence_cell()
  if fenced then
    return fenced
  end

  return line_payload()
end

function M.current_cell(opts)
  return M.current_cell_payload(opts).code
end

function M.range(start_line, end_line)
  local lines = vim.api.nvim_buf_get_lines(0, start_line - 1, end_line, false)
  return join_lines(lines)
end

function M.range_payload(start_line, end_line)
  return {
    code = M.range(start_line, end_line),
    start_line = start_line,
    end_line = end_line,
    source = "range",
  }
end

local function parse_magic(code, default_language)
  local lines = vim.split(code or "", "\n", { plain = true })
  local first_idx = nil

  for i, line in ipairs(lines) do
    if line:match("%S") then
      first_idx = i
      break
    end
  end

  if not first_idx then
    return {
      ok = true,
      code = "",
      language = default_language,
      magic = nil,
    }
  end

  local first_line = lines[first_idx]
  local cell_magic, cell_rest = first_line:match("^%s*%%%%([%a_][%w_]*)%s*(.*)$")
  local line_magic, line_rest = first_line:match("^%s*%%([%a_][%w_]*)%s*(.*)$")
  local magic = cell_magic or line_magic

  if not magic then
    return {
      ok = true,
      code = code,
      language = default_language,
      magic = nil,
    }
  end

  magic = magic:lower()
  local language = supported_magics[magic]
  if not language then
    return {
      ok = false,
      error = "Unsupported magic '%" .. magic .. "'. Supported magics: %sql, %python, %scala, %r",
    }
  end

  local out = {}
  local head = cell_rest or line_rest
  if head and head ~= "" then
    table.insert(out, head)
  end

  for i = first_idx + 1, #lines do
    table.insert(out, lines[i])
  end

  return {
    ok = true,
    code = join_lines(out),
    language = language,
    magic = magic,
  }
end

function M.prepare_execution(payload, default_language)
  local parsed = parse_magic(payload.code, default_language)
  if not parsed.ok then
    return parsed
  end

  return vim.tbl_extend("force", payload, {
    code = parsed.code,
    language = parsed.language,
    magic = parsed.magic,
  })
end

M._parse_magic = parse_magic

return M
