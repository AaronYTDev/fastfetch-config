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
      if [ -f /etc/NIXOS ]; then
        DISTRO="nixos"
      elif [ -f /etc/os-release ]; then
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

print_nixos_declarative_hint() {
  local pkgs=("$@")
  [ ${#pkgs[@]} -eq 0 ] && pkgs=(fastfetch jq chafa imagemagick)
  echo ""
  info "NixOS declarative config snippet (/etc/nixos/configuration.nix):"
  echo "    environment.systemPackages = with pkgs; [ ${pkgs[*]} ];"
  echo "    environment.localBinInPath = true;"
  echo ""
  info "Or with Home Manager (home.nix):"
  echo "    home.packages = with pkgs; [ ${pkgs[*]} ];"
  echo "    home.sessionPath = [ \"\$HOME/.local/bin\" ];"
  echo ""
  info "Or try everything in a temporary shell:"
  echo "    nix-shell -p ${pkgs[*]}"
  echo ""
}

_refresh_nix_path() {
  local u="${USER:-$(id -un 2>/dev/null || echo "")}"
  local p
  for p in "$HOME/.nix-profile/bin" "/etc/profiles/per-user/$u/bin" "/run/current-system/sw/bin"; do
    if [ -d "$p" ]; then
      case ":${PATH}:" in
        *":$p:"*) ;;
        *) export PATH="$p:$PATH" ;;
      esac
    fi
  done
  hash -r 2>/dev/null || true
}

_nixos_collect_missing() {
  NIX_MISSING=()
  command -v fastfetch &>/dev/null || NIX_MISSING+=(fastfetch)
  command -v jq &>/dev/null || NIX_MISSING+=(jq)
  command -v chafa &>/dev/null || NIX_MISSING+=(chafa)
  if ! command -v convert &>/dev/null && ! command -v magick &>/dev/null; then
    NIX_MISSING+=(imagemagick)
  fi
  command -v ffmpeg &>/dev/null || NIX_MISSING+=(ffmpeg)
}

install_deps_nixos() {
  _refresh_nix_path
  _nixos_collect_missing
  if [ ${#NIX_MISSING[@]} -eq 0 ]; then
    ok "Dependencies ready"
    return 0
  fi

  if [[ " $* " == *" -nix-declarative "* ]] || [[ " $* " == *" --nix-declarative "* ]]; then
    warn "Skipping imperative Nix install (-nix-declarative). Add these packages to your NixOS config:"
    print_nixos_declarative_hint "${NIX_MISSING[@]}"
    return 0
  fi

  info "Installing missing NixOS dependencies: ${NIX_MISSING[*]}"

  # Method 1: modern `nix profile` (skip if user has a legacy nix-env manifest that conflicts with nix profile)
  if command -v nix &>/dev/null && [ ! -e "${HOME}/.nix-profile/manifest.nix" ]; then
    local refs=()
    local p
    for p in "${NIX_MISSING[@]}"; do
      refs+=("nixpkgs#${p}")
    done
    info "Running: nix profile install ${refs[*]}"
    if nix --extra-experimental-features "nix-command flakes" profile install "${refs[@]}" \
      || nix --extra-experimental-features "nix-command flakes" profile add "${refs[@]}"; then
      _refresh_nix_path
      _nixos_collect_missing
    else
      warn "'nix profile' did not succeed - trying nix-env fallback..."
    fi
  fi

  # Method 2: classic `nix-env -iA` (handles legacy nix-env profiles and channel-based NixOS installs)
  if [ ${#NIX_MISSING[@]} -gt 0 ] && command -v nix-env &>/dev/null; then
    local prefix=""
    if command -v nix-instantiate &>/dev/null; then
      if nix-instantiate --eval -E '<nixos>' &>/dev/null; then
        prefix="nixos"
      elif nix-instantiate --eval -E '<nixpkgs>' &>/dev/null; then
        prefix="nixpkgs"
      fi
    fi

    if [ -n "$prefix" ]; then
      local attrs=()
      local p
      for p in "${NIX_MISSING[@]}"; do
        attrs+=("${prefix}.${p}")
      done
      info "Running: nix-env -iA ${attrs[*]}"
      nix-env -iA "${attrs[@]}" || true
    else
      info "No local nix channel found - installing via nixos-unstable tarball..."
      nix-env -f https://github.com/NixOS/nixpkgs/archive/nixos-unstable.tar.gz -iA "${NIX_MISSING[@]}" || true
    fi
    _refresh_nix_path
    _nixos_collect_missing
  fi

  if [ ${#NIX_MISSING[@]} -eq 0 ]; then
    ok "Dependencies ready (installed into your Nix user profile)"
    return 0
  fi

  warn "Could not auto-install some NixOS dependencies: ${NIX_MISSING[*]}"
  print_nixos_declarative_hint "${NIX_MISSING[@]}"
  if ! command -v jq &>/dev/null; then
    warn "Continuing script install so 'ff' is ready as soon as you rebuild or enter a nix-shell."
  fi
}

# ── Install deps ────────────────────────────────────────────
install_deps() {
  echo -e "${CYAN}::${NC} Checking dependencies..."
  if [ "${DISTRO:-}" = "nixos" ]; then
    install_deps_nixos "$@"
    return 0
  fi

  local pkgs=""
  command -v jq &>/dev/null || pkgs="$pkgs jq"
  command -v chafa &>/dev/null || pkgs="$pkgs chafa"
  if ! command -v convert &>/dev/null && ! command -v magick &>/dev/null; then
    case "${DISTRO:-}" in
      fedora|centos|rhel|nobara|rocky|almalinux) pkgs="$pkgs ImageMagick" ;;
      *) pkgs="$pkgs imagemagick" ;;
    esac
  fi
  command -v ffmpeg &>/dev/null || pkgs="$pkgs ffmpeg"
  [ -z "$pkgs" ] && { ok "Dependencies ready"; return 0; }

  case "${DISTRO:-}" in
    arch|cachyos|endeavouros|garuda|manjaro|artix|arcolinux)
      sudo pacman -S --noconfirm $pkgs ;;
    ubuntu|debian|pop|linuxmint|elementary|kali|parrot|zorin|mx|raspbian)
      sudo apt update && sudo apt install -y $pkgs ;;
    fedora|centos|rhel|nobara|rocky|almalinux|bazzite)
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
      command -v ffmpeg &>/dev/null || pkgs="$pkgs media-video/ffmpeg"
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
      if command -v nix &>/dev/null || command -v nix-env &>/dev/null; then
        install_deps_nixos "$@"
        return 0
      fi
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
  local tmp_cfg="$BIN_DIR/.fastfetch-config.tmp.$$"
  local tmp_ff="$BIN_DIR/.ff.tmp.$$"

  cat > "$tmp_cfg" << 'FFSCRIPT'
#!/usr/bin/env bash
set -euo pipefail

VERSION="git-testing"
# This whole script is held together by hopes, dreams, and chewed up string.
# Idiot tax: paid in full, non-refundable.
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch"
CONFIG_FILE="$CONFIG_DIR/config.jsonc"
LOGOS_DIR="$CONFIG_DIR/logos"
BACKUP_DIR="$CONFIG_DIR/backups"
PROFILES_DIR="$CONFIG_DIR/profiles"
LOGOS_CACHE="$CONFIG_DIR/.logos_cache"
FIT_CACHE="$CONFIG_DIR/.fit_cache"
SCALED_CACHE="$CONFIG_DIR/.scaled_logo_cache"
SCALED_META="$CONFIG_DIR/.scaled_logo_meta"
UNDO_FILE="$CONFIG_DIR/.undo_snapshot.jsonc"

# ── Color Map (175+ named colors) ───────────────────────────
# Feel free to add your own!
# Plain "name hex" lines so it works on Linux bash AND macOS bash 3.2.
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
  draculapurple #BD93F9
  draculapink #FF79C6
  draculacyan #8BE9FD
  draculagreen #50FA7B
  draculaorange #FFB86C
  gruvboxred #FB4934
  gruvboxgreen #B8BB26
  gruvboxyellow #FABD2F
  gruvboxblue #83A598
  gruvboxorange #FE8019
  tokyoblue #7AA2F7
  tokyocyan #7DCFFF
  tokyopurple #BB9AF7
  tokyogreen #9ECE6A
  rosepinegold #F6C177
  rosepineiris #C4A7E7
  rosepinefoam #9CCFD8
  rosepinerose #EBBCBA
COLORS
}

color_hex() {
  local name="$1"
  color_map | awk -v target="$name" '$1 == target { print $2; found=1; exit } END { exit !found }'
}

# Render a 24-bit ANSI swatch block for a #RRGGBB hex string
_hex_swatch() {
  local hex="${1#\#}"
  if [[ "$hex" =~ ^[0-9A-Fa-f]{6}$ ]]; then
    local r=$((16#${hex:0:2})) g=$((16#${hex:2:2})) b=$((16#${hex:4:2}))
    printf '\033[48;2;%d;%d;%dm  \033[0m' "$r" "$g" "$b"
  else
    printf '  '
  fi
}

# ── Utility & Cleanup ────────────────────────────────────────
CLEANUP_FILES=()
_CURSOR_HIDDEN=0
_ALT_ACTIVE=0
_alt_enter() {
  if [ -t 1 ] && [ "$_ALT_ACTIVE" -eq 0 ]; then
    printf '\033[?1049h\033[2J\033[H'
    _ALT_ACTIVE=1
  fi
}
_alt_leave() {
  if [ "$_ALT_ACTIVE" -eq 1 ]; then
    printf '\033[?1049l' >/dev/tty 2>/dev/null || printf '\033[?1049l'
    _ALT_ACTIVE=0
  fi
}
_cleanup() {
  if [ "$_ALT_ACTIVE" -eq 1 ]; then
    printf '\033[?1049l' >/dev/tty 2>/dev/null || true
    _ALT_ACTIVE=0
  fi
  if [ "$_CURSOR_HIDDEN" -eq 1 ]; then
    printf '\033[?25h' >/dev/tty 2>/dev/null || true
    _CURSOR_HIDDEN=0
  fi
  [ "${#CLEANUP_FILES[@]}" -eq 0 ] && return 0
  rm -f "${CLEANUP_FILES[@]}"
  CLEANUP_FILES=()
}
trap _cleanup EXIT
trap 'exit 130' INT TERM
_WINCH=0
trap '_WINCH=1' WINCH

_cursor_hide() {
  if [ -t 1 ] && [ "$_CURSOR_HIDDEN" -eq 0 ]; then
    printf '\033[?25l'
    _CURSOR_HIDDEN=1
  fi
}
_cursor_show() {
  if [ "$_CURSOR_HIDDEN" -eq 1 ]; then
    printf '\033[?25h'
    _CURSOR_HIDDEN=0
  fi
}

die() { _alt_leave; _cursor_show; echo -e "${C_RED}::${C_RST} $1" >&2; exit 1; }
need_jq() {
  if ! command -v jq &>/dev/null; then
    if [ -f /etc/NIXOS ]; then
      die "jq is required - run 'ff doctor --fix' or 'nix profile install nixpkgs#jq'"
    fi
    die "jq is required - install it with your package manager"
  fi
}

# Expand ~/ and strip surrounding quotes (for drag-and-drop paths)
_expand_path() {
  local p="${1:-}"
  p="${p#"${p%%[![:space:]]*}"}"
  p="${p%"${p##*[![:space:]]}"}"
  p="${p#\"}" ; p="${p%\"}"
  p="${p#\'}" ; p="${p%\'}"
  case "$p" in
    file://*) p="${p#file://}"; p="${p//%20/ }" ;;
  esac
  case "$p" in
    "~")   p="$HOME" ;;
    "~/"*) p="$HOME/${p#\~/}" ;;
  esac
  printf '%s' "$p"
}

# ── JSONC Comment Stripper (preserves URLs inside strings) ───
strip_jsonc() {
  awk '
    BEGIN { in_str=0; in_block=0 }
    {
      line = $0; out = ""; n = length(line); i = 1
      while (i <= n) {
        c = substr(line, i, 1)
        nx = (i < n) ? substr(line, i + 1, 1) : ""
        if (in_block) {
          if (c == "*" && nx == "/") { in_block = 0; i += 2; continue }
          i++; continue
        }
        if (in_str) {
          out = out c
          if (c == "\\" && i < n) { out = out nx; i += 2; continue }
          if (c == "\"") { in_str = 0 }
          i++; continue
        }
        if (c == "\"") { in_str = 1; out = out c; i++; continue }
        if (c == "/" && nx == "/") { break }
        if (c == "/" && nx == "*") { in_block = 1; i += 2; continue }
        out = out c; i++
      }
      print out
    }
  ' "$1"
}

# Safe JSON/JSONC reader for jq
jq_read() {
  local f="${!#}"
  if jq "$@" 2>/dev/null; then
    return 0
  fi
  # Fallback: strip JSONC comments and feed jq via stdin
  local args=("$@")
  unset "args[${#args[@]}-1]"
  strip_jsonc "$f" | jq "${args[@]}"
}

# Atomic jq writer with automatic undo snapshot & empty-file guard
_SKIP_UNDO=0
jq_apply() {
  mkdir -p "$CONFIG_DIR"
  if [ "$_SKIP_UNDO" -eq 0 ] && [ -f "$CONFIG_FILE" ]; then
    cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  fi
  local tmp
  tmp=$(mktemp "$CONFIG_DIR/.config.XXXXXX")
  CLEANUP_FILES+=("$tmp")
  if jq "$@" "$CONFIG_FILE" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    mv -f "$tmp" "$CONFIG_FILE"
    rm -f "$FIT_CACHE" "$SCALED_META" 2>/dev/null || true
    return 0
  fi
  if strip_jsonc "$CONFIG_FILE" | jq "$@" > "$tmp" && [ -s "$tmp" ]; then
    mv -f "$tmp" "$CONFIG_FILE"
    rm -f "$FIT_CACHE" "$SCALED_META" 2>/dev/null || true
    return 0
  fi
  rm -f "$tmp"
  die "Failed updating $CONFIG_FILE (invalid JSON/JSONC syntax - run 'ff doctor --fix')"
}

undo_last() {
  if [ ! -f "$UNDO_FILE" ]; then
    echo "Nothing to undo yet."
    return 0
  fi
  local tmp
  tmp=$(mktemp "$CONFIG_DIR/.undo-swap.XXXXXX")
  CLEANUP_FILES+=("$tmp")
  cp -f "$CONFIG_FILE" "$tmp"
  cp -f "$UNDO_FILE" "$CONFIG_FILE"
  mv -f "$tmp" "$UNDO_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" 2>/dev/null || true
  ok "Undid last config change (run 'ff undo' again to redo)"
}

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

# ── Fast Pure-Bash Zero-Fork TUI Helpers (Flicker-Free) ─────
TUI_W=59
_TUI_BAR_D="═════════════════════════════════════════════════════════"
_TUI_BAR_S="─────────────────────────────────────────────────────────"
_VLEN=0
_FRAME=""

_vis_len() {
  local str=""
  printf -v str '%b' "$1"
  local esc=$'\033'
  while [[ "$str" =~ ${esc}\[[0-9\;]*[a-zA-Z] ]]; do
    str="${str//${BASH_REMATCH[0]}/}"
  done
  _VLEN=${#str}
}

_frame_begin() { _FRAME=$'\033[H'; }
_frame_add()   { _FRAME+="$1"$'\033[K\n'; }
_frame_flush() { printf '\033[?2026h%b\033[J\033[?2026l' "$_FRAME"; _FRAME=""; }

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
_tui_row_str() {
  local text="$1"
  _vis_len "$text"
  local pad=$(( TUI_W - 2 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf "${C_CYAN_B}║${C_RST}%b%*s${C_CYAN_B}║${C_RST}" "$text" "$pad" ""
}
_tui_row() { _tui_row_str "$1"; printf '\n'; }

_tui_center_str() {
  local text="$1"
  _vis_len "$text"
  local inner=$(( TUI_W - 2 ))
  local lp=$(( (inner - _VLEN) / 2 ))
  [ "$lp" -lt 0 ] && lp=0
  local rp=$(( inner - _VLEN - lp ))
  [ "$rp" -lt 0 ] && rp=0
  printf "${C_CYAN_B}║${C_RST}%*s%b%*s${C_CYAN_B}║${C_RST}" "$lp" "" "$text" "$rp" ""
}
_tui_center() { _tui_center_str "$1"; printf '\n'; }

_gpad_str() {
  local vis="$1"
  _vis_len "$vis"
  local pad=$(( 56 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf "${C_CYAN_B}║${C_RST} %b%*s${C_CYAN_B}║${C_RST}" "$vis" "$pad" ""
}
_gpad() { _gpad_str "$1"; printf '\n'; }

# True zero-fork direct-append helpers (no $(...) subshells during TUI/gallery redraws)
_f_row() {
  local text="$1" line=""
  _vis_len "$text"
  local pad=$(( TUI_W - 2 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf -v line "${C_CYAN_B}║${C_RST}%b%*s${C_CYAN_B}║${C_RST}" "$text" "$pad" ""
  _FRAME+="${line}"$'\033[K\n'
}
_f_center() {
  local text="$1" line=""
  _vis_len "$text"
  local inner=$(( TUI_W - 2 ))
  local lp=$(( (inner - _VLEN) / 2 ))
  [ "$lp" -lt 0 ] && lp=0
  local rp=$(( inner - _VLEN - lp ))
  [ "$rp" -lt 0 ] && rp=0
  printf -v line "${C_CYAN_B}║${C_RST}%*s%b%*s${C_CYAN_B}║${C_RST}" "$lp" "" "$text" "$rp" ""
  _FRAME+="${line}"$'\033[K\n'
}
_f_gpad() {
  local vis="$1" line=""
  _vis_len "$vis"
  local pad=$(( 56 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf -v line "${C_CYAN_B}║${C_RST} %b%*s${C_CYAN_B}║${C_RST}" "$vis" "$pad" ""
  _FRAME+="${line}"$'\033[K\n'
}
_f_item() {
  local idx="$1" sel="$2" key_lbl="$3" text="$4" is_danger="${5:-0}"
  local kcol="$C_GREEN_B"
  [ "$is_danger" -eq 1 ] && kcol="$C_RED_B"
  [ "$is_danger" -eq 2 ] && kcol="$C_YELLOW_B"
  [ "$is_danger" -eq 3 ] && kcol="$C_CYAN_B"
  if [ "$idx" -eq "$sel" ]; then
    _FRAME+=" ${C_CYAN_B}▸${C_RST} ${kcol}${key_lbl})${C_RST}  ${C_WHITE}${C_UNDER}${text}${C_RST}"$'\033[K\n'
  else
    _FRAME+="   ${kcol}${key_lbl})${C_RST}  ${text}"$'\033[K\n'
  fi
}
_f_2col() {
  local sel="$1" l_idx="$2" l_key="$3" l_txt="$4" r_idx="$5" r_key="$6" r_txt="$7" r_color="${8:-$C_GREEN_B}" l_color="${9:-$C_GREEN_B}"
  local l_ptr=" " r_ptr=" " l_fmt="$l_txt" r_fmt="$r_txt"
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
  _FRAME+=" ${l_ptr}${l_color}${l_key})${C_RST}  ${l_fmt}${spaces}${r_ptr}${r_color}${r_key})${C_RST}  ${r_fmt}"$'\033[K\n'
}
_f_2col_box() {
  local sel="$1" l_idx="$2" l_key="$3" l_txt="$4" r_idx="$5" r_key="$6" r_txt="$7" r_color="${8:-$C_GREEN_B}" l_color="${9:-$C_GREEN_B}"
  local l_ptr=" " r_ptr=" " l_fmt="$l_txt" r_fmt="$r_txt"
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
  _f_row " ${l_ptr}${l_color}${l_key})${C_RST}  ${l_fmt}${spaces}${r_ptr}${r_color}${r_key})${C_RST}  ${r_fmt}"
}

# ── Keyboard / Arrow-Key Input Helper ────────────────────────
_KEY=""
if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then
  _ESC_TIMEOUT="0.03"
else
  _ESC_TIMEOUT="1"
fi

_read_key() {
  local k1="" k2="" k3="" k4=""
  if [ "$_WINCH" -eq 1 ]; then
    _WINCH=0
    printf '\033[2J\033[H'
    _KEY="RESIZE"
    return 0
  fi
  if ! IFS= read -rsn1 k1 </dev/tty 2>/dev/null; then
    if [ "$_WINCH" -eq 1 ]; then
      _WINCH=0
      printf '\033[2J\033[H'
      _KEY="RESIZE"
      return 0
    fi
    _KEY="q"
    return 0
  fi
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
        Z) _KEY="SHIFT_TAB"; return 0 ;;
        3)
          IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
          _KEY="DELETE"; return 0 ;;
        5|6)
          IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
          [ "$k3" = "5" ] && _KEY="PGUP" || _KEY="PGDN"
          return 0 ;;
        1)
          # Handle Shift+Arrow (\033[1;2A / \033[1;2B)
          IFS= read -rsn3 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
          case "$k4" in
            ";2A") _KEY="SHIFT_UP"; return 0 ;;
            ";2B") _KEY="SHIFT_DOWN"; return 0 ;;
            "~")   _KEY="HOME"; return 0 ;;
          esac ;;
        4|8)
          IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
          _KEY="END"; return 0 ;;
        7)
          IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
          _KEY="HOME"; return 0 ;;
      esac
    fi
    _KEY="ESC"
    return 0
  fi
  case "$k1" in
    ""|$'\n'|$'\r') _KEY="ENTER" ;;
    $'\t')          _KEY="TAB" ;;
    " ")            _KEY="SPACE" ;;
    $'\x7f'|$'\x08') _KEY="BACKSPACE" ;;
    *) _KEY="$k1" ;;
  esac
}

is_numeric() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

IMAGE_TYPES=(chafa chafaRaw kitty kitty-direct kitty-icat iterm sixel)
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
    png|jpg|jpeg|jpe|jfif|gif|apng|webp|bmp|dib|tiff|tif|svg|svgz|ico|avif|heic|heif|jxl|tga|ppm|pgm|pbm|pam|qoi|psd|dds|pcx|xbm|xpm) return 0 ;;
  esac
  return 1
}

is_video_ext() {
  local ext="" f="$1"
  case "$f" in
    *.*) ext="${f##*.}"; ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]') ;;
  esac
  case "$ext" in
    mp4|webm|mkv|mov|avi|m4v|flv|wmv|ogv|ogg|ts|mts|m2ts|3gp|mpg|mpeg|vob|gifv) return 0 ;;
  esac
  return 1
}

is_media_ext() {
  is_image_ext "$1" || is_video_ext "$1"
}

is_gif_ext() {
  local ext="" f="$1"
  case "$f" in
    *.*) ext="${f##*.}"; ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]') ;;
  esac
  case "$ext" in
    gif|apng) return 0 ;;
  esac
  return 1
}

is_webp_ext() {
  local ext="" f="$1"
  case "$f" in
    *.*) ext="${f##*.}"; ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]') ;;
  esac
  [ "$ext" = "webp" ]
}

is_png_ext() {
  local ext="" f="$1"
  case "$f" in
    *.*) ext="${f##*.}"; ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]') ;;
  esac
  [ "$ext" = "png" ]
}

is_exotic_image_ext() {
  local ext="" f="$1"
  case "$f" in
    *.*) ext="${f##*.}"; ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]') ;;
  esac
  case "$ext" in
    avif|heic|heif|jxl|tga|ppm|pgm|pbm|pam|qoi|psd|dds|pcx|xbm|xpm|ico|svg|svgz) return 0 ;;
  esac
  return 1
}

# True if file is a video, GIF, APNG, or multi-frame animated WebP
_is_animated_media() {
  local f="$1"
  [ -f "$f" ] || return 1
  is_video_ext "$f" && return 0
  is_gif_ext "$f" && return 0
  if is_webp_ext "$f"; then
    local frames=""
    if command -v webpinfo &>/dev/null; then
      webpinfo "$f" 2>/dev/null | grep -qi "Animation" && return 0
    elif command -v magick &>/dev/null; then
      frames=$(magick identify -format '%n\n' "$f" 2>/dev/null | head -n 1 || true)
      is_numeric "${frames:-}" && [ "$frames" -gt 1 ] && return 0
    elif command -v identify &>/dev/null; then
      frames=$(identify -format '%n\n' "$f" 2>/dev/null | head -n 1 || true)
      is_numeric "${frames:-}" && [ "$frames" -gt 1 ] && return 0
    elif command -v ffprobe &>/dev/null; then
      frames=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of default=nw=1:nk=1 "$f" 2>/dev/null | head -n 1 || true)
      is_numeric "${frames:-}" && [ "$frames" -gt 1 ] && return 0
    fi
  fi
  return 1
}

