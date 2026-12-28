# ── Interactive Logo FX, 3D Extrusion, Logo Arcade Games & Interactive Output Sandbox ──
_capture_ff_logo_ascii() {
  local t="" src="" resolved="" art=""
  IFS=$'\t' read -r t src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\t')
  if [ -n "$src" ] && resolved=$(_resolve_logo_file "$src" 1 2>/dev/null); then
    src="$resolved"
  fi
  if [ "$t" = "file" ] || [ "$t" = "builtin" ] || [ "$t" = "auto" ]; then
    art=$(logo_art_text "${t/#auto/builtin}" "$src" 2>/dev/null || true)
  elif is_image_type "$t" && [ -n "$src" ] && [ -f "$src" ]; then
    if command -v chafa &>/dev/null; then
      local psrc="$src" cw=44 ch=22 bw=44 bh=22 cols="" lines="" info_w=""
      if is_video_ext "$src"; then
        psrc=$(_prepare_media_for_fastfetch "$src" "chafa" "static" 2>/dev/null || echo "$src")
      fi
      _term_dims
      cols="$TERM_COLS"; lines="$TERM_LINES"
      info_w=$(_measure_info_width "$cols")
      cw=$(( cols - info_w - 6 ))
      [ "$cw" -lt 20 ] && cw=20; [ "$cw" -gt 54 ] && cw=54
      ch=$(( lines - 5 ))
      [ "$ch" -lt 10 ] && ch=10; [ "$ch" -gt 28 ] && ch=28
      read -r bw bh < <(_calc_image_box "$psrc" "$cw" "$ch")
      art=$(chafa --animate=off -f symbols --colors=none --size="${bw}x${bh}" "$psrc" 2>/dev/null | sed 's/\r//g' || true)
    fi
  fi
  if [ -z "$art" ]; then
    art=$(logo_art_text "builtin" "" 2>/dev/null || true)
  fi
  if [ -z "$art" ]; then
    art=$'      /\\      \n     /  \\     \n    / /\\ \\    \n   / /__\\ \\   \n  /  ____  \\  \n /_/      \\_\\ '
  fi
  printf '%s\n' "$art" | awk '{ gsub(/\033\[[0-9;?]*[a-zA-Z]/, ""); gsub(/\$[1-9]/, ""); sub(/\r$/, ""); print }'
}

_capture_ff_logo_ansi() {
  local t="" src="" resolved="" art=""
  IFS=$'\t' read -r t src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\t')
  if [ -n "$src" ] && resolved=$(_resolve_logo_file "$src" 1 2>/dev/null); then
    src="$resolved"
  fi
  if [ "$t" = "file" ] || [ "$t" = "builtin" ] || [ "$t" = "auto" ]; then
    if command -v fastfetch &>/dev/null; then
      local tmp_lcfg=""
      tmp_lcfg=$(mktemp "$CONFIG_DIR/.fx_lcfg.XXXXXX.jsonc" 2>/dev/null || mktemp "${TMPDIR:-/tmp}/ff_lcfg.XXXXXX")
      jq_read -c '.modules = [] | .logo = ((.logo // {}) + {printRemaining: true, padding: {top: 0, left: 0, right: 0}})' "$CONFIG_FILE" > "$tmp_lcfg" 2>/dev/null || true
      if [ -s "$tmp_lcfg" ]; then
        art=$(fastfetch --config "$tmp_lcfg" --pipe false 2>/dev/null \
          | awk '{ gsub(/\033\[\?[0-9;]*[hl]/, ""); gsub(/\033\[K/, ""); sub(/\r$/, ""); lines[NR] = $0; s = $0; gsub(/\033\[[0-9;?]*[a-zA-Z]/, "", s); if (s ~ /[^ \t]/) last = NR } END { for (i = 1; i <= last; i++) print lines[i] }' || true)
      fi
      rm -f "$tmp_lcfg" 2>/dev/null || true
    fi
  elif is_image_type "$t" && [ -n "$src" ] && [ -f "$src" ]; then
    if command -v chafa &>/dev/null; then
      local psrc="$src" cw=44 ch=22 bw=44 bh=22 cols="" lines="" info_w=""
      if is_video_ext "$src"; then
        psrc=$(_prepare_media_for_fastfetch "$src" "chafa" "static" 2>/dev/null || echo "$src")
      fi
      _term_dims
      cols="$TERM_COLS"; lines="$TERM_LINES"
      info_w=$(_measure_info_width "$cols")
      cw=$(( cols - info_w - 6 ))
      [ "$cw" -lt 20 ] && cw=20; [ "$cw" -gt 54 ] && cw=54
      ch=$(( lines - 5 ))
      [ "$ch" -lt 10 ] && ch=10; [ "$ch" -gt 28 ] && ch=28
      read -r bw bh < <(_calc_image_box "$psrc" "$cw" "$ch")
      art=$(chafa --animate=off -f symbols --symbols half+solid --colors=truecolor --size="${bw}x${bh}" "$psrc" 2>/dev/null | sed $'s/\033\\[K//g; s/\r//g' || true)
    fi
  fi
  if [ -n "$art" ]; then
    printf '%s\n' "$art"
  else
    _capture_ff_logo_ascii
  fi
}

