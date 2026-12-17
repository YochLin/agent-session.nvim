-- Run with: nvim --clean --headless -l tests/worktree_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local tmp = vim.fn.resolve(vim.fn.tempname())
local repo = tmp .. "/repo"
vim.fn.mkdir(repo, "p")
local function git(...)
  local out = vim.fn.system({ "git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@t", ... })
  assert(vim.v.shell_error == 0, out)
  return vim.trim(out)
end
git("init", "-q", "-b", "main")
git("commit", "-q", "--allow-empty", "-m", "init")
git("branch", "existing")
vim.cmd.cd(repo)

local agent = require("agent-session")
agent.setup({
  session_dir = tmp .. "/data",
  agents = { sh = { cmd = "sh" } },
  notifications = { enabled = false },
  persist = { auto_restore = false },
})
vim.cmd("runtime plugin/agent-session.lua")
local notes = {}
vim.notify = function(msg)
  table.insert(notes, msg)
end
local function count()
  return vim.tbl_count(agent.session.get_all())
end

-- new branch, through the command; the process really runs inside the worktree
vim.cmd("AgentSessionWorktree feat/login sh")
local s = agent.session.get_current()
assert(s.name == "feat/login" and s.cwd == repo .. ".worktrees/feat/login", vim.inspect(notes))
assert(vim.fn.system({ "git", "-C", s.cwd, "branch", "--show-current" }) == "feat/login\n")
vim.fn.chansend(s.job_id, "pwd > where\n")
assert(vim.wait(3000, function()
  return vim.fn.getfsize(s.cwd .. "/where") > 0
end))
assert(vim.fn.readfile(s.cwd .. "/where")[1] == s.cwd)

-- same branch again reuses the worktree; also from inside a linked worktree
vim.cmd.cd(s.cwd)
agent.new_worktree_session("feat/login", "sh")
assert(agent.session.get_current().cwd == s.cwd and agent.session.get_current().name == "feat/login-2")
agent.new_worktree_session("existing", "sh")
assert(agent.session.get_current().cwd == repo .. ".worktrees/existing", vim.inspect(notes))
vim.cmd.cd(repo)

-- rejected: branch of the main checkout, invalid names. No session is started.
local n = count()
for _, bad in ipairs({ "main", "../escape", "-f" }) do
  agent.new_worktree_session(bad, "sh")
  assert(count() == n and notes[#notes]:find("Failed to create worktree"), bad)
end
assert(vim.fn.isdirectory(tmp .. "/escape") == 0)

-- lone agent name prompts for the branch; spaces become dashes; cancel does nothing; empty = auto
local answer
vim.ui.input = function(_, cb)
  cb(answer)
end
agent.new_worktree_session("sh")
assert(count() == n)
answer = "fix the bug"
agent.new_worktree_session("sh")
assert(agent.session.get_current().name == "fix-the-bug")
answer = ""
agent.new_worktree_session("sh")
assert(agent.session.get_current().name:find("^agent%-%d+%-%d+$"))

-- cancelling the agent picker leaves no branch behind
vim.ui.select = function(_, _, cb)
  cb(nil)
end
agent.new_worktree_session("orphan")
assert(git("branch", "--list", "orphan") == "")

-- restoring a session whose worktree is gone must not start it in the main checkout
n = count()
local persist = require("agent-session.persist")
persist.put_back({ { name = "gone", agent = "sh", cwd = tmp .. "/gone" } })
agent.restore_sessions({ open = false })
assert(count() == n and #persist.get_pending() == 1, vim.inspect(notes))

-- cleanup. `pick` answers successive vim.ui.select calls by label prefix; nil dismisses.
local pick, offered
vim.ui.select = function(items, opts, cb)
  offered = vim.tbl_map(opts.format_item or tostring, items)
  local want = table.remove(pick, 1)
  for i, label in ipairs(offered) do
    if want and vim.startswith(label, want) then
      return cb(items[i], i)
    end
  end
  cb(nil)
end
local function delete(name, ...)
  pick, offered = { ... }, nil
  agent.delete_session(name)
  assert(#pick == 0, "fewer questions than expected for " .. name)
end
local function exists(branch)
  return vim.fn.isdirectory(repo .. ".worktrees/" .. branch) == 1
end

-- shared with another session: no question, worktree stays
delete("feat/login-2")
assert(not offered and exists("feat/login"))
-- dismissed: session and worktree stay
pick = {}
agent.delete_session("feat/login")
assert(offered and agent.session.find("feat/login") and exists("feat/login"))
-- uncommitted file ("where"): asks again, and keeping it is respected
delete("feat/login", "Remove", "Keep")
assert(not agent.session.find("feat/login") and vim.fn.filereadable(repo .. ".worktrees/feat/login/where") == 1)
-- clean worktree: removed right away while the agent was running, branch kept
delete("fix-the-bug", "Remove")
assert(not exists("fix-the-bug") and git("branch", "--list", "fix-the-bug") ~= "", vim.inspect(notes))
delete("existing", "Keep")
assert(exists("existing"))

-- the clean command lists only worktrees without a session, and never the main checkout
pick = { "feat/login", "Force" }
agent.new_worktree_session("busy", "sh")
vim.cmd("AgentSessionWorktreeClean")
assert(not exists("feat/login") and git("branch", "--list", "feat/login") ~= "", vim.inspect(notes))
pick = {}
vim.cmd("AgentSessionWorktreeClean")
assert(#offered == 1 and vim.startswith(offered[1], "existing"), vim.inspect(offered))

-- commits on a detached HEAD would be lost: asks again
local existing = repo .. ".worktrees/existing"
git("-C", existing, "checkout", "-q", "--detach")
git("-C", existing, "commit", "-q", "--allow-empty", "-m", "detached")
pick = { "(detached)", "Keep" }
vim.cmd("AgentSessionWorktreeClean")
assert(#pick == 0 and exists("existing"))

-- a plain session in the main checkout, or in the worktree Neovim itself is in: no question
agent.new_session("plain", "sh")
delete("plain")
assert(not offered)
vim.cmd.cd(existing)
agent.new_session("plain", "sh")
delete("plain")
assert(not offered and exists("existing"))
vim.cmd.cd(repo)

-- sidebar `d`: one question for a worktree session, the old Yes/No for a plain one
agent.new_session("plain", "sh")
local sidebar = require("agent-session.sidebar")
sidebar.open()
local function press_d(name)
  vim.api.nvim_set_current_win(sidebar._win)
  assert(vim.fn.search(name, "w") > 0)
  vim.api.nvim_feedkeys("d", "xt", false)
end
pick = { "Yes" }
press_d("plain")
assert(not agent.session.find("plain"))
pick = { "Remove" }
press_d("busy")
assert(not agent.session.find("busy") and not exists("busy"), vim.inspect(notes))

-- sidebar `W` opens the clean picker
pick, offered = {}, nil
vim.api.nvim_set_current_win(sidebar._win)
vim.api.nvim_feedkeys("W", "xt", false)
assert(offered and vim.startswith(offered[1], "(detached)"), vim.inspect(offered))

for id in pairs(agent.session.get_all()) do
  agent.session.delete(id)
end
vim.fn.delete(tmp, "rf")
print("OK")
vim.cmd("qa!")
