# What can this terminal draw?
CAP_PROTO="ascii"
CAP_COLOR="256"
CAP_SSH=0
CAP_SIXEL=0
CAP_KITTY=0
CAP_ITERM=0
CAP_FF_TYPE="auto"
CAP_TIER="256-ascii"

_probe_sixel_da1() {
  # Fast non-blocking DA1 query (\033[c) for Sixel support (attribute ;4; or ;4c)
  [ -t 0 ] && [ -t 1 ] && [ -r /dev/tty ] && [ -w /dev/tty ] || return 1
  case "${TERM:-}" in ""|dumb|linux|vt100|vt102) return 1 ;; esac
  local old_stty="" resp=""
  old_stty=$(stty -g </dev/tty 2>/dev/null || true)
  [ -n "$old_stty" ] || return 1
  stty -echo -icanon min 0 time 1 </dev/tty 2>/dev/null || return 1
  printf '\033[c' >/dev/tty 2>/dev/null || true
  IFS= read -r -d 'c' -t 0.12 resp </dev/tty 2>/dev/null || true
  stty "$old_stty" </dev/tty 2>/dev/null || true
  [[ "$resp" == *";4;"* || "$resp" == *";4" || "$resp" == *"?4;"* || "$resp" == *"?4" ]]
}

_detect_term_caps() {
  local probe_da1="${1:-0}" do_print="${2:-0}"
  CAP_SSH=0; CAP_KITTY=0; CAP_ITERM=0; CAP_SIXEL=0
  CAP_COLOR="16"; CAP_PROTO="ascii"; CAP_FF_TYPE="auto"; CAP_TIER="16-ascii"

  if [ -n "${SSH_CONNECTION:-${SSH_CLIENT:-${SSH_TTY:-}}}" ]; then
    CAP_SSH=1
  fi

  case "${COLORTERM:-}" in
    *truecolor*|*24bit*) CAP_COLOR="truecolor" ;;
  esac
  if [ "$CAP_COLOR" != "truecolor" ]; then
    case "${TERM:-}" in
      *direct*|*truecolor*|*24bit*|*kitty*|*ghostty*|*wezterm*|*alacritty*|*foot*) CAP_COLOR="truecolor" ;;
      *256color*|*xterm*|*screen*|*tmux*|*rxvt*|*konsole*|*vt220*|*linux*) CAP_COLOR="256" ;;
      dumb|vt100|ansi|"") CAP_COLOR="16" ;;
      *) CAP_COLOR="256" ;;
    esac
  fi
  [ -n "${ITERM_SESSION_ID:-}" ] && CAP_COLOR="truecolor"

  if in_kitty; then
    CAP_KITTY=1
  fi
  if [ "${LC_TERMINAL:-}" = "iTerm2" ] || [ "${TERM_PROGRAM:-}" = "iTerm.app" ] || [ -n "${ITERM_SESSION_ID:-}" ]; then
    CAP_ITERM=1
  fi

  case "${TERM:-}|${TERM_PROGRAM:-}" in
    *sixel*|*mlterm*|*yaft*|*foot*|*WezTerm*|*contour*|*mintty*) CAP_SIXEL=1 ;;
  esac
  if [ "$CAP_SIXEL" -eq 0 ] && [ "$CAP_KITTY" -eq 0 ] && [ "$CAP_ITERM" -eq 0 ] && [ "$probe_da1" -eq 1 ]; then
    _probe_sixel_da1 && CAP_SIXEL=1 || true
  fi

  local is_utf8=0
  case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
    *UTF-8*|*utf8*|*utf-8*) is_utf8=1 ;;
  esac

  # Auto-fallback matrix: native graphics -> truecolor half-block/Braille -> 256-color ASCII
  if [ "$CAP_KITTY" -eq 1 ] && [ "${FF_FORCE_FALLBACK:-0}" != "1" ]; then
    CAP_PROTO="kitty"
    CAP_FF_TYPE=$(_best_kitty_type "")
    CAP_TIER="native-kitty"
  elif [ "$CAP_ITERM" -eq 1 ] && [ "${FF_FORCE_FALLBACK:-0}" != "1" ]; then
    CAP_PROTO="iterm2"
    CAP_FF_TYPE="iterm"
    CAP_TIER="native-iterm2"
  elif [ "$CAP_SIXEL" -eq 1 ] && [ "${FF_FORCE_FALLBACK:-0}" != "1" ]; then
    CAP_PROTO="sixel"
    CAP_FF_TYPE="sixel"
    CAP_TIER="native-sixel"
  elif [ "$CAP_COLOR" = "truecolor" ] && [ "$is_utf8" -eq 1 ]; then
    CAP_PROTO="halfblock"
    command -v chafa &>/dev/null && CAP_FF_TYPE="chafa" || CAP_FF_TYPE="auto"
    CAP_TIER="truecolor-halfblock"
  elif [ "$CAP_COLOR" = "256" ] && [ "$is_utf8" -eq 1 ]; then
    CAP_PROTO="braille"
    command -v chafa &>/dev/null && CAP_FF_TYPE="chafa" || CAP_FF_TYPE="auto"
    CAP_TIER="256-braille"
  else
    CAP_PROTO="ascii"
    CAP_FF_TYPE="auto"
    CAP_TIER="${CAP_COLOR}-ascii"
  fi

  if [ "$do_print" = "1" ] || [ "$do_print" = "--print" ]; then
    printf '%s\t%s\t%s\t%s\t%s\n' "$CAP_PROTO" "$CAP_COLOR" "$CAP_SSH" "$CAP_FF_TYPE" "$CAP_TIER"
  fi
  return 0
}

