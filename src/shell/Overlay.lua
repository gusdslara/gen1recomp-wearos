-- The in-game drawer of the launcher shell: the running game's saves, a
-- new game, the game list, "send a game" and About, over a paused game.
--
-- Opens with: two fingers held still (watch: src/core/WatchGestures.lua;
-- phones / tablets: observeTouch below), F1, the gamepad Guide button or a
-- long press on gamepad Back.  main.lua routes input here while it is open
-- and skips Game:update, so the game stays exactly where it was.
--
-- Anything that leaves the game goes through Overlay.host.leave(shellOpts)
-- (main.lua: back to src/shell/Shell.lua, which boots the chosen save).

local GameVersion = require("src.core.GameVersion")
local Screens = require("src.shell.Screens")
local Theme = require("src.shell.Theme")
local Ui = require("src.shell.Ui")
local Watch = require("src.core.Watch")

local Overlay = {}

Overlay.HOLD = 0.6          -- seconds two fingers stay still to open it
Overlay.BACK_HOLD = 0.8     -- seconds gamepad Back is held to open it
Overlay.host = nil          -- { leave = fn(shellOpts), quit = fn() }

local state = nil           -- nil = closed
local touch = { ids = {}, n = 0, since = nil, fired = false }
local backDownAt = nil

local function now() return love.timer.getTime() end

function Overlay.isOpen() return state ~= nil end

local function resetGameInput()
  local WG = package.loaded["src.core.WatchGestures"]
  if WG and WG.reset and WG.touches then pcall(WG.reset, WG) end
  local ok, Input = pcall(require, "src.core.Input")
  if ok and Input and Input.reset then pcall(Input.reset, Input) end
end

