local M = {}
local ns = vim.api.nvim_create_namespace("databricks_molten_bridge")
local DEFAULT_TABLE_MAX_COL_WIDTH = 40
local DEFAULT_TABLE_MAX_ROWS = 200

local function ensure_output_window(opts)
  local bufnr = vim.fn.bufnr("__databricks_output__")
  if bufnr == -1 then
    bufnr = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_name(bufnr, "__databricks_output__")
    vim.bo[bufnr].filetype = opts.output.filetype
    vim.bo[bufnr].bufhidden = "hide"
  end

  local winid = vim.fn.bufwinid(bufnr)
  if winid == -1 then
    vim.cmd(opts.output.split)
    winid = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(winid, bufnr)
  end

  return bufnr
end

function M.notify(msg, level)
  vim.notify("[databricks.nvim] " .. msg, level or vim.log.levels.INFO)
end

local function split_lines(content)
  if type(content) == "string" then
    return vim.split(content, "\n", { plain = true })
  end
  if type(content) == "table" then
    return vim.split(vim.inspect(content), "\n", { plain = true })
  end
  return { tostring(content) }
end

local function truncate_cell(value, max_width)
  local text = tostring(value or "")
  if #text <= max_width then
    return text
  end
  if max_width <= 3 then
    return text:sub(1, max_width)
  end
  return text:sub(1, max_width - 3) .. "..."
end

local function extract_headers(schema, data)
  if type(schema) == "table" then
    if #schema > 0 then
      local headers = {}
      for _, col in ipairs(schema) do
        if type(col) == "table" then
          table.insert(headers, tostring(col.name or col.title or col.column_name or "col"))
        else
          table.insert(headers, tostring(col))
        end
      end
      return headers
    end

    if type(schema.fields) == "table" and #schema.fields > 0 then
      local headers = {}
      for _, col in ipairs(schema.fields) do
        table.insert(headers, tostring(col.name or col.column_name or "col"))
      end
      return headers
    end

    if type(schema.columns) == "table" and #schema.columns > 0 then
      local headers = {}
      for _, col in ipairs(schema.columns) do
        if type(col) == "table" then
          table.insert(headers, tostring(col.name or col.column_name or "col"))
        else
          table.insert(headers, tostring(col))
        end
      end
      return headers
    end
  end

  local first_row = type(data) == "table" and data[1] or nil
  if type(first_row) == "table" then
    if #first_row > 0 then
      local headers = {}
      for i = 1, #first_row do
        headers[i] = "col" .. i
      end
      return headers
    end

    local headers = vim.tbl_keys(first_row)
    table.sort(headers)
    if #headers > 0 then
      return headers
    end
  end

  return { "value" }
end

local function build_rows(headers, data)
  if type(data) ~= "table" then
    return {}
  end

  local rows = {}
  for _, row in ipairs(data) do
    if type(row) == "table" then
      local values = {}
      if #row > 0 then
        for i = 1, #headers do
          values[i] = tostring(row[i] or "")
        end
      else
        for i, header in ipairs(headers) do
          values[i] = tostring(row[header] or "")
        end
      end
      table.insert(rows, values)
    else
      table.insert(rows, { tostring(row) })
    end
  end
  return rows
end

