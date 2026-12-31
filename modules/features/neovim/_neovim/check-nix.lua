vim.api.nvim_exec_autocmds("UIEnter", { modeline = false })
assert(vim.wait(5000, function() return vim.g.did_very_lazy end), "LazyVim startup timed out")
assert(vim.wait(10000, function()
  return #vim.lsp.get_clients({ bufnr = 0, name = "nixd" }) == 1
end), "nixd did not attach to the Nix buffer")
assert(not vim.lsp.is_enabled("nil_ls"), "nil_ls is still enabled")

local formatter = require("conform").list_formatters(0)[1]
assert(formatter and formatter.name == "alejandra" and formatter.available, "Alejandra unavailable")
vim.cmd.write()
assert(vim.fn.readfile("fixture.nix")[1] == "let x = 1; in {x = x;}", "Nix formatting on save failed")
assert(vim.wait(5000, function()
  for _, diagnostic in ipairs(vim.diagnostic.get(0)) do
    if diagnostic.source == "statix" and diagnostic.message:find("manual_inherit") then
      return true
    end
  end
end), "missing Statix diagnostic")
assert(vim.v.errmsg == "", vim.v.errmsg)
vim.cmd.quitall()
