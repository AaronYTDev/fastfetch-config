# Changelog

Not the world's most organized changelog, but here's roughly what changed.

## V1.7.1

- Flicker-free double-buffered TUI with full arrow-key movement (`↑`/`↓`/`←`/`→`, `j`/`k`, `Home`/`End`, `PgUp`/`PgDn`, `Enter`) across the main menu, submenus, and Logo Gallery (all classic hotkeys still work).
- Much faster Logo Gallery & `ff` startup: pure-bash zero-fork ANSI padding, versioned built-in logo cache (`~/.config/fastfetch/.logos_cache`), cached terminal width measurement, and non-blocking background update checks.
- Gallery upgrades: press `Tab` to switch between built-in and custom logos, flip between logo previews using `←`/`→` without returning to the list, press `a` to apply directly, or `x` to jump to a random logo.
- New TUI editors & features: Visual Module Reorder Editor (`[`/`]` or `Shift+↑`/`Shift+↓`), Interactive Backup Picker with live Diff viewer, 10 Color Themes with 24-bit ANSI color swatches, 6 Module Presets (`default`, `minimal`, `neofetch`, `hardware`, `server`, `full`), named Config Profiles (`ff profile`), Display controls (`ff display separator|color|compact`), Logo Padding & Position, `ff undo`, `ff edit`, `ff preview`, and `ff doctor --fix`.
- Bug fixes: real JSONC comment support (`//` and `/* */` without breaking URLs), Fish shell `PATH` syntax fix, atomic `jq_apply` writes with empty-file protection, `~/` tilde & drag-and-drop quote expansion, typed booleans/numbers in `ff module set`, `set -e` gallery bounds crash, macOS Bash 3.2 `diff` subscript error, `ff reset os` on custom OS names, and piped installer `read` EOF exit.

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