_ff_run_interactive_engine() {
  local category="$1" mode="$2"
  shift 2 || true
  if ! command -v python3 &>/dev/null; then
    warn "python3 is recommended for 60fps interactive effects & logo games (running fallback preview)"
    fastfetch --config "$CONFIG_FILE"
    return 0
  fi

  local tmp_logo="" tmp_logo_ansi="" tmp_info_raw="" tmp_info_ansi="" tmp_mods=""
  tmp_logo=$(mktemp "$CONFIG_DIR/.fx_logo.XXXXXX")
  tmp_logo_ansi=$(mktemp "$CONFIG_DIR/.fx_logoansi.XXXXXX")
  tmp_info_raw=$(mktemp "$CONFIG_DIR/.fx_inraw.XXXXXX")
  tmp_info_ansi=$(mktemp "$CONFIG_DIR/.fx_inansi.XXXXXX")
  tmp_mods=$(mktemp "$CONFIG_DIR/.fx_mods.XXXXXX")
  CLEANUP_FILES+=("$tmp_logo" "$tmp_logo_ansi" "$tmp_info_raw" "$tmp_info_ansi" "$tmp_mods")

  _capture_ff_logo_ansi > "$tmp_logo_ansi"
  awk '{ gsub(/\033\[[0-9;?]*[a-zA-Z]/, ""); gsub(/\$[1-9]/, ""); sub(/\r$/, ""); print }' "$tmp_logo_ansi" > "$tmp_logo"
  [ -s "$tmp_logo" ] || _capture_ff_logo_ascii > "$tmp_logo"
  if ! fastfetch --config "$CONFIG_FILE" --logo none --pipe false 2>/dev/null > "$tmp_info_ansi" || [ ! -s "$tmp_info_ansi" ]; then
    fastfetch --config "$CONFIG_FILE" --logo-type none --pipe false 2>/dev/null > "$tmp_info_ansi" || true
  fi
  awk '{ gsub(/\033\[\?[0-9;]*[hl]/, ""); gsub(/\033\[K/, ""); sub(/\r$/, ""); s = $0; gsub(/\033\[[0-9;?]*[a-zA-Z]/, "", s); if (length(s) > 0) print s }' "$tmp_info_ansi" > "$tmp_info_raw"
  jq_read -r '.modules[]? | if type == "string" then . elif (.type == "custom" and .key == "OS") then "os" elif .type == "custom" then ("custom:" + (.key // "")) else (.type // "custom") end' "$CONFIG_FILE" 2>/dev/null > "$tmp_mods" || true
  local _init_cols=""
  _init_cols=$(jq_read -r '[(.logo.color."1" // ""), (.display.color.keys // ""), (.display.color.title // ""), ((.logo.padding.top // 0) | tostring), ((.logo.padding.left // 2) | tostring), ((.logo.padding.right // 4) | tostring)] | join("|")' "$CONFIG_FILE" 2>/dev/null || printf '|||0|2|4')
  _detect_term_caps 0 0 2>/dev/null || true
  local _term_caps="${CAP_PROTO:-ansi}|${CAP_COLOR:-truecolor}|${CAP_SSH:-0}|${CAP_TIER:-halfblock}|${CAP_FF_TYPE:-auto}"

  local self_bin="${0}"
  [ -x "$HOME/.local/bin/fastfetch-config" ] && self_bin="$HOME/.local/bin/fastfetch-config"

  python3 - "$category" "$mode" "$tmp_logo" "$tmp_info_raw" "$tmp_info_ansi" "$tmp_mods" "$CONFIG_FILE" "$self_bin" "$ACTIVE_FX_FILE" "$_init_cols" "$tmp_logo_ansi" "$_term_caps" << 'PYFXENGINE'
#@include src/py/fx_engine.py
PYFXENGINE
  # Python's leave_screen() exited alt-screen and showed the cursor, so reset bash TUI state flags
  _ALT_ACTIVE=0
  _CURSOR_HIDDEN=0
  _MOUSE_ON=0
}

