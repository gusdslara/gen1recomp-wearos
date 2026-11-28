-- Design tokens for the launcher shell (src/shell/).  Every colour, size and
-- font the shell draws comes from here.
--
-- Sizes are in "dp": on a round watch 1 dp = 1/227 of the face's diameter
-- (a 1.4" 454 px Galaxy Watch face is 227 dp wide, Wear OS's reference), so
-- the layout keeps its proportions on every watch; on rectangular screens
-- 1 dp follows the window size (Theme.layout).

local Theme = {}

local function hex(s, a)
  s = s:gsub("#", "")
  return {
    tonumber(s:sub(1, 2), 16) / 255,
    tonumber(s:sub(3, 4), 16) / 255,
    tonumber(s:sub(5, 6), 16) / 255,
    a or 1,
  }
end
Theme.hex = hex

-- Neutrals + one warm accent + semantics.  Dark only: the watch is OLED
-- (true black saves power) and the desktop shell uses a near-black.
Theme.color = {
  bgRound      = hex("#000000"),
  bgRect       = hex("#0F0F12"),
  surface      = hex("#1E1E23"),   -- chips
  surfaceHigh  = hex("#2A2A31"),   -- pressed / focused chip
  surfaceLow   = hex("#16161A"),   -- cards, drop zone
  outline      = hex("#3B3A42"),
  onSurface    = hex("#F3F2F6"),   -- primary text (15.8:1 on surface)
  onSurfaceVar = hex("#C6C5CF"),   -- secondary text (10.1:1)
  muted        = hex("#9C9BA6"),   -- captions (6.2:1)
  primary      = hex("#FF8A65"),   -- warm coral accent
  onPrimary    = hex("#3B1105"),   -- text on primary (8.9:1)
  primaryDim   = hex("#5C2414"),   -- tinted container
  onPrimaryDim = hex("#FFDBCF"),
  success      = hex("#8BD6A0"),
  error        = hex("#FF8A80"),
  scrim        = hex("#000000", 0.82),
  focus        = hex("#FFB59D"),
}

-- One swatch per game for its round badge (own art, no cartridge labels).
Theme.game = {
  red       = { bg = hex("#E5484D"), fg = hex("#FFFFFF"), mark = "R" },
  blue      = { bg = hex("#3E7BFA"), fg = hex("#FFFFFF"), mark = "B" },
  yellow    = { bg = hex("#F5C518"), fg = hex("#2A2000"), mark = "Y" },
  gold      = { bg = hex("#D4A72C"), fg = hex("#2A1F00"), mark = "G" },
  silver    = { bg = hex("#B4BBC4"), fg = hex("#1C2026"), mark = "S" },
  crystal   = { bg = hex("#59C3E6"), fg = hex("#062430"), mark = "C" },
  firered   = { bg = hex("#FF6B3D"), fg = hex("#2E0B00"), mark = "FR" },
  leafgreen = { bg = hex("#5CC46B"), fg = hex("#062A0E"), mark = "LG" },
  ruby      = { bg = hex("#D6336C"), fg = hex("#FFFFFF"), mark = "Ru" },
  sapphire  = { bg = hex("#3D6FE0"), fg = hex("#FFFFFF"), mark = "Sa" },
  emerald   = { bg = hex("#2FB57A"), fg = hex("#04281A"), mark = "E" },
}
Theme.gameFallback = { bg = hex("#55545C"), fg = hex("#FFFFFF"), mark = "?" }

-- Type scale (dp).  Manrope 700 for titles and chip labels, 600 for text.
Theme.type = {
  display = 26,
  title   = 17,
  label   = 15,
  body    = 13.5,
  caption = 11.5,
  micro   = 10,
}

-- Spacing (4 dp grid), sizes, radii (dp)
Theme.space = { xs = 4, s = 8, m = 12, l = 16, xl = 24 }
Theme.size = {
  chip = 52,          -- Wear OS chip height
  chipCompact = 42,
  badge = 30,         -- game badge / chip icon disc
  icon = 22,
  touch = 48,         -- minimum touch target
  ring = 4,           -- progress / focus ring stroke
  chipWidthRound = 0.80,  -- of the diameter, at the centre line
  columnRect = 420,   -- content column on rectangular screens
}

Theme.motion = {
  splash = 1.6,       -- seconds the credit splash stays up
  fade = 0.18,
  scrollEase = 14,    -- 1/s, rotary / focus scroll easing
  friction = 3.2,     -- 1/s, fling decay
}

local FONT_BOLD = "assets/fonts/manrope/Manrope-Bold.ttf"
local FONT_TEXT = "assets/fonts/manrope/Manrope-SemiBold.ttf"
local fonts = {}

-- Manrope at `dp` * Theme.dp, crisp at the screen's real pixel density.
function Theme.font(dpSize, bold)
  local G = love.graphics
  local dpi = (G.getDPIScale and tonumber(G.getDPIScale())) or 1
  if dpi <= 0 then dpi = 1 end
  local units = math.max(6, dpSize * Theme.dp)
  local px = math.floor(units * dpi + 0.5)
  local key = (bold and "b" or "t") .. px
  local f = fonts[key]
  if f then return f end
  local ok
  ok, f = pcall(G.newFont, bold and FONT_BOLD or FONT_TEXT, px / dpi, "normal", dpi)
  if not ok or not f then f = G.newFont(math.max(6, px / dpi)) end
  fonts[key] = f
  return f
end

-- Current layout: round watch face or rectangle.  Sets Theme.dp.
--   { round, cx, cy, R, x, y, w, h }  (LOVE units)
function Theme.layout()
  local G = love.graphics
  local Watch = require("src.core.Watch")
  if Watch.active() then
    local cx, cy, R = Watch.face()
    Theme.dp = (2 * R) / 227
    return { round = true, cx = cx, cy = cy, R = R,
             x = cx - R, y = cy - R, w = 2 * R, h = 2 * R }
  end
  local x, y = 0, 0
  local w, h = G.getDimensions()
  local ok, SafeArea = pcall(require, "src.core.SafeArea")
  if ok and SafeArea and SafeArea.windowRect then
    local okR, sx, sy, sw, sh = pcall(SafeArea.windowRect)
    if okR and tonumber(sw) and sw > 0 and sh > 0 then x, y, w, h = sx, sy, sw, sh end
  end
  Theme.dp = math.max(1, math.min(2.4, math.min(w / 460, h / 520)))
  return { round = false, cx = x + w / 2, cy = y + h / 2, R = math.min(w, h) / 2,
           x = x, y = y, w = w, h = h }
end

Theme.dp = 1

return Theme
