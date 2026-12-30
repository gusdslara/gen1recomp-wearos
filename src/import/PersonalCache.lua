-- The game cache of a personal build (build-with-rom.sh at the repo root).
--
-- That script runs the ROM import on a computer and packs the result into an
-- APK for the owner's own use.  On the first start the Android side
-- (mobile/android/personal/) copies it to the save folder as
-- personal_cache.zip and this module moves its files to where an import would
-- have written them, marker last.  Public builds never carry such a file.
--
-- The zip holds `info` (two lines: version and ROM SHA-1) and `cache/`, the exact
-- contents of the version's cache folder (data/generated, assets/generated).

local CacheContract = require("src.import.CacheContract")
local GameVersion = require("src.core.GameVersion")

local PersonalCache = {}

PersonalCache.FILE = "personal_cache.zip"
PersonalCache.DONE = "personal_cache.done"
local MOUNT = "personal_cache_mount"

local function parseInfo(text)
  local version, sha1 = tostring(text or ""):match("^(%w+)%s+(%x+)%s*$")
  if version and GameVersion.acceptsSha1(version, sha1) then return version, sha1 end
  return nil
end
PersonalCache._parseInfo = parseInfo

local function listFiles(dir, out)
  local fs = love.filesystem
  for _, name in ipairs(fs.getDirectoryItems(dir)) do
    local path = dir .. "/" .. name
    local info = fs.getInfo(path)
    if info and info.type == "directory" then
      listFiles(path, out)
    elseif info then
      out[#out + 1] = path
    end
  end
  return out
end

-- Is there one waiting?  Returns the version and its ROM's SHA-1; the zip
-- stays mounted until finish().  A file that is not ours is only ignored.
function PersonalCache.open()
  local fs = love.filesystem
  if not (fs.getInfo(PersonalCache.FILE, "file") and fs.mount) then return nil end
  if not fs.mount(PersonalCache.FILE, MOUNT) then return nil end
  local version, sha1 = parseInfo((fs.read(MOUNT .. "/info")))
  if not version then
    fs.unmount(PersonalCache.FILE)
    return nil
  end
  return version, sha1
end

-- Copy every file, except the marker, into the version's cache folder.
-- `step(done, total)` runs after each one.  Raises on a failed write.
function PersonalCache.copy(version, step)
  local fs = love.filesystem
  local root = MOUNT .. "/cache"
  local prefix = GameVersion.cachePrefix(version)
  local files = listFiles(root, {})
  local made = {}
  for i, path in ipairs(files) do
    local rel = path:sub(#root + 2)
    if rel ~= CacheContract.MARKER_PATH then
      local dest = prefix .. rel
      local parent = dest:match("^(.*)/[^/]+$")
      if parent and not made[parent] then
        fs.createDirectory(parent)
        made[parent] = true
      end
      -- the bytes are already in cache form (CacheBlob), so no CacheFs here
      local data, readError = fs.read(path)
      if not data then error("could not read " .. rel .. ": " .. tostring(readError)) end
      local ok, writeError = fs.write(dest, data)
      if not ok then error("could not write " .. dest .. ": " .. tostring(writeError)) end
    end
    if step then step(i, #files) end
  end
end

-- Done with it: tells the Android side not to copy it again and frees the space.
function PersonalCache.finish()
  local fs = love.filesystem
  local id = fs.read(MOUNT .. "/id")
  fs.unmount(PersonalCache.FILE)
  fs.write(PersonalCache.DONE, tostring(id or ""))
  fs.remove(PersonalCache.FILE)
end

return PersonalCache
