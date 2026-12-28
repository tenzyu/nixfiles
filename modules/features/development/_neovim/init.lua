local legacy = vim.fn.stdpath("config") .. "/lazyvim.json"
local state = vim.fn.stdpath("state") .. "/lazyvim.json"
if not vim.uv.fs_stat(state) and vim.fn.filereadable(legacy) == 1 then
  vim.fn.mkdir(vim.fn.stdpath("state"), "p")
  vim.fn.writefile(vim.fn.readfile(legacy, "b"), state, "b")
end
vim.g.lazyvim_json = state

vim.api.nvim_create_autocmd("User", {
  pattern = "LazyVimOptionsDefaults",
  once = true,
  callback = function()
    for group, value in pairs(defaults) do
      vim.g["lazyvim_" .. group] = value
    end
  end,
})

require("lazy").setup({
  spec = require("plugins"),
  install = { missing = false },
  lockfile = vim.fn.stdpath("state") .. "/lazy-lock.json",
  change_detection = { enabled = false },
  performance = {
    rtp = {
      reset = false,
      disabled_plugins = { "gzip", "tarPlugin", "tohtml", "tutor", "zipPlugin" },
    },
  },
})
