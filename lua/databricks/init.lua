local config = require("databricks.config")
local state = require("databricks.state")
local api = require("databricks.api")
local ui = require("databricks.ui")
local notebook = require("databricks.notebook")
local molten = require("databricks.molten")
local diagnostics = require("databricks.diagnostics")
local indicator = require("databricks.indicator")

local M = {}
local commands_registered = false

local function require_auth()
  local opts = state.opts
  if not opts.host or opts.host == "" then
    ui.notify("Missing Databricks host. Set setup({ host = ... }) or DATABRICKS_HOST", vim.log.levels.ERROR)
    return nil
  end

  if not opts.token or opts.token == "" then
    ui.notify("Missing Databricks token. Set setup({ token = ... }) or DATABRICKS_TOKEN", vim.log.levels.ERROR)
    return nil
  end

  return opts
end

local function poll_cluster_running(opts, cluster_id, started_at, cb)
  api.get_cluster(opts, cluster_id, function(res)
    if not res.ok then
      cb(false, "failed to fetch cluster state")
      return
    end

    local state_value = res.body and res.body.state
    if state_value == "RUNNING" then
      cb(true)
      return
    end

    if state_value == "TERMINATED" or state_value == "ERROR" or state_value == "INTERNAL_ERROR" then
      cb(false, "cluster entered state " .. state_value)
      return
    end

    if vim.uv.now() - started_at > opts.startup_wait_ms then
      cb(false, "cluster startup timeout")
      return
    end

    vim.defer_fn(function()
      poll_cluster_running(opts, cluster_id, started_at, cb)
    end, opts.poll_interval_ms)
  end)
end

local function ensure_cluster_running(opts, cluster_id, cb)
  api.get_cluster(opts, cluster_id, function(res)
    if not res.ok then
      cb(false, "could not fetch cluster")
      return
    end

    local state_value = res.body and res.body.state
    if state_value == "RUNNING" then
      cb(true)
      return
    end

    ui.notify("Starting cluster " .. cluster_id .. " ...")
    api.start_cluster(opts, cluster_id, function(start_res)
      if not start_res.ok then
        cb(false, "failed to start cluster")
        return
      end

      poll_cluster_running(opts, cluster_id, vim.uv.now(), cb)
    end)
  end)
end

local function get_buf_state(bufnr)
  return state.get_buffer_state(bufnr) or {}
end

local function clear_buffer_context(bufnr)
  state.set_buffer_state(bufnr, {
    cluster_id = nil,
    cluster_name = nil,
    context_id = nil,
    language = nil,
    contexts = nil,
  })
end

local function create_context_for_buffer(opts, bufnr, cluster_id, cluster_name, language, cb)
  api.create_context(opts, cluster_id, language, function(res)
    if not res.ok or not res.body or not res.body.id then
      cb(false, "failed to create context")
      return
    end

    local context_id = tostring(res.body.id)
    local current_state = get_buf_state(bufnr)
    local contexts = vim.deepcopy(current_state.contexts or {})
    contexts[language] = context_id

    state.set_buffer_state(bufnr, {
      cluster_id = cluster_id,
      cluster_name = cluster_name,
      context_id = context_id,
      language = language,
      contexts = contexts,
      attached_at = os.time(),
    })
    cb(true, context_id)
  end)
end

function M.attach(cluster_id)
  local opts = require_auth()
  if not opts then
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  if not cluster_id or cluster_id == "" then
    ui.notify("Provide a cluster id or use :DatabricksClusters", vim.log.levels.ERROR)
    return
  end

  ensure_cluster_running(opts, cluster_id, function(ok, err)
    if not ok then
      ui.notify("Attach failed: " .. (err or "unknown error"), vim.log.levels.ERROR)
      return
    end

    api.get_cluster(opts, cluster_id, function(cluster_res)
      local cluster_name = cluster_id
      if cluster_res.ok and cluster_res.body and cluster_res.body.cluster_name then
        cluster_name = cluster_res.body.cluster_name
      end

      create_context_for_buffer(opts, bufnr, cluster_id, cluster_name, opts.language, function(ctx_ok)
        if not ctx_ok then
          ui.notify("Failed to create Databricks execution context", vim.log.levels.ERROR)
          return
        end

        indicator.refresh(bufnr)
        ui.notify("Attached cluster " .. cluster_name .. " to buffer " .. bufnr)
      end)
    end)
  end)
end

