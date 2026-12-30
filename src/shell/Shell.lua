-- The launcher shell: this fork's own launcher (LICENSE.MD, term 2 excludes
-- the upstream one).  main.lua drives it as its `Importer`: it gets every
-- LÖVE callback while no game runs and calls onBoot(version) to start one.
--
--   first run         the "send a game" screen (watch: Wi-Fi / QR, watch
--                     network, phone app, storage, adb; elsewhere: file
--                     picker and drag-and-drop); whatever ROM arrives is
--                     imported and opens
--   one game          opens straight into it, on its most recent save
--   several games     the game list (newest played first); hold a game for
--                     its saves
--   in game           hold two fingers (watch / touch), F1 or the gamepad
--                     Guide / long Back for the drawer (src/shell/Overlay.lua)
--
-- The upstream credit (LICENSE.MD, term 1) is on the splash shown at every
-- start, at the end of every list and on the About screen.

local GameVersion = require("src.core.GameVersion")
local RomImport = require("src.import.RomImport")
local Library = require("src.shell.Library")
local Screens = require("src.shell.Screens")
local Text = require("src.shell.Text")
local Theme = require("src.shell.Theme")
local Ui = require("src.shell.Ui")
local Watch = require("src.core.Watch")

local T = Text.t
local C = Theme.color

local Shell = {}
Shell.__index = Shell

local function now() return love.timer.getTime() end

local function osName()
  return (love.system and love.system.getOS and love.system.getOS()) or ""
end

local function mobile()
  local os_ = osName()
  return os_ == "Android" or os_ == "iOS"
end

-- opts: { screen = "games"|"inbox"|"about"|"saves", game, boot = version,
--         slot, newGame = bool, splash = bool }
function Shell.new(onBoot, opts)
  opts = opts or {}
  local self = setmetatable({
    onBoot = onBoot,
    stack = {},
    screen = nil,
    list = Ui.newList({}),
    notice = nil,
    t0 = now(),
    launcher = true,
  }, Shell)
  self.job = RomImport.new(function(version) self:_imported(version) end)
  self.L = Theme.layout()

  -- the gen 1 / 2 editor etc. read these off the launcher; keep them inert
  self.saveNotice = {}

  if opts.boot then
    self._pendingBoot = { version = opts.boot, slot = opts.slot, newGame = opts.newGame }
    self:_go("splash", { short = true }, true)
    return self
  end
  if opts.screen then
    if opts.screen ~= "games" and #Library.readyGames() > 0 then
      self:_go("games", nil, true)
      self:_go(opts.screen, { game = opts.game })
    else
      self:_go(opts.screen, { game = opts.game }, true)
    end
    return self
  end
  self:_go("splash", nil, true)
  -- a mobile picker copy / USB drop / adb push waiting in the save folder,
  -- or a ROM dropped into a handheld's lovegame/ folder
  if mobile() and self.job:importPersonal() then
    self:_go("importing", nil, true)
  elseif mobile() or self.job.dropFolder then
    local ready = {}
    for _, g in ipairs(Library.readyGames()) do ready[g.id] = true end
    if self.job:importPending(ready) then self:_go("importing", nil, true) end
  end
  return self
end

---------------------------------------------------------------- screens --

function Shell:_ctx()
  local ctx = self._ctxCache
  if ctx then return ctx end
  ctx = {
    boot = function(v, slot) self:boot(v, slot) end,
    newGame = function(v) self:boot(v, nil, true) end,
    go = function(screen, args) self:_go(screen, args) end,
    back = function() self:back() end,
  }
  if osName() ~= "iOS" then
    ctx.quit = function() love.event.quit() end
  end
  self._ctxCache = ctx
  return ctx
end

local LIST_SCREENS = { games = true, saves = true, about = true, error = true, inbox = true }

