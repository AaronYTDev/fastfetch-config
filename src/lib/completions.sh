# ── Shell completions ────────────────────────────────────────
print_completions() {
  local shell="${1:-}"
  case "$shell" in
    bash)
      cat <<'EOF'
# ff completions for bash. Load it with:
#   eval "$(ff completions bash)"
# or install automatically with: ff completions install bash
_ff_complete() {
  local cur prev
  cur="${COMP_WORDS[COMP_CWORD]}"
  prev="${COMP_WORDS[COMP_CWORD-1]}"
  case "$prev" in
    logo)
      local _ldir="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch/logos"
      local _lfiles=""
      [ -d "$_ldir" ] && _lfiles=$(ls -1 "$_ldir" 2>/dev/null | tr '\n' ' ')
      COMPREPLY=( $(compgen -W "preset fit preview install remove random ascii fetch width height size padding position auto none ${_lfiles}" -- "$cur") ); return ;;
    color)     COMPREPLY=( $(compgen -W "list names search theme gradient audit reset" -- "$cur") ); return ;;
    gradient|grad) COMPREPLY=( $(compgen -W "list cyber aurora ember mint vapor gold ocean sunset" -- "$cur") ); return ;;
    theme)     COMPREPLY=( $(compgen -W "list nord catppuccin dracula gruvbox gruvbox-light tokyonight rosepine monokai matrix sunset ocean everforest kanagawa onedark solarized ayu material synthwave random" -- "$cur") ); return ;;
    audit)     COMPREPLY=( $(compgen -W "--fix --dark --light" -- "$cur") ); return ;;
    display)   COMPREPLY=( $(compgen -W "tui show separator color bars keywidth icons frame compact responsive reset" -- "$cur") ); return ;;
    responsive|auto-layout) COMPREPLY=( $(compgen -W "on off toggle status" -- "$cur") ); return ;;
    style|recipe|recipes) COMPREPLY=( $(compgen -W "list minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass" -- "$cur") ); return ;;
    bars|bar)  COMPREPLY=( $(compgen -W "on blocks line pill dots width off" -- "$cur") ); return ;;
    icons|icon) COMPREPLY=( $(compgen -W "nerd icon-only ascii none" -- "$cur") ); return ;;
    frame)     COMPREPLY=( $(compgen -W "rounded sharp double minimal none" -- "$cur") ); return ;;
    chafa)     COMPREPLY=( $(compgen -W "on off raw fit size" -- "$cur") ); return ;;
    kitty)     COMPREPLY=( $(compgen -W "on icat direct protocol off size" -- "$cur") ); return ;;
    gif|video)
      local _ldir="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch/logos"
      local _lfiles=""
      [ -d "$_ldir" ] && _lfiles=$(ls -1 "$_ldir" 2>/dev/null | tr '\n' ' ')
      COMPREPLY=( $(compgen -W "play --audio --fps --speed --start --duration --once --no-loop --volume ${_lfiles}" -- "$cur") ); return ;;
    youtube|yt) COMPREPLY=( $(compgen -W "search cookies --audio --play --start --duration --fps -f" -- "$cur") ); return ;;
    sync-theme|--sync-theme) COMPREPLY=( $(compgen -W "auto wallpaper terminal" -- "$cur") ); return ;;
    fetch)     COMPREPLY=( $(compgen -W "tui gallery logo speed spin size depth light shading solid-edges box title color separator field custom status edit undo reset style help" -- "$cur") ); return ;;
    neofetch)  COMPREPLY=( $(compgen -W "tui gallery logo backend separator color status edit undo reset import apply real cpu gpu ram os host kernel uptime shell" -- "$cur") ); return ;;
    image)     COMPREPLY=( $(compgen -W "on raw off" -- "$cur") ); return ;;
    module|var|variable) COMPREPLY=( $(compgen -W "list add custom cmd remove clear move set eset reset show toggle" -- "$cur") ); return ;;
    preset)    COMPREPLY=( $(compgen -W "default minimal dev laptop compact-nerd logo-only player pfetch neofetch hardware server full" -- "$cur") ); return ;;
    profile)   COMPREPLY=( $(compgen -W "list save load clone rename diff export delete" -- "$cur") ); return ;;
    snapshot|snap) COMPREPLY=( $(compgen -W "svg ansi md txt" -- "$cur") ); return ;;
    copy|clip|clipboard) COMPREPLY=( $(compgen -W "txt md ansi" -- "$cur") ); return ;;
    clock)     COMPREPLY=( $(compgen -W "12h 24h --once" -- "$cur") ); return ;;
    history|timeline) COMPREPLY=( $(compgen -W "list" -- "$cur") ); return ;;
    tui-theme|accent) COMPREPLY=( $(compgen -W "status list cycle cyan lavender emerald amber rose mono" -- "$cur") ); return ;;
    lint)      COMPREPLY=( $(compgen -W "--fix" -- "$cur") ); return ;;
    bench|benchmark) COMPREPLY=( $(compgen -W "--modules 3 5 10" -- "$cur") ); return ;;
    cache)     COMPREPLY=( $(compgen -W "status prune" -- "$cur") ); return ;;
    autostart) COMPREPLY=( $(compgen -W "status on off" -- "$cur") ); return ;;
    dotfiles)  COMPREPLY=( $(compgen -W "export" -- "$cur") ); return ;;
    undo)      COMPREPLY=( $(compgen -W "list 1 2 3 5" -- "$cur") ); return ;;
    completions|completion) COMPREPLY=( $(compgen -W "bash zsh fish install" -- "$cur") ); return ;;
    update)    COMPREPLY=( $(compgen -W "check testing --force" -- "$cur") ); return ;;
    doctor|check) COMPREPLY=( $(compgen -W "--fix" -- "$cur") ); return ;;
    fx|effect|effects) COMPREPLY=( $(compgen -W "tui list toggle on off set status canvas hand grab 3d spin chomp pacman laser gravity physics vortex blackhole fireworks pulse sysmon matrix glitch wave rainbow fire random" -- "$cur") ); return ;;
    game|games|play|arcade) COMPREPLY=( $(compgen -W "tui list doom raycaster snake breakout tetris invaders pong 2048 flappy life random" -- "$cur") ); return ;;
  esac
  COMPREPLY=( $(compgen -W "--start --duration --sync-theme --watch --audio --once --no-loop --volume --speed --static --chafa --fps --fx --game --interact style recipe card record anim rules log alias selftest flex clock copy history tui-theme accent sync-theme caps lint cache autostart watch snapshot snap dotfiles workspace get set undo redo logo logo-only player fx effect grab hand 3d chomp laser gravity vortex fireworks pulse sysmon matrix glitch wave rainbow fire game play arcade doom snake breakout tetris invaders pong 2048 flappy life interact sandbox studio os osname osname-logo youtube yt fetch neofetch cpu gpu ram memory host kernel uptime shell packages de wm disk battery terminal localip wifi weather font separator colors title list-logos color display chafa kitty gif video image status stats info clean diff search module preset profile random shuffle bench edit preview reset backup restore export import config-path doctor diag version update tui create gallery help completions" -- "$cur") )
}
complete -F _ff_complete ff
complete -F _ff_complete fetch
complete -F _ff_complete neofetch
complete -F _ff_complete fastfetch-config
EOF
      ;;
    zsh)
      cat <<'EOF'
