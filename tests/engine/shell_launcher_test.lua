-- The fork's own launcher (src/shell): start decision, newest save, credit.
package.path = "./?.lua;./?/init.lua;" .. package.path
if not _G.love then _G.love = require("tests.love_stub") end

local T = require("tests.harness")
local check, eq = T.check, T.eq

local NOW = 1800000000
local opts = {}
local active = {}
local SLOTS = {
  firered = {
    { id = "slot1", exists = true, name = "OLD", t = NOW - 86400 * 3 },
    { id = "slot2", exists = true, name = "NEW", t = NOW - 60 },
    { id = "slot3", exists = false },
  },
}
package.loaded["src.core.SaveData"] = {
  loadOptions = function() return opts end,
  saveOptions = function(o) for k, v in pairs(o) do opts[k] = v end return true end,
  listSlots = function(v) return SLOTS[v] or {} end,
  activeSlot = function(v) return active[v] end,
  setActiveSlot = function(v, id) active[v] = id end,
  createSlot = function() return "slot9" end,
  slotModtime = function(v, id)
    for _, s in ipairs(SLOTS[v] or {}) do if s.id == id then return s.t end end
  end,
}
package.loaded["src.import.SecretGames"] = { visible = function() return true end,
  order = function() return require("src.core.GameVersion").ORDER end }

local Library = require("src.shell.Library")
Library._now = function() return NOW end
local ready = {}
Library._isReady = function(id) return ready[id] == true end
package.loaded["src.import.RomImport"] = { isReady = Library._isReady,
  needsReimport = function() return false end }

eq(Library.startAction(), "inbox", "nothing imported: the send-a-game screen")
ready.firered = true
local kind, game = Library.startAction()
eq(kind, "boot", "one game: straight into it")
eq(game, "firered", "the only game")
ready.red = true
opts.shell = { lastPlayed = { red = NOW - 10, firered = NOW - 1000 } }
kind, game = Library.startAction()
eq(kind, "games", "several games: the list")
eq(Library.readyGames()[1].id, "red", "the most recently played first")

