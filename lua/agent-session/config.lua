---@class AgentSessionConfig
---@field session_dir? string Directory to save session metadata and logs
---@field default_agent? string Default agent type (e.g. "claude", "custom")
---@field agents? table<string, AgentDefinition> Pre-configured agent commands & options
---@field icon_set? "nerd"|"lobe" Default agent icons: Nerd Font glyphs, or real brand logos from the lobe-icons font (default: "nerd")
---@field agent_icons? table<string, string> Icon mappings per agent CLI type (e.g. { claude = "✻", agy = "" })
---@field agent_colors? table<string, string> Brand color per agent CLI, used to highlight its icon (e.g. { claude = "#d97757" })
---@field keymaps? AgentSessionKeymapsConfig Global keymaps working seamlessly across normal & terminal mode
---@field ui? AgentSessionUIConfig UI appearance and behavior
---@field spinner? AgentSessionSpinnerConfig Animated spinner settings
---@field hooks? table<string, fun(session: table)> Lifecycle hooks
---@field notify_on_idle? boolean Notify when a background session transitions to idle (default: true)
---@field notify_on_exit? boolean Notify when a background session exits (default: true)
---@field notifications? AgentSessionNotificationConfig Notification settings
---@field persist? AgentSessionPersistConfig Save open sessions per project and restore them after a restart
---@field auto_title? AgentSessionAutoTitleConfig Name unnamed sessions after their first prompt

---@class AgentSessionAutoTitleConfig
---@field enabled? boolean Rename unnamed sessions after their first prompt (default: true)
---@field max_length? number Truncate the title to this many characters (default: 24)
---@field format? fun(prompt: string, session: Session): string|nil Build the title yourself; return nil to use the default

---@class AgentSessionKeymapsConfig
---@field toggle? string|false Global shortcut to toggle session window (modes: n, t)
---@field zoom? string|false Global shortcut to toggle zoom / full screen (modes: n, t)
---@field sidebar? string|false Global shortcut to toggle sidebar explorer (modes: n, t)
---@field next? string|false Global shortcut to cycle to next session (modes: n, t)
---@field prev? string|false Global shortcut to cycle to previous session (modes: n, t)

---@class AgentSessionSpinnerConfig
---@field enabled? boolean Enable animated spinner for running sessions (default: true)
---@field interval? number Milliseconds between animation frames (default: 80)
---@field frames? string[] Animation frame characters

---@class AgentSessionNotificationConfig
---@field enabled? boolean Enable/disable all notifications (default: true)
---@field on_idle? boolean Notify when a background session transitions to idle (default: true)
---@field on_exit? boolean Notify when a background session exits (default: true)
---@field idle_delay? number Milliseconds session must remain continuously idle before notifying (default: 2000)
---@field cooldown? number Minimum milliseconds between consecutive notifications for the same session (default: 4000)
---@field unfocused_only? boolean Only send desktop notifications when session is unfocused or Neovim is in background (default: true)
---@field terminal? boolean|"auto"|"osc777"|"osc9" Send desktop notifications to host terminal (e.g. Warp, WezTerm, Ghostty, iTerm2) via OSC sequence (default: "auto")
---@field system? boolean|"auto" Send OS-native desktop notification (macOS osascript, Linux notify-send) (default: "auto", used as fallback when terminal OSC unsupported)
---@field idle_message? string|fun(session: Session):string Custom message template or function for idle notifications
---@field exit_message? string|fun(session: Session):string Custom message template or function for process exit notifications

---@class AgentDefinition
---@field cmd string|string[] Base command or function to launch agent
---@field env? table<string, string> Environment variables
---@field args? string[] Additional CLI arguments
---@field color? string Brand color for this agent's icon (hex, e.g. "#d97757")
---@field resume? AgentResumeConfig|false How to resume this agent's conversation after a Neovim restart (false disables)
---@field icon? string Icon or logo symbol for this agent CLI (e.g. "✻", "", "󰋙")

