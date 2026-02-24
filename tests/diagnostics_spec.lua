describe("databricks.diagnostics", function()
  local diagnostics

  before_each(function()
    package.loaded["databricks.diagnostics"] = nil
    diagnostics = require("databricks.diagnostics")
  end)

  it("matches supported line magics", function()
    assert.is_true(diagnostics._is_magic_line("%sql select 1"))
    assert.is_true(diagnostics._is_magic_line("%%python"))
    assert.is_true(diagnostics._is_magic_line("  %scala println(1)"))
    assert.is_true(diagnostics._is_magic_line("%r summary(df)"))
  end)

  it("does not match non-magic lines", function()
    assert.is_false(diagnostics._is_magic_line("print('hello')"))
    assert.is_false(diagnostics._is_magic_line("%sh ls"))
    assert.is_false(diagnostics._is_magic_line("%%sqlx"))
  end)
end)
