-- build-with-rom.sh runs this with LÖVE on the computer: the same ROM check
-- and import the apps do (src/import/RomImport.lua), with no window.
-- The script puts src/, data/, assets/ and tools/ of the repository next to it.
--
--   PERSONAL_ROM   the ROM file
--   PERSONAL_OUT   written on success: "<version>\n<rom sha1>\n<cache folder>\n"

local job

function love.load()
  local RomImport = require("src.import.RomImport")
  job = RomImport.new()
  job:startPath(os.getenv("PERSONAL_ROM"))
end

local shown = -1
function love.update(dt)
  job:update(dt)
  if job.workState == "error" then
    io.stderr:write(job.detail, "\n")
    love.event.quit(1)
    return
  end
  local percent = math.floor((tonumber(job.progress) or 0) * 10) * 10
  if percent ~= shown then
    shown = percent
    io.stdout:write(("   %d%%  %s\n"):format(percent, tostring(job.status)))
    io.stdout:flush()
  end
  if job.workState == "complete" then
    local version = job.completeVersion
    assert(require("src.import.RomImport").isReady(version), "the import finished but the cache is incomplete")
    local prefix = require("src.core.GameVersion").cachePrefix(version):gsub("/+$", "")
    local out = assert(io.open(os.getenv("PERSONAL_OUT"), "wb"))
    out:write(version, "\n", job.romSha1, "\n", love.filesystem.getSaveDirectory(), "/", prefix, "\n")
    out:close()
    love.event.quit(0)
  end
end

function love.errorhandler(message)
  io.stderr:write(debug.traceback(tostring(message)), "\n")
  return function() return 1 end
end