run_ff_fx() {
  local -a _fx_args=()
  local _fa=""
  for _fa in "$@"; do
    case "$_fa" in
      --clean|--no-controls) FF_CLEAN_DISPLAY=1 ;;
      *) _fx_args+=("$_fa") ;;
    esac
  done
  local sub="${_fx_args[0]:-}" arg2="${_fx_args[1]:-}"
  case "$sub" in
    ""|tui|menu|studio)
      tui_fx_studio 1
      return $? ;;
    list|ls)
      echo "Available interactive Fastfetch effects ('ff fx <name>', 'ff <name>', or 'ff --<name>'):"
      echo "  hand       Articulated logo hand reaches out and grabs/throws your system info lines"
      echo "  3d         Interactive 3D extruded spinning logo with mouse-drag & arrow-key rotation"
      echo "  gravity    2D rigid-body sand/debris physics with text-on-text stacking & magnet rewind"
      echo "  vortex     Black hole singularity gravitational lensing that pulls characters into orbit"
      echo "  laser      Logo fires a 24-bit plasma laser beam that superheats & vaporizes output"
      echo "  chomp      Animated Pac-Man chomper charges out of the logo and eats your specs"
      echo "  fireworks  24-bit particle fireworks launching from your logo and illuminating specs"
      echo "  pulse      Live CPU/RAM/Load telemetry meters, sparkline & logo pulse monitor"
      echo "  matrix     Matrix digital rain cascading & live-decoding your hardware specs"
      echo "  rainbow    60fps 24-bit diagonal HSV prism rainbow wave (press [m] to cycle shaders)"
      echo "  glitch     Cyberpunk CRT scanline & RGB chromatic aberration glitching"
      echo "  fire       Rising thermal plasma fire shader"
      echo "  wave       60fps sine-wave flag ripple shader across logo & system info"
      echo "  canvas     Clean Fastfetch display canvas (use --clean on any mode to hide controls)"
      local cur_fx="off"
      [ -s "$ACTIVE_FX_FILE" ] && cur_fx=$(cat "$ACTIVE_FX_FILE" 2>/dev/null || echo "off")
      echo "Startup default effect: $cur_fx (toggle with 'ff fx toggle' or 'ff fx set <name|off>')"
      return 0 ;;
    toggle)
      local cur_fx=""
      [ -s "$ACTIVE_FX_FILE" ] && IFS= read -r cur_fx < "$ACTIVE_FX_FILE" 2>/dev/null || cur_fx=""
      if [ -n "$cur_fx" ] && [ "$cur_fx" != "off" ] && [ "$cur_fx" != "none" ]; then
        mkdir -p "$CONFIG_DIR"
        printf '%s\n' "$cur_fx" > "$LAST_FX_FILE"
        rm -f "$ACTIVE_FX_FILE" "$FAST_META" 2>/dev/null || true
        echo "Interactive FX on normal 'ff': OFF (saved '$cur_fx'; run 'ff fx toggle' to re-enable)"
      else
        local target_fx="${arg2:-}"
        if [ -z "$target_fx" ] && [ -s "$LAST_FX_FILE" ]; then
          IFS= read -r target_fx < "$LAST_FX_FILE" 2>/dev/null || target_fx=""
        fi
        case "$target_fx" in
          ""|off|none|clear|reset) target_fx="rainbow" ;;
        esac
        mkdir -p "$CONFIG_DIR"
        printf '%s\n' "$target_fx" > "$ACTIVE_FX_FILE"
        printf '%s\n' "$target_fx" > "$LAST_FX_FILE"
        rm -f "$FAST_META" 2>/dev/null || true
        echo "Interactive FX on normal 'ff': ON ($target_fx)"
      fi
      return 0 ;;
    on|enable)
      local target_fx="${arg2:-}"
      if [ -z "$target_fx" ] && [ -s "$LAST_FX_FILE" ]; then
        IFS= read -r target_fx < "$LAST_FX_FILE" 2>/dev/null || target_fx=""
      fi
      case "$target_fx" in
        ""|off|none|clear|reset) target_fx="rainbow" ;;
      esac
      mkdir -p "$CONFIG_DIR"
      printf '%s\n' "$target_fx" > "$ACTIVE_FX_FILE"
      printf '%s\n' "$target_fx" > "$LAST_FX_FILE"
      rm -f "$FAST_META" 2>/dev/null || true
      echo "Interactive FX on normal 'ff': ON ($target_fx)"
      return 0 ;;
    status|state)
      local cur_fx=""
      [ -s "$ACTIVE_FX_FILE" ] && IFS= read -r cur_fx < "$ACTIVE_FX_FILE" 2>/dev/null || cur_fx=""
      if [ -n "$cur_fx" ] && [ "$cur_fx" != "off" ] && [ "$cur_fx" != "none" ]; then
        echo "Interactive FX on normal 'ff': ON ($cur_fx)"
      else
        local prev_fx=""
        [ -s "$LAST_FX_FILE" ] && IFS= read -r prev_fx < "$LAST_FX_FILE" 2>/dev/null || prev_fx=""
        echo "Interactive FX on normal 'ff': OFF${prev_fx:+ (last: $prev_fx)}"
      fi
      return 0 ;;
    set|default|startup)
      if [ -z "$arg2" ] || [ "$arg2" = "off" ] || [ "$arg2" = "none" ] || [ "$arg2" = "clear" ] || [ "$arg2" = "reset" ]; then
        local cur_fx=""
        [ -s "$ACTIVE_FX_FILE" ] && IFS= read -r cur_fx < "$ACTIVE_FX_FILE" 2>/dev/null || cur_fx=""
        [ -n "$cur_fx" ] && [ "$cur_fx" != "off" ] && [ "$cur_fx" != "none" ] && { mkdir -p "$CONFIG_DIR"; printf '%s\n' "$cur_fx" > "$LAST_FX_FILE"; }
        rm -f "$ACTIVE_FX_FILE" "$FAST_META" 2>/dev/null || true
        echo "Default startup effect disabled (standard instant fastfetch)"
      else
        mkdir -p "$CONFIG_DIR"
        printf '%s\n' "$arg2" > "$ACTIVE_FX_FILE"
        printf '%s\n' "$arg2" > "$LAST_FX_FILE"
        rm -f "$FAST_META" 2>/dev/null || true
        echo "Default startup effect set to '$arg2' (running 'ff' will now launch '$arg2'; use 'ff fx off' or 'ff fx toggle' to reset)"
      fi
      return 0 ;;
    off|none|clear|reset|disable)
      local cur_fx=""
      [ -s "$ACTIVE_FX_FILE" ] && IFS= read -r cur_fx < "$ACTIVE_FX_FILE" 2>/dev/null || cur_fx=""
      [ -n "$cur_fx" ] && [ "$cur_fx" != "off" ] && [ "$cur_fx" != "none" ] && { mkdir -p "$CONFIG_DIR"; printf '%s\n' "$cur_fx" > "$LAST_FX_FILE"; }
      rm -f "$ACTIVE_FX_FILE" "$FAST_META" 2>/dev/null || true
      echo "Default startup effect disabled"
      return 0 ;;
    canvas|interact|sandbox)
      _ff_run_interactive_engine "interact" "sandbox"
      return $? ;;
    random|rand)
      local -a fx_pool=(hand 3d chomp laser gravity vortex fireworks pulse matrix glitch wave rainbow fire)
      sub="${fx_pool[$(( RANDOM % ${#fx_pool[@]} ))]}" ;;
  esac
  _ff_run_interactive_engine "fx" "$sub"
}

