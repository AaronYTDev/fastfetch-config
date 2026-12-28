# ── Usage ────────────────────────────────────────────────────
usage() {
  cat <<EOF
Usage: fastfetch-config <command> [args]

Configuration, History & Direct Edit:
  status                Show current settings and config overview
  stats|info            Show quick system info and config summary
  config-path           Show config file path
  get <dot.path>        Read any dot-path from config.jsonc (e.g. ff get logo.width)
  set <dot.path> <val>  Set any dot-path in config.jsonc (auto-typed JSON + undo safe)
  undo [list|N]         Multi-step undo history (up to 20 steps; 'undo list' shows timeline)
  redo                  Redo a previously undone config change
  history [list]        Interactive Undo Time-Machine browser (preview, diff & restore)
  edit                  Open config in \$EDITOR with post-edit validation & auto-revert
  preview               Run fastfetch immediately with current config
  reset [name]          Reset config or individual module to default
  search <term>         Search modules and colors for a term
  diff [backup]         Diff current config against a backup

Instant Views, Diagnostics & Maintenance:
  card|flex             Instant truecolor hardware spec card (CPU/RAM/Disk/Battery/Top Procs)
  anim <sub>            Animated ASCII logo studio (list/new/add/import/show/play/set/off)
  record [out]          Save your fetch as an animated GIF or MP4 card
  rules <sub>           Switch profile/theme/logo by host, terminal size, time or day
  log [list|note|clear] Change journal: what changed, when, and from where
  alias <sub>           Personal shortcuts, e.g. ff alias set night 'color theme nord'
  selftest [--only x]   Non-interactive smoke test in a throwaway HOME
  record [out.gif]      Save your fetch as an animated GIF or MP4 card (--fps/--seconds/--effect)
  anim <sub>            Animated ASCII logo studio (list/new/add/import/show/play/set/off/remove)
  clock [12h|24h]       Centered big-font digital clock + system mini-strip (--once supported)
  copy [txt|md|ansi]    Copy fastfetch output straight to clipboard (native + OSC 52 SSH)
  watch [sec]           Zero-flicker auto-refreshing terminal monitor (alias: --watch)
  lint [--fix]          Config health score (0-100): syntax, paths, caps, dupes (--fix repairs)
  bench [runs|--modules] Benchmark startup time or profile per-module ms latency (--modules)
  caps                  Print detected Terminal Capability & Auto-Fallback Matrix
  cache [status|prune]  Inspect disk usage or safely prune stale caches & old backups
  doctor [--fix]        Check environment & binaries (pass --fix to auto-repair)
  diag                  Show full diagnostics report
  autostart <status|on|off>  Configure guarded interactive-shell startup hook

Share, Export & Profiles:
  snapshot <svg|ansi|md|txt> [out]  Render a truecolor SVG terminal card, ANSI, Markdown, or text
  export [file.ffpack]  Export portable .ffpack bundle (config+logos+FX+YT) or raw .jsonc
  import <file|url>     Import validated .ffpack bundle (auto-backup & cap fallback) or .jsonc
  dotfiles export [dir] Export clean, git/stow-ready config + lightweight logos folder
  profile <list|save|load|clone|rename|diff|export|delete> [args]  Manage named profiles
  workspace             Open Workspace, Profiles & Export TUI Hub

Logo, Gradients & Colors:
  logo [name|fit|random|auto|none]  Show/set logo, "fit", "random", "auto", or "none"
  logo ascii <img|path> [w] [blocks|braille|ascii]  Convert image to portable terminal art
  logo fetch <url|gh:user> [--ascii]  Download GitHub avatar or image URL into logos/
  logo preset <compact|balanced|cinematic|banner>  Apply proportioned logo size & padding
  logo install          Install bundled ASCII art logos
  logo remove <name>    Delete a custom logo or saved YouTube video from logos/
  logo preview          Show logo details
  logo size <w>x<h>     Set exact image size in cells (e.g. 40x16; "size auto" resets)
  logo width|height <n> Set one dimension (aspect ratio kept); "auto" resets
  logo padding [t] [r] [l]  Set logo padding (or single right padding / "reset")
  logo position <p>     Set logo position: left, top, or right
  color <slot> <c>      Set logo color slot (1-9), e.g. ff color 1 blue
  color theme <name|list|random>  Apply one of 18 themes (also syncs 3D FX accents)
  color gradient <preset|c1> [c2] Apply 6-stop truecolor RGB gradient (cyber, aurora, ember, ...)
  color audit [--fix] [--light|--dark]  WCAG 2.1 contrast ratio audit & auto-harmonizer
  sync-theme [src]      Extract contrast-checked palette from wallpaper, terminal, or yt:<id>
  color list|names|search|reset   Inspect, search with swatches, or reset logo colors
  random|shuffle        Roll a random logo + color theme combo and preview it
  list-logos            List available built-in and custom logos
  gif|video <file|play> Set or play a GIF/WebP/video logo (up to 60fps in Kitty)
  ff --audio|--once|--volume N|--speed X|--fps N|--static  Video playback flags
  youtube|yt search [q] Interactive YouTube Search TUI (Instant Video, Audio & Loop)
  youtube|yt <url>      Download YouTube video as logo & set OS name
  kitty|chafa|image     Configure native Kitty or chafa image rendering

Style Recipes, Display & Quick Module Setters:
  style|recipe <name|list>  One-command cohesive styles (minimal-mac, cyberpunk, nordic, ...)
  tui-theme <name|cycle> Switch TUI accent palette (cyan, lavender, emerald, amber, rose, mono)
  <module> "<text>"     Quick-set any module output! e.g. ff cpu "Core X", ff gpu "RTX"
  <module> auto|off|on  Reset a module to real detection, hide/remove it, or enable it
  logo-only|player      Remove all info modules so only your logo or video shows
  display [tui|show]    Open Display & Recipes TUI or show current settings
  display bars <on|blocks|line|pill|dots|width N|off>  Configure usage percentage bars
  display frame <rounded|sharp|double|minimal|none>    Apply clean box borders around info
  display keywidth <4-40|auto>    Align module keys to a fixed column width
  display icons <nerd|icon-only|ascii|none>  Switch Nerd Font / ASCII / plain key style
  display separator <s> Set key-value separator string (e.g. " -> " or "reset")
  display color <k> [t] Set key color (and optional separate title color, or "reset")
  display compact <on|off>     Toggle compact spacing
  display responsive <on|off>  Auto-adapt logo position/visibility on narrow terminals
  os|osname [name|random|auto|off|on] Show/set OS name, roll random, reset auto, or hide
  osname-logo <n> [l]   Set OS name and logo (one arg sets both)

Modules & Presets:
  module list|add|remove|clear|toggle|move|set|eset|show|reset
  module custom <label> <text>    Add a static custom label/note module
  module cmd <label> "<command>"  Add a dynamic shell command module
  preset <name>         default, minimal, dev, laptop, compact-nerd, pfetch, neofetch,
                        hardware, server, full, logo-only

FX, Arcade, Fetch 3D & Neofetch:
  fx|effect [tui|name|toggle|set|off]  3D shaders, physics FX & startup FX toggle
  game|play|arcade [n]  Playable logo arcade games (doom, snake, tetris, breakout, ...)
  interact|sandbox      Unified Interactive Canvas & Multi-FX Stage
  fetch tui|gallery     Fetch 3D Config TUI & Spinning 3D Logo Gallery
  neofetch tui|gallery|import  Neofetch Config TUI, Gallery & Fastfetch Importer

Other:
  backup [name|list|remove <n>]  Create, list, or remove config backups (alias: --backup)
  clean [days]          Remove backups older than N days (default: 30)
  restore <name|list>   Restore a backup or list backups (alias: --restore)
  --dry-run             Preview config changes without writing to disk
  update [check|testing|--force]  Check for / install stable or testing updates
  gallery|browse        Browse built-in & custom logos
  tui|interactive|menu  Open interactive TUI menu
  completions <shell|install>  Print or install bash, zsh, or fish completions
  version|help          Show version or this help (--version, -V, --help, -h)
EOF
}

