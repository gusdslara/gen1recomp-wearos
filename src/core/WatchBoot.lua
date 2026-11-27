-- Wear OS boot: open like a native game, never through the desktop launcher.
--
-- No build carries a ROM (debug included).  When the private game data has
-- not been generated yet, a round "send the ROM" screen waits for the
-- player's own ROM, which can arrive several ways, all picked up on their own:
--   - over Wi-Fi: the watch shows a URL and its QR code; a phone or PC on
--     the same network (or a phone sharing its hotspot) opens it, picks the
--     .gba and sends it;
--   - over the watch's own network, where there is no router: a long press
--     opens it; step 1 shows the QR that joins it, a tap shows step 2, the
--     page's QR;
--   - over Bluetooth, from the companion phone app (mobile/android/companion);
--   - from anywhere in the watch's storage (Download/, ...), once "All files
--     access" is allowed (a tap on the screen opens that setting);
--   - adb push into the save folder.
-- The Wi-Fi server, watch network, Bluetooth link and storage search are
-- Android code (mobile/android/wear/src/main/java/.../RomInbox.java); this
-- side tells it when a ROM is wanted and draws what it reports (inbox files
-- below).  A ROM that lands in the save folder is imported; the copy is
-- deleted after a successful import.
-- A round progress screen runs during the import and the game boots as soon
-- as it finishes; later launches go straight into the game.
-- Closing the game on the watch exits the app (main.lua / WearGameActivity).

local Watch = require("src.core.Watch")
local WatchText = require("src.core.WatchText")

local WatchBoot = {}

WatchBoot.POLL_SECONDS = 1.5
WatchBoot.INBOX_SECONDS = 0.4
-- a press this long on the waiting screen toggles the watch's own network
WatchBoot.LONG_PRESS = 0.7
-- how long the "no own network here" note stays up
WatchBoot.NET_FAIL_SECONDS = 8
local ROM_BYTES = 16 * 1024 * 1024

-- A .gba of the right size sitting at the save-directory root that has not
-- been tried in its current state.  Only names and sizes are looked at here;
-- the importer reads and verifies (SHA-1) the one returned.
local function pendingSaveDirRom(imp)
  local fs = love.filesystem
  local okList, items = pcall(fs.getDirectoryItems, "")
  if not okList or type(items) ~= "table" then return nil end
  table.sort(items)
  imp._watchTried = imp._watchTried or {}
  for _, name in ipairs(items) do
    if name:lower():match("%.gba$") then
      local okInfo, info = pcall(fs.getInfo, name, "file")
      if okInfo and info and info.size == ROM_BYTES then
        local key = name .. ":" .. tostring(info.modtime)
        if not imp._watchTried[key] then
          imp._watchTried[key] = true
          return name
        end
      end
    end
  end
  return nil
end

local function swallow() end

local function startFromSaveDir(imp)
  local name = pendingSaveDirRom(imp)
  if not name then return false end
  local ok, data = pcall(love.filesystem.read, name)
  if not ok or type(data) ~= "string" then return false end
  print("[watch] importing ROM from the save folder: " .. name)
  -- bare name: the importer deletes this copy once the import succeeds
  imp:startData(data, name)
  return true
end

------------------------------------------------------------------ inbox --
-- Two small files in the app's external files folder (POKEPORT_ROM_INBOX,
-- set by WearGameActivity): rom_inbox_ctl.txt is written here (want, done,
-- save, perm, hotspot), and rom_inbox_status.txt by RomInbox.java
-- ("key=value" lines: state, wifi, url, qrsize, qr, progress, via, msg, perm,
-- hotspot = off|starting|on, hsfails, and while the watch network is up:
-- ssid, jqrsize, jqr = the QR that joins it).

local inbox = {
  status = nil, ctl = nil, perm = 0, done = false,
  hotspot = false,  -- the player asked for the watch's own network
  hsOn = false,     -- it came up since that request
  hsFails = nil,    -- failure count last seen (Java counts them)
  step = 1,         -- watch network screen: 1 = join QR, 2 = page QR
  failUntil = 0,    -- "no own network here" note shown until then
  pressId = nil, pressAt = nil, pressFired = false,
}
WatchBoot.inbox = inbox

