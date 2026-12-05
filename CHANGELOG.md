# Changelog

Not the world's most organized changelog, but here's roughly what changed.

## V1.7.1

- Arrow key movement (`↑`/`↓`/`←`/`→` + `Enter`) across the main TUI menu, submenus, and the logo gallery (all original number/letter hotkeys still work).
- Faster TUI and logo gallery: pure-bash box padding (no `sed`/`awk` forks per line), single-pass logo list caching in `~/.config/fastfetch/.logos_cache`, and instant case-insensitive search.
- Module presets (`default`, `minimal`, `neofetch`, `hardware`, `full`), random built-in logo (`ff logo random`), color themes (`nord`, `catppuccin`, `matrix`, `sunset`, `ocean`), and shell completions (`bash`, `zsh`, `fish`).
- Fixed `set -e` crash on first/last page in the gallery, Bash 3.2 `diff` negative subscript error on macOS, `ff reset os` after setting a custom OS name, and `read` EOF exit code when piping the installer to `bash`.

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
