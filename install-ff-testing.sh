#!/usr/bin/env bash
# My god, what are you doing!?
# Stop messing with the code!
# ...or don't, I'm a script, not a cop.
set -euo pipefail

VERSION="git-testing"
BIN_DIR="${HOME}/.local/bin"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch"
LOGOS_DIR="$CONFIG_DIR/logos"
RC_FILE=""

# ── Installer UI Colors ──────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'
BOLD='\033[1m'

info()  { echo -e "${CYAN}::${NC} $1"; }
warn()  { echo -e "${YELLOW}::${NC} $1"; }
ok()    { echo -e "${GREEN}::${NC} $1"; }
die()   { echo -e "${RED}::${NC} $1" >&2; exit 1; }
need_cmd() { command -v "$1" &>/dev/null || die "Missing: $1"; }

# ── Distro detection ────────────────────────────────────────
detect_distro() {
  OS_VERSION=""
  case "$(uname -s 2>/dev/null)" in
    Darwin)
      DISTRO="macos"
      OS_VERSION=$(sw_vers -productVersion 2>/dev/null || echo "")
      ;;
    *)
      if [ -f /etc/os-release ]; then
        . /etc/os-release
        DISTRO="${ID:-unknown}"
      elif command -v lsb_release &>/dev/null; then
        DISTRO=$(lsb_release -si 2>/dev/null | tr '[:upper:]' '[:lower:]')
      else
        DISTRO="unknown"
      fi
      ;;
  esac
  if [ "$DISTRO" = "macos" ] && [ -n "$OS_VERSION" ]; then
    echo -e "  ${CYAN}Detected:${NC} ${DISTRO} ($OS_VERSION)"
  else
    echo -e "  ${CYAN}Detected:${NC} ${DISTRO}"
  fi
}

# ── Install deps ────────────────────────────────────────────
install_deps() {
  echo -e "${CYAN}::${NC} Checking dependencies..."
  local pkgs=""
  command -v jq &>/dev/null || pkgs="$pkgs jq"
  command -v chafa &>/dev/null || pkgs="$pkgs chafa"
  if ! command -v convert &>/dev/null && ! command -v magick &>/dev/null; then
    case "${DISTRO:-}" in
      fedora|centos|rhel) pkgs="$pkgs ImageMagick" ;;
      *) pkgs="$pkgs imagemagick" ;;
    esac
  fi
  [ -z "$pkgs" ] && { ok "Dependencies ready"; return; }

  case "${DISTRO:-}" in
    arch|cachyos|endeavouros|garuda|manjaro|artix)
      sudo pacman -S --noconfirm $pkgs ;;
    ubuntu|debian|pop|linuxmint|elementary|kali|parrot|zorin|mx)
      sudo apt update && sudo apt install -y $pkgs ;;
    fedora|centos|rhel|nobara|rocky|almalinux)
      sudo dnf install -y $pkgs ;;
    opensuse*|suse)
      sudo zypper install -y $pkgs ;;
    alpine)
      sudo apk add $pkgs ;;
    void)
      sudo xbps-install -Sy $pkgs ;;
    gentoo)
      pkgs=""
      command -v jq &>/dev/null || pkgs="$pkgs app-misc/jq"
      command -v chafa &>/dev/null || pkgs="$pkgs media-gfx/chafa"
      if ! command -v convert &>/dev/null && ! command -v magick &>/dev/null; then
        pkgs="$pkgs media-gfx/imagemagick"
      fi
      [ -n "$pkgs" ] && sudo emerge $pkgs ;;
    macos|darwin)
      if command -v brew &>/dev/null; then
        brew install $pkgs
      elif command -v port &>/dev/null; then
        sudo port install $pkgs
      else
        die "No macOS package manager found. Install Homebrew first: https://brew.sh"
      fi ;;
    *)
      warn "Unknown distro '${DISTRO}' - install jq, chafa, and imagemagick manually" ;;
  esac
  need_cmd jq
  ok "Dependencies ready"
}

# ── Default config JSON ─────────────────────────────────────
gen_default_config() {
  cat << 'JSONCFG'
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
JSONCFG
}

# ── Embed fastfetch-config script ────────────────────────────
install_scripts() {
  mkdir -p "$BIN_DIR"

  cat > "$BIN_DIR/fastfetch-config" << 'FFSCRIPT'
#!/usr/bin/env bash
set -euo pipefail

VERSION="git-testing"
# This whole script is held together by hopes, dreams, and chewed up string.
# Idiot tax: paid in full, non-refundable.
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch"
CONFIG_FILE="$CONFIG_DIR/config.jsonc"
LOGOS_DIR="$CONFIG_DIR/logos"
BACKUP_DIR="$CONFIG_DIR/backups"
LOGOS_CACHE="$CONFIG_DIR/.logos_cache"

# ── Color Map (150+ named colors) ───────────────────────────
# Feel free to add your own!
# Color data is kept as plain "name hex" lines so it works on Linux bash AND macOS's default bash 3.2 (which has no associative arrays).
color_map() {
  cat << 'COLORS'
  red #FF0000
  darkred #8B0000
  firebrick #B22222
  indianred #CD5C5C
  lightcoral #F08080
  salmon #FA8072
  darksalmon #E9967A
  tomato #FF6347
  coral #FF7F50
  maroon #800000
  brown #A52A2A
  crimson #DC143C
  lightsalmon #FFA07A
  rosybrown #BC8F8F
  mistyrose #FFE4E1
  lavenderblush #FFF0F5
  darkorange #FF8C00
  orange #FF8000
  goldenrod #DAA520
  darkgoldenrod #B8860B
  gold #FFD700
  peachpuff #FFDAB9
  navajowhite #FFDEAD
  khaki #F0E68C
  darkkhaki #BDB76B
  bisque #FFE4C4
  blanchedalmond #FFEBCD
  papayawhip #FFEFD5
  moccasin #FFE4B5
  palegoldenrod #EEE8AA
  amber #FFBF00
  yellow #FFFF00
  lime #32CD32
  darkgreen #006400
  forestgreen #228B22
  seagreen #2E8B57
  darkseagreen #8FBC8F
  mediumseagreen #3CB371
  springgreen #00FF7F
  mediumspringgreen #00FA9A
  lawngreen #7CFC00
  chartreuse #7FFF00
  greenyellow #ADFF2F
  yellowgreen #9ACD32
  olivedrab #6B8E23
  olive #808000
  darkolivegreen #556B2F
  lightgreen #90EE90
  palegreen #98FB98
  emerald #50C878
  mint #98FF98
  mediumaquamarine #66CDAA
  aquamarine #7FFFD4
  paleturquoise #AFEEEE
  jade #00A86B
  teal #008080
  darkcyan #008B8B
  lightseagreen #20B2AA
  turquoise #40E0D0
  mediumturquoise #48D1CC
  darkturquoise #00CED1
  cyan #00FFFF
  lightcyan #E0FFFF
  azure #F0FFFF
  skobeloff #007474
  cadetblue #5F9EA0
  cerulean #007BA7
  powderblue #B0E0E6
  lightblue #ADD8E6
  skyblue #87CEEB
  lightskyblue #87CEFA
  deepskyblue #00BFFF
  dodgerblue #1E90FF
  cornflowerblue #6495ED
  royalblue #4169E1
  blue #0000FF
  mediumblue #0000CD
  darkblue #00008B
  navy #000080
  midnightblue #191970
  steelblue #4682B4
  diamond #B9F2FF
  lightsteelblue #B0C4DE
  mediumslateblue #7B68EE
  denim #1560BD
  sapphire #0F52BA
  indigo #4B0082
  lavender #E6E6FA
  thistle #D8BFD8
  plum #DDA0DD
  violet #EE82EE
  orchid #DA70D6
  mediumorchid #BA55D3
  darkorchid #9932CC
  darkviolet #9400D3
  blueviolet #8A2BE2
  mediumpurple #9370DB
  purple #BF40BF
  rebeccapurple #663399
  slateblue #6A5ACD
  darkslateblue #483D8B
  lilac #C8A2C8
  mauve #E0B0FF
  pink #FFC0CB
  hotpink #FF69B4
  deeppink #FF1493
  palevioletred #DB7093
  mediumvioletred #C71585
  ruby #E0115F
  scarlet #FF2400
  wine #722F37
  sienna #A0522D
  saddlebrown #8B4513
  chocolate #D2691E
  sandybrown #F4A460
  peru #CD853F
  tan #D2B48C
  burlywood #DEB887
  wheat #F5DEB3
  pearl #EAE0C8
  copper #B87333
  taupe #483C32
  beige #F5F5DC
  ivory #FFFFF0
  antiquewhite #FAEBD7
  linen #FAF0E6
  seashell #FFF5EE
  honeydew #F0FFF0
  oldlace #FDF5E6
  floralwhite #FFFAF0
  cornsilk #FFF8DC
  lemonchiffon #FFFACD
  lightgoldenrodyellow #FAFAD2
  silver #C0C0C0
  white #FFFFFF
  snow #FFFAFA
  whitesmoke #F5F5F5
  ghostwhite #F8F8FF
  aliceblue #F0F8FF
  gainsboro #DCDCDC
  lightgray #D3D3D3
  darkgray #A9A9A9
  gray #808080
  dimgray #696969
  darkslategray #2F4F4F
  lightslategray #778899
  charcoal #36454F
  slategray #708090
  black #000000
  magenta #FF00FF
  darkmagenta #8B008B
  nordblue #81A1C1
  nordcyan #88C0D0
  nordfrost #8FBCBB
  nordgreen #A3BE8C
  nordred #BF616A
  nordorange #D08770
  nordyellow #EBCB8B
  nordpurple #B48EAD
  catrosewater #F5E0DC
  catflamingo #F2CDCD
  catpink #F5C2E7
  catmauve #CBA6F7
  catred #F38BA8
  catpeach #FAB387
  catyellow #F9E2AF
  catgreen #A6E3A1
  catteal #94E2D5
  catsky #89DCEB
  catsapphire #74C7EC
  catblue #89B4FA
  catlavender #B4BEFE
COLORS
}

color_hex() {
  local name="$1"
  color_map | awk -v target="$name" '$1 == target { print $2; found=1; exit } END { exit !found }'
}

# ── Utility functions ────────────────────────────────────────
CLEANUP_FILES=()
_cleanup() {
  [ "${#CLEANUP_FILES[@]}" -eq 0 ] && return
  rm -f "${CLEANUP_FILES[@]}"
}
trap _cleanup EXIT

die() { echo -e "${C_RED}::${C_RST} $1" >&2; exit 1; }
need_jq() { command -v jq &>/dev/null || die "jq is required — install it with your package manager"; }

# ── Output colors ──────────────────────────────────────────────
C_RED='\033[0;31m'; C_GREEN='\033[0;32m'; C_YELLOW='\033[1;33m'
C_CYAN='\033[0;36m'; C_RST='\033[0m'
C_BOLD='\033[1m'
C_DIM='\033[2m'; C_UNDER='\033[4m'; C_REV='\033[7m'
C_CYAN_B='\033[1;36m'; C_GREEN_B='\033[1;32m'; C_MAGENTA='\033[0;35m'
C_MAGENTA_B='\033[1;35m'; C_BLUE='\033[0;34m'; C_WHITE='\033[1;37m'
C_BG_BLUE='\033[44m'; C_BG_CYAN='\033[46m'
C_RED_B='\033[1;31m'; C_YELLOW_B='\033[1;33m'
info()  { echo -e "${C_CYAN}::${C_RST} $1"; }
warn()  { echo -e "${C_YELLOW}::${C_RST} $1"; }
ok()    { echo -e "${C_GREEN}::${C_RST} $1"; }

# ── Fast Pure-Bash TUI helpers (zero subshell forks per row) ─
TUI_W=59
_TUI_BAR_D="═════════════════════════════════════════════════════════"
_TUI_BAR_S="─────────────────────────────────────────────────────────"
_VLEN=0

_vis_len() {
  local str=""
  printf -v str '%b' "$1"
  local esc=$'\033'
  while [[ "$str" =~ ${esc}\[[0-9\;]*[a-zA-Z] ]]; do
    str="${str//${BASH_REMATCH[0]}/}"
  done
  _VLEN=${#str}
}

_tui_line() {
  if [ "${1:-═}" = "─" ]; then
    printf "${C_CYAN_B}╔%s╗${C_RST}\n" "$_TUI_BAR_S"
  else
    printf "${C_CYAN_B}╔%s╗${C_RST}\n" "$_TUI_BAR_D"
  fi
}
_tui_bot() {
  if [ "${1:-═}" = "─" ]; then
    printf "${C_CYAN_B}╚%s╝${C_RST}\n" "$_TUI_BAR_S"
  else
    printf "${C_CYAN_B}╚%s╝${C_RST}\n" "$_TUI_BAR_D"
  fi
}
_tui_sep() {
  if [ "${1:-─}" = "═" ]; then
    printf "${C_CYAN_B}╠%s╣${C_RST}\n" "$_TUI_BAR_D"
  else
    printf "${C_CYAN_B}╠%s╣${C_RST}\n" "$_TUI_BAR_S"
  fi
}
_tui_row() {
  local text="$1"
  _vis_len "$text"
  local pad=$(( TUI_W - 2 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf "${C_CYAN_B}║${C_RST}%b%*s${C_CYAN_B}║${C_RST}\n" "$text" "$pad" ""
}
_tui_center() {
  local text="$1"
  _vis_len "$text"
  local inner=$(( TUI_W - 2 ))
  local lp=$(( (inner - _VLEN) / 2 ))
  [ "$lp" -lt 0 ] && lp=0
  local rp=$(( inner - _VLEN - lp ))
  [ "$rp" -lt 0 ] && rp=0
  printf "${C_CYAN_B}║${C_RST}%*s%b%*s${C_CYAN_B}║${C_RST}\n" "$lp" "" "$text" "$rp" ""
}
_gpad() {
  local vis="$1"
  _vis_len "$vis"
  local pad=$(( 56 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf "${C_CYAN_B}║${C_RST} %b%*s${C_CYAN_B}║${C_RST}\n" "$vis" "$pad" ""
}

# ── Keyboard / Arrow-Key Input Helper ────────────────────────
_KEY=""
if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then
  _ESC_TIMEOUT="0.04"
else
  _ESC_TIMEOUT="1"
fi

_read_key() {
  local k1="" k2="" k3="" k4=""
  IFS= read -rsn1 k1 </dev/tty 2>/dev/null || { _KEY="q"; return 0; }
  if [ "$k1" = $'\x1b' ]; then
    IFS= read -rsn1 -t "$_ESC_TIMEOUT" k2 </dev/tty 2>/dev/null || { _KEY="ESC"; return 0; }
    if [ "$k2" = "[" ] || [ "$k2" = "O" ]; then
      IFS= read -rsn1 -t "$_ESC_TIMEOUT" k3 </dev/tty 2>/dev/null || true
      case "$k3" in
        A) _KEY="UP"; return 0 ;;
        B) _KEY="DOWN"; return 0 ;;
        C) _KEY="RIGHT"; return 0 ;;
        D) _KEY="LEFT"; return 0 ;;
        H) _KEY="HOME"; return 0 ;;
        F) _KEY="END"; return 0 ;;
        5|6)
          IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
          [ "$k3" = "5" ] && _KEY="PGUP" || _KEY="PGDN"
          return 0 ;;
      esac
    fi
    _KEY="ESC"
    return 0
  fi
  case "$k1" in
    ""|$'\n'|$'\r') _KEY="ENTER" ;;
    $'\x7f'|$'\x08') _KEY="BACKSPACE" ;;
    *) _KEY="$k1" ;;
  esac
}