local function inboxDir()
  local dir = os.getenv("POKEPORT_ROM_INBOX")
  if dir and dir ~= "" then return dir end
  return nil
end

local function writeFile(path, text)
  local f = io.open(path .. ".tmp", "wb")
  if not f then return false end
  f:write(text)
  f:close()
  if not os.rename(path .. ".tmp", path) then
    os.remove(path)
    os.rename(path .. ".tmp", path)
  end
  return true
end

-- want: a ROM is needed now (not while one imports); done: the game booted.
local function writeCtl(imp)
  local dir = inboxDir()
  if not dir then return end
  local state = imp and imp.workState
  local want = not inbox.done and state ~= "working" and state ~= "complete"
  local save = (love.filesystem.getSaveDirectory and love.filesystem.getSaveDirectory()) or ""
  local text = table.concat({
    "want=" .. (want and "1" or "0"),
    "done=" .. (inbox.done and "1" or "0"),
    "save=" .. save,
    "perm=" .. inbox.perm,
    -- kept on while a ROM imports: the same send may still carry the
    -- language ROMs (RomInbox keeps serving for a while after a file)
    "hotspot=" .. ((inbox.hotspot and not inbox.done) and "1" or "0"),
    "",
  }, "\n")
  if text ~= inbox.ctl and writeFile(dir .. "/rom_inbox_ctl.txt", text) then
    inbox.ctl = text
  end
end

local function readStatus()
  local dir = inboxDir()
  if not dir then inbox.status = nil return end
  local f = io.open(dir .. "/rom_inbox_status.txt", "rb")
  if not f then return end
  local text = f:read("*a")
  f:close()
  if not text or text == inbox.raw then return end
  inbox.raw = text
  local st = {}
  for line in text:gmatch("[^\n]+") do
    local k, v = line:match("^(%w+)=(.*)$")
    if k then st[k] = v end
  end
  inbox.status = st
  WatchBoot.syncHotspot(st, love.timer and love.timer.getTime() or 0)
end

-- Follows the watch network's state: drops the request when Android reports
-- a failure (and shows a note) or when the network went away on its own.
function WatchBoot.syncHotspot(st, now)
  local fails = tonumber(st.hsfails) or 0
  if inbox.hsFails == nil then inbox.hsFails = fails end
  if fails > inbox.hsFails then
    inbox.hsFails = fails
    if inbox.hotspot then
      inbox.hotspot = false
      inbox.hsOn = false
      inbox.failUntil = (now or 0) + WatchBoot.NET_FAIL_SECONDS
    end
  end
  if st.hotspot == "on" then
    if not inbox.hsOn then inbox.step = 1 end
    inbox.hsOn = true
  elseif inbox.hsOn and st.hotspot == "off" then
    inbox.hsOn = false
    inbox.hotspot = false
  end
end

-- Long press: the watch's own Wi-Fi network on/off (for places with no
-- router at all).  Only on the Android waiting screen.
function WatchBoot.toggleHotspot(imp)
  if imp.workState == "working" or imp.workState == "complete" or not inbox.status then return end
  inbox.hotspot = not inbox.hotspot
  inbox.hsOn = false
  inbox.step = 1
  inbox.failUntil = 0
  writeCtl(imp)
end

-- A tap on the waiting screen: with the watch network up it flips between
-- its two steps; otherwise it asks Android for "All files access", which the
-- storage search needs on Wear OS 4+ to see other apps' files.
local function onTap(imp)
  local st = inbox.status
  if imp.workState == "working" or not st then return end
  if inbox.hotspot and st.hotspot == "on" then
    inbox.step = (inbox.step == 1) and 2 or 1
    return
  end
  if st.perm ~= "0" then return end
  inbox.perm = inbox.perm + 1
  writeCtl(imp)
end
WatchBoot._onTap = onTap