# Return integer duration in seconds for a video file (999 if unknown, so long streaming is used safely)
_video_duration_sec() {
  local f="$1" dur=""
  [ -f "$f" ] || { echo 0; return 1; }
  if command -v ffprobe &>/dev/null; then
    dur=$(ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$f" 2>/dev/null \
      | awk '{ if ($1 + 0 > 0) printf "%d", int($1 + 0.5) }' || true)
  fi
  if is_numeric "${dur:-}" && [ "$dur" -gt 0 ]; then
    echo "$dur"
  else
    echo 999
  fi
}

# Convert short videos (<=25s -> full cached palette-optimized GIF) or exotic images/WebP (-> cached PNG)
# so every format works cleanly with Fastfetch & Kitty icat / chafa.
_prepare_media_for_fastfetch() {
  local src="$1" target="${2:-chafa}" mode="${3:-auto}"
  [ -f "$src" ] || { echo "$src"; return 0; }

  local cache_root="$CONFIG_DIR/.media_cache"
  local mtime="" fsize="" safe_base="" out=""
  mtime=$(stat_mtime "$src")
  fsize=$(wc -c < "$src" 2>/dev/null | tr -d '[:space:]' || echo 0)
  safe_base=$(basename "$src" | tr -cd 'a-zA-Z0-9._-')

  # Prune oldest cached media if > 12 files
  _prune_media_cache() {
    local old_f=""
    old_f=$(ls -1t "$cache_root"/* 2>/dev/null | tail -n +13 || true)
    if [ -n "$old_f" ]; then
      while IFS= read -r of; do [ -n "$of" ] && rm -f "$of" 2>/dev/null || true; done <<< "$old_f"
    fi
  }

  # 1. Video files -> full animated GIF (for short <=8s Kitty icat clips) or static PNG poster
  if is_video_ext "$src"; then
    command -v ffmpeg &>/dev/null || { echo "$src"; return 1; }
    mkdir -p "$cache_root"
    if [ "$mode" = "static" ] || [ "$target" != "kitty-icat" ]; then
      out="$cache_root/${safe_base}_${mtime}_${fsize}_poster.png"
      if [ ! -s "$out" ]; then
        _prune_media_cache
        ffmpeg -v error -y -i "$src" -vframes 1 -vf "scale='min(640,iw)':-1:flags=lanczos" "$out" 2>/dev/null || { rm -f "$out"; echo "$src"; return 1; }
      fi
      echo "$out"
      return 0
    else
      out="$cache_root/${safe_base}_${mtime}_${fsize}_full.gif"
      if [ ! -s "$out" ]; then
        _prune_media_cache
        echo -e "${C_DIM}Preparing video logo for Kitty (cached after first run)...${C_RST}" >&2
        ffmpeg -v error -y -i "$src" \
          -vf "fps=15,scale='min(420,iw)':-1:flags=lanczos,split[s0][s1];[s0]palettegen=max_colors=256:stats_mode=diff[p];[s1][p]paletteuse=dither=bayer:bayer_scale=3" \
          -loop 0 "$out" 2>/dev/null || { rm -f "$out"; echo "$src"; return 1; }
      fi
      echo "$out"
      return 0
    fi
  fi

  # 2. Exotic image formats (AVIF, HEIC, JXL, SVG, ICO, TGA, PSD, QOI, etc.) or WebP when not using kitty-icat
  local need_convert=0
  if is_exotic_image_ext "$src"; then
    need_convert=1
  elif is_webp_ext "$src" && [ "$target" != "kitty-icat" ]; then
    need_convert=1
  fi

  if [ "$need_convert" -eq 1 ]; then
    mkdir -p "$cache_root"
    out="$cache_root/${safe_base}_${mtime}_${fsize}.png"
    if [ ! -s "$out" ]; then
      _prune_media_cache
      if command -v magick &>/dev/null; then
        magick "${src}[0]" "$out" 2>/dev/null || rm -f "$out"
      elif command -v convert &>/dev/null; then
        convert "${src}[0]" "$out" 2>/dev/null || rm -f "$out"
      fi
      if [ ! -s "$out" ] && command -v ffmpeg &>/dev/null; then
        ffmpeg -v error -y -i "$src" -vframes 1 "$out" 2>/dev/null || rm -f "$out"
      fi
    fi
    if [ -s "$out" ]; then
      echo "$out"
      return 0
    fi
  fi

  echo "$src"
}

in_kitty_native() {
  [ "${TERM_PROGRAM:-}" = "kitty" ] && return 0
  case "${TERM:-}" in *kitty*) return 0 ;; esac
  [ -n "${KITTY_WINDOW_ID:-${KITTY_PID:-}}" ] && return 0
  return 1
}

# True for any terminal implementing the Kitty graphics protocol (Kitty, Ghostty, WezTerm, Konsole, Warp)
in_kitty() {
  in_kitty_native && return 0
  case "${TERM_PROGRAM:-}" in
    ghostty|Ghostty|WezTerm|WarpTerminal) return 0 ;;
  esac
  case "${TERM:-}" in
    *ghostty*|*wezterm*) return 0 ;;
  esac
  [ -n "${GHOSTTY_RESOURCES_DIR:-${WEZTERM_EXECUTABLE:-${KONSOLE_VERSION:-}}}" ] && return 0
  return 1
}

has_kitten() {
  command -v kitten &>/dev/null || command -v kitty &>/dev/null
}

# Pick the most reliable Kitty protocol for this terminal & media file
_best_kitty_type() {
  local src="${1:-}"
  if in_kitty_native && has_kitten; then
    # kitty-icat delegates to kitten icat: handles PNG/JPG/WEBP/SVG + animated GIFs/WebPs/videos natively
    echo "kitty-icat"
  elif [ -n "$src" ] && { is_gif_ext "$src" || is_video_ext "$src" || is_webp_ext "$src"; } && has_kitten; then
    echo "kitty-icat"
  elif [ -n "$src" ] && is_png_ext "$src"; then
    # kitty-direct needs zero ImageMagick linking for PNGs (works in Ghostty/WezTerm/Konsole too)
    echo "kitty-direct"
  else
    echo "kitty"
  fi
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
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  gen_default_config > "$CONFIG_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" 2>/dev/null || true
  echo "Config reset to default (backup saved)"
}

# ── Color resolution ─────────────────────────────────────────
resolve_color() {
  local key; key=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  local v; v=$(color_hex "$key" 2>/dev/null || true)
  echo "${v:-$1}"
}

# ── Logo ─────────────────────────────────────────────────────
get_logo() { jq_read -r 'if (.logo.source // "") == "" then "auto" else .logo.source end' "$CONFIG_FILE"; }

_set_logo_type() {
  local t="$1"
  if [ -n "${2:-}" ]; then
    jq_apply --arg t "$t" --arg s "$2" '.logo.type = $t | .logo.source = $s'
  else
    jq_apply --arg t "$t" '.logo.type = $t'
  fi
  set_logo_fit
}

# Resolve any logo file path, filename in ~/.config/fastfetch/logos/, or stem match
# (so any .txt, .png, .webp, .gif, .mp4, etc. in ~/.config/fastfetch/logos/ works seamlessly)
_resolve_logo_file() {
  local raw="${1:-}" allow_stem="${2:-1}" p=""
  p=$(_expand_path "$raw")
  [ -z "$p" ] && return 1
  if [ -f "$p" ]; then
    printf '%s' "$p"
    return 0
  fi
  if [ -f "$LOGOS_DIR/$p" ]; then
    printf '%s' "$LOGOS_DIR/$p"
    return 0
  fi
  local base=""
  base=$(basename "$p")
  if [ -n "$base" ] && [ -f "$LOGOS_DIR/$base" ]; then
    printf '%s' "$LOGOS_DIR/$base"
    return 0
  fi
  # Optional stem lookup in $LOGOS_DIR (e.g. `ff logo clip` finds `$LOGOS_DIR/clip.mp4`)
  # Skip stem lookup if the exact name is a known built-in logo so `ff logo arch` stays built-in.
  if [ "$allow_stem" -eq 1 ] && [[ "$p" != */* ]] && [ -d "$LOGOS_DIR" ]; then
    local is_bi=0
    if [ -f "$LOGOS_CACHE" ] && grep -Fxq "$p" "$LOGOS_CACHE" 2>/dev/null; then
      is_bi=1
    fi
    if [ "$is_bi" -eq 0 ]; then
      local cand=""
      shopt -s nullglob
      for cand in "$LOGOS_DIR/${p}".*; do
        if [ -f "$cand" ]; then
          shopt -u nullglob
          printf '%s' "$cand"
          return 0
        fi
      done
      shopt -u nullglob
    fi
  fi
  return 1
}

# Short human tag for any custom logo file in ~/.config/fastfetch/logos/
_logo_kind_tag() {
  local f="$1"
  if is_video_ext "$f"; then
    echo "vid"
  elif is_gif_ext "$f"; then
    echo "gif"
  elif is_image_ext "$f"; then
    echo "img"
  else
    echo "txt"
  fi
}

copy_logo_into_dir() {
  mkdir -p "$LOGOS_DIR"
  local src=""
  src=$(_resolve_logo_file "$1" 1) || { echo "File not found: $1" >&2; return 1; }
  local dest="$LOGOS_DIR/$(basename "$src")"
  [ "$src" -ef "$dest" ] || cp -f "$src" "$dest" || { echo "Could not copy $src" >&2; return 1; }
  echo "$dest"
}

_set_image_type() {
  local t="$1" name="${2:-}"
  case "$t" in
    kitty|kitty-direct|kitty-icat)
      in_kitty || warn "Kitty graphics protocol works in Kitty, Ghostty, WezTerm, Konsole, or Warp (will fall back to chafa elsewhere)" ;;
  esac
  if [ -n "$name" ]; then
    local logo_path=""
    logo_path=$(copy_logo_into_dir "$name") || return 1
    if [ "$t" = "kitty-direct" ] && ! is_png_ext "$logo_path"; then
      t=$(_best_kitty_type "$logo_path")
      info "Non-PNG image detected - using '$t' instead of 'kitty-direct'"
    fi
    echo "$t image rendering enabled with: $name"
    _set_logo_type "$t" "$logo_path"
  else
    local cur_src=""
    cur_src=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
    if [ "$t" = "kitty-direct" ] && [ -n "$cur_src" ] && ! is_png_ext "$cur_src"; then
      t=$(_best_kitty_type "$cur_src")
    fi
    echo "$t image rendering enabled"
    _set_logo_type "$t"
    if [ -z "$cur_src" ] || ! is_media_ext "$cur_src"; then
      info "Tip: point it at an image, GIF, or video with: ff logo /path/to/file"
    fi
  fi
}

set_logo_type_by_ext() {
  local path="$1" label="$2" preferred="${3:-}"
  if is_media_ext "$path"; then
    if [ -z "$preferred" ]; then
      if in_kitty; then
        preferred=$(_best_kitty_type "$path")
      else
        preferred="chafa"
      fi
    elif [ "$preferred" = "kitty" ] || [ "$preferred" = "kitty-direct" ]; then
      if { is_gif_ext "$path" || is_video_ext "$path" || is_webp_ext "$path"; } && has_kitten; then
        preferred="kitty-icat"
      elif [ "$preferred" = "kitty-direct" ] && ! is_png_ext "$path"; then
        preferred=$(_best_kitty_type "$path")
      fi
    fi
    jq_apply --arg s "$path" --arg t "$preferred" '.logo.type = $t | .logo.source = $s | del(.logo.preserveAspectRatio)'
    if is_video_ext "$path"; then
      echo "Video logo set ($preferred): $label"
      if ! command -v ffmpeg &>/dev/null; then
        warn "ffmpeg is needed to play video logos (run 'ff doctor --fix' on NixOS or install ffmpeg)"
      else
        info "Run 'ff' to play the video right in the logo area ('ff --audio' for sound, 'ff --static' for a single frame)."
      fi
    elif _is_animated_media "$path"; then
      echo "Animated logo set ($preferred): $label"
      info "Run 'ff' to display the animation right in the logo area (or 'ff --static' for a single frame)."
    else
      echo "Logo set to image ($preferred): $label"
    fi
  else
    jq_apply --arg s "$path" '.logo.type = "file" | .logo.source = $s | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Logo set to custom file: $label"
  fi
}

set_logo() {
  local name; name=$(_expand_path "${1:-}")
  local preferred="${2:-}"
  [ -z "$name" ] && { echo "Canceled (no logo specified)"; return 0; }

  local resolved=""
  if [ "$name" = "auto" ]; then
    jq_apply '.logo.type = "auto" | .logo.source = "" | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Logo set to auto-detection"
  elif [ "$name" = "none" ]; then
    jq_apply '.logo.type = "none" | .logo.source = ""'
    echo "Logo hidden (type: none)"
  elif resolved=$(_resolve_logo_file "$name" 1); then
    local logo_path=""
    logo_path=$(copy_logo_into_dir "$resolved") || return 1
    set_logo_type_by_ext "$logo_path" "$name" "$preferred"
  else
    jq_apply --arg s "$name" '.logo.type = "builtin" | .logo.source = $s | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Logo set to built-in: $name"
  fi
  set_logo_fit
}

set_logo_padding() {
  local top="${1:-}" right="${2:-}" left="${3:-}"
  if [ -z "$top" ]; then
    jq_read -r '.logo.padding // {top:0, right:4, left:0}' "$CONFIG_FILE"
    return 0
  fi
  if [ "$top" = "reset" ] || [ "$top" = "auto" ]; then
    jq_apply '.logo.padding = {"right": 4}'
    echo "Logo padding reset to default (right: 4)"
    return 0
  fi
  # Single number sets right padding; 2 numbers set top & right; 3 numbers set top, right, left
  if [ -z "$right" ]; then
    is_numeric "$top" || { echo "Error: padding must be numeric (e.g. ff logo padding 4 or ff logo padding 1 4 2)"; return 1; }
    jq_apply --argjson r "$top" '.logo.padding = ((.logo.padding // {}) + {right: $r})'
    echo "Logo right padding set to $top"
  elif [ -z "$left" ]; then
    is_numeric "$top" && is_numeric "$right" || { echo "Error: padding values must be integers"; return 1; }
    jq_apply --argjson t "$top" --argjson r "$right" '.logo.padding = ((.logo.padding // {}) + {top: $t, right: $r})'
    echo "Logo padding set to top=$top right=$right"
  else
    is_numeric "$top" && is_numeric "$right" && is_numeric "$left" || { echo "Error: padding values must be integers"; return 1; }
    jq_apply --argjson t "$top" --argjson r "$right" --argjson l "$left" \
      '.logo.padding = {top: $t, right: $r, left: $l}'
    echo "Logo padding set to top=$top right=$right left=$left"
  fi
}

set_logo_position() {
  local pos="${1:-}"
  case "$pos" in
    "")
      echo "Current logo position: $(jq_read -r '.logo.position // "left"' "$CONFIG_FILE")" ;;
    left|top|right)
      jq_apply --arg p "$pos" '.logo.position = $p'
      echo "Logo position set to: $pos" ;;
    *)
      echo "Usage: fastfetch-config logo position <left|top|right>"
      return 1 ;;
  esac
}

# Cached measurement of fastfetch info text width (single awk pass, no extra sed fork)
_measure_info_width() {
  local cols="$1" mtime="" w="" cached_key="" cached_w=""
  mtime=$(stat_mtime "$CONFIG_FILE")
  if [ -f "$FIT_CACHE" ]; then
    IFS=' ' read -r cached_key cached_w < "$FIT_CACHE" 2>/dev/null || true
    if [ "$cached_key" = "${mtime}:${cols}" ] && is_numeric "${cached_w:-}"; then
      echo "$cached_w"
      return 0
    fi
  fi
  w=$(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe 2>/dev/null \
    | awk '{ gsub(/\033\[[0-9;]*[a-zA-Z]/, ""); if (length($0) > max) max = length($0) } END { print max+0 }')
  if [ -z "$w" ] || [ "$w" -lt 10 ]; then
    w=$(( cols > 80 ? cols * 45 / 100 : cols * 5 / 10 ))
  fi
  printf '%s %s\n' "${mtime}:${cols}" "$w" > "$FIT_CACHE" 2>/dev/null || true
  echo "$w"
}

_image_pixel_dims() {
  local f="$1" dims="" pw="" ph=""
  [ -f "$f" ] || return 1
  if is_video_ext "$f"; then
    if command -v ffprobe &>/dev/null; then
      dims=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=' ' "$f" 2>/dev/null | head -n 1 || true)
    fi
  else
    if command -v magick &>/dev/null; then
      dims=$(magick identify -format '%w %h' "${f}[0]" 2>/dev/null || true)
    elif command -v identify &>/dev/null; then
      dims=$(identify -format '%w %h' "${f}[0]" 2>/dev/null || true)
    fi
    if [ -z "$dims" ] && command -v ffprobe &>/dev/null; then
      dims=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=' ' "$f" 2>/dev/null | head -n 1 || true)
    fi
  fi
  if [ -n "$dims" ]; then
    read -r pw ph <<< "$dims"
    if is_numeric "${pw:-}" && is_numeric "${ph:-}" && [ "$pw" -gt 0 ] && [ "$ph" -gt 0 ]; then
      echo "$pw $ph"
      return 0
    fi
  fi
  return 1
}

# Compute proportional cell box "W H" fitting inside (max_w, max_h) while keeping exact aspect ratio.
# Terminal cells are roughly 1:2 (width:height).
_calc_image_box() {
  local src="${1:-}" max_w="${2:-36}" max_h="${3:-18}" px="" pw="" ph="" w="" h=""
  [ "$max_w" -lt 8 ] && max_w=8
  [ "$max_h" -lt 4 ] && max_h=4
  if [ -n "$src" ] && [ -f "$src" ]; then
    px=$(_image_pixel_dims "$src" 2>/dev/null || true)
  fi
  if [ -n "$px" ]; then
    read -r pw ph <<< "$px"
    if [ "${pw:-0}" -gt 0 ] && [ "${ph:-0}" -gt 0 ]; then
      if [ $(( max_w * ph )) -le $(( max_h * pw * 2 )) ]; then
        w="$max_w"
        h=$(( (max_w * ph + pw) / (pw * 2) ))
      else
        h="$max_h"
        w=$(( (max_h * pw * 2 + ph / 2) / ph ))
      fi
      [ "$w" -lt 4 ] && w=4; [ "$w" -gt "$max_w" ] && w="$max_w"
      [ "$h" -lt 2 ] && h=2; [ "$h" -gt "$max_h" ] && h="$max_h"
      echo "$w $h"
      return 0
    fi
  fi
  w=$(( max_h * 2 ))
  [ "$max_w" -lt "$w" ] && w="$max_w"
  h=$(( w / 2 ))
  [ "$w" -lt 4 ] && w=4
  [ "$h" -lt 2 ] && h=2
  echo "$w $h"
}

logo_fit_dims() {
  local lines="" cols="" t="${1:-}" src="${2:-}" info_width="" cw="" ch=""
  lines=$(tput lines 2>/dev/null) || return 1
  cols=$(tput cols 2>/dev/null) || return 1
  if [ -z "$t" ] || [ -z "$src" ]; then
    local ct="" cs=""
    IFS=$'\t' read -r ct cs < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
    [ -z "$t" ] && t="$ct"
    [ -z "$src" ] && src="$cs"
  fi
  if [ -n "$src" ]; then
    local _rsrc=""
    _rsrc=$(_resolve_logo_file "$src" 1 2>/dev/null || true)
    [ -n "$_rsrc" ] && src="$_rsrc"
  fi
  is_image_type "$t" || return 1

  info_width=$(_measure_info_width "$cols")

  cw=$(( cols - info_width - 4 ))
  [ "$cw" -lt 16 ] && cw=16
  if [ "$info_width" -lt $(( cols * 36 / 100 )) ]; then
    local cap=$(( cols * 6 / 10 ))
    [ "$cw" -gt "$cap" ] && cw=$cap
  fi
  [ "$cw" -gt 64 ] && cw=64
  ch=$(( lines - 5 ))
  [ "$ch" -lt 8 ] && ch=8; [ "$ch" -gt 36 ] && ch=36

  # Keep chafa slightly more compact (~82%) so block-art sits neatly next to system info
  if [ "$t" = "chafa" ] || [ "$t" = "chafaRaw" ]; then
    cw=$(( cw * 82 / 100 ))
    ch=$(( ch * 82 / 100 ))
    [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 46 ] && cw=46
    [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 26 ] && ch=26
  fi

  # Fastfetch's kitty-icat passes --place WxH@XxY to kitten icat and requires BOTH
  # width and height. Compute an exact aspect-matched box so it never stretches or hangs.
  if [ "$t" = "kitty-icat" ]; then
    local bw="" bh=""
    read -r bw bh < <(_calc_image_box "$src" "$cw" "$ch")
    echo "both $bw $bh"
    return 0
  fi

  # For kitty, kitty-direct, chafa, etc. pick ONE constraining axis (width OR height)
  # so Fastfetch computes the other dimension natively with exact pixel aspect ratio.
  local px="" pw="" ph=""
  if [ -n "$src" ] && [ -f "$src" ]; then
    px=$(_image_pixel_dims "$src" 2>/dev/null || true)
  fi
  if [ -n "$px" ]; then
    read -r pw ph <<< "$px"
    if [ $(( cw * ph )) -le $(( ch * pw * 2 )) ]; then
      echo "width $cw"
    else
      echo "height $ch"
    fi
  else
    local safe_w=$(( ch * 2 ))
    [ "$cw" -lt "$safe_w" ] && safe_w="$cw"
    echo "width $safe_w"
  fi
}

apply_fit_dims() {
  local axis="$1" val="$2" val2="${3:-}" cur_dims=""
  if [ "$axis" = "both" ] && [ -n "$val2" ]; then
    cur_dims=$(jq_read -r '"\(.logo.width // "")|\(.logo.height // "")|\(.logo.preserveAspectRatio // "")"' "$CONFIG_FILE")
    [ "$cur_dims" = "${val}|${val2}|" ] && return 0
    _SKIP_UNDO=1
    jq_apply --argjson w "$val" --argjson h "$val2" '.logo.width = $w | .logo.height = $h | del(.logo.preserveAspectRatio)'
    _SKIP_UNDO=0
  elif [ "$axis" = "height" ]; then
    cur_dims=$(jq_read -r '"\(.logo.width // "")|\(.logo.height // "")|\(.logo.preserveAspectRatio // "")"' "$CONFIG_FILE")
    [ "$cur_dims" = "|${val}|" ] && return 0
    _SKIP_UNDO=1
    jq_apply --argjson h "$val" '.logo.height = $h | del(.logo.width, .logo.preserveAspectRatio)'
    _SKIP_UNDO=0
  else
    cur_dims=$(jq_read -r '"\(.logo.width // "")|\(.logo.height // "")|\(.logo.preserveAspectRatio // "")"' "$CONFIG_FILE")
    [ "$cur_dims" = "${val}||" ] && return 0
    _SKIP_UNDO=1
    jq_apply --argjson w "$val" '.logo.width = $w | del(.logo.height, .logo.preserveAspectRatio)'
    _SKIP_UNDO=0
  fi
}

logo_art_text() {
  local t="${1:-}" src="${2:-}"
  if [ -z "$t" ]; then
    IFS=$'\t' read -r t src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  fi
  case "$t" in
    file|builtin) ;;
    *) return 1 ;;
  esac
  if [ -n "$src" ] && [ -f "$src" ]; then
    awk '{ sub(/\r$/, ""); lines[NR] = $0; if ($0 ~ /[^ \t]/) last = NR } END { for (i = 1; i <= last; i++) print lines[i] }' "$src" || return 1
    return 0
  fi
  # Print ONLY the builtin logo using a dedicated empty-modules config so
  # system info text can never bleed into the captured logo art.
  mkdir -p "$CONFIG_DIR"
  local logo_only_cfg="$CONFIG_DIR/.logo_only.jsonc"
  if [ ! -f "$logo_only_cfg" ]; then
    printf '{"logo":{"printRemaining":true},"modules":[]}\n' > "$logo_only_cfg" 2>/dev/null || return 1
  fi
  local -a cmd=(fastfetch --config "$logo_only_cfg" --logo-type builtin --logo-padding 0 --pipe)
  [ -n "$src" ] && cmd+=(--logo "$src")
  local direct=""
  direct=$("${cmd[@]}" 2>/dev/null \
    | awk '{ gsub(/\033\[[0-9;]*[a-zA-Z]/, ""); sub(/[ \t\r]+$/, ""); lines[NR] = $0; if (length($0) > 0) last = NR } END { for (i = 1; i <= last; i++) print lines[i] }') || return 1
  [ -n "$direct" ] || return 1
  printf '%s\n' "$direct"
}

scaled_logo_for_terminal() {
  local t="${1:-}" src="${2:-}" pos="${3:-}" lines="" cols="" art="" info_width="" nw="" nh="" tw="" th="" mtime="" src_mtime="0" cache_key="" cached_key="" cached_status=""
  lines=$(tput lines 2>/dev/null) || return 1
  cols=$(tput cols 2>/dev/null) || return 1
  if [ -z "$t" ]; then
    IFS=$'\t' read -r t src pos < <(jq_read -r '[.logo.type // "auto", .logo.source // "", .logo.position // "left"] | @tsv' "$CONFIG_FILE")
  fi
  [ "$t" = file ] || [ "$t" = builtin ] || return 1
  [ -z "$pos" ] && pos="left"

  mtime=$(stat_mtime "$CONFIG_FILE")
  [ -n "$src" ] && [ -f "$src" ] && src_mtime=$(stat_mtime "$src")
  info_width=$(_measure_info_width "$cols")
  cache_key="v3|${t}|${src}|${pos}|${mtime}|${src_mtime}|${cols}x${lines}|${info_width}"

  if [ -f "$SCALED_META" ]; then
    IFS=$'\t' read -r cached_key cached_status < "$SCALED_META" 2>/dev/null || true
    if [ "$cached_key" = "$cache_key" ]; then
      if [ "$cached_status" = "fits" ]; then
        return 1
      elif [ "$cached_status" = "scaled" ] && [ -s "$SCALED_CACHE" ]; then
        echo "$SCALED_CACHE"
        return 0
      fi
    fi
  fi

  art=$(logo_art_text "$t" "$src" "$info_width" 2>/dev/null) || return 1
  [ -n "$art" ] || return 1
  read -r nw nh < <(printf '%s\n' "$art" | awk '{ if (length($0) > m) m = length($0) } END { print m+0, NR }')
  [ "${nh:-0}" -eq 0 ] || [ "${nw:-0}" -eq 0 ] && return 1

  if [ "$pos" = "top" ]; then
    tw=$(( cols - 2 ))
  else
    tw=$(( cols - info_width - 4 ))
  fi
  [ "$tw" -lt 4 ] && tw=4
  th=$(( lines - 4 ))
  [ "$th" -lt 6 ] && th=6

  # Only downscale when the logo truly overflows the terminal (never upscale, always keep aspect ratio).
  if [ "$tw" -ge "$nw" ] && [ "$th" -ge "$nh" ]; then
    printf '%s\tfits\n' "$cache_key" > "$SCALED_META" 2>/dev/null || true
    return 1
  fi
  mkdir -p "$CONFIG_DIR"
  printf '%s\n' "$art" | awk -v tw="$tw" -v th="$th" '
    {
      lines[NR] = $0
      if (length($0) > nw) nw = length($0)
    }
    END {
      n = NR; if (n < 1 || nw < 1) exit 0
      scale_x = tw / nw
      scale_y = th / n
      scale = (scale_x < scale_y ? scale_x : scale_y)
      if (scale > 1.0) scale = 1.0
      out_w = int(nw * scale + 0.5); if (out_w < 2) out_w = 2
      out_h = int(n * scale + 0.5);  if (out_h < 2) out_h = 2
      sx = nw / out_w
      sy = n / out_h
      for (r = 0; r < out_h; r++) {
        src = int(r * sy); if (src >= n) src = n - 1
        L = lines[src + 1]; out = ""
        for (c = 0; c < out_w; c++) {
          sc = int(c * sx)
          out = out (sc < length(L) ? substr(L, sc + 1, 1) : " ")
        }
        sub(/[ \t]+$/, "", out)
        print out
      }
    }' > "$SCALED_CACHE"
  printf '%s\tscaled\n' "$cache_key" > "$SCALED_META" 2>/dev/null || true
  echo "$SCALED_CACHE"
}

