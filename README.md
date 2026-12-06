# fastfetch-config

A terminal tool that manages your [fastfetch](https://github.com/fastfetch-cli/fastfetch) config, so you don't have to hand-edit JSON for the 500th time. It installs an `ff` command you can run from anywhere.

Point it at a logo (built-in or your own image), set the OS name, mess with colors and modules, and it keeps backups so you can undo the damage. There's also a TUI if typing is too much work.

## What it can do

- Set the logo to a built-in ASCII art, a custom text file, an image (PNG, JPG, WebP, AVIF, HEIC, JXL, SVG, BMP, TIFF, ICO, etc.), an animated GIF/WebP/APNG, or a video of any length (MP4, WebM, MKV, MOV, AVI, etc.). Drop any of them straight into `~/.config/fastfetch/logos/` and pick them by name (extension optional), just like an ordinary `.txt` or `.png`.
- Render media with native Kitty graphics automatically whenever you run `ff` in Kitty, Ghostty, WezTerm, Konsole, or Warp, or with `chafa` in any other terminal. Videos play right inside the Fastfetch logo area at up to 60fps in Kitty-compatible terminals (use `ff --fps <N>` to pick a target FPS), and `ff --audio` plays the video's audio in sync.
- Search and browse YouTube videos interactively with `ff youtube search [query]` (or grab a URL directly with `ff youtube <url>` / `ff logo <url>`): click a video in the TUI, choose whether you want audio or not, and it downloads the video into `~/.config/fastfetch/logos/` named cleanly after the YouTube video's title, sets your OS name to the title, and sets your logo to the video.
- Quick-edit any module with a single command: `ff cpu "butt"`, `ff gpu "RTX 9090"`, `ff ram "64TB"`, `ff host "toaster"`, plus `auto`, `off`, and `on` (e.g. `ff cpu auto` restores real detection).
- Built-in `fetch` (`areofyl/fetch` 3D spinning logos) and `neofetch` config support: run `fetch tui` or `fetch gallery` to preview logos spinning live in 3D and edit `~/.config/fetch/config` & `~/.config/fetch/logo.txt`, and run `neofetch tui` or `neofetch gallery` (or `neofetch cpu "butt"`) to edit `~/.config/neofetch/config.conf` directly (plain `fetch` and `neofetch` still run your real installed binaries transparently).
- Resize the logo only if your terminal is too small (keeping aspect ratio so it never stretches or squishes).
- Rename the OS field to whatever you want ("Windows 95", "TempleOS", your own name, or random).
- Add, remove, toggle from a 40+ module catalog picker, visually reorder, and tweak modules, or swap in a preset (`default`, `minimal`, `pfetch`, `neofetch`, `hardware`, `server`, `full`).
- Recolor the logo by slot, with 175+ named colors (plus hex, ANSI codes, 24-bit swatches, and 12 themes like `nord`, `catppuccin`, `dracula`, `gruvbox`, `tokyonight`, `everforest`, `kanagawa`).
- Tweak display separators, key colors, compact mode, and save/load full named config profiles.
- Back up, diff, undo, edit, export, import, benchmark (`ff bench`), auto-repair (`ff doctor --fix`), and reset the config (even with JSONC comments).
- Browse fastfetch's built-in and custom logos in a cached gallery, flip through full-color previews with mouse clicks, scroll wheel, or arrow keys, test themes live, and apply one.
- A fast, flicker-free alternate-screen TUI with full mouse click & scroll wheel support, arrow key navigation, Quick Module Editor, YouTube Search, Fetch/Neofetch hub, live preview sandbox (with live video/audio playback), interactive status hub, and number/letter hotkeys.

## Support (or lack of it)

Works best on Arch Linux and Arch-based distros (CachyOS, EndeavourOS, and friends), plus NixOS, Debian/Ubuntu, Fedora, openSUSE, Void, Alpine, Gentoo, and experimental macOS (Homebrew/MacPorts). On NixOS the installer now grabs missing deps (`fastfetch`, `jq`, `chafa`, `imagemagick`) automatically via `nix profile` or `nix-env`, and won't choke on read-only Home Manager shell rc files.

## Requirements

- bash
- fastfetch
- jq
- for image/GIF/video logos: chafa, ImageMagick, ffmpeg (videos), and python3 (60fps Kitty video streaming)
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
