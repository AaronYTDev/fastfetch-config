# Command names, for tab completion, "did you mean" and `ff alias`.
FF_COMMANDS="2048 accent alias anim arcade autostart backup bench breakout cache caps card chafa chomp clean clock color completions config-path copy create diag diff display doctor doom dotfiles edit export fetch fire fireworks flappy flex fx gallery game get gif glitch grab gravity help history image import info interact invaders kitty laser life lint list-logos log logo logo-only matrix menu module neofetch os osname osname-logo play player pong preset preview profile pulse rainbow random record redo reset restore rules sandbox search selftest set shuffle snake snap snapshot stats status studio style sync-theme sysmon tetris tui tui-theme undo uninstall update version video vortex watch wave workspace youtube yt 3d"

# Real names plus the spellings in main() that aren't worth completing.
_is_command() {
  case " $FF_COMMANDS animation animations aliases shortcut shortcuts journal changelog context contexts rec automate browse logos interactive benchmark diagnostics check 3dmaze beam blackhole brick bricks capabilities card-record celebrate clear-info configpath conway cyberpunk eat export-config flame fx-toggle hand holo import-config list logoonly ls monitor no-info noinfo pacman physics pingpong print-default-config prism raycaster ripple self-test shatter singularity smoke snatch spaceinvaders sparks spin term-caps tiles toggle-fx modules var variable recipe recipes effect effects games clip clipboard timeline profiles completion " in
    *" $1 "*) return 0 ;;
  esac
  return 1
}

# Closest command, shortcut or module to a typo, if there is one close enough.
_suggest_command() {
  local names=""
  [ -f "$ALIAS_FILE" ] && names=$(sed -n '/^#/d; s/=.*//p' "$ALIAS_FILE")
  printf '%s\n' $FF_COMMANDS $names cpu gpu memory disk kernel uptime host shell battery packages title colors \
    | awk -v want="$1" '
      function min(a, b) { return a < b ? a : b }
      # Edit distance where swapping two neighbouring letters counts as one.
      function dist(a, b,   i, j, m, n, d, cost) {
        m = length(a); n = length(b)
        for (i = 0; i <= m; i++) d[i, 0] = i
        for (j = 0; j <= n; j++) d[0, j] = j
        for (i = 1; i <= m; i++) for (j = 1; j <= n; j++) {
          cost = substr(a, i, 1) != substr(b, j, 1)
          d[i, j] = min(min(d[i-1, j] + 1, d[i, j-1] + 1), d[i-1, j-1] + cost)
          if (i > 1 && j > 1 && substr(a, i, 1) == substr(b, j-1, 1) && substr(a, i-1, 1) == substr(b, j, 1))
            d[i, j] = min(d[i, j], d[i-2, j-2] + 1)
        }
        return d[m, n]
      }
      BEGIN { want = tolower(want); best = length(want) < 5 ? 2 : 3 }
      { k = dist(want, $0); if (k < best) { best = k; hit = $0 } }
      END { print hit }'
}

# ff help          the commands most people want
# ff help all      everything
# ff help <word>   only the lines about <word>
show_help() {
  local topic="${1:-}" hits=""
  case "$topic" in
    "")  usage_short; return 0 ;;
    all) usage; return 0 ;;
  esac
  hits=$(usage | awk -v t="$topic" '
    BEGIN { t = tolower(t) }
    /^[^ ].*:$/ { section = $0; next }
    /^ / && index(tolower($0), t) {
      if (section != shown) { print (shown ? "\n" : "") section; shown = section }
      print
    }')
  if [ -z "$hits" ]; then
    err "Nothing in the help mentions '$topic'. 'ff help all' lists every command."
    return 1
  fi
  printf '%s\n' "$hits"
}

usage_short() {
  cat <<'EOF'
Usage: ff [command]

With no command, ff just runs fastfetch. Options are passed on to it.

  ff tui                    menu for everything below
  ff logo arch              built-in logo, or a path to an image, GIF or video
  ff gallery                browse the logos
  ff color theme nord       recolor the logo
  ff preset minimal         swap the list of modules
  ff cpu "potato"           fake any line (ff cpu auto brings the real one back)
  ff os "TempleOS"          change the OS line
  ff undo                   take back the last change
  ff backup                 save the config; ff restore <name> loads it
  ff doctor                 check that everything needed is installed
  ff update                 get the latest version

  ff help all               every command
  ff help <word>            only what mentions <word>, e.g. ff help logo
EOF
}

