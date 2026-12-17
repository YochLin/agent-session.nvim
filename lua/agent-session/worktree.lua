local uv = vim.uv or vim.loop

local M = {}

---@class AgentSessionWorktree
---@field path string
---@field branch string|nil nil when HEAD is detached

---@param cwd string
---@param args string[]
---@return boolean ok, string output stdout and stderr, trimmed
local function git(cwd, args)
  if vim.fn.executable("git") == 0 then
    return false, "git not found"
  end
  local out = vim.fn.system(vim.list_extend({ "git", "-C", cwd }, args))
  return vim.v.shell_error == 0, vim.trim(out)
end

---@param path string
---@param root string
---@return boolean
local function is_inside(path, root)
  path, root = uv.fs_realpath(path) or path, uv.fs_realpath(root) or root
  return path == root or vim.startswith(path, root .. "/")
end

---All worktrees of the repo at `cwd`. The first entry is always the main checkout.
---@param cwd string
---@return AgentSessionWorktree[]|nil worktrees, string|nil err
local function list(cwd)
  local ok, out = git(cwd, { "worktree", "list", "--porcelain" })
  if not ok then
    return nil, out
  end
  local trees = {}
  for _, line in ipairs(vim.split(out, "\n", { plain = true })) do
    local path = line:match("^worktree (.+)$")
    if path then
      table.insert(trees, { path = path })
    elseif #trees > 0 then
      trees[#trees].branch = trees[#trees].branch or line:match("^branch refs/heads/(.+)$")
    end
  end
  if #trees == 0 then
    return nil, "could not locate the main checkout"
  end
  return trees
end

---Get a worktree for `branch`: reuse the linked one that has it checked out, else create it at
---`<main checkout>.worktrees/<branch>`. A new branch starts from the current HEAD.
---ponytail: synchronous, so a huge checkout blocks the UI; use jobstart if that hurts
---@param branch string
---@return string|nil path, string|nil err
function M.ensure(branch)
  local cwd = vim.fn.getcwd()
  local trees, list_err = list(cwd)
  if not trees then
    return nil, list_err
  end

  -- The main checkout is never reused: the point is isolation, and git itself rejects a
  -- branch that is checked out there.
  for i = 2, #trees do
    if trees[i].branch == branch and vim.fn.isdirectory(trees[i].path) == 1 then
      return trees[i].path
    end
  end

  local target = trees[1].path .. ".worktrees/" .. branch
  local exists = git(cwd, { "show-ref", "--verify", "--quiet", "refs/heads/" .. branch })
  local added, err =
    git(cwd, exists and { "worktree", "add", target, branch } or { "worktree", "add", "-b", branch, target, "HEAD" })
  if not added then
    return nil, err
  end
  return target
end

---Linked worktrees of the repo at `cwd` that neither Neovim nor a session is working in
---@param cwd string
---@param ignore_id? string Session ID that does not count as a user
---@return AgentSessionWorktree[] unused, string|nil main Main checkout, nil if `cwd` is not in a repo
---@return string|nil err
function M.unused(cwd, ignore_id)
  local trees, err = list(cwd)
  if not trees then
    return {}, nil, err
  end
  local used = { vim.fn.getcwd(), vim.fn.getcwd(-1, -1) }
  for id, s in pairs(require("agent-session.session").get_all()) do
    if id ~= ignore_id then
      table.insert(used, s.cwd)
    end
  end

  local unused = {}
  for i = 2, #trees do
    local busy = false
    for _, dir in ipairs(used) do
      busy = busy or is_inside(dir, trees[i].path)
    end
    if not busy then
      table.insert(unused, trees[i])
    end
  end
  return unused, trees[1].path
end

---The worktree that only this session works in, if any
---@param session Session
---@return AgentSessionWorktree|nil tree, string|nil main
function M.owned_by(session)
  local unused, main = M.unused(session.cwd, session.id)
  for _, tree in ipairs(unused) do
    if is_inside(session.cwd, tree.path) then
      return tree, main
    end
  end
end

---Remove a worktree; its branch is kept. Without `force` this refuses when work would be lost.
---@param main string Main checkout
---@param path string
---@param force? boolean
---@return boolean ok, string|nil err
function M.remove(main, path, force)
  if not force then
    -- git only checks for uncommitted files, not for commits made on a detached HEAD
    local ok, out = git(path, { "rev-list", "-1", "HEAD", "--not", "--branches", "--tags", "--remotes" })
    if ok and out ~= "" then
      return false, "HEAD is detached and has commits that are on no branch"
    end
  end
  local ok, err = git(main, vim.list_extend({ "worktree", "remove" }, force and { "--force", path } or { path }))
  return ok, not ok and err or nil
end

return M