print_term_caps() {
  _detect_term_caps 1 0
  echo "This terminal:"
  echo "  TERM / PROGRAM : ${TERM:-unknown} / ${TERM_PROGRAM:-${LC_TERMINAL:-unknown}}"
  echo "  Color Depth    : ${CAP_COLOR} (COLORTERM=${COLORTERM:-unset})"
  echo "  SSH Session    : $([ "$CAP_SSH" -eq 1 ] && echo "yes (remote fallback safe)" || echo "no (local)")"
  echo "  Native Protocols: kitty=${CAP_KITTY} iterm2=${CAP_ITERM} sixel=${CAP_SIXEL}"
  echo "  Selected Tier  : ${CAP_TIER} (renderer=${CAP_PROTO}, fastfetch logo.type=${CAP_FF_TYPE})"
}

# Version comparison
version_lt() {
  local v1="$1" v2="$2"
  v1="${v1#[Vv]}"; v2="${v2#[Vv]}"
  v1="${v1%%-*}";  v2="${v2%%-*}"
  [ "$v1" = "$v2" ] && return 1
  local result
  result=$(awk -v a="$v1" -v b="$v2" 'BEGIN {
    na = split(a, aa, "."); nb = split(b, bb, ".")
    n = (na > nb) ? na : nb
    for (i = 1; i <= n; i++) {
      x = sprintf("%09d", aa[i] + 0); y = sprintf("%09d", bb[i] + 0)
      if (x < y) { print "lt"; exit }
      if (x > y) { print "gt"; exit }
    }
    print "eq"
  }')
  [ "$result" = "lt" ]
}

# Default config
gen_default_config() {
  cat << 'ENDJSON'
{
  "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/master/doc/json_schema.json",
  "logo": {
    "type": "auto",
    "source": "",
    "padding": { "right": 4 }
  },
  "modules": [
    "title",
    "separator",
    { "type": "os", "keyIcon": "\uf17c" },
    "host", "kernel", "uptime", "packages", "shell", "de", "wm",
    "cpu", "memory", "swap", "gpu",
    { "type": "disk", "folders": "/" },
    "locale", "break", "colors"
  ]
}
ENDJSON
}

reset_config() {
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Would reset $CONFIG_FILE to the default:"
    gen_default_config | diff -u "$CONFIG_FILE" - || true
    return 0
  fi
  backup_config "pre-reset-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  _push_undo_snapshot
  gen_default_config > "$CONFIG_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  echo "Config reset to default (backup saved)"
}

