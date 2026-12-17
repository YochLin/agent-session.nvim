# agent-session.nvim

Run Claude Code, Codex, Gemini, and other agent CLIs side by side in Neovim.

https://github.com/user-attachments/assets/a547a3ce-c8b9-4174-9ab8-814efc79f08b

## Features

- Session status (running, idle, stopped) in a tab bar, sidebar, and statusline
- Desktop notification when a hidden session goes idle or exits
- Pipe one session's output into another
- Send `@file` or `@file:line` references from a buffer or visual selection
- Run each agent in its own git worktree
- Restore sessions after restarting Neovim
- Name sessions automatically from their first prompt
- Zoom a session between a side split and a large float
- Add custom agents, icons, colors, and Lua hooks for session events

Full documentation: [doc/agent-session.txt](doc/agent-session.txt), or `:help agent-session` in Neovim.

## Requirements

- Neovim 0.9+
- At least one agent CLI on your `$PATH`
- A [Nerd Font](https://www.nerdfonts.com/) for agent icons (optional)
- [lobe-icons-font](https://github.com/hschne/lobe-icons-font) with `icon_set = "lobe"` for real brand logos (optional, see `:help agent-session-agents`)

## Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "YochLin/agent-session.nvim",
  event = "VeryLazy",
  opts = {},
  keys = {
    { "<leader>at", "<cmd>AgentSessionToggle<cr>", mode = { "n", "t" }, desc = "Toggle agent window" },
    { "<leader>ae", "<cmd>AgentSessionSidebar<cr>", mode = { "n", "t" }, desc = "Toggle agent sidebar" },
    { "<leader>aa", "<cmd>AgentSessionSelectAgent<cr>", desc = "Launch agent" },
    { "<leader>aw", "<cmd>AgentSessionWorktree<cr>", desc = "Launch agent in a worktree" },
    { "<leader>ap", "<cmd>AgentSessionPrompt<cr>", desc = "Send prompt" },
    { "<leader>as", "<cmd>AgentSessionSendLine<cr>", mode = { "n", "v" }, desc = "Send line or selection" },
  },
}
```

No keymaps are set globally unless you add them.

## Usage

Start two agents, then hand the plan from one to the other:

```vim
:AgentSessionNew architect claude
:AgentSessionNew coder codex
" ask architect for a plan, then:
:AgentSessionPipe architect coder Implement step 1 of this plan
```

Common commands:

| Command | Description |
| :--- | :--- |
| `:AgentSessionNew [name] [agent]` | Start a session |
| `:AgentSessionToggle` | Show or hide the session window |
| `:AgentSessionSidebar` | Show or hide the session list |
| `:AgentSessionPrompt [target] [prompt]` | Send a prompt to a session |
| `:AgentSessionPipe [source] [target] [instruction]` | Send one session's output to another |
| `:AgentSessionSendLine` | Send `@file:line`, or the selected range, to the current session |
| `:AgentSessionWorktree [branch] [agent]` | Start an agent in its own git worktree |
| `:AgentSessionRestore` | Restore this project's saved sessions |

In a session window, press `<C-\><C-\>` to enter normal mode. Then:

| Key | Action |
| :--- | :--- |
| `]a` / `[a` | Next / previous session |
| `z` | Toggle zoom |
| `R` | Rename session |
| `q` | Hide window |

The sidebar has its own keys to launch, rename, prompt, pipe, and delete sessions. See `:help agent-session-keymaps` for those and `:help agent-session-commands` for every command.

### Worktrees

`:AgentSessionWorktree fix-login claude` creates the branch `fix-login` from `HEAD`, checks it out in `../<repo>.worktrees/fix-login`, and starts Claude there. An existing branch or worktree is reused. Uncommitted changes and ignored files such as `.env` are not copied.

When you delete the session, you can keep or remove the worktree. Removing it keeps the branch but deletes ignored files in the worktree. Use `:AgentSessionWorktreeClean` to remove worktrees that no session is using.

### Restoring sessions

Open sessions are saved per project. When you start Neovim in the same directory, it asks whether to restore them. `claude`, `codex`, and `agy` resume their conversations; other agents start a new one.

## Configuration

Common options, shown with their defaults except for the custom agent:

```lua
opts = {
  default_agent = "claude",
  agents = {
    opus = { cmd = "claude", args = { "--model", "opus" } }, -- :AgentSessionNew opus
  },
  ui = {
    position = "vsplit", -- "float" | "split" | "vsplit"
    width = 0.35,
  },
  notifications = { enabled = true },
  persist = { auto_restore = "ask" }, -- "ask" | true | false
}
```

Claude Code, Codex, Gemini, Copilot, Aider, Kimi, and DeepSeek are among the preconfigured agents. Any other command on your `$PATH` works by name.

More in the help file:

- `:help agent-session-config`: all options, including notifications, auto-titles, hooks, and global keymaps
- `:help agent-session-agents`: custom agents, icons, and colors
- `:help agent-session-restore`: making a custom agent resumable
- `:help agent-session-statusline`: lualine, Heirline, and AstroNvim
- `:help agent-session-api`: Lua functions

## Development

```bash
nvim -u tests/minimal_init.lua   # sandbox that loads this checkout
stylua .                         # format
```

## License

[MIT](LICENSE)
