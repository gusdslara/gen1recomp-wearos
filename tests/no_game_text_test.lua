-- Guard: the game's own text never comes back into the repository.
--
-- Bring-your-own-ROM rule: no file this repository ships (and so no
-- .love/APK/IPA built from it) may carry the game's text.  Every line the
-- player reads comes from the cache the importer builds out of the player's
-- ROM (`game.data.text`, keyed by the pret label -- see
-- src/import/RomExtractor.lua extractText and the tools/rom_manifest*.json
-- "text.labels" list).  A game cannot start without an imported cache, so a
-- literal "safety net" behind a label is never needed -- it only leaks the
-- text into the binary.
--
-- CI has no ROM, so the check cannot compare against the extracted text.
-- It is a heuristic over every string literal (comments skipped):
--
--   1. `<expr> or "..."` where the literal carries a text-box control
--      escape (\n, \f, \v, \012) -- the classic `t._FooText or "..."`;
--   2. any `...Fallback = "..."` / `fallback = "..."` table field;
--   3. any other literal carrying \n, \f, \v or \012.
--
-- Roots:
--
--   * data/scripts and tests/fixture_data are STRICT: every hit fails unless
--     it is in PORT_TEXT below.
--   * src/ is a RATCHET.  It still holds engine strings written in Lua
--     (battle/item/menu lines wrapped in Strings/S(...) and RomText
--     fallbacks, for all three generations); tests/game_text_pending.lua
--     records how many control-escape literals each file has, as
--     unreviewed candidates still to move to the ROM cache (or to
--     PORT_TEXT, when they are the port's own).  A file may never gain
--     one; when a file loses some, the baseline has to be lowered with
--         luajit tests/no_game_text_test.lua --write-baseline
--     so the hole only ever shrinks.
--
-- PORT_TEXT is the explicit allow-list of strings the port itself authors
-- (features the original game does not have, fixture-world text, or bare
-- control characters used to join pages).  Adding to it needs a reason: it
-- must not be a line the original game prints.
--
--   luajit tests/no_game_text_test.lua

local STRICT_ROOTS = { "data/scripts", "tests/fixture_data" }
local RATCHET_ROOTS = { "src" }
local BASELINE = "tests/game_text_pending.lua"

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
    ['Welcome to the\\nUNION ROOM.\\fTrainers from\\nevery generation\\vgather here.\\f'] = "online Union Room, port feature (port wording)",
    ['Would you like\\nto go in?'] = "online Union Room, port feature (port wording)",
    ['Right this way.\\nEnjoy yourself!'] = "online Union Room, port feature (port wording)",
    ['You need two or\\nmore POKéMON in\\vyour party to\\vgo in.'] = "online Union Room, port feature (port wording)",
  },
  ["data/scripts/celadon_eevee.lua"] = {
    ['\\n'] = "splits the ROM's HowToLinkText into its menu rows",
    ['(.-)\\n'] = "gmatch pattern over the ROM's HowToLinkText",
  },
  ["tests/fixture_data/game3_native_menus.lua"] = {
    ['\\120\\1\\1'] = "zlib stream header bytes of a generated fixture PNG",
    ['\\n'] = "line end of a generated fixture manifest",
  },
  ["tests/fixture_data/text.lua"] = {
    ['FIX TOWN\\nA fixture village.'] = "fixture world written for the tests",
    ['Welcome to the\\nfixture dataset!'] = "fixture world written for the tests",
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

-- line number of byte `pos`, by binary search over the file's line starts
local function lineIndex(src)
  local starts = { 1 }
  for at in src:gmatch("()\n") do starts[#starts + 1] = at + 1 end
  return function(pos)
    local lo, hi = 1, #starts
    while lo < hi do
      local mid = math.floor((lo + hi + 1) / 2)
      if starts[mid] <= pos then lo = mid else hi = mid - 1 end
    end
    return lo
  end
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

-- every candidate in one file: { where, kind, body }
local function scanFile(path)
  local src = readFile(path)
  local allow = PORT_TEXT[path] or {}
  local hits = {}
  local lineOf = lineIndex(src)
  for _, lit in ipairs(literals(src)) do
    scanned = scanned + 1
    local before = lit.before
    local where = ("%s:%d"):format(path, lineOf(lit.pos))
    local isOr = before:match("%f[%w_]or%s*%(?%s*$") ~= nil
    local isFallbackField = before:match("[Ff]allback%s*=%s*$") ~= nil
    local control = hasControl(lit.body)
    if control and allow[lit.body] then
      allowedHits = allowedHits + 1
      usedAllow[path .. "|" .. lit.body] = true
    elseif isFallbackField and lit.body ~= "" then
      hits[#hits + 1] = where .. ": fallback field literal \"" .. lit.body:sub(1, 50) .. "\""
    elseif control and isOr then
      hits[#hits + 1] = where .. ": `or \"...\"` dialogue fallback \"" .. lit.body:sub(1, 50) .. "\""
    elseif control then
      hits[#hits + 1] = where .. ": dialogue-like literal \"" .. lit.body:sub(1, 50) .. "\""
    end
  end
  return hits
end

for _, root in ipairs(STRICT_ROOTS) do
  for _, path in ipairs(listLua(root)) do
    for _, hit in ipairs(scanFile(path)) do failures[#failures + 1] = hit end
  end
end

local counts, pendingTotal = {}, 0
for _, root in ipairs(RATCHET_ROOTS) do
  for _, path in ipairs(listLua(root)) do
    local n = #scanFile(path)
    if n > 0 then counts[path] = n; pendingTotal = pendingTotal + n end
  end
end

local function writeBaseline()
  local paths = {}
  for path in pairs(counts) do paths[#paths + 1] = path end
  table.sort(paths)
  local out = {
    "-- Generated by `luajit tests/no_game_text_test.lua --write-baseline`.",
    "-- Control-escape string literals still in src/ per file: unreviewed",
    "-- candidates for game text that has to move to the ROM cache (or to",
    "-- PORT_TEXT in tests/no_game_text_test.lua when it is the port's own).",
    "-- The numbers may only go down.",
    "return {",
  }
  for _, path in ipairs(paths) do
    out[#out + 1] = ("  [%q] = %d,"):format(path, counts[path])
  end
  out[#out + 1] = "}"
  local f = assert(io.open(BASELINE, "wb"))
  f:write(table.concat(out, "\n") .. "\n")
  f:close()
end

if arg and arg[1] == "--write-baseline" then
  writeBaseline()
  print(("wrote %s: %d candidates in %d files"):format(BASELINE, pendingTotal,
    (function() local n = 0 for _ in pairs(counts) do n = n + 1 end return n end)()))
  os.exit(0)
end

local okBase, baseline = pcall(dofile, BASELINE)
if not okBase then
  failures[#failures + 1] = BASELINE .. " missing: run with --write-baseline"
  baseline = {}
end
for path, n in pairs(counts) do
  local was = baseline[path] or 0
  if n > was then
    failures[#failures + 1] = ("%s: %d control-escape literals, baseline %d -- new game-like text in src/ "
      .. "(read it from the ROM cache, or list it in PORT_TEXT with a reason)"):format(path, n, was)
  end
end
for path, was in pairs(baseline) do
  local n = counts[path] or 0
  if n < was then
    failures[#failures + 1] = ("%s: down to %d from %d -- lower the baseline: "
      .. "luajit tests/no_game_text_test.lua --write-baseline"):format(path, n, was)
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
  io.stderr:write("game text found (read it from game.data.text by label;\n"
    .. "only port-authored strings may be added to PORT_TEXT in this test):\n")
  for _, f in ipairs(failures) do io.stderr:write("  " .. f .. "\n") end
  os.exit(1)
end
print(("ok - no game dialogue literals in data/scripts or tests/fixture_data; "
  .. "src/ at or under its baseline (%d candidates left); %d literals scanned, "
  .. "%d port-authored allowed"):format(pendingTotal, scanned, allowedHits))
