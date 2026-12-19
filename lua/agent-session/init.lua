local config = require("agent-session.config")
local session = require("agent-session.session")
local ui = require("agent-session.ui")

local M = {}

---Initialize global keymaps if configured
function M._setup_keymaps()
  local opts = config.get()
  local maps = opts.keymaps or {}
  if maps.toggle then
    vim.keymap.set({ "n", "t" }, maps.toggle, function()
      M.toggle()
    end, { silent = true, desc = "Toggle Agent Session Window" })
  end
  if maps.zoom then
    vim.keymap.set({ "n", "t" }, maps.zoom, function()
      M.toggle_zoom()
    end, { silent = true, desc = "Toggle Center Full / Side View" })
  end
  if maps.sidebar then
    vim.keymap.set({ "n", "t" }, maps.sidebar, function()
      M.toggle_sidebar()
    end, { silent = true, desc = "Toggle Agent Explorer (Sidebar)" })
  end
  if maps.next then
    vim.keymap.set({ "n", "t" }, maps.next, function()
      M.next_session()
    end, { silent = true, desc = "Next Agent Session" })
  end
  if maps.prev then
    vim.keymap.set({ "n", "t" }, maps.prev, function()
      M.prev_session()
    end, { silent = true, desc = "Previous Agent Session" })
  end
end

---Initialize agent-session.nvim with user configuration
---@param opts? AgentSessionConfig
function M.setup(opts)
  config.setup(opts)
  M._setup_keymaps()
  require("agent-session.persist").setup()
end

---Pick a name not used by any live session ("claude-1" -> "claude-1-2")
---@param base string
---@return string
local function unique_session_name(base)
  local function taken(n)
    for _, s in pairs(session.get_all()) do
      if s.name == n then
        return true
      end
    end
    return false
  end
  if not taken(base) then
    return base
  end
  local i = 2
  while taken(base .. "-" .. i) do
    i = i + 1
  end
  return base .. "-" .. i
end

