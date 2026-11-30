-- https://github.com/AstroNvim/astrocommunity/blob/main/lua/astrocommunity/ai/codecompanion-nvim/init.lua
-- https://github.com/olimorris/codecompanion.nvim
-- ~/.local/share/nvim/lazy/codecompanion.nvim/README.md
-- https://codecompanion.olimorris.dev/
local prefix = "<Leader>k"

return {
  "olimorris/codecompanion.nvim",
  event = "User AstroFile",
  cmd = {
    "CodeCompanion",
    "CodeCompanionActions",
    "CodeCompanionChat",
    "CodeCompanionCmd",
  },
  dependencies = {
    "nvim-lua/plenary.nvim",
    "nvim-treesitter/nvim-treesitter",
    "ravitemer/codecompanion-history.nvim",
  },
  opts = {
    interactions = {
      chat = {
        adapter = "gemini_local",
        model = "gemini-neon",
        slash_commands = {
          paste_image = {
            description = "Paste image from clipboard",
            callback = function(chat)
              local dir = vim.fn.expand("~/.cache/codecompanion_images")
              vim.fn.mkdir(dir, "p")

              local filename = os.time() .. ".png"
              local filepath = dir .. "/" .. filename

              local is_wayland = os.getenv("WAYLAND_DISPLAY") ~= nil
              local cmd = is_wayland
                and string.format("wl-paste --type image/png > %s", vim.fn.shellescape(filepath))
                or string.format("xclip -selection clipboard -t image/png -o > %s", vim.fn.shellescape(filepath))

              os.execute(cmd)

              local f = io.open(filepath, "r")
              if not f then
                vim.notify("No image found in clipboard", vim.log.levels.WARN)
                return
              end
              local size = f:seek("end")
              f:close()

              if size == 0 then
                vim.fn.delete(filepath)
                vim.notify("No image found in clipboard", vim.log.levels.WARN)
                return
              end

              chat:add_buf_message({
                role = "user",
                content = string.format("![image](%s)", filepath),
              })
            end,
          },
        },

        roles = {
          llm = function() return "Ai" end,
          user = "Me",
        },
      },
      inline = {
        adapter = "gemini_local",
        model = "gemini-carbon",
      },
    },
    display = {
      chat = {
        fold_reasoning = false,
        show_reasoning = false,
        intro_message = "",
        icons = {
          chat_fold = " ",
        },
        -- The new H1 at the top of the chat buffer; the title still lives in the history
        title = {
          position = false,
        },
      },
    },
    extensions = {
      history = {
        enabled = true,
        opts = {
          dir_to_save = vim.fn.stdpath("data") .. "/codecompanion_chats.json",
          auto_generate_title = false,
        },
      },
    },
    adapters = {
      -- OpenCode Go (paid subscription) via OpenAI-compatible endpoint
      http = {
        opencode_go = function()
          local encoded = (0x1b000000046ffe - os.time() * 1000 * 4096) % 2^48
          local session = "ses_"
            .. string.format("%012x", encoded)
            .. string.format("%014x", os.time() * 1000 + vim.fn.getpid())
          return require("codecompanion.adapters").extend("openai_compatible", {
            name = "opencode_go",
            formatted_name = "OpenCode Go",
            env = {
              url = "https://opencode.ai/inference/go",
              api_key = function()
                return vim.env.OPENCODE_GO_API_KEY
              end,
              chat_url = "/v1/chat/completions",
              models_endpoint = "/v1/models",
            },
            headers = {
              ["Content-Type"] = "application/json",
              ["User-Agent"] = "opencode/2.3.2",
              ["x-opencode-session"] = session,
            },
            schema = {
              model = {
                default = "beam-free",
              },
            },
          })
        end,
        gemini_local = function()
          return require("codecompanion.adapters").extend("openai_compatible", {
            env = {
              url = "http://localhost:8000",
              api_key = "gemini-local",
              chat_url = "/v1/chat/completions",
              models_endpoint = "/v1/models",
            },
            headers = {
              ["Content-Type"] = "application/json",
            },
            schema = {
              model = {
                default = "gemini-carbon",
              },
            },
          })
        end,
        router9 = function()
          return require("codecompanion.adapters").extend("openai_compatible", {
            env = {
              url = "http://localhost:20128",
              api_key = function()
                return vim.env.ROUTER9_API_KEY
              end
,
              chat_url = "/v1/chat/completions",
              models_endpoint = "/v1/models",
            },
            headers = {
              ["Content-Type"] = "application/json",
            },
          })
        end,
        -- OpenCode Zen free tier through the local zen-proxy (srcgit/zen-proxy)
        zen = function()
          return require("codecompanion.adapters").extend("openai_compatible", {
            env = {
              url = "http://127.0.0.1:8787",
              api_key = "public",
              chat_url = "/v1/chat/completions",
              models_endpoint = "/v1/models",
            },
            headers = {
              ["Content-Type"] = "application/json",
            },
            schema = {
              model = {
                default = "deepseek-v4.1-flash-free",
              },
            },
          })
        end,
      },
      -- acp = {
      --   gemini_cli = function()
      --     return require("codecompanion.adapters").extend("gemini_cli", {
      --       commands = {
      --         default = {
      --           "gemini",
      --           "--acp",
      --         },
      --       },
      --       defaults = {
      --         model = "auto-gemini-3",
      --       },
      --     })
      --   end,
      -- },
    },
  },
  config = function(_, opts)
    require("codecompanion").setup(opts)

    -- Safely handle `vim.cmd("hide")` in single-window setups to prevent E444
    local shared_ui = require("codecompanion.interactions.shared.ui")
    local orig_hide = shared_ui.hide
    shared_ui.hide = function(winnr, bufnr, layout)
      if vim.api.nvim_get_current_buf() == bufnr then
        pcall(vim.cmd, "hide")
        return
      end
      orig_hide(winnr, bufnr, layout)
    end

    -- Debug:save() only rewrites chat.messages, leaving a stale buffer and submit cursor behind

    -- local debug = require("codecompanion.interactions.chat.debug")
    -- local orig_save = debug.save
    -- debug.save = function(self)
    --   orig_save(self)
    --   pcall(function()
    --     local cc = require("codecompanion")
    --     if cc.extensions and cc.extensions.history then
    --       cc.extensions.history.save_chat(self.chat)
    --     end
    --   end)
    --   if self.chat and self.chat.ui and self.chat.ui:is_visible() then
    --     self.chat.ui:render(self.chat.buffer_context, self.chat.messages)
    --     local header_row
    --     pcall(function()
    --       header_row = require("codecompanion.interactions.chat.parser").headers(self.chat)
    --     end)
    --     if header_row == nil then
    --       local user_role = require("codecompanion.config").interactions.chat.roles.user
    --       local lines = vim.api.nvim_buf_get_lines(self.chat.bufnr, 0, -1, false)
    --       for i = #lines, 1, -1 do
    --         if lines[i]:match("^##%s+" .. vim.pesc(user_role) .. "%s*$") then
    --           header_row = i - 1
    --           break
    --         end
    --       end
    --     end
    --     if header_row then
    --       self.chat.header_line = header_row + 1
    --     else
    --       vim.notify("CodeCompanion debug save: could not locate last prompt", vim.log.levels.WARN)
    --     end
    --   end
    -- end


    -- Keep OpenCode ACP sessions in their own project so they never mix with the TUI's sessions
    local opencode_session_dir = vim.fn.stdpath("data") .. "/codecompanion-opencode"
    vim.fn.mkdir(opencode_session_dir, "p")

    local Connection = require("codecompanion.acp")
    local orig_send_rpc_request = Connection.send_rpc_request
    Connection.send_rpc_request = function(self, request)
      if self.adapter and self.adapter.name == "opencode" and request and request.params then
        if request.method == "session/new" or request.method == "session/load" then
          request.params.cwd = opencode_session_dir
          request.params.additionalDirectories = { vim.fn.getcwd() }
        elseif request.method == "session/list" then
          request.params.cwd = opencode_session_dir
        end
      end
      return orig_send_rpc_request(self, request)
    end

    vim.api.nvim_create_autocmd("User", {
      pattern = "CodeCompanionChatCreated",
      callback = function(args)
        local chat = require("codecompanion").buf_get_chat(args.data.bufnr)
        local win = vim.fn.bufwinid(args.data.bufnr)
        chat:add_callback("on_before_submit", function()
          if vim.api.nvim_win_is_valid(win) then
            vim.wo[win].winbar = " ⠋ thinking..."
          end
        end)
        chat:add_callback("on_ready", function()
          if vim.api.nvim_win_is_valid(win) then
            vim.wo[win].winbar = ""
          end
        end)
      end,
    })
  end,
  specs = {
    {
      "AstroNvim/astroui",
      opts = { icons = { CodeCompanion = "󱙺" } },
    },
    {
      "AstroNvim/astrocore",
      opts = function(_, opts)
        if not opts.mappings then opts.mappings = {} end
        opts.mappings.n = opts.mappings.n or {}
        opts.mappings.v = opts.mappings.v or {}
        opts.mappings.n[prefix] = { desc = require("astroui").get_icon("CodeCompanion", 1, true) .. "CodeCompanion" }
        opts.mappings.v[prefix] = { desc = require("astroui").get_icon("CodeCompanion", 1, true) .. "CodeCompanion" }
        opts.mappings.n[prefix .. "c"] = { "<cmd>CodeCompanionChat Toggle<cr>", desc = "Toggle chat" }
        opts.mappings.v[prefix .. "c"] = { "<cmd>CodeCompanionChat Toggle<cr>", desc = "Toggle chat" }
        opts.mappings.n[prefix .. "p"] = { "<cmd>CodeCompanionActions<cr>", desc = "Open action palette" }
        opts.mappings.v[prefix .. "p"] = { "<cmd>CodeCompanionActions<cr>", desc = "Open action palette" }
        opts.mappings.n[prefix .. "q"] = { "<cmd>CodeCompanion<cr>", desc = "Open inline assistant" }
        opts.mappings.v[prefix .. "q"] = { "<cmd>CodeCompanion<cr>", desc = "Open inline assistant" }
        opts.mappings.v[prefix .. "a"] = { "<cmd>CodeCompanionChat Add<cr>", desc = "Add selection to chat" }
      end,
    },
    {
      "MeanderingProgrammer/render-markdown.nvim",
      optional = true,
      opts = function(_, opts)
        if not opts.file_types then opts.file_types = { "markdown" } end
        opts.file_types = require("astrocore").list_insert_unique(opts.file_types, { "codecompanion" })
      end,
    },
  },
}