jq_apply() {
  local tmp; tmp=$(mktemp)
  CLEANUP_FILES+=("$tmp")
  jq "$@" "$CONFIG_FILE" > "$tmp" && mv "$tmp" "$CONFIG_FILE"
}

is_numeric() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

IMAGE_TYPES=(chafa chafaRaw kitty kitty-direct iterm sixel)
is_image_type() {
  local t="$1" i=""
  for i in "${IMAGE_TYPES[@]}"; do
    [ "$i" = "$t" ] && return 0
  done
  return 1
}

is_image_ext() {
  local ext="" f="$1"
  case "$f" in
    *.*) ext="${f##*.}"; ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]') ;;
  esac
  case "$ext" in
    png|jpg|jpeg|gif|bmp|webp|tiff|tif|svg) return 0 ;;
  esac
  return 1
}

in_kitty() {
  [ "${TERM_PROGRAM:-}" = "kitty" ] && return 0
  case "${TERM:-}" in *kitty*) return 0 ;; esac
  [ -n "${KITTY_WINDOW_ID:-${KITTY_PID:-}}" ] && return 0
  return 1
}

# ── Version comparison ───────────────────────────────────────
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

# ── Default config ───────────────────────────────────────────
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
  backup_config "pre-reset-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  gen_default_config > "$CONFIG_FILE"
  echo "Config reset to default (backup saved)"
}

# ── Color resolution ─────────────────────────────────────────
resolve_color() {
  local key; key=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  local v; v=$(color_hex "$key" 2>/dev/null || true)
  echo "${v:-$1}"
}

# ── Logo ─────────────────────────────────────────────────────
get_logo() { jq -r 'if (.logo.source // "") == "" then "auto" else .logo.source end' "$CONFIG_FILE"; }

_set_logo_type() {
  local t="$1"
  if [ -n "${2:-}" ]; then
    jq_apply --arg t "$t" --arg s "$2" '.logo.type = $t | .logo.source = $s'
  else
    jq_apply --arg t "$t" '.logo.type = $t'
  fi
  set_logo_fit
}

copy_logo_into_dir() {
  mkdir -p "$LOGOS_DIR"
  local src="$1" dest="$LOGOS_DIR/$(basename "$1")"
  [ -f "$src" ] || { echo "File not found: $src" >&2; return 1; }
  [ "$src" -ef "$dest" ] || cp -f "$src" "$dest" || { echo "Could not copy $src" >&2; return 1; }
  echo "$dest"
}

_set_image_type() {
  local t="$1" name="${2:-}"
  if [ "$t" = "kitty" ] || [ "$t" = "kitty-direct" ]; then
    in_kitty || warn "Kitty protocol needs a Kitty terminal — it will fall back elsewhere"
  fi
  if [ -n "$name" ]; then
    local logo_path
    logo_path=$(copy_logo_into_dir "$name") || return 1
    echo "$t image rendering enabled with image: $name"
    _set_logo_type "$t" "$logo_path"
  else
    echo "$t image rendering enabled"
    _set_logo_type "$t"
  fi
}

set_logo_type_by_ext() {
  local path="$1" label="$2" preferred="${3:-}"
  if is_image_ext "$path"; then
    [ -n "$preferred" ] || preferred="chafa"
    jq_apply --arg s "$path" --arg t "$preferred" '.logo.type = $t | .logo.source = $s'
    echo "Logo set to image ($preferred): $label"
  else
    jq_apply --arg s "$path" '.logo.type = "file" | .logo.source = $s | del(.logo.width) | del(.logo.chafa)'
    echo "Logo set to custom file: $label"
  fi
}

set_logo() {
  local name="${1:-}" preferred="${2:-}"
  [ -z "$name" ] && { echo "Canceled (no logo specified)"; return 0; }
  if [ -z "$preferred" ]; then
    if in_kitty; then preferred="kitty"; else preferred="chafa"; fi
  fi

  if [ "$name" = "auto" ]; then
    jq_apply '.logo.type = "auto" | .logo.source = "" | del(.logo.width) | del(.logo.height)'
    echo "Logo set to auto-detection"
  elif [ -f "$name" ]; then
    local logo_path
    logo_path=$(copy_logo_into_dir "$name") || return 1
    set_logo_type_by_ext "$logo_path" "$name" "$preferred"
  elif [ -f "$LOGOS_DIR/$name" ]; then
    set_logo_type_by_ext "$LOGOS_DIR/$name" "$name" "$preferred"
  else
    jq_apply --arg s "$name" '.logo.type = "builtin" | .logo.source = $s | del(.logo.width) | del(.logo.chafa)'
    echo "Logo set to built-in: $name"
  fi
  set_logo_fit
}

_measure_info_width() {
  local cols="$1" w=""
  w=$(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe 2>/dev/null \
    | sed $'s/\033\\[[0-9;]*m//g' \
    | awk 'length > max { max = length } END { print max+0 }')
  if [ -z "$w" ] || [ "$w" -lt 10 ]; then
    w=$(( cols > 80 ? cols * 45 / 100 : cols * 5 / 10 ))
  fi
  echo "$w"
}

logo_fit_dims() {
  local lines="" cols="" t="" info_width="" cw="" ch=""
  lines=$(tput lines 2>/dev/null) || return 1
  cols=$(tput cols 2>/dev/null) || return 1
  t=$(jq -r '.logo.type // "auto"' "$CONFIG_FILE")
  is_image_type "$t" || return 1

  info_width=$(_measure_info_width "$cols")

  cw=$(( cols - info_width - 4 ))
  [ "$cw" -lt 20 ] && cw=20
  if [ "$info_width" -lt $(( cols * 36 / 100 )) ]; then
    local cap=$(( cols * 6 / 10 ))
    [ "$cw" -gt "$cap" ] && cw=$cap
  fi
  [ "$cw" -gt 80 ] && cw=80
  ch=$(( lines - 12 ))
  [ "$ch" -lt 5 ] && ch=5; [ "$ch" -gt 40 ] && ch=40
  echo "$cw $ch"
}

apply_fit_dims() {
  local w="$1" h="$2" cur_dims=""
  cur_dims=$(jq -r '"\(.logo.width // "") \(.logo.height // "")"' "$CONFIG_FILE")
  [ "$cur_dims" = "$w $h" ] && return 0
  jq_apply --argjson w "$w" --argjson h "$h" \
    '.logo.width = $w | .logo.height = $h'
}

# Raw ASCII logo art for the CURRENT text logo (a file source is read directly;
# a builtin is extracted from fastfetch's own render).
logo_art_text() {
  local t="${1:-}" src="${2:-}" wi="${3:-0}" full="" wt="" wl=""
  if [ -z "$t" ]; then
    IFS=$'\t' read -r t src < <(jq -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  fi
  case "$t" in
    file|builtin) ;;
    *) return 1 ;;
  esac
  if [ -n "$src" ] && [ -f "$src" ]; then
    cat "$src" || return 1
    return 0
  fi
  full=$(fastfetch --config "$CONFIG_FILE" --pipe 2>/dev/null | sed $'s/\033\\[[0-9;]*m//g') || return 1
  if [ "$wi" -le 0 ]; then
    local info
    info=$(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe 2>/dev/null | sed $'s/\033\\[[0-9;]*m//g') || return 1
    wi=$(printf '%s\n' "$info" | awk '{ if (length($0) > m) m = length($0) } END { print m+0 }')
  fi
  wt=$(printf '%s\n' "$full" | awk '{ if (length($0) > m) m = length($0) } END { print m+0 }')
  wl=$(( wt - wi ))
  [ "$wl" -lt 2 ] && wl=2
  printf '%s\n' "$full" | awk -v c="$wl" '{ sub(/[ \t\r]+$/, ""); print substr($0, 1, c) }'
}

# If the text logo + info text would overflow the current terminal, resize the
# ASCII art down to fit and print the temp file holding the scaled copy.
scaled_logo_for_terminal() {
  local lines="" cols="" t="" src="" art="" info_width="" nw="" nh="" tw="" th="" tmp=""
  lines=$(tput lines 2>/dev/null) || return 1
  cols=$(tput cols 2>/dev/null) || return 1
  IFS=$'\t' read -r t src < <(jq -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  [ "$t" = file ] || [ "$t" = builtin ] || return 1

  info_width=$(_measure_info_width "$cols")
  art=$(logo_art_text "$t" "$src" "$info_width" 2>/dev/null) || return 1
  [ -n "$art" ] || return 1
  nw=$(printf '%s\n' "$art" | awk '{ if (length($0) > m) m = length($0) } END { print m+0 }')
  nh=$(printf '%s\n' "$art" | awk 'END { print NR }')
  [ "$nh" -eq 0 ] && return 1

  tw=$(( cols - info_width - 4 ))
  [ "$tw" -lt 2 ] && tw=2
  th=$(( lines - 15 ))
  [ "$th" -lt 4 ] && th=4

  # Downscale only when needed (never upscale), so the art stays crisp.
  [ "$tw" -ge "$nw" ] && [ "$th" -ge "$nh" ] && return 1
  tmp="${TMPDIR:-/tmp}/ff-logo-fit-${UID:-0}.txt"
  printf '%s\n' "$art" | awk -v tw="$tw" -v th="$th" '
    {
      lines[NR] = $0
      if (length($0) > nw) nw = length($0)
    }
    END {
      n = NR; if (n < 1) exit 0
      sx = nw / tw; sy = n / th
      for (r = 0; r < th; r++) {
        src = int(r * sy); if (src >= n) src = n - 1
        L = lines[src + 1]; out = ""
        for (c = 0; c < tw; c++) {
          sc = int(c * sx)
          out = out (sc < length(L) ? substr(L, sc + 1, 1) : " ")
        }
        sub(/[ \t]+$/, "", out)
        print out
      }
    }' > "$tmp"
  echo "$tmp"
}

set_logo_fit() {
  local t="" dims="" cw="" ch=""
  t=$(jq -r '.logo.type // "auto"' "$CONFIG_FILE")
  if is_image_type "$t"; then
    dims=$(logo_fit_dims 2>/dev/null || true)
    [ -z "$dims" ] && return 0
    read -r cw ch <<< "$dims"
    apply_fit_dims "$cw" "$ch"
    echo "  Fit: ${t} ${cw}x${ch} @ $(tput cols 2>/dev/null || echo 80)x$(tput lines 2>/dev/null || echo 40) term"
  else
    echo "  Text logos auto-resize to fit the terminal on every run."
  fi
}

auto_fit_and_run() {
  local t="" dims="" cw="" ch="" scaled=""
  if [ -t 1 ]; then
    t=$(jq -r '.logo.type // "auto"' "$CONFIG_FILE")
    if is_image_type "$t"; then
      dims=$(logo_fit_dims 2>/dev/null || true)
      if [ -n "$dims" ]; then
        read -r cw ch <<< "$dims"
        apply_fit_dims "$cw" "$ch"
      fi
    elif [ "$t" = file ] || [ "$t" = builtin ]; then
      scaled=$(scaled_logo_for_terminal 2>/dev/null || true)
    fi
  fi
  if [ -n "$scaled" ] && [ -f "$scaled" ]; then
    exec fastfetch --logo-type file --logo "$scaled" "$@"
  fi
  exec fastfetch "$@"
}

is_current_image_type() {
  local t; t=$(jq -r '.logo.type // "auto"' "$CONFIG_FILE")
  is_image_type "$t"
}

logo_width() {
  case "${1:-}" in
    "")
      echo "Current logo width: $(jq -r '.logo.width // "auto"' "$CONFIG_FILE")"
      return 0 ;;
    auto|reset|clear)
      jq_apply 'del(.logo.width)'
      echo "Logo width set to auto" ;;
    *)
      is_numeric "$1" || { echo "Error: width must be a positive integer or 'auto'"; return 1; }
      if is_current_image_type; then
        jq_apply --argjson w "$1" '.logo.width = $w | del(.logo.height)'
      else
        jq_apply --argjson w "$1" '.logo.width = $w'
      fi
      echo "Logo width set to ${1}" ;;
  esac
}

logo_height() {
  case "${1:-}" in
    "")
      echo "Current logo height: $(jq -r '.logo.height // "auto"' "$CONFIG_FILE")"
      return 0 ;;
    auto|reset|clear)
      jq_apply 'del(.logo.height)'
      echo "Logo height set to auto" ;;
    *)
      is_numeric "$1" || { echo "Error: height must be a positive integer or 'auto'"; return 1; }
      if is_current_image_type; then
        jq_apply --argjson h "$1" '.logo.height = $h | del(.logo.width)'
      else
        jq_apply --argjson h "$1" '.logo.height = $h'
      fi
      echo "Logo height set to ${1}" ;;
  esac
}

set_logo_size() {
  local w h
  case "${1:-}" in
    auto|reset|clear|"")
      jq_apply 'del(.logo.width, .logo.height)'
      echo "Logo size set to auto"
      return 0 ;;
  esac
  case "$1" in
    *[xX×]*)
      w="${1%%[xX×]*}"; h="${1#*[xX×]}" ;;
    *)
      w="$1"; h="${2:-}" ;;
  esac
  if is_numeric "$w" && is_numeric "$h"; then
    jq_apply --argjson w "$w" --argjson h "$h" '.logo.width = $w | .logo.height = $h'
    echo "Logo size set to ${w}x${h} cells"
  else
    echo "Error: expected <width>x<height> (e.g. 40x16) or 'auto'"
    return 1
  fi
}

# ── Image rendering (chafa / kitty) ─────────────────────────
get_kitty() {
  local t; t=$(jq -r '.logo.type // "auto"' "$CONFIG_FILE")
  case "$t" in
    kitty|kitty-direct) echo "enabled ($t)";;
    *) echo "disabled";;
  esac
}

get_image() {
  local t; t=$(jq -r '.logo.type // "auto"' "$CONFIG_FILE")
  if is_image_type "$t"; then echo "enabled ($t)"; else echo "disabled"; fi
}

