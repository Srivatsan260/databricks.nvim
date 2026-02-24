local state = require("databricks.state")

local M = {}
local augroup = vim.api.nvim_create_augroup("DatabricksIndicator", { clear = true })
local applying_winbar = {}

local function escape_status_text(text)
  return (text or ""):gsub("%%", "%%%%")
end

local function build_label(bufnr)
  local opts = state.opts or {}
  local indicator_opts = opts.indicator or {}
  local s = state.get_buffer_state(bufnr)
  if not s or not s.cluster_id then
    return nil
  end

  local cluster = s.cluster_name or s.cluster_id
  local label = "DB: " .. cluster
  if indicator_opts.show_language then
    local language = s.language or opts.language or "python"
    label = label .. " [" .. language .. "]"
  end
  return label
end

local function strip_indicator(winbar)
  local out = winbar or ""
  out = out:gsub("%s*%%#DatabricksIndicator#.-%%*", "")
  out = out:gsub("%s+$", "")
  return out
end

local function compose_winbar(base, label)
  local clean = strip_indicator(base)
  if not label or label == "" then
    return clean
  end

  local indicator = "%#DatabricksIndicator#" .. escape_status_text(label) .. "%*"
  if clean == "" then
    return "%=" .. indicator
  end
  return clean .. " %=" .. indicator
end

local function apply_to_buffer_windows(bufnr, label)
  local wins = vim.fn.win_findbuf(bufnr)
  for _, winid in ipairs(wins) do
    if vim.api.nvim_win_is_valid(winid) then
      if applying_winbar[winid] then
        goto continue
      end

      applying_winbar[winid] = true
      local ok, err = pcall(function()
        local current = vim.api.nvim_get_option_value("winbar", { scope = "local", win = winid })
        local updated = compose_winbar(current, label)
        vim.api.nvim_set_option_value("winbar", updated, { scope = "local", win = winid })
      end)
      applying_winbar[winid] = nil

      if not ok and err then
        vim.schedule(function()
          vim.notify("[databricks.nvim] indicator update failed: " .. tostring(err), vim.log.levels.DEBUG)
        end)
      end
    end

    ::continue::
  end
end

function M.refresh(bufnr)
  local opts = state.opts or {}
  local indicator_opts = opts.indicator or {}
  if not indicator_opts.enabled then
    return
  end
  if indicator_opts.position ~= "winbar" then
    return
  end

  apply_to_buffer_windows(bufnr or vim.api.nvim_get_current_buf(), build_label(bufnr or vim.api.nvim_get_current_buf()))
end

function M.setup()
  vim.api.nvim_set_hl(0, "DatabricksIndicator", { link = "Comment" })
  vim.api.nvim_clear_autocmds({ group = augroup })

  vim.api.nvim_create_autocmd({ "BufEnter", "BufWinEnter", "WinEnter" }, {
    group = augroup,
    callback = function(ev)
      M.refresh(ev.buf)
    end,
  })

  vim.api.nvim_create_autocmd("OptionSet", {
    group = augroup,
    pattern = "winbar",
    callback = function()
      local winid = vim.api.nvim_get_current_win()
      if applying_winbar[winid] then
        return
      end
      M.refresh(vim.api.nvim_get_current_buf())
    end,
  })

  M.refresh(vim.api.nvim_get_current_buf())
end

M._build_label = build_label
M._compose_winbar = compose_winbar

return M
