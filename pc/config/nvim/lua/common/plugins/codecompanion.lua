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
        keymaps = {
          clear = {
            modes = { n = "gX" },
          },
        },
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
        model = "gemini-neon",
      },
      background = {
        chat = {
          callbacks = {
            ["on_ready"] = {
              actions = {},
              enabled = false,
            },
          },
          opts = {
            enabled = false,
          },
        },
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
                default = "gemini-helium",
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

    -- Debug window: keep pending buffer prompt visible, sync UI/builder/history on save, and never pop non-user replies
    local cc_config = require("codecompanion.config")
    local chat_cls = require("codecompanion.interactions.chat")
    local parser = require("codecompanion.interactions.chat.parser")
    local debug = require("codecompanion.interactions.chat.debug")

    local orig_chat_debug = chat_cls.debug
    chat_cls.debug = function(self)
      if vim.tbl_isempty(self.messages) then
        local pending = parser.messages(self, self.header_line)
        if not pending then
          return orig_chat_debug(self)
        end
        return self.settings, self.messages
      end
      return orig_chat_debug(self)
    end

    local orig_debug_render = debug.render
    debug.render = function(self)
      local pending = self.chat and parser.messages(self.chat, self.chat.header_line)
      local appended = false
      if pending and pending.content and vim.trim(pending.content) ~= "" then
        local last_vis
        for i = #(self.chat.messages or {}), 1, -1 do
          local m = self.chat.messages[i]
          if m.role ~= cc_config.constants.SYSTEM_ROLE and not (m.opts and m.opts.visible == false) then
            last_vis = m
            break
          end
        end
        if not (last_vis and last_vis.role == cc_config.constants.USER_ROLE and last_vis.content == pending.content) then
          table.insert(self.chat.messages, { role = cc_config.constants.USER_ROLE, content = pending.content })
          appended = true
        end
      end
      local ok, res = pcall(orig_debug_render, self)
      if appended then
        table.remove(self.chat.messages)
      end
      if not ok then
        error(res)
      end
      return res
    end

    local orig_save = debug.save
    debug.save = function(self)
      orig_save(self)
      local chat = self.chat
      if not chat then
        return
      end

      local user_role_const = cc_config.constants.USER_ROLE
      local sys_role_const = cc_config.constants.SYSTEM_ROLE

      -- Persist gd edits to history before UI:render pops any trailing user prompt
      pcall(function()
        local cc = require("codecompanion")
        if cc.extensions and cc.extensions.history then
          cc.extensions.history.save_chat(chat)
        end
      end)

      if chat.ui and chat.ui:is_visible() then
        local last_vis_idx, last_vis_msg
        local user_turns = 0
        for i, m in ipairs(chat.messages or {}) do
          if m.role ~= sys_role_const and not (m.opts and m.opts.visible == false) then
            last_vis_idx, last_vis_msg = i, m
            if m.role == user_role_const then
              user_turns = user_turns + 1
            end
          end
        end

        -- UI:render always pops the last visible message assuming it's the unsent user prompt.
        -- Only mutate chat.messages when the last visible message really IS a user prompt;
        -- otherwise render a shallow copy with a trailing empty user prompt so LLM messages stay intact.
        local render_msgs
        if last_vis_msg and last_vis_msg.role == user_role_const then
          render_msgs = chat.messages
        else
          render_msgs = vim.list_extend({}, chat.messages or {})
          table.insert(render_msgs, { role = user_role_const, content = "" })
        end

        local nss = vim.api.nvim_get_namespaces()
        for _, ns_name in ipairs({ "CodeCompanion-tokens", "CodeCompanion-virtual_text" }) do
          if nss[ns_name] then
            vim.api.nvim_buf_clear_namespace(chat.bufnr, nss[ns_name], 0, -1)
          end
        end

        chat.ui:render(chat.buffer_context, render_msgs, { stop_context_insertion = true })

        -- If trailing user prompt had invisible msgs after it, UI:render wouldn't have popped it
        if last_vis_msg and last_vis_msg.role == user_role_const and chat.messages[last_vis_idx] == last_vis_msg then
          table.remove(chat.messages, last_vis_idx)
        end

        if chat.parsers and chat.parsers.markdown then
          pcall(function()
            chat.parsers.markdown:parse({ 0, -1 })
          end)
        end

        local header_row
        pcall(function()
          header_row = parser.headers(chat)
        end)
        if header_row == nil then
          local user_hdr = cc_config.interactions.chat.roles.user
          local lines = vim.api.nvim_buf_get_lines(chat.bufnr, 0, -1, false)
          for i = #lines, 1, -1 do
            if lines[i]:match("^##%s+" .. vim.pesc(user_hdr) .. "(%s|$)") then
              header_row = i - 1
              break
            end
          end
        end

        if header_row then
          chat.header_line = header_row + 1
        else
          vim.notify("CodeCompanion debug save: could not locate last prompt", vim.log.levels.WARN)
        end

        chat.cycle = math.max(1, user_turns)
        chat._last_role = user_role_const
        chat.ui.last_role = user_role_const
        chat._turn_in_progress = false
        chat.status = ""
        if chat.builder then
          chat.builder:discard()
          chat.builder.state = {
            last_role = user_role_const,
            block_type = nil,
            current_section_start = nil,
            current_header_line = header_row,
          }
        end
        pcall(function()
          chat:refresh_context()
        end)
        chat.ui:unlock_buf()
        chat.ui.cursor.moved_by_user = false
        chat.ui:follow()
      end
    end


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
