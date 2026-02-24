local http = require("databricks.http")

local M = {}

local function endpoint(host, path)
  return host .. path
end

local function request(opts, method, path, body, cb)
  http.request({
    method = method,
    url = endpoint(opts.host, path),
    token = opts.token,
    body = body,
  }, cb)
end

function M.list_clusters(opts, cb)
  request(opts, "GET", "/api/2.0/clusters/list", nil, cb)
end

function M.get_cluster(opts, cluster_id, cb)
  request(opts, "GET", "/api/2.0/clusters/get?cluster_id=" .. cluster_id, nil, cb)
end

function M.start_cluster(opts, cluster_id, cb)
  request(opts, "POST", "/api/2.0/clusters/start", { cluster_id = cluster_id }, cb)
end

function M.create_context(opts, cluster_id, language, cb)
  request(opts, "POST", "/api/1.2/contexts/create", {
    clusterId = cluster_id,
    language = language,
  }, cb)
end

function M.destroy_context(opts, cluster_id, context_id, cb)
  request(opts, "POST", "/api/1.2/contexts/destroy", {
    clusterId = cluster_id,
    contextId = context_id,
  }, cb)
end

function M.execute(opts, cluster_id, context_id, language, command, cb)
  request(opts, "POST", "/api/1.2/commands/execute", {
    clusterId = cluster_id,
    contextId = context_id,
    language = language,
    command = command,
  }, cb)
end

function M.command_status(opts, cluster_id, context_id, command_id, cb)
  request(opts, "GET", "/api/1.2/commands/status?clusterId=" .. cluster_id .. "&contextId=" .. context_id .. "&commandId=" .. command_id, nil, cb)
end

return M
