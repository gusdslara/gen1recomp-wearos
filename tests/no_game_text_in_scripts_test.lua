-- Guard: the game's own dialogue never comes back into data/scripts.
--
-- Bring-your-own-ROM rule: no file this repository ships (and so no
-- .love/APK/IPA built from it) may carry the game's text.  Every line the
-- player reads in a hand-ported script comes from the cache the importer
-- builds out of the player's ROM (`game.data.text`, keyed by the pret
-- label -- see src/import/RomExtractor.lua extractText and the
-- tools/rom_manifest*.json "text.labels" list).  A game cannot start
-- without an imported cache, so a literal "safety net" behind a label is
-- never needed -- it only leaks the script into the binary.
--
-- CI has no ROM, so the check cannot compare against the extracted text.
-- It is a heuristic instead, over every string literal in data/scripts
-- (comments skipped):
--
--   1. `<expr> or "..."` where the literal carries a text-box control
--      escape (\n, \f, \v, \012) -- the classic `t._FooText or "..."`
--      fallback the old scripts used;
--   2. any `...Fallback = "..."` / `fallback = "..."` table field;
--   3. any other literal carrying \n, \f, \v or \012 that is not listed in
--      PORT_TEXT below.
--
-- PORT_TEXT is the explicit allow-list of strings the port itself authors
-- (features the original game does not have, or bare control characters
-- used to join pages).  Adding to it needs a reason: it must not be a line
-- the original game prints.
--
--   luajit tests/no_game_text_in_scripts_test.lua

local ROOT = "data/scripts"

-- [file] = { [literal source text, escapes as written] = reason }
local PORT_TEXT = {
  ["data/scripts/celadon_chief_house.lua"] = {
    ['So you\'ve come to\\nshut down my\\noperation?\\f'] = "post-game CHIEF battle, port-only",
    ['TEAM ROCKET\'s\\nCHIEF won\'t go\\ndown so easy!'] = "post-game CHIEF battle, port-only",
    ['Gah! Even the\\nCHIEF is no match\\nfor you!\\f'] = "post-game CHIEF battle, port-only",
    ['TEAM ROCKET is\\nfinished for\\ngood!'] = "post-game CHIEF battle, port-only",
  },
  ["data/scripts/pallet_town.lua"] = {
    ['OAK: So you want\\nto test your\\nskills on me?\\f'] = "post-game OAK battle, port-only",
    ['Very well! Let\\nme show you what\\na real trainer\\ncan do!'] = "post-game OAK battle, port-only",
    ['OAK: Impressive!\\nYou truly are a\\nPOKéMON MASTER!'] = "post-game OAK battle, port-only",
  },
  ["data/scripts/pokecenter_upstairs.lua"] = {
    ['This is the UNION\\nROOM. TRAINERS\\vfrom near and far\\vmeet up inside.\\fWould you like to\\ngo in?'] = "online Union Room, port feature",
    ['Step right in!\\nHave fun!'] = "online Union Room, port feature",
    ['To enter the UNION\\nROOM, you must\\vhave at least two\\vPOKéMON.'] = "online Union Room, port feature",
  },
  ["data/scripts/story.lua"] = {
    ['Return to\\nPALLET TOWN?'] = "HALL OF FAME PC warp, port feature",
    ['\\f'] = "page join between two extracted lines",
  },
  ["data/scripts/story4.lua"] = {
    ['You\'ll have to\\nbeat the master\\nfirst!'] = "port guard: the ROM never lets you reach the balls first",
    ['^\\f'] = "gsub pattern stripping a leading page break",
  },
  ["data/scripts/safari.lua"] = {
    ['^\\f'] = "gsub pattern stripping a leading page break",
    ['\\f'] = "page join between two extracted lines",
  },
  ["data/scripts/gyms.lua"] = {
    ['\\f'] = "page split/join of the extracted badge text",
    ['(.-)\\f'] = "gmatch pattern over the extracted badge text",
  },
  ["data/scripts/flavor/celadon_mansion_3f.lua"] = {
    ['There you go!\\f'] = "PNG printer stand-in, port feature",
    ['Printer error!\\n%s'] = "PNG printer stand-in, port feature",
  },
  ["data/scripts/yellow_beach_house.lua"] = {
    ['Printed!\\f'] = "PNG printer stand-in, port feature",
    ['Printer error!\\n%s'] = "PNG printer stand-in, port feature",
  },
  ["data/scripts/yellow_npcs.lua"] = {
    ['Printed!\\f'] = "PNG printer stand-in, port feature",
    ['Printer error!\\n%s'] = "PNG printer stand-in, port feature",
  },
}