set_chafa() {
  local mode="$1" name="${2:-}"
  case "$mode" in
    on|enable|chafa)    _set_image_type chafa "$name" ;;
    raw|chafaRaw)       _set_image_type chafaRaw "$name" ;;
    off|disable|auto)
      jq_apply '.logo.type = "auto" | .logo.source = "" | del(.logo.width) | del(.logo.chafa) | del(.logo.height)'
      echo "Image rendering disabled (logo type set to auto)" ;;
    *)
      echo "Unknown mode: $mode" ;;
  esac
}

set_kitty() {
  local mode="$1" name="${2:-}"
  case "$mode" in
    on|enable|kitty)      _set_image_type kitty "$name" ;;
    direct|kitty-direct)  _set_image_type kitty-direct "$name" ;;
    off|disable|auto)     set_chafa off ;;
    *)
      echo "Unknown mode: $mode" ;;
  esac
}

FF_IS_IMAGE=0
auto_image() {
  local t
  t=$(jq -r '.logo.type // "auto"' "$CONFIG_FILE")
  FF_IS_IMAGE=0
  is_image_type "$t" && FF_IS_IMAGE=1 || true
}

auto_logo_mode() {
  local src="" t=""
  IFS=$'\t' read -r t src < <(jq -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  if [ -n "$src" ] && [ ! -f "$src" ] && [ -f "$LOGOS_DIR/$(basename "$src")" ]; then
    src="$LOGOS_DIR/$(basename "$src")"
  fi
  if [ -n "$src" ] && [ -f "$src" ] && is_image_ext "$src"; then
    if in_kitty; then
      case "$t" in kitty|kitty-direct) return 0 ;; esac
      jq_apply '.logo.type = "kitty"'
    else
      case "$t" in chafa|chafaRaw) return 0 ;; esac
      jq_apply '.logo.type = "chafa"'
    fi
  else
    case "$t" in auto|builtin|file) return 0 ;; esac
    jq_apply '.logo.type = "auto" | del(.logo.width) | del(.logo.chafa)'
  fi
}

# ── OS Name ──────────────────────────────────────────────────
get_osname() {
  local val
  val=$(jq -r '.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS") | .format // ""' "$CONFIG_FILE")
  [ -z "$val" ] && echo "auto" || echo "$val"
}

set_osname_random() {
  local distros=(
    "Arch Linux" "Debian" "Fedora" "Ubuntu" "Gentoo" "openSUSE"
    "Manjaro" "Pop!_OS" "NixOS" "Guix System" "Void Linux" "Slackware" "Alpine"
    "Artix" "Garuda" "EndeavourOS" "Solus" "Mint" "Zorin"
    "Kali Linux" "Parrot OS" "Deepin" "Elementary" "Red Hat"
    "CentOS" "Rocky Linux" "AlmaLinux" "Mageia" "Oracle Linux"
    "Amazon Linux" "Clear Linux" "openEuler" "Fedora Silverblue"
    "KDE neon" "Tails" "Qubes OS" "ArchBang" "LFS" "Linux From Scratch" "TempleOS"
    "Bedrock" "ChromeOS" "Android" "SteamOS" "Proxmox"
    "MX Linux" "antiX" "Puppy Linux" "Tiny Core" "Knoppix"
    "Nobara" "Bazzite" "ChimeraOS" "Vanilla OS" "Rhino Linux"
    "Ultramarine" "Crystal Linux" "PCLinuxOS" "Q4OS" "Bodhi Linux"
    "OpenMandriva" "ALT Linux" "ROSA" "Simply Linux" "Tuxedo OS"
    "LMDE" "Whonix" "Endless OS" "postmarketOS" "Mobian"
    "macOS" "macOS Sequoia" "macOS Sonoma" "macOS Ventura"
    "Windows 11" "Windows 10" "Windows 7" "Windows XP"
    "Windows 98" "Windows 95" "Windows 3.1"
    "FreeBSD" "OpenBSD" "NetBSD" "DragonFly BSD" "TrueNAS"
    "GhostBSD" "MidnightBSD" "NomadBSD"
    "HolyOS" "SerenityOS" "Haiku" "ReactOS" "SkyOS"
    "Solaris" "OpenIndiana" "illumos" "AIX" "HP-UX"
    "Plan 9" "9front" "Inferno" "Redox OS" "TOPS-20"
    "Red Star OS" "Collapse OS" "MenuetOS" "KolibriOS" "Visopsys"
    "RISC OS" "AmigaOS" "AROS" "MorphOS" "OS/2"
    "eComStation" "BeOS" "Zeta" "Palm OS" "Symbian"
    "Fuchsia" "PureOS" "Raspberry Pi OS" "DietPi" "Ubuntu Core"
    "OpenWrt" "DD-WRT" "pfSense" "OPNsense" "Smoothwall"
    "Devuan" "SparkyLinux" "Peppermint" "Lubuntu"
    "Xubuntu" "Kubuntu" "Ubuntu MATE" "Ubuntu Budgie" "Ubuntu Studio"
    "KaOS" "Feren OS" "Netrunner" "Nitrux" "Mabox"
    "ArcoLinux" "CachyOS" "RebornOS" "ArchLabs" "Antergos"
    "Funtoo" "Calculate" "Sabayon" "Pentoo" "Gentoox"
  )
  local count=${#distros[@]}
  local pick=$(( RANDOM % count ))
  local name="${distros[$pick]}"
  echo "Picked: $name"
  set_osname "$name"
}

set_osname() {
  local name="${1:-}"
  [ -z "$name" ] && { echo "Canceled (no OS name specified)"; return 0; }
  if [ "$name" = "auto" ]; then
    jq_apply '
      ([.modules | to_entries[] | select(.value | type == "object") | select(.value.type == "custom" and .value.key == "OS") | .key] | first) as $idx |
      if $idx then .modules[$idx] = {type: "os", keyIcon: "\uf17c"} else . end
    '
    echo "OS name set to auto-detection"
  else
    local has_custom
    has_custom=$(jq '[.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS")] | length' "$CONFIG_FILE")
    if [ "$has_custom" -gt 0 ]; then
      jq_apply --arg n "$name" '(.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS") | .format) = $n'
    else
      jq_apply --arg n "$name" '
        ([.modules | to_entries[] | select(.value | if type == "string" then . == "os" else .type == "os" end) | .key] | first) as $idx |
        if $idx then .modules[$idx] = {type: "custom", key: "OS", format: $n}
        else .modules += [{type: "custom", key: "OS", format: $n}] end
      '
    fi
    echo "OS name set to: $name"
  fi
}

# ── Logo Colors ──────────────────────────────────────────────
get_colors() {
  jq -r '(.logo.color // {}) | to_entries[] | select(.value != "") | "\(.key): \(.value)"' "$CONFIG_FILE" 2>/dev/null || true
}

set_color() {
  local slot="${1:-}" raw_c="${2:-}"
  [ -z "$slot" ] || [ -z "$raw_c" ] && { echo "Usage: fastfetch-config color <slot(1-9)> <color>" >&2; return 1; }
  local color_val; color_val=$(resolve_color "$raw_c")
  case "$slot" in
    ''|*[!0-9]*) echo "Warning: slot '$slot' is not a number" >&2; return 1 ;;
    *) if [ "$slot" -lt 1 ] || [ "$slot" -gt 9 ] 2>/dev/null; then
         echo "Warning: slot '$slot' is outside the typical 1-9 range" >&2
       fi ;;
  esac
  jq_apply --arg c "$color_val" --arg s "$slot" \
    '.logo.color = ((.logo.color // {}) + {($s): $c})'
  echo "Logo color $slot set to: $color_val"
}

apply_color_theme() {
  local theme="${1:-}"
  case "$theme" in
    nord)
      jq_apply '.logo.color = {"1":"#88C0D0","2":"#81A1C1","3":"#5E81AC","4":"#8FBCBB","5":"#A3BE8C","6":"#B48EAD"}' ;;
    catppuccin|mocha)
      jq_apply '.logo.color = {"1":"#CBA6F7","2":"#89B4FA","3":"#94E2D5","4":"#F5C2E7","5":"#FAB387","6":"#A6E3A1"}' ;;
    matrix|hacker)
      jq_apply '.logo.color = {"1":"#00FF7F","2":"#32CD32","3":"#228B22","4":"#006400","5":"#7CFC00"}' ;;
    sunset|fire)
      jq_apply '.logo.color = {"1":"#FF6347","2":"#FF8C00","3":"#FFD700","4":"#DC143C","5":"#FF1493"}' ;;
    ocean|cyan)
      jq_apply '.logo.color = {"1":"#00FFFF","2":"#00BFFF","3":"#1E90FF","4":"#40E0D0","5":"#4169E1"}' ;;
    *)
      echo "Unknown color theme: $theme (available: nord, catppuccin, matrix, sunset, ocean)"
      return 1 ;;
  esac
  echo "Applied logo color theme: $theme"
}

reset_colors() { jq_apply '.logo.color = {}'; echo "All logo color overrides cleared"; }

list_color_names() {
  color_map | awk '{print $1}' | sort
}

search_colors() {
  local term="$1"
  local matches
  matches=$(color_map | awk -v t="$term" 'BEGIN { IGNORECASE=1 } index(tolower($1), tolower(t)) > 0 { printf "  %-22s %s\n", $1, $2 }')
  if [ -n "$matches" ]; then
    echo "$matches"
  else
    echo "No colors matching '$term'"
  fi
}

# ── Modules ──────────────────────────────────────────────────
get_default_pos() {
  case "$1" in
    title) echo 0 ;; separator) echo 1 ;; os) echo 2 ;; host) echo 3 ;;
    kernel) echo 4 ;; uptime) echo 5 ;; packages) echo 6 ;; shell) echo 7 ;;
    de) echo 8 ;; wm) echo 9 ;; cpu) echo 10 ;; memory) echo 11 ;;
    swap) echo 12 ;; gpu) echo 13 ;; disk) echo 14 ;; locale) echo 15 ;;
    break) echo 16 ;; colors) echo 17 ;;
    *) echo -1 ;;
  esac
}

list_modules() {
  jq -r '.modules[] | if type == "object" then (if .type == "custom" and .key == "OS" then "os" else .type end) else . end' "$CONFIG_FILE"
}
show_module() {
  jq --arg n "$1" '.modules[] | select(if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)' "$CONFIG_FILE"
}
module_exists() {
  jq -r --arg n "$1" '[.modules[] | select(if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)] | length' "$CONFIG_FILE"
}

add_module() {
  local name="${1:-}"
  [ -z "$name" ] && return 0
  [ "$(module_exists "$name")" -gt 0 ] && { echo "Module '$name' already exists"; return 0; }
  local pos; pos=$(get_default_pos "$name")
  if [ "$pos" -ge 0 ]; then
    if [ "$name" = "disk" ]; then
      jq_apply --arg n "$name" --argjson p "$pos" '.modules = (.modules[:$p] + [{type: $n, folders: "/"}] + .modules[$p:])'
    elif [ "$name" = "os" ]; then
      jq_apply --argjson p "$pos" '.modules = (.modules[:$p] + [{type: "os", keyIcon: "\uf17c"}] + .modules[$p:])'
    else
      jq_apply --arg n "$name" --argjson p "$pos" '.modules = (.modules[:$p] + [$n] + .modules[$p:])'
    fi
  else
    [ "$name" = "disk" ] && jq_apply --arg n "$name" '.modules += [{type: $n, folders: "/"}]' \
      || jq_apply --arg n "$name" '.modules += [$n]'
  fi
  echo "Added module: $name"
}

remove_module() {
  local name="${1:-}"
  [ -z "$name" ] && return 0
  [ "$(module_exists "$name")" -eq 0 ] && { echo "Module '$name' not found"; return 0; }
  jq_apply --arg n "$name" '.modules = [.modules[] | select(if type == "string" then . != $n elif ($n == "os" and .type == "custom" and .key == "OS") then false else .type != $n end)]'
  echo "Removed module: $name"
}

set_module() {
  local name="$1" key="$2" value="$3"
  local is_string
  is_string=$(jq -r --arg n "$name" '[.modules[] | select(type == "string" and . == $n)] | length' "$CONFIG_FILE")
  if [ "$is_string" -gt 0 ]; then
    jq_apply --arg n "$name" --arg k "$key" --arg v "$value" '
      (.modules | to_entries[] | select(.value == $n)) as $e |
      .modules[$e.key] = {type: $n, ($k): $v}
    '
  else
    local is_obj
    is_obj=$(jq -r --arg n "$name" '[.modules[] | select(type == "object") | select(.type == $n)] | length' "$CONFIG_FILE")
    [ "$is_obj" -eq 0 ] && { echo "Module '$name' not found"; return 0; }
    jq_apply --arg n "$name" --arg k "$key" --arg v "$value" \
      '(.modules[] | select(type == "object") | select(.type == $n))[$k] = $v'
  fi
  echo "Set $name.$key = $value"
}

reset_module() {
  local name="${1:-}"
  [ -z "$name" ] && return 0
  [ "$(module_exists "$name")" -eq 0 ] && { echo "Module '$name' not found"; return 0; }
  jq_apply --arg n "$name" '
    (.modules | to_entries[] | select(.value | if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)) as $e |
    .modules[$e.key] = (
      if $n == "os" then {type: "os", keyIcon: "\uf17c"}
      elif $n == "disk" then {type: "disk", folders: "/"}
      else $n
      end
    )
  '
  echo "Reset '$name' to default"
}

move_module() {
  local name="${1:-}" new_pos="${2:-}"
  [ -z "$name" ] || [ -z "$new_pos" ] && return 0
  is_numeric "$new_pos" || { echo "Position must be a positive integer"; return 0; }
  [ "$(module_exists "$name")" -eq 0 ] && { echo "Module '$name' not found"; return 0; }
  local total; total=$(jq '.modules | length' "$CONFIG_FILE")
  [ "$new_pos" -lt 1 ] || [ "$new_pos" -gt "$total" ] && { echo "Position must be between 1 and $total"; return 0; }
  local idx=$((new_pos - 1))
  jq_apply --arg n "$name" --argjson p "$idx" '
    (.modules | to_entries[] | select(.value | if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)) as $e |
    .modules = (.modules[:$e.key] + .modules[$e.key+1:]) |
    .modules = (.modules[:$p] + [$e.value] + .modules[$p:])
  '
  echo "Moved '$name' to position $new_pos"
}

toggle_module() {
  local name="$1"
  if [ "$(module_exists "$name")" -gt 0 ]; then
    remove_module "$name"
  else
    add_module "$name"
  fi
}