function M.detach()
  local opts = require_auth()
  if not opts then
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  local buf_state = get_buf_state(bufnr)
  if not buf_state.cluster_id then
    ui.notify("No Databricks context attached for this buffer", vim.log.levels.WARN)
    return
  end

  local ids = {}
  local seen = {}
  if type(buf_state.contexts) == "table" then
    for _, context_id in pairs(buf_state.contexts) do
      if context_id and not seen[context_id] then
        seen[context_id] = true
        table.insert(ids, context_id)
      end
    end
  end
  if buf_state.context_id and not seen[buf_state.context_id] then
    table.insert(ids, buf_state.context_id)
  end

  if #ids == 0 then
    clear_buffer_context(bufnr)
    indicator.refresh(bufnr)
    ui.notify("Detached Databricks context")
    return
  end

  local pending = #ids
  for _, context_id in ipairs(ids) do
    api.destroy_context(opts, buf_state.cluster_id, context_id, function(_)
      pending = pending - 1
      if pending == 0 then
        clear_buffer_context(bufnr)
        indicator.refresh(bufnr)
        ui.notify("Detached Databricks context")
      end
    end)
  end
end

local function context_error_message(res)
  local body = res and res.body
  if type(body) == "table" then
    if type(body.message) == "string" then
      return body.message
    end
    if type(body.error) == "string" then
      return body.error
    end
  end
  return ""
end

local function likely_invalid_context(res)
  local message = context_error_message(res):lower()
  if message:match("context") and (message:match("not found") or message:match("does not exist") or message:match("invalid")) then
    return true
  end
  return false
end

local function ensure_context(opts, bufnr, language, cb)
  local buf_state = get_buf_state(bufnr)
  if not buf_state.cluster_id then
    cb(false, "no cluster attached")
    return
  end

  local contexts = buf_state.contexts or {}
  local context_id = contexts[language]
  if (not context_id or context_id == "") and buf_state.language == language and buf_state.context_id and buf_state.context_id ~= "" then
    context_id = buf_state.context_id
  end

  if context_id and context_id ~= "" then
    cb(true, buf_state, context_id)
    return
  end

  create_context_for_buffer(opts, bufnr, buf_state.cluster_id, buf_state.cluster_name or buf_state.cluster_id, language, function(ok, value)
    if not ok then
      cb(false, value)
      return
    end
    cb(true, get_buf_state(bufnr), value)
  end)
end

local function poll_command(opts, cluster_id, context_id, command_id, started_at, cb)
  api.command_status(opts, cluster_id, context_id, command_id, function(res)
    if not res.ok or not res.body then
      cb(false, "failed to get command status")
      return
    end

    local status = res.body.status
    if status == "Finished" then
      cb(true, res.body.results)
      return
    end

    if status == "Error" or status == "Cancelled" or status == "Cancelling" then
      cb(false, "command status: " .. status, res.body.results)
      return
    end

    if vim.uv.now() - started_at > opts.startup_wait_ms then
      cb(false, "command timeout")
      return
    end

    vim.defer_fn(function()
      poll_command(opts, cluster_id, context_id, command_id, started_at, cb)
    end, opts.poll_interval_ms)
  end)
end

function M.run_code(code, exec_ctx)
  local opts = require_auth()
  if not opts then
    return
  end

  local bufnr = vim.api.nvim_get_current_buf()
  local buffer_state = get_buf_state(bufnr)
  if not buffer_state.cluster_id then
    ui.notify("No attached cluster. Run :DatabricksClusters or :DatabricksAttach <id>", vim.log.levels.ERROR)
    return
  end

  if not code or code == "" then
    ui.notify("No code to execute", vim.log.levels.WARN)
    return
  end

  local context = vim.tbl_extend("force", {
    bufnr = bufnr,
    start_line = nil,
    end_line = nil,
    source = "manual",
    retry = false,
    used_context_id = nil,
  }, exec_ctx or {})

  context = notebook.prepare_execution(context, opts.language)
  if not context.ok and context.error then
    ui.notify(context.error, vim.log.levels.ERROR)
    return
  end

  code = context.code
  if not code or code == "" then
    ui.notify("No code to execute", vim.log.levels.WARN)
    return
  end

  local exec_language = context.language or opts.language

  if context.magic then
    ui.notify("Executing as " .. exec_language .. " via %" .. context.magic)
  end

  local function run_with_state(buf_state, context_id)
    context.used_context_id = context_id
    api.execute(opts, buf_state.cluster_id, context_id, exec_language, code, function(exec_res)
      if (not exec_res.ok or not exec_res.body or not exec_res.body.id) and not context.retry and likely_invalid_context(exec_res) then
        context.retry = true
        ui.notify("Databricks context expired, recreating ...", vim.log.levels.WARN)
        create_context_for_buffer(opts, bufnr, buf_state.cluster_id, buf_state.cluster_name or buf_state.cluster_id, exec_language, function(ctx_ok, new_context_id)
          if not ctx_ok then
            ui.notify("Failed to recreate Databricks context", vim.log.levels.ERROR)
            return
          end
          run_with_state(get_buf_state(bufnr), new_context_id)
        end)
        return
      end

      if not exec_res.ok or not exec_res.body or not exec_res.body.id then
        ui.notify("Failed to submit command", vim.log.levels.ERROR)
        return
      end

      local command_id = tostring(exec_res.body.id)
      poll_command(opts, buf_state.cluster_id, context_id, command_id, vim.uv.now(), function(ok, result_or_err, maybe_result)
        if not ok then
          local title = "Databricks command failed"
          local payload = maybe_result or { error = result_or_err }
          ui.render_result(opts, title, payload, context)
          if type(opts.molten.on_output) == "function" then
            pcall(opts.molten.on_output, false, payload, context)
          end
          return
        end

        ui.render_result(opts, "Databricks command output", result_or_err, context)
        if type(opts.molten.on_output) == "function" then
          pcall(opts.molten.on_output, true, result_or_err, context)
        end
      end)
    end)
  end

  ensure_context(opts, bufnr, exec_language, function(ok, ensured_state, context_id)
    if not ok then
      ui.notify("No execution context. Re-attach the cluster.", vim.log.levels.ERROR)
      return
    end
    indicator.refresh(bufnr)
    run_with_state(ensured_state, context_id)
  end)
