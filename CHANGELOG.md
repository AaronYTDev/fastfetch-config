# Changelog

Not the world's most organized changelog, but here's roughly what changed.

## V1.7.1

Got tired of hammering number keys and watching the terminal flicker, so this update mostly makes the TUI actually nice to use and fixes a pile of dumb bugs.

- Arrow keys work in the TUI now (`↑`/`↓`/`←`/`→`, vim keys if you're into that, `Enter` to pick). Old number/letter hotkeys still work because muscle memory is real.
- Rewrote the TUI drawing loop to buffer frames instead of clearing and redrawing line by line. Way less flicker, way fewer subshells.
- Logo gallery isn't painfully slow anymore — built-in logos get cached once per fastfetch version, you can press `Tab` to peek at your custom logos, `←`/`→` to flip through previews without getting kicked back to the list, `a` to slap a logo on immediately, or `x` to gamble on a random one.
- `ff` itself starts faster now too (caches terminal width math and checks for updates in the background instead of making you wait on curl).
- Added a bunch of extra stuff while I was in there: visual module reorder editor, interactive backup picker with diff, 10 color themes with actual color swatches, a `server` preset, named config profiles (`ff profile`), display tweaks (`ff display`), logo padding/position, `ff undo` (or `Z` in the TUI) for when you mess something up, `ff edit`, and `ff doctor --fix` to patch things automatically.
- Fixed a bunch of bugs: real JSONC comment stripping (without mangling `https://` URLs), Fish shell PATH actually using fish syntax instead of bash `export`, atomic config writes so a crash won't wipe your config, `~/` paths working properly, booleans/numbers not getting turned into strings in `ff module set`, gallery crashing at page 1/last under `set -e`, macOS bash 3.2 blowing up on `diff`, and `ff reset os` ignoring custom OS names.

## V1.7.0

The testing build got promoted to stable, so all of that is now the normal build. The big stuff:

- Image logos. chafa, or the native Kitty graphics protocol if you're in Kitty. Auto mode picks whichever one fits your terminal.
- Sizing controls: `ff logo size 40x16` for an exact box, `ff logo width/height` to set one side and keep the aspect ratio.
- Logos re-fit to the terminal on every run, so wide ones stop wrapping.
- Experimental macOS support, with Homebrew or MacPorts.
- Backups, `diff`, and `clean` got portability fixes so they don't rely on GNU-only `stat` and `wc -L`.
- Fixed `ff diag` bailing out when jq was missing, `ff reset all` only handling one module, and picking a logo that already lives in your logos folder erroring on itself.

## V1.6.8 and before

Stuff happened. The git log has the details.
