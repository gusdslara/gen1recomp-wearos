-- Bring-your-own-ROM cleanup: once a game is imported only its cache stays.
--
--   * a ROM file at the "" root (phone/watch save folder, handheld
--     lovegame/) is deleted after a successful import;
--   * a phone/watch copy is deleted when its import fails too, a handheld's
--     own file is kept so the player can retry;
--   * a complete ROM of an already-imported game is swept on the next scan;
--   * the Windows picker's %TEMP% copy is deleted as soon as it is read;
--   * a picked/dropped path is never treated as a file to consume.
--
--   luajit tests/engine/rom_consume_cleanup_test.lua

package.path = "./?.lua;./?/init.lua;" .. package.path
local T = require("tests.harness")

local RED_SHA1 = "ea9bcae617fdf159b045185467ae58b2e4a48b9a"
local RED_ROM = string.rep("R", 1024 * 1024)

local files, removed = {}, {}
local other = {} -- options.lua and friends, kept apart from the ROM root
local osName = "Android"
local env = {}

love = {
  system = { getOS = function() return osName end },
  data = {
    hash = function(_, data) return data == RED_ROM and RED_SHA1 or string.rep("0", 40) end,
    encode = function(_, _, digest) return digest end,
  },
  filesystem = {
    getDirectoryItems = function()
      local out = {}
      for name in pairs(files) do out[#out + 1] = name end
      table.sort(out)
      return out
    end,
    getInfo = function(name)
      local body = files[name] or other[name]
      return body and { type = "file", size = #body } or nil
    end,
    read = function(name) return files[name] or other[name] end,
    remove = function(name)
      if not files[name] then return false end
      files[name] = nil
      removed[#removed + 1] = name
      return true
    end,
    -- no real directory: removal falls back to love.filesystem.remove
    getRealDirectory = function() return nil end,
    getSaveDirectory = function() return "/nonexistent-save-dir" end,
    write = function(name, body) other[name] = body; return true end,
    createDirectory = function() return true end,
  },
}

local realGetenv = os.getenv
os.getenv = function(key)
  if env[key] ~= nil then return env[key] end
  if key == "POKEPORT_IMPORT_ONLY" then return nil end
  return realGetenv(key)
end

local RomImport = require("src.import.RomImport")
local CacheContract = require("src.import.CacheContract")
CacheContract.publish = function() return true end

local function reset()
  files, removed = {}, {}
end

-- handheld detection
env.PORTMASTER = "1"
T.check(RomImport.handheldHost(), "PORTMASTER=1 is a handheld host")
env.PORTMASTER = nil
T.check(not RomImport.handheldHost(function() return nil end), "plain desktop is not a handheld")

-- 1. phone: a failed import deletes the save-folder copy
reset()
osName = "Android"
files["broken.gb"] = "too short"
local job = RomImport.new()
T.check(job.dropFolder and job.mobileFileBridge, "Android job reads the drop folder")
job:startData(files["broken.gb"], "broken.gb")
T.eq(job.workState, "error", "a short file fails")
T.eq(files["broken.gb"], nil, "the failed phone copy is deleted")

-- 2. handheld: a failed import keeps the player's own file
reset()
osName = "Linux"
env.HANDHELD = "1"
files["broken.gb"] = "too short"
job = RomImport.new()
T.check(job.dropFolder and not job.mobileFileBridge, "handheld job reads lovegame/, no mobile bridge")
job:startData(files["broken.gb"], "broken.gb")
T.eq(job.workState, "error", "a short file fails on a handheld")
T.check(files["broken.gb"] ~= nil, "the handheld keeps the file it failed on")

-- 3. handheld: success deletes the ROM from lovegame/
reset()
files["Pokemon Red.gb"] = RED_ROM
job = RomImport.new()
local name, data, version = RomImport.findPendingRom({}, true)
T.eq(name, "Pokemon Red.gb", "the pending Red ROM is found")
T.eq(version, "red", "verified as Red")
job._consume = { name = name, onError = false }
job:_completeImport("red", "red/", name)
T.eq(job.workState, "complete", "import completes")
T.eq(files["Pokemon Red.gb"], nil, "the imported ROM is deleted from the game folder")
T.check(data == RED_ROM, "the scan returned the bytes it verified")

-- 4. sweep: an already-imported game's ROM is deleted on the next scan
reset()
files["red.gb"] = RED_ROM
files["unknown.gb"] = string.rep("U", 1024 * 1024)
files["partial.gb"] = "still copying"
local found = RomImport.findPendingRom({ red = true }, true)
T.eq(found, nil, "nothing left to import")
T.eq(files["red.gb"], nil, "a ROM for an imported game is swept")
T.check(files["unknown.gb"] ~= nil, "an unknown dump is left alone")
T.check(files["partial.gb"] ~= nil, "a wrong-size (in-progress) file is left alone")
-- without sweep nothing is touched (desktop scan)
files["red.gb"] = RED_ROM
RomImport.findPendingRom({ red = true }, false)
T.check(files["red.gb"] ~= nil, "no sweep, no delete")

-- 5. only bare ROM names are ever deleted
T.check(not RomImport._removeRootRom("../red.gb"), "a path is never removed")
T.check(not RomImport._removeRootRom("save.lua"), "a non-ROM name is never removed")

-- 6. a picked path is the player's file: never consumed, even if a file of
-- the same name sits at the root
reset()
osName = "Android"
env.HANDHELD = nil
files["Red.gb"] = "too short"
job = RomImport.new()
local tmp = os.tmpname()
local fh = assert(io.open(tmp, "wb")); fh:write("too short"); fh:close()
job:startPath(tmp)
T.eq(job.workState, "error", "the picked short file fails")
T.check(files["Red.gb"] ~= nil, "a same-named root file is not deleted for a picked path")
local still = io.open(tmp, "rb")
T.check(still ~= nil, "a picked file is never deleted")
if still then still:close() end

-- 7. the Windows picker's temporary copy is deleted once read
job = RomImport.new()
job:startPath(tmp, { temporary = true })
local gone = io.open(tmp, "rb")
T.check(gone == nil, "the picker's temporary copy is deleted after reading")
if gone then gone:close(); os.remove(tmp) end

os.getenv = realGetenv
T.finish("rom consume cleanup")