run_ff_game() {
  local sub="${1:-}"
  case "$sub" in
    ""|tui|menu|arcade)
      tui_fx_studio 2
      return $? ;;
    list|ls)
      echo "Available playable games inside your Fastfetch logo area ('ff game <name>' or 'ff <name>'):"
      echo "  doom       60fps 3D First-Person Raycaster with textured walls, shotgun & demons"
      echo "  snake      24-bit Arcade Snake inside the logo (press [u] to eat your system info!)"
      echo "  breakout   Logo Brick-Breaker with particle explosions & falling power-up capsules"
      echo "  tetris     24-bit Bevel Tetris inside the logo with Next, Hold [c] & Combo HUD"
      echo "  invaders   Space Invaders inside the logo defending your system specs"
      echo "  pong       Neon Arcade Pong inside the logo against Fastfetch AI"
      echo "  2048       24-bit 2048 tile-merging puzzle board inside the logo column"
      echo "  life       Conway's Game of Life seeded by your logo & specs (24-bit cell age spectrum)"
      echo "  flappy     Flappy Arcade inside the logo box alongside your system info"
      return 0 ;;
    random|rand)
      local -a g_pool=(doom snake breakout tetris invaders pong 2048 flappy life)
      sub="${g_pool[$(( RANDOM % ${#g_pool[@]} ))]}" ;;
  esac
  _ff_run_interactive_engine "game" "$sub"
}

run_ff_interact() {
  if [ ! -t 1 ] || [ ! -t 0 ]; then
    err "ff interact needs an interactive terminal (stdin and stdout must be a TTY)"
    return 1
  fi
  if [ "${1:-}" = "--clean" ] || [ "${1:-}" = "--no-controls" ] || [ "${1:-}" = "clean" ]; then
    FF_CLEAN_DISPLAY=1 _ff_run_interactive_engine "interact" "sandbox"
  else
    _ff_run_interactive_engine "interact" "sandbox"
  fi
}

