# Changelog

Not the world's most organized changelog, but here's roughly what changed.

## V1.7.5

Big media upgrade: videos no longer cut off early, you can play audio with them now, and `~/.config/fastfetch/logos/` treats every file type the same.

- Unlimited-length video playback: fixed videos cutting off and looping after 5-9 seconds (removed the old 10s/60-frame cutoffs and bumped cache keys so old truncated caches don't stick around). Any video longer than 8 seconds now streams live right inside the Fastfetch logo area with a sliding-window `ffmpeg` buffer (<300KB temp usage, starts almost instantly even for multi-hour videos) using high-res `kitten icat` in Kitty or compact `chafa` in other terminals.
- Added `ff --audio` (and `ff video play --audio`): plays the video's audio track in sync with the logo animation using whichever player you already have (`ffplay`, `mpv`, `cvlc`, `paplay`, `pw-play`, `aplay`, or `afplay` on macOS), keeps frames paced to wall-clock time so A/V stays synced, and stops cleanly on any keypress or Ctrl+C. `ff doctor` checks audio player readiness too.
- Drop any file into `~/.config/fastfetch/logos/` and use it just like a normal `.txt` or `.png`: `.txt`, `.png`, `.jpg`, `.webp`, `.gif`, `.apng`, `.avif`, `.heic`, `.jxl`, `.svg`, `.mp4`, `.webm`, `.mkv`, `.mov`, etc. all work by filename or without the extension (`ff logo myclip`, `ff video myclip`, `ff kitty mypic`), show up with `[txt]`/`[img]`/`[gif]`/`[vid]` tags in `ff list-logos` and the TUI Logo menu, preview cleanly in the Custom Gallery and Live Preview (instant poster preview on long videos so flipping never stalls), and autocomplete in bash.

## V1.7.1

Got tired of hammering number keys and watching the terminal flicker, so this update mostly makes the TUI nicer to use and fixes a pile of bugs.

- Arrow keys work in the TUI now (`↑`/`↓`/`←`/`→`, `Tab`, `Home`/`End`, vim keys too, `Enter` to pick), and resizing the terminal no longer scrambles the box. Old number/letter hotkeys still work.
- Rewrote the TUI drawing loop to run in the alternate screen buffer with synchronized frame flushes, cached config state, inline toast messages (no more `sleep` pauses), and zero subshell/jq forks when moving around menus.
- Logo gallery is actually fast now and shows built-in previews in full color (fixed `--pipe` stripping color). Built-in logos get cached once per fastfetch version, `Tab` swaps to custom logos, `←`/`→` flips through previews without kicking you back, `a` applies immediately, `x` jumps to a random one, `c` cycles color themes right in the preview, and `*` marks whatever logo you're already using.
- `ff` starts faster too. Terminal width math AND downscaled ASCII logos get cached on disk, `sed`+`awk` pipes were merged into single passes, and update checks run in the background instead of making you wait on curl.
- Added a bunch of extra stuff: visual module reorder editor, a browsable 40+ module catalog picker (toggle modules with `Space`/`Enter`), an interactive live preview sandbox (shuffle, random logo, cycle themes, undo, or benchmark right from the preview), an interactive status/diagnostics screen (`d` doctor, `f` fix, `e` edit JSON, `b` bench, `v` preview), interactive backup picker with diff, 12 color themes with precomputed swatches (added `everforest`, `kanagawa`, `random`, and live preview), `ff random` / `X` in the TUI, `ff bench`, `ff completions install`, a `server` preset, named config profiles (`ff profile`), display tweaks (`ff display`), logo padding/position, `ff undo` (or `Z` in the TUI), `ff edit` (`E` in the TUI), and `ff doctor --fix` (now checks terminal image support and PATH too).
- Installer now backs up your old `config.jsonc` before overwriting it even if you forget `-nodelete`.
- NixOS support: the installer (and `ff doctor --fix`) now installs `fastfetch`, `jq`, `chafa`, and `imagemagick` automatically via `nix profile` with a `nix-env` fallback, handles read-only Home Manager shell rc files without crashing, and supports `-nix-declarative` if you'd rather paste a snippet into `configuration.nix` or `home.nix`.
- Fixed Kitty image support and cleaned up the messy TUI Image menu (removed the 3 confusing duplicate Kitty options and merged them into one smart toggle). Running plain `ff` inside Kitty (or Ghostty/WezTerm/Konsole/Warp) now automatically uses native Kitty graphics (`kitty-icat` with aspect-matched `width` & `height`) instead of staying stuck on chafa (pass `ff --chafa` if you ever want to force chafa), stops overwriting your saved Kitty setting when you open another terminal, trims chafa sizing slightly (~82%) so it sits cleaner next to your info, and drops the iTerm-only `preserveAspectRatio` key that broke Kitty.
- Added full GIF, WebP, extra image, and video logo support right inside the Fastfetch logo area: drop in `.gif`, `.webp` (static & animated), `.apng`, `.avif`, `.heic`, `.jxl`, `.svg`, `.ico`, `.tga`, `.psd`, `.qoi`, or videos (`.mp4`, `.webm`, `.mkv`, `.mov`, `.avi`, etc.) with `ff logo ~/file`, `ff gif ~/file`, or `ff video ~/file` and just run `ff`. In Kitty, GIFs/WebPs play natively via `kitty-icat` and videos auto-cache to a crisp animated GIF via `ffmpeg`; in other terminals `ff` animates cached `chafa` frames right inside the logo area side-by-side with your system info (press any key to exit, or use `ff --static` for a single frame). Installer & `ff doctor --fix` now include `ffmpeg` too.
- Bug fixes: fixed the TUI exit trap where pressing Exit/`0`/`q` opened Help and sent you right back into the menu (unquoted `?` wildcard in bash `case`), fixed `ff update` throwing `syntax error near unexpected token '('` or `update: command not found` right after updating (installer now writes to a temp file and atomically moves it into place instead of overwriting the running script in place), fixed a weird glitch where a tiny garbled copy of your fastfetch system info could show up inside the logo area (builtin logo capture now uses an empty-modules config so info text can never bleed into the logo), fixed logos getting stretched wide and squished short when auto-fitting, fixed the `Delete` key not working in the visual module editor and backup manager, real JSONC comment stripping (without breaking `https://` URLs), Fish shell PATH actually using fish syntax instead of bash `export`, atomic config writes, `~/` path expansion, booleans/numbers not turning into strings in `ff module set`, gallery crashing at page 1/last under `set -e`, macOS bash 3.2 `diff` error, and `ff reset os` ignoring custom OS names.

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