#compdef ff fetch neofetch fastfetch-config
# ff completions for zsh. Save it on your $fpath as _ff, or run:
#   ff completions install zsh
_ff() {
  local -a cmds
  cmds=(--start --duration --sync-theme --watch --audio --once --no-loop --volume --speed --static --chafa --fps --fx --game --interact style recipe card record anim rules log alias selftest flex clock copy history tui-theme accent sync-theme caps lint cache autostart watch snapshot snap dotfiles workspace get set undo redo logo logo-only player fx grab 3d chomp laser gravity vortex fireworks pulse sysmon matrix glitch wave rainbow fire game arcade doom snake breakout tetris invaders pong 2048 flappy life interact sandbox studio os osname osname-logo youtube yt fetch neofetch cpu gpu ram memory host kernel uptime shell packages de wm disk battery terminal localip wifi weather font separator colors title list-logos color display chafa kitty gif video image status stats info clean diff search module preset profile random shuffle bench edit preview reset backup restore export import config-path doctor diag version update tui create gallery help completions)
  if (( CURRENT == 2 )); then
    _describe 'command' cmds
    return
  fi
  case "${words[2]}" in
    logo)      _values 'logo' preset fit preview install remove random ascii fetch width height size padding position auto none ;;
    color)     _values 'color' list names search theme gradient audit reset ;;
    display)   _values 'display' tui show separator color bars keywidth icons frame compact responsive reset auto off on ;;
    style|recipe|recipes) _values 'style' list minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass ;;
    chafa)     _values 'chafa' on off raw fit size ;;
    kitty)     _values 'kitty' on icat direct protocol off size ;;
    gif|video) _values 'gif' play --audio --fps --speed --start --duration --once --no-loop --volume ;;
    youtube|yt) _values 'youtube' search cookies --audio --play --start --duration --fps -f ;;
    sync-theme|--sync-theme) _values 'sync-theme' auto wallpaper terminal ;;
    fetch)     _values 'fetch' tui gallery logo speed spin size depth light shading solid-edges box title color separator field custom status edit undo reset style ;;
    neofetch)  _values 'neofetch' tui gallery logo backend separator color status edit undo reset import apply real cpu gpu ram os host kernel uptime shell ;;
    image)     _values 'image' on raw off ;;
    module|var|variable) _values 'module' list add custom cmd remove clear move set eset reset show toggle ;;
    preset)    _values 'preset' default minimal dev laptop compact-nerd logo-only player pfetch neofetch hardware server full ;;
    profile)   _values 'profile' list save load clone rename diff export delete ;;
    snapshot|snap) _values 'snapshot' svg ansi md txt ;;
    copy|clip|clipboard) _values 'copy' txt md ansi ;;
    clock)     _values 'clock' 12h 24h --once ;;
    history|timeline) _values 'history' list ;;
    tui-theme|accent) _values 'accent' status list cycle cyan lavender emerald amber rose mono ;;
    lint)      _values 'lint' --fix ;;
    bench|benchmark) _values 'bench' --modules 3 5 10 ;;
    cache)     _values 'cache' status prune ;;
    autostart) _values 'autostart' status on off ;;
    dotfiles)  _values 'dotfiles' export ;;
    undo)      _values 'undo' list 1 2 3 5 ;;
    fx|effect|effects) _values 'fx' tui list toggle on off set status canvas hand grab 3d chomp laser gravity vortex fireworks pulse sysmon matrix glitch wave rainbow fire random ;;
    game|games|play|arcade) _values 'game' tui list doom snake breakout tetris invaders pong 2048 flappy life random ;;
    completions|completion) _values 'shell' bash zsh fish install ;;
    update)    _values 'update' check testing --force ;;
    doctor|check) _values 'doctor' --fix ;;
  esac
}
compdef _ff ff fetch neofetch fastfetch-config
EOF
      ;;
    fish)
      cat <<'EOF'
