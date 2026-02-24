local M = {}
local unpack_fn = table.unpack or unpack

local function decode_json(raw)
  if not raw or raw == "" then
    return nil
  end

  local ok, decoded = pcall(vim.json.decode, raw)
  if ok then
    return decoded
  end
  return nil
end

function M.request(opts, cb)
  local headers = {
    "Content-Type: application/json",
    "Authorization: Bearer " .. opts.token,
  }

  local args = {
    "-sS",
    "-X",
    opts.method,
    opts.url,
  }

  for _, h in ipairs(headers) do
    table.insert(args, "-H")
    table.insert(args, h)
  end

  if opts.body ~= nil then
    table.insert(args, "-d")
    table.insert(args, vim.json.encode(opts.body))
  end

  vim.system({ "curl", unpack_fn(args) }, { text = true }, function(result)
    vim.schedule(function()
      local body = decode_json(result.stdout)
      if result.code ~= 0 then
        cb({
          ok = false,
          code = result.code,
          stderr = result.stderr,
          stdout = result.stdout,
          body = body,
        })
        return
      end

      cb({
        ok = true,
        code = 0,
        body = body,
        raw = result.stdout,
      })
    end)
  end)
end

return M
