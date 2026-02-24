describe("databricks.indicator", function()
  local state
  local indicator

  before_each(function()
    package.loaded["databricks.indicator"] = nil
    state = require("databricks.state")
    state.opts = {
      language = "python",
      indicator = {
        enabled = true,
        position = "winbar",
        show_language = true,
      },
    }
    state.by_buf = {}
    indicator = require("databricks.indicator")
  end)

  it("builds label from cluster and language", function()
    local bufnr = vim.api.nvim_get_current_buf()
    state.set_buffer_state(bufnr, {
      cluster_id = "abc123",
      cluster_name = "my-cluster",
      language = "sql",
    })

    assert.are.equal("DB: my-cluster [sql]", indicator._build_label(bufnr))
  end)

  it("composes right-aligned winbar indicator", function()
    local out = indicator._compose_winbar("MyFile", "DB: c1 [python]")
    assert.truthy(out:match("MyFile"))
    assert.truthy(out:match("%%="))
    assert.truthy(out:match("DatabricksIndicator"))
  end)
end)