local function pressStart(id)
  if inbox.pressAt then return end -- a second finger: ignored
  inbox.pressId = id
  inbox.pressAt = love.timer.getTime()
  inbox.pressFired = false
end

local function pressEnd(imp, id)
  if not inbox.pressAt or inbox.pressId ~= id then return end
  inbox.pressAt = nil
  inbox.pressId = nil
  if not inbox.pressFired then onTap(imp) end
end

-- Fires the long press while the finger is still down.
local function pressUpdate(imp)
  if inbox.pressAt and not inbox.pressFired
      and love.timer.getTime() - inbox.pressAt >= WatchBoot.LONG_PRESS then
    inbox.pressFired = true
    WatchBoot.toggleHotspot(imp)
  end
end

------------------------------------------------------------------ start --

-- Creates the headless importer main.lua drives while the game is not ready.
-- Always returns it (the caller installs it as main.lua's Importer): it is
-- either already importing (bundled ROM, or one found in the save folder) or
-- waiting for a ROM to appear there.
function WatchBoot.start(RomImporter, onDone)
  local imp = RomImporter.new(function(v)
    -- the game is ready: stop the inbox, and look again for the language
    -- ROM (it may have come over Wi-Fi together with the game ROM)
    inbox.done = true
    writeCtl(nil)
    pcall(function() require("src.core.WatchTranslate").start(v or "firered") end)
    onDone(v)
  end, { launcher = false })
  imp._watchImport = true
  -- The launcher's input handlers expect its view; nothing to click here.
  for _, name in ipairs({ "touchpressed", "touchmoved", "touchreleased",
      "mousepressed", "mousereleased", "mousemoved", "keypressed",
      "textinput", "gamepadpressed", "gamepadreleased", "gamepadaxis",
      "joystickpressed", "joystickreleased", "joystickaxis", "joystickhat",
      "filedropped", "focus" }) do
    imp[name] = swallow
  end
  imp.touchpressed = function(_, id) pressStart(id) end
  imp.touchreleased = function(self, id) pressEnd(self, id) end
  imp.mousepressed = function(_, _, _, _, isTouch) if not isTouch then pressStart("mouse") end end
  imp.mousereleased = function(self, _, _, _, isTouch) if not isTouch then pressEnd(self, "mouse") end end
  imp._watchPoll = 0
  imp._watchInbox = 0
  imp.update = function(self, dt)
    pressUpdate(self)
    self._watchInbox = (self._watchInbox or 0) - (dt or 0)
    if self._watchInbox <= 0 then
      self._watchInbox = WatchBoot.INBOX_SECONDS
      writeCtl(self)
      readStatus()
    end
    if self.workState ~= "working" then
      self._watchPoll = (self._watchPoll or 0) - (dt or 0)
      if self._watchPoll <= 0 then
        self._watchPoll = WatchBoot.POLL_SECONDS
        startFromSaveDir(self)
      end
    end
    return RomImporter.update(self, dt)
  end

  -- RomImporter.new already starts on a ROM it finds in the save folder.
  if imp.workState ~= "working" then startFromSaveDir(imp) end
  writeCtl(imp)
  return imp
end

-- Back-compat name used by older main.lua patches.
function WatchBoot.startBundledImport(RomImporter, onDone)
  return WatchBoot.start(RomImporter, onDone)
end

------------------------------------------------------------------- draw --

local function fonts(R)
  if not WatchBoot._font or WatchBoot._fontR ~= R then
    local G = love.graphics
    local dpi = (G.getDPIScale and G.getDPIScale()) or 1
    local k = math.max(1, math.floor(R * dpi / 170 + 0.5))
    WatchBoot._font = WatchText.font(22 * k)
    WatchBoot._small = WatchText.font(11 * k)
    WatchBoot._fontR = R
  end
  return WatchBoot._font, WatchBoot._small
end

-- One line centred at height `y` (ink centre, LOVE units): the first font in
-- `list` that fits the circle's width there, else the last one.
local function line(G, list, text, cx, cy, R, y, color)
  local font
  for _, f in ipairs(list) do
    font = f
    local h = f:getHeight()
    local dy = math.max(math.abs(y - h * 0.36 - cy), math.abs(y + h * 0.36 - cy))
    local chord = dy < R and 2 * math.sqrt(R * R - dy * dy) * 0.9 or 0
    if f:getWidth(text) <= chord then break end
  end
  G.setFont(font)
  G.setColor(color[1], color[2], color[3], color[4] or 1)
  local w = font:getWidth(text)
  G.print(text, math.floor(cx - w / 2), math.floor(y - font:getHeight() * 0.48))
end

local WHITE, DIM, FAINT = { 1, 1, 1, 1 }, { 1, 1, 1, 0.75 }, { 1, 1, 1, 0.5 }
local GOOD, BAD = { 0.5, 0.9, 0.5, 1 }, { 1, 0.5, 0.42, 1 }

local function drawQr(G, st, cx, top, side)
  local n = tonumber(st.qrsize)
  local bits = st.qr
  if not n or n < 1 or not bits or #bits < n * n then return false end
  local dpi = (G.getDPIScale and G.getDPIScale()) or 1
  -- whole real pixels per module, with a 2-module white margin
  local px = math.max(1, math.floor(side * dpi / (n + 4)))
  local m = px / dpi
  local full = m * (n + 4)
  local x0 = math.floor((cx - full / 2) * dpi) / dpi
  local y0 = math.floor((top + (side - full) / 2) * dpi) / dpi
  G.setColor(1, 1, 1, 1)
  G.rectangle("fill", x0, y0, full, full, m, m)
  G.setColor(0, 0, 0, 1)
  for y = 0, n - 1 do
    local row = y * n
    local x = 0
    while x < n do
      if bits:byte(row + x + 1) == 49 then -- "1": one run of dark modules
        local run = x
        while run + 1 < n and bits:byte(row + run + 2) == 49 do run = run + 1 end
        G.rectangle("fill", x0 + (x + 2) * m, y0 + (y + 2) * m, (run - x + 1) * m, m)
        x = run + 1
      else
        x = x + 1
      end
    end
  end
  return true
end

local function spinner(G, cx, y, r, lw, accent, t)
  local a = t * 4
  G.setLineWidth(math.max(3, lw * 0.6))
  G.setColor(accent[1], accent[2], accent[3], 1)
  G.arc("line", "open", cx, y, r, a, a + 1.4, 20)
end

-- The watch's own network: starting, step 1 (join QR) or step 2 (page QR).
local function drawWatchNet(G, st, cx, cy, R, big, small, lw, accent, t)
  local both = { big, small }
  if st.hotspot ~= "on" or not inbox.hsOn then
    line(G, both, WatchText.t("sendRom"), cx, cy, R, cy - R * 0.79, WHITE)
    spinner(G, cx, cy - R * 0.36, R * 0.13, lw, accent, t)
    line(G, both, WatchText.t("netStarting"), cx, cy, R, cy - R * 0.11, DIM)
    line(G, both, WatchText.t("netHoldOff"), cx, cy, R, cy + R * 0.66, FAINT)
    return
  end
  if inbox.step == 2 then
    line(G, both, WatchText.t("netStep2"), cx, cy, R, cy - R * 0.79, WHITE)
    if st.url and drawQr(G, st, cx, cy - R * 0.67, R * 0.88) then
      line(G, both, st.url, cx, cy, R, cy + R * 0.34, WHITE)
    else
      spinner(G, cx, cy - R * 0.30, R * 0.13, lw, accent, t)
      line(G, both, WatchText.t("netWaitIp"), cx, cy, R, cy - R * 0.05, DIM)
    end
    line(G, both, WatchText.t("netTapBack"), cx, cy, R, cy + R * 0.50, accent)
  else
    line(G, both, WatchText.t("netStep1"), cx, cy, R, cy - R * 0.79, WHITE)
    drawQr(G, { qrsize = st.jqrsize, qr = st.jqr }, cx, cy - R * 0.67, R * 0.88)
    if st.ssid and st.ssid ~= "" then
      line(G, both, st.ssid, cx, cy, R, cy + R * 0.34, WHITE)
    end
    line(G, both, WatchText.t("netTapNext"), cx, cy, R, cy + R * 0.50, accent)
  end
  line(G, { small }, WatchText.t("netHoldOff"), cx, cy, R, cy + R * 0.66, FAINT)
end

-- The waiting screen when the Android side reports: URL + QR, Wi-Fi coming
-- up, no Wi-Fi, the watch network, a transfer in progress, and what happened
-- to the last file.  Short tips rotate under the QR: the phone app
-- (Bluetooth) and the long press for the watch network.
local function drawInbox(G, imp, st, cx, cy, R, big, small, lw, accent, t)
  local both = { big, small }
  local title = imp.workState == "error" and "romRefused" or "sendRom"
  local state = st.state or "waiting"
  local p = tonumber(st.progress)

  if state == "receiving" or state == "checking" then
    p = p or 100
    G.setLineWidth(lw)
    G.setColor(accent[1], accent[2], accent[3], 1)
    G.arc("line", "open", cx, cy, R - lw, -math.pi / 2, -math.pi / 2 + (p / 100) * 2 * math.pi, 64)
    line(G, both, WatchText.t("receiving"), cx, cy, R, cy - R * 0.18, WHITE)
    line(G, { big }, ("%d%%"):format(p), cx, cy, R, cy + R * 0.12, WHITE)
    if st.via == "bt" or st.via == "wifi" then
      line(G, both, WatchText.t(st.via == "bt" and "viaBt" or "viaWifi"), cx, cy, R, cy + R * 0.40, DIM)
    end
    return
  end

  if inbox.hotspot then
    return drawWatchNet(G, st, cx, cy, R, big, small, lw, accent, t)
  end

  line(G, both, WatchText.t(title), cx, cy, R, cy - R * 0.79, WHITE)
  local note, noteColor
  if st.msg and st.msg ~= "" then
    note, noteColor = st.msg, (state == "accepted") and GOOD or BAD
  end
  local netFail = t < (inbox.failUntil or 0)
  if netFail then note, noteColor = WatchText.t("netFail"), BAD end
  local tips = { "tipPhoneApp", "tipHoldNet" }
  local tip = WatchText.t(tips[math.floor(t / 3.5) % #tips + 1])

  local qrShown = st.url and drawQr(G, st, cx, cy - R * 0.67, R * 0.88)
  if qrShown then
    line(G, both, st.url, cx, cy, R, cy + R * 0.34, WHITE)
    if note then
      line(G, both, note, cx, cy, R, cy + R * 0.50, noteColor)
    else
      -- the Wi-Fi hint, then the other routes, in turn
      local k = math.floor(t / 3.5) % 3
      local text = k == 0 and WatchText.t("scanHint") or WatchText.t(tips[k])
      line(G, both, text, cx, cy, R, cy + R * 0.50, DIM)
    end
  else
    if st.wifi == "none" then
      line(G, both, WatchText.t("noWifi"), cx, cy, R, cy - R * 0.50, BAD)
      line(G, both, WatchText.t("noWifi2"), cx, cy, R, cy - R * 0.33, DIM)
      line(G, both, WatchText.t("noWifi3"), cx, cy, R, cy - R * 0.19, DIM)
    else
      spinner(G, cx, cy - R * 0.36, R * 0.13, lw, accent, t)
      line(G, both, WatchText.t("wifiOn"), cx, cy, R, cy - R * 0.11, DIM)
    end
    line(G, both, WatchText.t("pushTo"), cx, cy, R, cy + R * 0.04, FAINT)
    local dir = (love.filesystem.getSaveDirectory and love.filesystem.getSaveDirectory()) or ""
    dir = dir:gsub("^/storage/emulated/0", "/sdcard")
    line(G, { small }, dir, cx, cy, R, cy + R * 0.17, DIM)
    if note then line(G, both, note, cx, cy, R, cy + R * 0.38, noteColor) end
    if not netFail then line(G, both, tip, cx, cy, R, cy + R * 0.52, DIM) end
  end

  if netFail then
    -- second half of the note, where the storage line usually goes
    line(G, both, WatchText.t("netFail2"), cx, cy, R, cy + R * (qrShown and 0.66 or 0.52), DIM)
    if qrShown then return end
  end
  if st.perm == "0" then
    line(G, both, WatchText.t("tapSearch"), cx, cy, R, cy + R * 0.66, accent)
  elseif st.perm == "1" then
    line(G, both, WatchText.t("searching"), cx, cy, R, cy + R * 0.66, FAINT)
  end
end

-- Round, watch-sized screen for the import (or the wait for a ROM).
function WatchBoot.draw(imp)
  local G = love.graphics
  local cx, cy, R = Watch.face()
  G.push("all")
  G.origin()
  G.clear(0, 0, 0, 1)
  local t = love.timer.getTime()
  local state = imp.workState
  local p = math.max(0, math.min(1, tonumber(imp.progress) or 0))
  local lw = math.max(4, R * 0.05)
  local accent = { 0.95, 0.35, 0.2 }
  local st = inbox.status
  local inboxScreen = st and state ~= "working" and state ~= "complete"
  G.setLineWidth(lw)
  G.setColor(1, 1, 1, 0.12)
  G.circle("line", cx, cy, R - lw, 64)
  if inboxScreen then
    -- drawn by drawInbox
  elseif state == "error" then
    G.setColor(1, 0.35, 0.3, 1)
    G.circle("line", cx, cy, R - lw, 64)
  elseif state == "working" and p > 0 then
    G.setColor(accent[1], accent[2], accent[3], 1)
    G.arc("line", "open", cx, cy, R - lw, -math.pi / 2, -math.pi / 2 + p * 2 * math.pi, 64)
  elseif state == "working" then
    local a = t * 4
    G.setColor(accent[1], accent[2], accent[3], 1)
    G.arc("line", "open", cx, cy, R - lw, a, a + 1.2, 24)
  else
    -- waiting for a ROM: a slow breathing ring
    local k = 0.35 + 0.25 * math.sin(t * 2)
    G.setColor(accent[1], accent[2], accent[3], k)
    G.circle("line", cx, cy, R - lw, 64)
  end
  local big, small = fonts(R)
  local maxW = R * 1.45
  local function centered(font, text, y, alpha)
    G.setFont(font)
    G.setColor(1, 1, 1, alpha or 1)
    G.printf(text, cx - maxW / 2, math.floor(y), maxW, "center")
  end
  if state == "working" or state == "complete" then
    centered(big, WatchText.t("preparing"), cy - R * 0.32)
    centered(small, tostring(imp.status or ""), cy - R * 0.08, 0.75)
    centered(big, ("%d%%"):format(math.floor(p * 100 + 0.5)), cy + R * 0.16)
    centered(small, WatchText.t("firstTime"), cy + R * 0.42, 0.5)
  elseif inboxScreen then
    drawInbox(G, imp, st, cx, cy, R, big, small, lw, accent, t)
  else
    -- no Android inbox (desktop preview): the adb instructions
    local title = WatchText.t(state == "error" and "romRefused" or "sendRom")
    centered(big, title, cy - R * 0.62)
    local detail
    if state == "error" then
      detail = tostring(imp.detail or "")
    else
      detail = "Pokemon FireRed (USA) v1.0 .gba"
    end
    centered(small, detail, cy - R * 0.42, 0.8)
    centered(small, WatchText.t("pushTo"), cy - R * 0.12, 0.6)
    local dir = (love.filesystem.getSaveDirectory and love.filesystem.getSaveDirectory()) or ""
    dir = dir:gsub("^/storage/emulated/0", "/sdcard")
    centered(small, dir, cy + R * 0.02, 0.9)
    centered(small, WatchText.t("autoStart"), cy + R * 0.55, 0.5)
  end
  G.pop()
end

return WatchBoot