set_logo_fit() {
  local t="" src="" dims="" axis="" val="" val2=""
  IFS=$'\t' read -r t src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  if is_image_type "$t"; then
    dims=$(logo_fit_dims "$t" "$src" 2>/dev/null || true)
    [ -z "$dims" ] && return 0
    read -r axis val val2 <<< "$dims"
    apply_fit_dims "$axis" "$val" "$val2"
    if [ "$axis" = "both" ]; then
      echo "  Fit: ${t} ${val}x${val2} (aspect ratio kept) @ $(tput cols 2>/dev/null || echo 80)x$(tput lines 2>/dev/null || echo 40) term"
    else
      echo "  Fit: ${t} ${axis}=${val} (aspect ratio kept) @ $(tput cols 2>/dev/null || echo 80)x$(tput lines 2>/dev/null || echo 40) term"
    fi
  else
    echo "  Text logos auto-resize (keeping aspect ratio) only if the terminal is too small."
  fi
}

# Fast single-jq hot-path launcher for `ff`
auto_fit_and_run() {
  local t="" src="" pos="" eff_t="" dims="" axis="" val="" val2="" scaled="" play_src="" resolved=""
  local force_static=0 force_chafa=0 play_audio=0 has_logo_override=0
  local -a pass_args=()
  local arg=""
  for arg in "$@"; do
    case "$arg" in
      --static) force_static=1 ;;
      --chafa)  force_chafa=1 ;;
      --audio)  play_audio=1 ;;
      --logo|--logo-type|--logo-type=*|--logo=*|-l)
        has_logo_override=1
        pass_args+=("$arg") ;;
      *) pass_args+=("$arg") ;;
    esac
  done

  IFS=$'\t' read -r t src pos < <(jq_read -r '[.logo.type // "auto", .logo.source // "", .logo.position // "left"] | @tsv' "$CONFIG_FILE")
  eff_t="${FF_RUNTIME_LOGO_TYPE:-$t}"
  [ "$force_chafa" -eq 1 ] && is_image_type "$eff_t" && eff_t="chafa"
  if [ -n "$src" ] && resolved=$(_resolve_logo_file "$src" 1); then
    src="$resolved"
  fi

  local -a extra=()
  if [ -t 1 ] && [ "$has_logo_override" -eq 0 ]; then
    if is_image_type "$eff_t" && [ -n "$src" ] && [ -f "$src" ]; then
      # Videos with --audio (any length) or videos >8s:
      # stream LIVE with sliding-window ffmpeg (<300KB temp usage, instant startup, full length, synced audio).
      if [ "$force_static" -eq 0 ] && [ -t 0 ] && is_video_ext "$src"; then
        if [ "$play_audio" -eq 1 ]; then
          local v_mode="chafa"
          [ "$eff_t" = "kitty-icat" ] && v_mode="kitty"
          if _stream_video_in_logo_area "$src" "$v_mode" 1 "${pass_args[@]}"; then
            return 0
          fi
        else
          local vdur=999
          vdur=$(_video_duration_sec "$src")
          if [ "$vdur" -gt 8 ]; then
            local v_mode="chafa"
            [ "$eff_t" = "kitty-icat" ] && v_mode="kitty"
            if _stream_video_in_logo_area "$src" "$v_mode" 0 "${pass_args[@]}"; then
              return 0
            fi
          fi
        fi
      fi
      # Short animated media (GIF, animated WebP, APNG, or <=8s video) in non-Kitty terminals:
      # render cached chafa frames side-by-side right inside Fastfetch's logo area!
      if [ "$eff_t" != "kitty-icat" ] && [ "$force_static" -eq 0 ] && [ -t 0 ] && _is_animated_media "$src"; then
        if _render_gif_in_logo_area "$src" "${pass_args[@]}"; then
          return 0
        fi
      fi
      local prep_mode="auto"
      [ "$force_static" -eq 1 ] && prep_mode="static"
      play_src=$(_prepare_media_for_fastfetch "$src" "$eff_t" "$prep_mode" 2>/dev/null || echo "$src")

      dims=$(logo_fit_dims "$eff_t" "$src" 2>/dev/null || true)
      if [ -n "$dims" ]; then
        read -r axis val val2 <<< "$dims"
        apply_fit_dims "$axis" "$val" "$val2"
      fi
      if [ -n "${FF_RUNTIME_LOGO_TYPE:-}" ] || [ "$force_chafa" -eq 1 ] || [ "$play_src" != "$src" ] || [ "$eff_t" = "kitty-icat" ]; then
        extra+=(--logo-type "$eff_t" --logo "$play_src")
        if [ "$axis" = "both" ] && [ -n "$val" ] && [ -n "$val2" ]; then
          extra+=(--logo-width "$val" --logo-height "$val2")
        fi
      fi
    elif [ "$eff_t" = "auto" ] && [ -n "${FF_RUNTIME_LOGO_TYPE:-}" ]; then
      extra+=(--logo-type auto)
    elif [ "$eff_t" = file ] || [ "$eff_t" = builtin ]; then
      scaled=$(scaled_logo_for_terminal "$eff_t" "$src" "$pos" 2>/dev/null || true)
    fi
  fi

  if [ -n "$scaled" ] && [ -f "$scaled" ]; then
    exec fastfetch --logo-type file --logo "$scaled" "${pass_args[@]}"
  fi
  if [ "${#extra[@]}" -gt 0 ]; then
    exec fastfetch "${extra[@]}" "${pass_args[@]}"
  fi
  exec fastfetch "${pass_args[@]}"
}

is_current_image_type() {
  local t; t=$(jq_read -r '.logo.type // "auto"' "$CONFIG_FILE")
  is_image_type "$t"
}

logo_width() {
  case "${1:-}" in
    "")
      echo "Current logo width: $(jq_read -r '.logo.width // "auto"' "$CONFIG_FILE")"
      return 0 ;;
    auto|reset|clear)
      jq_apply 'del(.logo.width, .logo.preserveAspectRatio)'
      echo "Logo width set to auto" ;;
    *)
      is_numeric "$1" || { echo "Error: width must be a positive integer or 'auto'"; return 1; }
      local ct="" cs=""
      IFS=$'\t' read -r ct cs < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
      if [ "$ct" = "kitty-icat" ]; then
        local bw="" bh=""
        read -r bw bh < <(_calc_image_box "$cs" "$1" 60)
        jq_apply --argjson w "$1" --argjson h "$bh" '.logo.width = $w | .logo.height = $h | del(.logo.preserveAspectRatio)'
        echo "Logo size set to ${1}x${bh} (aspect ratio kept for kitty-icat)"
      elif is_image_type "$ct"; then
        jq_apply --argjson w "$1" '.logo.width = $w | del(.logo.height, .logo.preserveAspectRatio)'
        echo "Logo width set to ${1}"
      else
        jq_apply --argjson w "$1" '.logo.width = $w'
        echo "Logo width set to ${1}"
      fi ;;
  esac
}

logo_height() {
  case "${1:-}" in
    "")
      echo "Current logo height: $(jq_read -r '.logo.height // "auto"' "$CONFIG_FILE")"
      return 0 ;;
    auto|reset|clear)
      jq_apply 'del(.logo.height, .logo.preserveAspectRatio)'
      echo "Logo height set to auto" ;;
    *)
      is_numeric "$1" || { echo "Error: height must be a positive integer or 'auto'"; return 1; }
      local ct="" cs=""
      IFS=$'\t' read -r ct cs < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
      if [ "$ct" = "kitty-icat" ]; then
        local bw="" bh=""
        read -r bw bh < <(_calc_image_box "$cs" 120 "$1")
        jq_apply --argjson w "$bw" --argjson h "$1" '.logo.width = $w | .logo.height = $h | del(.logo.preserveAspectRatio)'
        echo "Logo size set to ${bw}x${1} (aspect ratio kept for kitty-icat)"
      elif is_image_type "$ct"; then
        jq_apply --argjson h "$1" '.logo.height = $h | del(.logo.width, .logo.preserveAspectRatio)'
        echo "Logo height set to ${1}"
      else
        jq_apply --argjson h "$1" '.logo.height = $h'
        echo "Logo height set to ${1}"
      fi ;;
  esac
}

set_logo_size() {
  local w h
  case "${1:-}" in
    auto|reset|clear|"")
      jq_apply 'del(.logo.width, .logo.height, .logo.preserveAspectRatio)'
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
    jq_apply --argjson w "$w" --argjson h "$h" '.logo.width = $w | .logo.height = $h | del(.logo.preserveAspectRatio)'
    echo "Logo size set to ${w}x${h} cells (tip: use 'ff logo width <n>' to keep aspect ratio)"
  else
    echo "Error: expected <width>x<height> (e.g. 40x16) or 'auto'"
    return 1
  fi
}

# ── Display settings ─────────────────────────────────────────
manage_display() {
  local sub="${1:-}" val="${2:-}"
  case "$sub" in
    ""|show|status)
      echo "Display settings:"
      jq_read -r '.display // {} | "  separator: \(.separator // ": ")\n  key color: \(.color.keys // "default")\n  title color: \(.color.title // "default")\n  compact: \(.disableLinewrap // false)"' "$CONFIG_FILE" ;;
    separator|sep)
      [ -z "$val" ] && { echo "Usage: fastfetch-config display separator <str|reset>"; return 1; }
      if [ "$val" = "reset" ]; then
        jq_apply 'del(.display.separator)'
        echo "Display separator reset to default"
      else
        jq_apply --arg s "$val" '.display = ((.display // {}) + {separator: $s})'
        echo "Display separator set to: '$val'"
      fi ;;
    color|keycolor)
      [ -z "$val" ] && { echo "Usage: fastfetch-config display color <color|reset>"; return 1; }
      if [ "$val" = "reset" ]; then
        jq_apply 'del(.display.color)'
        echo "Display colors reset to default"
      else
        local hex; hex=$(resolve_color "$val")
        jq_apply --arg c "$hex" '.display = ((.display // {}) + {color: ((.display.color // {}) + {keys: $c, title: $c})})'
        echo "Display key & title color set to: $hex"
      fi ;;
    compact)
      case "$val" in
        on|true|1)
          jq_apply '.display = ((.display // {}) + {separator: " ", disableLinewrap: true}) | .logo.padding = {right: 2}'
          echo "Compact display mode enabled" ;;
        off|false|0)
          jq_apply 'del(.display.separator, .display.disableLinewrap) | .logo.padding = {right: 4}'
          echo "Compact display mode disabled" ;;
        *)
          echo "Usage: fastfetch-config display compact <on|off>" ;;
      esac ;;
    reset)
      jq_apply 'del(.display)'
      echo "All display settings reset to default" ;;
    *)
      echo "Usage: fastfetch-config display <show|separator|color|compact|reset> [value]" ;;
  esac
}

# ── Image & Animated GIF rendering (Kitty / Chafa) ───────────
get_kitty() {
  local t; t=$(jq_read -r '.logo.type // "auto"' "$CONFIG_FILE")
  case "$t" in
    kitty|kitty-direct|kitty-icat) echo "enabled ($t)";;
    *) echo "disabled";;
  esac
}

get_image() {
  local t; t=$(jq_read -r '.logo.type // "auto"' "$CONFIG_FILE")
  if is_image_type "$t"; then echo "enabled ($t)"; else echo "disabled"; fi
}

set_chafa() {
  local mode="$1" name="${2:-}"
  case "$mode" in
    on|enable|chafa)    _set_image_type chafa "$name" ;;
    raw|chafaRaw)       _set_image_type chafaRaw "$name" ;;
    off|disable|auto)
      jq_apply '.logo.type = "auto" | .logo.source = "" | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
      echo "Image rendering disabled (logo type set to auto)" ;;
    *)
      echo "Unknown mode: $mode" ;;
  esac
}

set_kitty() {
  local mode="$1" name="${2:-}"
  local src_hint="$name"
  if [ -z "$src_hint" ]; then
    src_hint=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
  fi
  case "$mode" in
    on|enable|auto-kitty)
      local best; best=$(_best_kitty_type "$src_hint")
      _set_image_type "$best" "$name" ;;
    icat|kitty-icat)
      _set_image_type kitty-icat "$name" ;;
    direct|kitty-direct)
      _set_image_type kitty-direct "$name" ;;
    protocol|kitty)
      _set_image_type kitty "$name" ;;
    off|disable|auto)
      set_chafa off ;;
    *)
      echo "Unknown mode: $mode" ;;
  esac
}

set_gif() {
  local raw="${1:-}" path=""
  [ -z "$raw" ] && { echo "Usage: fastfetch-config gif <file|play [--audio] [file]>"; return 1; }
  if ! path=$(_resolve_logo_file "$raw" 1); then
    echo "File not found: $raw"
    return 1
  fi
  local preferred=""
  if in_kitty; then
    preferred=$(_best_kitty_type "$path")
  else
    preferred="chafa"
  fi
  set_logo "$path" "$preferred"
}

