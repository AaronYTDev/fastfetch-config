# Changelog

Not the world's most organized changelog, but here's roughly what changed.

## V1.7.1

Got tired of hammering number keys and watching the terminal flicker, so this update mostly makes the TUI nicer to use and fixes a pile of bugs.

- Arrow keys work in the TUI now (`↑`/`↓`/`←`/`→`, vim keys too, `Enter` to pick). Old number/letter hotkeys still work.
- Rewrote the TUI drawing loop to buffer frames instead of clearing and redrawing line by line. Way less flicker, way fewer subshells.
- Logo gallery is actually fast now. Built-in logos get cached once per fastfetch version, `Tab` swaps to your custom logos, `←`/`→` flips through previews without kicking you back to the list, `a` applies immediately, and `x` jumps to a random one.
- `ff` starts faster too (caches terminal width math and checks for updates in the background instead of making you wait on curl).
- Added a bunch of extra stuff: visual module reorder editor, interactive backup picker with diff, 10 color themes with color swatches, a `server` preset, named config profiles (`ff profile`), display tweaks (`ff display`), logo padding/position, `ff undo` (or `Z` in the TUI), `ff edit`, and `ff doctor --fix`.
- Bug fixes: real JSONC comment stripping (without breaking `https://` URLs), Fish shell PATH actually using fish syntax instead of bash `export`, atomic config writes, `~/` path expansion, booleans/numbers not turning into strings in `ff module set`, gallery crashing at page 1/last under `set -e`, macOS bash 3.2 `diff` error, and `ff reset os` ignoring custom OS names.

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
