# databricks.nvim

Neovim plugin to attach a Databricks cluster and execute notebook code (Molten-first workflow).

## What this MVP does

- Lists Databricks clusters and lets you pick one.
- Starts a cluster if needed.
- Creates a Databricks execution context per buffer.
- Runs the current cell/selection/range as Databricks commands.
- Renders output inline with virtual text (Molten-style) and falls back to split output.
- Recreates expired execution contexts automatically on run.
- Supports Databricks-style language magics: `%sql`, `%python`, `%scala`, `%r`.

## Install

Using `lazy.nvim`:

```lua
{
  "yourname/databricks.nvim",
  dependencies = { "benlubas/molten-nvim" },
  opts = {
    host = vim.env.DATABRICKS_HOST,
    token = vim.env.DATABRICKS_TOKEN,
    language = "python",
    output = {
      mode = "auto", -- auto | molten | split
    },
    molten = {
      use_virtual_text = true,
      define_cells = true,
    },
    diagnostics = {
      suppress_magic_lines = true,
    },
    indicator = {
      enabled = true,
      position = "winbar",
      show_language = true,
    },
  },
}
```

Or configure explicitly:

```lua
require("databricks").setup({
  host = vim.env.DATABRICKS_HOST,
  token = vim.env.DATABRICKS_TOKEN,
  language = "python",
})
```

## Commands

- `:DatabricksClusters` - list clusters and attach selected one
- `:DatabricksAttach <cluster_id>` - attach a specific cluster
- `:DatabricksDetach` - destroy the current buffer context
- `:DatabricksRunCell` - run current notebook cell (extractor chain)
- `:[range]DatabricksRun` - run selected line range
- `:DatabricksRun <code>` - run inline command text
- `:DatabricksStatus` - show attached cluster/context for current buffer
- `:DatabricksClearOutputs` - clear Databricks inline output extmarks

## Magic cells

Execution routes by the first non-empty line magic:

- `%sql` / `%%sql` -> SQL context
- `%python` / `%%python` -> Python context
- `%scala` / `%%scala` -> Scala context
- `%r` / `%%r` -> R context

The magic line is stripped before execution, and the plugin maintains per-buffer contexts per language.

`%sh` is not supported in this API mode. Use Python subprocess as a fallback when needed.

When `diagnostics.suppress_magic_lines = true`, buffer diagnostics on lines starting with `%sql`, `%python`, `%scala`, `%r` (and `%%...`) are hidden so Python LSP/parsers do not flag those magic lines.

## Attached compute indicator

The plugin can show the attached Databricks compute in the top-right winbar area.

- `indicator.enabled` turns it on/off.
- `indicator.position = "winbar"` shows `DB: <cluster> [<language>]` at the right side.
- `indicator.show_language` toggles the language suffix.

## Molten integration notes

Molten does not currently expose a guaranteed stable API for getting the active cell text across all workflows. For reliability, this plugin supports a custom extractor callback:

```lua
require("databricks").setup({
  molten = {
    cell_extractor = function()
      -- return current cell source as a string
      return nil
    end,
    on_output = function(ok, payload, context)
      -- optional: forward Databricks output into your Molten UI hooks
    end,
  },
})
```

Default extraction fallback order for `:DatabricksRunCell`:

1. `opts.molten.cell_extractor()`
2. Active Molten cell extmarks (if available)
3. Visual selection (if active)
4. Percent cell markers (`# %%`)
5. Current fenced markdown code block
6. Current line

When `molten.use_virtual_text = true`, command results are rendered below the executed cell/range via extmarks.
When this cannot be placed reliably, the plugin writes output to the split buffer.

## Required environment

- `DATABRICKS_HOST` (for example `https://adb-12345.6.azuredatabricks.net`)
- `DATABRICKS_TOKEN` (PAT)

You can also pass `host` and `token` directly in setup.

## Development testing

Run tests headlessly with Plenary:

```bash
nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests { minimal_init = 'tests/minimal_init.lua' }" -c qa
```

Current automated coverage includes:

- notebook extraction precedence and cell parsing
- Databricks result normalization for text/error/table output
