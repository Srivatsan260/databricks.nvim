vim.g.loaded_databricks_nvim = 1

vim.opt.runtimepath:prepend(vim.fn.getcwd())

local plenary_path = vim.fn.stdpath("data") .. "/lazy/plenary.nvim"
if vim.fn.isdirectory(plenary_path) == 1 then
  vim.opt.runtimepath:prepend(plenary_path)
end
