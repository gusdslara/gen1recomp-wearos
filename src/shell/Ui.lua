-- Drawing and input for the launcher shell: one scrolling list of items,
-- laid out the Wear OS way on a round face (items shrink and fade toward the
-- rim, a curved position indicator on the right, the time on top, swipe
-- right to go back, the crown scrolls one item per step) and as a centred
-- column on rectangular screens (mouse wheel, keyboard and gamepad focus).
--
-- Items:
--   { kind = "title",   text, sub }
--   { kind = "chip",    label, sub, icon, game, tone = "primary" | nil,
--                       onTap = fn, onHold = fn, disabled }
--   { kind = "section", text }
--   { kind = "text",    text, tone = "body" | "muted" | "caption", strong }
--   { kind = "spacer",  h }

local Theme = require("src.shell.Theme")

local Ui = {}

local C = Theme.color

local function now()
  return (love.timer and love.timer.getTime()) or os.clock()
end

local function smooth(t)
  if t <= 0 then return 0 end
  if t >= 1 then return 1 end
  return t * t * (3 - 2 * t)
end

local function setColor(G, c, a)
  G.setColor(c[1], c[2], c[3], (c[4] or 1) * (a or 1))
end
Ui.setColor = setColor

function Ui.buzz(sec)
  if love.system and love.system.vibrate then pcall(love.system.vibrate, sec or 0.012) end
end

