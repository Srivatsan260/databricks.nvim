if vim.g.loaded_databricks_nvim == 1 then
  return
end

vim.g.loaded_databricks_nvim = 1

require("databricks").setup({})
