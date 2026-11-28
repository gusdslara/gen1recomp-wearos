-- The launcher shell's list screens as item tables (see src/shell/Ui.lua).
-- Shared by the launcher (src/shell/Shell.lua) and the in-game drawer
-- (src/shell/Overlay.lua); every action goes through `ctx`:
--   ctx.boot(version, slotId)   open a game on a save (nil = newest)
--   ctx.newGame(version)        open a game on a fresh, empty save
--   ctx.go(screen, args)        another screen ("games", "saves", "inbox", "about")
--   ctx.back()                  the previous screen
--   ctx.quit()                  leave the app (nil where apps do not quit)
--   ctx.resume()                in game only: close the drawer
--   ctx.confirm(spec)           in game only: ask before dropping progress
--   ctx.inGame, ctx.current     in game: the running version and its save

local GameVersion = require("src.core.GameVersion")
local Library = require("src.shell.Library")
local Text = require("src.shell.Text")

local T = Text.t
local Screens = {}

local function credit()
  return { kind = "text", text = Text.CREDIT_FULL, tone = "caption" }
end
Screens.credit = credit

-- One line under a chip, short enough for a round face:
--   "who"    the player's name and when it was saved ("RED · 2 h ago")
--   "detail" badges and when ("3 badges · 2 h ago")
function Screens.saveSummary(save, mode)
  if not save then return T("noSaveYet") end
  local parts = {}
  local meta = save.meta
  if mode == "detail" then
    if meta and tonumber(meta.badges) then parts[#parts + 1] = T("badges"):format(meta.badges) end
  else
    local name = save.name or save.label
    if name and name ~= "" then parts[#parts + 1] = tostring(name) end
  end
  local age = Library.age(save.modtime, T)
  if age then parts[#parts + 1] = age end
  if #parts == 0 then return T("noSaveYet") end
  return table.concat(parts, " · ")
end

local function shortName(id)
  local info = GameVersion.info(id)
  return (info and (info.label or info.displayName)) or id
end
Screens.shortName = shortName

local function gameName(id)
  local info = GameVersion.info(id)
  return (info and (info.displayName or info.label)) or id
end
Screens.gameName = gameName

function Screens.games(ctx)
  local items = { { kind = "title", text = T("games") } }
  local any = false
  for _, g in ipairs(Library.readyGames()) do
    any = true
    local newest = Library.mostRecentSave(g.id)
    items[#items + 1] = {
      kind = "chip", label = g.label, sub = Screens.saveSummary(newest), game = g.id,
      onTap = function() ctx.boot(g.id) end,
      onHold = function() ctx.go("saves", { game = g.id }) end,
    }
  end
  for _, g in ipairs(Library.games()) do
    if not g.ready and require("src.import.RomImport").needsReimport(g.id) then
      items[#items + 1] = {
        kind = "chip", label = g.label, sub = T("needsRom"), game = g.id,
        onTap = function() ctx.go("inbox") end,
      }
    end
  end
  items[#items + 1] = { kind = "chip", label = T("addGame"), icon = "square-plus",
    tone = (not any) and "primary" or nil, onTap = function() ctx.go("inbox") end }
  items[#items + 1] = { kind = "chip", label = T("about"), icon = "info",
    onTap = function() ctx.go("about") end }
  if ctx.quit then
    items[#items + 1] = { kind = "chip", label = T("exit"), icon = "log-out", compact = true,
      onTap = function() ctx.quit() end }
  end
  if any then
    items[#items + 1] = { kind = "text", text = T("holdHint"), tone = "muted" }
  end
  items[#items + 1] = credit()
  return items
end

-- A game's saves: the drawer.  In game it also resumes, and anything that
-- leaves the running game asks first.
function Screens.saves(ctx, version)
  local items = { { kind = "title", text = gameName(version) } }
  local saves = Library.saves(version)
  local inGame = ctx.inGame == version
  local function open(save)
    if inGame then
      if save.id == ctx.current then return ctx.resume() end
      return ctx.confirm({
        ask = T("loadAsk"), warn = T("unsavedWarn"), yes = T("load"), icon = "save",
        sub = (save.name or save.id) .. " · " .. Screens.saveSummary(save, "detail"),
        run = function() ctx.boot(version, save.id) end,
      })
    end
    ctx.boot(version, save.id)
  end
  if inGame then
    items[#items + 1] = { kind = "chip", label = T("resume"), icon = "circle-play", tone = "primary",
      onTap = function() ctx.resume() end }
  end
  for i, save in ipairs(saves) do
    if i == 1 and not inGame then
      items[#items + 1] = { kind = "chip", label = T("continue"), sub = Screens.saveSummary(save),
        icon = "circle-play", tone = "primary", onTap = function() open(save) end }
      if #saves > 1 then items[#items + 1] = { kind = "section", text = T("moreSaves") } end
    else
      if i == 1 then items[#items + 1] = { kind = "section", text = T("saves") } end
      local playing = inGame and save.id == ctx.current
      items[#items + 1] = {
        kind = "chip", label = save.name or save.label or save.id,
        sub = playing and T("playing") or Screens.saveSummary(save, "detail"),
        icon = "save", onTap = function() open(save) end,
      }
    end
  end
  items[#items + 1] = { kind = "chip", label = T("newGame"), icon = "file-plus",
    tone = (#saves == 0 and not inGame) and "primary" or nil,
    onTap = function()
      if inGame then
        return ctx.confirm({ ask = T("newAsk"), warn = T("unsavedWarn") .. " " .. T("keptWarn"),
          yes = T("start"), icon = "file-plus", run = function() ctx.newGame(version) end })
      end
      ctx.newGame(version)
    end }
  items[#items + 1] = { kind = "section", text = T("menu") }
  items[#items + 1] = { kind = "chip", label = T("games"), icon = "layout-grid",
    onTap = function()
      if inGame then
        return ctx.confirm({ ask = T("leaveAsk"), warn = T("unsavedWarn"), yes = T("leave"),
          icon = "layout-grid", run = function() ctx.go("games") end })
      end
      ctx.go("games")
    end }
  items[#items + 1] = { kind = "chip", label = T("addGame"), icon = "square-plus",
    onTap = function()
      if inGame then
        return ctx.confirm({ ask = T("leaveAsk"), warn = T("unsavedWarn"), yes = T("leave"),
          icon = "square-plus", run = function() ctx.go("inbox") end })
      end
      ctx.go("inbox")
    end }
  items[#items + 1] = { kind = "chip", label = T("about"), icon = "info",
    onTap = function() ctx.go("about") end }
  if ctx.quit then
    items[#items + 1] = { kind = "chip", label = T("exit"), icon = "log-out", compact = true,
      onTap = function()
        if inGame then
          return ctx.confirm({ ask = T("leaveAsk"), warn = T("unsavedWarn"), yes = T("exit"),
            icon = "log-out", run = function() ctx.quit() end })
        end
        ctx.quit()
      end }
  end
  items[#items + 1] = credit()
  return items
end

function Screens.about(ctx)
  local okV, Version = pcall(require, "src.core.Version")
  local version = okV and Version.engine or "?"
  local items = {
    { kind = "title", text = Text.BRAND, big = true, accent = true },
    { kind = "text", text = Text.CREDIT_FULL, strong = true },
    { kind = "text", text = T("noRomInside"), tone = "caption" },
    { kind = "text", text = T("disclaimer"), tone = "caption" },
    { kind = "text", text = Text.PORT, tone = "caption" },
    { kind = "text", text = T("license"), tone = "caption" },
    { kind = "text", text = T("version"):format(version), tone = "muted" },
  }
  items[#items + 1] = { kind = "chip", label = T("back"), icon = "chevron-left", compact = true,
    onTap = function() ctx.back() end }
  return items
end

-- "Load this save?" and friends.
function Screens.confirm(ctx, spec)
  local items = {
    { kind = "title", text = spec.ask },
  }
  if spec.sub then items[#items + 1] = { kind = "text", text = spec.sub, tone = "caption" } end
  items[#items + 1] = { kind = "text", text = spec.warn, tone = "muted" }
  items[#items + 1] = { kind = "chip", label = spec.yes, icon = spec.icon, tone = "primary",
    onTap = function() spec.run() end }
  items[#items + 1] = { kind = "chip", label = T("cancel"), icon = "x",
    onTap = function() ctx.back() end }
  return items
end

-- The games gen1recomp supports, by system, for the add-a-game screen.
function Screens.supportedLines()
  local groups = { {}, {}, {} }
  for _, g in ipairs(Library.games()) do
    local gen = g.generation or 1
    if groups[gen] then groups[gen][#groups[gen] + 1] = g.label end
  end
  local names = { "Game Boy (.gb)", "Game Boy Color (.gbc)", "Game Boy Advance (.gba)" }
  local out = {}
  for i = 1, 3 do
    if #groups[i] > 0 then
      out[#out + 1] = names[i] .. ": " .. table.concat(groups[i], ", ")
    end
  end
  return out
end

return Screens