# ── Module presets ───────────────────────────────────────────
preset_modules() {
  case "$1" in
    default) gen_default_config | jq -c '.modules' ;;
    minimal)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","shell","cpu","memory","break","colors"]' ;;
    neofetch)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","packages","shell","display","de","wm","wmtheme","theme","icons","terminal","termfont","cpu","gpu","memory","break","colors"]' ;;
    hardware)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","board","bios","kernel","cpu","gpu","vulkan","memory","swap",{"type":"disk","folders":"/"},"battery","power","break","colors"]' ;;
    full)
      printf '%s' '[
        "title","separator",{"type":"os","keyIcon":"\uf17c"},
        "host","board","bios","chassis","kernel","bootmgr","version","uptime",
        "packages","shell","terminal","termfont","font","cursor",
        "de","wm","theme","icons",
        "cpu","gpu","vulkan","opengl","opencl","memory","swap",
        {"type":"disk","folders":"/"},"physicaldisk",
        "localip","wifi","bluetooth","battery","power","camera","sound","player",
        "loadavg","processes","users","datetime","locale","weather",
        "break","colors"
      ]' ;;
    *) return 1 ;;
  esac
}

apply_preset() {
  local name="${1:-}" mods count
  case "$name" in
    default|minimal|neofetch|hardware|full) ;;
    "") echo "Usage: fastfetch-config preset <default|minimal|neofetch|hardware|full>"; return 1 ;;
    *) echo "Unknown preset: $name"; echo "Presets: default, minimal, neofetch, hardware, full"; return 1 ;;
  esac
  mods=$(preset_modules "$name")
  [ -n "$mods" ] || { echo "Couldn't build the '$name' preset"; return 1; }
  count=$(printf '%s' "$mods" | jq 'length')
  backup_config "pre-preset-$name-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  jq_apply --argjson m "$mods" '.modules = $m'
  echo "Applied '$name' preset ($count modules, backup saved)"
}

show_diag() {
  local r=""; r="$r$(command -v jq &>/dev/null && echo "jq: $(jq --version 2>/dev/null || echo '?')" || echo "jq: NOT FOUND")"
  r="$r\nfastfetch: $(fastfetch --version 2>/dev/null || echo 'NOT FOUND')"
  r="$r\nConfig: $CONFIG_FILE ($([ -f "$CONFIG_FILE" ] && echo 'exists' || echo 'MISSING'))"
  r="$r\nLogos: $LOGOS_DIR ($([ -d "$LOGOS_DIR" ] && echo "$(ls "$LOGOS_DIR" 2>/dev/null | wc -l) files" || echo 'MISSING'))"
  r="$r\nBackups: $BACKUP_DIR ($([ -d "$BACKUP_DIR" ] && echo "$(ls "$BACKUP_DIR" 2>/dev/null | wc -l) files" || echo 'MISSING'))"
  r="$r\nShell: ${SHELL:-?} / Terminal: ${TERM:-?}"
  if command -v jq &>/dev/null && [ -f "$CONFIG_FILE" ]; then
    r="$r\nCurrent logo: $(get_logo)"
    r="$r\nCurrent OS name: $(get_osname)"
    r="$r\nImage: $(get_image)"
    r="$r\nModules: $(list_modules | tr '\n' ' ')"
  fi
  echo -e "$r"
}

# ── Backup / Restore ─────────────────────────────────────────
backup_config() {
  local name="${1:-}"
  mkdir -p "$BACKUP_DIR"
  [ -z "$name" ] && name="backup-$(date +%Y%m%d-%H%M%S)"
  local dest="$BACKUP_DIR/$name.jsonc"
  if [ -f "$dest" ]; then
    echo -n "Backup '$name' already exists. Overwrite? (y/N): "
    local ans=""
    read -r ans </dev/tty 2>/dev/null || { echo "Non-interactive shell — aborting"; return 0; }
    [ "$ans" != "y" ] && [ "$ans" != "Y" ] && { echo "Canceled"; return 0; }
  fi
  cp "$CONFIG_FILE" "$dest"
  echo "Backup saved: $dest"
}

stat_mtime() {
  if stat -c %Y "$1" >/dev/null 2>&1; then
    stat -c %Y "$1"
  else
    stat -f %m "$1" 2>/dev/null || echo 0
  fi
}
stat_mtime_str() {
  if stat -c "%y" "$1" >/dev/null 2>&1; then
    stat -c "%y" "$1" | cut -d. -f1
  else
    stat -f "%Sm" "$1" 2>/dev/null || echo "unknown"
  fi
}

list_backups() {
  mkdir -p "$BACKUP_DIR"
  shopt -s nullglob; local files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
  [ ${#files[@]} -eq 0 ] && { echo "No backups found in $BACKUP_DIR"; return 0; }
  echo "Available backups:"
  local idx=1
  for f in "${files[@]}"; do
    local bname; bname=$(basename "$f" .jsonc)
    local bdate; bdate=$(stat_mtime_str "$f")
    printf "  %2d) %-32s (%s)\n" "$idx" "$bname" "$bdate"
    idx=$((idx + 1))
  done
}

restore_config() {
  local name="${1:-}"
  [ -z "$name" ] && { echo "Canceled (no backup name specified)"; return 0; }
  local src="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$src" ] && { echo "Backup '$name' not found"; echo "Use 'ff backup list' to see available backups"; return 0; }
  cp "$src" "$CONFIG_FILE"
  echo "Restored backup: $name"
}

remove_backup() {
  local name="${1:-}"
  [ -z "$name" ] && { echo "Usage: fastfetch-config backup remove <name>"; return 0; }
  local file="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$file" ] && { echo "Backup '$name' not found"; return 0; }
  rm "$file"
  echo "Removed backup: $name"
}

# ── Clean old backups ─────────────────────────────────────────
clean_backups() {
  local days="${1:-30}"
  mkdir -p "$BACKUP_DIR"
  shopt -s nullglob; local files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
  [ ${#files[@]} -eq 0 ] && { echo "No backups to clean"; return 0; }
  local now; now=$(date +%s)
  local cutoff=$(( now - days * 86400 ))
  local removed=0
  for f in "${files[@]}"; do
    local mtime; mtime=$(stat_mtime "$f")
    if [ "$mtime" -gt 0 ] && [ "$mtime" -lt "$cutoff" ]; then
      rm "$f"
      removed=$((removed + 1))
    fi
  done
  [ "$removed" -gt 0 ] && echo "Cleaned $removed backup(s) older than $days days" || echo "No backups older than $days days"
}

# ── Config diff (compatible with Bash 3.2+ on macOS/Linux) ──
diff_config() {
  local name="${1:-}"
  if [ -z "$name" ]; then
    local last
    mkdir -p "$BACKUP_DIR"
    shopt -s nullglob; local files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
    [ ${#files[@]} -eq 0 ] && { echo "No backups available for diff"; return 0; }
    last="${files[${#files[@]}-1]}"
    name=$(basename "$last" .jsonc)
  fi
  local src="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$src" ] && { echo "Backup '$name' not found"; return 0; }
  if command -v diff &>/dev/null; then
    diff --color=auto -u "$src" "$CONFIG_FILE" || true
  else
    echo "diff not found — install diffutils to see a proper diff"
    echo "--- $name -------------------------------------------------------------------------"
    cat "$src"
    echo
    echo "+++ current ---------------------------------------------------------------------"
    cat "$CONFIG_FILE"
  fi
}

# ── Quick stats ────────────────────────────────────────────────
show_stats() {
  local logo_type="" logo_src=""
  IFS=$'\t' read -r logo_type logo_src < <(jq -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  local img_mode=""; is_image_type "$logo_type" && img_mode=" ($logo_type)" || true
  echo -e "${C_BOLD}System info:${C_RST}"
  if command -v fastfetch &>/dev/null; then
    fastfetch --logo-type none --pipe 2>/dev/null | head -12 || echo "  (fastfetch unavailable)"
  fi
  echo
  echo -e "${C_BOLD}Config:${C_RST}"
  echo "  Version:    $VERSION"
  echo "  Config:     $CONFIG_FILE"
  echo "  Logo:       ${logo_src:-auto}${img_mode}"
  echo "  OS name:    $(get_osname)"
  local mod_count; mod_count=$(list_modules | wc -l | tr -d '[:space:]')
  echo "  Modules:    $mod_count"
  local bak_count=0
  mkdir -p "$BACKUP_DIR"
  shopt -s nullglob; local baks=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
  bak_count=${#baks[@]}
  echo "  Backups:    $bak_count"
}

# ── Search config ──────────────────────────────────────────────
search_config() {
  local term="${1:-}"
  [ -z "$term" ] && { echo "Usage: fastfetch-config search <term>"; return 0; }
  local found=0
  echo -e "${C_BOLD}Matching modules:${C_RST}"
  shopt -s nocasematch
  while IFS= read -r mod; do
    if [[ "$mod" == *"$term"* ]]; then
      echo "  $mod"; found=1
    fi
  done < <(list_modules)
  local cols; cols=$(get_colors 2>/dev/null || true)
  if [ -n "$cols" ]; then
    echo -e "${C_BOLD}Matching colors:${C_RST}"
    while IFS= read -r c; do
      if [[ "$c" == *"$term"* ]]; then
        echo "  $c"; found=1
      fi
    done <<< "$cols"
  fi
  shopt -u nocasematch
  if [ "$found" -eq 0 ]; then
    echo "  No matches found"
  fi
}

# ── Self-update ──────────────────────────────────────────────
self_update() {
  local mode="${1:-}" target="${2:-}"
  local URL_BASE="https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main"
  local STABLE_SCRIPT="$URL_BASE/install-ff.sh"
  local TESTING_SCRIPT="$URL_BASE/install-ff-testing.sh"
  local VERSION_FILE="$URL_BASE/autoupdate_latestversion"

  do_install() {
    local url="$1"
    bash <(curl -sL "$url") -nodelete
  }

  if [ "$target" = "testing" ]; then
    if [ "$mode" = "check" ]; then
      echo "The testing build is always the newest and is installed with:"
      echo "  bash <(curl -sL $TESTING_SCRIPT)"
      return 0
    fi
    echo "Installing the latest testing build..."
    do_install "$TESTING_SCRIPT"
    return 0
  fi

  if [ "$VERSION" = "git-testing" ]; then
    if [ "$mode" = "check" ]; then
      echo "You're on the testing build, which is always the newest."
      echo "Run 'ff update' to install the latest stable build."
      return 0
    fi
    echo "Installing the latest stable build..."
    do_install "$STABLE_SCRIPT"
    return 0
  fi

  echo "Checking for updates..."
  local remote_version
  remote_version=$(curl -sL --connect-timeout 5 --max-time 10 "$VERSION_FILE" 2>/dev/null | tr -d '[:space:]' || true)
  [ -z "$remote_version" ] && { echo "Failed to reach GitHub. Check your internet connection."; return 0; }
  echo "Current: $VERSION"
  echo "Remote:  $remote_version"

  if ! version_lt "$VERSION" "$remote_version"; then
    if version_lt "$remote_version" "$VERSION"; then
      echo "You're up to date! In fact, you're so up to date that you're either aaronYTDev or some other developer (Most likely Madrinth)! Hip, Hip, Hooray!"
    else
      echo "You're up to date! Hip, Hip, Hooray!"
    fi
    return 0
  fi

  [ "$mode" = "check" ] && { echo "Update available ($remote_version)! Run 'ff update' to install."; return 0; }

  local ans="y"
  read -r -p "Continue with update? (Y/n): " ans </dev/tty 2>/dev/null || ans="y"
  case "$ans" in n|N|no) echo "Update canceled."; return 0 ;; esac
  echo; echo "Downloading update..."
  do_install "$STABLE_SCRIPT"
  ok "fastfetch-config updated to $remote_version"
}

check_update_quiet() {
  [ "$VERSION" = "git-testing" ] && return 0
  mkdir -p "$BACKUP_DIR"
  local cache_file="$BACKUP_DIR/.update_check" remote_version
  if [ -f "$cache_file" ]; then
    local age=$(( $(date +%s) - $(stat_mtime "$cache_file") ))
    [ "$age" -lt 86400 ] && return 0
  fi
  remote_version=$(curl -sL --connect-timeout 3 --max-time 4 \
    "https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/autoupdate_latestversion" 2>/dev/null \
    | tr -d '[:space:]' || true)
  [ -z "$remote_version" ] && { rm -f "$cache_file"; return 0; }
  echo "$remote_version" > "$cache_file"
  if version_lt "$VERSION" "$remote_version"; then
    echo "[update] Version $remote_version available! Run 'ff update' to install the latest build."
  fi
}

# ── Logo preview / export / import ──────────────────────────
preview_logo() {
  auto_logo_mode
  local t; t=$(jq -r '.logo.type // "auto"' "$CONFIG_FILE")
  echo "Logo type: $t"
  echo "Source: $(get_logo)"
  echo "Logo dir: $LOGOS_DIR"
  if is_image_type "$t"; then
    local w h
    w=$(jq -r '.logo.width // "auto"' "$CONFIG_FILE")
    h=$(jq -r '.logo.height // "auto"' "$CONFIG_FILE")
    echo "Dimensions: ${w}x${h}"
    if [ "$t" = "kitty" ] || [ "$t" = "kitty-direct" ]; then
      in_kitty && echo "Terminal: runs natively in Kitty" || echo "Terminal: not Kitty — image may not display"
    fi
  fi
}

export_config() {
  local file="${1:-fastfetch-config-export-$(date +%Y%m%d).jsonc}"
  cp "$CONFIG_FILE" "$file"
  echo "Config exported to $file"
}

import_config() {
  local file="${1:-}"
  [ ! -f "$file" ] && { echo "File not found: $file"; return 0; }
  backup_config "pre-import-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  cp "$file" "$CONFIG_FILE"
  echo "Config imported from $file (backup saved)"
}

# ── Doctor ──────────────────────────────────────────────────
doctor() {
  echo "Checking fastfetch-config setup..."
  local issues=0
  command -v jq &>/dev/null && echo "  [OK] jq found ($(jq --version 2>/dev/null || echo 'ok'))" \
    || { echo "  [FAIL] jq not found"; issues=$((issues+1)); }
  command -v fastfetch &>/dev/null && echo "  [OK] fastfetch found ($(fastfetch --version 2>/dev/null | head -n 1 || echo 'ok'))" \
    || { echo "  [FAIL] fastfetch not found"; issues=$((issues+1)); }
  command -v chafa &>/dev/null && echo "  [OK] chafa found (image rendering ready)" \
    || echo "  [WARN] chafa not found (optional, needed for non-Kitty image logos)"
  if [ -f "$CONFIG_FILE" ]; then
    jq . "$CONFIG_FILE" &>/dev/null && echo "  [OK] Config file is valid JSON" \
      || { echo "  [FAIL] Config file is not valid JSON"; issues=$((issues+1)); }
  else echo "  [FAIL] Config file not found at $CONFIG_FILE"; issues=$((issues+1)); fi
  [ -d "$LOGOS_DIR" ] && echo "  [OK] Logos directory exists" || echo "  [WARN] Logos directory missing"
  [ -d "$BACKUP_DIR" ] && echo "  [OK] Backup directory exists" || echo "  [WARN] Backup directory missing"
  [ "$issues" -eq 0 ] && echo "All good!" || echo "$issues issue(s) found"
}

# ── Install custom logos ──────────────────────────────────────
install_custom_logos() {
  mkdir -p "$LOGOS_DIR"

  cat > "$LOGOS_DIR/dragon" << 'LOGO'
                ___====-_  _-====___
           _--^^^#####//      \\#####^^^--_
        _-^##########// (    ) \\##########^-
       -############//  |\^^/|  \\############-
     _/############//   (@::@)   \\############\_
    /#############((     \\//     ))#############\
   -###############\\    (oo)    //###############-
  -#################\\  / VV \  //#################-
 -###################\\/      \//###################-
_#/|##########/\######(   /\   )######/\##########|\#_
|/ |#/\#/\#/\/  \#/\##\  |  |  /##/\#/  \/\#/\#/\#| \|
`  |/  V  V  `   V  \#\| |  | |/#/  V   '  V  V  \|  '
   `   `  `      `   / | |  | | \   '      '  '   '
                    (  | |  | |  )
                   __\ | |  | | /__
                  (vvv(VVV)(VVV)vvv)
LOGO

  cat > "$LOGOS_DIR/sword" << 'LOGO'
      /| ________________
O|===|* >________________>
      \|
LOGO

  cat > "$LOGOS_DIR/robot" << 'LOGO'
      \_/
     (* *)
    __)#(__
   ( )...( )(_)
   || |_| ||//
>==() | | ()/
    _(___)_
   [-]   [-]MJP
LOGO

  cat > "$LOGOS_DIR/cat" << 'LOGO'
 /\_/\
( o.o )
 > ^ <
LOGO

  cat > "$LOGOS_DIR/pacman" << 'LOGO'
 __        ___
/ o\      /o o\
|   <      |   |
 \__/      |,,,|
LOGO

  cat > "$LOGOS_DIR/dog" << 'LOGO'
            __
      (___()'`;
      /,    /`
jgs   \\"--\\
LOGO

  cat > "$LOGOS_DIR/bear" << 'LOGO'
 __         __
/  \.-"""-./  \
\    -   -    /
 |   o   o   |
 \  .-'''-.  /
  '-\__Y__/-'
     `---`
LOGO

  cat > "$LOGOS_DIR/wolf" << 'LOGO'
                    .
                   / V\
                 / `  /
                <<   |
                /    |
              /      |
            /        |
          /    \  \ /
         (      ) | |
 ________|   _/_  | |
<__________\______)\__)
LOGO
  ok "Custom logos installed in $LOGOS_DIR"
}

# ── Shell completions ────────────────────────────────────────
print_completions() {
  local shell="${1:-}"
  case "$shell" in
    bash)
      cat <<'EOF'
# ff completions for bash. Load it with:
#   eval "$(ff completions bash)"
# or source it from your bashrc.
_ff_complete() {
  local cur prev
  cur="${COMP_WORDS[COMP_CWORD]}"
  prev="${COMP_WORDS[COMP_CWORD-1]}"
  case "$prev" in
    logo)      COMPREPLY=( $(compgen -W "fit preview install random width height size auto" -- "$cur") ); return ;;
    color)     COMPREPLY=( $(compgen -W "list names search theme reset" -- "$cur") ); return ;;
    chafa)     COMPREPLY=( $(compgen -W "on off raw fit size" -- "$cur") ); return ;;
    kitty)     COMPREPLY=( $(compgen -W "on direct off size" -- "$cur") ); return ;;
    image)     COMPREPLY=( $(compgen -W "on raw off" -- "$cur") ); return ;;
    module|var|variable) COMPREPLY=( $(compgen -W "list add remove move set eset reset show toggle" -- "$cur") ); return ;;
    preset)    COMPREPLY=( $(compgen -W "default minimal neofetch hardware full" -- "$cur") ); return ;;
    completions|completion) COMPREPLY=( $(compgen -W "bash zsh fish" -- "$cur") ); return ;;
    update)    COMPREPLY=( $(compgen -W "check testing" -- "$cur") ); return ;;
  esac
  COMPREPLY=( $(compgen -W "logo os osname osname-logo list-logos color chafa kitty image status stats info clean diff search module reset backup restore export import config-path doctor diag version update tui gallery help preset completions" -- "$cur") )
}
complete -F _ff_complete ff
complete -F _ff_complete fastfetch-config
EOF
      ;;
    zsh)
      cat <<'EOF'
