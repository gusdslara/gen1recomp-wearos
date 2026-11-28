# Manrope

Used by the launcher shell (`src/shell/`) for its interface text.

- Source: Google Fonts, `ofl/manrope/Manrope[wght].ttf`
  (https://github.com/google/fonts/tree/main/ofl/manrope), by The Manrope
  Project Authors (https://github.com/googlefonts/manrope).
- License: SIL Open Font License 1.1, see `OFL.txt`.
- `Manrope-SemiBold.ttf` (wght 600) and `Manrope-Bold.ttf` (wght 700) are static
  instances of the variable font, made with
  `python3 -m fontTools.varLib.instancer "Manrope[wght].ttf" wght=600 --update-name-table`
  (and `wght=700`). LÖVE loads only the default instance of a variable font.