# Render an animated GIF, animated WebP, APNG, or video right inside Fastfetch's logo area
# (side-by-side with system info) for non-Kitty terminals using cached chafa frames + DEC sync.
# Returns 0 if rendered animated, or 1 to let caller fall back to static fastfetch.
_render_gif_in_logo_area() {
  local src="$1"
  shift
  command -v chafa &>/dev/null || return 1
  local im_cmd="" id_cmd="" has_ffmpeg=0
  command -v ffmpeg &>/dev/null && has_ffmpeg=1
  if command -v magick &>/dev/null; then
    im_cmd="magick"
    id_cmd="magick identify"
  elif command -v convert &>/dev/null; then
    im_cmd="convert"
    command -v identify &>/dev/null && id_cmd="identify"
  fi
  if is_video_ext "$src"; then
    [ "$has_ffmpeg" -eq 1 ] || return 1
  else
    [ -n "$im_cmd" ] || [ "$has_ffmpeg" -eq 1 ] || return 1
  fi

  local cols="" lines="" info_w="" cw="" ch="" bw="" bh=""
  cols=$(tput cols 2>/dev/null || echo 100)
  lines=$(tput lines 2>/dev/null || echo 30)

  # Capture colored Fastfetch system info lines (without logo)
  local -a info_lines=()
  local line=""
  while IFS= read -r line; do
    info_lines+=("$line")
  done < <(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe false "$@" 2>/dev/null)
  local n_info=${#info_lines[@]}

  # Measure actual visible width of info lines
  info_w=$(printf '%s\n' "${info_lines[@]}" \
    | awk '{ gsub(/\033\[[0-9;?]*[a-zA-Z]/, ""); if (length($0) > m) m = length($0) } END { print m+0 }')
  [ "${info_w:-0}" -lt 20 ] && info_w=40

  local pos="" pad_top="0" pad_left="0" pad_right="4" cfg_w="" cfg_h=""
  IFS=$'\t' read -r pos pad_top pad_left pad_right cfg_w cfg_h < <(
    jq_read -r '[.logo.position // "left", (.logo.padding.top // 0 | tostring), (.logo.padding.left // 0 | tostring), (.logo.padding.right // 4 | tostring), (.logo.width // "" | tostring), (.logo.height // "" | tostring)] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'left\t0\t0\t4\t\t'
  )
  [ -z "$pos" ] && pos="left"
  is_numeric "$pad_top" || pad_top=0
  is_numeric "$pad_left" || pad_left=0
  is_numeric "$pad_right" || pad_right=4

  # Keep chafa animated box slightly compact (~82%) so it sits neatly next to system info
  if [ "$pos" = "top" ]; then
    cw=$(( (cols - pad_left - 2) * 82 / 100 ))
    [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 48 ] && cw=48
    ch=$(( (lines - n_info - 5) * 82 / 100 ))
    [ "$ch" -lt 6 ] && ch=6;   [ "$ch" -gt 20 ] && ch=20
  else
    cw=$(( (cols - info_w - pad_left - pad_right - 2) * 82 / 100 ))
    [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 44 ] && cw=44
    ch=$(( (lines - pad_top - 4) * 82 / 100 ))
    [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 24 ] && ch=24
  fi
  if is_numeric "$cfg_w" && [ "$cfg_w" -lt "$cw" ]; then cw="$cfg_w"; fi
  if is_numeric "$cfg_h" && [ "$cfg_h" -lt "$ch" ]; then ch="$cfg_h"; fi
  read -r bw bh < <(_calc_image_box "$src" "$cw" "$ch")

  # Cache coalesced chafa frames on disk so repeat `ff` runs start instantaneously
  local gif_cache_root="$CONFIG_DIR/.gif_cache"
  local mtime="" fsize="" safe_base="" cache_dir=""
  mtime=$(stat_mtime "$src")
  fsize=$(wc -c < "$src" 2>/dev/null | tr -d '[:space:]' || echo 0)
  safe_base=$(basename "$src" | tr -cd 'a-zA-Z0-9._-')
  cache_dir="$gif_cache_root/${safe_base}_${mtime}_${fsize}_${bw}x${bh}_v2"

  if [ ! -f "$cache_dir/.ready" ]; then
    mkdir -p "$gif_cache_root"
    local old_dirs=""
    old_dirs=$(ls -1dt "$gif_cache_root"/*/ 2>/dev/null | tail -n +7 || true)
    if [ -n "$old_dirs" ]; then
      while IFS= read -r od; do [ -n "$od" ] && rm -rf "$od" 2>/dev/null || true; done <<< "$old_dirs"
    fi
    rm -rf "$cache_dir"
    mkdir -p "$cache_dir"

    if is_video_ext "$src"; then
      # Extract full short video @ 12fps (>8s videos use live streaming instead)
      if ! ffmpeg -v error -y -i "$src" -vf "fps=12,scale='min(320,iw)':-1:flags=lanczos" "$cache_dir/raw_%04d.png" 2>/dev/null; then
        rm -rf "$cache_dir"
        return 1
      fi
      # 12fps ~= 8 centiseconds per frame
      : > "$cache_dir/delays.txt"
      local vf=""
      for vf in "$cache_dir"/raw_*.png; do
        [ -f "$vf" ] && echo "8" >> "$cache_dir/delays.txt"
      done
    else
      local extracted=0
      if [ -n "$im_cmd" ]; then
        if "$im_cmd" "${src}[0-299]" -coalesce "$cache_dir/raw_%04d.png" 2>/dev/null; then
          extracted=1
          if [ -n "$id_cmd" ]; then
            $id_cmd -format '%T\n' "${src}[0-299]" 2>/dev/null > "$cache_dir/delays.txt" || true
          fi
        fi
      fi
      if [ "$extracted" -eq 0 ] && [ "$has_ffmpeg" -eq 1 ]; then
        if ffmpeg -v error -y -i "$src" -vf "fps=12" "$cache_dir/raw_%04d.png" 2>/dev/null; then
          extracted=1
        fi
      fi
      if [ "$extracted" -eq 0 ]; then
        rm -rf "$cache_dir"
        return 1
      fi
    fi

    local -a raw_frames=()
    local rf=""
    for rf in "$cache_dir"/raw_*.png; do
      [ -f "$rf" ] && raw_frames+=("$rf")
    done
    # Single-frame file: no animation needed, fall back to normal fastfetch
    if [ "${#raw_frames[@]}" -le 1 ]; then
      rm -rf "$cache_dir"
      return 1
    fi

    local idx=0 fnum=""
    for rf in "${raw_frames[@]}"; do
      printf -v fnum '%04d' "$idx"
      chafa --animate=off -f symbols --size="${bw}x${bh}" "$rf" 2>/dev/null \
        | sed $'s/\033\\[K//g; s/\r//g' > "$cache_dir/frame_${fnum}.txt" || true
      rm -f "$rf"
      idx=$((idx + 1))
    done
    : > "$cache_dir/.ready"
  fi

  local -a frame_files=() frame_delays=()
  local ff_f=""
  for ff_f in "$cache_dir"/frame_*.txt; do
    [ -f "$ff_f" ] && frame_files+=("$ff_f")
  done
  local n_frames=${#frame_files[@]}
  [ "$n_frames" -le 1 ] && return 1

  if [ -f "$cache_dir/delays.txt" ]; then
    local dl=""
    while IFS= read -r dl; do
      dl="${dl//[^0-9]/}"
      [ -z "$dl" ] || [ "$dl" -lt 3 ] && dl=8
      frame_delays+=("$dl")
    done < "$cache_dir/delays.txt"
  fi

  local actual_h=""
  actual_h=$(wc -l < "${frame_files[0]}" 2>/dev/null | tr -d '[:space:]' || echo "$bh")
  [ "${actual_h:-0}" -lt 1 ] && actual_h="$bh"

  local total_h=0 info_col=$(( pad_left + bw + pad_right + 1 ))
  local left_pad_str=""
  [ "$pad_left" -gt 0 ] && printf -v left_pad_str '%*s' "$pad_left" ""

  if [ "$pos" = "top" ]; then
    total_h=$(( pad_top + actual_h + 1 + n_info ))
  else
    local logo_h=$(( pad_top + actual_h ))
    total_h=$(( logo_h > n_info ? logo_h : n_info ))
  fi

  local i=0
  for ((i = 0; i <= total_h; i++)); do printf '\n'; done
  printf '\033[%dA\r' $(( total_h + 1 ))

  local gif_stop=0
  trap 'gif_stop=1' INT TERM
  printf '\033[?25l'

  local fidx=0 r=0 fline="" delay_cs=8 delay_sec="0.08" buf=""
  local -a flines=()
  while [ "$gif_stop" -eq 0 ]; do
    flines=()
    while IFS= read -r fline; do
      flines+=("$fline")
    done < "${frame_files[$fidx]}"

    buf=$'\033[?2026h'
    if [ "$pos" = "top" ]; then
      for ((r = 0; r < pad_top; r++)); do buf+=$'\033[K\n'; done
      for ((r = 0; r < actual_h; r++)); do
        buf+="${left_pad_str}${flines[$r]:-}"$'\033[0m\033[K\n'
      done
      buf+=$'\033[K\n'
      for ((r = 0; r < n_info; r++)); do
        buf+="${info_lines[$r]:-}"$'\033[0m\033[K\n'
      done
    else
      for ((r = 0; r < total_h; r++)); do
        local gr=$(( r - pad_top ))
        if [ "$gr" -ge 0 ] && [ "$gr" -lt "${#flines[@]}" ]; then
          buf+="${left_pad_str}${flines[$gr]}"$'\033[0m'
        fi
        if [ "$r" -lt "$n_info" ]; then
          buf+=$'\033['"${info_col}G${info_lines[$r]}"$'\033[0m'
        fi
        buf+=$'\033[K\n'
      done
    fi
    buf+=$'\033[2m  (playing in logo area - press any key to stop)\033[0m\033[K'
    buf+=$'\033[?2026l'
    printf '%s' "$buf"

    delay_cs="${frame_delays[$fidx]:-8}"
    delay_sec=$(awk -v cs="$delay_cs" 'BEGIN { d = cs / 100.0; if (d < 0.03) d = 0.08; printf "%.2f", d }')

    local rrc=0
    read -rsn1 -t "$delay_sec" _ </dev/tty 2>/dev/null || rrc=$?
    if [ "$rrc" -eq 0 ]; then
      break
    elif [ "$rrc" -eq 2 ]; then
      sleep "$delay_sec" 2>/dev/null || sleep 1
    fi

    [ "$gif_stop" -ne 0 ] && break
    printf '\033[%dA\r' "$total_h"
    fidx=$(( (fidx + 1) % n_frames ))
  done

  printf '\r\033[K\033[?25h'
  trap - INT TERM
  return 0
}

# Audio playback helpers for `ff --audio` (supports ffplay, mpv, cvlc, paplay, pw-play, aplay, afplay)
FF_AUDIO_PIDS=()

_video_has_audio() {
  local src="$1"
  command -v ffprobe &>/dev/null || return 0
  local has=""
  has=$(ffprobe -v error -select_streams a -show_entries stream=index -of csv=p=0 "$src" 2>/dev/null | head -n 1 || true)
  [ -n "$has" ]
}

_detect_audio_player() {
  if command -v ffplay &>/dev/null; then echo "ffplay"; return 0; fi
  if command -v mpv &>/dev/null; then echo "mpv"; return 0; fi
  if command -v cvlc &>/dev/null; then echo "cvlc"; return 0; fi
  if command -v ffmpeg &>/dev/null; then
    if command -v paplay &>/dev/null; then echo "paplay"; return 0; fi
    if command -v pw-play &>/dev/null; then echo "pw-play"; return 0; fi
    if command -v aplay &>/dev/null; then echo "aplay"; return 0; fi
  fi
  if command -v afplay &>/dev/null; then echo "afplay"; return 0; fi
  return 1
}

_now_ms() {
  if [ -n "${EPOCHREALTIME:-}" ]; then
    local t="$EPOCHREALTIME"
    local s="${t%%.*}" us="${t#*.}"
    us="${us}000"
    printf '%s%s' "$s" "${us:0:3}"
  else
    echo 0
  fi
}

_start_video_audio() {
  local src="$1" sdir="$2" player=""
  FF_AUDIO_PIDS=()
  _video_has_audio "$src" || return 1
  player=$(_detect_audio_player 2>/dev/null || true)
  [ -z "$player" ] && return 2
  case "$player" in
    ffplay)
      ffplay -nodisp -vn -loglevel quiet -loop 0 "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    mpv)
      mpv --no-video --loop-file=inf --really-quiet --no-terminal "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    cvlc)
      cvlc --no-video --loop --quiet "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    paplay|pw-play|aplay)
      local fifo="$sdir/audio.pcm"
      rm -f "$fifo" 2>/dev/null || true
      mkfifo "$fifo" 2>/dev/null || return 2
      ffmpeg -v error -nostdin -stream_loop -1 -i "$src" -vn -f s16le -acodec pcm_s16le -ar 44100 -ac 2 - >"$fifo" 2>/dev/null &
      FF_AUDIO_PIDS+=($!)
      case "$player" in
        paplay)  paplay --raw --format=s16le --rate=44100 --channels=2 "$fifo" </dev/null >/dev/null 2>&1 & ;;
        pw-play) pw-play --raw --format=s16 --rate=44100 --channels=2 "$fifo" </dev/null >/dev/null 2>&1 & ;;
        aplay)   aplay -q -f S16_LE -r 44100 -c 2 -t raw "$fifo" </dev/null >/dev/null 2>&1 & ;;
      esac
      FF_AUDIO_PIDS+=($!) ;;
    afplay)
      (
        _ap=0
        trap 'kill "$_ap" 2>/dev/null || true; exit 0' TERM INT
        while true; do
          afplay "$src" </dev/null >/dev/null 2>&1 &
          _ap=$!
          wait "$_ap" 2>/dev/null || break
        done
      ) &
      FF_AUDIO_PIDS+=($!) ;;
  esac
  return 0
}

_stop_video_audio() {
  local pid=""
  for pid in "${FF_AUDIO_PIDS[@]}"; do
    [ -n "$pid" ] && kill -TERM "$pid" 2>/dev/null || true
  done
  for pid in "${FF_AUDIO_PIDS[@]}"; do
    [ -n "$pid" ] && wait "$pid" 2>/dev/null || true
  done
  FF_AUDIO_PIDS=()
}

# Stream a video of ANY length (seconds to hours!) live right inside Fastfetch's logo area
# with sliding-window ffmpeg backpressure (<300KB temp usage, <0.3s startup, full loop, optional audio).
# render_mode: "kitty" (high-res kitten icat overlay) or "chafa" (any terminal).
# play_audio: 1 to play synced audio track alongside the video, 0 for muted.
_stream_video_in_logo_area() {
  local src="$1" render_mode="${2:-chafa}" play_audio="${3:-0}"
  shift 3 2>/dev/null || shift $#
  command -v ffmpeg &>/dev/null || return 1
  if [ "$render_mode" = "kitty" ]; then
    has_kitten || render_mode="chafa"
  fi
  if [ "$render_mode" = "chafa" ]; then
    command -v chafa &>/dev/null || return 1
  fi

  local cols="" lines="" info_w="" cw="" ch="" bw="" bh=""
  cols=$(tput cols 2>/dev/null || echo 100)
  lines=$(tput lines 2>/dev/null || echo 30)

  local -a info_lines=()
  local line=""
  while IFS= read -r line; do
    info_lines+=("$line")
  done < <(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe false "$@" 2>/dev/null)
  local n_info=${#info_lines[@]}

  info_w=$(printf '%s\n' "${info_lines[@]}" \
    | awk '{ gsub(/\033\[[0-9;?]*[a-zA-Z]/, ""); if (length($0) > m) m = length($0) } END { print m+0 }')
  [ "${info_w:-0}" -lt 20 ] && info_w=40

  local pos="" pad_top="0" pad_left="0" pad_right="4" cfg_w="" cfg_h=""
  IFS=$'\t' read -r pos pad_top pad_left pad_right cfg_w cfg_h < <(
    jq_read -r '[.logo.position // "left", (.logo.padding.top // 0 | tostring), (.logo.padding.left // 0 | tostring), (.logo.padding.right // 4 | tostring), (.logo.width // "" | tostring), (.logo.height // "" | tostring)] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'left\t0\t0\t4\t\t'
  )
  [ -z "$pos" ] && pos="left"
  is_numeric "$pad_top" || pad_top=0
  is_numeric "$pad_left" || pad_left=0
  is_numeric "$pad_right" || pad_right=4

  if [ "$render_mode" = "kitty" ]; then
    if [ "$pos" = "top" ]; then
      cw=$(( cols - pad_left - 2 ))
      [ "$cw" -lt 16 ] && cw=16; [ "$cw" -gt 64 ] && cw=64
      ch=$(( lines - n_info - 5 ))
      [ "$ch" -lt 8 ] && ch=8;   [ "$ch" -gt 28 ] && ch=28
    else
      cw=$(( cols - info_w - pad_left - pad_right - 2 ))
      [ "$cw" -lt 16 ] && cw=16; [ "$cw" -gt 64 ] && cw=64
      ch=$(( lines - pad_top - 4 ))
      [ "$ch" -lt 8 ] && ch=8;   [ "$ch" -gt 34 ] && ch=34
    fi
  else
    # Compact ~82% box for chafa
    if [ "$pos" = "top" ]; then
      cw=$(( (cols - pad_left - 2) * 82 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 48 ] && cw=48
      ch=$(( (lines - n_info - 5) * 82 / 100 ))
      [ "$ch" -lt 6 ] && ch=6;   [ "$ch" -gt 20 ] && ch=20
    else
      cw=$(( (cols - info_w - pad_left - pad_right - 2) * 82 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 44 ] && cw=44
      ch=$(( (lines - pad_top - 4) * 82 / 100 ))
      [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 24 ] && ch=24
    fi
  fi
  if is_numeric "$cfg_w" && [ "$cfg_w" -lt "$cw" ]; then cw="$cfg_w"; fi
  if is_numeric "$cfg_h" && [ "$cfg_h" -lt "$ch" ]; then ch="$cfg_h"; fi
  read -r bw bh < <(_calc_image_box "$src" "$cw" "$ch")

  local total_h=0 info_col=$(( pad_left + bw + pad_right + 1 ))
  local left_pad_str=""
  [ "$pad_left" -gt 0 ] && printf -v left_pad_str '%*s' "$pad_left" ""
  if [ "$pos" = "top" ]; then
    total_h=$(( pad_top + bh + 1 + n_info ))
  else
    local logo_h=$(( pad_top + bh ))
    total_h=$(( logo_h > n_info ? logo_h : n_info ))
  fi

  local stream_dir=""
  stream_dir=$(mktemp -d "${TMPDIR:-/tmp}/ff-vid.XXXXXX") || return 1

  # Reserve output block once so terminal scrolls before we anchor cursor coordinates
  local i=0
  for ((i = 0; i <= total_h; i++)); do printf '\n'; done
  printf '\033[%dA\r' $(( total_h + 1 ))

  # For Kitty mode, query anchor cursor row via DSR (\033[6n) so kitten icat places exact coordinates
  local logo_x="$pad_left" logo_y=0 icat_bin="" has_img_id=0
  if [ "$render_mode" = "kitty" ]; then
    local old_stty="" dsr="" row_str=""
    old_stty=$(stty -g </dev/tty 2>/dev/null || true)
    [ -n "$old_stty" ] && stty -echo -icanon min 0 time 3 </dev/tty 2>/dev/null || true
    printf '\033[6n' >/dev/tty 2>/dev/null || true
    IFS= read -r -d R -t 1 dsr </dev/tty 2>/dev/null || true
    [ -n "$old_stty" ] && stty "$old_stty" </dev/tty 2>/dev/null || true
    row_str="${dsr##*\[}"
    row_str="${row_str%%;*}"
    if is_numeric "${row_str:-}" && [ "$row_str" -ge 1 ]; then
      logo_y=$(( row_str - 1 + pad_top ))
      if command -v kitten &>/dev/null; then
        icat_bin="kitten icat"
      else
        icat_bin="kitty +kitten icat"
      fi
      $icat_bin --help 2>&1 | grep -q -- '--image-id' && has_img_id=1 || true
    else
      # Fallback cleanly to chafa streaming if terminal didn't answer DSR
      render_mode="chafa"
      command -v chafa &>/dev/null || { rm -rf "$stream_dir"; return 1; }
    fi
  fi

  local scale_w=320 fps=10
  [ "$render_mode" = "kitty" ] && scale_w=480
  local frame_ms=$(( 1000 / fps ))

  local status_hint="  (streaming video in logo area - press any key to stop)"
  if [ "$play_audio" -eq 1 ]; then
    if ! _video_has_audio "$src"; then
      status_hint="  (streaming video - no audio track found; press any key to stop)"
    elif _detect_audio_player >/dev/null 2>&1; then
      status_hint="  (playing video + audio in logo area - press any key to stop)"
    else
      status_hint="  (streaming video - install ffplay/mpv/paplay for --audio; press any key to stop)"
    fi
  fi

  # Start background sliding-window ffmpeg producer (loops entire video of any length)
  ffmpeg -v error -nostdin -stream_loop -1 -i "$src" \
    -vf "fps=${fps},scale='min(${scale_w},iw)':-1:flags=lanczos" \
    -q:v 4 "$stream_dir/f_%06d.jpg" >/dev/null 2>&1 &
  local ff_pid=$!

  local vid_stop=0 ff_paused=0 audio_started=0 audio_active=0 start_ms=0
  _stream_cleanup() {
    _stop_video_audio
    kill -CONT "$ff_pid" 2>/dev/null || true
    kill -TERM "$ff_pid" 2>/dev/null || true
    wait "$ff_pid" 2>/dev/null || true
    rm -rf "$stream_dir" 2>/dev/null || true
  }
  trap 'vid_stop=1' INT TERM HUP
  printf '\033[?25l'

  # In Kitty mode, print Fastfetch text layout ONCE; kitten icat paints the video layer independently!
  if [ "$render_mode" = "kitty" ]; then
    local r=0 buf=$'\033[?2026h'
    if [ "$pos" = "top" ]; then
      for ((r = 0; r < pad_top + bh + 1; r++)); do buf+=$'\033[K\n'; done
      for ((r = 0; r < n_info; r++)); do buf+="${info_lines[$r]:-}"$'\033[0m\033[K\n'; done
    else
      for ((r = 0; r < total_h; r++)); do
        if [ "$r" -lt "$n_info" ]; then
          buf+=$'\033['"${info_col}G${info_lines[$r]}"$'\033[0m'
        fi
        buf+=$'\033[K\n'
      done
    fi
    buf+=$'\033[2m'"${status_hint}"$'\033[0m\033[K'
    buf+=$'\033[?2026l'
    printf '%s' "$buf"
  fi

  local cur_idx=1 fcur="" fnext="" fhi="" flo="" wait_t=0 rrc=0
  while [ "$vid_stop" -eq 0 ]; do
    printf -v fcur  '%s/f_%06d.jpg' "$stream_dir" "$cur_idx"
    printf -v fnext '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 1 ))
    printf -v fhi   '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 12 ))
    printf -v flo   '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 5 ))

    # Sliding-window backpressure: keep <= ~15 frames (~250KB) on disk even for a 4-hour movie
    if [ -f "$fhi" ] && [ "$ff_paused" -eq 0 ]; then
      kill -STOP "$ff_pid" 2>/dev/null || true
      ff_paused=1
    elif [ ! -f "$flo" ] && [ "$ff_paused" -eq 1 ]; then
      kill -CONT "$ff_pid" 2>/dev/null || true
      ff_paused=0
    fi

    # Wait until next frame exists (guarantees fcur is completely flushed) or keypress
    wait_t=0
    while [ "$vid_stop" -eq 0 ] && [ ! -f "$fnext" ]; do
      if [ "$ff_paused" -eq 1 ]; then
        kill -CONT "$ff_pid" 2>/dev/null || true
        ff_paused=0
      fi
      if ! kill -0 "$ff_pid" 2>/dev/null; then
        [ -f "$fcur" ] && break
        vid_stop=1
        break
      fi
      rrc=0
      read -rsn1 -t 0.03 _ </dev/tty 2>/dev/null || rrc=$?
      [ "$rrc" -eq 0 ] && { vid_stop=1; break; }
      [ "$rrc" -eq 2 ] && sleep 0.03 2>/dev/null || true
      wait_t=$((wait_t + 1))
      [ "$wait_t" -gt 150 ] && { vid_stop=1; break; }
    done
    [ "$vid_stop" -ne 0 ] && break
    [ -f "$fcur" ] || { cur_idx=$((cur_idx + 1)); continue; }

    # Start audio at the exact moment frame 1 is ready to render so A/V starts in sync
    if [ "$audio_started" -eq 0 ]; then
      audio_started=1
      start_ms=$(_now_ms)
      if [ "$play_audio" -eq 1 ]; then
        _start_video_audio "$src" "$stream_dir" && audio_active=1 || audio_active=0
      fi
    fi

    if [ "$render_mode" = "kitty" ]; then
      printf '\033[?2026h' >/dev/tty 2>/dev/null || true
      if [ "$has_img_id" -eq 1 ]; then
        $icat_bin --stdin=no --transfer-mode=file --image-id=42069 --place="${bw}x${bh}@${logo_x}x${logo_y}" "$fcur" >/dev/tty 2>/dev/null || true
      else
        $icat_bin --stdin=no --transfer-mode=file --place="${bw}x${bh}@${logo_x}x${logo_y}" "$fcur" >/dev/tty 2>/dev/null || true
      fi
      printf '\033[?2026l' >/dev/tty 2>/dev/null || true
    else
      local -a flines=()
      local fline="" r=0 buf=$'\033[?2026h'
      while IFS= read -r fline; do
        flines+=("$fline")
      done < <(chafa --animate=off -f symbols --size="${bw}x${bh}" "$fcur" 2>/dev/null | sed $'s/\033\\[K//g; s/\r//g')
      if [ "$pos" = "top" ]; then
        for ((r = 0; r < pad_top; r++)); do buf+=$'\033[K\n'; done
        for ((r = 0; r < bh; r++)); do buf+="${left_pad_str}${flines[$r]:-}"$'\033[0m\033[K\n'; done
        buf+=$'\033[K\n'
        for ((r = 0; r < n_info; r++)); do buf+="${info_lines[$r]:-}"$'\033[0m\033[K\n'; done
      else
        for ((r = 0; r < total_h; r++)); do
          local gr=$(( r - pad_top ))
          if [ "$gr" -ge 0 ] && [ "$gr" -lt "${#flines[@]}" ]; then
            buf+="${left_pad_str}${flines[$gr]}"$'\033[0m'
          fi
          if [ "$r" -lt "$n_info" ]; then
            buf+=$'\033['"${info_col}G${info_lines[$r]}"$'\033[0m'
          fi
          buf+=$'\033[K\n'
        done
      fi
      buf+=$'\033[2m'"${status_hint}"$'\033[0m\033[K'
      buf+=$'\033[?2026l'
      printf '%s' "$buf"
    fi

    rm -f "$fcur" 2>/dev/null || true

    # Wall-clock frame pacing (keeps video locked in sync with audio)
    local sleep_t="0.08"
    if [ "$start_ms" -gt 0 ]; then
      local now_ms=0 target_ms=0 rem_ms=0
      now_ms=$(_now_ms)
      target_ms=$(( start_ms + cur_idx * frame_ms ))
      rem_ms=$(( target_ms - now_ms ))
      if [ "$rem_ms" -gt 5 ]; then
        [ "$rem_ms" -gt 200 ] && rem_ms=200
        printf -v sleep_t '0.%03d' "$rem_ms"
      else
        sleep_t="0.005"
        if [ "$audio_active" -eq 1 ] && [ "$rem_ms" -lt -250 ]; then
          local fskip=""
          printf -v fskip '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 2 ))
          if [ -f "$fnext" ] && [ -f "$fskip" ]; then
            rm -f "$fnext" 2>/dev/null || true
            cur_idx=$((cur_idx + 1))
          fi
        fi
      fi
    fi

    rrc=0
    read -rsn1 -t "$sleep_t" _ </dev/tty 2>/dev/null || rrc=$?
    if [ "$rrc" -eq 0 ]; then
      break
    elif [ "$rrc" -eq 2 ]; then
      sleep "$sleep_t" 2>/dev/null || sleep 1
    fi

    [ "$vid_stop" -ne 0 ] && break
    [ "$render_mode" = "chafa" ] && printf '\033[%dA\r' "$total_h"
    cur_idx=$((cur_idx + 1))
  done

  _stream_cleanup
  printf '\r\033[K\033[?25h'
  trap - INT TERM HUP
  return 0
}

play_gif_fetch() {
  local src="" raw="${1:-}" play_audio="${2:-0}"
  if [ -z "$raw" ]; then
    raw=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
  fi
  if [ -n "$raw" ]; then
    src=$(_resolve_logo_file "$raw" 1 || true)
  fi
  if [ -z "$src" ] || [ ! -f "$src" ]; then
    echo "No GIF or video logo set yet. Set one first with: ff logo /path/to/file.gif (or .mp4/.webp)"
    return 1
  fi
  if [ "$play_audio" -eq 1 ] && is_video_ext "$src"; then
    local v_mode="chafa"
    in_kitty_native && has_kitten && v_mode="kitty"
    _stream_video_in_logo_area "$src" "$v_mode" 1 && return 0
  fi
  if in_kitty_native && has_kitten; then
    if is_video_ext "$src"; then
      local vdur=999
      vdur=$(_video_duration_sec "$src")
      if [ "$vdur" -gt 8 ]; then
        _stream_video_in_logo_area "$src" "kitty" "$play_audio" && return 0
      fi
    fi
    local play_src="" dims="" axis="" bw="" bh=""
    play_src=$(_prepare_media_for_fastfetch "$src" "kitty-icat" "auto" 2>/dev/null || echo "$src")
    dims=$(logo_fit_dims kitty-icat "$src" 2>/dev/null || true)
    if [ -n "$dims" ]; then
      read -r axis bw bh <<< "$dims"
    fi
    [ -z "$bw" ] && bw=36
    [ -z "$bh" ] && bh=18
    fastfetch --config "$CONFIG_FILE" --logo-type kitty-icat --logo "$play_src" --logo-width "$bw" --logo-height "$bh" --pipe false 2>&1 || true
    return 0
  fi
  if is_video_ext "$src"; then
    local vdur=999
    vdur=$(_video_duration_sec "$src")
    if [ "$vdur" -gt 8 ]; then
      _stream_video_in_logo_area "$src" "chafa" "$play_audio" && return 0
    fi
  fi
  if _render_gif_in_logo_area "$src"; then
    return 0
  fi
  if command -v chafa &>/dev/null; then
    local cols="" lines="" bw="" bh="" play_src=""
    play_src=$(_prepare_media_for_fastfetch "$src" "chafa" "static" 2>/dev/null || echo "$src")
    cols=$(tput cols 2>/dev/null || echo 80)
    lines=$(tput lines 2>/dev/null || echo 24)
    read -r bw bh < <(_calc_image_box "$src" $(( cols * 4 / 10 )) $(( lines * 6 / 10 )))
    echo -e "${C_DIM}Playing animated media via chafa (press Ctrl+C to stop)...${C_RST}"
    chafa --animate=on --size="${bw}x${bh}" "$play_src" || true
    return 0
  fi
  warn "Animated media playback requires Kitty (kitten icat) or chafa + imagemagick/ffmpeg."
  return 1
}

FF_IS_IMAGE=0
FF_RUNTIME_LOGO_TYPE=""
auto_logo_mode() {
  local src="" t="" resolved=""
  IFS=$'\t' read -r t src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  FF_IS_IMAGE=0
  FF_RUNTIME_LOGO_TYPE=""
  if [ -n "$src" ] && resolved=$(_resolve_logo_file "$src" 1); then
    src="$resolved"
  fi
  if [ -n "$src" ] && [ -f "$src" ] && is_media_ext "$src"; then
    FF_IS_IMAGE=1
    if in_kitty; then
      case "$t" in
        chafaRaw|iterm|sixel)
          # User explicitly picked chafaRaw/iterm/sixel: respect it
          return 0 ;;
        kitty-icat)
          has_kitten || FF_RUNTIME_LOGO_TYPE=$(_best_kitty_type "$src")
          return 0 ;;
        kitty-direct)
          if { is_gif_ext "$src" || is_video_ext "$src" || is_webp_ext "$src"; } && has_kitten; then
            FF_RUNTIME_LOGO_TYPE="kitty-icat"
          elif ! is_png_ext "$src"; then
            FF_RUNTIME_LOGO_TYPE=$(_best_kitty_type "$src")
          fi
          return 0 ;;
        kitty)
          if { is_gif_ext "$src" || is_video_ext "$src" || is_webp_ext "$src"; } && has_kitten; then
            FF_RUNTIME_LOGO_TYPE="kitty-icat"
          elif in_kitty_native && has_kitten; then
            FF_RUNTIME_LOGO_TYPE="kitty-icat"
          fi
          return 0 ;;
        *)
          # In Kitty-capable terminals, ALWAYS upgrade chafa/auto/file to native Kitty graphics!
          FF_RUNTIME_LOGO_TYPE=$(_best_kitty_type "$src")
          return 0 ;;
      esac
    else
      # Non-Kitty terminal: gracefully fall back to chafa at runtime WITHOUT clobbering saved Kitty config
      case "$t" in
        chafa|chafaRaw|iterm|sixel) return 0 ;;
        *) FF_RUNTIME_LOGO_TYPE="chafa"; return 0 ;;
      esac
    fi
  else
    # Not a media file (or no image set yet): fall back to auto at runtime without losing saved preference
    if is_image_type "$t"; then
      FF_RUNTIME_LOGO_TYPE="auto"
    fi
  fi
}

# ── OS Name ──────────────────────────────────────────────────
get_osname() {
  local val
  val=$(jq_read -r '.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS") | .format // ""' "$CONFIG_FILE")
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
    has_custom=$(jq_read '[.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS")] | length' "$CONFIG_FILE")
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

# ── Logo Colors & Themes ────────────────────────────────────
get_colors() {
  jq_read -r '(.logo.color // {}) | to_entries[] | select(.value != "") | "\(.key): \(.value)"' "$CONFIG_FILE" 2>/dev/null || true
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
  echo -e "Logo color $slot set to: $(_hex_swatch "$color_val") $color_val"
}

apply_color_theme() {
  local theme="${1:-}"
  if [ "$theme" = "random" ] || [ "$theme" = "rand" ]; then
    local all_themes=(nord catppuccin dracula gruvbox tokyonight rosepine monokai matrix sunset ocean everforest kanagawa)
    theme="${all_themes[$(( RANDOM % ${#all_themes[@]} ))]}"
  fi
  case "$theme" in
    nord)
      jq_apply '.logo.color = {"1":"#88C0D0","2":"#81A1C1","3":"#5E81AC","4":"#8FBCBB","5":"#A3BE8C","6":"#B48EAD"}' ;;
    catppuccin|mocha)
      jq_apply '.logo.color = {"1":"#CBA6F7","2":"#89B4FA","3":"#94E2D5","4":"#F5C2E7","5":"#FAB387","6":"#A6E3A1"}' ;;
    dracula)
      jq_apply '.logo.color = {"1":"#BD93F9","2":"#FF79C6","3":"#8BE9FD","4":"#50FA7B","5":"#FFB86C","6":"#FF5555"}' ;;
    gruvbox)
      jq_apply '.logo.color = {"1":"#FABD2F","2":"#FE8019","3":"#FB4934","4":"#B8BB26","5":"#83A598","6":"#D3869B"}' ;;
    tokyonight|tokyo)
      jq_apply '.logo.color = {"1":"#7AA2F7","2":"#7DCFFF","3":"#BB9AF7","4":"#9ECE6A","5":"#E0AF68","6":"#F7768E"}' ;;
    rosepine|rose)
      jq_apply '.logo.color = {"1":"#EBBCBA","2":"#C4A7E7","3":"#9CCFD8","4":"#F6C177","5":"#31748F","6":"#EB6F92"}' ;;
    monokai)
      jq_apply '.logo.color = {"1":"#A6E22E","2":"#F92672","3":"#66D9EF","4":"#FD971F","5":"#AE81FF","6":"#E6DB74"}' ;;
    matrix|hacker)
      jq_apply '.logo.color = {"1":"#00FF7F","2":"#32CD32","3":"#228B22","4":"#006400","5":"#7CFC00"}' ;;
    sunset|fire)
      jq_apply '.logo.color = {"1":"#FF6347","2":"#FF8C00","3":"#FFD700","4":"#DC143C","5":"#FF1493"}' ;;
    ocean|cyan)
      jq_apply '.logo.color = {"1":"#00FFFF","2":"#00BFFF","3":"#1E90FF","4":"#40E0D0","5":"#4169E1"}' ;;
    everforest|forest)
      jq_apply '.logo.color = {"1":"#A7C080","2":"#83C092","3":"#7FBBB3","4":"#DBBC7F","5":"#E69875","6":"#D699B6"}' ;;
    kanagawa|wave)
      jq_apply '.logo.color = {"1":"#7E9CD8","2":"#7FB4CA","3":"#957FB8","4":"#98BB6C","5":"#E6C384","6":"#E46876"}' ;;
    *)
      echo "Unknown color theme: $theme"
      echo "Available: nord, catppuccin, dracula, gruvbox, tokyonight, rosepine, monokai, matrix, sunset, ocean, everforest, kanagawa, random"
      return 1 ;;
  esac
  echo "Applied logo color theme: $theme"
}

reset_colors() { jq_apply '.logo.color = {}'; echo "All logo color overrides cleared"; }

list_color_names() {
  color_map | awk '{print $1}' | sort
}

search_colors() {
  local term="$1" n="" h="" found=0
  shopt -s nocasematch
  while read -r n h; do
    [ -z "$n" ] && continue
    if [[ "$n" == *"$term"* ]]; then
      printf '  %b %-22s %s\n' "$(_hex_swatch "$h")" "$n" "$h"
      found=1
    fi
  done < <(color_map)
  shopt -u nocasematch
  [ "$found" -eq 0 ] && echo "No colors matching '$term'"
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
  jq_read -r '.modules[] | if type == "object" then (if .type == "custom" and .key == "OS" then "os" else .type end) else . end' "$CONFIG_FILE"
}
show_module() {
  jq_read --arg n "$1" '.modules[] | select(if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)' "$CONFIG_FILE"
}
module_exists() {
  jq_read -r --arg n "$1" '[.modules[] | select(if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)] | length' "$CONFIG_FILE"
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

# Smart typed property setter: preserves booleans, null, and integers
set_module() {
  local name="$1" key="$2" value="$3"
  local val_flag="--arg"
  case "$value" in
    true|false|null) val_flag="--argjson" ;;
    *) is_numeric "$value" && val_flag="--argjson" || true ;;
  esac
  local is_string
  is_string=$(jq_read -r --arg n "$name" '[.modules[] | select(type == "string" and . == $n)] | length' "$CONFIG_FILE")
  if [ "$is_string" -gt 0 ]; then
    jq_apply --arg n "$name" --arg k "$key" "$val_flag" v "$value" '
      (.modules | to_entries[] | select(.value == $n)) as $e |
      .modules[$e.key] = {type: $n, ($k): $v}
    '
  else
    local is_obj
    is_obj=$(jq_read -r --arg n "$name" '[.modules[] | select(type == "object") | select(.type == $n or ($n == "os" and .type == "custom" and .key == "OS"))] | length' "$CONFIG_FILE")
    [ "$is_obj" -eq 0 ] && { echo "Module '$name' not found"; return 0; }
    jq_apply --arg n "$name" --arg k "$key" "$val_flag" v "$value" \
      '(.modules[] | select(type == "object") | select(.type == $n or ($n == "os" and .type == "custom" and .key == "OS")))[$k] = $v'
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
  local total; total=$(jq_read '.modules | length' "$CONFIG_FILE")
  [ "$new_pos" -lt 1 ] || [ "$new_pos" -gt "$total" ] && { echo "Position must be between 1 and $total"; return 0; }
  local idx=$((new_pos - 1))
  jq_apply --arg n "$name" --argjson p "$idx" '
    (.modules | to_entries[] | select(.value | if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)) as $e |
    .modules = (.modules[:$e.key] + .modules[$e.key+1:]) |
    .modules = (.modules[:$p] + [$e.value] + .modules[$p:])
  '
  echo "Moved '$name' to position $new_pos"
}

swap_module_idx() {
  local i="$1" j="$2"
  jq_apply --argjson i "$i" --argjson j "$j" '
    .modules[$i] as $a | .modules[$j] as $b |
    .modules[$i] = $b | .modules[$j] = $a
  '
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
    server)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","packages","shell","cpu","memory","swap",{"type":"disk","folders":"/"},"localip","loadavg","processes","users","break","colors"]' ;;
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
    default|minimal|neofetch|hardware|server|full) ;;
    "") echo "Usage: fastfetch-config preset <default|minimal|neofetch|hardware|server|full>"; return 1 ;;
    *) echo "Unknown preset: $name"; echo "Presets: default, minimal, neofetch, hardware, server, full"; return 1 ;;
  esac
  mods=$(preset_modules "$name")
  [ -n "$mods" ] || { echo "Couldn't build the '$name' preset"; return 1; }
  count=$(printf '%s' "$mods" | jq 'length')
  backup_config "pre-preset-$name-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  jq_apply --argjson m "$mods" '.modules = $m'
  echo "Applied '$name' preset ($count modules, backup saved)"
}

# ── Named Profiles ───────────────────────────────────────────
manage_profile() {
  local sub="${1:-}" name="${2:-}"
  mkdir -p "$PROFILES_DIR"
  case "$sub" in
    list|"")
      shopt -s nullglob; local files=("$PROFILES_DIR"/*.jsonc); shopt -u nullglob
      if [ ${#files[@]} -eq 0 ]; then
        echo "No saved profiles in $PROFILES_DIR"
        echo "Save one with: ff profile save <name>"
        return 0
      fi
      echo "Saved profiles:"
      for f in "${files[@]}"; do
        printf '  %-24s (%s)\n' "$(basename "$f" .jsonc)" "$(stat_mtime_str "$f")"
      done ;;
    save|create)
      [ -z "$name" ] && { echo "Usage: fastfetch-config profile save <name>"; return 1; }
      cp -f "$CONFIG_FILE" "$PROFILES_DIR/$name.jsonc"
      ok "Saved profile '$name'" ;;
    load|use|apply)
      [ -z "$name" ] && { echo "Usage: fastfetch-config profile load <name>"; return 1; }
      local src="$PROFILES_DIR/$name.jsonc"
      [ ! -f "$src" ] && { echo "Profile '$name' not found"; return 1; }
      cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
      cp -f "$src" "$CONFIG_FILE"
      rm -f "$FIT_CACHE" "$SCALED_META" 2>/dev/null || true
      ok "Loaded profile '$name'" ;;
    delete|remove|rm)
      [ -z "$name" ] && { echo "Usage: fastfetch-config profile delete <name>"; return 1; }
      local src="$PROFILES_DIR/$name.jsonc"
      [ ! -f "$src" ] && { echo "Profile '$name' not found"; return 1; }
      rm -f "$src"
      echo "Deleted profile '$name'" ;;
    *)
      echo "Usage: fastfetch-config profile <list|save|load|delete> [name]" ;;
  esac
}

show_diag() {
  local r=""; r="$r$(command -v jq &>/dev/null && echo "jq: $(jq --version 2>/dev/null || echo '?')" || echo "jq: NOT FOUND")"
  r="$r\nfastfetch: $(fastfetch --version 2>/dev/null | head -n 1 || echo 'NOT FOUND')"
  r="$r\nBash: ${BASH_VERSION:-?}"
  r="$r\nConfig: $CONFIG_FILE ($([ -f "$CONFIG_FILE" ] && echo 'exists' || echo 'MISSING'))"
  r="$r\nLogos: $LOGOS_DIR ($([ -d "$LOGOS_DIR" ] && echo "$(ls "$LOGOS_DIR" 2>/dev/null | wc -l | tr -d ' ') files" || echo 'MISSING'))"
  r="$r\nBackups: $BACKUP_DIR ($([ -d "$BACKUP_DIR" ] && echo "$(ls "$BACKUP_DIR" 2>/dev/null | wc -l | tr -d ' ') files" || echo 'MISSING'))"
  r="$r\nProfiles: $PROFILES_DIR ($([ -d "$PROFILES_DIR" ] && echo "$(ls "$PROFILES_DIR" 2>/dev/null | wc -l | tr -d ' ') files" || echo '0 files'))"
  r="$r\nLogo cache: $([ -f "$LOGOS_CACHE" ] && echo "warm ($(($(wc -l < "$LOGOS_CACHE" | tr -d ' ') - 1)) logos)" || echo "cold")"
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
    read -r ans </dev/tty 2>/dev/null || { echo "Non-interactive shell - aborting"; return 0; }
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
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  cp -f "$src" "$CONFIG_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" 2>/dev/null || true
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
    echo "diff not found - install diffutils to see a proper diff"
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
  IFS=$'\t' read -r logo_type logo_src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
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
  mkdir -p "$BACKUP_DIR" "$PROFILES_DIR"
  shopt -s nullglob
  local baks=("$BACKUP_DIR"/*.jsonc)
  local profs=("$PROFILES_DIR"/*.jsonc)
  shopt -u nullglob
  echo "  Backups:    ${#baks[@]}"
  echo "  Profiles:   ${#profs[@]}"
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

# ── Open config in $EDITOR with post-edit validation ─────────
edit_config() {
  local ed="${VISUAL:-${EDITOR:-}}"
  if [ -z "$ed" ]; then
    for cand in nano vim nvim vi; do
      command -v "$cand" &>/dev/null && { ed="$cand"; break; }
    done
  fi
  [ -z "$ed" ] && die "No editor found - set \$EDITOR"
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  "$ed" "$CONFIG_FILE"
  if jq_read . "$CONFIG_FILE" >/dev/null 2>&1; then
    rm -f "$FIT_CACHE" "$SCALED_META" 2>/dev/null || true
    ok "Config saved and validated"
  else
    warn "Warning: $CONFIG_FILE has invalid JSON syntax! Run 'ff undo' to revert."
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
    local url="$1" tmp_inst="" rc=0
    tmp_inst=$(mktemp "${TMPDIR:-/tmp}/ff-update.XXXXXX") || return 1
    if ! curl -fsSL --connect-timeout 10 --max-time 60 "$url" -o "$tmp_inst"; then
      rm -f "$tmp_inst"
      err "Failed to download installer from $url"
      return 1
    fi
    if ! head -n 1 "$tmp_inst" | grep -q '^#!'; then
      rm -f "$tmp_inst"
      err "Downloaded file does not look like a valid installer script."
      return 1
    fi
    bash "$tmp_inst" -nodelete || rc=$?
    rm -f "$tmp_inst"
    return "$rc"
  }

  if [ "$target" = "testing" ]; then
    if [ "$mode" = "check" ]; then
      echo "The testing build is always the newest and is installed with:"
      echo "  bash <(curl -sL $TESTING_SCRIPT)"
      return 0
    fi
    echo "Installing the latest testing build..."
    do_install "$TESTING_SCRIPT"
    exit $?
  fi

  if [ "$VERSION" = "git-testing" ]; then
    if [ "$mode" = "check" ]; then
      echo "You're on the testing build, which is always the newest."
      echo "Run 'ff update' to install the latest stable build."
      return 0
    fi
    echo "Installing the latest stable build..."
    do_install "$STABLE_SCRIPT"
    exit $?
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
  if do_install "$STABLE_SCRIPT"; then
    ok "fastfetch-config updated to $remote_version"
    exit 0
  fi
  exit 1
}

check_update_quiet() {
  [ "$VERSION" = "git-testing" ] && return 0
  mkdir -p "$BACKUP_DIR"
  local cache_file="$BACKUP_DIR/.update_check" remote_version=""
  if [ -f "$cache_file" ]; then
    local age=$(( $(date +%s) - $(stat_mtime "$cache_file") ))
    if [ "$age" -lt 86400 ]; then
      remote_version=$(tr -d '[:space:]' < "$cache_file" 2>/dev/null || true)
      if [ -n "$remote_version" ] && version_lt "$VERSION" "$remote_version"; then
        echo "[update] Version $remote_version available! Run 'ff update' to install the latest build."
      fi
      return 0
    fi
  fi
  # Refresh update cache asynchronously so `ff` never blocks on network latency
  (
    rv=$(curl -sL --connect-timeout 2 --max-time 3 \
      "https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/autoupdate_latestversion" 2>/dev/null \
      | tr -d '[:space:]' || true)
    [ -n "$rv" ] && printf '%s\n' "$rv" > "$cache_file"
  ) >/dev/null 2>&1 &
}

# ── Logo preview / export / import ──────────────────────────
preview_logo() {
  auto_logo_mode
  local t; t=$(jq_read -r '.logo.type // "auto"' "$CONFIG_FILE")
  echo "Logo type: $t${FF_RUNTIME_LOGO_TYPE:+ (runtime: $FF_RUNTIME_LOGO_TYPE)}"
  echo "Source: $(get_logo)"
  echo "Position: $(jq_read -r '.logo.position // "left"' "$CONFIG_FILE")"
  echo "Logo dir: $LOGOS_DIR"
  if is_image_type "$t"; then
    local w h
    w=$(jq_read -r '.logo.width // "auto"' "$CONFIG_FILE")
    h=$(jq_read -r '.logo.height // "auto"' "$CONFIG_FILE")
    echo "Dimensions: ${w}x${h}"
    case "$t" in
      kitty|kitty-direct|kitty-icat)
        if in_kitty; then
          echo "Terminal: Kitty graphics protocol supported$(has_kitten && echo ' (kitten available, animated GIFs supported)' || echo '')"
        else
          echo "Terminal: not Kitty-compatible (will fall back to chafa at runtime)"
        fi ;;
    esac
  fi
}

export_config() {
  local file; file=$(_expand_path "${1:-fastfetch-config-export-$(date +%Y%m%d).jsonc}")
  cp "$CONFIG_FILE" "$file"
  echo "Config exported to $file"
}

import_config() {
  local file; file=$(_expand_path "${1:-}")
  [ ! -f "$file" ] && { echo "File not found: $file"; return 1; }
  if ! jq_read . "$file" >/dev/null 2>&1; then
    echo "Error: '$file' is not valid JSON/JSONC - import aborted"
    return 1
  fi
  backup_config "pre-import-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  cp -f "$file" "$CONFIG_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" 2>/dev/null || true
  echo "Config imported from $file (backup saved)"
}

# ── Randomize logo + theme combo & Benchmark ────────────────
shuffle_setup() {
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  _SKIP_UNDO=1
  set_random_logo || { _SKIP_UNDO=0; return 1; }
  apply_color_theme random || true
  _SKIP_UNDO=0
  echo "Tip: run 'ff undo' to revert this combo"
  if [ -t 1 ] && command -v fastfetch &>/dev/null; then
    echo ""
    fastfetch --config "$CONFIG_FILE" || true
  fi
}

bench_fastfetch() {
  local runs="${1:-5}"
  is_numeric "$runs" || runs=5
  [ "$runs" -lt 1 ] && runs=1
  [ "$runs" -gt 20 ] && runs=20
  command -v fastfetch &>/dev/null || die "fastfetch is not installed"
  echo "Benchmarking fastfetch with current config ($runs runs)..."
  local i=0 t0=0 t1=0 ms=0 min=999999 max=0 sum=0
  local has_ms=0
  if date +%s%3N 2>/dev/null | grep -Eq '^[0-9]{13,}$'; then
    has_ms=1
  fi
  for ((i=1; i<=runs; i++)); do
    if [ "$has_ms" -eq 1 ]; then
      t0=$(date +%s%3N)
      fastfetch --config "$CONFIG_FILE" --pipe >/dev/null 2>&1 || true
      t1=$(date +%s%3N)
      ms=$((t1 - t0))
    else
      t0=$(awk 'BEGIN{srand(); print systime()}' 2>/dev/null || date +%s)
      fastfetch --config "$CONFIG_FILE" --pipe >/dev/null 2>&1 || true
      t1=$(awk 'BEGIN{srand(); print systime()}' 2>/dev/null || date +%s)
      ms=$(( (t1 - t0) * 1000 ))
    fi
    printf '  run %d: %d ms\n' "$i" "$ms"
    [ "$ms" -lt "$min" ] && min="$ms"
    [ "$ms" -gt "$max" ] && max="$ms"
    sum=$((sum + ms))
  done
  local avg=$(( sum / runs ))
  echo "Summary: min=${min}ms  avg=${avg}ms  max=${max}ms"
}

# ── Doctor (with --fix auto-repair) ─────────────────────────
_doctor_nix_install() {
  local pkgs=("$@")
  [ ${#pkgs[@]} -eq 0 ] && return 0
  if command -v nix &>/dev/null && [ ! -e "${HOME}/.nix-profile/manifest.nix" ]; then
    local refs=() p
    for p in "${pkgs[@]}"; do refs+=("nixpkgs#${p}"); done
    echo "  [INFO] Installing via nix profile: ${refs[*]}"
    if nix --extra-experimental-features "nix-command flakes" profile install "${refs[@]}" \
      || nix --extra-experimental-features "nix-command flakes" profile add "${refs[@]}"; then
      hash -r 2>/dev/null || true
      return 0
    fi
  fi
  if command -v nix-env &>/dev/null; then
    local prefix="" p
    if command -v nix-instantiate &>/dev/null; then
      if nix-instantiate --eval -E '<nixos>' &>/dev/null; then prefix="nixos"
      elif nix-instantiate --eval -E '<nixpkgs>' &>/dev/null; then prefix="nixpkgs"; fi
    fi
    if [ -n "$prefix" ]; then
      local attrs=()
      for p in "${pkgs[@]}"; do attrs+=("${prefix}.${p}"); done
      echo "  [INFO] Installing via nix-env: ${attrs[*]}"
      nix-env -iA "${attrs[@]}" && { hash -r 2>/dev/null || true; return 0; }
    else
      nix-env -f https://github.com/NixOS/nixpkgs/archive/nixos-unstable.tar.gz -iA "${pkgs[@]}" \
        && { hash -r 2>/dev/null || true; return 0; }
    fi
  fi
  return 1
}

doctor() {
  local autofix=0
  [ "${1:-}" = "--fix" ] || [ "${1:-}" = "fix" ] && autofix=1
  echo "Checking fastfetch-config setup..."
  local issues=0
  local nix_missing=()

  if [ -f /etc/NIXOS ] && [ "$autofix" -eq 1 ]; then
    command -v jq &>/dev/null || nix_missing+=(jq)
    command -v fastfetch &>/dev/null || nix_missing+=(fastfetch)
    command -v chafa &>/dev/null || nix_missing+=(chafa)
    if ! command -v convert &>/dev/null && ! command -v magick &>/dev/null; then
      nix_missing+=(imagemagick)
    fi
    command -v ffmpeg &>/dev/null || nix_missing+=(ffmpeg)
    if [ ${#nix_missing[@]} -gt 0 ]; then
      if _doctor_nix_install "${nix_missing[@]}"; then
        echo "  [FIXED] Installed NixOS deps: ${nix_missing[*]}"
      else
        echo "  [WARN] Could not auto-install NixOS deps: ${nix_missing[*]}"
      fi
    fi
    nix_missing=()
  fi

  command -v jq &>/dev/null && echo "  [OK] jq found ($(jq --version 2>/dev/null || echo 'ok'))" \
    || { echo "  [FAIL] jq not found"; issues=$((issues+1)); nix_missing+=(jq); }
  command -v fastfetch &>/dev/null && echo "  [OK] fastfetch found ($(fastfetch --version 2>/dev/null | head -n 1 || echo 'ok'))" \
    || { echo "  [FAIL] fastfetch not found"; issues=$((issues+1)); nix_missing+=(fastfetch); }
  command -v chafa &>/dev/null && echo "  [OK] chafa found (image rendering ready)" \
    || { echo "  [WARN] chafa not found (optional, needed for non-Kitty image logos)"; nix_missing+=(chafa); }
  if ! command -v convert &>/dev/null && ! command -v magick &>/dev/null; then
    echo "  [WARN] imagemagick not found (optional, used for image/WebP/GIF conversion)"
    nix_missing+=(imagemagick)
  else
    echo "  [OK] imagemagick found"
  fi
  command -v ffmpeg &>/dev/null && echo "  [OK] ffmpeg found (video & extra format logos ready)" \
    || { echo "  [WARN] ffmpeg not found (optional, needed for mp4/webm/mkv video logos)"; nix_missing+=(ffmpeg); }
  local _aplayer=""
  _aplayer=$(_detect_audio_player 2>/dev/null || true)
  if [ -n "$_aplayer" ]; then
    echo "  [OK] Audio playback ready ($_aplayer) for 'ff --audio'"
  else
    echo "  [INFO] No audio player found (optional: install ffplay, mpv, or paplay for 'ff --audio')"
  fi
  if [ -f /etc/NIXOS ] && [ ${#nix_missing[@]} -gt 0 ]; then
    echo "  [HINT] On NixOS: run 'ff doctor --fix' to install via nix profile, or add to configuration.nix:"
    echo "         environment.systemPackages = with pkgs; [ ${nix_missing[*]} ];"
  fi
  if in_kitty; then
    local kextra=""
    has_kitten && kextra=", kitten icat available for animated GIFs/WebPs/videos"
    echo "  [OK] Terminal graphics: Kitty protocol detected (native images supported${kextra})"
  elif [ "${TERM_PROGRAM:-}" = "iTerm.app" ]; then
    echo "  [OK] Terminal graphics: iTerm2 detected"
  else
    echo "  [INFO] Terminal: ${TERM:-unknown} (chafa handles static & animated logos side-by-side)"
  fi
  case ":${PATH}:" in
    *":${HOME}/.local/bin:"*) echo "  [OK] ~/.local/bin is in PATH" ;;
    *)
      if [ -f /etc/NIXOS ]; then
        echo "  [WARN] ~/.local/bin is not in PATH (set 'environment.localBinInPath = true;' in configuration.nix or 'home.sessionPath = [ \"\$HOME/.local/bin\" ];' in home.nix)"
      else
        echo "  [WARN] ~/.local/bin is not in PATH (add it to your shell rc)"
      fi ;;
  esac
  if [ -f "$CONFIG_FILE" ]; then
    if jq_read . "$CONFIG_FILE" &>/dev/null; then
      echo "  [OK] Config file is valid JSON/JSONC"
    else
      if [ "$autofix" -eq 1 ]; then
        cp -f "$CONFIG_FILE" "$BACKUP_DIR/corrupt-$(date +%Y%m%d-%H%M%S).jsonc" 2>/dev/null || true
        gen_default_config > "$CONFIG_FILE"
        echo "  [FIXED] Backed up corrupt config and regenerated valid default"
      else
        echo "  [FAIL] Config file is not valid JSON (run 'ff doctor --fix' to repair)"
        issues=$((issues+1))
      fi
    fi
  else
    if [ "$autofix" -eq 1 ]; then
      mkdir -p "$CONFIG_DIR"
      gen_default_config > "$CONFIG_FILE"
      echo "  [FIXED] Created default config at $CONFIG_FILE"
    else
      echo "  [FAIL] Config file not found at $CONFIG_FILE"
      issues=$((issues+1))
    fi
  fi
  for d in "$LOGOS_DIR" "$BACKUP_DIR" "$PROFILES_DIR"; do
    if [ -d "$d" ]; then
      echo "  [OK] Directory exists: $d"
    elif [ "$autofix" -eq 1 ]; then
      mkdir -p "$d"
      echo "  [FIXED] Created directory: $d"
    else
      echo "  [WARN] Missing directory: $d"
    fi
  done
  if [ "$autofix" -eq 1 ]; then
    rm -f "$LOGOS_CACHE" "$FIT_CACHE" "$SCALED_CACHE" "$SCALED_META" 2>/dev/null || true
    echo "  [FIXED] Cleared stale logo & terminal fit caches"
  fi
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
      COMPREPLY=( $(compgen -W "fit preview install random width height size padding position auto none ${_lfiles}" -- "$cur") ); return ;;
    color)     COMPREPLY=( $(compgen -W "list names search theme reset" -- "$cur") ); return ;;
    theme)     COMPREPLY=( $(compgen -W "nord catppuccin dracula gruvbox tokyonight rosepine monokai matrix sunset ocean everforest kanagawa random" -- "$cur") ); return ;;
    display)   COMPREPLY=( $(compgen -W "show separator color compact reset" -- "$cur") ); return ;;
    chafa)     COMPREPLY=( $(compgen -W "on off raw fit size" -- "$cur") ); return ;;
    kitty)     COMPREPLY=( $(compgen -W "on icat direct protocol off size" -- "$cur") ); return ;;
    gif|video)
      local _ldir="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch/logos"
      local _lfiles=""
      [ -d "$_ldir" ] && _lfiles=$(ls -1 "$_ldir" 2>/dev/null | tr '\n' ' ')
      COMPREPLY=( $(compgen -W "play --audio ${_lfiles}" -- "$cur") ); return ;;
    image)     COMPREPLY=( $(compgen -W "on raw off" -- "$cur") ); return ;;
    module|var|variable) COMPREPLY=( $(compgen -W "list add remove move set eset reset show toggle" -- "$cur") ); return ;;
    preset)    COMPREPLY=( $(compgen -W "default minimal neofetch hardware server full" -- "$cur") ); return ;;
    profile)   COMPREPLY=( $(compgen -W "list save load delete" -- "$cur") ); return ;;
    completions|completion) COMPREPLY=( $(compgen -W "bash zsh fish install" -- "$cur") ); return ;;
    update)    COMPREPLY=( $(compgen -W "check testing" -- "$cur") ); return ;;
    doctor|check) COMPREPLY=( $(compgen -W "--fix" -- "$cur") ); return ;;
  esac
  COMPREPLY=( $(compgen -W "--audio --static --chafa logo os osname osname-logo list-logos color display chafa kitty gif video image status stats info clean diff search module preset profile random shuffle bench undo edit preview reset backup restore export import config-path doctor diag version update tui gallery help completions" -- "$cur") )
}
complete -F _ff_complete ff
complete -F _ff_complete fastfetch-config
EOF
      ;;
    zsh)
      cat <<'EOF'
#compdef ff fastfetch-config
# ff completions for zsh. Save it on your $fpath as _ff, or run:
#   ff completions install zsh
_ff() {
  local -a cmds
  cmds=(--audio --static --chafa logo os osname osname-logo list-logos color display chafa kitty gif video image status stats info clean diff search module preset profile random shuffle bench undo edit preview reset backup restore export import config-path doctor diag version update tui gallery help completions)
  if (( CURRENT == 2 )); then
    _describe 'command' cmds
    return
  fi
  case "${words[2]}" in
    logo)      _values 'logo' fit preview install random width height size padding position auto none ;;
    color)     _values 'color' list names search theme reset ;;
    display)   _values 'display' show separator color compact reset ;;
    chafa)     _values 'chafa' on off raw fit size ;;
    kitty)     _values 'kitty' on icat direct protocol off size ;;
    gif|video) _values 'gif' play --audio ;;
    image)     _values 'image' on raw off ;;
    module|var|variable) _values 'module' list add remove move set eset reset show toggle ;;
    preset)    _values 'preset' default minimal neofetch hardware server full ;;
    profile)   _values 'profile' list save load delete ;;
    completions|completion) _values 'shell' bash zsh fish install ;;
    update)    _values 'update' check testing ;;
    doctor|check) _values 'doctor' --fix ;;
  esac
}
compdef _ff ff fastfetch-config
EOF
      ;;
    fish)
      cat <<'EOF'
# ff completions for fish. Load it with:
#   ff completions fish | source
# or install automatically with: ff completions install fish
complete -c ff -f
complete -c ff -n '__fish_use_subcommand' -a logo -d 'Set the logo'
complete -c ff -n '__fish_use_subcommand' -a os -d 'Set the OS name'
complete -c ff -n '__fish_use_subcommand' -a osname -d 'Set the OS name'
complete -c ff -n '__fish_use_subcommand' -a list-logos -d 'List built-in logos'
complete -c ff -n '__fish_use_subcommand' -a color -d 'Logo colors & themes'
complete -c ff -n '__fish_use_subcommand' -a display -d 'Separator, key colors, compact mode'
complete -c ff -n '__fish_use_subcommand' -a chafa -d 'chafa image mode'
complete -c ff -n '__fish_use_subcommand' -a kitty -d 'Kitty image mode'
complete -c ff -n '__fish_use_subcommand' -a gif -d 'Set or play an animated GIF logo'
complete -c ff -n '__fish_use_subcommand' -a image -d 'Image rendering'
complete -c ff -n '__fish_use_subcommand' -a status -d 'Show current settings'
complete -c ff -n '__fish_use_subcommand' -a stats -d 'Quick system info'
complete -c ff -n '__fish_use_subcommand' -a clean -d 'Remove old backups'
complete -c ff -n '__fish_use_subcommand' -a diff -d 'Diff against a backup'
complete -c ff -n '__fish_use_subcommand' -a search -d 'Search modules and colors'
complete -c ff -n '__fish_use_subcommand' -a module -d 'Manage modules'
complete -c ff -n '__fish_use_subcommand' -a preset -d 'Apply a module preset'
complete -c ff -n '__fish_use_subcommand' -a profile -d 'Save/load named config profiles'
complete -c ff -n '__fish_use_subcommand' -a random -d 'Random logo + color theme combo'
complete -c ff -n '__fish_use_subcommand' -a bench -d 'Benchmark fastfetch startup time'
complete -c ff -n '__fish_use_subcommand' -a undo -d 'Undo last config change'
complete -c ff -n '__fish_use_subcommand' -a edit -d 'Edit config in $EDITOR'
complete -c ff -n '__fish_use_subcommand' -a preview -d 'Run fastfetch preview'
complete -c ff -n '__fish_use_subcommand' -a reset -d 'Reset config or module'
complete -c ff -n '__fish_use_subcommand' -a backup -d 'Back up the config'
complete -c ff -n '__fish_use_subcommand' -a restore -d 'Restore a backup'
complete -c ff -n '__fish_use_subcommand' -a export -d 'Export the config'
complete -c ff -n '__fish_use_subcommand' -a import -d 'Import a config'
complete -c ff -n '__fish_use_subcommand' -a config-path -d 'Print the config path'
complete -c ff -n '__fish_use_subcommand' -a doctor -d 'Check or repair setup'
complete -c ff -n '__fish_use_subcommand' -a diag -d 'Show diagnostics'
complete -c ff -n '__fish_use_subcommand' -a version -d 'Show the version'
complete -c ff -n '__fish_use_subcommand' -a update -d 'Check for updates'
complete -c ff -n '__fish_use_subcommand' -a tui -d 'Open the interactive TUI'
complete -c ff -n '__fish_use_subcommand' -a gallery -d 'Browse built-in & custom logos'
complete -c ff -n '__fish_use_subcommand' -a help -d 'Show help'
complete -c ff -n '__fish_use_subcommand' -a completions -d 'Print or install shell completions'
complete -c ff -n '__fish_use_subcommand' -l audio -d 'Play audio along with video logo'
complete -c ff -n '__fish_use_subcommand' -l static -d 'Render animated/video logo as a static frame'
complete -c ff -n '__fish_use_subcommand' -l chafa -d 'Force chafa rendering for this run'
complete -c ff -n '__fish_seen_subcommand_from logo' -a 'fit preview install random width height size padding position auto none'
complete -c ff -n '__fish_seen_subcommand_from color' -a 'list names search theme reset'
complete -c ff -n '__fish_seen_subcommand_from display' -a 'show separator color compact reset'
complete -c ff -n '__fish_seen_subcommand_from chafa' -a 'on off raw fit size'
complete -c ff -n '__fish_seen_subcommand_from kitty' -a 'on icat direct protocol off size'
complete -c ff -n '__fish_seen_subcommand_from gif video' -a 'play --audio'
complete -c ff -n '__fish_seen_subcommand_from image' -a 'on raw off'
complete -c ff -n '__fish_seen_subcommand_from module' -a 'list add remove move set eset reset show toggle'
complete -c ff -n '__fish_seen_subcommand_from preset' -a 'default minimal neofetch hardware server full'
complete -c ff -n '__fish_seen_subcommand_from profile' -a 'list save load delete'
complete -c ff -n '__fish_seen_subcommand_from completions' -a 'bash zsh fish install'
complete -c ff -n '__fish_seen_subcommand_from update' -a 'check testing'
complete -c ff -n '__fish_seen_subcommand_from doctor' -a '--fix'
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
          ok "Installed bash completions to $dir/ff" ;;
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

# ── Usage ────────────────────────────────────────────────────
usage() {
  cat <<EOF
Usage: fastfetch-config <command> [args]

Configuration:
  status                Show current settings
  stats|info            Show quick system info and config overview
  config-path           Show config file path
  undo                  Undo (or redo) the most recent config change
  edit                  Open config in \$EDITOR and validate on close
  preview               Run fastfetch immediately with current config
  reset [name]          Reset config or individual module to default
  export [file]         Export config to a file
  import <file>         Import & validate a config file
  search <term>         Search modules and colors for a term
  diff [backup]         Diff current config against a backup

Logo:
  logo [name|fit|random|auto|none]  Show/set logo, "fit", "random", "auto", or "none"
  logo install          Install bundled ASCII art logos
  logo preview          Show logo details
  logo size <w>x<h>     Set exact image size in cells (e.g. 40x16; "size auto" resets)
  logo width|height <n> Set one dimension (aspect ratio kept); "auto" resets
  logo padding [t] [r] [l]  Set logo padding (or single right padding / "reset")
  logo position <p>     Set logo position: left, top, or right
  color <slot> <c>      Set logo color slot (1-9), e.g. ff color 1 blue
  color theme <name>    Apply theme: nord, catppuccin, dracula, gruvbox, tokyonight,
                        rosepine, monokai, matrix, sunset, ocean, everforest, kanagawa, random
  color list            Show logo color overrides
  color names           List all available color names
  color search <term>   Search for a color name (with live color swatches)
  color reset           Clear all logo color overrides
  random|shuffle        Roll a random logo + color theme combo and preview it
  bench [runs]          Benchmark fastfetch startup time (default: 5 runs)
  list-logos            List available built-in and custom logos
  gif|video <file|play> Set or play a GIF/WebP/video logo (mp4/webm/mkv/mov/...)
  ff --audio            Run fastfetch and play audio along with your video logo
  ff --static           Render an animated/video logo as a single static frame
  kitty [on|icat|direct|off|size] [file]  Show/set native Kitty image rendering
  chafa [on|off|raw|fit|size] [file]      Show/set chafa image rendering mode
  image [on|raw|off]    Alias for "chafa" image rendering

Display & OS:
  display show          Show display separator, key color, and compact settings
  display separator <s> Set key-value separator string (e.g. " -> " or "reset")
  display color <c>     Set global key & title color (name, hex, or "reset")
  display compact <on|off>  Toggle compact spacing
  os|osname [name|random] Show/set OS name, "random" to roll one, or "auto"
  osname-logo <n> [l]     Set OS name and logo (one arg sets both)

Modules & Profiles:
  module|variable|var   List all modules
  module add <name>     Add a module (inserted at default pos)
  module remove <name>  Remove a module from the config
  module toggle <name>  Toggle a module on or off
  module move <name> <pos> Move a module to position (1-based)
  module set <n> <k> <v> Set a property on a module (auto-types bools/ints)
  module eset <n> <f>   Set key+format in one go ("Kernel" "MyOS")
  module reset <all|n>  Reset all modules or one module to default
  preset <name>         Swap modules: default, minimal, neofetch, hardware, server, full
  profile <list|save|load|delete> [name]  Manage named full config profiles

Other:
  backup [name|list|remove <n>]  Create, list, or remove config backups
  clean [days]          Remove backups older than N days (default: 30)
  restore <name>        Restore a backup
  doctor [--fix]        Check setup (pass --fix to auto-repair)
  update [check] [testing]  Check for / install stable or testing updates
  version               Show version
  gallery|browse        Browse built-in & custom logos (arrow keys + instant cache)
  tui|interactive|menu  Open interactive TUI menu (arrow keys + hotkeys)
  completions <shell|install>  Print or install bash, zsh, or fish completions
  help                  Show this help
EOF
}

# ── TUI Helpers (Flicker-Free Buffered Frames + Arrow Keys) ─
_tui_pause() {
  _cursor_show
  echo -n "Press enter..."
  read -r _ </dev/tty 2>/dev/null || true
}

_menu_item_str() {
  local idx="$1" sel="$2" key_lbl="$3" text="$4" is_danger="${5:-0}"
  local kcol="$C_GREEN_B"
  [ "$is_danger" -eq 1 ] && kcol="$C_RED_B"
  [ "$is_danger" -eq 2 ] && kcol="$C_YELLOW_B"
  [ "$is_danger" -eq 3 ] && kcol="$C_CYAN_B"
  if [ "$idx" -eq "$sel" ]; then
    printf " ${C_CYAN_B}▸${C_RST} ${kcol}${key_lbl})${C_RST}  ${C_WHITE}${C_UNDER}${text}${C_RST}"
  else
    printf "   ${kcol}${key_lbl})${C_RST}  ${text}"
  fi
}

# ── TUI Popular Module Catalog Picker (Space/Enter toggle) ──
tui_module_picker() {
  local -a cat_names=(
    title separator os host kernel uptime packages shell
    display de wm theme icons font terminal terminalfont
    cpu gpu memory swap disk battery poweradapter
    localip publicip wifi bluetooth media sound
    vulkan opengl loadavg processes users weather datetime
    bios board locale break colors
  )
  local -a cat_desc=(
    "User & hostname header" "Horizontal rule line" "Operating system" "Machine model"
    "Kernel version" "System uptime" "Installed packages" "Current shell"
    "Monitors & resolution" "Desktop environment" "Window manager" "GTK/Qt theme"
    "Icon theme" "System font" "Terminal emulator" "Terminal font"
    "CPU model & cores" "GPU model" "RAM usage" "Swap usage"
    "Disk space" "Battery level" "AC power adapter" "Local IP address"
    "Public IP address" "Wi-Fi SSID & link" "Bluetooth devices" "Now playing media"
    "Audio output & volume" "Vulkan driver" "OpenGL renderer" "System load average"
    "Running processes" "Logged-in users" "Local weather" "Current date & time"
    "BIOS / UEFI info" "Motherboard model" "System locale" "Blank spacer line"
    "Terminal color blocks"
  )
  local total=${#cat_names[@]}
  local sel=0 dirty=1 toast=""
  local active_set=" "
  local win=14

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      active_set=" "
      local m=""
      while IFS= read -r m; do
        [ -n "$m" ] && active_set+="${m} "
      done < <(list_modules)
      dirty=0
    fi

    local start=0
    if [ "$total" -gt "$win" ]; then
      start=$(( sel - win / 2 ))
      [ "$start" -lt 0 ] && start=0
      [ $((start + win)) -gt "$total" ] && start=$((total - win))
    fi
    local end=$(( start + win - 1 ))
    [ "$end" -ge "$total" ] && end=$((total - 1))

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Module Catalog Picker  ${C_DIM}($((sel + 1))/${total})${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    for ((i=start; i<=end; i++)); do
      local nm="${cat_names[$i]}"
      local desc="${cat_desc[$i]}"
      local mark="${C_DIM}[ ]${C_RST}"
      if [[ "$active_set" == *" ${nm} "* ]]; then
        mark="${C_GREEN_B}[✓]${C_RST}"
      fi
      local pad_n=$(( 14 - ${#nm} ))
      [ "$pad_n" -lt 1 ] && pad_n=1
      local sp=""
      printf -v sp '%*s' "$pad_n" ""
      if [ "$i" -eq "$sel" ]; then
        _f_gpad "${C_CYAN_B}▸${C_RST} ${mark} ${C_WHITE}${C_UNDER}${nm}${C_RST}${sp}${C_DIM}${desc}${C_RST}"
      else
        _f_gpad "  ${mark} ${nm}${sp}${C_DIM}${desc}${C_RST}"
      fi
    done
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓/PgUp/PgDn] Move  [Space/Enter] Toggle  [v] Preview  [z] Undo  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K)   sel=$(( (sel - 1 + total) % total )) ;;
      DOWN|j|J) sel=$(( (sel + 1) % total )) ;;
      PGUP)     sel=$(( sel - win )); [ "$sel" -lt 0 ] && sel=0 ;;
      PGDN)     sel=$(( sel + win )); [ "$sel" -ge "$total" ] && sel=$((total - 1)) ;;
      HOME|g)   sel=0 ;;
      END|G)    sel=$((total - 1)) ;;
      SPACE|ENTER)
        local nm="${cat_names[$sel]}"
        if [[ "$active_set" == *" ${nm} "* ]]; then
          remove_module "$nm" >/dev/null 2>&1 || true
          toast="Removed module: ${nm}"
        else
          add_module "$nm" >/dev/null 2>&1 || true
          toast="Added module: ${nm}"
        fi
        dirty=1 ;;
      z|Z)
        undo_last >/dev/null 2>&1 || true
        toast="Undid last change"
        dirty=1 ;;
      v|V)
        tui_live_preview
        dirty=1
        printf '\033[2J\033[H' ;;
      q|Q|ESC)
        _cursor_show; break ;;
    esac
  done
}

# ── TUI Interactive Visual Module Editor (Catalog, [/] reorder) ─
tui_modules_visual() {
  local sel=0 dirty=1 toast=""
  local -a mods=()
  local total=0
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      mods=()
      local m=""
      while IFS= read -r m; do
        [ -n "$m" ] && mods+=("$m")
      done < <(list_modules)
      total=${#mods[@]}
      dirty=0
    fi
    if [ "$total" -eq 0 ]; then
      _cursor_show; echo "No modules in config."; _tui_pause; return 0
    fi
    [ "$sel" -ge "$total" ] && sel=$((total - 1))
    [ "$sel" -lt 0 ] && sel=0

    # Scroll window of 14 rows for long module lists
    local win=14 start=0
    if [ "$total" -gt "$win" ]; then
      start=$(( sel - win / 2 ))
      [ "$start" -lt 0 ] && start=0
      [ $((start + win)) -gt "$total" ] && start=$((total - win))
    fi
    local end=$(( start + win - 1 ))
    [ "$end" -ge "$total" ] && end=$((total - 1))

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Visual Module Editor  ${C_DIM}(${total} active)${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    for ((i=start; i<=end; i++)); do
      local num=""
      printf -v num "%2d" $((i + 1))
      if [ "$i" -eq "$sel" ]; then
        _f_gpad "${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}. ${C_WHITE}${C_UNDER}${mods[$i]}${C_RST}"
      else
        _f_gpad " ${C_DIM}${num}.${C_RST} ${mods[$i]}"
      fi
    done
    local pad_rows=$(( win - (end - start + 1) ))
    for ((j=0; j<pad_rows; j++)); do
      _frame_add "${C_CYAN_B}║${C_RST}                                                         ${C_CYAN_B}║${C_RST}"
    done
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] select  [[/]/u/d] move  [p]icker  [a]dd  [x/Del] rm  [v]iew  [z] undo  [q] back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K)   sel=$(( (sel - 1 + total) % total )) ;;
      DOWN|j|J) sel=$(( (sel + 1) % total )) ;;
      HOME|g)   sel=0 ;;
      END|G)    sel=$((total - 1)) ;;
      PGUP)     sel=$(( sel - win )); [ "$sel" -lt 0 ] && sel=0 ;;
      PGDN)     sel=$(( sel + win )); [ "$sel" -ge "$total" ] && sel=$((total - 1)) ;;
      "["|u|U|SHIFT_UP)
        if [ "$sel" -gt 0 ]; then
          swap_module_idx "$sel" $((sel - 1))
          sel=$((sel - 1))
          dirty=1
        fi ;;
      "]"|d|D|SHIFT_DOWN)
        if [ "$sel" -lt $((total - 1)) ]; then
          swap_module_idx "$sel" $((sel + 1))
          sel=$((sel + 1))
          dirty=1
        fi ;;
      p|P)
        tui_module_picker
        dirty=1
        printf '\033[2J\033[H' ;;
      a|A)
        _cursor_show
        local new_m=""
        read -r -p "Module name to add (e.g. battery, wifi, vulkan): " new_m </dev/tty
        if [ -n "$new_m" ]; then
          add_module "$new_m" >/dev/null 2>&1 || true
          toast="Added: ${new_m}"
          dirty=1
        fi
        printf '\033[2J\033[H' ;;
      x|X|BACKSPACE|DELETE)
        local rem="${mods[$sel]}"
        remove_module "$rem" >/dev/null 2>&1 || true
        toast="Removed: ${rem}"
        dirty=1 ;;
      v|V)
        tui_live_preview
        dirty=1
        printf '\033[2J\033[H' ;;
      z|Z)
        undo_last >/dev/null 2>&1 || true
        toast="Undid last change"
        dirty=1 ;;
      q|Q|ESC)
        _cursor_show; break ;;
    esac
  done
}

# ── TUI Interactive Backup Manager ──────────────────────────
tui_backup() {
  local sel=0 dirty=1 toast=""
  local -a files=()
  local total=0
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      mkdir -p "$BACKUP_DIR"
      shopt -s nullglob; files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
      total=${#files[@]}
      dirty=0
    fi
    [ "$sel" -ge "$total" ] && sel=$(( total > 0 ? total - 1 : 0 ))

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Backup / Restore  ${C_DIM}(${total} saved)${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    if [ "$total" -eq 0 ]; then
      _f_gpad "${C_DIM}No backups yet - press [c] to create one${C_RST}"
    else
      local show_max=10
      local start=0
      if [ "$total" -gt "$show_max" ]; then
        start=$(( sel - show_max / 2 ))
        [ "$start" -lt 0 ] && start=0
        [ $((start + show_max)) -gt "$total" ] && start=$((total - show_max))
      fi
      local end=$(( start + show_max - 1 ))
      [ "$end" -ge "$total" ] && end=$((total - 1))
      for ((i=start; i<=end; i++)); do
        local bn="${files[$i]##*/}"
        bn="${bn%.jsonc}"
        [ "${#bn}" -gt 46 ] && bn="${bn:0:43}..."
        local num=""
        printf -v num "%2d" $((i + 1))
        if [ "$i" -eq "$sel" ]; then
          _f_gpad "${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}) ${C_WHITE}${C_UNDER}${bn}${C_RST}"
        else
          _f_gpad " ${C_GREEN_B}${num}${C_RST}) ${bn}"
        fi
      done
    fi
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _f_gpad "${C_GREEN_B}c${C_RST}) Create   ${C_GREEN_B}r/Enter${C_RST}) Restore   ${C_CYAN_B}d${C_RST}) Diff   ${C_RED_B}x${C_RST}) Remove   ${C_YELLOW_B}l${C_RST}) Clean"
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Select backup  [c] Create  [Enter/r] Restore  [d] Diff  [x/Del] Delete  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K)   [ "$total" -gt 0 ] && sel=$(( (sel - 1 + total) % total )) ;;
      DOWN|j|J) [ "$total" -gt 0 ] && sel=$(( (sel + 1) % total )) ;;
      HOME|g)   sel=0 ;;
      END|G)    [ "$total" -gt 0 ] && sel=$((total - 1)) ;;
      c|C|1)
        _cursor_show
        local name=""
        read -r -p "Backup name (enter for timestamp): " name </dev/tty
        backup_config "$name" >/dev/null 2>&1 || true
        toast="Backup created${name:+: $name}"
        dirty=1
        printf '\033[2J\033[H' ;;
      r|R|ENTER|3)
        if [ "$total" -gt 0 ]; then
          local bn="${files[$sel]##*/}"
          bn="${bn%.jsonc}"
          restore_config "$bn" >/dev/null 2>&1 || true
          toast="Restored backup: ${bn}"
        fi ;;
      d|D)
        if [ "$total" -gt 0 ]; then
          _cursor_show
          printf '\033[2J\033[H'
          local bn="${files[$sel]##*/}"
          bn="${bn%.jsonc}"
          echo -e "${C_CYAN_B}Diff against backup: $bn${C_RST}"
          echo ""
          diff_config "$bn"
          echo ""
          _tui_pause
          printf '\033[2J\033[H'
        fi ;;
      x|X|DELETE|BACKSPACE|4)
        if [ "$total" -gt 0 ]; then
          local bn="${files[$sel]##*/}"
          bn="${bn%.jsonc}"
          remove_backup "$bn" >/dev/null 2>&1 || true
          toast="Deleted backup: ${bn}"
          dirty=1
        fi ;;
      l|L)
        _cursor_show
        local days=""
        read -r -p "Remove backups older than how many days? (default 30): " days </dev/tty
        clean_backups "${days:-30}"
        _tui_pause
        dirty=1
        printf '\033[2J\033[H' ;;
      q|Q|5|ESC)
        _cursor_show; break ;;
    esac
  done
}

