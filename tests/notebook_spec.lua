describe("databricks.notebook", function()
  local notebook

  before_each(function()
    package.loaded["databricks.notebook"] = nil
    package.loaded["databricks.molten"] = nil
    notebook = require("databricks.notebook")

    vim.cmd("enew!")
  end)

  it("prefers custom extractor output", function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {
      "print('line')",
    })
    local payload = notebook.current_cell_payload({
      molten = {
        cell_extractor = function()
          return "print('custom')"
        end,
      },
    })

    assert.are.equal("print('custom')", payload.code)
    assert.are.equal("custom", payload.source)
  end)

  it("uses molten extmark range when present", function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {
      "a = 1",
      "b = 2",
      "c = a + b",
      "print(c)",
    })

    local ns = vim.api.nvim_create_namespace("molten")
    vim.api.nvim_buf_set_extmark(0, ns, 1, 0, { end_row = 2, end_col = 0 })
    vim.api.nvim_win_set_cursor(0, { 3, 0 })

    local payload = notebook.current_cell_payload({ molten = {} })
    assert.are.equal("b = 2\nc = a + b", payload.code)
    assert.are.equal(2, payload.start_line)
    assert.are.equal(3, payload.end_line)
    assert.are.equal("molten", payload.source)
  end)

  it("extracts percent cells", function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {
      "# %%",
      "x = 1",
      "y = 2",
      "# %%",
      "z = 3",
    })
    vim.api.nvim_win_set_cursor(0, { 2, 0 })

    local payload = notebook.current_cell_payload({ molten = {} })
    assert.are.equal("x = 1\ny = 2", payload.code)
    assert.are.equal("percent", payload.source)
  end)

  it("extracts fenced markdown cells", function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {
      "text",
      "```python",
      "m = 10",
      "print(m)",
      "```",
    })
    vim.api.nvim_win_set_cursor(0, { 3, 0 })

    local payload = notebook.current_cell_payload({ molten = {} })
    assert.are.equal("m = 10\nprint(m)", payload.code)
    assert.are.equal("fenced", payload.source)
  end)

  it("falls back to current line", function()
    vim.api.nvim_buf_set_lines(0, 0, -1, false, {
      "one",
      "two",
      "three",
    })
    vim.api.nvim_win_set_cursor(0, { 2, 0 })

    local payload = notebook.current_cell_payload({ molten = {} })
    assert.are.equal("two", payload.code)
    assert.are.equal("line", payload.source)
  end)

  it("prepares %sql line magic as sql language", function()
    local prepared = notebook.prepare_execution({
      code = "%sql select 1 as one",
    }, "python")

    assert.are.equal("sql", prepared.language)
    assert.are.equal("select 1 as one", prepared.code)
    assert.are.equal("sql", prepared.magic)
  end)

  it("prepares %%python cell magic and strips first line", function()
    local prepared = notebook.prepare_execution({
      code = "%%python\nprint('hello')",
    }, "sql")

    assert.are.equal("python", prepared.language)
    assert.are.equal("print('hello')", prepared.code)
  end)

  it("returns error for unsupported magic", function()
    local prepared = notebook.prepare_execution({
      code = "%sh ls -la",
    }, "python")

    assert.is_false(prepared.ok)
    assert.truthy(prepared.error:match("Unsupported magic"))
  end)
end)
