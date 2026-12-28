# Changelog

Not the world's most organized changelog, but here's roughly what changed.

## V1.8.2

Mostly bug fixes, and the source code is finally readable.

**If you used `ff --dry-run` before this, check your config.** It was ignored by `reset`, `undo`, `redo`, `profile load` and others, so they ran for real. Now they show a preview, or refuse to run if there isn't one.

New:
- `ff uninstall` removes the commands and tab completions. Your config stays unless you add `--purge`.
- Typos get a suggestion: `ff tetriss` says "Did you mean 'tetris'?" instead of a confusing fastfetch error.
- `ff help` is short now. `ff help all` has everything, `ff help logo` only shows lines about logos.
- `ff color 1 ff8800` works without the `#`.

Fixed:
- `ff rules` ignored the condition, so every rule always applied. A rule for your laptop also ran on your desktop.
- `ff undo` after `ff reset`, `ff random` or `ff import` went back to the wrong version.
- `ff module add <typo>` saved a module that doesn't exist, and then fastfetch failed every time.
- `ff color 1 <typo>` and `ff logo <typo>` said they worked. Now they tell you the name is wrong.
- `ff autostart` replaced a symlinked `.bashrc` or `.zshrc` with a normal file, which broke stow setups.
- `ff alias` let you use the name of a real command, and then the shortcut never ran.
- `ff update` could run half an installer if the download got cut off.
- The update check could mistake a GitHub error page for a version number.
- `ff diff` and `ff backup remove` returned success for a backup that doesn't exist.
- The bottom line of the main menu wrapped on normal-sized terminals.

Under the hood:
- `install-ff.sh` is now built from the files in `src/` by `build.sh`. Edit those, not the installer.
- The tests run on GitHub for every push, and `ff selftest` has 29 more checks.

Removed:
- The wall of commands and the "press enter to exit" at the end of the installer.

## V1.8.1

Automation, a change journal, personal shortcuts, a self test, and animations finally travel with your config.

- **Animations are no longer lost on backup or move.** `ff anim` folders are now carried by every path that moves your setup:
  - `ff export` / `.ffpack`: `assets/anims/<name>/frame_*.txt` and the active animation go into the bundle, and `ff import` puts them back (with path checks). The manifest records `active_anim` and `animation_count`.
  - `ff dotfiles export`: writes `anims/<name>/` plus `.active_anim`, since frames are plain text.
  - `ff cache status`: new `Animations` row, included in the total; `ff cache prune` says it keeps them.
  - `ff doctor`: checks the animations folder, counts them, and warns about animations with no frames. `ff diag` lists the folder and journal size too.
- **`ff rules` (context rules)**: switch your setup automatically by machine, user, terminal, window width, time of day or weekday.
  - Conditions: `host:<glob>`, `user:<name>`, `term:<glob>`, `width:<N|>N|<N>`, `time:<HH:MM-HH:MM>` (wraps midnight), `day:<mon,tue,...>`, `env:<VAR=glob>`, `always`.
  - Actions: `profile:`, `preset:`, `theme:`, `logo:`, `anim:`, `fx:`, `osname:`.
  - `ff rules add|list|remove|test|apply|on|off`. With `ff rules on`, plain `ff` applies matching rules, but only when the context signature (host, width, hour, user, terminal) really changed, so it never rewrites your config on every run.