# ── TUI Presets & Profiles ──────────────────────────────────
tui_presets() {
  local sel=0 count=8 dirty=1 mod_count="0" toast=""
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      mod_count=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo "0")
      dirty=0
    fi
    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Module Presets & Profiles  ${C_DIM}(${mod_count} mods)${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Default   (18 balanced modules)"
    _f_item 1 "$sel" "2" "Minimal   (11 core essentials)"
    _f_item 2 "$sel" "3" "Neofetch  (classic neofetch layout)"
    _f_item 3 "$sel" "4" "Hardware  (CPU, GPU, Vulkan, disks, power)"
    _f_item 4 "$sel" "5" "Server    (headless: IP, loadavg, procs, users)"
    _f_item 5 "$sel" "6" "Full      (45+ comprehensive modules)"
    _f_item 6 "$sel" "7" "Save / Load named profile" 3
    _f_item 7 "$sel" "8" "Back" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Move  [Enter] Apply  [v] Preview  [z] Undo  [1-8/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|8|v|V|z|Z|q|Q) act="$_KEY" ;;
      ESC)      _cursor_show; break ;;
      *)        continue ;;
    esac
    case "$act" in
      1) apply_preset default >/dev/null 2>&1 || true; toast="Applied preset: default (press [v] to preview)"; dirty=1 ;;
      2) apply_preset minimal >/dev/null 2>&1 || true; toast="Applied preset: minimal (press [v] to preview)"; dirty=1 ;;
      3) apply_preset neofetch >/dev/null 2>&1 || true; toast="Applied preset: neofetch (press [v] to preview)"; dirty=1 ;;
      4) apply_preset hardware >/dev/null 2>&1 || true; toast="Applied preset: hardware (press [v] to preview)"; dirty=1 ;;
      5) apply_preset server >/dev/null 2>&1 || true; toast="Applied preset: server (press [v] to preview)"; dirty=1 ;;
      6) apply_preset full >/dev/null 2>&1 || true; toast="Applied preset: full (press [v] to preview)"; dirty=1 ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1 ;;
      7)
        _cursor_show
        manage_profile list
        echo ""
        local pcmd="" pname=""
        read -r -p "Action (save/load/delete): " pcmd </dev/tty
        if [ -n "$pcmd" ]; then
          read -r -p "Profile name: " pname </dev/tty
          [ -n "$pname" ] && manage_profile "$pcmd" "$pname" || true
          _tui_pause
          dirty=1
        fi
        printf '\033[2J\033[H' ;;
      8|q|Q) _cursor_show; break ;;
    esac
  done
}

