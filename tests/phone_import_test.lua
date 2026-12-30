-- The phone app's ROM import: every file the player picks gets an answer
-- (RomImport:importPicked, Shell), and the ready-made cache of a personal
-- build (src/import/PersonalCache.lua).  Made-up data only.
package.path = "./?.lua;./?/init.lua;" .. package.path
if not _G.love then _G.love = require("tests.love_stub") end

local S = require("tests.harness").suite("phone import and personal cache")
local check, eq = S.check, S.eq

local RomImport = require("src.import.RomImport")
local PersonalCache = require("src.import.PersonalCache")
local CacheContract = require("src.import.CacheContract")
local GameVersion = require("src.core.GameVersion")
local Library = require("src.shell.Library")
local Shell = require("src.shell.Shell")

local fs = love.filesystem
local savedOS, savedForSha1 = love.system.getOS, GameVersion.forSha1
love.system.getOS = function() return "Android" end
local PICK = RomImport.PICKED_NAME
local savedData = love.data
love.data = {
  hash = function(_, data) return tostring(#data) end,
  encode = function() return string.rep("0", 40) end,
}

-- the file is there with a size, as on a device
local realInfo = fs.getInfo
fs.getInfo = function(name, filter)
  local info = realInfo(name, filter)
  if info and info.type == "file" then info.size = #(fs.read(name) or "") end
  return info
end

----------------------------------------------------------- importPicked --

local job = RomImport.new()
eq(job:importPicked({}), nil, "nothing picked: no answer yet")

fs.write(PICK, "just a text file")
eq(job:importPicked({}), "error", "a file that is no ROM is refused")
check(job.detail:find("MiB", 1, true) ~= nil, "with the reason: " .. job.detail)
eq(realInfo(PICK), nil, "and the copy is deleted")

job = RomImport.new()
fs.write(PICK, string.rep("\0", 1024 * 1024))
eq(job:importPicked({}), "error", "a ROM-sized file with another SHA-1 is refused")
check(job.detail:find("Unsupported ROM", 1, true) ~= nil, "as unsupported: " .. job.detail)

job = RomImport.new()
local before = fs.getInfo
fs.getInfo = function(name, filter)
  local info = before(name, filter)
  if info and name == PICK then info.size = 700 * 1024 * 1024 end
  return info
end
fs.write(PICK, "huge")
local reads = 0
local realRead = fs.read
fs.read = function(name) if name == PICK then reads = reads + 1 end return realRead(name) end
eq(job:importPicked({}), "error", "a huge file is refused")
eq(reads, 1, "without loading it") -- the size probe above is the only read
fs.read, fs.getInfo = realRead, before

job = RomImport.new()
GameVersion.forSha1 = function() return "red" end
fs.write(PICK, string.rep("\1", 1024 * 1024))
eq(job:importPicked({ red = true }), "red", "a game that is already imported just opens")
eq(realInfo(PICK), nil, "and its ROM copy is deleted")
local started
job.startData = function(self, data, name, opts)
  started = { size = #data, consume = opts.consume }
  self.workState = "working"
end
fs.write(PICK, string.rep("\1", 1024 * 1024))
eq(job:importPicked({}), "working", "a good ROM starts the import")
eq(started and started.consume, PICK, "which deletes the copy when it ends")
fs.remove(PICK)
GameVersion.forSha1 = savedForSha1

------------------------------------------------------------------ Shell --

local readyGames = Library.readyGames
Library.readyGames = function() return {} end
local picker = love.system.pickFile
love.system.pickFile = function() return true end

local function shellOnInbox()
  local sh = Shell.new(function() end, { screen = "inbox" })
  sh:pick()
  return sh
end
local sh = shellOnInbox()
fs.write("pick_error.flag", "cancelled:" .. PICK)
sh:_pumpMobilePick()
eq(sh.screen, "inbox", "closing the picker stays on the screen")
eq(sh.notice, nil, "without an error")
eq(realInfo("pick_error.flag"), nil, "and clears the flag")

sh = shellOnInbox()
fs.write("pick_error.flag", PICK)
sh:_pumpMobilePick()
check(sh.notice ~= nil, "a file that could not be read shows a notice")

sh = shellOnInbox()
fs.write(PICK, "not a rom")
sh:_pumpMobilePick()
eq(sh.screen, "error", "a wrong file opens the error screen")

---------------------------------------------------------- PersonalCache --

eq(PersonalCache._parseInfo("red\n1234\n"), nil, "another ROM's hash is not accepted")
local sha1 = GameVersion.info("red").sha1
eq(PersonalCache._parseInfo("red\n" .. sha1 .. "\n"), "red", "a supported one is")
eq(PersonalCache.open(), nil, "a public build has none")

local zip = PersonalCache.FILE
local function putZip(info)
  fs.write(zip, "zip")
  fs.write(zip .. "/info", info)
  fs.write(zip .. "/id", "abc")
  for _, path in ipairs(CacheContract.requiredFiles("red")) do
    fs.write(zip .. "/cache/" .. path, "data of " .. path)
  end
  fs.write(zip .. "/cache/" .. CacheContract.MARKER_PATH, "marker")
end
putZip("red\n0000\n")
job = RomImport.new()
eq(job:importPersonal(), false, "a cache for an unknown ROM is ignored")
eq(#fs._mounts, 0, "and not left mounted")

putZip("red\n" .. sha1 .. "\n")
check(not RomImport.isReady("red"), "not ready before")
local opened
job = RomImport.new(function(v) opened = v end)
eq(job:importPersonal(), true, "the cache starts being put in place")
eq(job.workState, "working", "with the import screen")
for _ = 1, 10000 do
  if job.workState ~= "working" then break end
  job:update()
end
eq(job.workState, "complete", "it finishes: " .. tostring(job.detail))
eq(opened, "red", "and the game opens")
check(RomImport.isReady("red"), "the cache is ready")
eq(fs.read(PersonalCache.DONE), "abc", "the Android side is told not to copy it again")
eq(realInfo(zip, "file"), nil, "and the zip is deleted")

fs.write(zip, "zip")
job = RomImport.new()
eq(job:importPersonal(), false, "a cache that is already in place is not copied again")
eq(realInfo(zip, "file"), nil, "its zip is only deleted")

Library.readyGames, love.system.pickFile = readyGames, picker
love.system.getOS, fs.getInfo, love.data = savedOS, realInfo, savedData
S.finish()
