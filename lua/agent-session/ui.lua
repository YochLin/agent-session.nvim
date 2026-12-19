local config = require("agent-session.config")
local session_mod = require("agent-session.session")
local uv = vim.uv or vim.loop

local M = {}

---@type number|nil
M._current_win = nil
---@type userdata|nil
M._spinner_timer = nil
---@type integer
M._spinner_frame_idx = 1

---Check if any active session is currently running
---@return boolean
local function has_running_session()
  local all = session_mod.get_all()
  for _, s in pairs(all) do
    if s.status == "running" then
      return true
    end
  end
  return false
end

---Get status icon for a session (with animated spinner if running)
---@param status "running"|"idle"|"stopped"
---@return string
function M.get_status_icon(status)
  local opts = config.get()
  local icons = opts.status_icons or { running = "⚡", idle = "●", stopped = "○" }
  local spinner_cfg = opts.spinner or {}

  if status == "running" and spinner_cfg.enabled ~= false then
    local frames = spinner_cfg.frames or { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
    local idx = ((M._spinner_frame_idx - 1) % #frames) + 1
    return frames[idx]
  end

  return icons[status] or "•"
end

---Start animated spinner timer (only when running sessions exist and UI window or sidebar is open)
function M._start_spinner()
  local opts = config.get()
  local spinner_cfg = opts.spinner or {}
  if spinner_cfg.enabled == false then
    return
  end

  if M._spinner_timer and not M._spinner_timer:is_closing() then
    return
  end

  M._spinner_timer = uv.new_timer()
  local interval = spinner_cfg.interval or 80
  M._spinner_timer:start(
    interval,
    interval,
    vim.schedule_wrap(function()
      local win_open = M._current_win and vim.api.nvim_win_is_valid(M._current_win)
      local ok_sb, sidebar_mod = pcall(require, "agent-session.sidebar")
      local sb_open = ok_sb and sidebar_mod.is_open and sidebar_mod.is_open()
      local running = has_running_session()

      if not running or (not win_open and not sb_open) then
        M._stop_spinner()
        return
      end

      local frames = (config.get().spinner and config.get().spinner.frames)
        or { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
      M._spinner_frame_idx = (M._spinner_frame_idx % #frames) + 1

      if win_open then
        M.refresh_title()
      end
      if sb_open then
        sidebar_mod.render()
      end
    end)
  )
end

---Stop animated spinner timer
function M._stop_spinner()
  if M._spinner_timer then
    if not M._spinner_timer:is_closing() then
      M._spinner_timer:stop()
      M._spinner_timer:close()
    end
    M._spinner_timer = nil
  end
end

---Calculate floating window dimensions
---@param ui_opts AgentSessionUIConfig
---@param is_zoom? boolean
---@return table
local function get_float_dims(ui_opts, is_zoom)
  local width = ui_opts.float_width
  if not width then
    if ui_opts.position == "float" and not is_zoom then
      width = ui_opts.width or 0.85
    else
      width = (ui_opts.width and ui_opts.width > 0.5) and ui_opts.width or 0.85
    end
  end
  local height = ui_opts.float_height or (is_zoom and 0.85) or ui_opts.height or 0.85

  if width < 1 then
    width = math.floor(vim.o.columns * width)
  end
  if height < 1 then
    height = math.floor(vim.o.lines * height)
  end

  local col = math.floor((vim.o.columns - width) / 2)
  local row = math.floor((vim.o.lines - height) / 2)

  return {
    relative = "editor",
    width = math.max(20, math.floor(width)),
    height = math.max(10, math.floor(height)),
    row = math.max(0, row),
    col = math.max(0, col),
    border = ui_opts.border or "rounded",
    style = "minimal",
  }
end

---Calculate sidebar split width
---@param ui_opts AgentSessionUIConfig
---@return number
local function get_split_width(ui_opts)
  local width = ui_opts.split_width or ui_opts.width
  if not width or (width >= 0.8 and ui_opts.position == "vsplit") then
    width = 0.35
  end
  if width < 1 then
    width = math.floor(vim.o.columns * width)
  end
  return math.max(15, math.floor(width))
end

---Calculate panel split height
---@param ui_opts AgentSessionUIConfig
---@return number
local function get_split_height(ui_opts)
  local height = ui_opts.split_height or ui_opts.height
  if not height or (height >= 0.8 and ui_opts.position == "split") then
    height = 0.3
  end
  if height < 1 then
    height = math.floor(vim.o.lines * height)
  end
  return math.max(5, math.floor(height))
end

---Check if the session window is currently open and valid
---@return boolean
function M.is_open()
  return M._current_win ~= nil and vim.api.nvim_win_is_valid(M._current_win)
end

---Check if the current session window (or given window) is a floating window
---@param win? number
---@return boolean
function M.is_float(win)
  win = win or M._current_win
  if not win or not vim.api.nvim_win_is_valid(win) then
    return false
  end
  local ok, cfg = pcall(vim.api.nvim_win_get_config, win)
  return ok and cfg ~= nil and cfg.relative ~= nil and cfg.relative ~= ""
end

---Apply clean window options for terminal display
---@param win number
local function apply_win_options(win)
  if not win or not vim.api.nvim_win_is_valid(win) then
    return
  end
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].spell = false
  if vim.fn.has("nvim-0.9") == 1 then
    vim.wo[win].statuscolumn = ""
  end
  if M.is_float(win) then
    pcall(function()
      vim.wo[win].winbar = ""
    end)
  end
end

---Setup syntax highlights for tabs
local function setup_tab_highlights()
  vim.api.nvim_set_hl(0, "AgentSessionTab", { link = "TabLine", default = true })
  vim.api.nvim_set_hl(0, "AgentSessionTabSel", { link = "TabLineSel", bold = true, default = true })
  vim.api.nvim_set_hl(0, "AgentSessionTabDivider", { link = "Comment", default = true })
  vim.api.nvim_set_hl(0, "AgentSessionTabRunning", { fg = "#f1fa8c", bold = true, default = true })
  vim.api.nvim_set_hl(0, "AgentSessionTabIdle", { fg = "#50fa7b", default = true })
  vim.api.nvim_set_hl(0, "AgentSessionTabStopped", { fg = "#6272a4", default = true })
end

---Composite highlight putting `base`'s color on a tab's background, so coloring one piece
---of the label doesn't punch a hole in the tab. Returns nil when `base` has no color.
---@param base string|nil
---@param tab_group string
---@return string|nil
local function tab_hl(base, tab_group)
  local fg = base and vim.api.nvim_get_hl(0, { name = base, link = false }).fg
  if not fg then
    return nil
  end
  local tab = vim.api.nvim_get_hl(0, { name = tab_group, link = false })
  local group = base .. tab_group:gsub("^AgentSession", "")
  vim.api.nvim_set_hl(0, group, { fg = fg, bg = tab.bg, bold = tab.bold, reverse = tab.reverse })
  return group
end

---An agent's brand color on a tab's background; nil when the agent has no color
---@param agent string
---@param tab_group string
---@return string|nil
local function agent_tab_hl(agent, tab_group)
  return tab_hl(config.get_agent_hl(agent), tab_group)
end

local STATUS_TAB_HL = {
  running = "AgentSessionTabRunning",
  idle = "AgentSessionTabIdle",
  stopped = "AgentSessionTabStopped",
}

---A status color on a tab's background; plain `tab_group` when the status has none
---@param status string
---@param tab_group string
---@return string
local function status_tab_hl(status, tab_group)
  return tab_hl(STATUS_TAB_HL[status], tab_group) or tab_group
end

---Split a tab label around the status and agent icons, so each can be highlighted on its own
---@param s Session
---@param index number
---@param is_active boolean
---@param name_cap? number max display width of the name; longer names are cut with "…"
---@return string head, string status, string agent_icon, string tail
local function tab_segments(s, index, is_active, name_cap)
  local name = s.name
  if name_cap and vim.fn.strdisplaywidth(name) > name_cap then
    local n = vim.fn.strchars(name)
    while n > 1 and vim.fn.strdisplaywidth(vim.fn.strcharpart(name, 0, n)) + 1 > name_cap do
      n = n - 1
    end
    name = vim.fn.strcharpart(name, 0, n) .. "…"
  end
  local status_icon = M.get_status_icon(s.status)
  local agent_icon = config.get_agent_icon(s.agent)
  local open = is_active and " [ " or " "
  local close = is_active and " ] " or " "
  local tail = (agent_icon ~= "" and " " or "") .. string.format("%d:%s", index, name) .. close
  return open, status_icon .. " ", agent_icon, tail
end

---Split the single-session label (tabbar = false) around the status and agent icons
---@param s Session
---@param title string
---@return string head, string status, string agent_icon, string tail
local function single_segments(s, title)
  local status_icon = M.get_status_icon(s.status)
  local agent_icon = config.get_agent_icon(s.agent)
  local tail = (agent_icon ~= "" and " " or "") .. s.status .. " "
  return string.format(" %s[%s] ", title, s.name), status_icon .. " ", agent_icon, tail
end

---Pick the slice [lo, hi] of tabs that fits `width` columns and always contains the active one.
---Grows outward from the active tab; the rest are summarized by ‹N / N› markers.
---@param ordered Session[]
---@param current_session? Session
---@param width? number nil = no limit
---@return number lo, number hi, number|nil name_cap set when the active tab alone is wider than `width`
local function visible_range(ordered, current_session, width)
  local n = #ordered
  if not width then
    return 1, n
  end
  local active, widths, total = 1, {}, n - 1 -- n-1 dividers
  for i, s in ipairs(ordered) do
    local is_active = current_session ~= nil and s.id == current_session.id
    if is_active then
      active = i
    end
    local head, status, icon, tail = tab_segments(s, i, is_active)
    widths[i] = vim.fn.strdisplaywidth(head .. status .. icon .. tail)
    total = total + widths[i]
  end
  if total <= width - 2 then
    return 1, n
  end
  local budget = width - 2 - (n > 1 and 8 or 0) -- room for the two markers
  local lo, hi, used = active, active, widths[active]
  local grew = true
  while grew do
    grew = false
    if hi < n and used + 1 + widths[hi + 1] <= budget then
      hi = hi + 1
      used = used + 1 + widths[hi]
      grew = true
    end
    if lo > 1 and used + 1 + widths[lo - 1] <= budget then
      lo = lo - 1
      used = used + 1 + widths[lo]
      grew = true
    end
  end
  -- A tab wider than the window would be cut from the left by Neovim, losing its "[ 3:" head
  local cap = widths[active] > budget
      and math.max(1, vim.fn.strdisplaywidth(ordered[active].name) - (widths[active] - budget))
    or nil
  return lo, hi, cap
end

---Format title chunks for floating window
---@param current_session? Session
---@param width? number window width, used to keep the active tab visible
---@return table chunks
function M.format_float_title_chunks(current_session, width)
  setup_tab_highlights()
  local opts = config.get()
  local ui_opts = opts.ui or {}

  if ui_opts.tabbar == false then
    if not current_session then
      return { { ui_opts.title or " Agent Session ", "AgentSessionTabSel" } }
    end
    local head, status, agent_icon, tail = single_segments(current_session, ui_opts.title or "Agent Session")
    local chunks = {
      { head, "AgentSessionTabSel" },
      { status, status_tab_hl(current_session.status, "AgentSessionTabSel") },
    }
    if agent_icon ~= "" then
      table.insert(chunks, {
        agent_icon,
        agent_tab_hl(current_session.agent, "AgentSessionTabSel") or "AgentSessionTabSel",
      })
    end
    table.insert(chunks, { tail, "AgentSessionTabSel" })
    return chunks
  end

  local ordered = session_mod.get_ordered()
  if #ordered == 0 then
    local base_title = ui_opts.title or " Agent Session "
    return { { base_title, "AgentSessionTabSel" } }
  end

  local chunks = {}
  table.insert(chunks, { " ", "Normal" })

  local lo, hi, cap = visible_range(ordered, current_session, width)
  if lo > 1 then
    table.insert(chunks, { "‹" .. (lo - 1) .. " ", "AgentSessionTabDivider" })
  end
  for i = lo, hi do
    local s = ordered[i]
    if i > lo then
      table.insert(chunks, { "│", "AgentSessionTabDivider" })
    end

    local is_active = current_session and (s.id == current_session.id) or false
    local tab_group = is_active and "AgentSessionTabSel" or "AgentSessionTab"
    local head, status, agent_icon, tail = tab_segments(s, i, is_active, cap)

    table.insert(chunks, { head, tab_group })
    table.insert(chunks, { status, status_tab_hl(s.status, tab_group) })
    if agent_icon ~= "" then
      table.insert(chunks, { agent_icon, agent_tab_hl(s.agent, tab_group) or tab_group })
    end
    table.insert(chunks, { tail, tab_group })
  end
  if hi < #ordered then
    table.insert(chunks, { " " .. (#ordered - hi) .. "›", "AgentSessionTabDivider" })
  end

  table.insert(chunks, { " ", "Normal" })
  return chunks
end

---Format winbar string for split window
---@param current_session? Session
---@param width? number window width, used to keep the active tab visible
---@return string
function M.format_winbar(current_session, width)
  setup_tab_highlights()
  local opts = config.get()
  local ui_opts = opts.ui or {}

  if ui_opts.tabbar == false then
    if not current_session then
      return "%=" .. (ui_opts.title or " Agent Session ") .. "%="
    end
    local head, status, agent_icon, tail = single_segments(current_session, ui_opts.title or "Agent Session")
    -- This branch sets no group of its own, so the icons borrow WinBar's background
    -- and %* restores the winbar's own highlight afterwards.
    local status_part = "%#" .. status_tab_hl(current_session.status, "WinBar") .. "#" .. status .. "%*"
    local hl = agent_icon ~= "" and agent_tab_hl(current_session.agent, "WinBar")
    local icon_part = hl and ("%#" .. hl .. "#" .. agent_icon .. "%*") or agent_icon
    return "%=" .. head .. status_part .. icon_part .. tail .. "%="
  end

  local ordered = session_mod.get_ordered()
  if #ordered == 0 then
    local base_title = ui_opts.title or " Agent Session "
    return "%=" .. base_title .. "%="
  end

  local parts = {}
  local lo, hi, cap = visible_range(ordered, current_session, width)
  if lo > 1 then
    table.insert(parts, "%#AgentSessionTabDivider#‹" .. (lo - 1) .. " ")
  end
  for i = lo, hi do
    local s = ordered[i]
    if i > lo then
      table.insert(parts, "%#AgentSessionTabDivider#│")
    end

    local is_active = current_session and (s.id == current_session.id) or false
    local tab_group = is_active and "AgentSessionTabSel" or "AgentSessionTab"
    local head, status, agent_icon, tail = tab_segments(s, i, is_active, cap)

    -- session names come from user prompts: a bare "%" would invalidate the whole winbar string
    table.insert(parts, "%#" .. tab_group .. "#" .. head:gsub("%%", "%%%%"))
    table.insert(parts, "%#" .. status_tab_hl(s.status, tab_group) .. "#" .. status:gsub("%%", "%%%%"))
    if agent_icon ~= "" then
      table.insert(parts, "%#" .. (agent_tab_hl(s.agent, tab_group) or tab_group) .. "#" .. agent_icon)
    end
    table.insert(parts, "%#" .. tab_group .. "#" .. tail:gsub("%%", "%%%%"))
  end
  if hi < #ordered then
    table.insert(parts, "%#AgentSessionTabDivider# " .. (#ordered - hi) .. "›")
  end

  return "%=" .. table.concat(parts, "") .. "%#Normal#%="
end

---Format plain string title for session window
---@param session? Session
---@return string
function M.format_title(session)
  local opts = config.get()
  local ui_opts = opts.ui or {}

  if ui_opts.tabbar == false then
    if not session then
      return ui_opts.title or " Agent Session "
    end
    local icon = M.get_status_icon(session.status)
    local agent_icon = config.get_agent_icon(session.agent)
    local icon_segment = agent_icon ~= "" and (icon .. " " .. agent_icon) or icon
    local base_title = ui_opts.title or " Agent Session "
    return string.format("%s[%s] %s %s ", base_title, session.name, icon_segment, session.status)
  end

  local ordered = session_mod.get_ordered()
  if #ordered == 0 then
    return ui_opts.title or " Agent Session "
  end

  local parts = {}
  for i, s in ipairs(ordered) do
    local icon = M.get_status_icon(s.status)
    local agent_icon = config.get_agent_icon(s.agent)
    local icon_segment = agent_icon ~= "" and (icon .. " " .. agent_icon) or icon
    local is_active = session and (s.id == session.id)
    if is_active then
      table.insert(parts, string.format("[%s %d:%s]", icon_segment, i, s.name))
    else
      table.insert(parts, string.format("%s %d:%s", icon_segment, i, s.name))
    end
  end

  return " " .. table.concat(parts, " │ ") .. " "
end

---Refresh title and winbar when status updates
---@param session? Session
function M.refresh_title(session)
  local ok_sb, sidebar_mod = pcall(require, "agent-session.sidebar")
  local sb_open = ok_sb and sidebar_mod.is_open and sidebar_mod.is_open()
  local win_open = M._current_win and vim.api.nvim_win_is_valid(M._current_win)

  if not win_open and not sb_open then
    M._stop_spinner()
    return
  end

  if win_open then
    local cur_buf = vim.api.nvim_win_get_buf(M._current_win)
    local win_session = session_mod.get_by_bufnr(cur_buf)
    local active_session = win_session or session or session_mod.get_current()

    local opts = config.get()
    local ui_opts = opts.ui or {}

    if M.is_float() then
      pcall(function()
        vim.wo[M._current_win].winbar = ""
      end)
      local chunks = M.format_float_title_chunks(active_session, vim.api.nvim_win_get_width(M._current_win))
      pcall(vim.api.nvim_win_set_config, M._current_win, {
        title = chunks,
        title_pos = "center",
      })
    else
      local winbar_str = M.format_winbar(active_session, vim.api.nvim_win_get_width(M._current_win))
      pcall(function()
        vim.wo[M._current_win].winbar = winbar_str
      end)
    end
  end

  if has_running_session() then
    M._start_spinner()
  else
    M._stop_spinner()
  end
end

---Save the window view and mode of the session currently displayed in M._current_win
function M.save_current_view()
  if not M._current_win or not vim.api.nvim_win_is_valid(M._current_win) then
    return
  end

  local cur_buf = vim.api.nvim_win_get_buf(M._current_win)
  local cur_sess = session_mod.get_by_bufnr(cur_buf)
  if cur_sess then
    pcall(function()
      cur_sess._saved_view = vim.api.nvim_win_call(M._current_win, vim.fn.winsaveview)
    end)
    if vim.api.nvim_get_current_win() == M._current_win then
      local mode = vim.fn.mode()
      cur_sess._saved_mode = (mode == "t") and "t" or "n"
    end
  end
end

---Save view for a specific session if it is currently displayed
---@param session Session
function M.save_session_view(session)
  if not session or not session.bufnr or not vim.api.nvim_buf_is_valid(session.bufnr) then
    return
  end
  if M._current_win and vim.api.nvim_win_is_valid(M._current_win) then
    local cur_buf = vim.api.nvim_win_get_buf(M._current_win)
    if cur_buf == session.bufnr then
      pcall(function()
        session._saved_view = vim.api.nvim_win_call(M._current_win, vim.fn.winsaveview)
      end)
      if vim.api.nvim_get_current_win() == M._current_win then
        local mode = vim.fn.mode()
        session._saved_mode = (mode == "t") and "t" or "n"
      end
    end
  end
end

---Restore saved view and mode for a session in M._current_win
---@param session Session
---@param open_opts? { focus_input?: boolean, stay_in_normal?: boolean }
local function restore_session_view_and_mode(session, open_opts)
  if not M._current_win or not vim.api.nvim_win_is_valid(M._current_win) then
    return
  end

  open_opts = open_opts or {}
  local opts = config.get()
  local ui_opts = opts.ui or {}
  local restore_enabled = ui_opts.restore_view ~= false

  vim.api.nvim_set_current_win(M._current_win)

  if open_opts.focus_input then
    vim.cmd("startinsert")
    return
  end

  if open_opts.stay_in_normal then
    vim.cmd("stopinsert")
    if restore_enabled and session._saved_view then
      pcall(function()
        vim.api.nvim_win_call(M._current_win, function()
          vim.fn.winrestview(session._saved_view)
        end)
      end)
    end
    return
  end

  if restore_enabled and session._saved_view then
    pcall(function()
      vim.api.nvim_win_call(M._current_win, function()
        vim.fn.winrestview(session._saved_view)
      end)
    end)
  end

  if restore_enabled and session._saved_mode == "n" then
    vim.cmd("stopinsert")
  else
    vim.cmd("startinsert")
  end
end

---Open a session in window
---@param session Session
---@param open_opts? { focus_input?: boolean, stay_in_normal?: boolean, position?: "float"|"split"|"vsplit" }
function M.open(session, open_opts)
  if not session or not vim.api.nvim_buf_is_valid(session.bufnr) then
    vim.notify("[agent-session] Invalid session buffer", vim.log.levels.ERROR)
    return
  end

  open_opts = open_opts or {}
  local opts = config.get()
  local ui_opts = opts.ui or {}
  local target_pos = open_opts.position or ui_opts.position or "vsplit"

  -- If window already exists
  if M.is_open() then
    local cur_is_float = M.is_float()
    local want_float = target_pos == "float"

    -- If the user explicitly requested a different layout type (e.g. switching between float and split)
    if open_opts.position and (cur_is_float ~= want_float) then
      M.save_current_view()
      local old_win = M._current_win
      M._current_win = nil
      if old_win and vim.api.nvim_win_is_valid(old_win) then
        pcall(vim.api.nvim_win_close, old_win, true)
      end
    else
      -- Same layout: bring it to focus and switch buffer
      M.save_current_view()
      vim.api.nvim_set_current_win(M._current_win)
      vim.api.nvim_win_set_buf(M._current_win, session.bufnr)
      apply_win_options(M._current_win)
      session_mod.set_current(session.id)
      M.refresh_title(session)
      restore_session_view_and_mode(session, open_opts)
      return
    end
  end

  if target_pos == "split" then
    local target_height = get_split_height(ui_opts)
    vim.cmd(string.format("botright %dsplit", target_height))
    M._current_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(M._current_win, session.bufnr)
    vim.wo[M._current_win].winfixheight = true
    pcall(vim.api.nvim_win_set_height, M._current_win, target_height)
  elseif target_pos == "vsplit" then
    local target_width = get_split_width(ui_opts)
    vim.cmd(string.format("botright vertical %dsplit", target_width))
    M._current_win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_buf(M._current_win, session.bufnr)
    vim.wo[M._current_win].winfixwidth = true
    pcall(vim.api.nvim_win_set_width, M._current_win, target_width)
  else
    -- Default: float (centered modal)
    local float_opts = get_float_dims(ui_opts, open_opts.position == "float")
    float_opts.title = M.format_float_title_chunks(session, float_opts.width)
    float_opts.title_pos = "center"

    local win = vim.api.nvim_open_win(session.bufnr, true, float_opts)
    M._current_win = win
  end

  apply_win_options(M._current_win)
  M.refresh_title(session)

  -- Track when window is closed externally
  local cur_win = M._current_win
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(cur_win),
    once = true,
    callback = function()
      if M._current_win == cur_win then
        M.save_current_view()
        M._stop_spinner()
        M._current_win = nil
      end
    end,
  })

  session_mod.set_current(session.id)
  restore_session_view_and_mode(session, open_opts)

  -- Setup buffer-local keymaps for this session buffer
  local term_cfg = ui_opts.terminal_mappings or {}
  local term_enabled = term_cfg.enabled ~= false

  -- Map q and <Esc> to hide window in normal mode
  vim.keymap.set("n", "q", function()
    M.close_window()
  end, { buffer = session.bufnr, nowait = true, silent = true, desc = "Hide agent session window" })

  vim.keymap.set("n", "<Esc>", function()
    M.close_window()
  end, { buffer = session.bufnr, nowait = true, silent = true, desc = "Hide agent session window" })

  -- Map R to rename this session (normal mode only, doesn't interfere with terminal input)
  vim.keymap.set("n", "R", function()
    vim.ui.input({ prompt = "Rename session: ", default = session.name }, function(new_name)
      if new_name and vim.trim(new_name) ~= "" then
        session_mod.rename(session.id, new_name)
      end
    end)
  end, { buffer = session.bufnr, nowait = true, silent = true, desc = "Rename agent session" })

  -- Map z / Z / <C-w>z / <C-w>m to toggle between center full (float) and side view
  local function map_zoom(lhs)
    vim.keymap.set("n", lhs, function()
      M.toggle_zoom()
    end, { buffer = session.bufnr, nowait = true, silent = true, desc = "Toggle center full / side view" })
  end

  map_zoom("z")
  map_zoom("Z")
  map_zoom("<C-w>z")
  map_zoom("<C-w>m")
  -- Buffer-local navigation keymaps (normal mode) to cycle between sessions like buffer tabs
  local function map_cycle(lhs, dir)
    vim.keymap.set("n", lhs, function()
      require("agent-session").cycle_session(dir, { stay_in_normal = true })
    end, {
      buffer = session.bufnr,
      nowait = true,
      silent = true,
      desc = dir > 0 and "Next agent session" or "Previous agent session",
    })
  end

  map_cycle("]b", 1)
  map_cycle("[b", -1)
  map_cycle("]s", 1)
  map_cycle("[s", -1)
  map_cycle("]a", 1)
  map_cycle("[a", -1)

  -- Jump to session by index (1..9, 1gt..9gt, ]1..]9)
  for i = 1, 9 do
    local idx = i
    local function do_jump()
      require("agent-session").goto_session(idx, { stay_in_normal = true })
    end

    vim.keymap.set("n", string.format("%dgt", idx), do_jump, {
      buffer = session.bufnr,
      nowait = true,
      silent = true,
      desc = string.format("Jump to agent session %d", idx),
    })

    vim.keymap.set("n", string.format("]%d", idx), do_jump, {
      buffer = session.bufnr,
      nowait = true,
      silent = true,
      desc = string.format("Jump to agent session %d", idx),
    })

    vim.keymap.set("n", tostring(idx), do_jump, {
      buffer = session.bufnr,
      nowait = true,
      silent = true,
      desc = string.format("Jump to agent session %d", idx),
    })
  end

  -- Terminal mode (t) keymap: safe exit to normal mode via double Ctrl-\ (without touching Esc)
  if term_enabled then
    local escape_key = term_cfg.escape
    if escape_key == nil then
      escape_key = "<C-\\><C-\\>"
    end

    if escape_key and escape_key ~= "" and escape_key ~= false then
      vim.keymap.set("t", escape_key, "<C-\\><C-n>", {
        buffer = session.bufnr,
        silent = true,
        desc = "Exit terminal mode to normal mode",
      })
    end
  end
end

---Close current UI window (without killing the session)
function M.close_window()
  if M._current_win and vim.api.nvim_win_is_valid(M._current_win) then
    M.save_current_view()
    M._stop_spinner()
    vim.api.nvim_win_close(M._current_win, true)
    M._current_win = nil
  end
end

---Toggle current session window
function M.toggle()
  if M._current_win and vim.api.nvim_win_is_valid(M._current_win) then
    M.close_window()
    return
  end

  local session = session_mod.get_current()
  if not session then
    local all = session_mod.get_all()
    local _, first = next(all)
    session = first
  end

  if not session then
    -- Create new default session if none exists
    session = session_mod.create()
  end

  M.open(session)
end

---Toggle between center full (float) screen and side split view for the active session
function M.toggle_zoom()
  local session = nil
  if M.is_open() then
    local cur_buf = vim.api.nvim_win_get_buf(M._current_win)
    session = session_mod.get_by_bufnr(cur_buf)
  end
  session = session or session_mod.get_current()

  if not session then
    local all = session_mod.get_all()
    local _, first = next(all)
    session = first
  end

  if not session then
    session = session_mod.create()
  end

  local opts = config.get()
  local ui_opts = opts.ui or {}

  if not M.is_open() then
    -- Not open: open directly in centered full float (zoom view)
    M.open(session, { position = "float" })
    return
  end

  M.save_current_view()
  local is_float = M.is_float()

  local old_win = M._current_win
  M._current_win = nil
  if old_win and vim.api.nvim_win_is_valid(old_win) then
    pcall(vim.api.nvim_win_close, old_win, true)
  end

  if is_float then
    -- Switch back to side split (configured position, default to vsplit)
    local target_pos = (ui_opts.position and ui_opts.position ~= "float") and ui_opts.position or "vsplit"
    M.open(session, { position = target_pos })
  else
    -- Switch to center full float
    M.open(session, { position = "float" })
  end
end

---Select and open a session from a picker
---@param on_select? fun(session: Session)
---@param opts_or_prompt? string|{ prompt?: string }
function M.select_session(on_select, opts_or_prompt)
  local prompt = type(opts_or_prompt) == "string" and opts_or_prompt
    or (type(opts_or_prompt) == "table" and opts_or_prompt.prompt)
    or "Select Agent Session:"

  session_mod.sync_all()
  local all = session_mod.get_all()
  local cur_sess = session_mod.get_current()
  local opts = config.get()
  local icons = opts.status_icons or { running = "⚡", idle = "●", stopped = "○" }

  local running_sessions = {}
  local idle_sessions = {}
  local stopped_sessions = {}

  for _, s in pairs(all) do
    if s.status == "running" then
      table.insert(running_sessions, s)
    elseif s.status == "idle" then
      table.insert(idle_sessions, s)
    else
      table.insert(stopped_sessions, s)
    end
  end

  local function sort_by_name(a, b)
    return a.name < b.name
  end
  table.sort(running_sessions, sort_by_name)
  table.sort(idle_sessions, sort_by_name)
  table.sort(stopped_sessions, sort_by_name)

  local sorted_sessions = {}
  for _, s in ipairs(running_sessions) do
    table.insert(sorted_sessions, s)
  end
  for _, s in ipairs(idle_sessions) do
    table.insert(sorted_sessions, s)
  end
  for _, s in ipairs(stopped_sessions) do
    table.insert(sorted_sessions, s)
  end

  if #sorted_sessions == 0 then
    vim.notify("[agent-session] No active sessions found. Create one with :AgentSessionNew", vim.log.levels.INFO)
    return
  end

  local items = {}
  local session_lookup = {}

  for _, sess in ipairs(sorted_sessions) do
    local icon = M.get_status_icon(sess.status)
    local is_current = cur_sess and cur_sess.id == sess.id
    local prefix = is_current and "➜ " or "  "
    local agent_icon = config.get_agent_icon(sess.agent)
    local agent_label = agent_icon ~= "" and (agent_icon .. " " .. sess.agent) or sess.agent
    local label = string.format("%s[%s %s] %s (%s) - %s", prefix, icon, sess.status, sess.name, agent_label, sess.id)
    table.insert(items, label)
    session_lookup[label] = sess
  end

  vim.ui.select(items, {
    prompt = prompt,
  }, function(choice)
    if choice and session_lookup[choice] then
      local selected = session_lookup[choice]
      if on_select then
        on_select(selected)
      else
        M.open(selected)
      end
    end
  end)
end

---Select an agent from configured agents list
---@param on_select fun(agent_name: string)
function M.select_agent(on_select)
  local opts = config.get()
  local agents = opts.agents or {}
  local items = {}

  for name, _ in pairs(agents) do
    table.insert(items, name)
  end
  table.sort(items)

  if #items == 0 then
    table.insert(items, opts.default_agent or "claude")
  end

  vim.ui.select(items, {
    prompt = "Select AI Agent to Launch:",
    format_item = function(item)
      local icon = config.get_agent_icon(item)
      return icon ~= "" and (icon .. " " .. item) or item
    end,
  }, function(choice)
    if choice and on_select then
      on_select(choice)
    end
  end)
end

-- Tab labels are sized to the window, so redraw them when it is resized
vim.api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
  group = vim.api.nvim_create_augroup("AgentSessionUiResize", { clear = true }),
  callback = function()
    if M.is_open() then
      M.refresh_title()
    end
  end,
})

return M
