-- The launcher shell's view of what is installed: which games have their
-- private data imported, each game's saves (newest first) and which game
-- was played last.  Pure data, no drawing; src/shell/Shell.lua reads it.
--
-- "Always open on the most recent save": a game boots on the save file
-- written last, not on whichever slot happened to be active.

local GameVersion = require("src.core.GameVersion")

local Library = {}

-- Seams for tests and the screenshot driver (tests/drivers/shell_shots.lua).
Library._isReady = nil
Library._now = os.time

local function SaveData() return require("src.core.SaveData") end

local function visible(id)
  local ok, SecretGames = pcall(require, "src.import.SecretGames")
  if not ok then return true end
  return SecretGames.visible(id)
end

local function isReady(id)
  if Library._isReady then return Library._isReady(id) end
  return require("src.import.RomImport").isReady(id)
end

local function loadOptions()
  local ok, opts = pcall(function() return SaveData().loadOptions() end)
  return ok and type(opts) == "table" and opts or {}
end

-- options.shell = { lastPlayed = { [version] = epoch seconds } }
local function playedMap(opts)
  local shell = type(opts.shell) == "table" and opts.shell or {}
  return type(shell.lastPlayed) == "table" and shell.lastPlayed or {}
end

function Library.lastPlayed(version)
  local t = playedMap(loadOptions())[version]
  return tonumber(t)
end

function Library.markPlayed(version)
  pcall(function()
    local opts = SaveData().loadOptions()
    opts.shell = type(opts.shell) == "table" and opts.shell or {}
    opts.shell.lastPlayed = type(opts.shell.lastPlayed) == "table"
      and opts.shell.lastPlayed or {}
    opts.shell.lastPlayed[version] = Library._now()
    opts.lastVersion = version
    SaveData().saveOptions(opts)
  end)
end

-- Every game this build can run, in GameVersion order:
--   { id, name, generation, ready, played }
function Library.games()
  local opts = loadOptions()
  local played = playedMap(opts)
  local out = {}
  for _, id in ipairs(GameVersion.ORDER) do
    local info = GameVersion.info(id)
    if info and visible(id) then
      out[#out + 1] = {
        id = id,
        name = info.displayName or info.label or id,
        label = info.label or id,
        generation = GameVersion.generation(id),
        ready = isReady(id) and true or false,
        played = tonumber(played[id]),
      }
    end
  end
  return out
end

-- Imported games, most recently played first (never played: GameVersion
-- order after them).
function Library.readyGames()
  local out = {}
  for i, g in ipairs(Library.games()) do
    if g.ready then
      g.order = i
      out[#out + 1] = g
    end
  end
  local lastVersion = loadOptions().lastVersion
  table.sort(out, function(a, b)
    local pa = a.played or (a.id == lastVersion and 1) or 0
    local pb = b.played or (b.id == lastVersion and 1) or 0
    if pa ~= pb then return pa > pb end
    return a.order < b.order
  end)
  return out
end

-- A game's saves that hold a game, newest first:
--   { id, name, label, meta = { badges, timeText, dexCount }, modtime, active }
function Library.saves(version)
  local okList, listed = pcall(function() return SaveData().listSlots(version) end)
  if not okList or type(listed) ~= "table" then return {} end
  local active
  pcall(function() active = SaveData().activeSlot(version) end)
  local out = {}
  for i, slot in ipairs(listed) do
    if slot.exists then
      local okT, t = pcall(function() return SaveData().slotModtime(version, slot.id) end)
      out[#out + 1] = {
        id = slot.id, name = slot.name, label = slot.label, meta = slot.meta,
        modtime = okT and tonumber(t) or nil, active = slot.id == active,
        index = i,
      }
    end
  end
  table.sort(out, function(a, b)
    local ta, tb = a.modtime or 0, b.modtime or 0
    if ta ~= tb then return ta > tb end
    return a.index < b.index
  end)
  return out
end

function Library.mostRecentSave(version)
  return Library.saves(version)[1]
end

-- Make `slotId` (default: the newest save) the one the game loads.  With no
-- save at all the game starts on its title screen / NEW GAME as usual.
function Library.selectSave(version, slotId)
  slotId = slotId or (Library.mostRecentSave(version) or {}).id
  if not slotId then return nil end
  pcall(function() SaveData().setActiveSlot(version, slotId) end)
  return slotId
end

-- A fresh, empty slot made active: the game opens on NEW GAME.  Existing
-- saves are kept.
function Library.newSave(version)
  local id
  pcall(function()
    id = SaveData().createSlot(version)
    if id then SaveData().setActiveSlot(version, id) end
  end)
  return id
end

-- What the start screen does: nothing imported -> "inbox"; one game -> boot
-- it; more -> the game list.  Returns kind, game id.
function Library.startAction()
  local ready = Library.readyGames()
  if #ready == 0 then return "inbox" end
  if #ready == 1 then return "boot", ready[1].id end
  return "games", ready[1].id
end

-- "3 days ago" style text for a save's age, in the shell's language.
function Library.age(t, T)
  if not t then return nil end
  local d = Library._now() - t
  if d < 90 then return T("justNow") end
  if d < 3600 then return T("minutesAgo"):format(math.floor(d / 60)) end
  if d < 86400 then return T("hoursAgo"):format(math.floor(d / 3600)) end
  if d < 86400 * 2 then return T("yesterday") end
  if d < 86400 * 30 then return T("daysAgo"):format(math.floor(d / 86400)) end
  return os.date("%Y-%m-%d", t)
end

return Library