#compdef ff fastfetch-config
# ff completions for zsh. Save it on your $fpath as _ff, e.g.:
#   ff completions zsh > "${fpath[1]}/_ff"
_ff() {
  local -a cmds
  cmds=(logo os osname osname-logo list-logos color chafa kitty image status stats info clean diff search module reset backup restore export import config-path doctor diag version update tui gallery help preset completions)
  if (( CURRENT == 2 )); then
    _describe 'command' cmds
    return
  fi
  case "${words[2]}" in
    logo)      _values 'logo' fit preview install random width height size auto ;;
    color)     _values 'color' list names search theme reset ;;
    chafa)     _values 'chafa' on off raw fit size ;;
    kitty)     _values 'kitty' on direct off size ;;
    image)     _values 'image' on raw off ;;
    module|var|variable) _values 'module' list add remove move set eset reset show toggle ;;
    preset)    _values 'preset' default minimal neofetch hardware full ;;
    completions|completion) _values 'shell' bash zsh fish ;;
    update)    _values 'update' check testing ;;
  esac
}
compdef _ff ff fastfetch-config
EOF
      ;;
    fish)
      cat <<'EOF'
# ff completions for fish. Load it with:
#   ff completions fish | source
# or save it to ~/.config/fish/completions/ff.fish
complete -c ff -f
complete -c ff -n '__fish_use_subcommand' -a logo -d 'Set the logo'
complete -c ff -n '__fish_use_subcommand' -a os -d 'Set the OS name'
complete -c ff -n '__fish_use_subcommand' -a osname -d 'Set the OS name'
complete -c ff -n '__fish_use_subcommand' -a list-logos -d 'List built-in logos'
complete -c ff -n '__fish_use_subcommand' -a color -d 'Logo colors'
complete -c ff -n '__fish_use_subcommand' -a chafa -d 'chafa image mode'
complete -c ff -n '__fish_use_subcommand' -a kitty -d 'Kitty image mode'
complete -c ff -n '__fish_use_subcommand' -a image -d 'Image rendering'
complete -c ff -n '__fish_use_subcommand' -a status -d 'Show current settings'
complete -c ff -n '__fish_use_subcommand' -a stats -d 'Quick system info'
complete -c ff -n '__fish_use_subcommand' -a clean -d 'Remove old backups'
complete -c ff -n '__fish_use_subcommand' -a diff -d 'Diff against a backup'
complete -c ff -n '__fish_use_subcommand' -a search -d 'Search modules and colors'
complete -c ff -n '__fish_use_subcommand' -a module -d 'Manage modules'
complete -c ff -n '__fish_use_subcommand' -a reset -d 'Reset config or module'
complete -c ff -n '__fish_use_subcommand' -a backup -d 'Back up the config'
complete -c ff -n '__fish_use_subcommand' -a restore -d 'Restore a backup'
complete -c ff -n '__fish_use_subcommand' -a export -d 'Export the config'
complete -c ff -n '__fish_use_subcommand' -a import -d 'Import a config'
complete -c ff -n '__fish_use_subcommand' -a config-path -d 'Print the config path'
complete -c ff -n '__fish_use_subcommand' -a doctor -d 'Check the setup'
complete -c ff -n '__fish_use_subcommand' -a diag -d 'Show diagnostics'
complete -c ff -n '__fish_use_subcommand' -a version -d 'Show the version'
complete -c ff -n '__fish_use_subcommand' -a update -d 'Check for updates'
complete -c ff -n '__fish_use_subcommand' -a tui -d 'Open the menu'
complete -c ff -n '__fish_use_subcommand' -a gallery -d 'Browse built-in logos'
complete -c ff -n '__fish_use_subcommand' -a help -d 'Show help'
complete -c ff -n '__fish_use_subcommand' -a preset -d 'Apply a module preset'
complete -c ff -n '__fish_use_subcommand' -a completions -d 'Print shell completions'
complete -c ff -n '__fish_seen_subcommand_from logo' -a 'fit preview install random width height size auto'
complete -c ff -n '__fish_seen_subcommand_from color' -a 'list names search theme reset'
complete -c ff -n '__fish_seen_subcommand_from chafa' -a 'on off raw fit size'
complete -c ff -n '__fish_seen_subcommand_from kitty' -a 'on direct off size'
complete -c ff -n '__fish_seen_subcommand_from image' -a 'on raw off'
complete -c ff -n '__fish_seen_subcommand_from module' -a 'list add remove move set eset reset show toggle'
complete -c ff -n '__fish_seen_subcommand_from preset' -a 'default minimal neofetch hardware full'
complete -c ff -n '__fish_seen_subcommand_from completions' -a 'bash zsh fish'
complete -c ff -n '__fish_seen_subcommand_from update' -a 'check testing'
complete -c fastfetch-config -w ff
EOF
      ;;
    *)
      echo "Usage: fastfetch-config completions <bash|zsh|fish>"
      echo "  bash  Print a bash completion script (eval it or source it)"
      echo "  zsh   Print a zsh completion script (save as _ff on your fpath)"
      echo "  fish  Print fish completions (source it or save to completions/)"
      return 1 ;;
  esac
}

# ── Usage ────────────────────────────────────────────────────
usage() {
  cat <<EOF
Usage: fastfetch-config <command> [args]

Configuration:
  status                Show current settings
  stats|info            Show quick system info and config overview
  config-path           Show config file path
  reset [name]          Reset config or individual module to default
  export [file]         Export config to a file
  import <file>         Import config from a file
  search <term>         Search modules and colors for a term
  diff [backup]         Diff current config against a backup

Logo:
  logo [name|fit|random] Show/set logo, "fit" to resize, "random" to roll one, "auto" for detection
  logo install          Install bundled ASCII art logos
  logo preview          Show logo details
  logo size <w>x<h>     Set exact image size in cells (e.g. 40x16; "size auto" resets)
  logo width|height <n> Set one dimension (aspect ratio kept); "auto" resets
  Auto-detection: image sources render via Kitty in a kitty terminal, chafa
                elsewhere; text files and built-in logos render as plain ASCII
                The logo + info text auto-resize to your terminal window.
  color <slot> <c>      Set logo color slot (1-9), e.g. ff color 1 blue
  color theme <name>    Apply a color theme (nord, catppuccin, matrix, sunset, ocean)
  color list            Show logo color overrides
  color names           List all available color names
  color search <term>   Search for a color name
  color reset           Clear all logo color overrides
  list-logos            List available built-in logos
  chafa [on|off|raw|fit|size <w>x<h>] [file]  Show/set chafa image rendering mode
  kitty [on|direct|off|size <w>x<h>] [file]   Show/set native Kitty image rendering
  image [on|raw|off]    Alias for "chafa" image rendering

OS:
  os|osname [name|random] Show/set OS name, "random" to roll one, or "auto" to restore detection
  osname-logo <n> [l]     Set OS name and logo (one arg sets both)

Modules:
  module|variable|var   List all modules
  module add <name>     Add a module (inserted at default pos)
  module remove <name>  Remove a module from the config
  module toggle <name>  Toggle a module on or off
  module move <name> <pos> Move a module to position (1-based)
  module set <n> <k> <v> Set a property on a module
  module eset <n> <f>   Set key+format in one go ("Kernel" "MyOS")
  module reset all      Reset all modules to defaults
  preset <name>         Swap the module list: default, minimal, neofetch, hardware, or full

Other:
  backup [name]         Save a backup of current config
  backup list           List available backups
  backup remove <name>  Remove a backup
  clean [days]          Remove backups older than N days (default: 30)
  restore <name>        Restore a backup
  doctor|check          Check for common setup issues
  update [check] [testing]       Check for / install stable or testing updates
  version               Show version
  gallery|browse        Browse and preview built-in logos (supports arrow keys)
  tui|interactive|menu  Open interactive TUI menu (supports arrow keys & hotkeys)
  completions <shell>   Print bash, zsh, or fish completions
  help                  Show this help

Modules: host, kernel, uptime, packages, shell, de, wm, cpu, memory,
            swap, gpu, disk, locale

Colors: over 150 named colors including orange, purple, skobeloff, gold,
         emerald, silver, diamond, lime, pink, crimson, coral, indigo,
         mint, pearl, red, blue, green, cyan, magenta, plus Nord & Catppuccin.
         Also accepts ANSI codes (32, 93) and raw hex codes (#FF8000).
EOF
}

# ── TUI Helpers for Arrow-Key Menus ─────────────────────────
_tui_pause() {
  echo -n "Press enter..."
  read -r _ </dev/tty 2>/dev/null || true
}

_render_menu_item() {
  local idx="$1" sel="$2" key_lbl="$3" text="$4" is_danger="${5:-0}"
  local kcol="$C_GREEN_B"
  [ "$is_danger" -eq 1 ] && kcol="$C_RED_B"
  [ "$is_danger" -eq 2 ] && kcol="$C_YELLOW_B"
  if [ "$idx" -eq "$sel" ]; then
    echo -e " ${C_CYAN_B}▸${C_RST} ${kcol}${key_lbl})${C_RST}  ${C_WHITE}${C_UNDER}${text}${C_RST}"
  else
    echo -e "   ${kcol}${key_lbl})${C_RST}  ${text}"
  fi
}

# ── TUI Submenus (with Arrow Keys + Number Hotkeys) ─────────
tui_backup() {
  local sel=0 count=5
  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}Backup / Restore${C_RST}"
    _tui_sep "─"
    echo ""
    _render_menu_item 0 "$sel" "1" "Create backup"
    _render_menu_item 1 "$sel" "2" "List backups"
    _render_menu_item 2 "$sel" "3" "Restore backup"
    _render_menu_item 3 "$sel" "4" "Remove backup"
    _render_menu_item 4 "$sel" "5" "Back" 1
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-5/q] Shortcut${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select option: ")"

    _read_key
    local act=""
    case "$_KEY" in
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|q|Q) act="$_KEY" ;;
      ESC)      break ;;
      *)        continue ;;
    esac
    echo ""
    case "$act" in
      1) local name=""; read -r -p "Backup name (enter for timestamp): " name </dev/tty; backup_config "$name"; _tui_pause ;;
      2) list_backups; echo; _tui_pause ;;
      3) list_backups; echo; local name=""; read -r -p "Backup name to restore: " name </dev/tty; restore_config "$name"; _tui_pause ;;
      4) list_backups; echo; local name=""; read -r -p "Backup name to remove: " name </dev/tty; remove_backup "$name"; _tui_pause ;;
      5|q|Q) break ;;
    esac
  done
}

