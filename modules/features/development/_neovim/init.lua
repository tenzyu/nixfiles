if vim.fn.filereadable(vim.fn.stdpath("config") .. "/lazyvim.json") == 0 then
  vim.g.lazyvim_json = vim.fn.stdpath("state") .. "/lazyvim.json"
end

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