local function listLua(dir)
  local out = {}
  local p = assert(io.popen('find "' .. dir .. '" -type f -name "*.lua" | sort'))
  for line in p:lines() do out[#out + 1] = line end
  p:close()
  return out
end

local function readFile(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

-- Yields { body = raw source between the quotes, pos = start, before =
-- code text preceding it on the same statement } for every short string
-- literal, skipping comments and long strings.
local function literals(src)
  local found = {}
  local i, n = 1, #src
  while i <= n do
    local c = src:sub(i, i)
    if c == "-" and src:sub(i, i + 1) == "--" then
      local eq = src:match("^%[(=*)%[", i + 2)
      if eq then
        local close = src:find("]" .. eq .. "]", i, true)
        i = (close or n) + #eq + 2
      else
        local nl = src:find("\n", i, true)
        i = (nl or n) + 1
      end
    elseif c == "[" and src:match("^%[=*%[", i) then
      local eq = src:match("^%[(=*)%[", i)
      local close = src:find("]" .. eq .. "]", i, true)
      i = (close or n) + #eq + 2
    elseif c == '"' or c == "'" then
      local j = i + 1
      while j <= n do
        local d = src:sub(j, j)
        if d == "\\" then j = j + 2
        elseif d == c or d == "\n" then break
        else j = j + 1 end
      end
      found[#found + 1] = { body = src:sub(i + 1, j - 1), pos = i,
                            before = src:sub(math.max(1, i - 160), i - 1) }
      i = j + 1
    else
      i = i + 1
    end
  end
  return found
end

local function lineOf(src, pos)
  local _, count = src:sub(1, pos):gsub("\n", "")
  return count + 1
end

local CONTROL = { "\\n", "\\f", "\\v", "\\012", "\\11", "\\12" }
local function hasControl(body)
  for _, esc in ipairs(CONTROL) do
    if body:find(esc, 1, true) then return true end
  end
  return false
end

local failures = {}
local scanned, allowedHits = 0, 0
local usedAllow = {}

for _, path in ipairs(listLua(ROOT)) do
  local src = readFile(path)
  local allow = PORT_TEXT[path] or {}
  for _, lit in ipairs(literals(src)) do
    scanned = scanned + 1
    local before = lit.before
    local where = ("%s:%d"):format(path, lineOf(src, lit.pos))
    local isOr = before:match("%f[%w_]or%s*%(?%s*$") ~= nil
    local isFallbackField = before:match("[Ff]allback%s*=%s*$") ~= nil
    local control = hasControl(lit.body)
    if isFallbackField and lit.body ~= "" then
      failures[#failures + 1] = where .. ": fallback field literal \"" .. lit.body:sub(1, 50) .. "\""
    elseif control and allow[lit.body] then
      allowedHits = allowedHits + 1
      usedAllow[path .. "|" .. lit.body] = true
    elseif control and isOr then
      failures[#failures + 1] = where .. ": `or \"...\"` dialogue fallback \"" .. lit.body:sub(1, 50) .. "\""
    elseif control then
      failures[#failures + 1] = where .. ": dialogue-like literal \"" .. lit.body:sub(1, 50) .. "\""
    end
  end
end

-- a stale allow-list entry would quietly widen the hole later
for path, entries in pairs(PORT_TEXT) do
  for body in pairs(entries) do
    if not usedAllow[path .. "|" .. body] then
      failures[#failures + 1] = ("PORT_TEXT entry no longer used: %s \"%s\""):format(path, body)
    end
  end
end

if #failures > 0 then
  io.stderr:write("game text found in data/scripts (read it from game.data.text by label;\n"
    .. "only port-authored strings may be added to PORT_TEXT in this test):\n")
  for _, f in ipairs(failures) do io.stderr:write("  " .. f .. "\n") end
  os.exit(1)
end
print(("ok - no game dialogue literals in %s (%d literals scanned, %d port-authored allowed)")
  :format(ROOT, scanned, allowedHits))
