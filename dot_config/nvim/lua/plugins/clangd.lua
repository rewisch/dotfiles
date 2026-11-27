return {
  {
    "neovim/nvim-lspconfig",
    opts = function(_, opts)
      local clangd = opts.servers.clangd
      -- use the system clangd (/usr/bin/clangd) instead of a Mason copy
      clangd.mason = false
      -- clangd 23 requires an explicit boolean for this flag
      clangd.cmd = {
        "clangd",
        "--background-index",
        "--clang-tidy",
        "--header-insertion=iwyu",
        "--completion-style=detailed",
        "--function-arg-placeholders=true",
        "--fallback-style=llvm",
      }
      -- offsetEncoding is a deprecated clangd extension (added by both LazyVim and
      -- nvim-lspconfig); Neovim already sends the standard positionEncodings
      -- capability, so strip it from the initialize request
      clangd.before_init = function(params)
        params.capabilities.offsetEncoding = nil
      end
    end,
  },
}