# ── TUI Modules Menu ────────────────────────────────────────
tui_modules() {
  local sel=0 count=10 dirty=1 mods_line=""
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      mods_line=$(list_modules | tr '\n' ' ')
      [ "${#mods_line}" -gt 50 ] && mods_line="${mods_line:0:47}..."
      dirty=0
    fi
    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Modules${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _frame_add "  ${C_DIM}Active: ${mods_line}${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Visual Editor (reorder & remove active modules)" 3
    _f_item 1 "$sel" "2" "Module Catalog Picker (browse & toggle 40+ modules)" 3
    _f_item 2 "$sel" "3" "Add a module by name"
    _f_item 3 "$sel" "4" "Remove a module by name"
    _f_item 4 "$sel" "5" "Move a module by position"
    _f_item 5 "$sel" "6" "Set module property"
    _f_item 6 "$sel" "7" "Easy set (key + format)"
    _f_item 7 "$sel" "8" "Display settings (separator, key color, compact)"
    _f_item 8 "$sel" "9" "Module presets & profiles"
    _f_item 9 "$sel" "0" "Back" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    _frame_add "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-9/0/q] Shortcut${C_RST}"
    _frame_flush

    _read_key
    local act=""
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      ENTER)
        if [ "$sel" -eq 9 ]; then act="0"; else act=$((sel + 1)); fi ;;
      1|2|3|4|5|6|7|8|9|0|q|Q) act="$_KEY" ;;
      ESC)      _cursor_show; break ;;
      *)        continue ;;
    esac
    _cursor_show
    case "$act" in
      1) tui_modules_visual; dirty=1; printf '\033[2J\033[H' ;;
      2) tui_module_picker; dirty=1; printf '\033[2J\033[H' ;;
      3) local name=""; read -r -p "Module name to add: " name </dev/tty; [ -n "$name" ] && { add_module "$name"; dirty=1; _tui_pause; }; printf '\033[2J\033[H' ;;
      4) local name=""; read -r -p "Module name to remove: " name </dev/tty; [ -n "$name" ] && { remove_module "$name"; dirty=1; _tui_pause; }; printf '\033[2J\033[H' ;;
      5) local name="" pos=""; read -r -p "Module name: " name </dev/tty; read -r -p "New position (1-based): " pos </dev/tty; [ -n "$name" ] && { move_module "$name" "$pos"; dirty=1; _tui_pause; }; printf '\033[2J\033[H' ;;
      6) local name="" key="" val=""; read -r -p "Module name: " name </dev/tty; read -r -p "Property key: " key </dev/tty; read -r -p "Property value: " val </dev/tty; [ -n "$name" ] && { set_module "$name" "$key" "$val"; dirty=1; _tui_pause; }; printf '\033[2J\033[H' ;;
      7) local name="" key="" fmt="" nlow=""
         read -r -p "Module name: " name </dev/tty; read -r -p "Display label (key): " key </dev/tty; read -r -p "Display value (format): " fmt </dev/tty
         nlow=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
         if [ -z "$nlow" ] || [ "$(module_exists "$nlow")" -eq 0 ]; then
           echo -e "${C_RED}Module '$name' not found${C_RST}"
         else
           set_module "$nlow" "key" "$key"
           set_module "$nlow" "format" "$fmt"
           echo -e "${C_GREEN}Easy-set complete: $name -> $fmt${C_RST}"
           dirty=1
         fi
         _tui_pause; printf '\033[2J\033[H' ;;
      8)
        manage_display show
        echo ""
        local dsub="" dval=""
        read -r -p "Setting (separator / color / compact / reset): " dsub </dev/tty
        if [ -n "$dsub" ]; then
          [ "$dsub" != "reset" ] && read -r -p "Value: " dval </dev/tty
          manage_display "$dsub" "$dval"
          dirty=1
          _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      9) tui_presets; dirty=1; printf '\033[2J\033[H' ;;
      0|q|Q) break ;;
    esac
  done
}