local function format_ascii_table(headers, rows)
  local widths = {}
  for i, header in ipairs(headers) do
    widths[i] = #truncate_cell(header, DEFAULT_TABLE_MAX_COL_WIDTH)
  end

  for _, row in ipairs(rows) do
    for i, value in ipairs(row) do
      local cell = truncate_cell(value, DEFAULT_TABLE_MAX_COL_WIDTH)
      widths[i] = math.max(widths[i] or 0, #cell)
    end
  end

  local function format_row(values)
    local pieces = {}
    for i, value in ipairs(values) do
      pieces[i] = string.format(" %-" .. widths[i] .. "s ", truncate_cell(value, DEFAULT_TABLE_MAX_COL_WIDTH))
    end
    return "|" .. table.concat(pieces, "|") .. "|"
  end

  local sep_parts = {}
  for i = 1, #headers do
    sep_parts[i] = string.rep("-", widths[i] + 2)
  end
  local separator = "+" .. table.concat(sep_parts, "+") .. "+"

  local out = {
    separator,
    format_row(headers),
    separator,
  }

  local capped = math.min(#rows, DEFAULT_TABLE_MAX_ROWS)
  for i = 1, capped do
    table.insert(out, format_row(rows[i]))
  end

  table.insert(out, separator)

  if #rows > capped then
    table.insert(out, string.format("... (%d more rows)", #rows - capped))
  end

  return out
end

local function normalize_databricks_result(content)
  if type(content) ~= "table" then
    return split_lines(content)
  end

  local result_type = content.resultType
  if result_type == "text" and type(content.data) == "string" then
    return split_lines(content.data)
  end

  if result_type == "error" then
    local message = content.summary or content.cause or "Databricks execution failed"
    local out = { "ERROR: " .. message }
    if type(content.traceback) == "table" then
      for _, line in ipairs(content.traceback) do
        table.insert(out, line)
      end
    end
    return out
  end

  if result_type == "table" then
    local schema = content.schema
    local data = content.data
    if type(data) == "table" then
      local headers = extract_headers(schema, data)
      local rows = build_rows(headers, data)
      return format_ascii_table(headers, rows)
    end
    return split_lines(content)
  end

  return split_lines(content)
end

M._normalize_databricks_result = normalize_databricks_result

local function trim_lines(lines, max_lines)
  if #lines <= max_lines then
    return lines
  end

  local trimmed = {}
  for i = 1, max_lines do
    trimmed[i] = lines[i]
  end
  table.insert(trimmed, string.format("... (%d more lines)", #lines - max_lines))
  return trimmed
end

local function render_virtual_output(opts, title, content, context)
  if not context or not context.start_line or not context.end_line then
    return false
  end

  local bufnr = context.bufnr or vim.api.nvim_get_current_buf()
  local lines = normalize_databricks_result(content)
  lines = trim_lines(lines, opts.output.max_lines)

  local virt_lines = {
    { { "[" .. title .. "]", "Title" } },
  }

  for _, line in ipairs(lines) do
    table.insert(virt_lines, { { line, "MoltenVirtualText" } })
  end

  if context.last_mark_id then
    pcall(vim.api.nvim_buf_del_extmark, bufnr, ns, context.last_mark_id)
  end

  local mark_id = vim.api.nvim_buf_set_extmark(bufnr, ns, context.end_line - 1, 0, {
    virt_lines = virt_lines,
    virt_lines_above = false,
  })
  context.last_mark_id = mark_id
  return true
end

function M.render_output(opts, title, content)
  local bufnr = ensure_output_window(opts)
  vim.api.nvim_buf_set_option(bufnr, "modifiable", true)
  local header = {
    "# " .. title,
    string.rep("-", math.max(10, #title + 2)),
    "",
  }

  local body = normalize_databricks_result(content)

  vim.api.nvim_buf_set_lines(bufnr, 0, -1, false, vim.list_extend(header, body))
  vim.api.nvim_buf_set_option(bufnr, "modifiable", false)
end

function M.render_result(opts, title, content, context)
  local output_mode = opts.output.mode or "auto"
  local rendered = false

  if opts.molten.use_virtual_text and (output_mode == "auto" or output_mode == "molten") then
    rendered = render_virtual_output(opts, title, content, context)
  end

  if not rendered and output_mode ~= "molten" then
    M.render_output(opts, title, content)
  end
end

function M.clear_outputs(bufnr)
  if bufnr then
    vim.api.nvim_buf_clear_namespace(bufnr, ns, 0, -1)
    return
  end

  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(b) and vim.api.nvim_buf_is_loaded(b) then
      vim.api.nvim_buf_clear_namespace(b, ns, 0, -1)
    end
  end
end

function M.select_cluster(clusters, cb)
  local items = {}
  for _, cluster in ipairs(clusters) do
    local state = cluster.state or "UNKNOWN"
    local name = cluster.cluster_name or cluster.cluster_id
    table.insert(items, {
      label = name .. " [" .. state .. "]",
      cluster = cluster,
    })
  end

  vim.ui.select(items, {
    prompt = "Select Databricks cluster",
    format_item = function(item)
      return item.label
    end,
  }, function(choice)
    if choice then
      cb(choice.cluster)
    end
  end)
end

return M