- **`ff log` (change journal)**: one line per successful config write (`time | function | change`), capped at 400 lines, plus `ff log note "..."` for your own entries. `ff log list [N]` and `ff log clear`.
- **`ff alias` (personal shortcuts)**: `ff alias set night 'color theme nord'` then `ff night`. Names are validated, module names are refused, and recursion is capped at 5 levels. `ff alias list|remove`.
- **`ff anim render <name> [out.gif]`**: turn an animation into a shareable GIF or MP4, with the same `--effect` and `--fps` options as `ff record`. `ff record` and `ff anim render` now share one renderer (`_card_text`, `_card_raster`, `_card_encode`) instead of two copies.
- **`ff selftest`**: about 40 non-interactive checks that run in a throwaway `HOME`, so your real config is never touched: core commands, dot-path writes, error handling, undo/redo, presets, animations, rules, journal, aliases, cache, doctor, diag, lint, dotfiles export, and a full `.ffpack` export/import round trip with animations. `--only <word>`, `-v`, `--media` (also checks GIF rendering) and `--keep`. It exits non-zero when a check fails, so it works in CI without a terminal.
- **TUI: Create & Automate hub** (`ff create`, item `10` or `M` in `ff tui`, and an entry in the command palette): two tabs with room between items — Animations & Cards (list, new, add frame, play, set, off, delete, record card, save as GIF, selftest) and Automate (rules on/off, add a rule, test rules, journal, add/list shortcuts). Text prompts leave and re-enter the alternate screen cleanly.
- Bug fixes:
  - `ff selftest` no longer creates or touches the real config: it short-circuits before the config bootstrap.
  - Self test output uses `%b` so colour codes render instead of printing `\033` text.
  - Animation playback through a pipe now stops after one frame instead of looping forever.

## V1.8.0

Two new tools, a round of bug fixes, and a lot less code to carry.

- **Animated ASCII logo studio (`ff anim`)**: build your own multi-frame animated logo and play it as your Fastfetch logo.
  - `ff anim new <name> [--fps N]` creates an animation and seeds frame 1 from the logo you already use (a built-in, or your custom `.txt` art).
  - `ff anim add <name> "<text>"`, `ff anim add <name> --file <path>` or `ff anim add <name> -` (stdin) appends frames; `ff anim import <name> <files...>` adds several at once.
  - `ff anim list` marks the active animation, `ff anim show <name>` prints size, timing and the first frame, `ff anim play <name>` plays it next to your live system info, and `ff anim set|off|remove` controls it.
  - `ff anim set <name>` makes a plain `ff` play the animation beside your system info (`Space` pause, `q` quit, `--fps`, `--frames`, `--plain`). Piping it forces a single frame instead of looping forever. Frames are plain text in `~/.config/fastfetch/anims/<name>/`.
  - Any explicit logo choice (`ff logo ...`) turns the animation off automatically.
- **Share card recorder (`ff record`)**: `ff record out.gif` renders your current fetch output (logo plus info) into an animated GIF with a moving 24-bit colour effect, or into MP4/WebM/MKV if you pass that extension.
  - Options: `--fps N` (2-60), `--seconds N`, `--frames N`, `--effect rainbow|scan|fire|none`. It uses the active logo colour slot as the base colour and needs ImageMagick plus ffmpeg (it says so clearly when either is missing).
- Bug fixes:
  - `ff set <path>` and `ff get <path>` now handle numeric path segments: `ff set .logo.color.1 red` works instead of dying with a jq syntax error.
  - `ff set` no longer fails silently on malformed JSON values; it reports the problem and returns non-zero. This also fixes the string fallback that could never run because the writer exited the shell.
  - `ff logo <path>` no longer claims success for a file that does not exist. A path, media filename, or `.txt` that does not resolve now prints `File not found` and returns 1 instead of saving a broken built-in logo.
  - `ff gif play <file>` / `ff video play <file>` use the file you pass, and report `File not found` when it is missing, instead of ignoring it and saying no media logo is set.
  - `ff interact` on a non-TTY now says it needs an interactive terminal instead of exiting 1 with no output.
  - `remove_custom_logo` no longer relies on `YT_INDEX_FILE` being set before the YouTube code has run (`set -u` crash risk).
  - Logo galleries no longer divide by zero when the logo list is empty.
  - Temp folders from `ff record` are cleaned up at exit (`rm -rf` on the cleanup list, which holds temp folders as well as temp files).
- Optimisations:
  - The OS-off self-heal no longer runs two `grep` processes on every `ff` run; it remembers the config signature it already healed.
  - The config signature (`_file_sig`) is memoised, so one run pays for at most one `stat` call.
  - `_read_logo_cfg_fast` reuses that memoised signature, and `_heal_os_off` reuses the signature the logo reader already computed, removing a subshell per run.
  - Update-check age uses `EPOCHSECONDS` instead of a `date` fork.
  - `ff status` merges the OS-name lookup into its existing single jq call instead of a second one.