# ── TUI Logo Menu ───────────────────────────────────────────
tui_logo() {
  local sel=0 count=8 dirty=1 ltype="auto" lsrc="auto" lpos="left" toast=""
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\t' read -r ltype lsrc lpos < <(jq_read -r '[.logo.type // "auto", (if (.logo.source // "") == "" then "auto" else .logo.source end), .logo.position // "left"] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\tauto\tleft')
      dirty=0
    fi
    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Logo${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _frame_add "  ${C_DIM}Current: ${lsrc}  (${ltype}, pos: ${lpos})${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Enter logo name, image, GIF, or video"
    _f_item 1 "$sel" "2" "Roll a random built-in logo"
    _f_item 2 "$sel" "3" "Pick from logos folder (~/.config/fastfetch/logos)"
    _f_item 3 "$sel" "4" "Set logo position (left / top / right)"
    _f_item 4 "$sel" "5" "Set logo padding (right or top right left)"
    _f_item 5 "$sel" "6" "Auto-detect OS logo"
    _f_item 6 "$sel" "7" "Open Logo Gallery (built-in + custom)" 3
    _f_item 7 "$sel" "8" "Back" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Move  [Enter] Select  [v] Preview  [1-8/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|8|v|V|q|Q) act="$_KEY" ;;
      ESC)      _cursor_show; break ;;
      *)        continue ;;
    esac
    case "$act" in
      1)
        _cursor_show
        local name=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Logo name, file in logos dir, or path (txt/png/webp/gif/mp4, or 'auto'/'none'): ")" name </dev/tty
        [ -n "$name" ] && { set_logo "$name"; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      2)
        local picked=""
        picked=$(set_random_logo 2>&1 | head -n 1 || true)
        toast="${picked:-Rolled random logo} (press [v] to preview)"
        dirty=1 ;;
      3)
        _cursor_show
        install_custom_logos >/dev/null 2>&1 || true
        echo "Files in $LOGOS_DIR:"
        local cf=""
        while IFS= read -r cf; do
          [ -n "$cf" ] && printf '  [%s] %s\n' "$(_logo_kind_tag "$LOGOS_DIR/$cf")" "$cf"
        done < <(list_custom_logos)
        echo ""
        local cname=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick any logo file (extension optional): ")" cname </dev/tty
        [ -n "$cname" ] && { set_logo "$cname"; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        local pos=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Position (left / top / right): ")" pos </dev/tty
        [ -n "$pos" ] && { set_logo_position "$pos" || true; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      5)
        _cursor_show
        local p1="" p2="" p3=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Padding (e.g. '4' or '1 4 2' or 'reset'): ")" p1 p2 p3 </dev/tty
        [ -n "$p1" ] && { set_logo_padding "$p1" "$p2" "$p3" || true; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      6)
        set_logo "auto" >/dev/null 2>&1 || true
        toast="Logo reset to auto-detect"
        dirty=1 ;;
      7) gallery; dirty=1; printf '\033[2J\033[H' ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      8|q|Q) _cursor_show; break ;;
    esac
  done
}

# ── TUI Image & GIF Rendering Menu (Simplified, Zero Confusion) ─
tui_chafa() {
  local sel=0 count=7 dirty=1 cur_img="" cur_src="" term_lbl="" toast=""
  if in_kitty; then
    term_lbl="Kitty protocol$(has_kitten && echo ' + kitten icat (GIFs ready)' || echo ' (Ghostty/WezTerm/Konsole)')"
  else
    term_lbl="Standard terminal (chafa)"
  fi
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      cur_img=$(get_image 2>/dev/null || echo "disabled")
      cur_src=$(get_logo 2>/dev/null || echo "auto")
      cur_src="${cur_src##*/}"
      [ "${#cur_src}" -gt 24 ] && cur_src="${cur_src:0:21}..."
      dirty=0
    fi
    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Images, GIFs & Videos${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _frame_add "  ${C_DIM}Mode: ${cur_img}  |  File: ${cur_src}${C_RST}"
    _frame_add "  ${C_DIM}Term: ${term_lbl}${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Set image, GIF, WebP, or video logo (auto-picks best)" 3
    _f_item 1 "$sel" "2" "Use Kitty native graphics (high-res, GIFs & videos)"
    _f_item 2 "$sel" "3" "Use Chafa (works in any terminal)"
    _f_item 3 "$sel" "4" "Preview animated GIF/video in logo area" 3
    _f_item 4 "$sel" "5" "Resize / auto-fit media (keeps aspect ratio)"
    _f_item 5 "$sel" "6" "Disable image/video rendering (back to ASCII)" 2
    _f_item 6 "$sel" "7" "Back" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Move  [Enter] Select  [v] Preview  [1-7/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|v|V|q|Q|b|B) act="$_KEY" ;;
      ESC)      _cursor_show; break ;;
      *)        continue ;;
    esac
    case "$act" in
      1)
        _cursor_show
        local img="" resolved=""
        read -r -p "Image, GIF, WebP, or video (path or name in logos folder): " img </dev/tty
        if [ -n "$img" ]; then
          if resolved=$(_resolve_logo_file "$img" 1); then
            set_logo "$resolved"
            dirty=1
            _tui_pause
          else
            echo -e "${C_RED}File not found: $img${C_RST}"
            _tui_pause
          fi
        fi
        printf '\033[2J\033[H' ;;
      2)
        _cursor_show
        local existing="" resolved=""
        existing=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
        [ -n "$existing" ] && resolved=$(_resolve_logo_file "$existing" 1 2>/dev/null || true)
        [ -n "$resolved" ] && existing="$resolved"
        if [ -z "$existing" ] || ! is_media_ext "$existing"; then
          local img="" rimg=""
          read -r -p "Image, GIF, or video for Kitty (or Enter to just switch mode): " img </dev/tty
          if [ -n "$img" ] && rimg=$(_resolve_logo_file "$img" 1); then
            set_kitty on "$rimg"
          else
            set_kitty on
          fi
        else
          set_kitty on
        fi
        dirty=1
        _tui_pause
        printf '\033[2J\033[H' ;;
      3)
        _cursor_show
        local existing="" resolved=""
        existing=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
        [ -n "$existing" ] && resolved=$(_resolve_logo_file "$existing" 1 2>/dev/null || true)
        [ -n "$resolved" ] && existing="$resolved"
        if [ -z "$existing" ] || ! is_media_ext "$existing"; then
          local img="" rimg=""
          read -r -p "Image, GIF, or video for Chafa (or Enter to just switch mode): " img </dev/tty
          if [ -n "$img" ] && rimg=$(_resolve_logo_file "$img" 1); then
            set_chafa on "$rimg"
          else
            set_chafa on
          fi
        else
          set_chafa on
        fi
        dirty=1
        _tui_pause
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show; printf '\033[2J\033[H'
        play_gif_fetch || true
        echo ""
        _tui_pause
        printf '\033[2J\033[H' ;;
      5)
        _cursor_show
        local sz=""
        read -r -p "Width in cols (e.g. 32), WxH box (e.g. 36x18), or Enter to auto-fit: " sz </dev/tty
        if [ -z "$sz" ]; then
          set_logo_fit
        elif is_numeric "$sz"; then
          logo_width "$sz"
        else
          set_logo_size "$sz"
        fi
        dirty=1
        _tui_pause
        printf '\033[2J\033[H' ;;
      6)
        set_chafa off >/dev/null 2>&1 || true
        toast="Image rendering disabled (back to ASCII)"
        dirty=1 ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      7|q|Q|b|B) _cursor_show; break ;;
    esac
  done
}

# ── TUI OS Name Menu ────────────────────────────────────────
tui_osname() {
  local sel=0 count=4 dirty=1 cur_os="" toast=""
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      cur_os=$(get_osname 2>/dev/null || echo "auto")
      dirty=0
    fi
    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}OS Name${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _frame_add "  ${C_DIM}Current: ${cur_os}${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Set custom OS name"
    _f_item 1 "$sel" "2" "Roll a random OS name (150+ distros & retro OSes)"
    _f_item 2 "$sel" "3" "Restore auto-detection"
    _f_item 3 "$sel" "4" "Back" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Move  [Enter] Select  [v] Preview  [1-4/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|v|V|q|Q) act="$_KEY" ;;
      ESC)      _cursor_show; break ;;
      *)        continue ;;
    esac
    case "$act" in
      1)
        _cursor_show
        local name=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} OS name (or 'auto'): ")" name </dev/tty
        [ -n "$name" ] && { set_osname "$name" >/dev/null 2>&1 || true; toast="OS name set to: ${name}"; dirty=1; }
        printf '\033[2J\033[H' ;;
      2)
        local rolled=""
        rolled=$(set_osname_random 2>&1 | head -n 1 || true)
        toast="${rolled:-Rolled random OS name}"
        dirty=1 ;;
      3)
        set_osname "auto" >/dev/null 2>&1 || true
        toast="OS name restored to auto-detect"
        dirty=1 ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      4|q|Q) _cursor_show; break ;;
    esac
  done
}

# ── TUI Color Themes Picker (Precomputed 24-bit Swatches, Zero-Fork Loop) ─
tui_color_themes() {
  local themes=(nord catppuccin dracula gruvbox tokyonight rosepine monokai matrix sunset ocean everforest kanagawa)
  local swatches=(
    "#88C0D0 #81A1C1 #5E81AC #A3BE8C"
    "#CBA6F7 #89B4FA #94E2D5 #FAB387"
    "#BD93F9 #FF79C6 #8BE9FD #50FA7B"
    "#FABD2F #FE8019 #FB4934 #B8BB26"
    "#7AA2F7 #7DCFFF #BB9AF7 #9ECE6A"
    "#EBBCBA #C4A7E7 #9CCFD8 #F6C177"
    "#A6E22E #F92672 #66D9EF #FD971F"
    "#00FF7F #32CD32 #228B22 #7CFC00"
    "#FF6347 #FF8C00 #FFD700 #DC143C"
    "#00FFFF #00BFFF #1E90FF #40E0D0"
    "#A7C080 #83C092 #7FBBB3 #DBBC7F"
    "#7E9CD8 #7FB4CA #957FB8 #E6C384"
  )
  local sel=0 count=${#themes[@]} toast=""
  # Precompute swatch strings and padding ONCE (eliminates 60 subshells/keypress)
  local -a pre_sw=() pre_pad=()
  local i=0 c="" sw="" pad=""
  for ((i=0; i<count; i++)); do
    sw=""
    for c in ${swatches[$i]}; do
      sw+="$(_hex_swatch "$c") "
    done
    pre_sw+=("$sw")
    printf -v pad '%*s' $((14 - ${#themes[$i]})) ""
    pre_pad+=("$pad")
  done

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Color Themes  ${C_DIM}(${count} palettes)${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    for ((i=0; i<count; i++)); do
      if [ "$i" -eq "$sel" ]; then
        _frame_add " ${C_CYAN_B}▸${C_RST} ${C_WHITE}${C_UNDER}${themes[$i]}${C_RST}${pre_pad[$i]} ${pre_sw[$i]}"
      else
        _frame_add "   ${themes[$i]}${pre_pad[$i]} ${pre_sw[$i]}"
      fi
    done
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Move  [Enter] Apply  [v] Apply & Preview  [r] Rand  [0] Reset  [z] Undo  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K)   sel=$(( (sel - 1 + count) % count )) ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )) ;;
      HOME|g)   sel=0 ;;
      END|G)    sel=$((count - 1)) ;;
      ENTER)
        apply_color_theme "${themes[$sel]}" >/dev/null 2>&1 || true
        toast="Applied theme: ${themes[$sel]} (press [v] to preview, [q] back)" ;;
      v|V)
        apply_color_theme "${themes[$sel]}" >/dev/null 2>&1 || true
        tui_live_preview
        printf '\033[2J\033[H' ;;
      r|R)
        sel=$(( RANDOM % count ))
        apply_color_theme "${themes[$sel]}" >/dev/null 2>&1 || true
        toast="Rolled theme: ${themes[$sel]} (press [v] to preview)" ;;
      0)
        reset_colors >/dev/null 2>&1 || true
        toast="Cleared all logo color overrides" ;;
      z|Z)
        undo_last >/dev/null 2>&1 || true
        toast="Undid last change" ;;
      q|Q|ESC)
        _cursor_show; break ;;
    esac
  done
}

# ── TUI Colors Menu ─────────────────────────────────────────
tui_colors() {
  local sel=0 count=6 dirty=1 toast=""
  local -a col_rows=()
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      col_rows=()
      local cols="" line=""
      cols=$(get_colors 2>/dev/null || true)
      if [ -n "$cols" ]; then
        while IFS= read -r line; do
          local hex_part="${line#*: }"
          col_rows+=("    $(_hex_swatch "$hex_part") ${line}")
        done <<< "$cols"
      fi
      dirty=0
    fi
    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Logo Colors${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    if [ "${#col_rows[@]}" -gt 0 ]; then
      local cr=""
      for cr in "${col_rows[@]}"; do
        _frame_add "$cr"
      done
    else
      _frame_add "  ${C_DIM}No color overrides set${C_RST}"
    fi
    _frame_add ""
    _f_item 0 "$sel" "1" "Set color for slot (1-9)"
    _f_item 1 "$sel" "2" "Pick a Color Theme (12 swatch palettes)" 3
    _f_item 2 "$sel" "3" "Set global display key & title color"
    _f_item 3 "$sel" "4" "Search 175+ named colors (with swatches)"
    _f_item 4 "$sel" "5" "Reset all color overrides" 2
    _f_item 5 "$sel" "6" "Back" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Move  [Enter] Select  [v] Preview  [1-6/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|6|v|V|q|Q) act="$_KEY" ;;
      ESC)      _cursor_show; break ;;
      *)        continue ;;
    esac
    case "$act" in
      1)
        _cursor_show
        local slot="" color=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Color slot (1-9): ")" slot </dev/tty
        if [ -n "$slot" ] && [ "$slot" != "q" ]; then
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Color (name, hex, or ANSI code): ")" color </dev/tty
          [ -n "$color" ] && { set_color "$slot" "$color"; dirty=1; }
          _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      2) tui_color_themes; dirty=1; printf '\033[2J\033[H' ;;
      3)
        _cursor_show
        local dc=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Display key/title color (name, hex, or 'reset'): ")" dc </dev/tty
        [ -n "$dc" ] && { manage_display color "$dc"; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        local term=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Search color name: ")" term </dev/tty
        [ -n "$term" ] && { search_colors "$term"; _tui_pause; }
        printf '\033[2J\033[H' ;;
      5)
        reset_colors >/dev/null 2>&1 || true
        toast="All logo color overrides cleared"
        dirty=1 ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      6|q|Q) _cursor_show; break ;;
    esac
  done
}

# ── TUI Interactive Status & Diagnostics Hub ────────────────
tui_status() {
  while true; do
    _cursor_hide
    printf '\033[2J\033[H'
    _tui_line
    _tui_center "${C_CYAN_B}${C_BOLD}Status & Diagnostics${C_RST}"
    _tui_sep "─"
    echo -e "  ${C_DIM}Config:${C_RST}     $CONFIG_FILE"
    echo -e "  ${C_DIM}Logo:${C_RST}       $(get_logo)"
    echo -e "  ${C_DIM}Image:${C_RST}      $(get_image)"
    echo -e "  ${C_DIM}OS name:${C_RST}    $(get_osname)"
    echo -e "  ${C_DIM}Logos dir:${C_RST}  $LOGOS_DIR"
    echo -e "  ${C_DIM}Version:${C_RST}    $VERSION"
    local cols="" line=""
    cols=$(get_colors)
    if [ -n "$cols" ]; then
      echo -e "  ${C_DIM}Logo colors:${C_RST}"
      while IFS= read -r line; do
        echo -e "    $(_hex_swatch "${line#*: }") $line"
      done <<< "$cols"
    fi
    echo -e "  ${C_DIM}Modules:${C_RST}    $(list_modules | tr '\n' ' ')"
    echo ""
    _tui_bot
    echo -e "  ${C_DIM}[d] Doctor  [f] Doctor --fix  [e] Edit JSON  [b] Bench  [v] Preview  [q/Enter] Back${C_RST}"

    _read_key
    case "$_KEY" in
      RESIZE) continue ;;
      d|D)
        _cursor_show; printf '\033[2J\033[H'
        doctor || true; echo ""; _tui_pause ;;
      f|F)
        _cursor_show; printf '\033[2J\033[H'
        doctor --fix || true; echo ""; _tui_pause ;;
      e|E)
        local was_alt="$_ALT_ACTIVE"
        _alt_leave; _cursor_show
        edit_config || true
        [ "$was_alt" -eq 1 ] && _alt_enter ;;
      b|B)
        _cursor_show; printf '\033[2J\033[H'
        bench_fastfetch 5 || true; echo ""; _tui_pause ;;
      v|V)
        tui_live_preview ;;
      q|Q|ESC|ENTER)
        _cursor_show; break ;;
    esac
  done
}

# ── TUI Interactive Live Preview Sandbox ────────────────────
tui_live_preview() {
  local preview_themes=(nord catppuccin dracula gruvbox tokyonight rosepine monokai matrix sunset ocean everforest kanagawa)
  local pt_idx=0 status_msg=""
  while true; do
    _cursor_hide
    printf '\033[2J\033[H'
    _tui_line
    if [ -n "$status_msg" ]; then
      _tui_center "${C_CYAN_B}${C_BOLD}Live Fastfetch Preview${C_RST}  ${C_GREEN_B}${status_msg}${C_RST}"
    else
      _tui_center "${C_CYAN_B}${C_BOLD}Live Fastfetch Preview${C_RST}"
    fi
    _tui_bot
    echo ""
    if command -v fastfetch &>/dev/null; then
      auto_logo_mode
      local pv_t="" pv_src="" pv_rsrc="" pv_eff="" pv_play="" pv_mode="auto" pv_dims="" pv_ax="" pv_v1="" pv_v2=""
      IFS=$'\t' read -r pv_t pv_src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\t')
      [ -n "$pv_src" ] && pv_rsrc=$(_resolve_logo_file "$pv_src" 1 2>/dev/null || true)
      [ -n "$pv_rsrc" ] && pv_src="$pv_rsrc"
      pv_eff="${FF_RUNTIME_LOGO_TYPE:-$pv_t}"
      local -a pv_extra=()
      if is_image_type "$pv_eff" && [ -n "$pv_src" ] && [ -f "$pv_src" ]; then
        if is_video_ext "$pv_src" && [ "$(_video_duration_sec "$pv_src")" -gt 12 ]; then
          pv_mode="static"
        fi
        pv_play=$(_prepare_media_for_fastfetch "$pv_src" "$pv_eff" "$pv_mode" 2>/dev/null || echo "$pv_src")
        pv_dims=$(logo_fit_dims "$pv_eff" "$pv_src" 2>/dev/null || true)
        if [ -n "$pv_dims" ]; then
          read -r pv_ax pv_v1 pv_v2 <<< "$pv_dims"
          apply_fit_dims "$pv_ax" "$pv_v1" "$pv_v2"
        fi
        if [ -n "${FF_RUNTIME_LOGO_TYPE:-}" ] || [ "$pv_play" != "$pv_src" ] || [ "$pv_eff" = "kitty-icat" ]; then
          pv_extra+=(--logo-type "$pv_eff" --logo "$pv_play")
          [ "$pv_ax" = "both" ] && [ -n "$pv_v1" ] && [ -n "$pv_v2" ] && pv_extra+=(--logo-width "$pv_v1" --logo-height "$pv_v2")
        fi
      elif [ -n "${FF_RUNTIME_LOGO_TYPE:-}" ]; then
        pv_extra+=(--logo-type "$FF_RUNTIME_LOGO_TYPE")
      fi
      fastfetch --config "$CONFIG_FILE" "${pv_extra[@]}" --pipe false 2>&1 || true
    else
      warn "fastfetch is not installed"
    fi
    echo ""
    echo -e "  ${C_DIM}[x] Shuffle  [l] Rand Logo  [c] Cycle Theme  [z] Undo  [b] Bench  [q/Enter/Esc] Back${C_RST}"

    _read_key
    status_msg=""
    case "$_KEY" in
      RESIZE|r|R) continue ;;
      x|X)
        shuffle_setup >/dev/null 2>&1 || true
        status_msg="(shuffled!)" ;;
      l|L)
        local picked=""
        picked=$(set_random_logo 2>&1 | head -n 1 || true)
        status_msg="(${picked#Picked: })" ;;
      c|C)
        local th="${preview_themes[$pt_idx]}"
        apply_color_theme "$th" >/dev/null 2>&1 || true
        pt_idx=$(( (pt_idx + 1) % ${#preview_themes[@]} ))
        status_msg="(theme: ${th})" ;;
      z|Z)
        undo_last >/dev/null 2>&1 || true
        status_msg="(undid)" ;;
      b|B)
        _cursor_show; printf '\033[2J\033[H'
        bench_fastfetch 5 || true; echo ""; _tui_pause ;;
      q|Q|ESC|ENTER)
        _cursor_show; break ;;
    esac
  done
}

# ── TUI Reset Menu ──────────────────────────────────────────
tui_reset() {
  local sel=0 count=5 toast=""
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Reset & Undo${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Undo last config change (instant)" 3
    _f_item 1 "$sel" "2" "Reset entire config to default" 1
    _f_item 2 "$sel" "3" "Reset a single module" 2
    _f_item 3 "$sel" "4" "Reset all modules to default" 2
    _f_item 4 "$sel" "5" "Back" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Move  [Enter] Select  [1-5/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K)   sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      ENTER)    act=$((sel + 1)) ;;
      1|2|3|4|5|q|Q) act="$_KEY" ;;
      ESC)      _cursor_show; break ;;
      *)        continue ;;
    esac
    case "$act" in
      1)
        if [ -f "$UNDO_FILE" ]; then
          undo_last >/dev/null 2>&1 || true
          toast="Undid last config change (press 1 again to redo)"
        else
          toast="Nothing to undo yet"
        fi ;;
      2) _cursor_show; reset_config; _tui_pause; printf '\033[2J\033[H' ;;
      3) _cursor_show; local name=""; read -r -p "Module name to reset: " name </dev/tty; [ -n "$name" ] && { reset_module "$name"; _tui_pause; }; printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        for m in title separator os host kernel uptime packages shell de wm cpu memory swap gpu disk locale break colors; do
          [ "$(module_exists "$m")" -gt 0 ] && reset_module "$m"
        done
        echo "All modules reset to default"
        _tui_pause; printf '\033[2J\033[H' ;;
      5|q|Q) _cursor_show; break ;;
    esac
  done
}