---Relaunch the sessions saved for this project (cwd at startup), resuming each agent's
---conversation when its ID is known
---@param opts? { open?: boolean } open: show the previously current session (default true)
---@return Session[]
function M.restore_sessions(opts)
  opts = opts or {}
  local persist = require("agent-session.persist")
  local pending, current_name = persist.take_pending()
  if #pending == 0 then
    vim.notify("[agent-session] No saved sessions to restore for this project.", vim.log.levels.INFO)
    return {}
  end

  table.sort(pending, function(a, b)
    return (a.created_at or 0) < (b.created_at or 0)
  end)

  local restored, failed, current = {}, {}, nil
  for _, entry in ipairs(pending) do
    local ok, sess
    if entry.cwd and vim.fn.isdirectory(entry.cwd) == 0 then
      -- e.g. a removed worktree: never fall back to running its agent in the main checkout
      ok, sess = false, "directory no longer exists: " .. entry.cwd
    else
      ok, sess = pcall(session.create, unique_session_name(entry.name), entry.agent, {
        cwd = entry.cwd,
        resume_id = entry.agent_session_id,
        created_at = entry.created_at,
      })
    end
    if ok and sess then
      table.insert(restored, sess)
      if entry.name == current_name then
        current = sess
      end
    else
      table.insert(failed, entry)
      vim.notify(
        string.format("[agent-session] Failed to restore '%s': %s", entry.name, tostring(sess)),
        vim.log.levels.ERROR
      )
    end
  end

  if #failed > 0 then
    persist.put_back(failed)
  else
    persist.save()
  end

  current = current or restored[#restored]
  if current then
    if opts.open ~= false then
      ui.open(current)
    else
      session.set_current(current.id)
    end
  end

  vim.notify(string.format("[agent-session] Restored %d session(s).", #restored), vim.log.levels.INFO)
  return restored
end

---Drop the saved sessions for this project without restoring them
function M.discard_saved_sessions()
  require("agent-session.persist").discard_pending()
  vim.notify("[agent-session] Discarded saved sessions for this project.", vim.log.levels.INFO)
end

---Saved (not yet restored) sessions for this project
---@return AgentSessionSavedEntry[]
function M.saved_sessions()
  return require("agent-session.persist").get_pending()
end

---Create a new agent session and open its UI
---@param name? string Session name or agent name
---@param agent_name? string Agent name (e.g. "claude", "agy", "codex")
---@return Session|nil
function M.new_session(name, agent_name)
  local opts = config.get()
  local agents = opts.agents or {}

  -- If single argument passed and it matches a registered agent or executable, treat as agent_name
  if name and not agent_name and (agents[name] ~= nil or vim.fn.executable(name) == 1) then
    agent_name = name
    name = nil
  end

  -- If no arguments provided at all, open interactive agent picker
  if not name and not agent_name then
    ui.select_agent(function(selected_agent)
      local sess = session.create(nil, selected_agent)
      ui.open(sess, { focus_input = true })
    end)
    return nil
  end

  local sess = session.create(name, agent_name)
  ui.open(sess, { focus_input = true })
  return sess
end

---Start an agent in its own git worktree, creating the branch and worktree when needed.
---Asks for whatever is missing; nothing is created if a prompt is cancelled.
---@param branch? string Branch name, also the session name. A lone configured agent name picks the agent instead.
---@param agent_name? string
function M.new_worktree_session(branch, agent_name)
  if branch and not agent_name and (config.get().agents or {})[branch] then
    branch, agent_name = nil, branch
  end

  local function launch(agent)
    local path, err = require("agent-session.worktree").ensure(branch)
    if not path then
      vim.notify("[agent-session] Failed to create worktree: " .. err, vim.log.levels.ERROR)
      return
    end
    local sess = session.create(unique_session_name(branch), agent, { cwd = path })
    ui.open(sess, { focus_input = true })
    vim.notify(string.format("[agent-session] '%s' is working in %s", sess.name, path), vim.log.levels.INFO)
  end

  local function with_branch(input)
    if not input then
      return
    end
    branch = vim.trim(input):gsub("%s+", "-")
    if branch == "" then
      branch = os.date("agent-%m%d-%H%M%S")
    end
    if agent_name then
      launch(agent_name)
    else
      ui.select_agent(launch)
    end
  end

  if branch then
    with_branch(branch)
  else
    vim.ui.input({ prompt = "Worktree branch (empty = auto): " }, with_branch)
  end
end

---Open interactive picker to select an agent
---@param on_select? fun(agent_name: string) Called with the chosen agent instead of the default create+open
function M.select_agent(on_select)
  ui.select_agent(function(selected_agent)
    if on_select then
      on_select(selected_agent)
    else
      local sess = session.create(nil, selected_agent)
      ui.open(sess, { focus_input = true })
    end
  end)
end

---Toggle current session floating/split window
function M.toggle()
  ui.toggle()
end

---Toggle between center full (float) screen and side split view
function M.toggle_zoom()
  ui.toggle_zoom()
end

---Alias for toggle_zoom
M.zoom = M.toggle_zoom
M.toggle_layout = M.toggle_zoom
M.maximize = M.toggle_zoom

---Open session selector picker
function M.list_sessions()
  ui.select_session(function(sess)
    ui.open(sess)
  end)
end

---Cycle to next or previous agent session
---@param direction? 1|-1 Direction to cycle (1 for next, -1 for previous)
---@param opts? { stay_in_normal?: boolean, focus_input?: boolean, notify?: boolean }
---@return Session|nil
function M.cycle_session(direction, opts)
  direction = direction or 1
  opts = opts or {}
  session.sync_all()

  local list = session.get_ordered()
  if #list == 0 then
    vim.notify("[agent-session] No active sessions found. Create one with :AgentSessionNew", vim.log.levels.WARN)
    return nil
  end

  if #list == 1 then
    local single = list[1]
    ui.open(single, opts)
    if opts.notify == true then
      vim.notify(
        string.format("[agent-session] Active session: '%s' (%s) [1/1]", single.name, single.agent),
        vim.log.levels.INFO
      )
    end
    return single
  end

  -- Determine current session index
  local cur = session.get_current()
  local cur_idx = 1
  if cur then
    for i, s in ipairs(list) do
      if s.id == cur.id then
        cur_idx = i
        break
      end
    end
  end

  local count = #list
  local next_idx
  if direction >= 0 then
    next_idx = (cur_idx % count) + 1
  else
    next_idx = ((cur_idx - 2 + count) % count) + 1
  end

  local target = list[next_idx]
  ui.open(target, opts)

  if opts.notify == true then
    local cfg = config.get()
    local icons = cfg.status_icons or { running = "⚡", idle = "●", stopped = "○" }
    local icon = icons[target.status] or ""
    local agent_icon = config.get_agent_icon(target.agent)
    local agent_label = agent_icon ~= "" and (agent_icon .. " " .. target.agent) or target.agent
    vim.notify(
      string.format(
        "[agent-session] Switched to '%s' [%s %s] (%s) (%d/%d)",
        target.name,
        icon,
        target.status,
        agent_label,
        next_idx,
        count
      ),
      vim.log.levels.INFO
    )
  end

  return target
end

---Switch to the next agent session
---@param opts? { stay_in_normal?: boolean, focus_input?: boolean, notify?: boolean }
---@return Session|nil
function M.next_session(opts)
  return M.cycle_session(1, opts)
end

---Switch to the previous agent session
---@param opts? { stay_in_normal?: boolean, focus_input?: boolean, notify?: boolean }
---@return Session|nil
function M.prev_session(opts)
  return M.cycle_session(-1, opts)
end

---Switch directly to the agent session at the given 1-based index (e.g. from tab bar number)
---@param index integer
---@param opts? { stay_in_normal?: boolean, focus_input?: boolean, notify?: boolean }
---@return Session|nil
function M.goto_session(index, opts)
  opts = opts or {}
  session.sync_all()
  local list = session.get_ordered()
  if #list == 0 then
    vim.notify("[agent-session] No active sessions found. Create one with :AgentSessionNew", vim.log.levels.WARN)
    return nil
  end

  if not list[index] then
    vim.notify(
      string.format("[agent-session] No session at index %d (active sessions: %d)", index, #list),
      vim.log.levels.WARN
    )
    return nil
  end

  local target = list[index]
  ui.open(target, opts)

  if opts.notify == true then
    local cfg = config.get()
    local icons = cfg.status_icons or { running = "⚡", idle = "●", stopped = "○" }
    local icon = icons[target.status] or ""
    local agent_icon = config.get_agent_icon(target.agent)
    local agent_label = agent_icon ~= "" and (agent_icon .. " " .. target.agent) or target.agent
    vim.notify(
      string.format(
        "[agent-session] Switched to '%s' [%s %s] (%s) (%d/%d)",
        target.name,
        icon,
        target.status,
        agent_label,
        index,
        #list
      ),
      vim.log.levels.INFO
    )
  end

  return target
end

---Send prompt / command text to active session
---@param text string
function M.send(text)
  local cur = session.get_current()
  if cur then
    session.send_text(cur.id, text)
  else
    vim.notify("[agent-session] No active session to send text to", vim.log.levels.WARN)
  end
end

---Send prompt / command text to a specific session (by name or ID) or choose via interactive picker
---@param target? string Session name or ID (or nil to pick interactively)
---@param text? string Prompt text to send (or nil to prompt via vim.ui.input)
---@param opts? { open?: boolean } Whether to open/focus the target session window
function M.prompt_session(target, text, opts)
  opts = opts or {}
  local all = session.get_all()
  if vim.tbl_isempty(all) then
    vim.notify("[agent-session] No active sessions found. Create one with :AgentSessionNew", vim.log.levels.WARN)
    return
  end

  local function send_to_session(sess, prompt_text)
    if not prompt_text or vim.trim(prompt_text) == "" then
      vim.ui.input({
        prompt = string.format("Prompt for '%s' (%s): ", sess.name, sess.agent),
      }, function(input)
        if input and vim.trim(input) ~= "" then
          session.send_text(sess.id, input, true)
          vim.notify(
            string.format("[agent-session] Sent prompt to '%s' (%s)", sess.name, sess.agent),
            vim.log.levels.INFO
          )
          if opts.open then
            ui.open(sess, { focus_input = true })
          end
        end
      end)
    else
      session.send_text(sess.id, prompt_text, true)
      vim.notify(string.format("[agent-session] Sent prompt to '%s' (%s)", sess.name, sess.agent), vim.log.levels.INFO)
      if opts.open then
        ui.open(sess, { focus_input = true })
      end
    end
  end

  if target and vim.trim(target) ~= "" then
    local sess = session.find(vim.trim(target))
    if not sess then
      vim.notify("[agent-session] Session not found: " .. target, vim.log.levels.ERROR)
      return
    end
    send_to_session(sess, text)
  else
    ui.select_session(function(sess)
      send_to_session(sess, text)
    end, "Select Target Session to Prompt:")
  end
end

---Alias for prompt_session
M.send_to = M.prompt_session

---@return string|nil path Current buffer's relative path, or nil + notifies on failure
local function get_current_buffer_path()
  local path = vim.fn.expand("%:.")
  if path == "" then
    vim.notify("[agent-session] Current buffer has no file path", vim.log.levels.WARN)
    return nil
  end
  return path
end

---Get visual selection or cursor line range
---@param line1? integer
---@param line2? integer
---@return integer, integer
local function resolve_line_range(line1, line2)
  if not line1 then
    local mode = vim.fn.mode()
    if mode == "v" or mode == "V" or mode == "\22" then
      line1, line2 = vim.fn.line("v"), vim.fn.line(".")
      if line1 > line2 then
        line1, line2 = line2, line1
      end
      vim.cmd("normal! \27") -- leave visual mode
    else
      line1 = vim.fn.line(".")
    end
  end
  return line1, line2 or line1
end

---Send a `@file:line` (or `@file:start-end` for a visual range) reference to the active session
---@param line1? integer Start line (defaults to current line, or the live visual selection)
---@param line2? integer End line (defaults to line1)
function M.send_line_ref(line1, line2)
  local cur = session.get_current()
  if not cur then
    vim.notify("[agent-session] No active session to send to", vim.log.levels.WARN)
    return
  end

  local path = get_current_buffer_path()
  if not path then
    return
  end

  line1, line2 = resolve_line_range(line1, line2)
  local ref = line1 == line2 and string.format("@%s:%d", path, line1) or string.format("@%s:%d-%d", path, line1, line2)

  session.send_text(cur.id, ref .. " ", false)
  ui.open(cur, { focus_input = true })
end

---Send a `@file:line` (or `@file:start-end` for a visual range) reference to a chosen target session
---@param target? string Session name or ID (or nil to pick interactively)
---@param line1? integer Start line
---@param line2? integer End line
function M.send_line_ref_to(target, line1, line2)
  local path = get_current_buffer_path()
  if not path then
    return
  end

  line1, line2 = resolve_line_range(line1, line2)
  local ref = line1 == line2 and string.format("@%s:%d", path, line1) or string.format("@%s:%d-%d", path, line1, line2)

  local function send_ref_to_session(sess)
    session.send_text(sess.id, ref .. " ", false)
    ui.open(sess, { focus_input = true })
  end

  if target and vim.trim(target) ~= "" then
    local sess = session.find(vim.trim(target))
    if not sess then
      vim.notify("[agent-session] Session not found: " .. target, vim.log.levels.ERROR)
      return
    end
    send_ref_to_session(sess)
  else
    ui.select_session(function(sess)
      send_ref_to_session(sess)
    end, "Select Target Session for Line Reference:")
  end
end

---Send a `@file` reference for the whole current buffer to the active session's input
function M.send_file_ref()
  local cur = session.get_current()
  if not cur then
    vim.notify("[agent-session] No active session to send to", vim.log.levels.WARN)
    return
  end

  local path = get_current_buffer_path()
  if not path then
    return
  end

  session.send_text(cur.id, "@" .. path .. " ", false)
  ui.open(cur, { focus_input = true })
end

---Send a `@file` reference for the whole current buffer to a chosen target session
---@param target? string Session name or ID (or nil to pick interactively)
function M.send_file_ref_to(target)
  local path = get_current_buffer_path()
  if not path then
    return
  end

  local function send_file_to_session(sess)
    session.send_text(sess.id, "@" .. path .. " ", false)
    ui.open(sess, { focus_input = true })
  end

  if target and vim.trim(target) ~= "" then
    local sess = session.find(vim.trim(target))
    if not sess then
      vim.notify("[agent-session] Session not found: " .. target, vim.log.levels.ERROR)
      return
    end
    send_file_to_session(sess)
  else
    ui.select_session(function(sess)
      send_file_to_session(sess)
    end, "Select Target Session for File Reference:")
  end
end

---Pipe output from a source session to a target session with optional instruction
---@param source_target? string Session name or ID for source (or nil to pick interactively)
---@param dest_target? string Session name or ID for target (or nil to pick interactively)
---@param instruction? string Prompt/instruction for the target session (or nil to prompt via input)
---@param opts? { lines?: number, full?: boolean, range?: integer[], open?: boolean, mode?: "auto"|"inline"|"file", pick_source?: boolean }
function M.pipe_session(source_target, dest_target, instruction, opts)
  opts = opts or {}
  local all = session.get_all()
  if vim.tbl_count(all) == 0 then
    vim.notify("[agent-session] No active sessions found to pipe.", vim.log.levels.WARN)
    return
  end

  local cur_sess = session.get_current()
  local source_sess = nil
  local dest_sess = nil
  local inst = instruction

  if source_target and vim.trim(source_target) ~= "" then
    local s1 = session.find(vim.trim(source_target))
    local s2 = dest_target and vim.trim(dest_target) ~= "" and session.find(vim.trim(dest_target)) or nil

    if s1 and s2 then
      source_sess = s1
      dest_sess = s2
    elseif s1 and not s2 then
      if dest_target and vim.trim(dest_target) ~= "" then
        inst = vim.trim(dest_target .. (inst and (" " .. inst) or ""))
      end
      if cur_sess and cur_sess.id ~= s1.id and not opts.pick_source then
        source_sess = cur_sess
        dest_sess = s1
      else
        source_sess = s1
      end
    end
  end

  local function proceed_with_source_and_dest(src, dst)
    if not src or not dst then
      return
    end

    if src.id == dst.id then
      vim.notify("[agent-session] Source and target sessions cannot be the same.", vim.log.levels.WARN)
      return
    end

    local output = session.extract_output(src, {
      last_n = opts.lines or 60,
      full = opts.full,
      range = opts.range,
    })

    if not output or vim.trim(output) == "" then
      vim.notify(string.format("[agent-session] No output captured from session '%s'", src.name), vim.log.levels.WARN)
      return
    end

    local function send_piped_payload(instruction_text)
      instruction_text = instruction_text and vim.trim(instruction_text) or ""
      local out_lines = vim.split(output, "\n", { plain = true })
      local line_count = #out_lines
      local mode = opts.mode or "auto"

      local payload
      if mode == "file" or (mode == "auto" and line_count > 35) then
        local dump_path = session.dump_pipe_context(src, output)
        if instruction_text ~= "" then
          payload = string.format("@%s %s", dump_path, instruction_text)
        else
          payload = string.format("@%s Please review and continue from the above session output.", dump_path)
        end
      else
        if instruction_text ~= "" then
          payload = string.format("[Context from session '%s']:\n---\n%s\n---\n%s", src.name, output, instruction_text)
        else
          payload = string.format(
            "[Context from session '%s']:\n---\n%s\n---\nPlease review and continue based on the above output.",
            src.name,
            output
          )
        end
      end

      session.send_text(dst.id, payload, true)
      vim.notify(
        string.format("[agent-session] Piped output from '%s' to '%s' (%s)", src.name, dst.name, dst.agent),
        vim.log.levels.INFO
      )

      if opts.open ~= false then
        ui.open(dst, { focus_input = true })
      end
    end

    if inst ~= nil and inst ~= "" then
      send_piped_payload(inst)
    else
      vim.ui.input({
        prompt = string.format("Instruction for '%s' (optional): ", dst.name),
      }, function(input)
        send_piped_payload(input)
      end)
    end
  end

  local function resolve_destination(src)
    if dest_sess then
      proceed_with_source_and_dest(src, dest_sess)
    else
      ui.select_session(function(dst)
        proceed_with_source_and_dest(src, dst)
      end, string.format("Select Target Session to Pipe from '%s' to:", src.name))
    end
  end

  if source_sess then
    resolve_destination(source_sess)
  else
    if cur_sess and not opts.pick_source then
      resolve_destination(cur_sess)
    else
      ui.select_session(function(src)
        resolve_destination(src)
      end, "Select Source Session to Pipe from:")
    end
  end
end

---Alias for pipe_session
M.pipe = M.pipe_session

---Rename the current or specified session
---@param new_name? string
---@param target? string Session name or ID (defaults to current active session)
function M.rename_session(new_name, target)
  local sess = (target and session.find(target)) or session.get_current()

  local function do_rename(s, name)
    if name and vim.trim(name) ~= "" then
      session.rename(s.id, name)
    else
      vim.ui.input({ prompt = "Rename session '" .. s.name .. "': ", default = s.name }, function(input)
        if input and vim.trim(input) ~= "" then
          session.rename(s.id, input)
        end
      end)
    end
  end

  if sess then
    do_rename(sess, new_name)
  else
    ui.select_session(function(selected)
      do_rename(selected, new_name)
    end, "Select Session to Rename:")
  end
end

local REMOVE_NOTE = "branch is kept, ignored files are deleted"

---Remove a worktree, asking again before anything uncommitted is lost
---@param main string Main checkout
---@param path string
local function remove_worktree(main, path)
  local worktree = require("agent-session.worktree")
  local function report(ok, err)
    if ok then
      vim.notify("[agent-session] Removed worktree " .. path, vim.log.levels.INFO)
    else
      vim.notify("[agent-session] Failed to remove worktree: " .. err, vim.log.levels.ERROR)
    end
  end

  local ok, err = worktree.remove(main, path)
  if ok then
    return report(true)
  end
  vim.notify("[agent-session] Worktree not removed: " .. err, vim.log.levels.WARN)
  vim.ui.select({ "Keep worktree", "Force remove" }, {
    prompt = "Force remove " .. path .. "? Unsaved work in it is lost for good:",
  }, function(choice)
    if choice == "Force remove" then
      report(worktree.remove(main, path, true))
    end
  end)
end

---Delete a session. If it is the only one working in a linked git worktree, first ask
---whether to remove that too; dismissing the question keeps the session.
---@param s Session
---@param on_deleted? fun()
---@param confirm? boolean Also ask before deleting a session that has no worktree
function M._delete(s, on_deleted, confirm)
  local tree, main = require("agent-session.worktree").owned_by(s)

  local function delete()
    session.delete(s.id)
    if on_deleted then
      on_deleted()
    end
  end

  if tree then
    local remove = "Remove worktree (" .. REMOVE_NOTE .. ")"
    vim.ui.select({ "Keep worktree", remove }, {
      prompt = string.format("Delete session '%s'. Its worktree %s:", s.name, tree.path),
    }, function(choice)
      if not choice then
        return
      end
      delete()
      if choice == remove then
        -- Let the agent exit first, so it cannot write files while they are being removed
        pcall(vim.fn.jobwait, { s.job_id }, 3000)
        remove_worktree(main, tree.path)
      end
    end)
  elseif confirm then
    vim.ui.select({ "Yes", "No" }, {
      prompt = "Delete session " .. s.name .. " (" .. s.id .. ")?",
    }, function(choice)
      if choice == "Yes" then
        delete()
      end
    end)
  else
    delete()
  end
end

---Pick a worktree that no session is working in and remove it
function M.clean_worktrees()
  local trees, main, err = require("agent-session.worktree").unused(vim.fn.getcwd())
  if not main then
    vim.notify("[agent-session] Failed to list worktrees: " .. err, vim.log.levels.ERROR)
    return
  end
  if #trees == 0 then
    vim.notify("[agent-session] No unused worktrees. Those with a session are not listed.", vim.log.levels.INFO)
    return
  end
  vim.ui.select(trees, {
    prompt = "Remove worktree (" .. REMOVE_NOTE .. "):",
    format_item = function(tree)
      return (tree.branch or "(detached)") .. " - " .. tree.path
    end,
  }, function(tree)
    if tree then
      remove_worktree(main, tree.path)
    end
  end)
end

---Delete the current or specified session
---@param target? string Session name or ID (defaults to current active session)
function M.delete_session(target)
  local sess = (target and session.find(target)) or session.get_current()

  local function do_delete(s)
    M._delete(s, function()
      ui.close_window()
      vim.notify(string.format("[agent-session] Deleted session '%s' (%s)", s.name, s.id), vim.log.levels.INFO)
    end)
  end

  if sess then
    do_delete(sess)
  else
    ui.select_session(function(selected)
      do_delete(selected)
    end, "Select Session to Delete:")
  end
end

---Get formatted status string for statusline / lualine
---@return string
function M.status()
  local cur = session.get_current()
  if not cur then
    return ""
  end
  session.sync_status(cur)
  local ok_ui, ui_mod = pcall(require, "agent-session.ui")
  local icon
  if ok_ui and ui_mod.get_status_icon then
    icon = ui_mod.get_status_icon(cur.status)
  else
    local opts = config.get()
    local icons = opts.status_icons or { running = "⚡", idle = "●", stopped = "○" }
    icon = icons[cur.status] or ""
  end
  return string.format("%s %s", icon, cur.status)
end

---Manually set status of a session
---@param new_status "running"|"idle"|"stopped"
---@param id? string
function M.set_status(new_status, id)
  id = id or (session.get_current() and session.get_current().id)
  if id then
    session.set_status(id, new_status)
  end
end

---Toggle the Left Sidebar Session Explorer
function M.toggle_sidebar()
  require("agent-session.sidebar").toggle()
end

---Open the Left Sidebar Session Explorer
function M.open_sidebar()
  require("agent-session.sidebar").open()
end

---Close the Left Sidebar Session Explorer
function M.close_sidebar()
  require("agent-session.sidebar").close()
end

---Get AstroNvim / Heirline component
---@param opts? table
---@return table
function M.astronvim_component(opts)
  return require("agent-session.statusline").astronvim(opts)
end

---Send an OSC desktop notification to the host terminal (Warp, Ghostty, WezTerm, etc.)
---@param title string
---@param msg string
---@param mode? boolean|"auto"|"osc777"|"osc9"
---@return boolean success
function M.notify_terminal(title, msg, mode)
  return session.send_terminal_notification(title, msg, mode)
end

---Send an OS-level native desktop notification (macOS osascript, Linux notify-send, Windows PowerShell)
---@param title string
---@param msg string
---@return boolean success
function M.notify_system(title, msg)
  return session.send_system_notification(title, msg)
end

---Send a desktop notification with host terminal OSC and OS-native fallback
---@param title string
---@param msg string
---@param opts? table
---@return boolean success, string? channel
function M.notify_desktop(title, msg, opts)
  return session.notify_desktop(title, msg, opts)
end

---Export modules for advanced usage
M.session = session
M.ui = ui
M.sidebar = require("agent-session.sidebar")
M.config = config
M.statusline = require("agent-session.statusline")

return M