tui_presets() {
  local sel=0 count=6
  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}Module Presets${C_RST}"
    _tui_sep "─"
    echo -e "  ${C_DIM}Current ($(list_modules | wc -l | tr -d '[:space:]') modules): $(list_modules | tr '\n' ' ')${C_RST}"
    echo ""
    _render_menu_item 0 "$sel" "1" "Default  (18 balanced modules)"
    _render_menu_item 1 "$sel" "2" "Minimal  (11 core essentials)"
    _render_menu_item 2 "$sel" "3" "Neofetch (classic neofetch layout)"
    _render_menu_item 3 "$sel" "4" "Hardware (CPU, GPU, Vulkan, disks, power)"
    _render_menu_item 4 "$sel" "5" "Full     (45+ comprehensive modules)"
    _render_menu_item 5 "$sel" "6" "Back" 1
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] Move  [Enter] Apply Preset  [1-6/q] Shortcut${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select preset: ")"

    _read_key
    local act=""
    case "$_KEY" in
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|6|q|Q) act="$_KEY" ;;
      ESC)      break ;;
      *)        continue ;;
    esac
    echo ""
    case "$act" in
      1) apply_preset default; _tui_pause ;;
      2) apply_preset minimal; _tui_pause ;;
      3) apply_preset neofetch; _tui_pause ;;
      4) apply_preset hardware; _tui_pause ;;
      5) apply_preset full; _tui_pause ;;
      6|q|Q) break ;;
    esac
  done
}

tui_modules() {
  local sel=0 count=8
  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}Modules${C_RST}"
    _tui_sep "─"
    echo -e "  ${C_DIM}Current: $(list_modules | tr '\n' ' ')${C_RST}"
    echo ""
    _render_menu_item 0 "$sel" "1" "Add a module"
    _render_menu_item 1 "$sel" "2" "Remove a module"
    _render_menu_item 2 "$sel" "3" "Move a module"
    _render_menu_item 3 "$sel" "4" "Set module property"
    _render_menu_item 4 "$sel" "5" "Easy set (key + format)"
    _render_menu_item 5 "$sel" "6" "Toggle a module on/off"
    _render_menu_item 6 "$sel" "7" "Apply module preset (default/minimal/full...)"
    _render_menu_item 7 "$sel" "8" "Back" 1
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-8/q] Shortcut${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select option: ")"

    _read_key
    local act=""
    case "$_KEY" in
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|8|q|Q) act="$_KEY" ;;
      ESC)      break ;;
      *)        continue ;;
    esac
    echo ""
    case "$act" in
      1) local name=""; read -r -p "Module name to add: " name </dev/tty; add_module "$name"; _tui_pause ;;
      2) local name=""; read -r -p "Module name to remove: " name </dev/tty; remove_module "$name"; _tui_pause ;;
      3) local name="" pos=""; read -r -p "Module name: " name </dev/tty; read -r -p "New position (1-based): " pos </dev/tty; move_module "$name" "$pos"; _tui_pause ;;
      4) local name="" key="" val=""; read -r -p "Module name: " name </dev/tty; read -r -p "Property key: " key </dev/tty; read -r -p "Property value: " val </dev/tty; set_module "$name" "$key" "$val"; _tui_pause ;;
      5) local name="" key="" fmt="" nlow=""
         read -r -p "Module name: " name </dev/tty; read -r -p "Display label (key): " key </dev/tty; read -r -p "Display value (format): " fmt </dev/tty
         nlow=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
         if [ -z "$nlow" ] || [ "$(module_exists "$nlow")" -eq 0 ]; then
           echo -e "${C_RED}Module '$name' not found${C_RST}"
         else
           set_module "$nlow" "key" "$key"
           set_module "$nlow" "format" "$fmt"
           echo -e "${C_GREEN}Easy-set complete: $name -> $fmt${C_RST}"
         fi
         _tui_pause ;;
      6) local name=""; read -r -p "Module name to toggle: " name </dev/tty; [ -n "$name" ] && toggle_module "$name"; _tui_pause ;;
      7) tui_presets ;;
      8|q|Q) break ;;
    esac
  done
}

tui_logo() {
  local sel=0 count=6
  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}Logo${C_RST}"
    _tui_sep "─"
    echo -e "  ${C_DIM}Current: $(get_logo)${C_RST}"
    echo -e "  ${C_DIM}Type:    $(jq -r '.logo.type // "auto"' "$CONFIG_FILE")${C_RST}"
    echo ""
    _render_menu_item 0 "$sel" "1" "Enter logo name or file path"
    _render_menu_item 1 "$sel" "2" "Roll a random built-in logo"
    _render_menu_item 2 "$sel" "3" "Pick from bundled custom ASCII logos"
    _render_menu_item 3 "$sel" "4" "Auto-detect OS logo"
    _render_menu_item 4 "$sel" "5" "Open Logo Gallery"
    _render_menu_item 5 "$sel" "6" "Back" 1
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-6/q] Shortcut${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select option: ")"

    _read_key
    local act=""
    case "$_KEY" in
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|6|q|Q) act="$_KEY" ;;
      ESC)      break ;;
      *)        continue ;;
    esac
    echo ""
    case "$act" in
      1)
        local name=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Logo name or path (or 'auto'): ")" name </dev/tty
        [ -n "$name" ] && { set_logo "$name"; _tui_pause; }
        ;;
      2) set_random_logo; _tui_pause ;;
      3)
        install_custom_logos >/dev/null 2>&1 || true
        echo "Bundled custom logos: dragon, sword, robot, cat, pacman, dog, bear, wolf"
        local cname=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick custom logo: ")" cname </dev/tty
        [ -n "$cname" ] && { set_logo "$cname"; _tui_pause; }
        ;;
      4) set_logo "auto"; _tui_pause ;;
      5) gallery ;;
      6|q|Q) break ;;
    esac
  done
}

tui_chafa() {
  local sel=0 count=9
  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}Image rendering${C_RST}"
    _tui_sep "─"
    echo -e "  ${C_DIM}Current: $(get_image)${C_RST}"
    echo ""
    _render_menu_item 0 "$sel" "1" "Enable chafa"
    _render_menu_item 1 "$sel" "2" "Enable chafa with image"
    _render_menu_item 2 "$sel" "3" "Enable chafa raw"
    _render_menu_item 3 "$sel" "4" "Enable kitty (native image)"
    _render_menu_item 4 "$sel" "5" "Enable kitty-direct"
    _render_menu_item 5 "$sel" "6" "Enable kitty with image"
    _render_menu_item 6 "$sel" "7" "Disable image rendering"
    _render_menu_item 7 "$sel" "8" "Re-fit to terminal"
    _render_menu_item 8 "$sel" "9" "Back" 1
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-9/q] Shortcut${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select option: ")"

    _read_key
    local act=""
    case "$_KEY" in
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|8|9|q|Q|b|B) act="$_KEY" ;;
      ESC)      break ;;
      *)        continue ;;
    esac
    echo ""
    case "$act" in
      1) set_chafa on; _tui_pause ;;
      2) local img=""; read -r -p "Image file path: " img </dev/tty; [ -f "$img" ] && set_chafa on "$img" || echo -e "${C_RED}File not found: $img${C_RST}"; _tui_pause ;;
      3) set_chafa raw; _tui_pause ;;
      4) set_kitty on; _tui_pause ;;
      5) set_kitty direct; _tui_pause ;;
      6) local img=""; read -r -p "Image file path: " img </dev/tty; [ -f "$img" ] && set_kitty on "$img" || echo -e "${C_RED}File not found: $img${C_RST}"; _tui_pause ;;
      7) set_chafa off; _tui_pause ;;
      8) set_logo_fit; _tui_pause ;;
      9|q|Q|b|B) break ;;
    esac
  done
}

tui_osname() {
  local sel=0 count=4
  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}OS Name${C_RST}"
    _tui_sep "─"
    echo -e "  ${C_DIM}Current: $(get_osname)${C_RST}"
    echo ""
    _render_menu_item 0 "$sel" "1" "Set custom OS name"
    _render_menu_item 1 "$sel" "2" "Roll a random OS name (150+ distros & retro OSes)"
    _render_menu_item 2 "$sel" "3" "Restore auto-detection"
    _render_menu_item 3 "$sel" "4" "Back" 1
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-4/q] Shortcut${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select option: ")"

    _read_key
    local act=""
    case "$_KEY" in
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|q|Q) act="$_KEY" ;;
      ESC)      break ;;
      *)        continue ;;
    esac
    echo ""
    case "$act" in
      1)
        local name=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} OS name (or 'auto'): ")" name </dev/tty
        [ -n "$name" ] && { set_osname "$name"; _tui_pause; }
        ;;
      2) set_osname_random; _tui_pause ;;
      3) set_osname "auto"; _tui_pause ;;
      4|q|Q) break ;;
    esac
  done
}

tui_colors() {
  local sel=0 count=5
  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}Logo Colors${C_RST}"
    _tui_sep "─"
    local cols; cols=$(get_colors)
    if [ -n "$cols" ]; then
      echo -e "  ${C_DIM}Current overrides:${C_RST}"
      echo "$cols" | sed 's/^/    /'
    else
      echo -e "  ${C_DIM}No color overrides set${C_RST}"
    fi
    echo ""
    _render_menu_item 0 "$sel" "1" "Set color for slot (1-9)"
    _render_menu_item 1 "$sel" "2" "Apply color theme (nord, catppuccin, matrix, sunset, ocean)"
    _render_menu_item 2 "$sel" "3" "Search 150+ named colors"
    _render_menu_item 3 "$sel" "4" "Reset all color overrides" 2
    _render_menu_item 4 "$sel" "5" "Back" 1
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-5/q] Shortcut${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select option: ")"

    _read_key
    local act=""
    case "$_KEY" in
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|q|Q) act="$_KEY" ;;
      ESC)      break ;;
      *)        continue ;;
    esac
    echo ""
    case "$act" in
      1)
        local slot="" color=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Color slot (1-9): ")" slot </dev/tty
        if [ -n "$slot" ] && [ "$slot" != "q" ]; then
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Color (name, hex, or ANSI code): ")" color </dev/tty
          [ -n "$color" ] && set_color "$slot" "$color"
          _tui_pause
        fi
        ;;
      2)
        local th=""
        echo "Themes: nord, catppuccin, matrix, sunset, ocean"
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Theme name: ")" th </dev/tty
        [ -n "$th" ] && { apply_color_theme "$th" || true; _tui_pause; }
        ;;
      3)
        local term=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Search color name: ")" term </dev/tty
        [ -n "$term" ] && { search_colors "$term"; _tui_pause; }
        ;;
      4) reset_colors; _tui_pause ;;
      5|q|Q) break ;;
    esac
  done
}

tui_status() {
  printf '\033[2J\033[H'
  _tui_line
  _tui_center "${C_CYAN_B}${C_BOLD}Status${C_RST}"
  _tui_sep "─"
  echo -e "  ${C_DIM}Config:${C_RST}     $CONFIG_FILE"
  echo -e "  ${C_DIM}Logo:${C_RST}       $(get_logo)"
  echo -e "  ${C_DIM}Image:${C_RST}      $(get_image)"
  echo -e "  ${C_DIM}OS name:${C_RST}    $(get_osname)"
  echo -e "  ${C_DIM}Logos dir:${C_RST}  $LOGOS_DIR"
  echo -e "  ${C_DIM}Version:${C_RST}    $VERSION"
  local cols; cols=$(get_colors)
  [ -n "$cols" ] && { echo -e "  ${C_DIM}Logo colors:${C_RST}"; echo "$cols" | sed 's/^/    /'; }
  echo -e "  ${C_DIM}Modules:${C_RST}    $(list_modules | tr '\n' ' ')"
  echo ""
  _tui_bot
  echo ""
  _tui_pause
}

tui_reset() {
  local sel=0 count=4
  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}Reset${C_RST}"
    _tui_sep "─"
    echo -e "  ${C_DIM}Modules: $(list_modules | tr '\n' ' ')${C_RST}"
    echo ""
    _render_menu_item 0 "$sel" "1" "Reset entire config" 1
    _render_menu_item 1 "$sel" "2" "Reset a single module" 2
    _render_menu_item 2 "$sel" "3" "Reset all modules to default" 2
    _render_menu_item 3 "$sel" "4" "Back" 1
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-4/q] Shortcut${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select option: ")"

    _read_key
    local act=""
    case "$_KEY" in
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|q|Q) act="$_KEY" ;;
      ESC)      break ;;
      *)        continue ;;
    esac
    echo ""
    case "$act" in
      1) reset_config; _tui_pause ;;
      2) local name=""; read -r -p "Module name to reset: " name </dev/tty; reset_module "$name"; _tui_pause ;;
      3)
        for m in title separator os host kernel uptime packages shell de wm cpu memory swap gpu disk locale break colors; do
          [ "$(module_exists "$m")" -gt 0 ] && reset_module "$m"
        done
        echo "All modules reset to default"
        _tui_pause ;;
      4|q|Q) break ;;
    esac
  done
}