local saves = Library.saves("firered")
eq(#saves, 2, "empty slots are not saves")
eq(saves[1].id, "slot2", "newest save first")
eq(Library.selectSave("firered"), "slot2", "a game opens on its newest save")
eq(active.firered, "slot2", "and makes it the active slot")
eq(Library.selectSave("firered", "slot1"), "slot1", "or on the one picked")
eq(Library.newSave("firered"), "slot9", "new game: a fresh slot")
eq(active.firered, "slot9", "made active")

local Text = require("src.shell.Text")
check(Text.CREDIT_FULL:find("Based on the Pokemon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC", 1, true) == 1,
  "the LICENSE.MD term 1 credit text")
check(Text.CREDIT_FULL:find("https://github.com/bryanthaboi/gen1recomp", 1, true) ~= nil, "with the URL")

local Screens = require("src.shell.Screens")
local ctx = { boot = function() end, newGame = function() end, go = function() end, back = function() end }
local function hasCredit(items)
  for _, it in ipairs(items) do
    if it.text == Text.CREDIT_FULL then return true end
  end
  return false
end
check(hasCredit(Screens.games(ctx)), "the game list shows the credit")
check(hasCredit(Screens.saves(ctx, "firered")), "the saves drawer shows the credit")
check(hasCredit(Screens.about(ctx)), "About shows the credit")

-- in game, leaving asks first
local asked
local igctx = setmetatable({ inGame = "firered", current = "slot2",
  resume = function() end, confirm = function(spec) asked = spec end }, { __index = ctx })
for _, it in ipairs(Screens.saves(igctx, "firered")) do
  if it.kind == "chip" and it.label == "OLD" then it.onTap(it) end
end
check(asked ~= nil, "loading another save in game asks first")

-- the watch network RomInbox opens by itself is shown like one asked for
local WatchInbox = require("src.shell.WatchInbox")
local box = WatchInbox.inbox
box.done, box.hotspot, box.hsOn, box.hsUserOff = false, false, false, false
WatchInbox.syncHotspot({ hotspot = "starting", hsfails = "0" }, 0)
check(box.hotspot == true, "an auto-started watch network is adopted")
WatchInbox.syncHotspot({ hotspot = "on", hsfails = "0" }, 1)
check(box.hsOn == true and box.step == 1, "and opens on the join QR")
box.hotspot, box.hsUserOff, box.hsOn = false, true, false   -- the player turned it off
WatchInbox.syncHotspot({ hotspot = "on", hsfails = "0", msg = "x" }, 2)
check(box.hotspot == false, "not taken back while Android still reports it on")
WatchInbox.syncHotspot({ hotspot = "off", hsfails = "0" }, 3)
check(box.hsUserOff == false, "until it is off")
box.done = true
WatchInbox.syncHotspot({ hotspot = "on", hsfails = "0" }, 4)
check(box.hotspot == false, "nothing adopted once the screen was left")

-- the import screen's credit (LICENSE.MD term 1) stays inside a phone screen
do
  local Shell, Theme = require("src.shell.Shell"), require("src.shell.Theme")
  local Ui = require("src.shell.Ui")
  local G, realPrintf, realRing = love.graphics, love.graphics.printf, Ui.progressRing
  local box
  local realFont, f = Theme.font, setmetatable({ getWrap = function() return 0, { "", "", "" } end },
    { __index = Theme.font(Theme.type.caption, false) })
  Theme.font = function() return f end
  Ui.progressRing = function(L) return L.cx, L.cy, L.w * 0.22 end
  G.printf = function(text, x, y, w) if text == Text.CREDIT_FULL then box = { x = x, y = y, w = w } end end
  for _, wdp in ipairs({ 320, 360, 411, 800 }) do
    box = nil
    local w, h = wdp * Theme.dp, 700 * Theme.dp
    Shell._drawImporting({ job = { progress = 0.5, status = "x", importing = "red" } },
      { x = 0, y = 0, w = w, h = h, cx = w / 2, cy = h / 2, round = false })
    check(box and box.x >= 0 and box.x + box.w <= w and box.y < h,
      "the credit fits a " .. wdp .. " dp wide import screen")
  end
  G.printf, Ui.progressRing, Theme.font = realPrintf, realRing, realFont
end

-- the phone app shows its public name, not the upstream project's (LICENSE.MD term 3)
do
  local realOS, Watch = love.system.getOS, require("src.core.Watch")
  local realActive = Watch.active
  local function brand(os, watch)
    love.system.getOS, Watch.active = function() return os end, function() return watch end
    package.loaded["src.shell.Text"] = nil
    local t = require("src.shell.Text")
    check(t.CREDIT_FULL == Text.CREDIT_FULL, "the credit does not change with the name")
    return t.BRAND
  end
  eq(brand("Android", false), "Pokémon FireRed", "phone app name")
  eq(brand("Android", true), "gen1recomp", "watch unchanged")
  eq(brand("Linux", false), "gen1recomp", "desktop unchanged")
  love.system.getOS, Watch.active, package.loaded["src.shell.Text"] = realOS, realActive, Text
end

-- no file of the upstream launcher is required anywhere in the shell
for _, f in ipairs({ "Shell", "Screens", "Ui", "Library", "Overlay", "WatchInbox", "Theme", "Text" }) do
  local src = assert(io.open("src/shell/" .. f .. ".lua")):read("*a")
  for _, bad in ipairs({ "LauncherView", "LauncherSettings", "OnlinePanel", "CartLabelArt",
      "CartShape", "LauncherMods", "RomImporter", "assets/launcher", "assets/labels" }) do
    check(src:find(bad, 1, true) == nil, f .. " does not use " .. bad)
  end
end

T.finish("shell launcher")