---@class AgentResumeConfig
---@field assign? fun(id: string): string[] Args that pin a pre-generated UUID as the conversation ID at launch
---@field args? fun(id: string): string[] Args that resume the conversation with the given ID
---@field exists? fun(id: string, session: Session): boolean Whether a pre-assigned ID has a real conversation yet (only resumable IDs are saved)
---@field discover? "codex"|"agy"|fun(session: Session, claimed: table<string, boolean>): string|nil Strategy to find the conversation ID after the first submit (for CLIs that cannot pin an ID)

---@class AgentSessionPersistConfig
---@field enabled? boolean Save open sessions per project and allow restoring them (default: true)
---@field auto_restore? "ask"|boolean On startup with saved sessions: "ask" (prompt), true (restore silently), false (do nothing; use :AgentSessionRestore)
---@field max_age_days? number Delete saved files of other projects untouched for this many days (default: 30, 0 disables)

---@class AgentSessionTerminalMappingsConfig
---@field enabled? boolean Enable buffer-local terminal mode escape keymap (default: true)
---@field escape? string|false Key to exit terminal mode back to normal mode (default: "<C-\\><C-\\>")

---@class AgentSessionUIConfig
---@field width? number Default width (0-1 float or integer)
---@field height? number Default height (0-1 float or integer)
---@field float_width? number Center float/zoom width (0-1 float or integer, default: 0.85)
---@field float_height? number Center float/zoom height (0-1 float or integer, default: 0.85)
---@field split_width? number Side split width (0-1 float or integer, default: 0.35)
---@field split_height? number Bottom split height (0-1 float or integer, default: 0.30)
---@field border? string Border style ("rounded", "single", "double", "solid", "shadow", "none")
---@field title? string Title for session window
---@field position? "float"|"split"|"vsplit" Window position
---@field tabbar? boolean Show session tab bar at top of window (default: true)
---@field restore_view? boolean Preserve scroll position and cursor line when switching sessions (default: true)
---@field terminal_mappings? AgentSessionTerminalMappingsConfig Terminal mode keymaps configuration

local M = {}