- Removed redundancy:
  - `install-ff-testing.sh` was a full 19,735-line copy of `install-ff.sh` (only `VERSION` differed), so every fix had to be made twice. It is now a ~25-line wrapper that runs `install-ff.sh` with `FF_CHANNEL=testing`.
  - The default config JSON existed in two places (installer and tool). It now lives only in the tool: the installer asks the installed binary for it via `--print-default-config`.

## V1.7.5

Big interactive FX, arcade games, media & usability upgrade: logos that physically interact with your Fastfetch output (Hand Grabber, 3D Extruded Spin, Gravity Debris Physics, Black Hole Vortex, Logo Fireworks, Pac-Man Chomper, Laser Cannon), 9 playable 60fps 24-bit arcade games right inside the logo area (working 3D DOOM Raycaster with shotgun & demons, Snake, Brick-Breaker, Bevel Tetris, Space Invaders, Neon Pong, 2048, Flappy, Game of Life), Live Interactive Output Sandbox, de-cluttered tabbed FX & Arcade Studio TUI with exact right-border alignment, YouTube Search TUI with automatic bot-check bypass, Logo-Only / YouTube Player mode, 60fps videos in Kitty, and `fetch` & `neofetch` support.

- Interactive Logo Special Effects (`ff fx <name>`, `ff studio`, direct shortcuts `ff grab`, `ff 3d`, `ff gravity`, `ff vortex`, `ff fireworks`, `ff laser`, `ff chomp`, `ff matrix`, `ff rainbow`, `ff glitch`, `ff fire`, `ff wave`, or flags `ff --3d`, `ff --vortex`, etc.): 12 real-time 60fps effects where your Fastfetch logo comes alive and physically interacts with your terminal output:
  - **Hand Grabber (`ff grab` / `ff fx hand`)**: an animated articulated mechanical hand reaches out from your logo across the terminal, grabs whatever Fastfetch output line you click or select with `↑`/`↓`, shakes it, yanks the text characters straight back into the logo, or throws them across the screen (`[t]`), with `[r]` to restore all stolen specs.
  - **Interactive 3D Extruded Logo (`ff 3d` / `ff fx 3d`)**: extrudes your current Fastfetch logo into a 3D volumetric ASCII object with perspective projection, depth shading, and directional lighting right next to your live system specs. Drag with your mouse or use arrow keys/WASD to rotate in 3D, `[Space]` to toggle auto-spin, `[+]`/`[-]` to zoom, `[[`/`]]` to change 3D extrusion depth, and `[c]` to cycle 4 shaders (Classic, Cyberpunk Neon, Gold, Matrix).
  - **2D Gravity & Debris Stacking (`ff gravity` / `ff fx gravity`)**: every character of your logo and Fastfetch output becomes a 2D rigid-body particle that physically collides with and stacks on top of other falling text characters like a real sand/debris pile (fixed characters piling into the same row), plus `[g]` gravity-direction/zero-G toggle, click/`[Space]` radial shockwaves, and `[r]` magnetic rewind.
  - **Black Hole Singularity Vortex (`ff vortex` / `ff fx vortex`)**: spawns an interactive gravitational singularity (`[Click]` to move, `[Space]` to invert push/pull, `[r]` to restore) that spirals logo and system-spec characters into glowing orbital trails.
  - **24-bit Logo Fireworks (`ff fireworks` / `ff fx fireworks`)**: launches colorful 24-bit firework shells from your logo that burst into gravity-affected spark showers illuminating your hardware specs (`[Click]`/`[Space]` to launch on demand).
  - **Pac-Man Chomper (`ff chomp`)**, **Laser Cannon (`ff laser`)**, **Matrix Digital Rain (`ff matrix`)**, **60fps RGB Neon Wave (`ff rainbow`)**, **Cyberpunk VHS Glitch (`ff glitch`)**, **Thermal Plasma Fire (`ff fire`)**, and **3D Sine Wave (`ff wave`)** (press `[m]`/`[Space]` to cycle live shaders), plus persistent startup effects (`ff fx set <name|off>`).
