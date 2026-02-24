describe("databricks.ui normalize", function()
  local ui

  before_each(function()
    package.loaded["databricks.ui"] = nil
    ui = require("databricks.ui")
  end)

  it("normalizes text results", function()
    local lines = ui._normalize_databricks_result({
      resultType = "text",
      data = "hello\nworld",
    })

    assert.are.same({ "hello", "world" }, lines)
  end)

  it("normalizes error results", function()
    local lines = ui._normalize_databricks_result({
      resultType = "error",
      summary = "boom",
      traceback = {
        "line 1",
        "line 2",
      },
    })

    assert.are.same({ "ERROR: boom", "line 1", "line 2" }, lines)
  end)

  it("normalizes table results", function()
    local lines = ui._normalize_databricks_result({
      resultType = "table",
      schema = {
        { name = "a" },
        { name = "b" },
      },
      data = {
        { 1, 2 },
        { 3, 4 },
      },
    })

    assert.are.same({
      "+---+---+",
      "| a | b |",
      "+---+---+",
      "| 1 | 2 |",
      "| 3 | 4 |",
      "+---+---+",
    }, lines)
  end)

  it("normalizes table with struct schema fields", function()
    local lines = ui._normalize_databricks_result({
      resultType = "table",
      schema = {
        fields = {
          { name = "city" },
          { name = "count" },
        },
      },
      data = {
        { "Paris", 2 },
      },
    })

    assert.are.same({
      "+-------+-------+",
      "| city  | count |",
      "+-------+-------+",
      "| Paris | 2     |",
      "+-------+-------+",
    }, lines)
  end)
end)