---@type AgentSessionConfig
M.defaults = {
  session_dir = vim.fn.stdpath("data") .. "/agent-sessions",
  default_agent = "claude",
  icon_set = "nerd", -- "lobe" uses real brand logos, requires the lobe-icons font
  agent_icons = {
    -- Anthropic
    claude = "✻",
    -- Google Antigravity & Gemini
    agy = "",
    antigravity = "",
    gemini = "󰫢",
    -- OpenAI
    codex = "󰋙",
    chatgpt = "󰋙",
    openai = "󰋙",
    -- DeepSeek
    dsh = "🐋",
    deepseek = "🐋",
    -- Pi / Oh My Pi Agent
    pi = "π",
    omp = "π",
    ["oh-my-pi"] = "π",
    -- Moonshot AI / Kimi
    kimi = "🌙",
    moonshot = "🌙",
    -- GitHub Copilot
    copilot = "",
    -- Aider
    aider = "🤖",
    -- Qwen
    qwen = "󰋘",
    -- Atlassian Rovo
    rovo = "◆",
    -- Shell
    sh = "",
    bash = "",
    zsh = "",
  },
  -- Brand colors used to highlight each agent's icon. Official where the vendor
  -- publishes one, eyeballed from the logo otherwise; override any of them in setup().
  agent_colors = {
    claude = "#d97757",
    agy = "#a78bfa",
    antigravity = "#a78bfa",
    gemini = "#4285f4",
    codex = "#10a37f",
    chatgpt = "#10a37f",
    openai = "#10a37f",
    dsh = "#4d6bfe",
    deepseek = "#4d6bfe",
    pi = "#f2a73b",
    omp = "#f2a73b",
    ["oh-my-pi"] = "#f2a73b",
    kimi = "#7c5cff",
    moonshot = "#7c5cff",
    copilot = "#8957e5",
    aider = "#14b8a6",
    qwen = "#615ced",
    rovo = "#388bff",
    sh = "#6272a4",
    bash = "#6272a4",
    zsh = "#6272a4",
  },
  agents = {
    claude = {
      cmd = "claude",
      args = {},
      env = {},
      resume = {
        assign = function(id)
          return { "--session-id", id }
        end,
        args = function(id)
          return { "--resume", id }
        end,
        exists = function(id)
          local dir = vim.env.CLAUDE_CONFIG_DIR or (vim.env.HOME .. "/.claude")
          return vim.fn.glob(dir .. "/projects/*/" .. id .. ".jsonl") ~= ""
        end,
      },
    },
    agy = {
      cmd = "agy",
      args = {},
      env = {},
      resume = {
        discover = "agy",
        args = function(id)
          return { "--conversation", id }
        end,
        exists = function(id)
          local home = (vim.env.HOME or "~") .. "/.gemini/antigravity-cli"
          local uv = vim.uv or vim.loop
          return uv.fs_stat(home .. "/conversations/" .. id .. ".db") ~= nil
        end,
      },
    },
    codex = {
      cmd = "codex",
      args = {},
      env = {},
      resume = {
        discover = "codex",
        args = function(id)
          return { "resume", id }
        end,
      },
    },
    gemini = {
      cmd = "gemini",
      args = {},
      env = {},
    },
    dsh = {
      cmd = "dsh",
      args = {},
      env = {},
    },
    deepseek = {
      cmd = "deepseek",
      args = {},
      env = {},
    },
    pi = {
      cmd = "pi",
      args = {},
      env = {},
    },
    omp = {
      cmd = "omp",
      args = {},
      env = {},
    },
    kimi = {
      cmd = "kimi",
      args = {},
      env = {},
    },
    copilot = {
      cmd = "copilot",
      args = {},
      env = {},
    },
    aider = {
      cmd = "aider",
      args = {},
      env = {},
    },
    rovo = {
      cmd = "rovo",
      args = {},
      env = {},
    },
    sh = {
      cmd = vim.o.shell,
      args = {},
      env = {},
    },
  },
  ui = {
    position = "vsplit", -- "float", "split", "vsplit"
    width = 0.35,
    height = 0.8,
    float_width = 0.85, -- Width when in float / zoom mode
    float_height = 0.85, -- Height when in float / zoom mode
    border = "rounded",
    title = " Agent Session ",
    tabbar = true, -- Show session tab bar at top of window
    restore_view = true, -- Preserve scroll position and normal/terminal mode across session switches
    terminal_mappings = {
      enabled = true,
      escape = "<C-\\><C-\\>", -- Double Ctrl-\ to exit terminal mode back to normal mode safely
    },
  },
  sidebar = {
    position = "auto", -- "auto" (bottom-left under neo-tree if open, else left), "left", "bottom-left"
    width = 0.20, -- percentage (0.20 = 20% width) or fixed columns (e.g. 30)
    height = 0.35, -- percentage (0.35 = 35% height) or fixed lines (e.g. 12)
  },
  spinner = {
    enabled = true,
    interval = 80, -- ms between frames
    frames = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" },
  },
  idle_timeout = 1500, -- Milliseconds of silence before marking session as idle
  notify_on_idle = true, -- Notify when a background session transitions to idle
  notify_on_exit = true, -- Notify when a background session process exits
  notifications = {
    enabled = true,
    on_idle = true,
    on_exit = true,
    idle_delay = 2000, -- Milliseconds session must remain continuously idle before notifying (avoids subagent/tool pause flickers)
    cooldown = 4000, -- Minimum ms between consecutive notifications for the same session
    unfocused_only = true, -- Only notify when session is unfocused or Neovim is in the background
    terminal = "auto", -- "auto" (detects WarpTerminal, WezTerm, Ghostty, iTerm2), true, "osc777", "osc9", or false
    system = "auto", -- "auto" (fallback to osascript/notify-send if terminal OSC unsupported), true, or false
  },
  status_icons = {
    running = "⚡",
    idle = "●",
    stopped = "○",
  },
  hooks = {
    on_session_start = nil,
    on_session_exit = nil,
    on_status_change = nil, -- function(session, new_status, old_status)
  },
  persist = {
    enabled = true, -- Save open sessions per project (cwd at startup) under session_dir/projects
    auto_restore = "ask", -- "ask" (prompt on startup), true (restore silently), false (manual :AgentSessionRestore)
    max_age_days = 30, -- Prune saved files of other projects untouched for this long (0 disables)
  },
  auto_title = {
    enabled = true, -- Rename sessions started without a name after their first prompt
    max_length = 24, -- Truncate the title to this many characters
    format = nil, -- function(prompt, session): string|nil, nil falls back to the truncated prompt
  },
}

