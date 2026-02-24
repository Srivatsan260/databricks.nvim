local M = {}

local function get_molten_ns()
  local namespaces = vim.api.nvim_get_namespaces()
  for name, id in pairs(namespaces) do
    if name == "molten" or name:match("^molten") then
      return id
    end
  end
  return nil
end

local function range_from_molten_extmarks()
  local ns = get_molten_ns()
  if not ns then
    return nil
  end

  local bufnr = vim.api.nvim_get_current_buf()
  local cursor_row = vim.api.nvim_win_get_cursor(0)[1] - 1
  local marks = vim.api.nvim_buf_get_extmarks(bufnr, ns, { 0, 0 }, { -1, -1 }, { details = true })
  local best = nil

  for _, mark in ipairs(marks) do
    local row = mark[2]
    local details = mark[4] or {}
    local end_row = details.end_row
    if row and end_row and row <= cursor_row and cursor_row <= end_row then
      local span = end_row - row
      if not best or span < best.span then
        best = {
          start_line = row + 1,
          end_line = end_row + 1,
          span = span,
        }
      end
    end
  end

  return best
end

function M.extract_active_cell_range()
  local ok, range = pcall(range_from_molten_extmarks)
  if ok then
    return range
  end
  return nil
end

function M.define_cell(start_line, end_line)
  if vim.fn.exists("*MoltenDefineCell") == 0 then
    return false
  end

  local ok = pcall(vim.fn.MoltenDefineCell, start_line, end_line)
  return ok
end

return M