local function rebuild()
  if not state then return end
  local top = state.stack[#state.stack]
  local items
  if top.screen == "about" then
    items = Screens.about(state.ctx)
  elseif top.screen == "confirm" then
    items = Screens.confirm(state.ctx, top.spec)
  else
    items = Screens.saves(state.ctx, state.version)
  end
  state.list:setItems(items)
  if state.padUsed then state.list:moveFocus(1, state.L) end
end

local function push(entry)
  state.stack[#state.stack + 1] = entry
  rebuild()
end

local function leave(opts)
  local host = Overlay.host
  Overlay.close()
  if host and host.leave then host.leave(opts) end
end

function Overlay.open()
  if state then return end
  local version = GameVersion.get()
  local current
  pcall(function() current = require("src.core.SaveData").activeSlot(version) end)
  resetGameInput()
  Ui.buzz(0.03)
  state = { version = version, stack = { { screen = "saves" } }, L = Theme.layout(),
            list = Ui.newList({}), openedAt = now() }
  local ctx = {
    inGame = version, current = current,
    resume = function() Overlay.close() end,
    back = function() Overlay.back() end,
    boot = function(v, slot) leave({ boot = v, slot = slot }) end,
    newGame = function(v) leave({ boot = v, newGame = true }) end,
    go = function(screen)
      if screen == "about" then return push({ screen = "about" }) end
      leave({ screen = screen })
    end,
    confirm = function(spec) push({ screen = "confirm", spec = spec }) end,
  }
  if (love.system.getOS and love.system.getOS()) ~= "iOS" then
    ctx.quit = function()
      local host = Overlay.host
      Overlay.close()
      if host and host.quit then host.quit() else love.event.quit() end
    end
  end
  state.ctx = ctx
  rebuild()
end

function Overlay.close()
  if not state then return end
  state = nil
  touch.ids, touch.n, touch.since, touch.fired = {}, 0, nil, false
  resetGameInput()
end

function Overlay.back()
  if not state then return end
  if #state.stack > 1 then
    table.remove(state.stack)
    rebuild()
  else
    Overlay.close()
  end
end

function Overlay.toggle()
  if state then Overlay.close() else Overlay.open() end
end

------------------------------------------------------------ open gestures --

-- Phones / tablets (the watch has its own detector): two fingers held still.
-- Passive: the game still gets the touches.  Returns nothing.
function Overlay.observeTouch(kind, id, x, y)
  if state or Watch.active() then return end
  if kind == "pressed" then
    touch.ids[id] = { x = x, y = y, x0 = x, y0 = y, t = now() }
    touch.n = touch.n + 1
    if touch.n == 2 then touch.since, touch.fired = now(), false else touch.since = nil end
  elseif kind == "moved" then
    local t = touch.ids[id]
    if t then
      t.x, t.y = x, y
      local slop = 14 * Theme.dp
      if math.abs(x - t.x0) > slop or math.abs(y - t.y0) > slop then touch.since = nil end
    end
  elseif kind == "released" then
    if touch.ids[id] then
      touch.ids[id] = nil
      touch.n = math.max(0, touch.n - 1)
    end
    touch.since = nil
  end
end

-- Every frame while a game runs (open or not): the held-touch and held-Back
-- openers.
function Overlay.poll()
  if state then return end
  if touch.since and not touch.fired and touch.n == 2 and now() - touch.since >= Overlay.HOLD then
    touch.fired = true
    return Overlay.open()
  end
  local down = false
  if love.joystick and love.joystick.getJoysticks then
    for _, j in ipairs(love.joystick.getJoysticks()) do
      if j:isGamepad() and j:isGamepadDown("back") then down = true break end
    end
  end
  if down then
    backDownAt = backDownAt or now()
    if now() - backDownAt >= Overlay.BACK_HOLD then
      backDownAt = math.huge
      Overlay.open()
    end
  else
    backDownAt = nil
  end
end

-- Keys / buttons that open it while the game runs.  True when consumed.
function Overlay.gameKey(key)
  if key == "f1" then Overlay.open() return true end
  return false
end

function Overlay.gameButton(button)
  if button == "guide" then Overlay.open() return true end
  return false
end

--------------------------------------------------------------- while open --

function Overlay.update(dt)
  if not state then return end
  state.L = Theme.layout()
  state.list:update(dt, state.L)
  if state.axisDir and now() >= (state.axisNext or 0) then
    state.axisNext = now() + 0.12
    state.padUsed = true
    state.list:moveFocus(state.axisDir, state.L)
  end
end

function Overlay.draw()
  if not state then return end
  local G = love.graphics
  local L = state.L
  local a = math.min(1, (now() - state.openedAt) / Theme.motion.fade)
  G.push("all")
  G.origin()
  local w, h = G.getDimensions()
  Ui.setColor(G, Theme.color.scrim, a)
  G.rectangle("fill", 0, 0, w, h)
  if L.round then
    Ui.setColor(G, Theme.color.bgRound, 0.9 * a)
    G.circle("fill", L.cx, L.cy, L.R, 96)
  end
  state.list:draw(L)
  if L.round then Ui.timeText(L, a) end
  G.pop()
end

function Overlay.pointerPressed(id, x, y)
  if not state then return end
  -- the fingers that opened it are still down: ignore until they lift
  if now() - state.openedAt < 0.25 then state.ignore = state.ignore or {} state.ignore[id] = true return end
  state.list:pointerPressed(id, x, y)
end

function Overlay.pointerMoved(id, x, y)
  if not state or (state.ignore and state.ignore[id]) then return end
  state.list:pointerMoved(id, x, y, state.L)
end

function Overlay.pointerReleased(id, x, y)
  if not state then return end
  if state.ignore and state.ignore[id] then state.ignore[id] = nil return end
  local r = state.list:pointerReleased(id, x, y, state.L)
  if r == "back" and state then Overlay.back() end
end

function Overlay.wheelmoved(_, y)
  if state then state.list:wheel(y, state.L) end
end

function Overlay.keypressed(key)
  if not state then return end
  if key == "f1" or key == "escape" or key == "backspace" or key == "acback"
      or (key == "kpenter" and Watch.active()) then
    return Overlay.back()
  end
  if key == "up" or key == "w" then state.padUsed = true return state.list:moveFocus(-1, state.L) end
  if key == "down" or key == "s" or key == "tab" then state.padUsed = true return state.list:moveFocus(1, state.L) end
  if key == "return" or key == "kpenter" or key == "space" then state.list:activateFocus() end
end

function Overlay.gamepadpressed(button)
  if not state then return end
  if button == "guide" or button == "b" or button == "back" then return Overlay.back() end
  if button == "dpup" then state.padUsed = true return state.list:moveFocus(-1, state.L) end
  if button == "dpdown" then state.padUsed = true return state.list:moveFocus(1, state.L) end
  if button == "a" or button == "start" then
    if not state.list:activateFocus() then state.padUsed = true state.list:moveFocus(1, state.L) end
  end
end

function Overlay.gamepadaxis(axis, value)
  if not state or axis ~= "lefty" then return end
  if math.abs(value) < 0.6 then state.axisDir = nil return end
  local dir = value > 0 and 1 or -1
  if state.axisDir ~= dir then
    state.axisDir = dir
    state.axisNext = now() + 0.4
    state.padUsed = true
    state.list:moveFocus(dir, state.L)
  end
end

return Overlay
