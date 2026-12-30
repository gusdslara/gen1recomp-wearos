-- ROM import core: read a player's ROM, verify it by SHA-1 and extract the
-- private game cache (data/generated + assets/generated + the cache marker).
--
-- This is the GPL ROM import / verification / cache extraction logic of the
-- upstream src/import/RomImporter.lua (see LICENSE.MD, term 2), kept on its
-- own with no user interface.  The launcher in src/shell/ drives it:
--
--   local job = RomImport.new(function(version) ... end)
--   job:startData(bytes, "name.gba")   -- or job:startPath(path) / filedropped
--   job:update(dt)                     -- every frame while it works
--   job.workState                      -- nil | "working" | "complete" | "error"
--   job.status, job.detail, job.progress (0..1), job.importing (version)
--
-- The version is decided by the ROM's own SHA-1 (GameVersion.forSha1), so
-- any supported cartridge lands in the right game.

local GameVersion = require("src.core.GameVersion")
local Logger = require("src.core.Logger")
local CacheContract = require("src.import.CacheContract")

local RomImport = {}
RomImport.__index = RomImport

local ROM_BYTES_GEN1 = 1024 * 1024
local ROM_BYTES_GEN2 = 2 * 1024 * 1024
local ROM_BYTES_GEN3 = 16 * 1024 * 1024

------------------------------------------------------------ cache files --

local chmodFn = nil

local function makeWritable(real, mode)
  if chmodFn == nil then
    chmodFn = false
    local okFfi, ffi = pcall(require, "ffi")
    if okFfi and ffi.os ~= "Windows" then
      pcall(ffi.cdef, "int chmod(const char *path, unsigned int mode);")
      if pcall(function() return ffi.C.chmod end) then
        chmodFn = function(p, m) pcall(ffi.C.chmod, p, m) end
      end
    end
  end
  if chmodFn then chmodFn(real, mode) end
end

-- Remove a cache subtree from the OS save directory.  Files are deleted by
-- their real save-directory path and directories through the write
-- directory only, so this never deletes the game folder (portable installs
-- read the cache from there) or a checked-out source tree.
local function removeTree(path)
  local info = love.filesystem.getInfo(path)
  if not info then return end
  if info.type == "directory" then
    makeWritable(love.filesystem.getSaveDirectory() .. "/" .. path, 493)
    for _, child in ipairs(love.filesystem.getDirectoryItems(path)) do
      removeTree(path .. "/" .. child)
    end
    love.filesystem.remove(path)
    return
  end
  local SaveData = require("src.core.SaveData")
  local real = love.filesystem.getSaveDirectory() .. "/" .. path
  local f = SaveData.openNative(real, "rb")
  if not f then return end
  f:close()
  local ok, err = SaveData.removeNative(real)
  if not ok then
    makeWritable(real, 420)
    ok, err = SaveData.removeNative(real)
  end
  if not ok then
    error("could not remove stale cache " .. real .. ": " .. tostring(err))
  end
end
RomImport._removeSaveDirTree = removeTree

-- Portable installs read the cache from the game folder; a stale copy in
-- the save directory would shadow it (physfs searches the save directory
-- first), so it is cleared once, only when a remnant is present.
local saveDirPurged = false
local function purgeSaveDirCache()
  if saveDirPurged then return end
  saveDirPurged = true
  local saveDir = love.filesystem.getSaveDirectory()
  local function saveDirHas(rel)
    local f = require("src.core.SaveData").openNative(saveDir .. "/" .. rel, "rb")
    if not f then return false end
    f:close()
    return true
  end
  for _, version in ipairs(GameVersion.ORDER) do
    local prefix = GameVersion.cachePrefix(version)
    local hasRequired = false
    for _, path in ipairs(CacheContract.presenceFilesFor(version)) do
      if saveDirHas(prefix .. path) then hasRequired = true; break end
    end
    if saveDirHas(prefix .. CacheContract.MARKER_PATH) or hasRequired then
      removeTree(prefix .. "data/generated")
      removeTree(prefix .. "assets/generated")
      love.filesystem.remove(prefix .. CacheContract.MARKER_PATH)
    end
  end
