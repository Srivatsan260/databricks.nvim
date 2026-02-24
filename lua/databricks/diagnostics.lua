local M = {}

local augroup = vim.api.nvim_create_augroup("DatabricksMagicDiagnostics", { clear = true })
local applying = {}

local function is_magic_line(line)
  if type(line) ~= "string" then
    return false
  end

  local cell_magic = line:match("^%s*%%%%([%a_][%w_]*)%f[%A]")
  local line_magic = line:match("^%s*%%([%a_][%w_]*)%f[%A]")
  local magic = (cell_magic or line_magic)
  if not magic then
    return false
  end

  magic = magic:lower()
  return magic == "sql" or magic == "python" or magic == "scala" or magic == "r"
end

local function is_buf_eligible(bufnr)
  if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
    return false
  end

  local bt = vim.bo[bufnr].buftype
  return bt == ""
end

local function filter_diagnostics_for_buffer(bufnr)
  if applying[bufnr] or not is_buf_eligible(bufnr) then
    return
  end

  applying[bufnr] = true

  for ns_id, _ in pairs(vim.diagnostic.get_namespaces()) do
    local diagnostics = vim.diagnostic.get(bufnr, { namespace = ns_id })
    if #diagnostics > 0 then
      local filtered = {}
      for _, d in ipairs(diagnostics) do
        local line = vim.api.nvim_buf_get_lines(bufnr, d.lnum, d.lnum + 1, false)[1] or ""
        if not is_magic_line(line) then
          table.insert(filtered, d)
        end
      end

      vim.diagnostic.hide(ns_id, bufnr)
      if #filtered > 0 then
        vim.diagnostic.show(ns_id, bufnr, filtered)
      end
    end
  end

  applying[bufnr] = nil
end

function M.setup(opts)
  vim.api.nvim_clear_autocmds({ group = augroup })
  if not opts.diagnostics or not opts.diagnostics.suppress_magic_lines then
    return
  end

  vim.api.nvim_create_autocmd({ "DiagnosticChanged", "BufEnter", "InsertLeave", "TextChanged", "TextChangedI" }, {
    group = augroup,
    callback = function(ev)
      local bufnr = ev.buf or vim.api.nvim_get_current_buf()
      vim.schedule(function()
        filter_diagnostics_for_buffer(bufnr)
      end)
    end,
  })
end

M._is_magic_line = is_magic_line

return M