---@type AgentSessionConfig
M.options = {}

---@type AgentSessionConfig Raw user opts, kept unmerged so per-agent lookups can tell
---an explicit user value from a default that `tbl_deep_extend` merged in underneath it.
M._user = {}

---Setup configuration with user options
---@param opts? AgentSessionConfig
function M.setup(opts)
  M._user = opts or {}
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})

  -- Ensure session directory exists
  if M.options.session_dir and vim.fn.isdirectory(M.options.session_dir) == 0 then
    vim.fn.mkdir(M.options.session_dir, "p")
  end

  return M.options
end

---Get current options
---@return AgentSessionConfig
function M.get()
  if vim.tbl_isempty(M.options) then
    M.options = vim.deepcopy(M.defaults)
  end
  return M.options
end

---Look up a per-agent attribute in one config table, checking the agent definition
---before the flat map. Both are consulted on the raw user table before the defaults,
---so a user's flat map is never shadowed by a default agent definition.
---@param source? AgentSessionConfig
---@param agent_name string
---@param field string Key on the agent definition ("icon", "color")
---@param map string Name of the flat table ("agent_icons", "agent_colors")
---@return string|nil
local function lookup_agent_attr(source, agent_name, field, map)
  if type(source) ~= "table" then
    return nil
  end
  local agent = source.agents and source.agents[agent_name]
  if agent and type(agent[field]) == "string" then
    return agent[field]
  end
  if source[map] and type(source[map][agent_name]) == "string" then
    return source[map][agent_name]
  end
  return nil
end

---Resolve the highlight group coloring an agent's icon, defining it on demand.
---Uses `default = true`, so a colorscheme or user definition of the same group wins.
---@param agent_name? string
---@return string|nil group nil when the agent has no brand color
function M.get_agent_hl(agent_name)
  if not agent_name or agent_name == "" then
    return nil
  end

  local color = lookup_agent_attr(M._user, agent_name, "color", "agent_colors")
    or lookup_agent_attr(M.defaults, agent_name, "color", "agent_colors")

  if type(color) ~= "string" or color == "" then
    return nil
  end

  -- Group names only accept word characters, so "oh-my-pi" becomes "oh_my_pi"
  local group = "AgentSessionAgent" .. agent_name:gsub("%W", "_")
  pcall(vim.api.nvim_set_hl, 0, group, { fg = color, default = true })
  return group
end

---Brand logos from https://github.com/hschne/lobe-icons-font (codepoints are pinned upstream).
---Agents without a logo there fall back to `defaults.agent_icons`.
local lobe_icons = {
  claude = "\u{F4036}",
  agy = "\u{F4015}",
  antigravity = "\u{F4015}",
  gemini = "\u{F406B}",
  codex = "\u{F403E}",
  chatgpt = "\u{F40D0}",
  openai = "\u{F40D0}",
  dsh = "\u{F4055}",
  deepseek = "\u{F4055}",
  pi = "\u{F413E}",
  kimi = "\u{F4092}",
  moonshot = "\u{F40BE}",
  copilot = "\u{F4070}",
  qwen = "\u{F40E8}",
}