end

-- Whether a game version's ROM has been imported and its cache is current.
function RomImport.isReady(version)
  version = version or "red"
  local CacheFs = require("src.import.CacheFs")
  if CacheFs.root() then purgeSaveDirCache() end
  return CacheContract.isReady(version, CacheFs)
end

-- A marker for an older cache generation (or another dump) means the game
-- was imported before and only needs its ROM again.
function RomImport.needsReimport(version)
  if RomImport.isReady(version) then return false end
  local CacheFs = require("src.import.CacheFs")
  local marker = CacheContract.readMarker(version, CacheFs)
  return marker ~= nil and not CacheContract.markerMatches(version, marker)
end

-- Android home-screen shortcuts for the imported games (native bridge).
function RomImport.syncAndroidShortcuts(activeVersion)
  if not (love.system and love.system.getOS and love.system.getOS() == "Android"
      and love.system.updateShortcuts) then
    return false
  end
  local SecretGames = require("src.import.SecretGames")
  local ready, seen = {}, {}
  if activeVersion and SecretGames.visible(activeVersion)
      and RomImport.isReady(activeVersion) then
    ready[#ready + 1] = activeVersion
    seen[activeVersion] = true
  end
  for _, v in ipairs(SecretGames.order()) do
    if not seen[v] and RomImport.isReady(v) then
      ready[#ready + 1] = v
      seen[v] = true
      if #ready >= 4 then break end
    end
  end
  return love.system.updateShortcuts(ready)
end

-------------------------------------------------------------- ROM files --

local function sha1(data)
  local digest = love.data.hash("sha1", data)
  if type(digest) == "userdata" and digest.getString then
    digest = digest:getString()
  end
  return love.data.encode("string", "hex", digest)
end
RomImport.sha1 = sha1

local function isAcceptedRomSize(n)
  return n == ROM_BYTES_GEN1 or n == ROM_BYTES_GEN2 or n == ROM_BYTES_GEN3
end
RomImport.isAcceptedRomSize = isAcceptedRomSize

-- .gb / .gbc / .gba (case-insensitive).
local function isRomFilename(name)
  return type(name) == "string" and name:lower():match("%.gb[ac]?$") ~= nil
end
RomImport.isRomFilename = isRomFilename

local function readExternalPath(path)
  local file, openError = require("src.core.SaveData").openNative(path, "rb")
  if not file then return nil, openError end
  local data = file:read("*a")
  file:close()
  return data
end

local function readDroppedFile(file)
  local ok, openError = file:open("r")
  if not ok then return nil, openError end
  local data, readError = file:read(file:getSize())
  file:close()
  return data, readError
end

-- Handheld builds (PortMaster, RG34XXSP stock OS, muOS/Knulli/TrimUI): no
-- file picker, the player drops the ROM next to the game (lovegame/), which
-- LOVE mounts as the source folder, so it shows up at the "" root.
local HANDHELD_ENV = {
  "HANDHELD", "POKEPORT_HANDHELD", "PORTMASTER", "POKEPORT_PORTMASTER",
  "POKEPORT_RG34XXSP", "TRIMUI", "MUOS", "KNULLI",
}
function RomImport.handheldHost(getenv)
  getenv = getenv or os.getenv
  for _, name in ipairs(HANDHELD_ENV) do
    if getenv(name) == "1" then return true end
  end
  return false
end

-- Delete a ROM file that sits at the "" root (save folder on a phone or
-- watch, the game folder on a handheld).  love.filesystem.remove only
-- reaches the save folder, so the file is removed by its real path first.
-- Only bare ROM names: never a path, never anything else.
local function removeRootRom(name)
  if type(name) ~= "string" or name:find("[/\\]") or not isRomFilename(name) then
    return false
  end
  local fs = love.filesystem
  local okReal, real = pcall(function()
    return fs.getRealDirectory and fs.getRealDirectory(name)
  end)
  if okReal and type(real) == "string" and real ~= "" then
    local SaveData = require("src.core.SaveData")
    if SaveData.removeNative(real .. "/" .. name) then
      Logger.info("removed the imported ROM %s/%s", real, name)
      return true
    end
  end
  local ok, removed = pcall(fs.remove, name)
  return ok and removed or false
end
RomImport._removeRootRom = removeRootRom

-- The version a ROM hash belongs to, when that game is offered in this
-- build (src/import/SecretGames gates unreleased ones).
local function versionForSha1(hash)
  local version = GameVersion.forSha1(hash)
  if not version then return nil end
  local ok, SecretGames = pcall(require, "src.import.SecretGames")
  if ok and not SecretGames.visible(version) then return nil end
  return version
end
RomImport.versionForSha1 = versionForSha1

local function supportedNames(generation)
  local out = {}
  local ok, SecretGames = pcall(require, "src.import.SecretGames")
  local order = ok and SecretGames.order() or GameVersion.ORDER
  for _, id in ipairs(order) do
    if generation == nil or GameVersion.generation(id) == generation then
      out[#out + 1] = GameVersion.info(id).label
    end
  end
  return out
end

local function unsupportedRomText(hash)
  local names = supportedNames(nil)
  local last = table.remove(names)
  local prose = #names == 0 and last or (table.concat(names, ", ") .. ", or " .. last)
  return ("Unsupported ROM (SHA-1 %s). This needs a clean US Pokemon "
    .. "%s dump; patched, trimmed or \"fixed\" dumps (tagged [b] or [BF]) "
    .. "never verify."):format(hash, prose)
end

-- A .gb/.gbc/.gba sitting at the save-directory root (a mobile picker copy,
-- a USB / adb drop, a handheld's lovegame/ folder) whose game is not
-- imported yet.  With `sweep`, a complete, verified ROM whose game IS
-- already imported is deleted on the way: the game runs from its cache and
-- never needs the ROM again (bring-your-own-ROM: keep only the cache).
-- Files of the wrong size or an unknown dump are left alone -- a copy may
-- still be in progress, or the file is not ours to judge.
function RomImport.findPendingRom(ready, sweep)
  ready = ready or {}
  for _, name in ipairs(love.filesystem.getDirectoryItems("")) do
    if isRomFilename(name) and love.filesystem.getInfo(name, "file") then
      local data = love.filesystem.read(name)
      if type(data) == "string" and isAcceptedRomSize(#data) then
        local version = versionForSha1(sha1(data))
        if version and not ready[version] then
          return name, data, version
        elseif version and sweep then
          removeRootRom(name)
        end
      end
    end
  end
  return nil
end

--------------------------------------------------------------- the job --

function RomImport.new(onComplete, opts)
  opts = opts or {}
  local mobileOS = love.system and love.system.getOS and love.system.getOS()
  local self = setmetatable({
    onComplete = onComplete,
    mobileFileBridge = mobileOS == "Android" or mobileOS == "iOS",
    -- the ROM arrives as a file at the "" root (phone/watch save folder, a
    -- handheld's lovegame/), consumed once the import succeeds
    dropFolder = mobileOS == "Android" or mobileOS == "iOS" or RomImport.handheldHost(),
    workState = nil,
    importing = nil,
    completeVersion = nil,
    status = "", detail = "", progress = 0,
    stageCurrent = 0, stageTotal = 1,
  }, RomImport)
  -- Pre-#899 installs keep Red's extracted cache at the save-dir root; move
  -- it under red/ before anything checks readiness.
  pcall(function() require("src.import.CacheFs").migrateLegacyRedCache() end)
  return self
end

function RomImport:setError(message, version)
  require("src.import.CacheFs").prefix = ""
  -- A phone/watch copy in the save folder is ours (the picker, the watch
  -- inbox or adb put it there): a failed import must not leave the ROM
  -- behind.  A handheld's lovegame/ file is the player's own, kept so they
  -- can retry or replace it.
  local consume = self._consume
  self._consume = nil
  if consume and consume.onError then removeRootRom(consume.name) end
  self.workState = "error"
  self.errorVersion = version or self.importing
  self.importing = nil
  self.status = "That ROM could not be imported"
  self.detail = tostring(message)
  self.progress = 0
  self.worker = nil
  self._extract = nil
  self.romData = nil
  -- A headless import (POKEPORT_IMPORT_ONLY) has nobody to read this: log
  -- it and exit non-zero instead of sitting in the error state.
  if os.getenv("POKEPORT_IMPORT_ONLY") == "1" then
    Logger.error("import failed: %s", tostring(message))
    love.event.quit(1)
  end
end

function RomImport:busy()
  return self.workState == "working"
end

-- Verify + extract a ROM.  `displayName` is shown while it works; a bare
-- name (no path separator) on a mobile host is the save-dir copy, deleted
-- once the import succeeds.
function RomImport:startData(data, displayName, opts)
  if self.workState == "working" then return end
  opts = opts or {}
  -- the root file this import consumes: deleted on success (and, for a
  -- phone/watch copy, on failure too)
  self._consume = nil
  local consumeName = opts.consume
  if consumeName == nil and self.dropFolder and type(displayName) == "string"
      and not displayName:find("[/\\]") and not opts.external then
    consumeName = displayName
  end
  if consumeName and love.filesystem.getInfo(consumeName, "file") then
    self._consume = { name = consumeName, onError = self.mobileFileBridge }
  end
  if type(data) ~= "string" then
    self:setError("The selected file could not be read.")
    return
  end
  local RomArchive = require("src.import.RomArchive")
  local kind = RomArchive.kind(data)
  if kind then
    if #data > RomArchive.MAX_ARCHIVE_BYTES then
      self:setError(("That .%s is %.1f MiB; a ROM archive only has to hold "
        .. "one small cart. Use the raw .gb/.gbc/.gba instead.")
        :format(kind, #data / 1024 / 1024))
      return
    end
    local bytes, entry = RomArchive.unwrap(data, displayName, {
      isRomName = isRomFilename,
      acceptedSize = isAcceptedRomSize,
      prefer = function(candidate) return versionForSha1(sha1(candidate)) ~= nil end,
    })
    if not bytes then
      self:setError(entry)
      return
    end
    data = bytes
    displayName = displayName and (displayName .. " / " .. entry) or entry
  end
  if not isAcceptedRomSize(#data) then
    self:setError(("Expected a 1 MiB Game Boy ROM (%s), a 2 MiB Game Boy "
      .. "Color ROM (%s) or a 16 MiB Game Boy Advance ROM (%s); this file is "
      .. "%.2f MiB."):format(table.concat(supportedNames(1), "/"),
        table.concat(supportedNames(2), "/"), table.concat(supportedNames(3), "/"),
        #data / 1024 / 1024))
    return
  end
  local actualHash = sha1(data)
  local version = versionForSha1(actualHash)
  if not version then
    self:setError(unsupportedRomText(actualHash))
    return
  end
  self.romSha1 = actualHash
  local info = GameVersion.info(version)
  self.importing = version
  self.workState = "working"
  self.status = "Preparing private game data"
  self.detail = displayName or info.displayName
  self.displayName = displayName
  self.progress = 0
  self.romData = data

  -- Clear this version's previous cache from both homes before anything
  -- writes; delete-then-fill-then-mark keeps one owner.
  local CacheFs = require("src.import.CacheFs")
  local prefix = info.cachePrefix
  local savedPrefix = CacheFs.prefix
  CacheFs.prefix = prefix
  local cleared, clearError = pcall(function()
    removeTree(prefix .. "data/generated")
    removeTree(prefix .. "assets/generated")
    love.filesystem.remove(prefix .. CacheContract.MARKER_PATH)
    CacheFs.removeTree("data/generated")
    CacheFs.removeTree("assets/generated")
    CacheFs.remove(CacheContract.MARKER_PATH)
  end)
  CacheFs.prefix = savedPrefix
  if not cleared then
    self:setError(tostring(clearError), version)
    return
  end
  if self:_startExtractThread(version, prefix, data, displayName) then return end
  self:_startExtractCoroutine(version, prefix, displayName)
end

-- False when threads are unavailable (POKEPORT_NO_THREAD=1 forces that), so
-- the coroutine path still covers the host.
function RomImport:_startExtractThread(version, prefix, data, displayName)
  if os.getenv("POKEPORT_NO_THREAD") == "1" then return false end
  if not (love.thread and love.thread.newThread) then return false end
  local ok, thread = pcall(love.thread.newThread, "src/import/ExtractThread.lua")
  if not ok or not thread then return false end
  local progressName = "rom_import_progress"
  local resultName = "rom_import_result"
  love.thread.getChannel(progressName):clear()
  love.thread.getChannel(resultName):clear()
  local started, startResult = pcall(thread.start, thread, version, prefix, data,
    progressName, resultName, self.romSha1)
  if not started or startResult == false then return false end
  self._extract = {
    thread = thread, version = version, prefix = prefix,
    displayName = displayName,
    progress = love.thread.getChannel(progressName),
    result = love.thread.getChannel(resultName),
  }
  self.romData = nil -- the worker owns the bytes now
  return true
end

function RomImport:_startExtractCoroutine(version, prefix, displayName)
  self.worker = coroutine.create(function()
    coroutine.yield()
    local CacheFs = require("src.import.CacheFs")
    CacheFs.prefix = prefix
    local manifest = require("src.import.RomManifest").decode(version)
    local gen = GameVersion.generation(version)
    local RomExtractor = gen == 3
      and require("src.import.RomExtractorGen3")
      or gen == 2
      and require("src.import.RomExtractorGen2")
      or require("src.import.RomExtractor")
    local extractor = RomExtractor.new(self.romData, manifest,
      function(progress, total, stage, current, stageTotal)
        self.status = stage
        self.progress = progress / total
        self.stageCurrent = current
        self.stageTotal = stageTotal
        coroutine.yield()
      end, self.romSha1)
    extractor:run()
    CacheFs.prefix = ""
    self.romData = nil
    collectgarbage("collect")
    self:_completeImport(version, prefix, displayName)
  end)
end

-- Everything after the tree is filled, shared by both worker paths.  Raises
-- on a failed marker write.
function RomImport:_completeImport(version, prefix, displayName)
  local CacheFs = require("src.import.CacheFs")
  -- Written last: the marker is what isReady() checks.
  local savedPrefix = CacheFs.prefix
  CacheFs.prefix = prefix
  local ok, writeError = CacheContract.publish(version, CacheFs, self.romSha1)
  CacheFs.prefix = savedPrefix
  if not ok then
    error("could not finish the private cache: " .. tostring(writeError))
  end
  local SaveConvert = package.loaded["src.save_convert.SaveConvert"]
  if GameVersion.generation(version) == 2 and SaveConvert then
    SaveConvert.invalidateGen2Data(version)
  end
  pcall(function()
    require("src.import.RomSources").remember(version, { sha1 = self.romSha1, at = os.time() })
  end)
  -- the consumed ROM file (mobile picker / watch inbox / USB / adb drop,
  -- a handheld's lovegame/): only the cache stays
  local consume = self._consume
  self._consume = nil
  if consume then removeRootRom(consume.name) end
  self.importing = nil
  self.workState = "complete"
  self.completeVersion = version
  self.status = "Ready"
  self.detail = GameVersion.info(version).displayName
  self.progress = 1
  RomImport.syncAndroidShortcuts(version)
  if self.onComplete then self.onComplete(version) end
end

-- Drain the worker's progress; finish when it reports done.
function RomImport:_pumpExtract()
  local job = self._extract
  if not job then return end
  local msg = job.progress:pop()
  while msg do
    self.status = msg.stage
    self.progress = msg.progress / msg.total
    self.stageCurrent = msg.current
    self.stageTotal = msg.stageTotal
    msg = job.progress:pop()
  end
  local res = job.result:pop()
  if not res then
    local threadError = job.thread.getError and job.thread:getError()
    if threadError then
      self._extract = nil
      self:setError(tostring(threadError), job.version)
    end
    return
  end
  self._extract = nil
  if not res.ok then
    self:setError(tostring(res.error), job.version)
    return
  end
  local ok, err = pcall(self._completeImport, self, job.version, job.prefix,
    job.displayName)
  if not ok then self:setError(tostring(err), job.version) end
end

function RomImport:update()
  self:_pumpExtract()
  if self.workState ~= "working" or not self.worker then return end
  local started = love.timer.getTime()
  repeat
    local ok, workerError = coroutine.resume(self.worker)
    if not ok then
      print(debug.traceback(self.worker, tostring(workerError)))
      self:setError(tostring(workerError))
      return
    end
    if coroutine.status(self.worker) == "dead" then
      self.worker = nil
      return
    end
  until love.timer.getTime() - started >= 0.008
end

-- opts.temporary: `path` is a throwaway copy (the Windows picker's
-- %TEMP%\gen1recomp_rom_pick.bin); it is deleted as soon as it is read,
-- whether or not the import then succeeds.
function RomImport:startPath(path, opts)
  if not path then return end
  opts = opts or {}
  local data, readError = readExternalPath(path)
  if opts.temporary then
    local ok, removeError = require("src.core.SaveData").removeNative(path)
    if not ok and data then
      Logger.warn("could not delete the picker copy %s: %s", path, tostring(removeError))
    end
  end
  if not data then
    self:setError("Could not read the selected file: " .. tostring(readError))
    return
  end
  -- a picked path is the player's file wherever it lives: never consumed
  self:startData(data, path:match("[^/\\]+$") or path, { external = true })
end

function RomImport:filedropped(file)
  if self.workState == "working" then return end
  local data, readError = readDroppedFile(file)
  if not data then
    self:setError("Could not read the dropped file: " .. tostring(readError))
    return
  end
  local name = file:getFilename() or ""
  self:startData(data, name:match("[^/\\]+$") or name, { external = true })
end

-- A mobile picker / USB copy waiting in the save folder: import it.
function RomImport:importPending(ready)
  if self.workState == "working" then return false end
  local name, data = RomImport.findPendingRom(ready, self.dropFolder)
  if not name then return false end
  self:startData(data, name, { consume = name })
  return true
end

-- WEAROS-PATCH: the save-folder copy a mobile picker made of the file the
-- player chose.  Unlike importPending, which skips files it does not know (a
-- copy may still be running), a chosen file always gets an answer: it imports,
-- or it is refused with the reason.  Returns the version when that game is
-- already imported, "working" / "error" otherwise, nil when there is no file.
RomImport.PICKED_NAME = "picked_rom.gb"
RomImport.MAX_PICK_BYTES = 32 * 1024 * 1024
function RomImport:importPicked(ready)
  if self.workState == "working" then return "working" end
  local name = RomImport.PICKED_NAME
  local info = love.filesystem.getInfo(name, "file")
  if not info then return nil end
  if (info.size or 0) > RomImport.MAX_PICK_BYTES then
    removeRootRom(name)
    self:setError(("That file has %.0f MiB; a Game Boy or Game Boy Advance ROM has at most 16 MiB.")
      :format(info.size / 1024 / 1024))
    return "error"
  end
  local data = love.filesystem.read(name)
  local version = type(data) == "string" and isAcceptedRomSize(#data) and versionForSha1(sha1(data))
  if version and ready and ready[version] then
    removeRootRom(name)
    return version
  end
  self:startData(data, name, { consume = name })
  return self.workState
end

-- WEAROS-PATCH: a personal build brings its game cache along (PersonalCache).
-- Returns true while it is being put in place.
function RomImport:importPersonal()
  if self.workState == "working" then return false end
  local PersonalCache = require("src.import.PersonalCache")
  local version, romSha1 = PersonalCache.open()
  if not version then return false end
  if RomImport.isReady(version) then
    PersonalCache.finish()
    return false
  end
  local info = GameVersion.info(version)
  self.romSha1 = romSha1
  self.importing = version
  self.workState = "working"
  self.status = info.displayName
  self.detail = info.displayName
  self.progress = 0
  self.worker = coroutine.create(function()
    coroutine.yield()
    PersonalCache.copy(version, function(done, total)
      self.progress = done / total
      coroutine.yield()
    end)
    self:_completeImport(version, info.cachePrefix, info.displayName)
    PersonalCache.finish()
  end)
  return true
end

return RomImport