# ff completions for fish. Load it with:
#   ff completions fish | source
# or install automatically with: ff completions install fish
complete -c ff -f
complete -c ff -n '__fish_use_subcommand' -a logo -d 'Set the logo or layout preset'
complete -c ff -n '__fish_use_subcommand' -a os -d 'Set the OS name'
complete -c ff -n '__fish_use_subcommand' -a osname -d 'Set the OS name'
complete -c ff -n '__fish_use_subcommand' -a youtube -d 'Set logo & OS name from a YouTube URL'
complete -c ff -n '__fish_use_subcommand' -a yt -d 'Alias for youtube'
complete -c ff -n '__fish_use_subcommand' -a fetch -d 'One-shot fetch in a preset style'
complete -c ff -n '__fish_use_subcommand' -a neofetch -d 'Neofetch layout, flags & config import'
complete -c ff -n '__fish_use_subcommand' -a cpu -d 'Set or reset CPU output'
complete -c ff -n '__fish_use_subcommand' -a gpu -d 'Set or reset GPU output'
complete -c ff -n '__fish_use_subcommand' -a ram -d 'Set or reset Memory output'
complete -c ff -n '__fish_use_subcommand' -a memory -d 'Set or reset Memory output'
complete -c ff -n '__fish_use_subcommand' -a host -d 'Set or reset Host output'
complete -c ff -n '__fish_use_subcommand' -a kernel -d 'Set or reset Kernel output'
complete -c ff -n '__fish_use_subcommand' -a uptime -d 'Set or reset Uptime output'
complete -c ff -n '__fish_use_subcommand' -a shell -d 'Set or reset Shell output'
complete -c ff -n '__fish_use_subcommand' -a list-logos -d 'List built-in logos'
complete -c ff -n '__fish_use_subcommand' -a color -d 'Logo colors, 18 themes & WCAG contrast audit'
complete -c ff -n '__fish_use_subcommand' -a display -d 'Bars, frames, icons, key width, separator, colors'
complete -c ff -n '__fish_use_subcommand' -a chafa -d 'chafa image mode'
complete -c ff -n '__fish_use_subcommand' -a kitty -d 'Kitty image mode'
complete -c ff -n '__fish_use_subcommand' -a gif -d 'Set or play an animated GIF logo'
complete -c ff -n '__fish_use_subcommand' -a video -d 'Set or play a video logo (up to 60fps)'
complete -c ff -n '__fish_use_subcommand' -a image -d 'Image rendering'
complete -c ff -n '__fish_use_subcommand' -a status -d 'Show current settings'
complete -c ff -n '__fish_use_subcommand' -a stats -d 'Quick system info'
complete -c ff -n '__fish_use_subcommand' -a lint -d 'Lint config with 0-100 health score & --fix'
complete -c ff -n '__fish_use_subcommand' -a cache -d 'Inspect or prune cache & old backups'
complete -c ff -n '__fish_use_subcommand' -a autostart -d 'Configure guarded interactive shell startup'
complete -c ff -n '__fish_use_subcommand' -a watch -d 'Zero-flicker auto-refreshing fetch monitor'
complete -c ff -n '__fish_use_subcommand' -a snapshot -d 'Export SVG terminal card, ANSI, Markdown, or text'
complete -c ff -n '__fish_use_subcommand' -a snap -d 'Alias for snapshot'
complete -c ff -n '__fish_use_subcommand' -a dotfiles -d 'Export clean git/stow dotfiles folder'
complete -c ff -n '__fish_use_subcommand' -a workspace -d 'Open Workspace, Profiles & Export Hub'
complete -c ff -n '__fish_use_subcommand' -a get -d 'Read any dot-path value from config.jsonc'
complete -c ff -n '__fish_use_subcommand' -a set -d 'Set any dot-path value in config.jsonc'
complete -c ff -n '__fish_use_subcommand' -a clean -d 'Remove old backups'
complete -c ff -n '__fish_use_subcommand' -a diff -d 'Diff against a backup'
complete -c ff -n '__fish_use_subcommand' -a search -d 'Search modules and colors'
complete -c ff -n '__fish_use_subcommand' -a module -d 'Manage modules (add, custom, cmd, toggle, move)'
complete -c ff -n '__fish_use_subcommand' -a preset -d 'Apply a module preset (dev, laptop, minimal, ...)'
complete -c ff -n '__fish_use_subcommand' -a profile -d 'Save, load, clone, rename, diff & export profiles'
complete -c ff -n '__fish_use_subcommand' -a random -d 'Random logo + color theme combo'
complete -c ff -n '__fish_use_subcommand' -a bench -d 'Benchmark startup or profile per-module latency (--modules)'
complete -c ff -n '__fish_use_subcommand' -a undo -d 'Multi-step undo history (list or N steps)'
complete -c ff -n '__fish_use_subcommand' -a redo -d 'Redo previously undone change'
complete -c ff -n '__fish_use_subcommand' -a edit -d 'Edit config in $EDITOR with validation'
complete -c ff -n '__fish_use_subcommand' -a preview -d 'Run fastfetch preview'
complete -c ff -n '__fish_use_subcommand' -a reset -d 'Reset config or module'
complete -c ff -n '__fish_use_subcommand' -a backup -d 'Back up the config'
complete -c ff -n '__fish_use_subcommand' -a restore -d 'Restore a backup'
complete -c ff -n '__fish_use_subcommand' -a export -d 'Export .ffpack bundle or config'
complete -c ff -n '__fish_use_subcommand' -a import -d 'Import .ffpack bundle or config'
complete -c ff -n '__fish_use_subcommand' -a config-path -d 'Print the config path'
complete -c ff -n '__fish_use_subcommand' -a doctor -d 'Check or repair setup'
complete -c ff -n '__fish_use_subcommand' -a diag -d 'Show diagnostics'
complete -c ff -n '__fish_use_subcommand' -a version -d 'Show the version'
complete -c ff -n '__fish_use_subcommand' -a update -d 'Check for updates'
complete -c ff -n '__fish_use_subcommand' -a tui -d 'Open the interactive TUI'
complete -c ff -n '__fish_use_subcommand' -a gallery -d 'Browse built-in & custom logos'
complete -c ff -n '__fish_use_subcommand' -a fx -d 'Interactive FX studio or startup effect'
complete -c ff -n '__fish_use_subcommand' -a toggle-fx -d 'Toggle interactive FX on normal ff'
complete -c ff -n '__fish_use_subcommand' -a style -d 'Apply a curated one-command style recipe'
complete -c ff -n '__fish_use_subcommand' -a recipe -d 'Alias for style'
complete -c ff -n '__fish_use_subcommand' -a card -d 'Instant truecolor hardware spec card'
complete -c ff -n '__fish_use_subcommand' -a flex -d 'Alias for card'
complete -c ff -n '__fish_use_subcommand' -a clock -d 'Centered big-font digital clock screen'
complete -c ff -n '__fish_use_subcommand' -a copy -d 'Copy fastfetch output to clipboard (OSC 52 fallback)'
complete -c ff -n '__fish_use_subcommand' -a history -d 'Interactive Undo Time-Machine browser'
complete -c ff -n '__fish_use_subcommand' -a tui-theme -d 'Switch TUI accent theme (cyan/lavender/emerald/amber/rose/mono)'
complete -c ff -n '__fish_use_subcommand' -a sync-theme -d 'Auto-extract contrast-checked palette from wallpaper/thumbnail'
complete -c ff -n '__fish_use_subcommand' -a caps -d 'Inspect Terminal Capability & Auto-Fallback Matrix'
complete -c ff -n '__fish_use_subcommand' -a interact -d 'Open Unified Interactive Canvas'
complete -c ff -n '__fish_use_subcommand' -a help -d 'Show help'
complete -c ff -n '__fish_use_subcommand' -a completions -d 'Print or install shell completions'
complete -c ff -n '__fish_use_subcommand' -l watch -d 'Zero-flicker auto-refreshing fetch monitor'
complete -c ff -n '__fish_use_subcommand' -l start -d 'Trim/start timestamp for video playback (sec or MM:SS)'
complete -c ff -n '__fish_use_subcommand' -l duration -d 'Loop duration for video playback (seconds)'
complete -c ff -n '__fish_use_subcommand' -l sync-theme -d 'Sync palette from wallpaper, terminal, or YouTube thumbnail'
complete -c ff -n '__fish_use_subcommand' -l audio -d 'Play audio along with video logo'
complete -c ff -n '__fish_use_subcommand' -l once -d 'Play video logo once and exit without looping'
complete -c ff -n '__fish_use_subcommand' -l no-loop -d 'Play video logo once and exit without looping'
complete -c ff -n '__fish_use_subcommand' -l volume -d 'Audio playback volume (0-100)'
complete -c ff -n '__fish_use_subcommand' -l fps -d 'Target FPS for video playback (up to 60)'
complete -c ff -n '__fish_use_subcommand' -l static -d 'Render animated/video logo as a static frame'
complete -c ff -n '__fish_use_subcommand' -l no-fx -d 'Run normal fastfetch without startup FX'
complete -c ff -n '__fish_use_subcommand' -l toggle-fx -d 'Toggle startup FX on normal ff'
complete -c ff -n '__fish_use_subcommand' -l chafa -d 'Force chafa rendering for this run'
complete -c ff -n '__fish_seen_subcommand_from fx' -a 'toggle on off set status list hand 3d gravity vortex laser chomp fireworks pulse sysmon matrix rainbow glitch fire wave canvas'
complete -c ff -n '__fish_seen_subcommand_from logo' -a 'preset fit preview install remove random ascii fetch width height size padding position auto none'
complete -c ff -n '__fish_seen_subcommand_from color' -a 'list names search theme gradient audit reset'
complete -c ff -n '__fish_seen_subcommand_from style recipe' -a 'list minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass'
complete -c ff -n '__fish_seen_subcommand_from display' -a 'tui show separator color bars keywidth icons frame compact responsive reset auto off on'
complete -c ff -n '__fish_seen_subcommand_from chafa' -a 'on off raw fit size'
complete -c ff -n '__fish_seen_subcommand_from kitty' -a 'on icat direct protocol off size'
complete -c ff -n '__fish_seen_subcommand_from gif video' -a 'play --audio --fps --speed --start --duration --once --no-loop --volume'
complete -c ff -n '__fish_seen_subcommand_from youtube yt' -a 'search cookies --audio --play --start --duration --fps -f'
complete -c ff -n '__fish_seen_subcommand_from fetch' -a 'tui gallery logo speed spin size depth light shading solid-edges box title color separator field custom status edit undo reset style'
complete -c ff -n '__fish_seen_subcommand_from neofetch' -a 'tui gallery logo backend separator color status edit undo reset import apply real cpu gpu ram os host kernel uptime shell'
complete -c ff -n '__fish_seen_subcommand_from image' -a 'on raw off'
complete -c ff -n '__fish_seen_subcommand_from module' -a 'list add custom cmd remove clear move set eset reset show toggle'
complete -c ff -n '__fish_seen_subcommand_from preset' -a 'default minimal dev laptop compact-nerd logo-only player pfetch neofetch hardware server full'
complete -c ff -n '__fish_seen_subcommand_from profile' -a 'list save load clone rename diff export delete'
complete -c ff -n '__fish_seen_subcommand_from snapshot snap' -a 'svg ansi md txt'
complete -c ff -n '__fish_seen_subcommand_from copy clip' -a 'txt md ansi'
complete -c ff -n '__fish_seen_subcommand_from clock' -a '12h 24h --once'
complete -c ff -n '__fish_seen_subcommand_from tui-theme accent' -a 'status list cycle cyan lavender emerald amber rose mono'
complete -c ff -n '__fish_seen_subcommand_from lint' -a '--fix'
complete -c ff -n '__fish_seen_subcommand_from bench benchmark' -a '--modules 3 5 10'
complete -c ff -n '__fish_seen_subcommand_from cache' -a 'status prune'
complete -c ff -n '__fish_seen_subcommand_from autostart' -a 'status on off'
complete -c ff -n '__fish_seen_subcommand_from dotfiles' -a 'export'
complete -c ff -n '__fish_seen_subcommand_from undo' -a 'list 1 2 3 5'
complete -c ff -n '__fish_seen_subcommand_from completions' -a 'bash zsh fish install'
complete -c ff -n '__fish_seen_subcommand_from update' -a 'check testing --force'
complete -c ff -n '__fish_seen_subcommand_from doctor' -a '--fix'
complete -c fetch -w ff
complete -c neofetch -w ff
complete -c fastfetch-config -w ff
EOF
      ;;
    install)
      local target_sh="${2:-${SHELL##*/}}"
      case "$target_sh" in
        bash)
          local dir="${XDG_DATA_HOME:-$HOME/.local/share}/bash-completion/completions"
          mkdir -p "$dir"
          print_completions bash > "$dir/ff"
          cp -f "$dir/ff" "$dir/fastfetch-config"
          cp -f "$dir/ff" "$dir/fetch"
          cp -f "$dir/ff" "$dir/neofetch"
          ok "Installed bash completions to $dir/{ff,fetch,neofetch,fastfetch-config}" ;;
        zsh)
          local dir="${XDG_DATA_HOME:-$HOME/.local/share}/zsh/site-functions"
          mkdir -p "$dir"
          print_completions zsh > "$dir/_ff"
          ok "Installed zsh completions to $dir/_ff"
          echo "Make sure $dir is in your fpath (e.g. fpath=($dir \$fpath) && autoload -Uz compinit && compinit)" ;;
        fish)
          local dir="${XDG_CONFIG_HOME:-$HOME/.config}/fish/completions"
          mkdir -p "$dir"
          print_completions fish > "$dir/ff.fish"
          ok "Installed fish completions to $dir/ff.fish" ;;
        *)
          echo "Unsupported shell '$target_sh'. Try: ff completions install <bash|zsh|fish>"
          return 1 ;;
      esac ;;
    *)
      echo "Usage: fastfetch-config completions <bash|zsh|fish|install [shell]>"
      echo "  bash     Print a bash completion script (eval it or source it)"
      echo "  zsh      Print a zsh completion script (save as _ff on your fpath)"
      echo "  fish     Print fish completions (source it or save to completions/)"
      echo "  install  Install completions automatically for your shell"
      return 1 ;;
  esac
}

