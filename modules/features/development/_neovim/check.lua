local fn = vim.fn
local expected = vim.env.EXPECTED_THEME
assert(vim.v.errmsg == "", vim.v.errmsg)
if expected == "unconfigured" then
  assert(fn.exists(":Lazy") == 0 and fn.executable("nixd") == 0)
  vim.cmd.quitall()
end

vim.api.nvim_exec_autocmds("UIEnter", { modeline = false })
assert(vim.wait(5000, function() return vim.g.did_very_lazy end), "LazyVim startup timed out")
assert(vim.g.colors_name == expected, tostring(vim.g.colors_name))
for _, command in ipairs({ "Lazy", "LazyExtras", "Man", "TSUpdate" }) do
  assert(fn.exists(":" .. command) == 2, command)
end
for _, tool in ipairs({ "nixd", "alejandra", "statix", "git", "rg", "fd", "lazygit", "fzf", "curl" }) do
  assert(fn.executable(tool) == 1, tool)
end
if vim.uv.os_uname().sysname == "Linux" then
  assert(fn.executable("wl-copy") == 1)
end
assert(fn.has("python3") == 1 and fn.has("node") == 1)
assert(fn.has("ruby") == 0 and fn.has("perl") == 0)
assert(fn.executable("vtsls") == 0 and fn.executable("tsc") == 0)

local lazy = require("lazy.core.config")
assert(not lazy.options.install.missing and not lazy.options.checker.enabled)
assert(not lazy.plugins["mason.nvim"] and not lazy.plugins["mason-lspconfig.nvim"])
local names = vim.tbl_keys(lazy.plugins)
table.sort(names)
for _, name in ipairs(names) do
  local plugin = lazy.plugins[name]
  assert(plugin.dir:match("^/nix/store/") and fn.isdirectory(plugin.dir) == 1, name)
  require("lazy").load({ plugins = { name } })
  assert(plugin._.loaded, name)
end
assert(require("blink.cmp") and require("snacks"))
assert(LazyVim.has_extra("lang.nix") and LazyVim.has_extra("lang.typescript"))
local lsp = require("lazy.core.plugin").values(lazy.plugins["nvim-lspconfig"], "opts", false)
assert(lsp.servers.vtsls.enabled)
for lang, source in pairs({ nix = "{ x = 1; }", typescript = "const n: number = 1", tsx = "const a = <p />" }) do
  assert(LazyVim.treesitter.have(lang, "highlights"), lang)
  local tree = vim.treesitter.get_string_parser(source, lang):parse()[1]
  assert(not tree:root():has_error(), lang)
end
assert(vim.tbl_contains(vim.treesitter.query.get("typescript", "highlights").captures, "keyword.conditional"))
assert(vim.tbl_contains(vim.treesitter.query.get("tsx", "highlights").captures, "tag"))
assert(vim.v.errmsg == "", vim.v.errmsg)
vim.cmd.quitall()
