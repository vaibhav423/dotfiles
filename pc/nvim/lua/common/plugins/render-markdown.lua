-- https://github.com/MeanderingProgrammer/render-markdown.nvim
-- https://github.com/AstroNvim/astrocommunity/tree/main/lua/astrocommunity/markdown-and-latex/render-markdown-nvim/init.lua
-- { import = "astrocommunity.markdown-and-latex.render-markdown-nvim" },
return {
  "MeanderingProgrammer/render-markdown.nvim",
  cmd = "RenderMarkdown",
  ft = function()
    local plugin = require("lazy.core.config").spec.plugins["render-markdown.nvim"]
    local opts = require("lazy.core.plugin").values(plugin, "opts", false)
    return opts.file_types or { "markdown" }
  end,
  dependencies = {
    "nvim-treesitter/nvim-treesitter",
  },
  specs = {
    {
      "AstroNvim/astrocore",
      optional = true,
      ---@type AstroCoreOpts
      opts = {
        treesitter = { ensure_installed = { "html", "markdown", "markdown_inline" } },
      },
    },
  },
  opts = {
    latex = {
      enabled = true,
      -- utftex is tried first; latex2text is the fallback (needs pylatexenc)
      converter = { "utftex", "latex2text" },
      inline = true,
      block = true,
      position = "center",
    },
  },
}