usage() {
  cat <<'EOF'
Usage: ff <command> [args]

Config:
  status                Current settings
  stats|info            System info plus current settings
  config-path           Where the config file is
  get <path>            Read a value, e.g. ff get logo.width
  set <path> <value>    Write a value, e.g. ff set logo.width 40
  edit                  Open the config in $EDITOR, and put it back if you break it
  search <word>         Find modules and colors
  reset [module]        Reset everything, or one module
  --dry-run <command>   Show what a command would change without changing it

Undo and backups:
  undo [N|list]         Take back the last change, or the last N (20 are kept)
  redo                  Put it back
  history               Browse old versions and restore one
  backup [name]         Save the config (also: backup list, backup remove <name>)
  restore <name>        Load a backup
  diff [backup]         Compare the config with a backup
  clean [days]          Delete backups older than this many days (default 30)
  log [list N|note|clear]  List of what changed and when

Logo:
  logo <name|file|url>  Set the logo ('auto', 'none' and 'random' work too)
  logo fit              Fit the logo to this terminal
  logo size <w>x<h>     Exact size in cells ('auto' resets; also logo width, logo height)
  logo padding [t] [r] [l]  Space around the logo
  logo position <p>     left, top or right
  logo preset <p>       compact, balanced, cinematic or banner
  logo ascii <image> [w] [blocks|braille|ascii]  Turn an image into text
  logo fetch <url|gh:user>  Download an image or a GitHub avatar
  logo remove <name>    Delete one of your logos
  logo install          Install the bundled ASCII logos again
  list-logos            List the logos
  gallery               Browse them
  random|shuffle        Random logo and theme

Images, video and sound:
  gif|video <file>      Use a GIF or video as the logo
  gif play              Play it now
  --audio --once --static --volume N --speed X --fps N  Options for a video logo
  youtube <url>         Download a video and use it as the logo
  youtube search [q]    Search YouTube
  kitty|chafa <on|off>  Choose how images are drawn

Colors:
  color <1-9> <color>   Recolor one part of the logo
  color theme <name>    Apply a theme ('list' shows all 18)
  color gradient <a> [b]  Blend between two colors, or use a preset ('list')
  color audit [--fix]   Find colors that are hard to read
  color list|names|search|reset  Look at the colors, or clear them
  sync-theme [src]      Take colors from the wallpaper, terminal or yt:<id>

Modules:
  <module> "<text>"     Replace a line, e.g. ff cpu "potato"
  <module> auto|off|on  Real value, hide, show
  os [name|random|auto|off]  Change the OS line
  osname-logo <n> [l]   Set the OS name and logo together
  module list|add|remove|move|toggle|show|set|reset  Edit the list
  module custom <label> <text>  Add a line with your own text
  module cmd <label> "<command>"  Add a line with the output of a command
  preset <name>         default, minimal, dev, laptop, compact-nerd, pfetch,
                        neofetch, hardware, server, full or logo-only
  logo-only             Hide every module

Display:
  style <name|list>     Theme, modules and frame in one go
  display separator <s>  What goes between key and value ('reset' for the default)
  display color <k> [t]  Color of the keys, and of the title
  display bars <on|blocks|line|pill|dots|width N|off>  Usage bars
  display frame <rounded|sharp|double|minimal|none>  Box around the info
  display icons <nerd|icon-only|ascii|none>  Icons next to the keys
  display keywidth <4-40|auto>  Line the values up in a column
  display compact|responsive <on|off>  Tighter spacing, or adapt to narrow windows
  tui-theme <name>      Color of the menus: cyan, lavender, emerald, amber, rose, mono

Your own stuff:
  anim <sub>            Animated ASCII logos (see ff anim help)
  record [out.gif]      Save your fetch as a GIF or MP4 (--fps, --seconds, --effect)
  rules <sub>           Switch setup by host, time, window size... (see ff rules help)
  alias set <name> <command>  Make a shortcut (also: alias list, alias remove)
  profile <save|load|list|clone|rename|diff|export|delete>  Named configs
  autostart <on|off>    Run ff when a shell opens

Sharing:
  snapshot <svg|ansi|md|txt> [out]  Save the output to a file
  copy [txt|md|ansi]    Copy the output
  export [file]         Save config, logos and animations as one .ffpack file
  import <file|url>     Load a .ffpack or .jsonc
  dotfiles export [dir]  Plain folder for git or stow

Other views:
  card                  Hardware summary
  clock [12h|24h]       Big clock
  watch [sec]           Run fastfetch again every few seconds
  tui|menu              Main menu
  create|workspace      Menus for animations and rules, and for profiles and export

Effects and games:
  fx [name|tui|set <name>|off]  Logo effects; 'set' runs one on every ff
  grab 3d chomp laser gravity vortex fireworks pulse
  matrix glitch wave rainbow fire  Run an effect directly
  game [name]           Games that run inside the logo
  doom snake tetris breakout invaders pong 2048 flappy life  Start one directly
  interact              Click on the output to edit it

Other fetch tools:
  fetch tui|gallery     Settings for areofyl/fetch
  neofetch tui|gallery  Settings for neofetch
  neofetch import       Turn a neofetch config into a fastfetch one

Upkeep:
  doctor [--fix]        Check what's installed, and repair the config
  lint [--fix]          Check the config for mistakes
  bench [runs|--modules]  Time fastfetch, or each module
  caps                  What this terminal can display
  cache [status|prune]  Disk use, and cleaning it up
  diag                  Details for bug reports
  selftest [--only x]   Test ff in a temporary folder
  completions install   Tab completion for bash, zsh or fish
  update [check|testing|--force]  Update
  uninstall [--purge]   Remove ff (--purge deletes your config too)
  version               Show the version
EOF
}