- 9 Playable 60fps 24-bit Arcade Games **inside the Fastfetch logo area** (`ff game <name>`, `ff arcade`, or direct terminal shortcuts like `ff doom`, `ff snake`, `ff breakout`, `ff tetris`, `ff invaders`, `ff pong`, `ff 2048`, `ff flappy`, `ff life`):
  - **Working 3D DOOM Raycaster (`ff doom` / `ff game doom`)**: completely rebuilt with a guaranteed open spawn cell, smooth wall-sliding collision, half-block (`▀`) 24-bit subpixel rendering (`38x36`), procedural brick/hazard/tech wall textures, perspective checkerboard floor & depth-shaded ceiling, patrolling 3D Cyber-Demons with glowing eyes, first-person twin-barrel shotgun with walk-bob & muzzle flash (`[Space]`/`[Click]`), health/ammo/kills HUD, and toggleable top-left radar mini-map (`[m]`).
  - **Arcade Snake (`ff snake`)**: upgraded with double-line neon arena, directional snake head, 24-bit emerald-to-cyan gradient scales, golden bonus stars `★`, particle bursts, and Unbounded Mode (`[u]`) with open portal gates to slither out and eat your CPU/GPU/RAM text.
  - **Logo Brick-Breaker (`ff breakout`)**: upgraded with 24-bit rainbow logo bricks, particle explosions, ball motion trails, metallic paddle, and falling power-up capsules (`[W]` Wide Paddle, `[M]` Multi-Ball).
  - **Bevel Tetris (`ff tetris`)**: upgraded with 24-bit 3D bevel blocks (`▛▀`), side HUD showing `NEXT` piece preview, `HOLD [c]` piece slot, level, and combo counter.
  - **Space Invaders (`ff invaders`)**, **Neon Arcade Pong (`ff pong`)**, **2048 Tile Puzzle (`ff 2048`)**, **Flappy Arcade (`ff flappy`)**, and **Conway's Game of Life (`ff life` with 24-bit cell age spectrum & `[g]` glider spawner)**.
- **Unified Interactive Canvas & Multi-FX Stage** (`ff interact` / `ff sandbox` / `ff live`, or press `I` in `ff tui`): combines live output editing with all 12 FX, shaders, and all 9 arcade games into one seamless stage. Click any line or pick with `↑`/`↓` to edit in place (`[Enter]`/`[e]`), reorder (`[`/`]`), delete/undo (`[x]`/`[z]`), toggle live canvas shaders (`[s]`: Rainbow, Matrix, Glitch, Fire, Wave), launch any FX (`[g]` HandGrab, `[3]` 3D, `[l]` Laser, `[c]` Chomper, `[p]` Gravity, `[v]` Vortex, `[w]` Fireworks), `[Tab]` smoothly across all 12 FX modes and back to Canvas (`[i]`), or launch all 9 games (`[1]`-`[9]`, `[0]`).
- Unified TUI Studios, De-cluttering & Bug Fixes: consolidated overlapping TUI menus into cohesive multi-tab hubs while keeping every CLI command and hotkey backwards-compatible:
  - **Module, Catalog & Layout Studio** (`tui_module_studio`): 3 clickable tabs combining Active Order (drag/swap + inline text + JSON property edit `[m]`), 40+ Module Catalog Picker & Quick-Text Editor, and Presets/Profiles/Display Settings.
  - **Logo, Media & Renderer Hub** (`tui_logo`): unified logo gallery, media/GIF/video/YouTube picker, animated playback, live renderer cycling (Auto/Kitty/Chafa/Raw/ASCII), fit/resize, position/padding, and random logo roll.
  - **Color & Theme Studio** (`tui_colors`): combines active slot swatches, 12 clickable color theme palettes, slot editor (`s`/`1-9`), display key/title color (`k`), 175+ color search (`/`), and randomizer in one screen.
  - **System, Backups & Recovery Hub** (`tui_system_hub`): 3 clickable tabs unifying Status & Doctor diagnostics, Backup/Restore/Diff manager, and Reset/Undo recovery.
  - Streamlined the main TUI menu to a clean 12-item 2-column grid, fixed all TUI box right-border `║` alignment (`_f_gpad`/`_f_row`), reset terminal alt-screen/cursor flags cleanly after exiting Python FX/games, and eliminated screen-bleed (`osOS:`, `erHost:`) between interactive modes.
