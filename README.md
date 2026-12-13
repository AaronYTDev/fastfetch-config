# fastfetch-config

A terminal tool that manages your [fastfetch](https://github.com/fastfetch-cli/fastfetch) config, so you don't have to hand-edit JSON for the 500th time. It installs an `ff` command you can run from anywhere.

Point it at a logo (built-in or your own image), set the OS name, mess with colors and modules, and it keeps backups so you can undo the damage. There's also a TUI if typing is too much work.

## What it can do

- Set the logo to a built-in ASCII art, a custom text file, an image (PNG, JPG, WebP, AVIF, HEIC, JXL, SVG, BMP, TIFF, ICO, etc.), an animated GIF/WebP/APNG, or a video of any length (MP4, WebM, MKV, MOV, AVI, etc.). Drop any of them straight into `~/.config/fastfetch/logos/` and pick them by name (extension optional), just like an ordinary `.txt` or `.png`.
- Render media with native Kitty graphics automatically whenever you run `ff` in Kitty, Ghostty, WezTerm, Konsole, or Warp, or with `chafa` in any other terminal. Videos play right inside the Fastfetch logo area at up to 60fps in Kitty-compatible terminals (use `ff --fps <N>` to pick a target FPS), and `ff --audio` plays the video's audio in sync.
- Run 12 interactive 60fps logo effects that physically interact with your Fastfetch output (`ff fx <name>`, `ff studio`, or press `G` in `ff tui`):
  - **Hand Grabber** (`ff grab` / `ff fx hand`): an animated articulated hand reaches out of your logo, grabs any line of your Fastfetch output that you click or pick with arrow keys, shakes it, yanks it straight into the logo, or throws it across the terminal.
  - **Interactive 3D Extruded Logo** (`ff 3d` / `ff fx 3d`): turns your current Fastfetch logo into a real-time 3D extruded mesh next to your system info that you can rotate with mouse drag or arrow keys/WASD, zoom (`+`/`-`), adjust 3D depth (`[`/`]`), and shade with Neon, Gold, Matrix, or Classic shaders.
  - **2D Gravity & Debris Stacking** (`ff gravity`), **Black Hole Singularity Vortex** (`ff vortex`), **24-bit Logo Fireworks** (`ff fireworks`), **Pac-Man Chomper** (`ff chomp`), **Plasma Laser Cannon** (`ff laser`), **Matrix Digital Rain** (`ff matrix`), **Cyberpunk Glitch** (`ff glitch`), **3D Sine Wave** (`ff wave`), **60fps RGB Neon Wave** (`ff rainbow`), and **Thermal Plasma Fire** (`ff fire`), plus persistent startup effects (`ff fx set <name|off>`).
- Play 9 working 60fps 24-bit arcade games **right inside the Fastfetch logo area** while your real system info sits alongside it (`ff game <name>`, `ff arcade`, or direct commands like `ff doom`, `ff snake`, `ff tetris`):
  - **DOOM 3D Raycaster** (`ff doom` / `ff game doom`): 60fps half-block (`▀`) 24-bit 3D raycaster inside the logo box with textured brick/hazard/tech walls, floor/ceiling depth shading, patrolling Cyber-Demons, first-person shotgun with walk-bob & muzzle flash, and toggleable radar mini-map (`[m]`).
  - **Logo Snake** (`ff snake`), **Logo Brick-Breaker** (`ff breakout` with falling power-up capsules & particle trails), **Bevel Tetris** (`ff tetris` with Next, Hold `[c]` & Combo HUD), **Space Invaders** (`ff invaders`), **Neon Arcade Pong** (`ff pong`), **2048 Tile Puzzle** (`ff 2048`), **Flappy Arcade** (`ff flappy`), and **Conway's Game of Life** (`ff life` with 24-bit cell age spectrum).
- **Unified Interactive Canvas & Multi-FX Stage** (`ff interact` / `ff sandbox`): click any line of your live Fastfetch output (or use `↑`/`↓`) to edit that module's text in-place (`Enter`), reorder modules live (`[`/`]`), delete/undo (`x`/`z`), toggle live full-canvas shaders (`s`: rainbow, matrix, glitch, fire, wave), summon any FX (`g` HandGrab, `3` 3D spin, `l` Laser, `c` Chomper, `p` Gravity, `v` Vortex, `w`/`f` Fireworks), cycle smoothly between all 12 FX (`Tab`), or jump straight into any of the 9 playable games (`1`-`9`, `0`).
- Search and browse YouTube videos interactively with `ff youtube search [query]` (or grab a URL directly with `ff youtube <url>` / `ff logo <url>`): click a video in the TUI, choose whether you want audio or not, and it downloads the video into `~/.config/fastfetch/logos/` named cleanly after the YouTube video's title, sets your OS name to the title, and sets your logo to the video. Also bypasses YouTube's "Sign in to confirm you're not a bot" blocks automatically via browser cookie detection (`--cookies-from-browser` or `FF_YT_BROWSER`), mobile client extraction, and an automatic Piped/Invidious fallback.
- Build your own **animated ASCII logo** with `ff anim`: `ff anim new demo` starts from the logo you already use, `ff anim add demo "<frame>"` (or `--file`, or `-` for stdin) appends frames, and `ff anim list|show|play|set|off|remove` manages them. `ff anim set <name>` makes a plain `ff` play the animation next to your live system info, at the frame rate you set (`--fps`), with `Space` to pause and `q` to quit. Frames are plain text files in `~/.config/fastfetch/anims/<name>/`, so they are easy to back up, edit by hand, or put in git.
- Save your setup as a picture with **`ff record`**: `ff record out.gif` renders your current fetch (logo plus info, using the colours of your active theme) into an animated GIF, or an MP4/WebM if you give that extension. Use `--fps`, `--seconds`/`--frames` and `--effect rainbow|scan|fire|none` to choose the animation. Needs ImageMagick and ffmpeg.
- Automate your setup with **`ff rules`**: switch a profile, theme, logo, animation or FX by machine, user, terminal, window width, time of day or weekday. `ff rules add 'host:laptop*' 'preset:laptop'`, `ff rules add 'time:18:00-06:00' 'theme:nord'`, then `ff rules on` so plain `ff` applies them when the context changes. `ff rules list|test|apply|remove` for the rest.
- See what changed with **`ff log`**: every config write adds one line to a small journal (time, action, source). `ff log list [N]`, `ff log note "..."`, `ff log clear`.
- Make your own commands with **`ff alias`**: `ff alias set night 'color theme nord'`, then just `ff night`. Manage them with `ff alias list` and `ff alias remove`.
- Share an animation with `ff anim render <name> [out.gif]` (or press `[g]` in the Create hub).
- One TUI hub for all of it: **Create & Automate** (`ff create`, or `M` / item `10` in `ff tui`), with two tabs that have room to breathe: Animations & Cards, and Automate (rules, journal, shortcuts).
- Check the whole tool without a terminal with **`ff selftest`**: about 40 checks in a throwaway HOME (commands, config writes, animations, rules, journal, aliases, `.ffpack` round-trip, dotfiles export) and a non-zero exit code if anything fails. Use `--only <word>`, `-v`, `--media` and `--keep`.
- Quick-edit any module with a single command: `ff cpu "butt"`, `ff gpu "RTX 9090"`, `ff ram "64TB"`, `ff host "toaster"`, plus `auto`, `off`, and `on` (e.g. `ff cpu auto` restores real detection).
- Built-in `fetch` (`areofyl/fetch` 3D spinning logos) and `neofetch` config support: run `fetch tui` or `fetch gallery` to preview logos spinning live in 3D and edit `~/.config/fetch/config` & `~/.config/fetch/logo.txt`, and run `neofetch tui` or `neofetch gallery` (or `neofetch cpu "butt"`) to edit `~/.config/neofetch/config.conf` directly (plain `fetch` and `neofetch` still run your real installed binaries transparently).
- Resize the logo only if your terminal is too small (keeping aspect ratio so it never stretches or squishes).
- Rename the OS field to whatever you want ("Windows 95", "TempleOS", your own name, or random).
- Add, remove, toggle from a 40+ module catalog picker, visually reorder, and tweak modules, or swap in a preset (`default`, `minimal`, `pfetch`, `neofetch`, `hardware`, `server`, `full`, `logo-only`).
- Recolor the logo by slot, with 175+ named colors (plus hex, ANSI codes, 24-bit swatches, and 12 themes like `nord`, `catppuccin`, `dracula`, `gruvbox`, `tokyonight`, `everforest`, `kanagawa`).
- Tweak display separators, key colors, compact mode, and save/load full named config profiles.
- Back up, diff, undo, edit, export, import, benchmark (`ff bench`), auto-repair (`ff doctor --fix`), and reset the config (even with JSONC comments).
- Browse fastfetch's built-in and custom logos in a cached gallery, flip through full-color previews with mouse clicks, scroll wheel, or arrow keys, test themes live, and apply one.
- A fast, flicker-free alternate-screen TUI with full mouse click & scroll wheel support, arrow key navigation, and 5 unified multi-feature studios: the 3-tab **Module, Catalog & Layout Studio** (active order + inline editing + 40+ module catalog + presets/profiles + display settings), **Logo, Media & Renderer Hub** (gallery + Kitty/Chafa renderer cycling + fit/padding + YouTube/GIF/video), **Color & Theme Studio** (12 swatch palettes + slot overrides + key color + 175+ color search), **System, Backups & Recovery Hub** (status/doctor/bench + backups/diff + reset/undo), and tabbed **Arcade & Interactive FX Studio** + **Interactive Canvas**.

## Support (or lack of it)

Works best on Arch Linux and Arch-based distros (CachyOS, EndeavourOS, and friends), plus NixOS, Debian/Ubuntu, Fedora, openSUSE, Void, Alpine, Gentoo, and experimental macOS (Homebrew/MacPorts). On NixOS the installer now grabs missing deps (`fastfetch`, `jq`, `chafa`, `imagemagick`) automatically via `nix profile` or `nix-env`, and won't choke on read-only Home Manager shell rc files.

## Requirements

- bash
- fastfetch
- jq
- python3 (for interactive 3D/hand/physics FX, arcade games inside the logo, and 60fps Kitty video streaming)
- for image/GIF/video logos: chafa, ImageMagick, and ffmpeg (videos)
- optional: `yt-dlp` for `ff youtube <url>`

The installer tries to grab whatever's missing with your package manager (including Nix on NixOS). If it can't tell what distro you're on, it tells you what to install by hand.

## Install

Stable:
```
curl -fsSL https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/install-ff.sh | bash
```

Testing (newest code, might be broken):
```
curl -fsSL https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/install-ff-testing.sh | bash
```

The installer drops `fastfetch-config`, `ff`, `fetch`, and `neofetch` into `~/.local/bin`. It writes a default config to `~/.config/fastfetch/config.jsonc`, puts some ASCII logos in `~/.config/fastfetch/logos`, and adds `~/.local/bin` to your PATH in your shell rc.

One note: if you already have a config, the installer backs it up to `~/.config/fastfetch/backups/` before writing the default. To keep your current config untouched, pass `-nodelete`:
```
curl -fsSL https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/install-ff.sh | bash -s -- -nodelete
```

On NixOS, if you'd rather keep packages declarative in `configuration.nix` or `home.nix` instead of using `nix profile` / `nix-env`, pass `-nix-declarative` to skip imperative installs and print the exact Nix snippet:
```
curl -fsSL https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/install-ff.sh | bash -s -- -nix-declarative
```

Open a new shell (or `source ~/.bashrc`) and you're good.

## Usage

Run `ff` on its own and you just get fastfetch. Any arguments you hand it go straight to fastfetch, so `ff --logo none` does what you'd expect.

```
ff tui                   # open the menu (mouse click/scroll, arrow keys, or hotkeys)
ff studio                # open the tabbed Interactive FX & Arcade Studio TUI (or `ff arcade`)
ff grab                  # Hand Grabber FX: reaches out of the logo to grab/yank/throw output text!
ff 3d                    # Interactive 3D Extruded Logo (drag with mouse or arrow keys/WASD to spin)
ff gravity               # 2D sand/debris physics with text-on-text collision stacking & magnet rewind
ff vortex                # Black hole gravitational lensing pulling logo & specs into neon orbit
ff fireworks             # 24-bit particle fireworks launching from your logo
ff laser                 # Logo fires a plasma laser beam that vaporizes output lines
ff chomp                 # Pac-Man chomps through your Fastfetch hardware specs
ff matrix                # Matrix digital rain (press [m] to cycle rainbow/glitch/fire/wave shaders)
ff fx set 3d             # run an interactive effect automatically every time you type `ff` (`off` to clear)
ff doom                  # 60fps 24-bit 3D DOOM raycaster inside the logo (shotgun, demons, radar map!)
ff snake                 # 24-bit Arcade Snake inside the logo (`[u]` slithers out to eat your specs!)
ff breakout              # Logo Brick-Breaker with particle bursts & falling power-up capsules
ff tetris                # 24-bit Bevel Tetris inside the logo with Next, Hold `[c]` & Combo HUD
ff invaders              # Space Invaders inside the logo defending your system specs
ff pong                  # Neon Arcade Pong inside the logo against Fastfetch AI
ff 2048                  # 24-bit 2048 tile-merging puzzle right inside the logo column
ff flappy                # Flappy Arcade inside the logo box
ff life                  # Conway's Game of Life seeded by your logo & specs (24-bit age spectrum)
ff interact              # Unified Interactive Canvas: edit, reorder, shaders [s], FX [Tab], games [1-9,0]
ff logo arch             # use a built-in logo
ff logo random           # roll a random built-in logo
ff logo ~/pic.webp       # use any image (png/jpg/webp/avif/heic/svg/...)
ff logo ~/anim.gif       # put an animated GIF in the logo area (just run `ff`)
ff video ~/clip.mp4      # put a video of any length in the logo area (up to 60fps in Kitty)
ff youtube search [q]    # interactive YouTube Search TUI (click a video & pick audio/muted)
ff youtube <url>         # download a YouTube video (saved by title) & set OS name to its title
ff --audio               # run fastfetch and play audio along with your video logo (Space/p pauses)
ff --once                # play video logo once and exit without looping
ff --volume 80           # set audio playback volume (0-100)
ff --fps 60              # pick a target video FPS (up to 60 in Kitty)
ff --static              # render a GIF/video logo as a single static frame
ff logo myclip           # pick any file in ~/.config/fastfetch/logos/ (extension optional)
ff logo remove myclip    # delete a custom logo or saved YouTube video from logos/
ff cpu "butt"            # quick-set any module output (gpu, ram, host, kernel, shell, ...)
ff separator "==="       # customize the underline divider character/string
ff colors circle         # change color palette blocks to circles (diamond, triangle, star, block)
ff cpu auto              # restore real detection for a module (or `off` / `on`)
ff os off                # remove OS / OS name line (`ff os on` or `ff os auto` to restore)
ff title off             # remove user@hostname header & underline
ff terminalfont off      # remove Terminal Font line (or `ff terminal font off`)
ff colors off            # remove color palette blocks (or `ff color off`)
ff logo-only             # hide ALL info modules (pure logo or subpar YouTube player!)
fetch tui                # edit ~/.config/fetch/config (areofyl/fetch 3D spinning logos)
fetch gallery            # browse 500+ logos, live-preview them spinning in 3D & apply!
fetch speed 2.0          # tweak 3D spin speed, axis, size, depth, colors, or custom fields
neofetch tui             # edit ~/.config/neofetch/config.conf directly
neofetch gallery         # browse/preview logos & set ascii_distro in config.conf
neofetch cpu "butt"      # quick-edit print_info() in ~/.config/neofetch/config.conf
ff neofetch import       # import ~/.config/neofetch/config.conf into Fastfetch (ff)
ff kitty on              # enable native Kitty image rendering
ff logo fit              # re-fit the logo to this terminal
ff logo position top     # move logo to left, top, or right
ff osname "MyOS 1.0"     # change what the OS line says
ff color 1 cyan          # recolor a logo slot
ff color theme nord      # apply a logo color theme
ff display tui           # open interactive Display & Formatting Settings TUI
ff display separator " -> " # customize key-value separator
ff module add memory     # add a module
ff preset minimal        # swap the module list for a preset (or `ff preset logo-only`)
ff profile save work     # save/load named full config profiles
ff undo                  # undo (or redo) your last config change
ff backup                # save the current config
ff restore <name>        # go back to a backup
ff gallery               # browse built-in & custom logos (arrow keys + search)
```

`ff help` prints the whole list. A few handy ones:

- `ff status` / `ff stats`: what's going on right now.
- `ff doctor [--fix]`: check for missing pieces or auto-repair config/dirs.
- `ff diff [backup]`: see what changed since a backup.
- `ff edit`: edit `config.jsonc` in `$EDITOR` with automatic JSON validation.
- `ff random`: roll a random built-in logo + color theme combo and preview it.
- `ff bench [runs]`: measure how fast fastfetch runs with your current config.
- `ff completions <bash|zsh|fish|install>`: print or auto-install shell completions.
- `ff update`: get the latest stable. `ff update --force` reinstalls the current version, `ff update testing` switches to testing, and `ff update check` just looks without installing.

## Where things live

- Config: `~/.config/fastfetch/config.jsonc` (honors `$XDG_CONFIG_HOME`)
- Your logos: `~/.config/fastfetch/logos`
- Your animations: `~/.config/fastfetch/anims` (one folder of `frame_*.txt` files per animation)
- Context rules: `~/.config/fastfetch/rules.conf`
- Your shortcuts: `~/.config/fastfetch/aliases.conf`
- Change journal: `~/.config/fastfetch/.journal`
- Backups: `~/.config/fastfetch/backups`
- Profiles: `~/.config/fastfetch/profiles`
- Commands: `~/.local/bin/fastfetch-config`, `~/.local/bin/ff`, `~/.local/bin/fetch`, and `~/.local/bin/neofetch`

## Uninstall

```
rm -f ~/.local/bin/fastfetch-config ~/.local/bin/ff ~/.local/bin/fetch ~/.local/bin/neofetch
rm -rf ~/.config/fastfetch
```

Then delete the `# Added by fastfetch-config installer` line (and the PATH export under it) from your shell rc.

## Notes

We are kids. We are just kids coding this for fun. Don't expect things to work 100%, and don't expect a schedule for releases.

## Credits

This tool was made by 2 people. aaronYTDev & Madrinth. Without one of us we wouldn't have a stable release today.

## License

GPL-3.0. See [LICENSE](LICENSE).

## Everything else

Wiki [here](https://ff-iwiki.netlify.app)
