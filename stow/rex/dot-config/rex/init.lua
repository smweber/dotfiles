-- Rex key bindings modelled on ~/.tmux.conf: prefix C-a, vim-style movement.
-- The Rex app reads this file on the machine the app runs on, not on the box
-- it connects to, so it is stowed on hosts.

local P = "ctrl+a>" -- the prefix, as the start of a key sequence

-- Panes
rex.bind(P .. "shift+5", "pane.split", { direction = "right" }) -- %
rex.bind(P .. "shift+'", "pane.split", { direction = "down" })  -- "
rex.bind(P .. "'", "pane.split", { direction = "right" })       -- '
rex.bind(P .. "z", "pane.zoom")
rex.bind(P .. "x", "pane.close")
rex.bind(P .. "[", "pane.copy_mode.enter")

-- Tabs (tmux windows). These go through tab_key so last_tab knows where you were.
rex.bind(P .. "c", "tab_key", { action = "client.tab.new" })
rex.bind(P .. "n", "tab_key", { action = "client.tab.next" })
rex.bind(P .. "p", "tab_key", { action = "client.tab.previous" })
for i = 1, 9 do
  rex.bind(P .. i, "tab_key", { action = "client.tab.goto", index = i })
end
rex.bind(P .. "ctrl+a", "last_tab")
rex.bind(P .. ",", "client.tab.rename")

-- Sessions and config
rex.bind(P .. "s", "session.switch")
rex.bind(P .. "shift+4", "session.rename") -- $
rex.bind(P .. "shift+r", "client.config.reload")

-- C-h/j/k/l move between panes and vim splits. After the prefix, they and C-a
-- reach the program instead (C-l clears the screen, C-a goes to line start).
local DIRECTION = { h = "left", j = "down", k = "up", l = "right" }
for key, direction in pairs(DIRECTION) do
  rex.bind("ctrl+" .. key, "navigate", { key = key })
  rex.bind(P .. key, "pane.focus." .. direction)
  rex.bind(P .. "ctrl+" .. key, "pane.send_key", { key = "ctrl+" .. key })
end
rex.bind(P .. "a", "pane.send_key", { key = "ctrl+a" })

-- Resize mode: C-a r, then h/j/k/l as often as needed, escape to leave.
rex.bind(P .. "r", "client.mode.enter", { name = "resize" })
for key, direction in pairs(DIRECTION) do
  rex.bind("resize/" .. key, "pane.resize", { direction = direction })
end

-- vim-tmux-navigator: a pane running vim gets the key itself, as the control
-- character (C-h is byte 8), and moves between its own splits. Its config
-- hands focus back with `rex focus` at the edge. Any other pane gives up focus.
local VIM = { vi = true, vim = true, nvim = true, view = true, vimdiff = true }

rex.action {
  name = "navigate",
  title = "Navigate Panes and Vim Splits",
  args = { key = "string" },
  run = function(ctx, args)
    local terminal = "com.superlogical.terminal"
    local process = rex.block.call(terminal, "process", { block_id = ctx.block_id })
    if process and process.foreground and VIM[process.foreground.name] then
      rex.block.call(terminal, "write",
        { block_id = ctx.block_id, data = string.char(args.key:byte() - 96) })
    else
      rex.client.queue("pane.focus." .. DIRECTION[args.key])
    end
  end,
}

-- tmux's last-window: C-a C-a returns to the tab you were on before this one.
-- Rex has no such action, so this file remembers the current and previous tab
-- of each session. It looks whenever tab_key or last_tab runs, so a tab picked
-- with the mouse is noticed at the next of those keys.
local tabs = {} -- session id -> { current = window id, previous = window id }

local function look(ctx)
  local view = rex.call("session.view", { session_id = ctx.session_id })
  if not view then return end
  local seen = tabs[ctx.session_id] or {}
  tabs[ctx.session_id] = seen
  if seen.current ~= view.active_window_id then
    seen.previous, seen.current = seen.current, view.active_window_id
  end
  return seen, view
end

rex.action {
  name = "tab_key",
  title = "Tab Key",
  args = { action = "string", index = "integer?" },
  run = function(ctx, args)
    look(ctx)
    rex.client.queue(args.action, args.index and { index = args.index } or nil)
  end,
}

rex.action {
  name = "last_tab",
  title = "Go to Last Tab",
  run = function(ctx)
    local seen, view = look(ctx)
    if not seen then return end
    -- The app only changes tab when asked by position, so find the tab's place.
    for index, window in ipairs(view.windows) do
      if window.window_id == seen.previous then
        rex.client.queue("client.tab.goto", { index = index })
        seen.previous, seen.current = seen.current, seen.previous
        return
      end
    end
  end,
}
