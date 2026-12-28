# fastfetch-config

Change your [fastfetch](https://github.com/fastfetch-cli/fastfetch) setup without hand-editing JSON for the 500th time.

It adds an `ff` command. On its own, `ff` just runs fastfetch. With a command after it, it changes your config:

```
ff logo arch             # or a path to an image, GIF or video
ff color theme nord
ff cpu "potato"          # lie about your hardware (ff cpu auto to stop lying)
ff os "TempleOS"
ff preset minimal
ff undo                  # regret it
```

`ff tui` opens a menu if typing is too much work.

## Install

```
curl -fsSL https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/install-ff.sh | bash -s -- -nodelete
```

Then open a new shell.

`-nodelete` keeps the fastfetch config you already have. Without it you get ours, and your old one is saved in `~/.config/fastfetch/backups/`.

You need bash 4 or newer and [fastfetch](https://github.com/fastfetch-cli/fastfetch#installation). The installer gets `jq`, `chafa`, ImageMagick and ffmpeg with your package manager if they're missing. `python3` is needed for the effects, games and smooth video, and `yt-dlp` helps with YouTube.

It also puts `fetch` and `neofetch` commands in `~/.local/bin`. If you have the real ones, those still run. Ours only add things like `neofetch tui`.

<details>
<summary>NixOS</summary>

Missing packages are installed with `nix profile` or `nix-env`. If you'd rather put them in your own config, add `-nix-declarative` and it prints what to paste:

```
curl -fsSL https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/install-ff.sh | bash -s -- -nodelete -nix-declarative
```
</details>

### Where it works

We use Arch and CachyOS, so that's where it works best. NixOS, Debian, Ubuntu, Fedora, openSUSE, Void, Alpine and Gentoo should be fine. macOS is experimental, and the bash it comes with is too old, so `brew install bash` first.

## What it does

- **Logos**: built-in ones, your own ASCII, images, GIFs and videos. Kitty, Ghostty, WezTerm, Konsole and Warp draw them properly, everything else uses `chafa`.
- **YouTube**: `ff youtube search` finds a video and makes it your logo. Yes, with sound (`ff --audio`).
- **Colors**: 18 themes, gradients, 175+ color names, or colors from your wallpaper.
- **Modules**: add, remove, reorder and rename lines, or show the output of your own commands.
- **Undo**: the last 20 changes, plus backups and named profiles.
- **Animated logos**: draw your own in ASCII, and save them as GIFs.
- **Rules**: a different setup on your laptop, at night, or in a small window.
- **Games**: Doom, Snake, Tetris and six more, inside the logo. We don't know why either.

The longer version is in [docs/guide.md](docs/guide.md). For every command, run `ff help all`, or `ff help <word>` to search.

## If something breaks

```
ff doctor --fix     # checks what's installed, repairs a broken config
ff undo             # takes back the last change
ff diag             # paste this in your issue
```

Not sure what a command will do? Put `--dry-run` in front: `ff --dry-run preset minimal`.

## Update and uninstall

```
ff update
ff uninstall            # add --purge to delete ~/.config/fastfetch too
```

`ff update testing` gets you the testing build. `ff update` brings you back.

## Working on it

`install-ff.sh` is generated. The real code is in `src/`:

```
src/ff.sh          start here, it lists all the parts
src/lib/           one file per feature
src/py/            the Python bits (video, effects, games)
src/install.sh     the installer itself
```

Change something, then:

```
./build.sh         # puts install-ff.sh together
tests/run.sh       # the same checks GitHub runs
```

Commit `install-ff.sh` along with your change, because that's the file people download.

## Notes

We are kids. We are just kids coding this for fun. Don't expect things to work 100%, and don't expect a schedule for releases.

Made by aaronYTDev & Madrinth. Without one of us we wouldn't have a stable release today.

There's a wiki [here](https://ff-iwiki.netlify.app). Licensed under [GPL-3.0](LICENSE).