# Helper for 2-column main TUI row with arrow-key selection
_tui_2col_row() {
  local sel="$1" l_idx="$2" l_key="$3" l_txt="$4" r_idx="$5" r_key="$6" r_txt="$7" r_color="${8:-$C_GREEN_B}" l_color="${9:-$C_GREEN_B}"
  local l_ptr=" " r_ptr=" "
  local l_fmt="$l_txt" r_fmt="$r_txt"
  if [ "$sel" -eq "$l_idx" ]; then
    l_ptr="${C_CYAN_B}▸${C_RST}"
    l_fmt="${C_WHITE}${C_UNDER}${l_txt}${C_RST}"
  fi
  if [ "$sel" -eq "$r_idx" ]; then
    r_ptr="${C_CYAN_B}▸${C_RST}"
    r_fmt="${C_WHITE}${C_UNDER}${r_txt}${C_RST}"
  fi
  local pad_len=$(( 20 - ${#l_txt} ))
  [ "$pad_len" -lt 1 ] && pad_len=1
  local spaces=""
  printf -v spaces '%*s' "$pad_len" ""
  if [ -n "$l_key" ]; then
    echo -e " ${l_ptr}${l_color}${l_key})${C_RST}  ${l_fmt}${spaces}${r_ptr}${r_color}${r_key})${C_RST}  ${r_fmt}"
  else
    printf -v spaces '%*s' 26 ""
    echo -e "${spaces}${r_ptr}${r_color}${r_key})${C_RST}  ${r_fmt}"
  fi
}

tui_menu() {
  auto_logo_mode; auto_image; check_update_quiet
  local ver="$VERSION"
  # 2 columns x 7 rows (0..6 left column, 7..13 right column)
  local sel=0
  local actions=("1" "2" "3" "4" "5" "p" "0" "6" "7" "8" "9" "l" "a" "f")

  while true; do
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}fastfetch-config TUI  ${C_DIM}${ver}${C_RST}"
    _tui_sep "═"
    echo ""
    _tui_2col_row "$sel" 0 "1" "Modules"   7  "6" "Images"           "$C_GREEN_B"
    _tui_2col_row "$sel" 1 "2" "Logo"      8  "7" "Reset"            "$C_GREEN_B"
    _tui_2col_row "$sel" 2 "3" "OS Name"   9  "8" "Update"           "$C_GREEN_B"
    _tui_2col_row "$sel" 3 "4" "Colors"    10 "9" "Backup / Restore" "$C_GREEN_B"
    _tui_2col_row "$sel" 4 "5" "Status"    11 "L" "Logo Gallery"     "$C_CYAN_B"
    _tui_2col_row "$sel" 5 "P" "Presets"   12 "A" "Help"             "$C_CYAN_B" "$C_CYAN_B"
    echo ""
    _tui_sep "═"
    local bot_line
    bot_line=$(_tui_2col_row "$sel" 6 "0" "Exit" 13 "F" "Pay Respects" "$C_MAGENTA_B" "$C_GREEN_B")
    _tui_row "$bot_line"
    _tui_bot
    echo -e "  ${C_DIM}[↑/↓/←/→] Move  [Enter] Select  [1-9/L/P/A/0/F] Direct Key${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Select option: ")"

    _read_key
    local choice=""
    case "$_KEY" in
      UP|k|K)
        if [ "$sel" -lt 7 ]; then
          sel=$(( (sel - 1 + 7) % 7 ))
        else
          sel=$(( 7 + (sel - 7 - 1 + 7) % 7 ))
        fi
        continue ;;
      DOWN|j|J)
        if [ "$sel" -lt 7 ]; then
          sel=$(( (sel + 1) % 7 ))
        else
          sel=$(( 7 + (sel - 7 + 1) % 7 ))
        fi
        continue ;;
      LEFT|h)
        [ "$sel" -ge 7 ] && sel=$(( sel - 7 ))
        continue ;;
      RIGHT)
        [ "$sel" -lt 7 ] && sel=$(( sel + 7 ))
        continue ;;
      ENTER)
        choice="${actions[$sel]}" ;;
      *)
        choice="$_KEY" ;;
    esac
    echo ""

    case "$choice" in
      1) tui_modules ;;
      2) tui_logo ;;
      3) tui_osname ;;
      4) tui_colors ;;
      5) tui_status ;;
      6|c|C) tui_chafa ;;
      7) tui_reset ;;
      8|u|U) printf '\033[2J\033[H'; self_update; _tui_pause ;;
      9|b|B) tui_backup ;;
      p|P) tui_presets ;;
      l|L) gallery ;;
      a|A|?) printf '\033[2J\033[H'; usage; echo; _tui_pause ;;
      0|q|Q|ESC) printf '\033[2J\033[H'; echo -e "${C_GREEN}Goodbye!${C_RST}"; echo; ff 2>/dev/null || true; break ;;
      f|F) echo -e "${C_MAGENTA_B}F's in the chat. Press enter...${C_RST}"; read -r _ </dev/tty 2>/dev/null || true ;;
      *) ;;
    esac
  done
}

# ── Built-in logos (Cached & Single-Pass) ────────────────────
# fastfetch prints them like:   1)  "Arch Linux" "Arch"
list_builtin_logos() {
  local ff_ver=""
  ff_ver=$(fastfetch --version 2>/dev/null | head -n 1 || echo "")
  if [ -n "$ff_ver" ] && [ -f "$LOGOS_CACHE" ]; then
    local header=""
    IFS= read -r header < "$LOGOS_CACHE" 2>/dev/null || header=""
    if [ "$header" = "# $ff_ver" ]; then
      tail -n +2 "$LOGOS_CACHE"
      return 0
    fi
  fi
  local parsed=""
  parsed=$(fastfetch --list-logos 2>/dev/null | sed -n 's/^[[:space:]]*[0-9]*)[[:space:]]*"\([^"]*\)".*/\1/p')
  if [ -n "$parsed" ]; then
    mkdir -p "$CONFIG_DIR"
    { printf '# %s\n' "$ff_ver"; printf '%s\n' "$parsed"; } > "$LOGOS_CACHE" 2>/dev/null || true
    printf '%s\n' "$parsed"
  fi
}

