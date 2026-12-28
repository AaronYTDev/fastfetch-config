# Guide

The parts that need more explaining than `ff help all` gives them.

## Logos and video

Put files in `~/.config/fastfetch/logos/` and use them by name, with or without the extension:

```
ff logo ~/pic.webp       # copies it there for you
ff logo pic
ff logo fetch gh:torvalds
ff logo ascii ~/pic.png  # turns it into text, so it works in any terminal
```

Videos and GIFs play when you run `ff`. These options work on that run only:

```
ff --audio --volume 80   # Space or p pauses
ff --once                # don't loop
ff --fps 60
ff --static              # just one frame
```

For YouTube, `ff youtube search` opens a search, and `ff youtube <url>` skips it. The video is saved in your logos folder and the OS line becomes its title. If YouTube asks you to prove you're not a bot, ff tries the cookies from your browser. Set `FF_YT_BROWSER=firefox` to pick which one.

## Modules

Any module name works as a command:

```
ff gpu "RTX 9090"
ff gpu auto              # the real one
ff gpu off
ff module cmd Git "git config user.name"
ff module move cpu 1
```

## Animated logos

An animation is a folder of text files in `~/.config/fastfetch/anims/`, one per frame.

```
ff anim new demo         # the first frame is your current logo
ff anim add demo "(o_o)"
ff anim add demo --file frame.txt
ff anim play demo
ff anim set demo         # plays on every ff. 'ff anim off' stops it
ff anim render demo out.gif
```

Space pauses and `q` quits.

`ff record out.gif` does the same for your whole fetch. Choose the look with `--effect rainbow`, `scan`, `fire` or `none`.

## Rules

A rule is a condition and what to do when it's true:

```
ff rules add 'host:laptop*' 'preset:laptop'
ff rules add 'time:18:00-06:00' 'theme:nord'
ff rules add 'width:<80' 'logo:none'
ff rules test            # shows which ones match right now
ff rules on
```

| Conditions | |
|---|---|
| `host:` `user:` `term:` | `*` works in host and term |
| `width:` | `<80`, `>120` or an exact number |
| `time:` | `18:00-06:00`, going past midnight is fine |
| `day:` | `sat,sun` |
| `env:` | `VAR=value` |
| `always` | |

They can set a `profile:`, `preset:`, `theme:`, `logo:`, `anim:`, `fx:` or `osname:`. Rules run when you type `ff`, but only once an hour unless the window size, machine, user or terminal changed.

A rule doesn't undo itself when it stops matching. If you want Nord at night and Gruvbox during the day, add a rule for each.

## Shortcuts

```
ff alias set night 'color theme nord'
ff night
```

## Moving to another computer

`ff export setup.ffpack` puts your config, logos and animations in one file, and `ff import setup.ffpack` loads it. If you keep dotfiles in git, `ff dotfiles export` writes a normal folder instead.

## Effects and games

`ff studio` lists all of them.

- Effects: `grab`, `3d`, `chomp`, `laser`, `gravity`, `vortex`, `fireworks`, `pulse`, `matrix`, `glitch`, `wave`, `rainbow`, `fire`
- Games: `doom`, `snake`, `tetris`, `breakout`, `invaders`, `pong`, `2048`, `flappy`, `life`

`ff fx set 3d` runs one every time you type `ff`, and `ff fx off` stops that. `ff interact` lets you click on the output and edit it right there.

## fetch and neofetch

`fetch tui` changes the settings of [areofyl/fetch](https://github.com/areofyl/fetch), the one with spinning 3D logos. `neofetch tui` does the same for neofetch. Coming from neofetch? `ff neofetch import` turns your old config into a fastfetch one.

## Files

Everything is in `~/.config/fastfetch/` (or `$XDG_CONFIG_HOME/fastfetch/`):

| | |
|---|---|
| `config.jsonc` | the fastfetch config |
| `logos/` `anims/` | your logos and animations |
| `backups/` `profiles/` | saved configs |
| `rules.conf` `aliases.conf` | your rules and shortcuts |
| `.journal` | what `ff log` shows |
