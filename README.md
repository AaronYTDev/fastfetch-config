# fastfetch-config

A terminal tool that manages your [fastfetch](https://github.com/fastfetch-cli/fastfetch) config, so you don't have to hand-edit JSON for the 500th time. It installs an `ff` command you can run from anywhere.

Point it at a logo (built-in or your own image), set the OS name, mess with colors and modules, and it keeps backups so you can undo the damage. There's also a TUI if typing is too much work.

## What it can do

- Set the logo to a built-in ASCII art, a custom text file, an image (PNG, JPG, WebP, AVIF, HEIC, JXL, SVG, BMP, TIFF, ICO, etc.), an animated GIF/WebP/APNG, or a video of any length (MP4, WebM, MKV, MOV, AVI, etc.). Drop any of them straight into `~/.config/fastfetch/logos/` and pick them by name (extension optional), just like an ordinary `.txt` or `.png`.
- Render media with native Kitty graphics (`kitty-icat`, `kitty-direct`, `kitty`) automatically whenever you run `ff` in Kitty, Ghostty, WezTerm, Konsole, or Warp, or with `chafa` in any other terminal. Animated GIFs, animated WebPs, and videos of any length play right inside the Fastfetch logo area on plain `ff`, and `ff --audio` plays the video's audio along with it.
- Resize the logo only if your terminal is too small (keeping aspect ratio so it never stretches or squishes).
- Rename the OS field to whatever you want ("Windows 95", "TempleOS", your own name, or random).
- Add, remove, toggle from a 40+ module catalog picker, visually reorder, and tweak modules, or swap in a preset (`default`, `minimal`, `neofetch`, `hardware`, `server`, `full`).
- Recolor the logo by slot, with 175+ named colors (plus hex, ANSI codes, 24-bit swatches, and 12 themes like `nord`, `catppuccin`, `dracula`, `gruvbox`, `tokyonight`, `everforest`, `kanagawa`).
- Tweak display separators, key colors, compact mode, and save/load full named config profiles.
- Back up, diff, undo, edit, export, import, benchmark (`ff bench`), auto-repair (`ff doctor --fix`), and reset the config (even with JSONC comments).
- Browse fastfetch's built-in and custom logos in a cached gallery, flip through full-color previews with arrow keys, test themes live, and apply one.
- A fast, flicker-free alternate-screen TUI menu with arrow key navigation, live preview sandbox, interactive status hub, and number/letter hotkeys.

## Support (or lack of it)

Works best on Arch Linux and Arch-based distros (CachyOS, EndeavourOS, and friends), plus NixOS, Debian/Ubuntu, Fedora, openSUSE, Void, Alpine, Gentoo, and experimental macOS (Homebrew/MacPorts). On NixOS the installer now grabs missing deps (`fastfetch`, `jq`, `chafa`, `imagemagick`) automatically via `nix profile` or `nix-env`, and won't choke on read-only Home Manager shell rc files.

## Requirements

- bash
- fastfetch
- jq
- for image/GIF/video logos: chafa, ImageMagick, and ffmpeg (for mp4/webm/mkv videos)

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

The installer drops two things in `~/.local/bin`: `fastfetch-config` and a tiny `ff` wrapper. It writes a default config to `~/.config/fastfetch/config.jsonc`, puts some ASCII logos in `~/.config/fastfetch/logos`, and adds `~/.local/bin` to your PATH in your shell rc.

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
ff tui                   # open the menu (arrow keys or number/letter keys)
ff logo arch             # use a built-in logo
ff logo random           # roll a random built-in logo
ff logo ~/pic.webp       # use any image (png/jpg/webp/avif/heic/svg/...)
ff logo ~/anim.gif       # put an animated GIF in the logo area (just run `ff`)
ff video ~/clip.mp4      # put a video of any length in the logo area (mp4/webm/mkv/mov)
ff --audio               # run fastfetch and play audio along with your video logo
ff --static              # render a GIF/video logo as a single static frame
ff logo myclip           # pick any file in ~/.config/fastfetch/logos/ (extension optional)
ff kitty on              # enable native Kitty image rendering
ff logo fit              # re-fit the logo to this terminal
ff logo position top     # move logo to left, top, or right
ff osname "MyOS 1.0"     # change what the OS line says
ff color 1 cyan          # recolor a logo slot
ff color theme nord      # apply a logo color theme
ff display separator " -> " # customize key-value separator
ff module add memory     # add a module
ff preset minimal        # swap the module list for a preset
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
- `ff update`: get the latest stable. `ff update testing` switches to testing, and `ff update check` just looks without installing.

## Where things live

- Config: `~/.config/fastfetch/config.jsonc` (honors `$XDG_CONFIG_HOME`)
- Your logos: `~/.config/fastfetch/logos`
- Backups: `~/.config/fastfetch/backups`
- Profiles: `~/.config/fastfetch/profiles`
- Commands: `~/.local/bin/fastfetch-config` and `~/.local/bin/ff`

## Uninstall

```
rm -f ~/.local/bin/fastfetch-config ~/.local/bin/ff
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