function Shell:_build()
  local ctx = self:_ctx()
  local s, a = self.screen, self.args or {}
  if s == "games" then return Screens.games(ctx) end
  if s == "saves" then return Screens.saves(ctx, a.game) end
  if s == "about" then return Screens.about(ctx) end
  if s == "error" then
    -- the action first, so it is on screen without scrolling
    local items = {
      { kind = "title", text = T("romRefused") },
      { kind = "chip", label = T("tryAgain"), icon = "rotate-ccw", tone = "primary",
        onTap = function() self:_go("inbox", nil, true) end },
      { kind = "text", text = tostring(self.job.detail or ""), tone = "caption" },
    }
    if #Library.readyGames() > 0 then
      items[#items + 1] = { kind = "chip", label = T("games"), icon = "layout-grid",
        onTap = function() self:_go("games", nil, true) end }
    end
    items[#items + 1] = Screens.credit()
    return items
  end
  if s == "inbox" then return self:_inboxItems() end
  return {}
end

-- the add-a-game screen everywhere except a watch (which shows the QR)
function Shell:_inboxItems()
  local items = { { kind = "title", text = T("addGame") } }
  local canPick = self:_canPick()
  if canPick then
    items[#items + 1] = { kind = "chip", label = T("chooseFile"), icon = "file-plus", tone = "primary",
      onTap = function() self:pick() end }
  end
  if not mobile() then
    items[#items + 1] = { kind = "text", text = T("dropHint"), tone = "muted" }
  end
  if not canPick or os.getenv("PORTMASTER") == "1" or os.getenv("HANDHELD") == "1" then
    local dir = love.filesystem.getSaveDirectory and love.filesystem.getSaveDirectory() or ""
    items[#items + 1] = { kind = "text", text = T("copyHint") .. " " .. dir, tone = "caption" }
  end
  if self.notice then
    items[#items + 1] = { kind = "text", text = self.notice, tone = "error" }
  end
  items[#items + 1] = { kind = "text", text = T("ownCopy"), tone = "caption" }
  items[#items + 1] = { kind = "section", text = T("supported") }
  for _, line in ipairs(Screens.supportedLines()) do
    items[#items + 1] = { kind = "text", text = line, tone = "caption" }
  end
  if #self.stack > 0 then
    items[#items + 1] = { kind = "chip", label = T("back"), icon = "chevron-left", compact = true,
      onTap = function() self:back() end }
  end
  items[#items + 1] = Screens.credit()
  return items
end

-- Switch screen.  replace = true does not keep the current one for Back.
function Shell:_go(screen, args, replace)
  -- the watch keeps listening while a ROM imports (the same send may carry
  -- the language ROM); it stops once the game opens or the player leaves
  if screen ~= "inbox" and screen ~= "importing" and screen ~= "error" then
    self:_leaveInbox()
  end
  if self.screen and not replace and self.screen ~= "splash" and self.screen ~= "importing" then
    self.stack[#self.stack + 1] = { screen = self.screen, args = self.args,
                                    scroll = self.list.scroll, focus = self.list.focus }
  end
  self.screen, self.args = screen, args
  self.enteredAt = now()
  if screen == "inbox" then self:_enterInbox() end
  if LIST_SCREENS[screen] then
    self.list:setItems(self:_build())
    self.list.focus = nil
    if self._padUsed then self.list:moveFocus(1, self.L) end
  end
end

function Shell:back()
  if self.job:busy() then return end
  local top = table.remove(self.stack)
  if not top then
    -- the root: a watch / phone app closes, like any other app
    if Watch.active() or osName() == "Android" then love.event.quit() end
    return
  end
  self:_leaveInbox()
  self.screen, self.args = top.screen, top.args
  self.enteredAt = now()
  if top.screen == "inbox" then self:_enterInbox() end
  if LIST_SCREENS[top.screen] then
    self.list:setItems(self:_build())
    self.list.scroll = top.scroll or 0
    self.list.focus = top.focus
  end
end

-- The splash is over: what the start screen does.
function Shell:_start()
  if self._pendingBoot then
    local b = self._pendingBoot
    self._pendingBoot = nil
    return self:boot(b.version, b.slot, b.newGame)
  end
  local kind, game = Library.startAction()
  if kind == "boot" then return self:boot(game) end
  if kind == "games" then return self:_go("games", nil, true) end
  self:_go("inbox", nil, true)
end

------------------------------------------------------------------ games --

-- Open a game: on `slot`, or on its most recent save; newGame = a fresh one.
function Shell:boot(version, slot, newGame)
  if self._handedOff or not version then return end
  if not RomImport.isReady(version) then return self:_go("inbox") end
  self:_leaveInbox()
  if newGame then Library.newSave(version) else Library.selectSave(version, slot) end
  Library.markPlayed(version)
  self._handedOff = true
  if self.onBoot then self.onBoot(version) end
end

function Shell:_imported(version)
  self.notice = nil
  RomImport.syncAndroidShortcuts(version)
  -- whatever was sent opens, on its newest save (a re-imported game keeps them)
  self._bootAt = { version = version, at = now() + 0.45 }
end

------------------------------------------------------------------ inbox --

function Shell:_watchInbox()
  return Watch.active() and require("src.shell.WatchInbox")
end

function Shell:_enterInbox()
  local WI = self:_watchInbox()
  if WI and not self._inboxOpen then WI.open(self.job) end
  self._inboxOpen = true
end

function Shell:_leaveInbox()
  if not self._inboxOpen then return end
  self._inboxOpen = false
  local WI = self:_watchInbox()
  if WI then WI.close(self.job) end
end

function Shell:_canPick()
  if mobile() then return love.system.pickFile ~= nil end
  -- handhelds have no picker: "Choose a ROM" scans the game folder
  if self.job.dropFolder then return true end
  if os.getenv("PORTMASTER") == "1" then return false end
  local ok, HostPicker = pcall(require, "src.core.HostPicker")
  return ok and HostPicker.available()
end

local function quote(s) return (s:gsub("'", "")) end

-- written by the Android picker when it brought no file ("cancelled:<name>"
-- when the player closed it, the name alone when the copy failed)
local PICK_FLAG = "pick_error.flag"

-- the Windows picker's throwaway copy (see pickerCommands)
local PICK_COPY_NAME = "gen1recomp_rom_pick.bin"

local function pickerCommands()
  local name = osName()
  local prompt = quote(T("chooseFile"))
  if name == "OS X" then
    return { ([[osascript -e 'POSIX path of (choose file with prompt "%s")' 2>/dev/null]]):format(prompt) }
  elseif name == "Windows" then
    local HostPicker = require("src.core.HostPicker")
    return { 'powershell -NoProfile -STA -Command "' .. table.concat({
      HostPicker.WIN_OPEN_DIALOG,
      "$d.Title='" .. prompt .. "';",
      "$d.Filter='ROM (*.gb;*.gbc;*.gba;*.zip)|*.gb;*.gbc;*.gba;*.zip|All files (*.*)|*.*';",
      HostPicker.WIN_SHOW,
      "$t=Join-Path $env:TEMP '" .. PICK_COPY_NAME .. "';",
      "Copy-Item -LiteralPath $d.FileName -Destination $t -Force;",
      "[Console]::OutputEncoding=[Text.Encoding]::UTF8;",
      "[Console]::Write($t)}",
    }) .. '"' }
  end
  local globs = "*.gb *.gbc *.gba *.zip *.GB *.GBC *.GBA *.ZIP"
  return {
    ([[zenity --file-selection --title="%s" --file-filter="ROM | %s" 2>/dev/null]]):format(prompt, globs),
    ([[kdialog --getopenfilename "$HOME" "%s|ROM" 2>/dev/null]]):format(globs),
  }
end

function Shell:pick()
  if self.job:busy() or self._pick then return end
  self.notice = nil
  if mobile() then
    local fn = love.system.pickFile
    love.filesystem.remove(PICK_FLAG)
    if fn and fn("rom") then
      self._mobilePick = now()
    else
      self.notice = T("pickerMissing")
      self.list:setItems(self:_build(), true)
    end
    return
  end
  if self.job.dropFolder then
    local ready = {}
    for _, g in ipairs(Library.readyGames()) do ready[g.id] = true end
    if self.job:importPending(ready) then
      self:_go("importing", nil, true)
    else
      self.notice = T("noRomInFolder")
      self.list:setItems(self:_build(), true)
    end
    return
  end
  local HostPicker = require("src.core.HostPicker")
  self._pick = HostPicker.start(pickerCommands())
  if not self._pick then
    self.notice = T("pickerMissing")
    self.list:setItems(self:_build(), true)
  end
end

function Shell:_pumpPick()
  if not self._pick then return end
  local HostPicker = require("src.core.HostPicker")
  local state, output = HostPicker.poll(self._pick)
  if state == "pending" then return end
  self._pick = nil
  output = tostring(output or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if output == "" then return end
  -- The Windows dialog copies the pick to %TEMP% (non-ASCII paths); that
  -- copy is ours and is deleted as soon as it has been read.
  local temporary = output:lower():find(PICK_COPY_NAME, 1, true) ~= nil
  self.job:startPath(output, { temporary = temporary })
end

-- The mobile picker copied the pick into the save folder.
function Shell:_pumpMobilePick()
  if not self._mobilePick then return end
  local flag = love.filesystem.read(PICK_FLAG)
  if flag then
    love.filesystem.remove(PICK_FLAG)
    self._mobilePick = nil
    if not flag:find("^cancelled:") then
      self.notice = T("pickFailed")
      self.list:setItems(self:_build(), true)
    end
    return
  end
  local ready = {}
  for _, g in ipairs(Library.readyGames()) do ready[g.id] = true end
  local picked = self.job:importPicked(ready)
  if picked == "error" then
    self._mobilePick = nil
    self:_go("error", nil, true)
  elseif picked == "working" then
    self._mobilePick = nil
  elseif picked then
    -- already imported: just open it
    self._mobilePick = nil
    self:boot(picked)
  elseif self.job:importPending(ready) then
    self._mobilePick = nil
  elseif now() - self._mobilePick > 120 then
    self._mobilePick = nil
  end
end

----------------------------------------------------------------- update --

function Shell:update(dt)
  self.L = Theme.layout()
  self.job:update(dt)
  local st = self.job.workState
  if st == "working" and self.screen ~= "importing" then
    self:_go("importing", nil, true)
  elseif st == "error" and self.screen == "importing" then
    self:_go("error", nil, true)
  end
  if self._bootAt and now() >= self._bootAt.at then
    local v = self._bootAt.version
    self._bootAt = nil
    return self:boot(v)
  end
  if self.screen == "splash" then
    local dur = (self.args and self.args.short) and 0.7 or Theme.motion.splash
    if now() - self.enteredAt >= dur or self._skipSplash then self:_start() end
    return
  end
  if self._inboxOpen then
    local WI = self:_watchInbox()
    if WI then WI.update(self.job, dt) end
  end
  if self.screen == "inbox" then
    self:_pumpPick()
    self:_pumpMobilePick()
  end
  if LIST_SCREENS[self.screen] and not (self.screen == "inbox" and self:_watchInbox()) then
    self.list:update(dt, self.L)
  end
  self:_padRepeat(dt)
end

------------------------------------------------------------------- draw --

function Shell:_drawSplash(L)
  local G = love.graphics
  local dp = Theme.dp
  local t = now() - self.enteredAt
  local a = math.min(1, t / 0.25)
  local fb = Theme.font(Theme.type.display, true)
  local fc = Theme.font(Theme.type.caption, false)
  local w = (L.round and L.R * 1.5) or math.min(L.w - 32 * dp, 420 * dp)
  G.setFont(fb)
  Ui.setColor(G, C.primary, a)
  G.printf(Text.BRAND, math.floor(L.cx - w / 2), math.floor(L.cy - fb:getHeight() * 1.1), w, "center")
  G.setFont(fc)
  Ui.setColor(G, C.onSurfaceVar, a)
  G.printf(Text.CREDIT_FULL, math.floor(L.cx - w / 2), math.floor(L.cy + 4 * dp), w, "center")
end

function Shell:_drawImporting(L)
  local G = love.graphics
  local dp = Theme.dp
  local job = self.job
  local p = tonumber(job.progress) or 0
  local cx, cy, r = Ui.progressRing(L, p > 0 and p or nil)
  local name = Screens.shortName(job.importing or job.completeVersion or "")
  local w = L.round and L.R * 1.62 or r * 2.6
  local ft = Theme.font(Theme.type.label, true)
  local fs = Theme.font(Theme.type.caption, false)
  local fd = Theme.font(Theme.type.display, true)
  G.setFont(ft)
  Ui.setColor(G, C.onSurface)
  local title = (job.workState == "complete") and T("imported"):format(name) or T("preparing"):format(name)
  title = Ui.ellipsize(ft, title, w)
  G.print(title, math.floor(cx - ft:getWidth(title) / 2), math.floor(cy - r * 0.40))
  G.setFont(fd)
  G.printf(("%d%%"):format(math.floor(p * 100 + 0.5)), math.floor(cx - w / 2),
    math.floor(cy - fd:getHeight() * 0.45), w, "center")
  G.setFont(fs)
  Ui.setColor(G, C.onSurfaceVar)
  G.printf(Ui.ellipsize(fs, tostring(job.status or ""), w), math.floor(cx - w / 2),
    math.floor(cy + r * 0.30), w, "center")
  Ui.setColor(G, C.muted)
  G.printf(T("firstTime"), math.floor(cx - w / 2), math.floor(cy + r * 0.30 + fs:getHeight() * 1.3), w, "center")
  if not L.round then
    -- a phone is narrower than 420 dp: wrap inside the screen, grow upwards
    local cw = math.min(L.w - 32 * dp, 420 * dp)
    local _, lines = fs:getWrap(Text.CREDIT_FULL, cw)
    G.printf(Text.CREDIT_FULL, math.floor(L.cx - cw / 2),
      math.floor(L.y + L.h - 8 * dp - math.max(2, #lines) * fs:getHeight()), cw, "center")
  end
end

function Shell:_drawRectChrome(L)
  local G = love.graphics
  local dp = Theme.dp
  local f = Theme.font(Theme.type.caption, true)
  G.setFont(f)
  Ui.setColor(G, C.primary)
  G.print(Text.BRAND, math.floor(L.x + Theme.space.l * dp), math.floor(L.y + Theme.space.s * dp))
end

function Shell:draw()
  local L = self.L or Theme.layout()
  local G = love.graphics
  G.push("all")
  G.origin()
  Ui.background(L)
  if self.screen == "splash" then
    self:_drawSplash(L)
  elseif self.screen == "importing" then
    self:_drawImporting(L)
  elseif self.screen == "inbox" and self:_watchInbox() then
    require("src.shell.WatchInbox").draw(self.job)
  elseif LIST_SCREENS[self.screen] then
    self.list:draw(L)
    if not L.round then self:_drawRectChrome(L) end
  end
  if L.round and self.screen ~= "inbox" and self.screen ~= "importing" then Ui.timeText(L) end
  G.pop()
end

------------------------------------------------------------------ input --

function Shell:_pointerDown(id, x, y)
  if self.screen == "splash" then self._skipSplash = true return end
  if self.screen == "inbox" and self:_watchInbox() then
    self._swipe = { id = id, x0 = x, y0 = y }
    require("src.shell.WatchInbox").pressStart(id)
    return
  end
  if LIST_SCREENS[self.screen] then self.list:pointerPressed(id, x, y) end
end

function Shell:_pointerMove(id, x, y)
  if self.screen == "inbox" and self:_watchInbox() then
    local s = self._swipe
    if s and s.id == id and (math.abs(x - s.x0) > 12 * Theme.dp or math.abs(y - s.y0) > 12 * Theme.dp) then
      require("src.shell.WatchInbox").pressCancel()
    end
    return
  end
  if LIST_SCREENS[self.screen] then self.list:pointerMoved(id, x, y, self.L) end
end

function Shell:_pointerUp(id, x, y)
  if self.screen == "inbox" and self:_watchInbox() then
    local s = self._swipe
    self._swipe = nil
    if s and s.id == id then
      local dx, dy = x - s.x0, y - s.y0
      if dx > self.L.R * 0.45 and math.abs(dx) > math.abs(dy) * 1.3 then
        require("src.shell.WatchInbox").pressCancel()
        return self:back()
      end
    end
    require("src.shell.WatchInbox").pressEnd(self.job, id)
    return
  end
  if LIST_SCREENS[self.screen] then
    local r = self.list:pointerReleased(id, x, y, self.L)
    if r == "back" then self:back() end
  end
end

function Shell:touchpressed(id, x, y) self:_pointerDown(id, x, y) end
function Shell:touchmoved(id, x, y) self:_pointerMove(id, x, y) end
function Shell:touchreleased(id, x, y) self:_pointerUp(id, x, y) end

function Shell:mousepressed(x, y, button, istouch)
  if istouch then return end
  if button == 2 and LIST_SCREENS[self.screen] then
    -- right click = hold (a game's saves)
    for _, it in ipairs(self.list.items) do
      local r = it._rect
      if r and it.onHold and x >= r[1] and x <= r[1] + r[3] and y >= r[2] and y <= r[2] + r[4] then
        return it.onHold(it)
      end
    end
    return
  end
  if button ~= 1 then return end
  self:_pointerDown("mouse", x, y)
end
function Shell:mousemoved(x, y, _, _, istouch)
  if istouch then return end
  self:_pointerMove("mouse", x, y)
end
function Shell:mousereleased(x, y, button, istouch)
  if istouch or button ~= 1 then return end
  self:_pointerUp("mouse", x, y)
end

function Shell:wheelmoved(_, y)
  if LIST_SCREENS[self.screen] and not (self.screen == "inbox" and self:_watchInbox()) then
    self.list:wheel(y, self.L)
  end
end

function Shell:_nav(dir)
  self._padUsed = true
  if LIST_SCREENS[self.screen] then self.list:moveFocus(dir, self.L) end
end

function Shell:_activate()
  if self.screen == "splash" then self._skipSplash = true return end
  if self.screen == "error" or LIST_SCREENS[self.screen] then
    if not self.list:activateFocus() then self.list:moveFocus(1, self.L) end
  end
end

function Shell:keypressed(key)
  if self.screen == "splash" then self._skipSplash = true return end
  -- the watch's hardware Back arrives as keypad Enter (WearGameActivity)
  if key == "kpenter" and Watch.active() then return self:back() end
  if key == "up" or key == "w" then return self:_nav(-1) end
  if key == "down" or key == "s" or key == "tab" then return self:_nav(1) end
  if key == "return" or key == "kpenter" or key == "space" then return self:_activate() end
  if key == "escape" or key == "backspace" or key == "acback" then return self:back() end
  if key == "o" and self.screen == "inbox" then return self:pick() end
  if key == "h" then self.list:holdFocus() end
end

function Shell:gamepadpressed(_, button)
  if button == "dpup" then return self:_nav(-1) end
  if button == "dpdown" then return self:_nav(1) end
  if button == "a" or button == "start" then return self:_activate() end
  if button == "b" or button == "back" then return self:back() end
  if button == "x" or button == "y" then self._padUsed = true return self.list:holdFocus() end
end

function Shell:gamepadaxis(_, axis, value)
  if axis ~= "lefty" then return end
  if math.abs(value) < 0.6 then self._axisDir = nil return end
  local dir = value > 0 and 1 or -1
  if self._axisDir ~= dir then
    self._axisDir = dir
    self._axisNext = now() + 0.4
    self:_nav(dir)
  end
end

function Shell:_padRepeat()
  if self._axisDir and now() >= (self._axisNext or 0) then
    self._axisNext = now() + 0.12
    self:_nav(self._axisDir)
  end
end

function Shell:joystickhat(_, _, direction)
  if direction == "u" then self:_nav(-1) elseif direction == "d" then self:_nav(1) end
end

function Shell:gamepadreleased() end
function Shell:joystickpressed() end
function Shell:joystickreleased() end
function Shell:joystickaxis() end
function Shell:textinput() end

function Shell:filedropped(file)
  if self.job:busy() then return end
  self.notice = nil
  self.job:filedropped(file)
  if self.job.workState == "error" then self:_go("error", nil, true) end
end

function Shell:focus(f)
  if f and self._mobilePick then self:_pumpMobilePick() end
end

-- main.lua hands the screen to the save editor / touch editor and back
function Shell:prepareOverlayHandoff() self.list:cancelPointer() end
function Shell:resumeAfterOverlay() end
function Shell:ignoreReturningPointer() self.list:cancelPointer() end
function Shell:savesChanged()
  if LIST_SCREENS[self.screen] then self.list:setItems(self:_build(), true) end
end

-- Kept for scripted runs (POKEPORT_IMPORT_ROM): import a ROM from a path.
function Shell:startPath(path) self.job:startPath(path) end

-- Scripted / import-only runs (POKEPORT_IMPORT_ROM, POKEPORT_IMPORT_ONLY):
-- main.lua's Importer around a bare RomImport job, progress on screen, no UI.
function Shell.headless(job)
  local h = { job = job, saveNotice = {} }
  local noop = function() end
  for _, name in ipairs({ "keypressed", "gamepadpressed", "gamepadreleased", "gamepadaxis",
      "joystickpressed", "joystickreleased", "joystickaxis", "joystickhat", "touchpressed",
      "touchmoved", "touchreleased", "mousepressed", "mousereleased", "mousemoved",
      "textinput", "focus", "wheelmoved", "prepareOverlayHandoff", "resumeAfterOverlay",
      "ignoreReturningPointer", "savesChanged" }) do
    h[name] = noop
  end
  function h:update(dt) self.job:update(dt) end
  function h:filedropped(file) self.job:filedropped(file) end
  function h:startPath(path) self.job:startPath(path) end
  function h:draw()
    local L = Theme.layout()
    Ui.background(L)
    Ui.progressRing(L, (tonumber(self.job.progress) or 0) > 0 and self.job.progress or nil)
  end
  return h
end

return Shell