-- `text` cut with an ellipsis to fit `maxW` with `font`.
function Ui.ellipsize(font, text, maxW)
  text = tostring(text or "")
  if font:getWidth(text) <= maxW then return text end
  local ok, utf8 = pcall(require, "utf8")
  local chars = {}
  if ok and utf8 and utf8.codes then
    for _, c in utf8.codes(text) do chars[#chars + 1] = utf8.char(c) end
  else
    for c in text:gmatch(".") do chars[#chars + 1] = c end
  end
  local lo, hi = 0, #chars
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if font:getWidth(table.concat(chars, "", 1, mid) .. "…") <= maxW then lo = mid else hi = mid - 1 end
  end
  return table.concat(chars, "", 1, lo) .. "…"
end

local function icon(name, x, y, size, color, alpha)
  local ok, Icons = pcall(require, "src.ui.kit.Icons")
  if not ok or not Icons.has(name) then return false end
  Icons.draw(name, x, y, size, { color[1] * 255, color[2] * 255, color[3] * 255 }, alpha or 1)
  return true
end
Ui.icon = icon

-- The round badge a game wears in lists: its swatch and short mark.
function Ui.gameBadge(G, gameId, cx, cy, d, alpha)
  local sw = Theme.game[gameId] or Theme.gameFallback
  setColor(G, sw.bg, alpha)
  G.circle("fill", cx, cy, d / 2, 40)
  local font = Theme.font(#sw.mark > 1 and 11 or 13, true)
  G.setFont(font)
  setColor(G, sw.fg, alpha)
  local w = font:getWidth(sw.mark)
  G.print(sw.mark, math.floor(cx - w / 2 + 0.5), math.floor(cy - font:getHeight() / 2 + 0.5))
end

-------------------------------------------------------------- the list --

local List = {}
List.__index = List
Ui.List = List

function Ui.newList(items, opts)
  opts = opts or {}
  return setmetatable({
    items = items or {},
    scroll = 0, vel = 0, target = nil,
    focus = opts.focus, showFocus = false,
    pointer = nil, lastScrollAt = -10, built = nil,
    onBack = opts.onBack,
  }, List)
end

function List:setItems(items, keepScroll)
  self.items = items or {}
  self.built = nil
  if not keepScroll then
    self.scroll, self.vel, self.target = 0, 0, nil
  end
  if self.focus and not (self.items[self.focus] and self.items[self.focus].kind == "chip") then
    self.focus = nil
  end
end

local function isChip(it) return it and it.kind == "chip" and not it.disabled end

-- content geometry, dp: viewport top/bottom on screen, column width, item tops
function List:_build(L)
  local dp = Theme.dp
  local key = table.concat({ L.round and 1 or 0, math.floor(L.w), math.floor(L.h), #self.items }, ":")
  if self.built and self.built.key == key then return self.built end
  local b = { key = key }
  if L.round then
    b.colW = Theme.size.chipWidthRound * L.w / dp
    b.top = L.cy - L.R * 0.74         -- first item's top (LOVE units)
    b.bottom = L.cy + L.R * 0.66      -- where the last item may end
  else
    b.colW = math.min(Theme.size.columnRect, L.w / dp - 2 * Theme.space.l)
    b.top = L.y + Theme.space.xl * dp
    b.bottom = L.y + L.h - Theme.space.xl * dp
  end
  local textW = b.colW - (L.round and 2 * Theme.space.s or 0)
  local y = 0
  for _, it in ipairs(self.items) do
    local h
    if it.kind == "title" then
      local f = Theme.font(it.big and Theme.type.display or Theme.type.title, true)
      local _, lines = f:getWrap(it.text or "", textW * dp)
      h = (#lines * f:getHeight()) / dp + Theme.space.s
      if it.sub then
        local fs = Theme.font(Theme.type.caption, false)
        local _, sl = fs:getWrap(it.sub, textW * dp)
        h = h + (#sl * fs:getHeight()) / dp
      end
      h = h + Theme.space.xs
    elseif it.kind == "chip" then
      h = it.compact and Theme.size.chipCompact or Theme.size.chip
    elseif it.kind == "section" then
      h = 28
    elseif it.kind == "text" then
      local size = it.tone == "caption" and Theme.type.caption or Theme.type.body
      local f = Theme.font(size, it.strong)
      local _, lines = f:getWrap(it.text or "", textW * dp)
      it._lines = lines
      h = (#lines * f:getHeight()) / dp + Theme.space.s
    else
      h = it.h or Theme.space.m
    end
    it._top, it._h = y, h
    y = y + h + Theme.space.xs
  end
  b.total = y
  b.maxScroll = math.max(0, b.total - (b.bottom - b.top) / dp)
  b.textW = textW
  self.built = b
  return b
end

function List:_clamp(b)
  if self.scroll < 0 then self.scroll = 0; self.vel = 0 end
  if self.scroll > b.maxScroll then self.scroll = b.maxScroll; self.vel = 0 end
end

-- Scroll so item i sits in the readable middle of the face / column.
function List:reveal(i, L, instant)
  local b = self:_build(L)
  local it = self.items[i]
  if not it then return end
  local dp = Theme.dp
  local mid = ((L.round and L.cy or (b.top + b.bottom) / 2) - b.top) / dp
  local want = it._top + it._h / 2 - mid
  want = math.max(0, math.min(b.maxScroll, want))
  if instant then self.scroll, self.target = want, nil else self.target = want end
end

function List:update(dt, L)
  local b = self:_build(L)
  local t = now()
  local p = self.pointer
  if p and p.item and not p.moved and not p.held and p.item.onHold
      and t - p.t0 >= 0.55 then
    p.held = true
    Ui.buzz(0.03)
    p.item.onHold(p.item)
  end
  if not (p and p.dragging) then
    if self.target then
      local k = 1 - math.exp(-Theme.motion.scrollEase * dt)
      self.scroll = self.scroll + (self.target - self.scroll) * k
      if math.abs(self.target - self.scroll) < 0.3 then self.scroll, self.target = self.target, nil end
      self.lastScrollAt = t
    elseif math.abs(self.vel) > 1 then
      self.scroll = self.scroll + self.vel * dt
      self.vel = self.vel * math.exp(-Theme.motion.friction * dt)
      self.lastScrollAt = t
    else
      self.vel = 0
    end
  end
  self:_clamp(b)
end

-- item transform on screen: x, y, w, h, alpha
local function placed(self, b, L, it)
  local dp = Theme.dp
  local y = b.top + (it._top - self.scroll) * dp
  local h = it._h * dp
  local w = b.colW * dp
  local alpha, scale = 1, 1
  if L.round then
    local d = math.abs((y + h / 2) - L.cy) / L.R
    scale = 1 - 0.22 * smooth((d - 0.42) / 0.5)
    alpha = 1 - 0.9 * smooth((d - 0.58) / 0.36)
    -- never wider than the circle at the item's outer edge
    local edge = math.max(math.abs(y - L.cy), math.abs(y + h - L.cy))
    if edge < L.R then
      local chord = 2 * math.sqrt(L.R * L.R - edge * edge) * 0.94
      w = math.min(w * scale, chord)
    else
      w = 0
    end
    local hs = h * scale
    y = y + (h - hs) / 2
    h = hs
  else
    if y + h < L.y or y > L.y + L.h then alpha = 0 end
  end
  return L.cx - w / 2, y, w, h, alpha, scale
end

local function drawChip(G, it, x, y, w, h, alpha, scale, pressed, focused)
  local dp = Theme.dp
  local primary = it.tone == "primary"
  local fill = primary and C.primary or (pressed and C.surfaceHigh or C.surface)
  if it.disabled then fill = C.surfaceLow end
  setColor(G, fill, alpha)
  G.rectangle("fill", x, y, w, h, h / 2, h / 2, 32)
  if pressed and primary then
    setColor(G, { 1, 1, 1 }, 0.14 * alpha)
    G.rectangle("fill", x, y, w, h, h / 2, h / 2, 32)
  end
  if focused then
    G.setLineWidth(2 * dp)
    setColor(G, C.focus, alpha)
    G.rectangle("line", x - 2 * dp, y - 2 * dp, w + 4 * dp, h + 4 * dp, h / 2 + 2 * dp, h / 2 + 2 * dp, 32)
  end
  local pad = Theme.space.m * dp * scale
  local tx = x + pad
  local mid = y + h / 2
  local d = Theme.size.badge * dp * scale
  if it.game then
    Ui.gameBadge(G, it.game, tx + d / 2, mid, d, alpha)
    tx = tx + d + Theme.space.s * dp * scale
  elseif it.icon then
    local s = Theme.size.icon * dp * scale
    local ink = primary and C.onPrimary or (it.disabled and C.muted or C.onSurface)
    if icon(it.icon, tx, mid - s / 2, s, ink, alpha) then
      tx = tx + s + Theme.space.s * dp * scale
    end
  end
  local maxW = x + w - pad - tx
  if maxW <= 4 then return end
  local fl = Theme.font(Theme.type.label * scale, true)
  local ink = primary and C.onPrimary or (it.disabled and C.muted or C.onSurface)
  local subInk = primary and C.onPrimary or C.onSurfaceVar
  local label = Ui.ellipsize(fl, it.label or "", maxW)
  if it.sub and it.sub ~= "" then
    local fs = Theme.font(Theme.type.caption * scale, false)
    local sub = Ui.ellipsize(fs, it.sub, maxW)
    local total = fl:getHeight() * 0.92 + fs:getHeight() * 0.92
    local ty = mid - total / 2
    G.setFont(fl)
    setColor(G, ink, alpha)
    G.print(label, math.floor(tx + 0.5), math.floor(ty + 0.5))
    G.setFont(fs)
    setColor(G, subInk, alpha * (primary and 0.85 or 1))
    G.print(sub, math.floor(tx + 0.5), math.floor(ty + fl:getHeight() * 0.92 + 0.5))
  else
    G.setFont(fl)
    setColor(G, ink, alpha)
    G.print(label, math.floor(tx + 0.5), math.floor(mid - fl:getHeight() / 2 + 0.5))
  end
end

function List:draw(L)
  local G = love.graphics
  local b = self:_build(L)
  local dp = Theme.dp
  local p = self.pointer
  G.push("all")
  -- a round face clips by itself, and items fade out before the rim
  if not L.round then G.setScissor(L.x, L.y, L.w, L.h) end
  for i, it in ipairs(self.items) do
    local x, y, w, h, alpha, scale = placed(self, b, L, it)
    it._rect = nil
    if alpha > 0.02 and w > 0 and y + h > (L.round and L.cy - L.R or L.y)
        and y < (L.round and L.cy + L.R or L.y + L.h) then
      if it.kind == "chip" then
        local pressed = p and p.item == it and not p.moved
        drawChip(G, it, x, y, w, h, alpha, scale, pressed, self.showFocus and self.focus == i)
        it._rect = { x, y, w, h }
      elseif it.kind == "title" then
        local f = Theme.font((it.big and Theme.type.display or Theme.type.title) * scale, true)
        G.setFont(f)
        setColor(G, it.accent and C.primary or C.onSurface, alpha)
        local tw = b.textW * dp * scale
        G.printf(it.text or "", math.floor(L.cx - tw / 2), math.floor(y), tw, "center")
        if it.sub then
          local _, lines = f:getWrap(it.text or "", tw)
          local fs = Theme.font(Theme.type.caption * scale, false)
          G.setFont(fs)
          setColor(G, C.onSurfaceVar, alpha)
          G.printf(it.sub, math.floor(L.cx - tw / 2), math.floor(y + #lines * f:getHeight()), tw, "center")
        end
      elseif it.kind == "section" then
        local f = Theme.font(Theme.type.caption * scale, true)
        G.setFont(f)
        setColor(G, C.muted, alpha)
        local tw = b.colW * dp * scale
        G.printf(it.text or "", math.floor(L.cx - tw / 2 + Theme.space.s * dp),
          math.floor(y + h - f:getHeight() - 2 * dp), tw - 2 * Theme.space.s * dp,
          L.round and "center" or "left")
      elseif it.kind == "text" then
        local size = it.tone == "caption" and Theme.type.caption or Theme.type.body
        local f = Theme.font(size * scale, it.strong)
        G.setFont(f)
        local ink = it.tone == "muted" and C.muted or (it.tone == "caption" and C.onSurfaceVar or C.onSurface)
        if it.tone == "error" then ink = C.error end
        setColor(G, ink, alpha)
        local tw = b.textW * dp * scale
        G.printf(it.text or "", math.floor(L.cx - tw / 2), math.floor(y), tw,
          it.align or (L.round and "center" or "left"))
      end
    end
  end
  G.setScissor()
  G.pop()
  self:_drawIndicator(G, b, L)
end

function List:_drawIndicator(G, b, L)
  if b.maxScroll <= 0 then return end
  local dp = Theme.dp
  local t = now()
  local since = t - self.lastScrollAt
  local a = (self.pointer and self.pointer.dragging) and 1 or (1 - smooth((since - 1.2) / 0.4))
  if a <= 0 then return end
  local frac = math.max(0.12, math.min(1, (b.total - b.maxScroll) / b.total))
  local pos = self.scroll / b.maxScroll
  G.push("all")
  G.setLineStyle("smooth")
  if L.round then
    local r = L.R - 6 * dp
    local span = 0.62  -- radians, centred on the right (3 o'clock)
    local a0 = -span / 2
    G.setLineWidth(4 * dp)
    setColor(G, C.outline, a)
    G.arc("line", "open", L.cx, L.cy, r, a0, a0 + span, 32)
    local len = span * frac
    local s0 = a0 + (span - len) * pos
    setColor(G, C.onSurface, a)
    G.arc("line", "open", L.cx, L.cy, r, s0, s0 + len, 24)
  else
    local x = L.cx + (b.colW / 2 + Theme.space.s) * dp
    local y0, y1 = b.top, b.bottom
    local h = (y1 - y0)
    G.setLineWidth(3 * dp)
    setColor(G, C.outline, a * 0.8)
    G.line(x, y0, x, y1)
    setColor(G, C.onSurfaceVar, a)
    local th = h * frac
    local ty = y0 + (h - th) * pos
    G.line(x, ty, x, ty + th)
  end
  G.pop()
end

-------------------------------------------------------------- input --

local function hit(self, x, y)
  for i, it in ipairs(self.items) do
    local r = it._rect
    if r and isChip(it) and x >= r[1] and x <= r[1] + r[3] and y >= r[2] and y <= r[2] + r[4] then
      return it, i
    end
  end
  return nil
end

function List:pointerPressed(id, x, y)
  if self.pointer then return end
  self.showFocus = false
  local it = hit(self, x, y)
  self.pointer = { id = id, x0 = x, y0 = y, x = x, y = y, t0 = now(), item = it,
                   scroll0 = self.scroll, samples = { { t = now(), y = y } } }
  self.vel, self.target = 0, nil
end

function List:pointerMoved(id, x, y, L)
  local p = self.pointer
  if not p or p.id ~= id then return end
  local dp = Theme.dp
  p.x, p.y = x, y
  local dx, dy = x - p.x0, y - p.y0
  local slop = 8 * dp
  if not p.moved and (math.abs(dx) > slop or math.abs(dy) > slop) then
    p.moved = true
    p.horizontal = math.abs(dx) > math.abs(dy) * 1.3
  end
  if p.moved and not p.horizontal then
    p.dragging = true
    self.scroll = p.scroll0 - dy / dp
    local b = self:_build(L)
    self:_clamp(b)
    self.lastScrollAt = now()
    local s = p.samples
    s[#s + 1] = { t = now(), y = y }
    if #s > 6 then table.remove(s, 1) end
  end
end

-- returns "back" when the gesture was a swipe to go back
function List:pointerReleased(id, x, y, L)
  local p = self.pointer
  if not p or p.id ~= id then return end
  self.pointer = nil
  local dp = Theme.dp
  local dx, dy = x - p.x0, y - p.y0
  if p.horizontal then
    local need = (L.round and L.R * 0.45) or 90 * dp
    if dx > need and math.abs(dx) > math.abs(dy) * 1.3 then return "back" end
    return
  end
  if p.dragging then
    local s = p.samples
    local first, last = s[1], s[#s]
    local span = last.t - first.t
    if span > 0.005 and now() - last.t < 0.08 then
      self.vel = -((last.y - first.y) / span) / dp
    end
    return
  end
  if p.item and not p.held and isChip(p.item) then
    local it = hit(self, x, y)
    if it == p.item and p.item.onTap then
      p.item.onTap(p.item)
      return "tap"
    end
  end
end

function List:cancelPointer()
  self.pointer = nil
end

-- One crown / bezel / wheel step: about one chip.
function List:wheel(dy, L)
  local b = self:_build(L)
  if b.maxScroll <= 0 then return end
  local step = Theme.size.chip + Theme.space.xs
  local base = self.target or self.scroll
  local want = math.max(0, math.min(b.maxScroll, base - dy * step))
  if want ~= base then
    self.target = want
    self.lastScrollAt = now()
    if L.round then Ui.buzz(0.006) end
  end
end

-- Keyboard / gamepad focus.  dir = 1 (down) or -1 (up).
function List:moveFocus(dir, L)
  self.showFocus = true
  local n = #self.items
  local i = self.focus
  if not i then
    for k = 1, n do if isChip(self.items[k]) then i = k break end end
    if not i then return end
    self.focus = i
    self:reveal(i, L)
    return
  end
  local k = i + dir
  while k >= 1 and k <= n and not isChip(self.items[k]) do k = k + dir end
  if k >= 1 and k <= n then
    self.focus = k
    self:reveal(k, L)
  else
    -- past the last chip: let the text around it scroll into view
    self:wheel(-dir, L)
  end
end

function List:activateFocus()
  local it = self.focus and self.items[self.focus]
  if isChip(it) and it.onTap then
    it.onTap(it)
    return true
  end
  return false
end

function List:holdFocus()
  local it = self.focus and self.items[self.focus]
  if isChip(it) and it.onHold then
    it.onHold(it)
    return true
  end
  return false
end

------------------------------------------------------------ chrome --

-- Wear OS time text at the top of the face.
function Ui.timeText(L, alpha)
  if not L.round then return end
  local G = love.graphics
  local f = Theme.font(Theme.type.micro + 1, true)
  G.setFont(f)
  setColor(G, C.onSurfaceVar, alpha or 1)
  local s = os.date("%H:%M")
  local w = f:getWidth(s)
  G.print(s, math.floor(L.cx - w / 2), math.floor(L.cy - L.R + L.R * 0.075))
end

-- Circular progress (0..1, or nil for indeterminate) around the face / a dot.
function Ui.progressRing(L, p, color)
  local G = love.graphics
  local dp = Theme.dp
  local lw = Theme.size.ring * dp
  local r = L.round and (L.R - lw * 1.5) or math.min(L.w, L.h) * 0.22
  local cx, cy = L.cx, L.round and L.cy or (L.cy - r * 0.15)
  G.push("all")
  G.setLineStyle("smooth")
  G.setLineWidth(lw)
  setColor(G, C.outline, 0.6)
  G.circle("line", cx, cy, r, 96)
  setColor(G, color or C.primary)
  if p then
    G.arc("line", "open", cx, cy, r, -math.pi / 2, -math.pi / 2 + math.max(0.001, p) * 2 * math.pi, 96)
  else
    local a = now() * 4
    G.arc("line", "open", cx, cy, r, a, a + 1.3, 32)
  end
  G.pop()
  return cx, cy, r
end

function Ui.background(L)
  local G = love.graphics
  local w, h = G.getDimensions()
  G.push("all")
  G.origin()
  setColor(G, L.round and C.bgRound or C.bgRect)
  G.rectangle("fill", 0, 0, w, h)
  G.pop()
end

return Ui
