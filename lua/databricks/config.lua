local M = {}

local defaults = {
  host = vim.env.DATABRICKS_HOST,
  token = vim.env.DATABRICKS_TOKEN,
  language = "python",
  startup_wait_ms = 180000,
  poll_interval_ms = 1000,
  output = {
    mode = "auto",
    split = "botright 12split",
    filetype = "databricks-output",
    max_lines = 40,
  },
  molten = {
    cell_extractor = nil,
    on_output = nil,
    use_virtual_text = true,
    define_cells = true,
  },
  diagnostics = {
    suppress_magic_lines = true,
  },
  indicator = {
    enabled = true,
    position = "winbar",
    show_language = true,
  },
}

local function deep_merge(a, b)
  return vim.tbl_deep_extend("force", a, b or {})
end

function M.build(user_opts)
  local opts = deep_merge(defaults, user_opts)
  if opts.host then
    opts.host = opts.host:gsub("/$", "")
  end
  return opts
end

return M