end

function M.run_cell()
  local payload = notebook.current_cell_payload(state.opts)
  if state.opts.molten.define_cells and payload.start_line and payload.end_line then
    molten.define_cell(payload.start_line, payload.end_line)
  end
  M.run_code(payload.code, payload)
end

function M.run_range(start_line, end_line)
  local payload = notebook.range_payload(start_line, end_line)
  if state.opts.molten.define_cells then
    molten.define_cell(start_line, end_line)
  end
  M.run_code(payload.code, payload)
end

function M.status()
  local bufnr = vim.api.nvim_get_current_buf()
  local s = get_buf_state(bufnr)
  if not s.cluster_id then
    ui.notify("Buffer " .. bufnr .. ": no Databricks cluster attached", vim.log.levels.INFO)
    return
  end

  local parts = {
    "Buffer " .. bufnr,
    "cluster=" .. (s.cluster_name or s.cluster_id),
    "context=" .. (s.context_id or "none"),
    "language=" .. (s.language or state.opts.language),
  }
  if type(s.contexts) == "table" then
    local names = vim.tbl_keys(s.contexts)
    table.sort(names)
    if #names > 0 then
      table.insert(parts, "contexts=" .. table.concat(names, ","))
    end
  end
  ui.notify(table.concat(parts, " | "), vim.log.levels.INFO)
end

function M.clear_outputs()
  ui.clear_outputs()
  ui.notify("Cleared Databricks inline outputs")
end

function M.pick_cluster()
  local opts = require_auth()
  if not opts then
    return
  end

  api.list_clusters(opts, function(res)
    if not res.ok or not res.body then
      ui.notify("Failed to list clusters", vim.log.levels.ERROR)
      return
    end

    local clusters = res.body.clusters or {}
    if #clusters == 0 then
      ui.notify("No clusters found", vim.log.levels.WARN)
      return
    end

    ui.select_cluster(clusters, function(cluster)
      M.attach(cluster.cluster_id)
    end)
  end)
end

local function register_commands()
  if commands_registered then
    return
  end

  vim.api.nvim_create_user_command("DatabricksClusters", function()
    M.pick_cluster()
  end, {})

  vim.api.nvim_create_user_command("DatabricksAttach", function(args)
    M.attach(args.args)
  end, { nargs = 1 })

  vim.api.nvim_create_user_command("DatabricksDetach", function()
    M.detach()
  end, {})

  vim.api.nvim_create_user_command("DatabricksRunCell", function()
    M.run_cell()
  end, {})

  vim.api.nvim_create_user_command("DatabricksRun", function(args)
    if args.range > 0 then
      M.run_range(args.line1, args.line2)
      return
    end
    M.run_code(args.args)
  end, { nargs = "?", range = true })

  vim.api.nvim_create_user_command("DatabricksStatus", function()
    M.status()
  end, {})

  vim.api.nvim_create_user_command("DatabricksClearOutputs", function()
    M.clear_outputs()
  end, {})

  commands_registered = true
end

function M.setup(user_opts)
  state.opts = config.build(user_opts or {})
  register_commands()
  diagnostics.setup(state.opts)
  indicator.setup()
end

return M