- Added 3 new bundled custom ASCII logos (`hand`, `cube3d`, and `arcade`) installed automatically to `~/.config/fastfetch/logos/`.
- Logo-Only / YouTube Player mode & easy removal of every module: remove the OS line (`ff os off` / `ff osname off`), user@hostname header & underline (`ff title off`), terminal font (`ff terminalfont off` or `ff terminal font off`), or color palette blocks (`ff colors off` / `ff color off`), or clear all info at once (`ff logo-only` / `ff player` / `ff preset logo-only` / `ff module clear` / `[c]` in TUI) so only your logo or YouTube video player is shown. When all info modules are removed, the logo/video box automatically expands to use the full terminal width and `ff youtube` keeps the OS line hidden instead of re-adding it. Also fixed a bug where `ff os off` set the OS text to literal `OS: off` (existing configs with `OS: off` are healed automatically), added `title`, `separator`, `os`, `terminalfont`, `colors`, and `break` to the TUI Quick Module Editor (`S`), and added support for custom separator strings (`ff separator "==="`) and color palette symbols (`ff colors circle|diamond|triangle|star|block`).
- Interactive YouTube Search TUI (`ff youtube search [query]` / `ff yt search` or press `Y` in `ff tui`) + automatic anti-bot bypass: search and browse YouTube videos right in your terminal with mouse clicks, scroll wheel, or arrow keys, keep search history, jump to cached downloads (`[C]`), delete saved videos (`[D]`), preview thumbnails (`[T]`), toggle Player Mode (`[P]`), load more results (`[M]`), or paste a direct YouTube URL. Clicking or picking any video pops up an Audio Choice dialog asking whether to play with audio, video only (muted), Player Mode (hide all info + play with audio), or apply without playing. Also fixed YouTube's `Sign in to confirm you're not a bot` error by automatically detecting installed browser cookies (`--cookies-from-browser` or `FF_YT_BROWSER`/`FF_YT_COOKIES`), retrying with Android/iOS/TV embedded player clients, and falling back to Piped/Invidious API streams if YouTube blocks the IP.
- Clean YouTube logo names + `ff youtube <url>` (alias `ff yt <url>`): grabs the YouTube video (up to 480p mp4 via `yt-dlp`) straight into `~/.config/fastfetch/logos/` named cleanly after the YouTube video's title (like `Bad Apple!!.mp4`) instead of a messy URL or ID, so it looks nice in your Logo Gallery and `ff list-logos`. Automatically migrates older `yt_<id>_*` files on reuse, sets your OS name to the video's title (unless OS is hidden), sets your logo to the video, and even works if you pass a YouTube URL straight to `ff logo <url>`. Also added `ff logo remove <name>` (and `[d]` in the Custom Gallery and YouTube TUI) to delete custom logos or downloaded videos cleanly.
- Major TUI overhaul: full SGR mouse support across every TUI screen and gallery (left-click items/buttons/tabs, scroll wheel up/down, right-click to go back), highlighted selection bar, redesigned 2-column main menu with rich 2-line status header, `G) Arcade & 3D FX`, `I) Live Output Edit`, `Y) YouTube Search`, `N) Fetch / Neofetch` hub, new interactive Display & Formatting Settings TUI (`ff display tui`), clickable Quick Action bar (`[V] Preview`, `[S] QuickMod`, `[X] Shuffle`, `[E] Edit`, `[Z] Undo`), new Quick Module Text Editor TUI, live custom text shown next to modules in the Visual Module Editor, `[a]` Play w/ Audio and `[v]`/`[p]` Play Video right inside Live Preview and the Custom Gallery, and `[vid]`/`[gif]`/`[img]`/`[txt]` badges in the Custom Gallery. Also removed duplicate installer code and unused TUI helpers, fixed an `_alt_exit` bug in the `fetch`/`neofetch` TUIs, fixed `err` in `self_update`, and added `ff update --force` to reinstall the current version cleanly.
- Shorthand setters for every module: just like `ff logo`, you can now run `ff cpu "butt"`, `ff gpu "RTX 9090"`, `ff ram "64TB"`, `ff host "toaster"`, `ff kernel "6.9-nice"`, `ff separator "==="`, `ff colors circle`, etc. Supports aliases (`ram`/`mem`, `pkgs`, `term`, `termfont`, `title`/`header`, `colors`/`palette`, `ip`, `pubip`, `bat`, `res`, `load`, `procs`, `audio`, `bt`, `net`, `init`, `mobo`, `song`), unquoted multi-word text, `auto`/`reset` to restore real detection, `off`/`hide` to remove, and `on`/`show` to add. Also added `[e]` quick-text edit, `[c]` clear all (Logo-Only), and `[r]` reset right inside the TUI Visual Module Editor.
- 60fps video playback + unlimited video length + player controls: fixed videos cutting off and looping after 5-9 seconds (removed the old cutoffs and bumped cache keys). In Kitty, Ghostty, WezTerm, Konsole, and Warp, videos now stream straight over the Kitty Graphics Protocol via a Python 3 `/dev/shm` double-buffered RGB24 pipeline at up to 60fps (matching the source video's FPS, or pass `ff --fps N`), with monotonic wall-clock A/V sync and zero per-frame `kitten` forks. Non-Kitty terminals stream cleanly via `chafa` (up to 24fps) for videos of any length without filling up `/tmp`. During playback, press `Space` or `p` to pause/resume video and audio in sync, or pass `ff --once` (`--no-loop`) to play a video once and exit.
- Added `ff --audio` and `ff --volume <0-100>` (plus `ff video play --audio --once --volume 80`): plays the video's audio track in sync with the logo animation using whichever player you already have (`ffplay`, `mpv`, `cvlc`, `paplay`, `pw-play`, `aplay`, or `afplay` on macOS), pauses/resumes with `Space`/`p`, and stops cleanly on `q`/`Enter` or Ctrl+C.
- Added real `fetch` (`areofyl/fetch`) and `neofetch` config support: the installer adds transparent `~/.local/bin/fetch` and `~/.local/bin/neofetch` wrappers that pass plain `fetch` / `neofetch` (and flags) straight through to your real installed binaries, while unlocking full config editing and TUIs:
  - `fetch tui` & `fetch gallery` (Spinning 3D Logo Gallery): browse 500+ built-in distro logos or custom ASCII art, preview them **spinning live in 3D** right inside the gallery, and apply any logo straight to `~/.config/fetch/logo.txt` (images even auto-convert to 3D ASCII via `chafa`). Also edit `~/.config/fetch/config` (`speed`, `spin` axes, `size`, `depth`, `light`, `shading_mode`, `box`, `label_color`, `logo_outer`, `logo_inner`, fields, and `fetch cpu "butt"` -> `custom_CPU=butt`).
  - `neofetch tui` & `neofetch gallery`: browse and preview logos and edit `~/.config/neofetch/config.conf` directly (`ascii_distro`, `image_source`, `image_backend`, `separator`, `color_blocks`, `print_info()` module toggles, and quick-set overrides like `neofetch cpu "butt"` -> `prin "CPU" "butt"`, plus `neofetch cpu auto` to restore). Also includes `neofetch import` to pull your Neofetch config into Fastfetch, and automatic Fastfetch Neofetch-layout fallback if `neofetch` isn't installed. Also added a `pfetch` preset.
- Faster startup: added an mtime+size metadata cache (`.fast_meta`) so normal `ff` runs skip `jq` completely when the config hasn't changed, converted file-extension checks to zero-fork bash patterns, cut `stat` calls in half, and eliminated extra forks in `check_update_quiet` and `main()`.
- Drop any file into `~/.config/fastfetch/logos/` and use it just like a normal `.txt` or `.png`: `.txt`, `.png`, `.jpg`, `.webp`, `.gif`, `.apng`, `.avif`, `.heic`, `.jxl`, `.svg`, `.mp4`, `.webm`, `.mkv`, `.mov`, etc. all work by filename or without the extension (`ff logo myclip`, `ff video myclip`, `ff kitty mypic`), show up with `[txt]`/`[img]`/`[gif]`/`[vid]` tags in `ff list-logos` and the TUI Logo menu, preview cleanly in the Custom Gallery and Live Preview, and autocomplete in bash/zsh/fish.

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
