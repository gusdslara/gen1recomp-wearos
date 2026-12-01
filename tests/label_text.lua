-- A stand-in for game.data.text in ROM-free suites.
--
-- Hand-ported scripts and the engine read every line the player sees from
-- the ROM cache by its pret label; the repository carries no copy of that
-- text (bring your own ROM -- tests/no_game_text_test.lua).
-- Suites that only care WHICH line a branch prints use this table: a label
-- reads back as its tests/fixture_data/text.lua placeholder ("<label>" plus
-- the label's {RAM:...}/{NUM:...} slots, so src/core/RomText.lua fills the
-- same arguments as with the real line), or as "<label>" for a label the
-- fixture does not list.  `overrides` (optional) pins specific labels.
local fixture = dofile("tests/fixture_data/text.lua")

return function(overrides)
  return setmetatable(overrides or {}, {
    __index = function(_, key)
      if fixture[key] ~= nil then return fixture[key] end
      if type(key) == "string" and key:match("^[%w_.]+$") then
        return "<" .. key .. ">"
      end
      return nil
    end,
  })
end