---Keywords matched, in order, against agent names that have no icon of their own
---(e.g. "claude-work"). "copilot" must precede "pi", which it contains.
local icon_keywords = {
  "claude",
  "agy",
  "antigravity",
  "deepseek",
  "dsh",
  "copilot",
  "oh-my-pi",
  "omp",
  "pi",
  "kimi",
  "moonshot",
  "codex",
  "chatgpt",
  "openai",
  "gemini",
  "aider",
  "qwen",
  "rovo",
  "bash",
  "zsh",
  "sh",
}

---@param name string
---@return string|nil
local function default_icon(name)
  return M.get().icon_set == "lobe" and lobe_icons[name] or M.defaults.agent_icons[name]
end

---Get the display icon for an agent CLI
---@param agent_name? string
---@return string icon Empty string if no icon found or configured
function M.get_agent_icon(agent_name)
  if not agent_name or agent_name == "" then
    return ""
  end

  -- User's own agents[name].icon, then their agent_icons, then the selected icon set
  local icon = lookup_agent_attr(M._user, agent_name, "icon", "agent_icons") or default_icon(agent_name)
  if icon then
    return icon
  end

  local lower = agent_name:lower()
  for _, keyword in ipairs(icon_keywords) do
    if lower:find(keyword, 1, true) then
      return default_icon(keyword) or ""
    end
  end

  return ""
end

local safe_notification_fallbacks = {
  claude = "✻",
  agy = "🚀",
  antigravity = "🚀",
  codex = "🤖",
  chatgpt = "🤖",
  openai = "🤖",
  gemini = "✨",
  dsh = "🐋",
  deepseek = "🐋",
  pi = "π",
  omp = "π",
  ["oh-my-pi"] = "π",
  kimi = "🌙",
  moonshot = "🌙",
  copilot = "🤖",
  aider = "🤖",
  qwen = "🪙",
  sh = "💻",
  bash = "💻",
  zsh = "💻",
}

---Check if a string contains Unicode Private Use Area (PUA) characters (e.g. Nerd Font glyphs)
---which cannot be rendered by OS system notification fonts (causing question marks [?]).
---@param str string
---@return boolean
function M.is_pua(str)
  if not str or str == "" then
    return false
  end
  for _, ch in ipairs(vim.fn.split(str, "\\zs")) do
    local cp = vim.fn.char2nr(ch)
    if (cp >= 0xE000 and cp <= 0xF8FF) or (cp >= 0xF0000 and cp <= 0x10FFFD) then
      return true
    end
  end
  return false
end

---Get an OS-safe icon for desktop notifications (avoids question mark [?] on macOS / Linux / Windows)
---@param agent_name? string
---@return string
function M.get_notification_icon(agent_name)
  if not agent_name or agent_name == "" then
    return ""
  end

  local opts = M.get()
  local notify_cfg = opts.notifications or {}

  -- 1. Explicit user override in notifications.agent_icons
  if notify_cfg.agent_icons and notify_cfg.agent_icons[agent_name] ~= nil then
    return notify_cfg.agent_icons[agent_name]
  end

  -- 2. Check standard agent icon from config if safe
  local icon = M.get_agent_icon(agent_name)
  if icon ~= "" and not M.is_pua(icon) then
    return icon
  end

  -- 3. Fallback to notification-safe mapping (standard Unicode / emojis)
  local lower = agent_name:lower()
  for name, safe_icon in pairs(safe_notification_fallbacks) do
    if lower == name or lower:find(name, 1, true) then
      return safe_icon
    end
  end

  return "🤖"
end

return M
