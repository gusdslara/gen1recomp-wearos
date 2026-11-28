-- #254: the launcher's native file pickers must not open while a mouse button
-- is still held.  All three (ROM, mod .zip, .sav) block the LOVE loop in
-- io.popen straight out of mousepressed, so SDL never processes the button-up
-- and never drops its pointer capture; on X11 the chooser then draws but
-- ignores the mouse.  The X11 half needs a human on a Linux box; the fake
-- mouse here only stays down until pump() is called.

package.path = "./?.lua;./?/init.lua;" .. package.path
if not _G.love then _G.love = require("tests.love_stub") end

local S = require("tests.harness").suite("launcher picker pointer grab")
local check, eq = S.check, S.eq


-- ---------------------------------------------------------------- the funnel
-- The release lives in HostShell.popen because every host spawn reaches the
-- OS through it; a caller reaching for io.popen directly would bring #254
-- back.  This assertion used to count io.popen calls in RomImporter, which is
-- where the release started out, and it went red the day the call was hoisted
-- into HostShell and nobody moved the check with it: RomImporter has held
-- zero io.popen calls since, so the count could never be the 1 it wanted.
-- Point it at the funnel that actually exists now.
-- Matched as pcall(io.popen rather than io.popen( because the spawn is
-- wrapped to swallow lua errors, so the call form never appears bare.
do
  local f = io.open("src/core/HostShell.lua", "rb")
  check(f ~= nil, "HostShell source is readable")
  if f then
    local src = f:read("*a")
    f:close()
    local calls = 0
    for _ in src:gmatch("pcall%(io%.popen") do calls = calls + 1 end
    eq(calls, 1, "every host spawn still funnels through the one io.popen"
      .. " call, which is where the pointer grab is released (#254)")
  end
end

-- The launcher shell must not grow a picker that goes around HostShell
-- (its pickers go through src/core/HostPicker, a worker thread).
do
  local f = io.open("src/shell/Shell.lua", "rb")
  check(f ~= nil, "Shell source is readable")
  if f then
    local src = f:read("*a")
    f:close()
    local calls = 0
    for _ in src:gmatch("io%.popen%(") do calls = calls + 1 end
    eq(calls, 0, "no picker calls io.popen behind HostShell's back (#254)")
  end
end

S.finish()
