-- A stand-in for game.data.text in ROM-free suites.
--
-- Hand-ported scripts read every line the player sees from the ROM cache by
-- its pret label; the repository carries no copy of that text (bring your
-- own ROM -- tests/no_game_text_in_scripts_test.lua).  Suites that only care
-- WHICH line a branch prints use this table: any label reads back as
-- "<label>", so an assertion matches on the label name instead of on the
-- game's wording.  `overrides` (optional) pins specific labels.
return function(overrides)
  return setmetatable(overrides or {}, {
    __index = function(_, key)
      if type(key) == "string" and key:match("^[%w_.]+$") then
        return "<" .. key .. ">"
      end
      return nil
    end,
  })
end