# Grab a random built-in logo. Good for when you can't pick.
set_random_logo() {
  local -a logos=()
  local name="" pick=0
  while IFS= read -r name; do
    [ -n "$name" ] && logos+=("$name")
  done < <(list_builtin_logos)
  [ "${#logos[@]}" -eq 0 ] && { echo "fastfetch wouldn't give me a logo list. Is it installed?"; return 1; }
  pick=$(( RANDOM % ${#logos[@]} ))
  name="${logos[$pick]}"
  echo "Picked: $name"
  set_logo "$name"
}

# ── Logos Gallery (Zero-fork rendering + Arrow Key Navigation) ─
gallery() {
  local logos=() page=1 per_page=15 total=0 filter="${1:-}" orig=()
  local name="" start=0 end=0 choice="" confirm="" idx=0 cursor=0

  while IFS= read -r name; do
    [ -n "$name" ] && logos+=("$name")
  done < <(list_builtin_logos)
  [ ${#logos[@]} -eq 0 ] && { echo "No logos found."; return 0; }

  orig=("${logos[@]}")
  if [ -n "$filter" ]; then
    logos=()
    shopt -s nocasematch
    for name in "${orig[@]}"; do
      [[ "$name" == *"$filter"* ]] && logos+=("$name")
    done
    shopt -u nocasematch
    [ ${#logos[@]} -eq 0 ] && { logos=("${orig[@]}"); filter=""; }
  fi
  total=${#logos[@]}

  while true; do
    local total_pages=$(( (total + per_page - 1) / per_page ))
    [ "$total_pages" -lt 1 ] && total_pages=1
    [ "$page" -gt "$total_pages" ] && page="$total_pages"
    [ "$page" -lt 1 ] && page=1

    start=$(( (page - 1) * per_page ))
    end=$(( start + per_page - 1 ))
    [ "$end" -ge "$(( total - 1 ))" ] && end=$(( total - 1 ))
    local rows=$(( end - start + 1 ))
    [ "$cursor" -ge "$rows" ] && cursor=$(( rows - 1 ))
    [ "$cursor" -lt 0 ] && cursor=0

    printf '\033[2J\033[H'
    _tui_line
    _gpad "${C_CYAN_B}${C_BOLD}Fastfetch Logo Gallery${C_RST}               ${C_DIM}Page ${page}/${total_pages}${C_RST}"
    _gpad "${C_DIM}${total} built-in logos (cached)${C_RST}"
    [ -n "$filter" ] && _gpad "${C_DIM}Filter: ${filter}${C_RST}"
    _tui_sep "═"

    local r=0
    for ((i=start; i<=end; i++)); do
      local num=""
      printf -v num "%3d" $((i + 1))
      local lname="${logos[$i]}"
      if [ "$r" -eq "$cursor" ]; then
        _gpad "${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}) ${C_WHITE}${C_UNDER}${lname}${C_RST}"
      else
        _gpad " ${C_GREEN_B}${num}${C_RST}) ${C_WHITE}${lname}${C_RST}"
      fi
      r=$((r + 1))
    done

    local pad_rows=$(( per_page - rows ))
    for ((j=0; j<pad_rows; j++)); do
      printf "${C_CYAN_B}║${C_RST}%57s${C_CYAN_B}║${C_RST}\n" ""
    done

    _tui_bot
    echo -e "  ${C_DIM}[↑/↓] move  [←/→/p/n] page  [Enter/<num>] preview  [a]pply  [/]search  [x]rand  [r]eset  [q]uit${C_RST}"
    echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} ")"

    local num_buf=""
    choice=""
    while true; do
      _read_key
      case "$_KEY" in
        UP|k|K)
          if [ "$cursor" -gt 0 ]; then
            cursor=$((cursor - 1))
          elif [ "$page" -gt 1 ]; then
            page=$((page - 1))
            cursor=$((per_page - 1))
          fi
          choice="REDRAW"; break ;;
        DOWN|j|J)
          if [ "$cursor" -lt $((rows - 1)) ]; then
            cursor=$((cursor + 1))
          elif [ "$page" -lt "$total_pages" ]; then
            page=$((page + 1))
            cursor=0
          fi
          choice="REDRAW"; break ;;
        RIGHT|PGDN|n|N)
          choice="n"; break ;;
        LEFT|PGUP|p|P|b|B)
          choice="p"; break ;;
        q|Q|ESC)
          choice="q"; break ;;
        r|R)
          choice="r"; break ;;
        a|A)
          choice="apply_sel"; break ;;
        x|X)
          choice="random"; break ;;
        '/')
          echo ""
          echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Query? ")"
          read -r filter </dev/tty 2>/dev/null || filter=""
          choice="/$filter"
          break ;;
        ENTER)
          if [ -n "$num_buf" ]; then
            choice="$num_buf"
          else
            choice=$(( start + cursor + 1 ))
          fi
          break ;;
        BACKSPACE)
          if [ -n "$num_buf" ]; then
            num_buf="${num_buf%?}"
            printf '\b \b'
          fi ;;
        [0-9])
          num_buf+="$_KEY"
          echo -n "$_KEY" ;;
        *) ;;
      esac
    done

    case "$choice" in
      REDRAW) continue ;;
      q) break ;;
      n)
        if [ "$page" -lt "$total_pages" ]; then
          page=$((page + 1))
          cursor=0
        fi ;;
      p)
        if [ "$page" -gt 1 ]; then
          page=$((page - 1))
          cursor=0
        fi ;;
      r)
        filter=""; logos=("${orig[@]}"); total=${#logos[@]}; page=1; cursor=0 ;;
      apply_sel)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          echo ""
          set_logo "${logos[$idx]}"
          echo -e "${C_GREEN}Applied '${logos[$idx]}'!${C_RST}"
          sleep 0.6
        fi ;;
      random)
        idx=$(( RANDOM % total ))
        page=$(( (idx / per_page) + 1 ))
        cursor=$(( idx % per_page )) ;;
      /*)
        filter="${choice:1}"
        logos=()
        shopt -s nocasematch
        for name in "${orig[@]}"; do
          [[ "$name" == *"$filter"* ]] && logos+=("$name")
        done
        shopt -u nocasematch
        total=${#logos[@]}; page=1; cursor=0
        if [ "$total" -eq 0 ]; then
          logos=("${orig[@]}"); total=${#logos[@]}; filter=""
          echo -e "${C_RED}No matches${C_RST}"; sleep 0.8
        fi ;;
      *)
        idx=$(( choice - 1 ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          printf '\033[2J\033[H'
          _tui_line
          _gpad "${C_BOLD}Preview: ${C_CYAN_B}${logos[$idx]}${C_RST}"
          _tui_sep "═"
          fastfetch --logo "${logos[$idx]}" --pipe 2>&1 || true
          _tui_bot
          echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Apply '${logos[$idx]}'? [y/N] ")"
          read -rsn1 confirm </dev/tty 2>/dev/null || confirm="n"
          echo ""
          case "$confirm" in
            y|Y)
              set_logo "${logos[$idx]}"
              echo -e "${C_GREEN}Applied!${C_RST}"
              sleep 0.5 ;;
          esac
        else
          echo ""
          echo -e "${C_RED}Invalid number (1-$total)${C_RST}"; sleep 0.8
        fi ;;
    esac
  done
  printf '\033[2J\033[H'
}

# ── Main dispatch ────────────────────────────────────────────
main() {
  need_jq
  mkdir -p "$LOGOS_DIR" "$BACKUP_DIR"
  [ -f "$CONFIG_FILE" ] || {
    gen_default_config > "$CONFIG_FILE"
    echo "Created default config at $CONFIG_FILE"
  }

  case "${1:-}" in
    logo)
      case "${2:-}" in
        fit) set_logo_fit ;;
        preview|show|info) preview_logo ;;
        width)    logo_width "${3:-}" ;;
        height)   logo_height "${3:-}" ;;
        size)     set_logo_size "${3:-}" "${4:-}" ;;
        install) install_custom_logos ;;
        random|rand) set_random_logo ;;
        "")  echo "Current logo: $(get_logo)" ;;
        *)   set_logo "$2" "${3:-}" ;;
      esac ;;
    os|osname)
      case "${2:-}" in
        random|rand) set_osname_random ;;
        "")  echo "Current OS name: $(get_osname)" ;;
        *)   set_osname "$2" ;;
      esac ;;
    osname-logo)
      [ -z "${2:-}" ] && { echo "Usage: fastfetch-config osname-logo <name> [logoname]"; exit 1; }
      [ -z "${3:-}" ] && { set_osname "$2"; set_logo "$2"; } || { set_osname "$2"; set_logo "$3"; } ;;
    list-logos|list|ls)
      fastfetch --print-logos 2>&1 | head -100 || true; echo
      if ls -A "$LOGOS_DIR" &>/dev/null; then
        echo "Custom logos in $LOGOS_DIR:"; ls "$LOGOS_DIR"
      fi ;;
    color)
      case "${2:-}" in
        list)
          cols=$(get_colors)
          echo "Current logo color overrides:"
          [ -z "$cols" ] && echo "  (none set)" || echo "$cols" ;;
        names|list-names) list_color_names ;;
        theme)
          [ -z "${3:-}" ] && { echo "Usage: fastfetch-config color theme <nord|catppuccin|matrix|sunset|ocean>"; exit 1; }
          apply_color_theme "$3" ;;
        search) [ -z "${3:-}" ] && { echo "Usage: fastfetch-config color search <term>"; exit 1; }
                search_colors "$3" ;;
        reset) reset_colors ;;
        *)
          [ -z "${2:-}" ] || [ -z "${3:-}" ] && { echo "Usage: fastfetch-config color <slot(1-9)> <color>"; echo "       fastfetch-config color theme <name>"; echo "       fastfetch-config color list"; echo "       fastfetch-config color reset"; exit 1; }
          set_color "$2" "$3" ;;
      esac ;;
    chafa)
      case "${2:-}" in
        on|enable)        set_chafa on "${3:-}" ;;
        raw|chafaRaw)     set_chafa raw "${3:-}" ;;
        fit|refit)        set_logo_fit ;;
        size)             set_logo_size "${3:-}" "${4:-}" ;;
        off|disable|auto) set_chafa off ;;
        "")
          echo "Image: $(get_image)"
          echo "Usage: fastfetch-config chafa [on|off|raw|fit|size] [image-file]"
          echo "  on [file]   Enable chafa (optionally with an image)"
          echo "  raw [file]  Enable chafa raw mode (optionally with an image)"
          echo "  fit         Re-fit chafa to terminal size"
          echo "  size <WxH>  Set exact image size in cells (size auto to reset)"
          echo "  off         Disable chafa, revert to auto" ;;
        *) echo "Unknown option: $2"; echo "Usage: fastfetch-config chafa [on|off|raw|fit|size] [image-file]" ;;
      esac ;;
    kitty)
      case "${2:-}" in
        on|enable)           set_kitty on "${3:-}" ;;
        direct|kitty-direct) set_kitty direct "${3:-}" ;;
        size)                set_logo_size "${3:-}" "${4:-}" ;;
        off|disable|auto)    set_kitty off ;;
        "")
          echo "Kitty: $(get_kitty)"
          echo "Usage: fastfetch-config kitty [on|direct|off|size] [image-file]"
          echo "  on [file]      Render with the Kitty graphics protocol (optionally an image)"
          echo "  direct [file]  Render with Kitty in direct mode"
          echo "  size <WxH>     Set exact image size in cells (size auto to reset)"
          echo "  off            Disable image rendering, revert to auto" ;;
        *) echo "Unknown option: $2"; echo "Usage: fastfetch-config kitty [on|direct|off|size] [image-file]" ;;
      esac ;;
    image)
      case "${2:-}" in
        on|enable)        set_chafa on "${3:-}" ;;
        raw)              set_chafa raw "${3:-}" ;;
        off|disable|auto) set_chafa off ;;
        status|"")        echo "Image rendering: $(get_image)" ;;
        *) echo "Unknown option: $2"; echo "Usage: fastfetch-config image [on|raw|off] [image-file]" ;;
      esac ;;
    status)
      echo "Fastfetch config: $CONFIG_FILE"
      echo "Logo: $(get_logo)"
      echo "Image: $(get_image)"
      echo "OS name: $(get_osname)"
      echo "Custom logos dir: $LOGOS_DIR"
      cols=$(get_colors)
      [ -n "$cols" ] && { echo "Logo colors:"; echo "$cols" | sed 's/^/  /'; }
      echo "Modules: $(list_modules | tr '\n' ' ')" ;;
    stats|info) show_stats ;;
    clean)
      days="${2:-30}"
      is_numeric "$days" || { echo "Error: days must be a positive integer"; exit 1; }
      clean_backups "$days" ;;
    diff)
      diff_config "${2:-}" ;;
    search)
      [ -z "${2:-}" ] && { echo "Usage: fastfetch-config search <term>"; exit 1; }
      search_config "$2" ;;
    module|var|variable)
      case "${2:-}" in
        list|"") echo "Current modules:"; list_modules ;;
        add)     [ -z "${3:-}" ] && { echo "Usage: fastfetch-config module add <name>"; exit 1; }
                 add_module "$3" ;;
        remove|rm) [ -z "${3:-}" ] && { echo "Usage: fastfetch-config module remove <name>"; exit 1; }
                   remove_module "$3" ;;
        move|mv|reorder)
          [ -z "${3:-}" ] || [ -z "${4:-}" ] && { echo "Usage: fastfetch-config module move <name> <position>"; exit 1; }
          is_numeric "$4" || { echo "Error: position must be a positive integer"; exit 1; }
          move_module "$3" "$4" ;;
        set)   [ -z "${3:-}" ] || [ -z "${4:-}" ] || [ -z "${5:-}" ] && { echo "Usage: fastfetch-config module set <name> <key> <value>"; exit 1; }
               set_module "$3" "$4" "$5" ;;
        eset)  [ -z "${3:-}" ] || [ -z "${4:-}" ] && { echo "Usage: fastfetch-config module eset <keyname> <formatname>"; exit 1; }
               local nlow; nlow=$(printf '%s' "$3" | tr '[:upper:]' '[:lower:]')
               [ "$(module_exists "$nlow")" -eq 0 ] && { echo "Module '$3' not found"; exit 1; }
               set_module "$nlow" "key" "$3"
               set_module "$nlow" "format" "$4"
               echo "Easy-set complete: $3 -> $4" ;;
        reset)
          if [ "${3:-}" = "all" ]; then
            for m in title separator os host kernel uptime packages shell de wm cpu memory swap gpu disk locale break colors; do
              [ "$(module_exists "$m")" -gt 0 ] && reset_module "$m"
            done; echo "All modules reset to default"
          elif [ -n "${3:-}" ]; then
            reset_module "$3"
          else echo "Usage: fastfetch-config module reset <all|module-name>"; fi ;;
        show|get) [ -z "${3:-}" ] && { echo "Usage: fastfetch-config module show <name>"; exit 1; }
                  show_module "$3" ;;
        toggle)  [ -z "${3:-}" ] && { echo "Usage: fastfetch-config module toggle <name>"; exit 1; }
                 toggle_module "$3" ;;
        *) echo "Unknown subcommand: ${2:-}"; echo "Usage: fastfetch-config module [list|add|remove|toggle|move|set|eset|show|reset]"; exit 1 ;;
      esac ;;
    reset)
      if [ -n "${2:-}" ]; then
        if [ "$2" = "all" ]; then
          for m in title separator os host kernel uptime packages shell de wm cpu memory swap gpu disk locale break colors; do
            [ "$(module_exists "$m")" -gt 0 ] && reset_module "$m"
          done; echo "All modules reset to default"
        else
          reset_module "$2"
        fi
      else reset_config; fi ;;
    backup)
      case "${2:-}" in
        list) list_backups ;;
        "")  backup_config ;;
        remove|rm) remove_backup "${3:-}" ;;
        *) backup_config "$2" ;;
      esac ;;
    restore)
      [ -z "${2:-}" ] && { echo "Usage: fastfetch-config restore <name>"; echo "       fastfetch-config restore list"; exit 1; }
      case "${2:-}" in list) list_backups ;; *) restore_config "$2" ;; esac ;;
    export|export-config) export_config "${2:-}" ;;
    import|import-config)
      [ -z "${2:-}" ] && { echo "Usage: fastfetch-config import <file>"; exit 1; }
      import_config "$2" ;;
    config-path|configpath) echo "$CONFIG_FILE" ;;
    doctor|check) doctor ;;
    diag|diagnostics) show_diag ;;
    version|--version)
      echo "fastfetch-config $VERSION" ;;
    update)
      case "${2:-}" in
        check) self_update check ;;
        testing|test) self_update "" testing ;;
        --help|-h|help) echo "Usage: ff update [check] [testing]"; echo "  update              Download and install latest stable"; echo "  update testing      Download and install latest testing build"; echo "  update check        Check for updates without installing"; echo "On a testing build, 'ff update' switches back to the stable build." ;;
        "") self_update ;;
        *) echo "Unknown option: ${2:-}"; echo "Usage: ff update [check] [testing]" ;;
      esac ;;
    tui|interactive|menu) tui_menu ;;
    gallery|browse|logos) gallery "${2:-}" ;;
    preset) apply_preset "${2:-}" ;;
    completions|completion) print_completions "${2:-}" ;;
    help|--help|-h) usage ;;
    *)
      auto_logo_mode
      auto_image
      check_update_quiet
      [ "$FF_IS_IMAGE" -eq 1 ] && set -- "$@" --pipe false
      auto_fit_and_run "$@" ;;
  esac
}
main "$@"

FFSCRIPT
  chmod +x "$BIN_DIR/fastfetch-config"
  ok "Installed fastfetch-config -> $BIN_DIR/fastfetch-config"

  cat > "$BIN_DIR/ff" << 'FFALIAS'
#!/usr/bin/env bash
exec "$(dirname "$0")/fastfetch-config" "$@"
FFALIAS
  chmod +x "$BIN_DIR/ff"
  ok "Installed ff alias -> $BIN_DIR/ff"
}

# ── Config setup ────────────────────────────────────────────
setup_config() {
  mkdir -p "$CONFIG_DIR" "$LOGOS_DIR"

  if [ -f "$CONFIG_DIR/config.jsonc" ] && [[ " $* " == *" -nodelete "* ]]; then
    info "Config already exists at $CONFIG_DIR/config.jsonc - Preserving it as -nodelete was used"
  else
    if [ -f "$CONFIG_DIR/config.jsonc" ]; then
      warn "Removing old config..."
      rm -f "$CONFIG_DIR/config.jsonc"
    fi
    gen_default_config > "$CONFIG_DIR/config.jsonc"
    ok "Created default config -> $CONFIG_DIR/config.jsonc"
  fi
  install_custom_logos
  ok "Logos directory ready -> $LOGOS_DIR"
}

# ── Custom ASCII art logos ────────────────────────────────────
install_custom_logos() {
  mkdir -p "$LOGOS_DIR"

  cat > "$LOGOS_DIR/dragon" << 'LOGO'
                ___====-_  _-====___
           _--^^^#####//      \\#####^^^--_
        _-^##########// (    ) \\##########^-
       -############//  |\^^/|  \\############-
     _/############//   (@::@)   \\############\_
    /#############((     \\//     ))#############\
   -###############\\    (oo)    //###############-
  -#################\\  / VV \  //#################-
 -###################\\/      \//###################-
_#/|##########/\######(   /\   )######/\##########|\#_
|/ |#/\#/\#/\/  \#/\##\  |  |  /##/\#/  \/\#/\#/\#| \|
`  |/  V  V  `   V  \#\| |  | |/#/  V   '  V  V  \|  '
   `   `  `      `   / | |  | | \   '      '  '   '
                    (  | |  | |  )
                   __\ | |  | | /__
                  (vvv(VVV)(VVV)vvv)
LOGO

  cat > "$LOGOS_DIR/sword" << 'LOGO'
      /| ________________
O|===|* >________________>
      \|
LOGO

  cat > "$LOGOS_DIR/robot" << 'LOGO'
      \_/
     (* *)
    __)#(__
   ( )...( )(_)
   || |_| ||//
>==() | | ()/
    _(___)_
   [-]   [-]MJP
LOGO

  cat > "$LOGOS_DIR/cat" << 'LOGO'
 /\_/\
( o.o )
 > ^ <
LOGO

  cat > "$LOGOS_DIR/pacman" << 'LOGO'
 __        ___
/ o\      /o o\
|   <      |   |
 \__/      |,,,|
LOGO

  cat > "$LOGOS_DIR/dog" << 'LOGO'
            __
      (___()'`;
      /,    /`
jgs   \\"--\\
LOGO

  cat > "$LOGOS_DIR/bear" << 'LOGO'
 __         __
/  \.-"""-./  \
\    -   -    /
 |   o   o   |
 \  .-'''-.  /
  '-\__Y__/-'
     `---`
LOGO

  cat > "$LOGOS_DIR/wolf" << 'LOGO'
                    .
                   / V\
                 / `  /
                <<   |
                /    |
              /      |
            /        |
          /    \  \ /
         (      ) | |
 ________|   _/_  | |
<__________\______)\__)
LOGO
}

setup_path() {
  local shell_rc=""
  case "${SHELL##*/}" in
    bash) shell_rc=".bashrc" ;;
    zsh)  shell_rc=".zshrc" ;;
    fish) shell_rc=".config/fish/config.fish" ;;
  esac
  [ -z "$shell_rc" ] && return 0

  RC_FILE="$HOME/$shell_rc"
  local rc_file="$RC_FILE"
  mkdir -p "$(dirname "$rc_file")"
  [ ! -f "$rc_file" ] && touch "$rc_file"
  if ! grep -q 'export PATH="$HOME/.local/bin:$PATH"' "$rc_file" 2>/dev/null; then
    echo "" >> "$rc_file"
    echo '# Added by fastfetch-config installer' >> "$rc_file"
    echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$rc_file"
    ok "Added ~/.local/bin to PATH in $shell_rc"
  else
    ok "PATH entry already in $shell_rc"
  fi
}

# ── Main ────────────────────────────────────────────────────
echo ""
echo -e "${CYAN}╔═══════════════════════════════════════╗${NC}"
echo -e "${CYAN}║   fastfetch-config $VERSION             ║${NC}"
echo -e "${CYAN}║   by aaronYTDev & Madrinth            ║${NC}"
echo -e "${CYAN}╚═══════════════════════════════════════╝${NC}"
echo ""

detect_distro
install_deps
install_scripts
setup_config "$@"

ok "Image rendering disabled by default (use 'ff chafa on' or 'ff kitty on' to enable)"

setup_path

echo ""
echo -e "${GREEN}╔═══════════════════════════════════════╗${NC}"
echo -e "${GREEN}║   Installation complete!              ║${NC}"
echo -e "${GREEN}╚═══════════════════════════════════════╝${NC}"
echo ""
echo -e "  ${CYAN}Commands:${NC}"
echo -e "    ff                      Run fastfetch with your config"
echo -e "    ff tui                  Open interactive TUI menu (arrow keys + hotkeys)"
echo -e "    ff gallery              Browse built-in logos (cached + arrow keys)"
echo -e "    ff chafa [on|off|raw|fit]   Toggle chafa image rendering"
echo -e "    ff kitty [on|direct]    Toggle native Kitty image rendering"
echo -e "    ff logo size 40x16      Set exact image size (kitty/chafa)"
echo -e "    ff logo random          Roll a random built-in logo"
echo -e "    ff preset <name>        Swap modules (default/minimal/neofetch/hardware/full)"
echo -e "    ff color theme <name>   Apply color theme (nord/catppuccin/matrix/sunset/ocean)"
echo -e "    ff completions bash     Print shell completions (bash/zsh/fish)"
echo -e "    ff update               Update to latest stable"
echo -e "    ff update testing       Update to latest testing build"
echo -e "    ff update check         Check for updates"
echo -e "    ff version              Show version"
echo -e "    ff logo [fit|name]      Set or fit logo to terminal size"
echo -e "    ff backup [list|remove] Manage config backups"
echo -e "    ff restore <name>       Restore a backup"
echo -e "    ff osname <str|random>  Set or roll a custom OS name"
echo -e "    ff color <n> <c>        Set logo color slot"
echo -e "    ff module <cmd>         Manage config modules"
echo -e "    ff reset [name]         Reset config or single module"
echo -e "    ff status               Show current settings"
echo ""
echo -e "  ${YELLOW}To get started:${NC}"
echo -e "    source ${RC_FILE:-~/.bashrc}     # reload PATH"
echo -e "    ff tui               # open the interactive TUI"
echo -e "    ff logo arch         # set a built-in logo"
echo ""
if [ -t 0 ]; then
  echo "Press enter to exit..."
  read -r _ </dev/tty 2>/dev/null || true
fi
echo ""
