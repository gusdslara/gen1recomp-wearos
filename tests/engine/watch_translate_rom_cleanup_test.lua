-- Wear OS language ROM: decoded once into watchlang-cache, then deleted.
-- Later launches run from the cache with no ROM on the watch.
--
--   luajit tests/engine/watch_translate_rom_cleanup_test.lua

package.path = "./?.lua;./?/init.lua;" .. package.path
local T = require("tests.harness")

local files = {}
local dirs = {}

love = {
  filesystem = {
    getInfo = function(path)
      if dirs[path] then return { type = "directory" } end
      local body = files[path]
      return body and { type = "file", size = #body, modtime = 1 } or nil
    end,
    getDirectoryItems = function(dir)
      local out = {}
      for path in pairs(files) do
        local name = path:match("^" .. dir:gsub("%p", "%%%0") .. "/([^/]+)$")
        if name then out[#out + 1] = name end
      end
      return out
    end,
    read = function(path) return files[path] end,
    write = function(path, body) files[path] = body; return true end,
    remove = function(path)
      if files[path] == nil then return false end
      files[path] = nil
      return true
    end,
    createDirectory = function(path) dirs[path] = true; return true end,
  },
  timer = { getTime = function() return 0 end },
}

local WatchText = require("src.core.WatchText")
WatchText._setLangForTests("pt")
local WT = require("src.core.WatchTranslate")

local recipePath = WT.RECIPE_DIR .. "/" .. WT.LANGS.pt.recipe
files[recipePath] = "{}"   -- no entries: nothing is decoded, the flow still runs
-- an 8 MiB stand-in whose header carries the US FireRed game code
local rom = string.rep("\0", 0xAC) .. "BPRE" .. string.rep("\0", 0x800000 - 0xB0)
local romPath = WT.ROM_DIR .. "/firered_ptbr.gba"
files[romPath] = rom

T.check(WT.start("firered"), "a language ROM on the watch builds the cache")
T.eq(files[romPath], nil, "the language ROM is deleted once its cache is built")
T.check(files[WT.CACHE_DIR .. "/pt/text.lua"] ~= nil, "the decoded cache stays")

WT.active = nil
T.check(WT.start("firered"), "a later launch with no ROM runs from the cache")
T.check(WT.active and WT.active.lang == "pt", "the cached language is active")

-- a recipe change invalidates the cache; with no ROM the watch stays English
files[recipePath] = '{ "x": 1 }'
WT.active = nil
T.check(not WT.start("firered"), "a stale cache and no ROM fall back to English")

-- a ROM that fails to decode is kept (not the right language/code)
files[recipePath] = "{}"
files[romPath] = string.rep("\0", 0xAC) .. "XXXX" .. string.rep("\0", 0x800000 - 0xB0)
WT.active = nil
WT.start("firered")
T.check(files[romPath] ~= nil, "a ROM that did not build a cache is not deleted")

T.finish("watch translate ROM cleanup")
