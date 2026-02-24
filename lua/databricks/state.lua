local M = {
  opts = nil,
  by_buf = {},
}

function M.set_buffer_state(bufnr, data)
  M.by_buf[bufnr] = vim.tbl_extend("force", M.by_buf[bufnr] or {}, data)
end

function M.get_buffer_state(bufnr)
  return M.by_buf[bufnr]
end

function M.current_buffer_state()
  return M.get_buffer_state(vim.api.nvim_get_current_buf())
end

return M