# ── Main 2-Column TUI Menu (Zero-Fork, Cached, Alt-Screen) ──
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
  printf " ${l_ptr}${l_color}${l_key})${C_RST}  ${l_fmt}${spaces}${r_ptr}${r_color}${r_key})${C_RST}  ${r_fmt}"
}

tui_menu() {
  auto_logo_mode; check_update_quiet
  local ver="$VERSION"
  # 2 columns x 7 rows (0..6 left column, 7..13 right column)
  local sel=0 dirty=1 toast=""
  local cur_logo="auto" cur_mods="0"
  local actions=("1" "2" "3" "4" "5" "p" "0" "6" "7" "8" "9" "l" "a" "f")

  _alt_enter
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\t' read -r cur_logo cur_mods < <(jq_read -r '[((.logo.source // "") | if . == "" then "auto" else . end), ((.modules // []) | length | tostring)] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\t0')
      cur_logo="${cur_logo##*/}"
      [ "${#cur_logo}" -gt 18 ] && cur_logo="${cur_logo:0:15}..."
      dirty=0
    fi

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}fastfetch-config TUI  ${C_DIM}${ver}${C_RST}"
    _f_center "${C_DIM}logo: ${cur_logo}  |  modules: ${cur_mods}${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_D}╣${C_RST}"
    _frame_add ""
    _f_2col "$sel" 0 "1" "Modules"   7  "6" "Images"           "$C_GREEN_B"
    _f_2col "$sel" 1 "2" "Logo"      8  "7" "Reset / Undo"     "$C_GREEN_B"
    _f_2col "$sel" 2 "3" "OS Name"   9  "8" "Update"           "$C_GREEN_B"
    _f_2col "$sel" 3 "4" "Colors"    10 "9" "Backup / Restore" "$C_GREEN_B"
    _f_2col "$sel" 4 "5" "Status"    11 "L" "Logo Gallery"     "$C_CYAN_B"
    _f_2col "$sel" 5 "P" "Presets"   12 "A" "Help"             "$C_CYAN_B" "$C_CYAN_B"
    _frame_add ""
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_D}╣${C_RST}"
    _f_2col_box "$sel" 6 "0" "Exit" 13 "F" "Pay Respects" "$C_MAGENTA_B" "$C_GREEN_B"
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓/←/→/Tab] Move  [Enter] Select  [V] Preview  [X] Shuffle  [E] Edit  [Z] Undo${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local choice=""
    case "$_KEY" in
      RESIZE) continue ;;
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
      TAB|SHIFT_TAB)
        if [ "$sel" -lt 7 ]; then sel=$(( sel + 7 )); else sel=$(( sel - 7 )); fi
        continue ;;
      HOME|g)
        sel=0; continue ;;
      END|G)
        sel=6; continue ;;
      ENTER)
        choice="${actions[$sel]}" ;;
      *)
        choice="$_KEY" ;;
    esac

    case "$choice" in
      1) tui_modules; dirty=1; printf '\033[2J\033[H' ;;
      2) tui_logo; dirty=1; printf '\033[2J\033[H' ;;
      3) tui_osname; dirty=1; printf '\033[2J\033[H' ;;
      4) tui_colors; dirty=1; printf '\033[2J\033[H' ;;
      5) tui_status; dirty=1; printf '\033[2J\033[H' ;;
      6|c|C) tui_chafa; dirty=1; printf '\033[2J\033[H' ;;
      7) tui_reset; dirty=1; printf '\033[2J\033[H' ;;
      8|u|U) _cursor_show; printf '\033[2J\033[H'; self_update; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      9|b|B) tui_backup; dirty=1; printf '\033[2J\033[H' ;;
      p|P) tui_presets; dirty=1; printf '\033[2J\033[H' ;;
      l|L) gallery; dirty=1; printf '\033[2J\033[H' ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      e|E)
        _alt_leave; _cursor_show
        edit_config || true
        _alt_enter
        dirty=1 ;;
      x|X)
        shuffle_setup >/dev/null 2>&1 || true
        dirty=1
        toast="Shuffled logo + color theme! Press [V] to preview or [Z] to undo." ;;
      z|Z)
        if [ -f "$UNDO_FILE" ]; then
          undo_last >/dev/null 2>&1 || true
          dirty=1
          toast="Undid last config change (press [Z] again to redo)"
        else
          toast="Nothing to undo yet"
        fi ;;
      a|A|'?') _cursor_show; printf '\033[2J\033[H'; usage; echo; _tui_pause; printf '\033[2J\033[H' ;;
      0|q|Q|ESC)
        _alt_leave; _cursor_show
        echo -e "${C_GREEN}Goodbye!${C_RST}"; echo
        if command -v fastfetch &>/dev/null; then
          auto_logo_mode
          _cleanup
          if [ "${FF_IS_IMAGE:-0}" -eq 1 ]; then
            auto_fit_and_run --pipe false
          else
            auto_fit_and_run
          fi
        fi
        break ;;
      f|F)
        toast="F's in the chat." ;;
      *) ;;
    esac
  done
  _alt_leave
  _cursor_show
}

# ── Built-in logos (Cached & Single-Pass) ────────────────────
list_builtin_logos() {
  local ff_ver=""
  IFS= read -r ff_ver < <(fastfetch --version 2>/dev/null || true)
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

list_custom_logos() {
  mkdir -p "$LOGOS_DIR"
  shopt -s nullglob
  local f=""
  for f in "$LOGOS_DIR"/*; do
    [ -f "$f" ] && basename "$f"
  done
  shopt -u nullglob
}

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

# ── Logos Gallery (Zero-Fork, Cached, Built-in + Custom, Flip Previews) ─
gallery() {
  local mode="builtin"
  local logos=() builtin_orig=() custom_orig=() orig=()
  local page=1 per_page=15 total=0 filter="${1:-}"
  local name="" start=0 end=0 choice="" idx=0 cursor=0
  local dirty=1 cur_active="" toast="" own_alt=0

  while IFS= read -r name; do
    [ -n "$name" ] && builtin_orig+=("$name")
  done < <(list_builtin_logos)
  while IFS= read -r name; do
    [ -n "$name" ] && custom_orig+=("$name")
  done < <(list_custom_logos)

  [ ${#builtin_orig[@]} -eq 0 ] && [ ${#custom_orig[@]} -eq 0 ] && { echo "No logos found."; return 0; }
  orig=("${builtin_orig[@]}")
  logos=("${orig[@]}")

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

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  while true; do
    _cursor_hide
    local total_pages=$(( (total + per_page - 1) / per_page ))
    [ "$total_pages" -lt 1 ] && total_pages=1
    [ "$page" -gt "$total_pages" ] && page="$total_pages"
    [ "$page" -lt 1 ] && page=1

    start=$(( (page - 1) * per_page ))
    end=$(( start + per_page - 1 ))
    [ "$end" -ge "$(( total - 1 ))" ] && end=$(( total - 1 ))
    local rows=$(( total > 0 ? end - start + 1 : 0 ))
    [ "$cursor" -ge "$rows" ] && cursor=$(( rows > 0 ? rows - 1 : 0 ))
    [ "$cursor" -lt 0 ] && cursor=0

    if [ "$dirty" -eq 1 ]; then
      cur_active=$(get_logo 2>/dev/null || true)
      cur_active="${cur_active##*/}"
      dirty=0
    fi
    local mode_lbl="Built-in (${total}, cached)"
    [ "$mode" = "custom" ] && mode_lbl="Custom dir (${total} files)"

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_gpad "${C_CYAN_B}${C_BOLD}Fastfetch Logo Gallery${C_RST}               ${C_DIM}Page ${page}/${total_pages}${C_RST}"
    _f_gpad "${C_DIM}${mode_lbl}  [Tab] switch source${C_RST}"
    [ -n "$filter" ] && _f_gpad "${C_YELLOW_B}Filter:${C_RST} ${filter}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_D}╣${C_RST}"

    if [ "$total" -eq 0 ]; then
      _f_gpad "${C_DIM}No logos in this source (press Tab to switch)${C_RST}"
      rows=1
    else
      local r=0
      for ((i=start; i<=end; i++)); do
        local num=""
        printf -v num "%3d" $((i + 1))
        local lname="${logos[$i]}"
        local mark=""
        [ "$lname" = "$cur_active" ] && mark=" ${C_YELLOW_B}*${C_RST}"
        [ "${#lname}" -gt 44 ] && lname="${lname:0:41}..."
        if [ "$r" -eq "$cursor" ]; then
          _f_gpad "${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}) ${C_WHITE}${C_UNDER}${lname}${C_RST}${mark}"
        else
          _f_gpad " ${C_GREEN_B}${num}${C_RST}) ${C_WHITE}${lname}${C_RST}${mark}"
        fi
        r=$((r + 1))
      done
    fi

    local pad_rows=$(( per_page - rows ))
    for ((j=0; j<pad_rows; j++)); do
      _frame_add "${C_CYAN_B}║${C_RST}                                                         ${C_CYAN_B}║${C_RST}"
    done

    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] move  [←/→] page  [Enter/<num>] preview  [a]pply  [Tab] custom  [/]search  [x]rand  [q]uit${C_RST}"
    fi
    _frame_flush

    toast=""
    local num_buf=""
    choice=""
    while true; do
      _read_key
      case "$_KEY" in
        RESIZE) choice="REDRAW"; break ;;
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
        RIGHT|PGDN|n|N) choice="n"; break ;;
        LEFT|PGUP|p|P|b|B) choice="p"; break ;;
        HOME|g) page=1; cursor=0; choice="REDRAW"; break ;;
        END|G) page="$total_pages"; cursor=0; choice="REDRAW"; break ;;
        TAB|SHIFT_TAB|t|T) choice="toggle_src"; break ;;
        q|Q|ESC) choice="q"; break ;;
        r|R) choice="r"; break ;;
        a|A) choice="apply_sel"; break ;;
        x|X) choice="random"; break ;;
        '/')
          _cursor_show
          echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Search logos: ")"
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
          [ -z "$num_buf" ] && printf '%b ' "${C_CYAN_B}▸${C_RST}"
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
      toggle_src)
        if [ "$mode" = "builtin" ]; then
          mode="custom"
          orig=("${custom_orig[@]}")
        else
          mode="builtin"
          orig=("${builtin_orig[@]}")
        fi
        filter=""
        logos=("${orig[@]}")
        total=${#logos[@]}; page=1; cursor=0 ;;
      r)
        filter=""; logos=("${orig[@]}"); total=${#logos[@]}; page=1; cursor=0 ;;
      apply_sel)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
          cur_active="${logos[$idx]}"
          toast="Applied '${logos[$idx]}'!"
        fi ;;
      random)
        if [ "$total" -gt 0 ]; then
          idx=$(( RANDOM % total ))
          page=$(( (idx / per_page) + 1 ))
          cursor=$(( idx % per_page ))
        fi ;;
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
          toast="No matches for '${choice:1}'"
        fi
        printf '\033[2J\033[H' ;;
      *)
        idx=$(( choice - 1 ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          # Interactive preview loop: full color, flip prev/next, jump random, or cycle color themes live
          local preview_themes=(nord catppuccin dracula gruvbox tokyonight rosepine monokai matrix sunset ocean everforest kanagawa)
          local pt_idx=0
          while true; do
            _cursor_show
            printf '\033[2J\033[H'
            _tui_line
            _gpad "${C_BOLD}Preview ($((idx + 1))/${total}): ${C_CYAN_B}${logos[$idx]}${C_RST}"
            _tui_sep "═"
            if [ "$mode" = "custom" ]; then
              local gp_file="$LOGOS_DIR/${logos[$idx]}"
              if is_media_ext "$gp_file"; then
                local gp_type="chafa" gp_play="" gp_dims="" gp_ax="" gp_v1="" gp_v2="" gp_mode="auto"
                in_kitty && gp_type=$(_best_kitty_type "$gp_file")
                # Keep gallery flipping snappy on long videos by showing an instant poster preview
                if is_video_ext "$gp_file" && [ "$(_video_duration_sec "$gp_file")" -gt 12 ]; then
                  gp_mode="static"
                fi
                gp_play=$(_prepare_media_for_fastfetch "$gp_file" "$gp_type" "$gp_mode" 2>/dev/null || echo "$gp_file")
                gp_dims=$(logo_fit_dims "$gp_type" "$gp_file" 2>/dev/null || true)
                local -a gp_args=(--logo-type "$gp_type" --logo "$gp_play")
                if [ -n "$gp_dims" ]; then
                  read -r gp_ax gp_v1 gp_v2 <<< "$gp_dims"
                  if [ "$gp_ax" = "both" ] && [ -n "$gp_v1" ] && [ -n "$gp_v2" ]; then
                    gp_args+=(--logo-width "$gp_v1" --logo-height "$gp_v2")
                  elif [ "$gp_ax" = "height" ] && [ -n "$gp_v1" ]; then
                    gp_args+=(--logo-height "$gp_v1")
                  elif [ -n "$gp_v1" ]; then
                    gp_args+=(--logo-width "$gp_v1")
                  fi
                fi
                fastfetch --config "$CONFIG_FILE" "${gp_args[@]}" --pipe false 2>&1 || true
              else
                fastfetch --config "$CONFIG_FILE" --logo-type file --logo "$gp_file" --pipe false 2>&1 || true
              fi
            else
              fastfetch --config "$CONFIG_FILE" --logo-type builtin --logo "${logos[$idx]}" --pipe false 2>&1 || true
            fi
            _tui_bot
            echo -e "  ${C_DIM}[y/Enter] Apply  [←/→] Prev/Next  [x] Random  [c] Cycle Theme  [q/Esc] Back${C_RST}"
            echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} ")"
            _read_key
            case "$_KEY" in
              RESIZE) continue ;;
              y|Y|ENTER)
                set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
                cur_active="${logos[$idx]}"
                toast="Applied '${logos[$idx]}'!"
                break ;;
              RIGHT|n|N)
                idx=$(( (idx + 1) % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              LEFT|p|P)
                idx=$(( (idx - 1 + total) % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              x|X)
                idx=$(( RANDOM % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              c|C)
                apply_color_theme "${preview_themes[$pt_idx]}" >/dev/null 2>&1 || true
                pt_idx=$(( (pt_idx + 1) % ${#preview_themes[@]} )) ;;
              q|Q|ESC|*)
                break ;;
            esac
          done
          printf '\033[2J\033[H'
        else
          toast="Invalid number (1-$total)"
        fi ;;
    esac
  done
  [ "$own_alt" -eq 1 ] && _alt_leave
  _cursor_show
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
}

# ── Main dispatch ────────────────────────────────────────────
main() {
  case "${1:-}" in
    version|--version) echo "fastfetch-config $VERSION"; return 0 ;;
    help|--help|-h)    usage; return 0 ;;
    completions|completion) print_completions "${2:-}" "${3:-}"; return 0 ;;
    config-path|configpath) echo "$CONFIG_FILE"; return 0 ;;
    doctor|check)      doctor "${2:-}"; return 0 ;;
  esac
  need_jq
  mkdir -p "$LOGOS_DIR" "$BACKUP_DIR" "$PROFILES_DIR"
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
        padding|pad) set_logo_padding "${3:-}" "${4:-}" "${5:-}" ;;
        position|pos) set_logo_position "${3:-}" ;;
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
        echo "Custom logos in $LOGOS_DIR:"
        local _cf=""
        while IFS= read -r _cf; do
          [ -n "$_cf" ] && printf '  [%s] %s\n' "$(_logo_kind_tag "$LOGOS_DIR/$_cf")" "$_cf"
        done < <(list_custom_logos)
      fi ;;
    color)
      case "${2:-}" in
        list)
          cols=$(get_colors)
          echo "Current logo color overrides:"
          if [ -z "$cols" ]; then
            echo "  (none set)"
          else
            while IFS= read -r line; do
              echo -e "  $(_hex_swatch "${line#*: }") $line"
            done <<< "$cols"
          fi ;;
        names|list-names) list_color_names ;;
        theme)
          [ -z "${3:-}" ] && { echo "Usage: fastfetch-config color theme <nord|catppuccin|dracula|gruvbox|tokyonight|rosepine|monokai|matrix|sunset|ocean|everforest|kanagawa|random>"; exit 1; }
          apply_color_theme "$3" ;;
        search) [ -z "${3:-}" ] && { echo "Usage: fastfetch-config color search <term>"; exit 1; }
                search_colors "$3" ;;
        reset) reset_colors ;;
        *)
          [ -z "${2:-}" ] || [ -z "${3:-}" ] && { echo "Usage: fastfetch-config color <slot(1-9)> <color>"; echo "       fastfetch-config color theme <name>"; echo "       fastfetch-config color list"; echo "       fastfetch-config color reset"; exit 1; }
          set_color "$2" "$3" ;;
      esac ;;
    display)
      manage_display "${2:-}" "${3:-}" ;;
    chafa)
      case "${2:-}" in
        on|enable)        set_chafa on "${3:-}" ;;
        raw|chafaRaw)     set_chafa raw "${3:-}" ;;
        fit|refit)        set_logo_fit ;;
        size)             set_logo_size "${3:-}" "${4:-}" ;;
        off|disable|auto) set_chafa off ;;
        "")
          echo "Image: $(get_image)"
          echo "Usage: fastfetch-config chafa [on|off|raw|fit|size] [file]" ;;
        *)
          if _resolve_logo_file "$2" 1 >/dev/null 2>&1; then
            set_chafa on "$2"
          else
            echo "Unknown option: $2"; echo "Usage: fastfetch-config chafa [on|off|raw|fit|size] [file]"
          fi ;;
      esac ;;
    kitty)
      case "${2:-}" in
        on|enable)           set_kitty on "${3:-}" ;;
        icat|kitty-icat)     set_kitty icat "${3:-}" ;;
        direct|kitty-direct) set_kitty direct "${3:-}" ;;
        protocol)            set_kitty protocol "${3:-}" ;;
        size)                set_logo_size "${3:-}" "${4:-}" ;;
        off|disable|auto)    set_kitty off ;;
        "")
          echo "Kitty: $(get_kitty)"
          echo "Usage: fastfetch-config kitty [on|icat|direct|protocol|off|size] [file]" ;;
        *)
          if _resolve_logo_file "$2" 1 >/dev/null 2>&1; then
            set_kitty on "$2"
          else
            echo "Unknown option: $2"
            echo "Usage: fastfetch-config kitty [on|icat|direct|protocol|off|size] [file]"
          fi ;;
      esac ;;
    gif|video)
      case "${2:-}" in
        play|preview)
          if [ "${3:-}" = "--audio" ]; then
            play_gif_fetch "${4:-}" 1
          elif [ "${4:-}" = "--audio" ]; then
            play_gif_fetch "${3:-}" 1
          else
            play_gif_fetch "${3:-}" 0
          fi ;;
        --audio) play_gif_fetch "${3:-}" 1 ;;
        "")      play_gif_fetch "" 0 ;;
        *)       set_gif "$2" ;;
      esac ;;
    image)
      case "${2:-}" in
        on|enable)        set_chafa on "${3:-}" ;;
        raw)              set_chafa raw "${3:-}" ;;
        off|disable|auto) set_chafa off ;;
        status|"")        echo "Image rendering: $(get_image)" ;;
        *)
          if _resolve_logo_file "$2" 1 >/dev/null 2>&1; then
            set_logo "$2"
          else
            echo "Unknown option: $2"; echo "Usage: fastfetch-config image [on|raw|off|<file>]"
          fi ;;
      esac ;;
    status)
      echo "Fastfetch config: $CONFIG_FILE"
      echo "Logo: $(get_logo)"
      echo "Image: $(get_image)"
      echo "OS name: $(get_osname)"
      echo "Custom logos dir: $LOGOS_DIR"
      cols=$(get_colors)
      if [ -n "$cols" ]; then
        echo "Logo colors:"
        while IFS= read -r line; do
          echo -e "  $(_hex_swatch "${line#*: }") $line"
        done <<< "$cols"
      fi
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
    undo) undo_last ;;
    edit) edit_config ;;
    preview) fastfetch --config "$CONFIG_FILE" ;;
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
    doctor|check) doctor "${2:-}" ;;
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
    profile) manage_profile "${2:-}" "${3:-}" ;;
    random|shuffle) shuffle_setup ;;
    bench|benchmark) bench_fastfetch "${2:-5}" ;;
    completions|completion) print_completions "${2:-}" "${3:-}" ;;
    help|--help|-h) usage ;;
    *)
      auto_logo_mode
      check_update_quiet
      [ "$FF_IS_IMAGE" -eq 1 ] && [ -t 1 ] && set -- "$@" --pipe false
      auto_fit_and_run "$@" ;;
  esac
}
{
  main "$@"
  exit $?
}

FFSCRIPT
  chmod +x "$tmp_cfg"
  mv -f "$tmp_cfg" "$BIN_DIR/fastfetch-config"
  ok "Installed fastfetch-config -> $BIN_DIR/fastfetch-config"

  cat > "$tmp_ff" << 'FFALIAS'
#!/usr/bin/env bash
exec "$(dirname "$0")/fastfetch-config" "$@"
FFALIAS
  chmod +x "$tmp_ff"
  mv -f "$tmp_ff" "$BIN_DIR/ff"
  ok "Installed ff alias -> $BIN_DIR/ff"
}

# ── Config setup ────────────────────────────────────────────
setup_config() {
  mkdir -p "$CONFIG_DIR" "$LOGOS_DIR" "$CONFIG_DIR/backups"
  rm -f "$CONFIG_DIR/.scaled_logo_cache" "$CONFIG_DIR/.scaled_logo_meta" 2>/dev/null || true

  if [ -f "$CONFIG_DIR/config.jsonc" ] && [[ " $* " == *" -nodelete "* ]]; then
    info "Config already exists at $CONFIG_DIR/config.jsonc - Preserving it as -nodelete was used"
  else
    if [ -f "$CONFIG_DIR/config.jsonc" ]; then
      local bak="$CONFIG_DIR/backups/pre-install-$(date +%Y%m%d-%H%M%S).jsonc"
      cp -f "$CONFIG_DIR/config.jsonc" "$bak" 2>/dev/null || true
      warn "Backed up old config -> $bak"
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
  local shell_name="${SHELL##*/}"
  local shell_rc=""
  case "$shell_name" in
    bash) shell_rc=".bashrc" ;;
    zsh)  shell_rc=".zshrc" ;;
    fish) shell_rc=".config/fish/config.fish" ;;
  esac
  [ -z "$shell_rc" ] && return 0

  RC_FILE="$HOME/$shell_rc"
  local rc_file="$RC_FILE"
  mkdir -p "$(dirname "$rc_file")"

  # Handle read-only or /nix/store-managed shell rc files (common on NixOS with Home Manager)
  local rc_target=""
  [ -L "$rc_file" ] && rc_target=$(readlink -f "$rc_file" 2>/dev/null || readlink "$rc_file" 2>/dev/null || echo "")
  if [[ "$rc_target" == /nix/store/* ]] || { { [ -e "$rc_file" ] || [ -L "$rc_file" ]; } && [ ! -w "$rc_file" ]; }; then
    if case ":${PATH}:" in *":${HOME}/.local/bin:"*) true ;; *) false ;; esac \
      || grep -q '\.local/bin' "$rc_file" 2>/dev/null; then
      ok "PATH already includes ~/.local/bin (managed by Nix/Home Manager)"
    else
      warn "$shell_rc is read-only (managed by NixOS/Home Manager)"
      info "Add ~/.local/bin to PATH in configuration.nix:  environment.localBinInPath = true;"
      info "Or in Home Manager (home.nix):                home.sessionPath = [ \"\$HOME/.local/bin\" ];"
    fi
    return 0
  fi

  [ ! -f "$rc_file" ] && touch "$rc_file"

  if [ "$shell_name" = "fish" ]; then
    if ! grep -q '\.local/bin' "$rc_file" 2>/dev/null; then
      echo "" >> "$rc_file"
      echo '# Added by fastfetch-config installer' >> "$rc_file"
      echo 'set -gx PATH $HOME/.local/bin $PATH' >> "$rc_file"
      ok "Added ~/.local/bin to PATH in $shell_rc"
    else
      ok "PATH entry already in $shell_rc"
    fi
  else
    if ! grep -q 'export PATH="$HOME/.local/bin:$PATH"' "$rc_file" 2>/dev/null; then
      echo "" >> "$rc_file"
      echo '# Added by fastfetch-config installer' >> "$rc_file"
      echo 'export PATH="$HOME/.local/bin:$PATH"' >> "$rc_file"
      ok "Added ~/.local/bin to PATH in $shell_rc"
    else
      ok "PATH entry already in $shell_rc"
    fi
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
install_deps "$@"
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
echo -e "    ff --audio              Run fastfetch and play audio with your video logo"
echo -e "    ff tui                  Open interactive TUI menu (arrow keys + hotkeys)"
echo -e "    ff gallery              Browse built-in & custom logos (cached + arrow keys)"
echo -e "    ff chafa [on|off|raw|fit]   Toggle chafa image rendering"
echo -e "    ff kitty [on|icat|direct]   Toggle native Kitty image rendering"
echo -e "    ff video <file|play>        Set or play a GIF/WebP/video logo"
echo -e "    ff logo [name|random|padding|position|size]"
echo -e "    ff display [separator|color|compact]"
echo -e "    ff preset <name>        default/minimal/neofetch/hardware/server/full"
echo -e "    ff profile <save|load|list|delete> [name]"
echo -e "    ff color theme <name>   nord/catppuccin/dracula/gruvbox/tokyonight/..."
echo -e "    ff undo                 Undo (or redo) your last config change"
echo -e "    ff edit                 Edit config.jsonc with automatic validation"
echo -e "    ff doctor --fix         Diagnose & auto-repair config or missing dirs"
echo -e "    ff completions <shell>  Print shell completions (bash/zsh/fish)"
echo -e "    ff update [check|testing]  Update stable or testing builds"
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
