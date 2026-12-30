-- Windowless host of the ROM import for build-with-rom.sh (see main.lua).
function love.conf(t)
  love.filesystem.setSymlinksEnabled(true)
  t.identity = "gen1recomp-personal"
  t.version = "11.5"
  for _, name in ipairs({ "audio", "graphics", "joystick", "keyboard", "mouse", "physics",
      "sensor", "sound", "touch", "video", "window", "font" }) do
    t.modules[name] = false
  end
end
