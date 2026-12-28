#!/usr/bin/env bash
# My god, what are you doing!?
# Stop messing with the code!
# ...or don't, I'm a script, not a cop.
set -euo pipefail

VERSION="V1.8.2"
# install-ff-testing.sh sets FF_CHANNEL=testing instead of duplicating this whole file.
if [ "${FF_CHANNEL:-}" = "testing" ]; then
  VERSION="git-testing"
fi
BIN_DIR="${HOME}/.local/bin"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch"
LOGOS_DIR="$CONFIG_DIR/logos"
RC_FILE=""

# Installer UI Colors
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
BLUE='\033[0;34m'; CYAN='\033[0;36m'; NC='\033[0m'
BOLD='\033[1m'

info()  { echo -e "${CYAN}::${NC} $1"; }
warn()  { echo -e "${YELLOW}::${NC} $1"; }
ok()    { echo -e "${GREEN}::${NC} $1"; }
die()   { echo -e "${RED}::${NC} $1" >&2; exit 1; }
need_cmd() { command -v "$1" &>/dev/null || die "Missing: $1"; }

# Distro detection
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

# Install deps
install_deps() {
  echo -e "${CYAN}::${NC} Checking dependencies..."
  if [ "${DISTRO:-}" = "nixos" ]; then
    install_deps_nixos "$@"
    return 0
  fi

  local pkgs=()
  command -v jq &>/dev/null || pkgs+=(jq)
  command -v chafa &>/dev/null || pkgs+=(chafa)
  if ! command -v convert &>/dev/null && ! command -v magick &>/dev/null; then
    case "${DISTRO:-}" in
      fedora|centos|rhel|nobara|rocky|almalinux) pkgs+=(ImageMagick) ;;
      *) pkgs+=(imagemagick) ;;
    esac
  fi
  command -v ffmpeg &>/dev/null || pkgs+=(ffmpeg)
  [ ${#pkgs[@]} -eq 0 ] && { ok "Dependencies ready"; return 0; }

  case "${DISTRO:-}" in
    arch|cachyos|endeavouros|garuda|manjaro|artix|arcolinux)
      sudo pacman -S --noconfirm "${pkgs[@]}" ;;
    ubuntu|debian|pop|linuxmint|elementary|kali|parrot|zorin|mx|raspbian)
      sudo apt update && sudo apt install -y "${pkgs[@]}" ;;
    fedora|centos|rhel|nobara|rocky|almalinux|bazzite)
      sudo dnf install -y "${pkgs[@]}" ;;
    opensuse*|suse)
      sudo zypper install -y "${pkgs[@]}" ;;
    alpine)
      sudo apk add "${pkgs[@]}" ;;
    void)
      sudo xbps-install -Sy "${pkgs[@]}" ;;
    gentoo)
      pkgs=()
      command -v jq &>/dev/null || pkgs+=(app-misc/jq)
      command -v chafa &>/dev/null || pkgs+=(media-gfx/chafa)
      if ! command -v convert &>/dev/null && ! command -v magick &>/dev/null; then
        pkgs+=(media-gfx/imagemagick)
      fi
      command -v ffmpeg &>/dev/null || pkgs+=(media-video/ffmpeg)
      [ ${#pkgs[@]} -gt 0 ] && sudo emerge "${pkgs[@]}" ;;
    macos|darwin)
      if command -v brew &>/dev/null; then
        brew install "${pkgs[@]}"
      elif command -v port &>/dev/null; then
        sudo port install "${pkgs[@]}"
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

# Default config JSON
# The default config lives in one place only: the tool itself.
gen_default_config() {
  if [ -x "$BIN_DIR/fastfetch-config" ]; then
    "$BIN_DIR/fastfetch-config" --print-default-config
    return $?
  fi
  die "Cannot print the default config: $BIN_DIR/fastfetch-config is missing"
}

# Embed fastfetch-config script
install_scripts() {
  mkdir -p "$BIN_DIR"
  local tmp_cfg="$BIN_DIR/.fastfetch-config.tmp.$$"
  local tmp_ff="$BIN_DIR/.ff.tmp.$$"
  local tmp_fetch="$BIN_DIR/.fetch.tmp.$$"
  local tmp_nf="$BIN_DIR/.neofetch.tmp.$$"
  trap 'rm -f "$tmp_cfg" "$tmp_ff" "$tmp_fetch" "$tmp_nf" 2>/dev/null || true' EXIT INT TERM

  cat > "$tmp_cfg" << 'FFSCRIPT'
#!/usr/bin/env bash
set -euo pipefail

VERSION="V1.8.2"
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
FAST_META="$CONFIG_DIR/.fast_meta"
UNDO_FILE="$CONFIG_DIR/.undo_snapshot.jsonc"
HISTORY_DIR="$CONFIG_DIR/.history"
REDO_DIR="$CONFIG_DIR/.redo"
ACTIVE_FX_FILE="$CONFIG_DIR/.active_effect"
LAST_FX_FILE="$CONFIG_DIR/.last_effect"
ANIMS_DIR="$CONFIG_DIR/anims"
ACTIVE_ANIM_FILE="$CONFIG_DIR/.active_anim"
OS_HEAL_SIG="$CONFIG_DIR/.os_heal_sig"
RULES_FILE="$CONFIG_DIR/rules.conf"
RULES_FLAG="$CONFIG_DIR/.rules_on"
RULES_STATE="$CONFIG_DIR/.rules_state"
ALIAS_FILE="$CONFIG_DIR/aliases.conf"
JOURNAL_FILE="$CONFIG_DIR/.journal"

# Color Map (175+ named colors)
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

# Utility & Cleanup
CLEANUP_FILES=()
_CURSOR_HIDDEN=0
_ALT_ACTIVE=0
_MOUSE_ON=0
_TUI_MOUSE_WANT=0
_mouse_on() {
  if [ -t 1 ] && [ "$_MOUSE_ON" -eq 0 ]; then
    printf '\033[?1000h\033[?1006h'
    _MOUSE_ON=1
  fi
}
_mouse_off() {
  if [ "$_MOUSE_ON" -eq 1 ]; then
    printf '\033[?1000l\033[?1006l' >/dev/tty 2>/dev/null || printf '\033[?1000l\033[?1006l'
    _MOUSE_ON=0
  fi
}
_alt_enter() {
  if [ -t 1 ] && [ "$_ALT_ACTIVE" -eq 0 ]; then
    printf '\033[?1049h\033[2J\033[H'
    _ALT_ACTIVE=1
  fi
  _TUI_MOUSE_WANT=1
  _mouse_on
}
_alt_leave() {
  _TUI_MOUSE_WANT=0
  _mouse_off
  if [ "$_ALT_ACTIVE" -eq 1 ]; then
    printf '\033[?1049l' >/dev/tty 2>/dev/null || printf '\033[?1049l'
    _ALT_ACTIVE=0
  fi
}
_cleanup() {
  _TUI_MOUSE_WANT=0
  if [ "$_MOUSE_ON" -eq 1 ]; then
    printf '\033[?1000l\033[?1006l' >/dev/tty 2>/dev/null || true
    _MOUSE_ON=0
  fi
  if [ "$_ALT_ACTIVE" -eq 1 ]; then
    printf '\033[?1049l' >/dev/tty 2>/dev/null || true
    _ALT_ACTIVE=0
  fi
  if [ "$_CURSOR_HIDDEN" -eq 1 ]; then
    printf '\033[?25h' >/dev/tty 2>/dev/null || true
    _CURSOR_HIDDEN=0
  fi
  [ "${#CLEANUP_FILES[@]}" -eq 0 ] && return 0
  # -rf: the list can hold temp folders (ff record) as well as temp files.
  rm -rf "${CLEANUP_FILES[@]}"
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
  [ "$_TUI_MOUSE_WANT" -eq 1 ] && _mouse_on
  return 0
}
_cursor_show() {
  _mouse_off
  if [ "$_CURSOR_HIDDEN" -eq 1 ]; then
    printf '\033[?25h'
    _CURSOR_HIDDEN=0
  fi
}

die() { _alt_leave; _cursor_show; echo -e "${C_RED}::${C_RST} $1" >&2; exit 1; }
# Swap in new contents without replacing the file itself, so symlinks (stow,
# chezmoi) and permissions survive.
_overwrite_file() {
  cat "$1" > "$2" && rm -f "$1"
}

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

# Safe filename slug validator (strictly rejects path traversal and invalid filenames)
_safe_slug() {
  local raw="${1:-}"
  [ -z "$raw" ] && return 1
  case "$raw" in
    */*|*\\*|*..*|.*) return 1 ;;
  esac
  [[ "$raw" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || return 1
  printf '%s' "$raw"
}

# JSONC Comment & Trailing-Comma Stripper (preserves URLs/strings)
strip_jsonc() {
  awk '
    BEGIN { in_str=0; in_block=0; buf="" }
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
      buf = buf out "\n"
    }
    END {
      # Second pass: drop trailing commas before } or ] outside quoted strings
      res = ""; s = 0; len = length(buf); i = 1
      while (i <= len) {
        c = substr(buf, i, 1)
        if (s) {
          res = res c
          if (c == "\\" && i < len) { res = res substr(buf, i + 1, 1); i += 2; continue }
          if (c == "\"") { s = 0 }
          i++; continue
        }
        if (c == "\"") { s = 1; res = res c; i++; continue }
        if (c == ",") {
          j = i + 1
          while (j <= len) {
            nc = substr(buf, j, 1)
            if (nc != " " && nc != "\t" && nc != "\r" && nc != "\n") break
            j++
          }
          if (j <= len) {
            nc = substr(buf, j, 1)
            if (nc == "}" || nc == "]") { i++; continue }
          }
        }
        res = res c; i++
      }
      printf "%s", res
    }
  ' "$1"
}

# Safe JSON/JSONC reader for jq
jq_read() {
  local f="${!#}"
  if jq "$@" 2>/dev/null; then
    return 0
  fi
  # Fallback: strip JSONC comments & trailing commas and feed jq via stdin
  local args=("$@")
  unset "args[${#args[@]}-1]"
  strip_jsonc "$f" | jq "${args[@]}"
}

# Push a snapshot onto the 20-step undo history ring (and keep legacy UNDO_FILE synced)
_HISTORY_MAX=20
_push_undo_snapshot() {
  [ -f "$CONFIG_FILE" ] || return 0
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  local stamp=""
  stamp=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo "0")
  local seq=0
  shopt -s nullglob
  local existing=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  seq=$(( ${#existing[@]} + 1 ))
  local snap=""
  printf -v snap '%s/%s-%04d-%d.jsonc' "$HISTORY_DIR" "$stamp" "$seq" "$$"
  cp -f "$CONFIG_FILE" "$snap" 2>/dev/null || true
  rm -f "$REDO_DIR"/*.jsonc 2>/dev/null || true
  # Prune oldest beyond _HISTORY_MAX
  shopt -s nullglob
  local all=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  local total=${#all[@]}
  if [ "$total" -gt "$_HISTORY_MAX" ]; then
    local drop=$(( total - _HISTORY_MAX )) i=0
    for ((i=0; i<drop; i++)); do
      rm -f "${all[$i]}" 2>/dev/null || true
    done
  fi
  return 0
}

_undo_depth() {
  shopt -s nullglob
  local all=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  echo "${#all[@]}"
}

_redo_depth() {
  shopt -s nullglob
  local all=("$REDO_DIR"/*.jsonc)
  shopt -u nullglob
  echo "${#all[@]}"
}

# Atomic jq writer with automatic undo snapshot & empty-file guard
_SKIP_UNDO=0
FF_DRY_RUN=0
# Non-fatal writer: returns 1 on failure so callers can retry or report it.
_jq_apply_raw() {
  mkdir -p "$CONFIG_DIR"
  local tmp
  tmp=$(mktemp "$CONFIG_DIR/.config.XXXXXX")
  CLEANUP_FILES+=("$tmp")
  local ok_json=0
  if jq "$@" "$CONFIG_FILE" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    ok_json=1
  elif strip_jsonc "$CONFIG_FILE" | jq "$@" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    ok_json=1
  fi
  if [ "$ok_json" -eq 1 ]; then
    if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
      echo "[dry-run] Would update $CONFIG_FILE:"
      diff -u "$CONFIG_FILE" "$tmp" 2>/dev/null || true
      rm -f "$tmp"
      return 0
    fi
    if [ "$_SKIP_UNDO" -eq 0 ] && [ -f "$CONFIG_FILE" ]; then
      _push_undo_snapshot
    fi
    mv -f "$tmp" "$CONFIG_FILE"
    _FF_SIG_CACHE=""
    local _who="${FUNCNAME[1]:-cli}"
    [ "$_who" = "jq_apply" ] && _who="${FUNCNAME[2]:-cli}"
    _journal_add "$_who" "${@: -1}"
    rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
    return 0
  fi
  rm -f "$tmp"
  return 1
}
# Fatal writer: keeps the old behaviour for every existing call site.
jq_apply() {
  _jq_apply_raw "$@" && return 0
  die "Failed updating $CONFIG_FILE (invalid JSON/JSONC syntax - run 'ff doctor --fix')"
}
# Build a jq-safe path expression. Odd or numeric segments become ["n"], so
# `ff set .logo.color.1 red` works instead of dying on a jq syntax error.
_jq_path_expr() {
  local raw="${1:-}" seg="" out=""
  local -a parts=()
  [[ "$raw" != .* ]] && raw=".$raw"
  case "$raw" in
    *'['*|*']'*) printf '%s' "$raw"; return 0 ;;
  esac
  raw="${raw#.}"
  IFS='.' read -r -a parts <<< "$raw"
  for seg in "${parts[@]}"; do
    [ -z "$seg" ] && continue
    if [[ "$seg" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      out+=".$seg"
    else
      seg="${seg//\\/\\\\}"
      seg="${seg//\"/\\\"}"
      out+="[\"$seg\"]"
    fi
  done
  [ -z "$out" ] && out="."
  printf '%s' "$out"
}

list_undo_history() {
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  shopt -s nullglob
  local all=("$HISTORY_DIR"/*.jsonc)
  local rfiles=("$REDO_DIR"/*.jsonc)
  shopt -u nullglob
  if [ "${#all[@]}" -eq 0 ]; then
    echo "No undo history recorded yet."
  else
    echo "Undo history (most recent first, ${#all[@]}/${_HISTORY_MAX}):"
    local i=0 step=1
    for ((i=${#all[@]}-1; i>=0; i--)); do
      local f="${all[$i]}"
      local b="${f##*/}"; b="${b%.jsonc}"
      printf '  %2d) %-28s (%s)\n' "$step" "$b" "$(stat_mtime_str "$f")"
      step=$((step + 1))
    done
  fi
  if [ "${#rfiles[@]}" -gt 0 ]; then
    echo "Redo available: ${#rfiles[@]} step(s) (run 'ff redo')"
  fi
}

undo_last() {
  local arg="${1:-}"
  if [ "$arg" = "list" ] || [ "$arg" = "history" ]; then
    list_undo_history
    return 0
  fi
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  shopt -s nullglob
  local all=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  local steps=1
  if [ -n "$arg" ]; then
    if is_numeric "$arg" && [ "$arg" -ge 1 ]; then
      steps="$arg"
    else
      echo "Usage: ff undo [list|N]"
      return 1
    fi
  fi
  if [ "${#all[@]}" -gt 0 ]; then
    [ "$steps" -gt "${#all[@]}" ] && steps="${#all[@]}"
    local target_idx=$(( ${#all[@]} - steps ))
    local target="${all[$target_idx]}"
    if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
      echo "[dry-run] Would undo $steps step(s):"
      diff -u "$CONFIG_FILE" "$target" || true
      return 0
    fi
    local stamp=""
    stamp=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo "0")
    local rsnap=""
    printf -v rsnap '%s/%s-%04d-%d.jsonc' "$REDO_DIR" "$stamp" "$(( $(_redo_depth) + 1 ))" "$$"
    [ -f "$CONFIG_FILE" ] && cp -f "$CONFIG_FILE" "$rsnap" 2>/dev/null || true
    cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
    cp -f "$target" "$CONFIG_FILE"
    local k=0
    for ((k=target_idx; k<${#all[@]}; k++)); do
      rm -f "${all[$k]}" 2>/dev/null || true
    done
    rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
    local rem; rem=$(_undo_depth)
    ok "Undid ${steps} step(s) (${rem} remaining; run 'ff redo' to restore)"
    return 0
  fi
  if [ ! -f "$UNDO_FILE" ] || [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "Nothing to undo yet."
    return 0
  fi
  local tmp
  tmp=$(mktemp "$CONFIG_DIR/.undo-swap.XXXXXX")
  CLEANUP_FILES+=("$tmp")
  cp -f "$CONFIG_FILE" "$tmp"
  cp -f "$UNDO_FILE" "$CONFIG_FILE"
  mv -f "$tmp" "$UNDO_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  ok "Undid last config change"
}

redo_last() {
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  shopt -s nullglob
  local rfiles=("$REDO_DIR"/*.jsonc)
  shopt -u nullglob
  if [ "${#rfiles[@]}" -eq 0 ]; then
    echo "Nothing to redo."
    return 0
  fi
  local target="${rfiles[${#rfiles[@]}-1]}"
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Would redo:"
    diff -u "$CONFIG_FILE" "$target" || true
    return 0
  fi
  local stamp=""
  stamp=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo "0")
  local hsnap=""
  printf -v hsnap '%s/%s-%04d-%d.jsonc' "$HISTORY_DIR" "$stamp" "$(( $(_undo_depth) + 1 ))" "$$"
  [ -f "$CONFIG_FILE" ] && cp -f "$CONFIG_FILE" "$hsnap" 2>/dev/null || true
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  cp -f "$target" "$CONFIG_FILE"
  rm -f "$target" 2>/dev/null || true
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  ok "Redid config change ($(_redo_depth) redo remaining)"
}

# Output colors & TUI Accent Engine
C_RED='\033[0;31m'; C_GREEN='\033[0;32m'; C_YELLOW='\033[1;33m'
C_CYAN='\033[0;36m'; C_RST='\033[0m'
C_BOLD='\033[1m'
C_DIM='\033[2m'; C_UNDER='\033[4m'; C_REV='\033[7m'
C_CYAN_B='\033[1;36m'; C_GREEN_B='\033[1;32m'; C_MAGENTA='\033[0;35m'
C_MAGENTA_B='\033[1;35m'; C_BLUE='\033[0;34m'; C_WHITE='\033[1;37m'
C_BG_BLUE='\033[44m'; C_BG_CYAN='\033[46m'
C_RED_B='\033[1;31m'; C_YELLOW_B='\033[1;33m'
C_SEL_BG=""
_HAS_TC=0
case "${TERM:-}:${COLORTERM:-}" in
  *truecolor*|*24bit*|*kitty*|*ghostty*|*wezterm*|*alacritty*|*foot*)
    _HAS_TC=1
    C_SEL_BG='\033[48;2;36;43;58m' ;;
  *256color*|*tmux*)
    C_SEL_BG='\033[48;5;236m' ;;
esac

TUI_ACCENT_FILE="$CONFIG_DIR/.tui_accent"
TUI_ACCENT_NAME="cyan"
C_BORDER="$C_CYAN"
C_ACC="$C_CYAN"
C_ACC_B="$C_CYAN_B"

_tui_apply_accent_vars() {
  local name="${1:-cyan}"
  name="${name,,}"
  case "$name" in
    lavender|purple|violet)
      TUI_ACCENT_NAME="lavender"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;140;132;224m'
        C_ACC='\033[38;2;180;190;254m'
        C_ACC_B='\033[1;38;2;196;167;255m'
        C_SEL_BG='\033[48;2;44;41;68m'
      else
        C_BORDER="$C_MAGENTA"; C_ACC="$C_MAGENTA"; C_ACC_B="$C_MAGENTA_B"
      fi ;;
    emerald|green|mint)
      TUI_ACCENT_NAME="emerald"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;52;184;138m'
        C_ACC='\033[38;2;110;231;183m'
        C_ACC_B='\033[1;38;2;80;250;165m'
        C_SEL_BG='\033[48;2;28;52;46m'
      else
        C_BORDER="$C_GREEN"; C_ACC="$C_GREEN"; C_ACC_B="$C_GREEN_B"
      fi ;;
    amber|gold|orange)
      TUI_ACCENT_NAME="amber"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;226;158;64m'
        C_ACC='\033[38;2;251;191;96m'
        C_ACC_B='\033[1;38;2;255;208;112m'
        C_SEL_BG='\033[48;2;56;45;30m'
      else
        C_BORDER="$C_YELLOW"; C_ACC="$C_YELLOW"; C_ACC_B="$C_YELLOW_B"
      fi ;;
    rose|pink|crimson)
      TUI_ACCENT_NAME="rose"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;226;104;136m'
        C_ACC='\033[38;2;251;138;168m'
        C_ACC_B='\033[1;38;2;255;122;162m'
        C_SEL_BG='\033[48;2;58;34;46m'
      else
        C_BORDER="$C_RED"; C_ACC="$C_RED"; C_ACC_B="$C_RED_B"
      fi ;;
    mono|slate|minimal)
      TUI_ACCENT_NAME="mono"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;126;134;148m'
        C_ACC='\033[38;2;203;213;225m'
        C_ACC_B='\033[1;38;2;241;245;249m'
        C_SEL_BG='\033[48;2;45;49;58m'
      else
        C_BORDER="$C_DIM"; C_ACC="$C_WHITE"; C_ACC_B="$C_WHITE"
      fi ;;
    *)
      TUI_ACCENT_NAME="cyan"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;56;189;248m'
        C_ACC='\033[38;2;103;232;249m'
        C_ACC_B='\033[1;38;2;125;242;255m'
        C_SEL_BG='\033[48;2;32;44;62m'
      else
        C_BORDER="$C_CYAN"; C_ACC="$C_CYAN"; C_ACC_B="$C_CYAN_B"
      fi ;;
  esac
}

_tui_load_accent() {
  local saved="cyan"
  [ -s "$TUI_ACCENT_FILE" ] && IFS= read -r saved < "$TUI_ACCENT_FILE" 2>/dev/null || saved="cyan"
  _tui_apply_accent_vars "$saved"
}

set_tui_accent() {
  local req="${1:-status}"
  local -a pool=(cyan lavender emerald amber rose mono)
  case "${req,,}" in
    ""|status|list)
      _tui_load_accent
      echo "Active TUI accent: $TUI_ACCENT_NAME"
      echo "Available accents: ${pool[*]}"
      return 0 ;;
    cycle|next)
      _tui_load_accent
      local i=0 next="cyan"
      for ((i=0; i<${#pool[@]}; i++)); do
        if [ "${pool[$i]}" = "$TUI_ACCENT_NAME" ]; then
          next="${pool[$(( (i + 1) % ${#pool[@]} ))]}"
          break
        fi
      done
      req="$next" ;;
  esac
  case "${req,,}" in
    cyan|lavender|purple|violet|emerald|green|mint|amber|gold|orange|rose|pink|crimson|mono|slate|minimal)
      _tui_apply_accent_vars "$req"
      mkdir -p "$CONFIG_DIR"
      printf '%s\n' "$TUI_ACCENT_NAME" > "$TUI_ACCENT_FILE"
      ok "TUI accent theme set to: $TUI_ACCENT_NAME" ;;
    *)
      warn "Unknown TUI accent '$req' (use: ${pool[*]})"
      return 1 ;;
  esac
}
_tui_load_accent

info()  { echo -e "${C_ACC}::${C_RST} $1"; }
warn()  { echo -e "${C_YELLOW}::${C_RST} $1"; }
err()   { echo -e "${C_RED}::${C_RST} $1" >&2; }
ok()    { echo -e "${C_GREEN}::${C_RST} $1"; }

# TUI drawing. No subshells in here: a fork per line makes redraws flicker.
TUI_W=68
_TUI_LM="  "
_TUI_LM_W=2
_TUI_LM_READY=0
_TUI_BAR_D="══════════════════════════════════════════════════════════════════"
_TUI_BAR_S="──────────────────────────────────────────────────────────────────"
_VLEN=0
_FRAME=""
_FRAME_ROW=1
_HIT_R=()
_HIT_X1=()
_HIT_X2=()
_HIT_VAL=()
_HIT_MATCH=""

_tui_update_margin() {
  local cols="${TERM_COLS:-100}"
  is_numeric "$cols" || cols=100
  local lm=$(( (cols - TUI_W) / 2 ))
  [ "$lm" -lt 2 ] && lm=2
  [ "$lm" -gt 36 ] && lm=36
  _TUI_LM_W="$lm"
  printf -v _TUI_LM '%*s' "$lm" ""
  _TUI_LM_READY=1
}

_tui_palette_swatches() {
  # Render compact colored dots reflecting active logo.color slots 1..5
  local out="" c="" slot=0
  while IFS= read -r c; do
    [ -z "$c" ] && continue
    slot=$((slot + 1))
    [ "$slot" -gt 5 ] && break
    if [[ "$c" =~ ^#?[0-9A-Fa-f]{6}$ ]]; then
      local h="${c#\#}"
      local r=$((16#${h:0:2})) g=$((16#${h:2:2})) b=$((16#${h:4:2}))
      out+="\033[38;2;${r};${g};${b}m●\033[0m "
    else
      case "${c,,}" in
        *red*)     out+="\033[1;31m●\033[0m " ;;
        *green*)   out+="\033[1;32m●\033[0m " ;;
        *yellow*)  out+="\033[1;33m●\033[0m " ;;
        *blue*)    out+="\033[1;34m●\033[0m " ;;
        *magenta*|*purple*) out+="\033[1;35m●\033[0m " ;;
        *cyan*)    out+="\033[1;36m●\033[0m " ;;
        *white*)   out+="\033[1;37m●\033[0m " ;;
      esac
    fi
  done < <(jq_read -r '.logo.color // {} | to_entries | sort_by(.key) | .[].value' "$CONFIG_FILE" 2>/dev/null || true)
  printf '%s' "${out% }"
}

_vis_len() {
  local str=""
  printf -v str '%b' "$1"
  local esc=$'\033'
  while [[ "$str" =~ ${esc}\[[0-9\;\?]*[a-zA-Z] ]]; do
    str="${str//${BASH_REMATCH[0]}/}"
  done
  _VLEN=${#str}
}

_hit_add() {
  _HIT_R+=("$1")
  _HIT_X1+=("$2")
  _HIT_X2+=("$3")
  _HIT_VAL+=("$4")
}

_hit_test() {
  local col="${1:-0}" row="${2:-0}" i=0 n=${#_HIT_R[@]}
  _HIT_MATCH=""
  for ((i=0; i<n; i++)); do
    if [ "${_HIT_R[$i]}" -eq "$row" ] && [ "$col" -ge "${_HIT_X1[$i]}" ] && [ "$col" -le "${_HIT_X2[$i]}" ]; then
      _HIT_MATCH="${_HIT_VAL[$i]}"
      return 0
    fi
  done
  return 1
}

_frame_begin() {
  if [ "$_TUI_LM_READY" -eq 0 ]; then
    _term_dims
    _tui_update_margin
  fi
  _FRAME=$'\033[H\033[K\n'
  _FRAME_ROW=2
  _HIT_R=()
  _HIT_X1=()
  _HIT_X2=()
  _HIT_VAL=()
}
_frame_add()   { _FRAME+="${_TUI_LM}$1"$'\033[K\n'; _FRAME_ROW=$((_FRAME_ROW + 1)); }
_frame_flush() { printf '\033[?2026h%b\033[J\033[?2026l' "$_FRAME"; _FRAME=""; }

# Frame borders and dividers
_f_top()     { _frame_add "${C_BORDER}╭${_TUI_BAR_S}╮${C_RST}"; }
_f_bot()     { _frame_add "${C_BORDER}╰${_TUI_BAR_S}╯${C_RST}"; }
_f_sep()     { _frame_add "${C_DIM}├${_TUI_BAR_S}┤${C_RST}"; }
_f_blank()   { _f_gpad ""; }
_f_section() {
  local title="$1"
  _f_gpad ""
  _f_gpad " ${C_ACC_B}${C_BOLD}${title}${C_RST}"
}

# Dynamic-width box helpers (used by YouTube Search & wide TUI views)
_dyn_bar() {
  local ch="$1" n="$2" out=""
  [ "$n" -lt 1 ] && n=1
  printf -v out '%*s' "$n" ""
  printf '%s' "${out// /$ch}"
}
_f_dyn_row() {
  local w="$1" text="$2" line=""
  _vis_len "$text"
  local pad=$(( w - 2 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST}%b%*s${C_BORDER}│${C_RST}" "$text" "$pad" ""
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_dyn_center() {
  local w="$1" text="$2" line=""
  _vis_len "$text"
  local inner=$(( w - 2 ))
  local lp=$(( (inner - _VLEN) / 2 ))
  [ "$lp" -lt 0 ] && lp=0
  local rp=$(( inner - _VLEN - lp ))
  [ "$rp" -lt 0 ] && rp=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST}%*s%b%*s${C_BORDER}│${C_RST}" "$lp" "" "$text" "$rp" ""
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}

# These append to the frame directly and keep _FRAME_ROW right for mouse hitboxes
_f_row() {
  local text="$1" line=""
  local rcol=$(( TUI_W + _TUI_LM_W ))
  _vis_len "$text"
  local pad=$(( TUI_W - 2 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST}%b%*s\033[%dG${C_BORDER}│${C_RST}" "$text" "$pad" "" "$rcol"
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_center() {
  local text="$1" line=""
  local rcol=$(( TUI_W + _TUI_LM_W ))
  _vis_len "$text"
  local inner=$(( TUI_W - 2 ))
  local lp=$(( (inner - _VLEN) / 2 ))
  [ "$lp" -lt 0 ] && lp=0
  local rp=$(( inner - _VLEN - lp ))
  [ "$rp" -lt 0 ] && rp=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST}%*s%b%*s\033[%dG${C_BORDER}│${C_RST}" "$lp" "" "$text" "$rp" "" "$rcol"
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_gpad() {
  local vis="$1" line=""
  local rcol=$(( TUI_W + _TUI_LM_W ))
  _vis_len "$vis"
  local pad=$(( TUI_W - 4 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST} %b%*s\033[%dG${C_BORDER}│${C_RST}" "$vis" "$pad" "" "$rcol"
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_item() {
  local idx="$1" sel="$2" key_lbl="$3" text="$4" is_danger="${5:-0}"
  local kcol="$C_GREEN_B"
  [ "$is_danger" -eq 1 ] && kcol="$C_RED_B"
  [ "$is_danger" -eq 2 ] && kcol="$C_YELLOW_B"
  [ "$is_danger" -eq 3 ] && kcol="$C_ACC_B"
  local rcol=$(( TUI_W + _TUI_LM_W ))
  local max_t=$(( TUI_W - 10 - ${#key_lbl} ))
  [ "${#text}" -gt "$max_t" ] && text="${text:0:$((max_t - 3))}..."
  local pad=$(( TUI_W - 8 - ${#key_lbl} - ${#text} ))
  [ "$pad" -lt 0 ] && pad=0
  local sp=""
  printf -v sp '%*s' "$pad" ""
  _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) "$rcol" "item:${idx}"
  if [ "$idx" -eq "$sel" ]; then
    _FRAME+="${_TUI_LM}${C_BORDER}│${C_RST}${C_SEL_BG} ${C_ACC_B}▸${C_RST}${C_SEL_BG} ${kcol}${key_lbl})${C_RST}${C_SEL_BG}  ${C_WHITE}${C_BOLD}${text}${sp}${C_RST}\033[${rcol}G${C_BORDER}│${C_RST}"$'\033[K\n'
  else
    _FRAME+="${_TUI_LM}${C_BORDER}│${C_RST}   ${kcol}${key_lbl})${C_RST}  ${text}${sp}\033[${rcol}G${C_BORDER}│${C_RST}"$'\033[K\n'
  fi
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_menu_item() {
  local idx="$1" sel="$2" key_lbl="$3" title="$4" desc="${5:-}" kcol="${6:-$C_GREEN_B}"
  local rcol=$(( TUI_W + _TUI_LM_W ))
  local title_w=24
  local tcut="$title"
  [ "${#tcut}" -gt "$title_w" ] && tcut="${tcut:0:$((title_w - 3))}..."
  local tpad=$(( title_w - ${#tcut} ))
  [ "$tpad" -lt 1 ] && tpad=1
  local tsp=""
  printf -v tsp '%*s' "$tpad" ""
  local max_d=$(( TUI_W - 12 - ${#key_lbl} - title_w ))
  local dcut="$desc"
  [ "${#dcut}" -gt "$max_d" ] && dcut="${dcut:0:$((max_d - 3))}..."
  _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) "$rcol" "item:${idx}"
  if [ "$idx" -eq "$sel" ]; then
    _f_gpad "${C_SEL_BG}${C_ACC_B}▸${C_RST}${C_SEL_BG} ${kcol}${key_lbl})${C_RST}${C_SEL_BG}  ${C_WHITE}${C_BOLD}${tcut}${C_RST}${C_SEL_BG}${tsp}${C_ACC}${dcut}${C_RST}"
  else
    _f_gpad "  ${kcol}${key_lbl})${C_RST}  ${C_WHITE}${tcut}${C_RST}${tsp}${C_DIM}${dcut}${C_RST}"
  fi
}
_f_2col_box() {
  local sel="$1" l_idx="$2" l_key="$3" l_txt="$4" r_idx="$5" r_key="$6" r_txt="$7" r_color="${8:-$C_GREEN_B}" l_color="${9:-$C_GREEN_B}"
  local l_ptr=" " r_ptr=" " l_fmt="$l_txt" r_fmt="$r_txt"
  local half=$(( TUI_W / 2 ))
  _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((half + _TUI_LM_W)) "item:${l_idx}"
  _hit_add "$_FRAME_ROW" $((half + 1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "item:${r_idx}"
  if [ "$sel" -eq "$l_idx" ]; then
    l_ptr="${C_ACC_B}▸${C_RST}"
    l_fmt="${C_SEL_BG}${C_WHITE}${C_BOLD} ${l_txt} ${C_RST}"
  fi
  if [ "$sel" -eq "$r_idx" ]; then
    r_ptr="${C_ACC_B}▸${C_RST}"
    r_fmt="${C_SEL_BG}${C_WHITE}${C_BOLD} ${r_txt} ${C_RST}"
  fi
  local pad_len=$(( half - 9 - ${#l_txt} ))
  [ "$sel" -eq "$l_idx" ] && pad_len=$(( pad_len - 2 ))
  [ "$pad_len" -lt 1 ] && pad_len=1
  local spaces=""
  printf -v spaces '%*s' "$pad_len" ""
  _f_row "  ${l_ptr}${l_color}${l_key})${C_RST}  ${l_fmt}${spaces}${r_ptr}${r_color}${r_key})${C_RST}  ${r_fmt}"
}

# Keyboard + SGR Mouse Input Helper
_KEY=""
_MOUSE_COL=0
_MOUSE_ROW=0
if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then
  _ESC_TIMEOUT="0.015"
else
  _ESC_TIMEOUT="1"
fi

_read_key() {
  local k1="" k2="" k3="" k4=""
  while true; do
    k1="" k2="" k3="" k4=""
    if [ "$_WINCH" -eq 1 ]; then
      _WINCH=0
      _term_dims
      _tui_update_margin
      printf '\033[2J\033[H'
      _KEY="RESIZE"
      return 0
    fi
    if ! IFS= read -rsn1 k1 </dev/tty 2>/dev/null; then
      if [ "$_WINCH" -eq 1 ]; then
        _WINCH=0
        _term_dims
        _tui_update_margin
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
          "<")
            # SGR 1006 mouse sequence: \033[<Pb;Px;PyM (press) or ...m (release)
            local mseq="" mc="" mterm="" mcnt=0
            while [ "$mcnt" -lt 24 ]; do
              IFS= read -rsn1 -t "$_ESC_TIMEOUT" mc </dev/tty 2>/dev/null || break
              mcnt=$((mcnt + 1))
              if [ "$mc" = "M" ] || [ "$mc" = "m" ]; then
                mterm="$mc"
                break
              fi
              mseq+="$mc"
            done
            # Ignore mouse releases cleanly (loop to wait for real input)
            [ "$mterm" != "M" ] && continue
            local mb="" mx="" my=""
            IFS=';' read -r mb mx my <<< "$mseq"
            is_numeric "${mb:-}" && is_numeric "${mx:-}" && is_numeric "${my:-}" || continue
            _MOUSE_COL="$mx"
            _MOUSE_ROW="$my"
            if [ "$mb" -eq 64 ] || [ "$mb" -eq 68 ] || [ "$mb" -eq 72 ] || [ "$mb" -eq 80 ]; then
              _KEY="WHEEL_UP"; return 0
            elif [ "$mb" -eq 65 ] || [ "$mb" -eq 69 ] || [ "$mb" -eq 73 ] || [ "$mb" -eq 81 ]; then
              _KEY="WHEEL_DOWN"; return 0
            elif [ "$mb" -lt 64 ] && [ $((mb & 3)) -eq 0 ]; then
              _KEY="MOUSE_CLICK"; return 0
            elif [ "$mb" -lt 64 ] && [ $((mb & 3)) -eq 2 ]; then
              _KEY="MOUSE_RIGHT"; return 0
            fi
            continue ;;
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
    return 0
  done
}

is_numeric() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

TERM_COLS=100
TERM_LINES=30
_term_dims() {
  local r="" c="" st=""
  if [ -r /dev/tty ] && st=$({ stty size </dev/tty; } 2>/dev/null) && [ -n "$st" ]; then
    read -r r c <<< "$st"
  fi
  if ! is_numeric "${c:-}" || ! is_numeric "${r:-}"; then
    c="${COLUMNS:-}"
    r="${LINES:-}"
  fi
  if ! is_numeric "${c:-}" || ! is_numeric "${r:-}"; then
    c=$(tput cols 2>/dev/null || echo 100)
    r=$(tput lines 2>/dev/null || echo 30)
  fi
  is_numeric "$c" && [ "$c" -gt 0 ] || c=100
  is_numeric "$r" && [ "$r" -gt 0 ] || r=30
  TERM_COLS="$c"
  TERM_LINES="$r"
}

_url_encode() {
  local s="${1:-}"
  if command -v python3 &>/dev/null; then
    python3 -c 'import urllib.parse, sys; sys.stdout.write(urllib.parse.quote_plus(sys.argv[1]))' "$s" 2>/dev/null && return 0
  fi
  printf '%s' "$s" | sed -e 's/%/%25/g' -e 's/ /+/g' -e 's/&/%26/g' -e 's/?/%3F/g' -e 's/=/%3D/g' -e 's/#/%23/g' -e 's/+/%2B/g'
}

# Fast ranked fuzzy filter reading lines (or TSV lines where keycol is matched) on stdin
_fuzzy_rank() {
  local query="${1:-}" limit="${2:-0}" keycol="${3:-1}"
  if [ -z "$query" ]; then
    if [ "$limit" -gt 0 ] 2>/dev/null; then
      head -n "$limit"
    else
      cat
    fi
    return 0
  fi
  if command -v python3 &>/dev/null; then
    python3 -c '
import sys
q = sys.argv[1].strip().lower()
lim = int(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2].isdigit() else 0
kcol = max(1, int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 1) - 1
q_terms = [t for t in q.split() if t]
scored = []
for idx, raw in enumerate(sys.stdin):
    line = raw.rstrip("\r\n")
    if not line:
        continue
    parts = line.split("\t")
    cand = (parts[kcol] if kcol < len(parts) else line).lower()
    if q in cand:
        pos = cand.find(q)
        score = 1000 - pos * 2 - abs(len(cand) - len(q))
        if pos == 0:
            score += 300
    elif len(q_terms) > 1 and all(t in cand for t in q_terms):
        score = 700 - sum(cand.find(t) for t in q_terms) - len(cand)
    else:
        qi = 0
        streak = 0
        score = 0
        prev_m = -2
        for ci, ch in enumerate(cand):
            if qi < len(q) and ch == q[qi]:
                score += 12
                if ci == prev_m + 1:
                    streak += 1
                    score += streak * 10
                else:
                    streak = 0
                if ci == 0 or cand[ci - 1] in " _-/:.":
                    score += 18
                prev_m = ci
                qi += 1
        if qi < len(q):
            continue
        score -= len(cand)
    scored.append((score, -idx, line))
scored.sort(reverse=True)
if lim > 0:
    scored = scored[:lim]
for _, _, line in scored:
    sys.stdout.write(line + "\n")
' "$query" "$limit" "$keycol"
    return 0
  fi
  awk -v q="$(printf '%s' "$query" | tr '[:upper:]' '[:lower:]')" -v lim="$limit" '
    BEGIN { nq = length(q) }
    {
      lc = tolower($0)
      if (index(lc, q) > 0) {
        out[++cnt] = $0
      } else {
        qi = 1
        for (i = 1; i <= length(lc) && qi <= nq; i++) {
          if (substr(lc, i, 1) == substr(q, qi, 1)) qi++
        }
        if (qi > nq) out[++cnt] = $0
      }
    }
    END {
      m = (lim > 0 && cnt > lim) ? lim : cnt
      for (i = 1; i <= m; i++) print out[i]
    }'
}

IMAGE_TYPES=(chafa chafaRaw kitty kitty-direct kitty-icat iterm sixel)
is_image_type() {
  local t="$1" i=""
  for i in "${IMAGE_TYPES[@]}"; do
    [ "$i" = "$t" ] && return 0
  done
  return 1
}

# Case-insensitive extension checks
is_image_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" =~ ^(png|jpg|jpeg|jpe|jfif|gif|apng|webp|bmp|dib|tiff|tif|svg|svgz|ico|avif|heic|heif|jxl|tga|ppm|pgm|pbm|pam|qoi|psd|dds|pcx|xbm|xpm)$ ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_video_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" =~ ^(mp4|webm|mkv|mov|avi|m4v|flv|wmv|ogv|ogg|ts|mts|m2ts|3gp|mpg|mpeg|vob|gifv)$ ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_media_ext() {
  is_image_ext "$1" || is_video_ext "$1"
}

is_gif_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" =~ ^(gif|apng)$ ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_webp_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" == "webp" ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_png_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" == "png" ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_exotic_image_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" =~ ^(avif|heic|heif|jxl|tga|ppm|pgm|pbm|pam|qoi|psd|dds|pcx|xbm|xpm|ico|svg|svgz)$ ]] && rc=0
  shopt -u nocasematch
  return "$rc"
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

# Color resolution
resolve_color() {
  local key; key=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  local v; v=$(color_hex "$key" 2>/dev/null || true)
  v="${v:-$1}"
  [[ "$v" =~ ^[0-9A-Fa-f]{6}$ ]] && v="#$v"
  echo "$v"
}

# What fastfetch itself accepts: hex, its 16 color names (with prefixes such as
# bold_ or light_), or raw ANSI codes such as 38;5;208.
_valid_color() {
  local c="" p=""
  c=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  [[ "$c" =~ ^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$ ]] && return 0
  [[ "$c" =~ ^[0-9]+(\;[0-9]+)*$ ]] && return 0
  for p in reset_ bright_ bold_ dim_ italic_ underline_ blink_ inverse_ hidden_ strike_ light_; do
    c="${c#"$p"}"
  done
  case "$c" in
    black|red|green|yellow|blue|magenta|cyan|white|default) return 0 ;;
  esac
  return 1
}

_check_color() {
  _valid_color "$1" && return 0
  err "Unknown color '$1' (try 'ff color search ${1:0:4}', or a hex code like #ff8800)"
  return 1
}

# Logo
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
# (so any .txt, .png, .webp, .gif, .mp4, etc. in ~/.config/fastfetch/logos/ works)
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

_known_builtin_logo() {
  local list=""
  list=$(fastfetch --list-logos 2>/dev/null | grep -o '"[^"]*"' | tr -d '"')
  [ -z "$list" ] && return 0
  grep -qixF -- "$1" <<< "$list"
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
  elif [[ "$name" =~ ^https?://(www\.|m\.)?(youtube\.com|youtu\.be)/ ]] || [[ "$name" =~ ^(www\.|m\.)?(youtube\.com|youtu\.be)/ ]]; then
    set_youtube_logo "$name"
    return $?
  elif resolved=$(_resolve_logo_file "$name" 1); then
    local logo_path=""
    logo_path=$(copy_logo_into_dir "$resolved") || return 1
    set_logo_type_by_ext "$logo_path" "$name" "$preferred"
  else
    # A path or media filename that did not resolve is a typo, not a built-in logo.
    if is_media_ext "$name" || [[ "$name" == */* ]] || [[ "$name" == *.txt ]]; then
      err "File not found: $name"
      return 1
    fi
    # fastfetch quietly draws the distro logo when it doesn't know the name.
    if ! _known_builtin_logo "$name"; then
      err "No logo called '$name' (see 'ff list-logos' or 'ff gallery')"
      return 1
    fi
    jq_apply --arg s "$name" '.logo.type = "builtin" | .logo.source = $s | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Logo set to built-in: $name"
  fi
  # An explicit logo choice always wins over an active animation.
  [ "${FF_DRY_RUN:-0}" -eq 1 ] || rm -f "$ACTIVE_ANIM_FILE" 2>/dev/null || true
  set_logo_fit
}

remove_custom_logo() {
  local raw="${1:-}" target="" base=""
  [ -z "$raw" ] && { echo "Usage: ff logo remove <name>"; return 1; }
  if [ -f "$LOGOS_DIR/$raw" ]; then
    target="$LOGOS_DIR/$raw"
  elif target=$(_resolve_logo_file "$raw" 1) && [[ "$target" == "$LOGOS_DIR"/* ]]; then
    :
  else
    echo "Custom logo '$raw' not found in $LOGOS_DIR"
    return 1
  fi
  base=$(basename "$target")
  rm -f "$target" || { echo "Failed to remove $target"; return 1; }
  if [ -f "${YT_INDEX_FILE:-}" ]; then
    local tmp_idx="$CONFIG_DIR/.yt_index.rm.$$"
    awk -F'\t' -v f="$base" '$2 != f' "$YT_INDEX_FILE" > "$tmp_idx" 2>/dev/null && mv -f "$tmp_idx" "$YT_INDEX_FILE" || rm -f "$tmp_idx"
  fi
  local cur_src=""
  cur_src=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
  if [ "$cur_src" = "$target" ] || [ "${cur_src##*/}" = "$base" ]; then
    jq_apply '.logo.type = "auto" | .logo.source = "" | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Removed custom logo: $base (active logo reset to auto)"
  else
    echo "Removed custom logo: $base"
  fi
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
      echo "Usage: ff logo position <left|top|right>"
      return 1 ;;
  esac
}

set_logo_preset() {
  local p="${1:-}"
  case "$p" in
    compact)
      jq_apply '.logo.position = "left" | .logo.padding = {top: 0, right: 2, left: 1}'
      ok "Applied logo layout preset: compact (left, tight padding)" ;;
    balanced)
      jq_apply '.logo.position = "left" | .logo.padding = {top: 1, right: 4, left: 2}'
      ok "Applied logo layout preset: balanced (left, airy padding)" ;;
    cinematic)
      jq_apply '.logo.position = "left" | .logo.padding = {top: 2, right: 6, left: 3}'
      ok "Applied logo layout preset: cinematic (left, wide margins)" ;;
    banner)
      jq_apply '.logo.position = "top" | .logo.padding = {top: 1, right: 0, left: 2}'
      ok "Applied logo layout preset: banner (top-aligned, ideal for narrow panes)" ;;
    *)
      echo "Usage: ff logo preset <compact|balanced|cinematic|banner>"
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
  local mod_cnt=""
  mod_cnt=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 1)
  if [ "${mod_cnt:-0}" -eq 0 ]; then
    w=0
  else
    w=$(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe 2>/dev/null \
      | awk '{ gsub(/\033\[[0-9;]*[a-zA-Z]/, ""); if (length($0) > max) max = length($0) } END { print max+0 }')
    if [ -z "$w" ] || [ "$w" -lt 10 ]; then
      w=$(( cols > 80 ? cols * 45 / 100 : cols * 5 / 10 ))
    fi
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
  _term_dims
  lines="$TERM_LINES"
  cols="$TERM_COLS"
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

  if [ "${info_width:-0}" -eq 0 ]; then
    # Logo-Only / Player mode (0 info modules): allow larger theater box
    cw=$(( cols - 4 ))
    [ "$cw" -lt 16 ] && cw=16; [ "$cw" -gt 78 ] && cw=78
    ch=$(( lines - 4 ))
    [ "$ch" -lt 8 ] && ch=8;   [ "$ch" -gt 38 ] && ch=38
    if [ "$t" = "chafa" ] || [ "$t" = "chafaRaw" ]; then
      cw=$(( cw * 88 / 100 ))
      ch=$(( ch * 88 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 64 ] && cw=64
      [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 30 ] && ch=30
    fi
  else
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
  _term_dims
  lines="$TERM_LINES"
  cols="$TERM_COLS"
  if [ -z "$t" ]; then
    IFS=$'\x1f' read -r t src pos < <(jq_read -r '[.logo.type // "auto", .logo.source // "", .logo.position // "left"] | map(tostring) | join("\u001f")' "$CONFIG_FILE")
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
    _term_dims
    if [ "$axis" = "both" ]; then
      echo "  Fit: ${t} ${val}x${val2} (aspect ratio kept) @ ${TERM_COLS}x${TERM_LINES} term"
    else
      echo "  Fit: ${t} ${axis}=${val} (aspect ratio kept) @ ${TERM_COLS}x${TERM_LINES} term"
    fi
  else
    echo "  Text logos auto-resize (keeping aspect ratio) only if the terminal is too small."
  fi
}

# Launcher for plain `ff`. Avoids jq because this runs every time.
FF_VIDEO_LOOP=1
FF_AUDIO_VOL=100

auto_fit_and_run() {
  local t="" src="" pos="" eff_t="" dims="" axis="" val="" val2="" scaled="" play_src="" resolved=""
  local force_static=0 force_chafa=0 play_audio=0 req_fps=0 has_logo_override=0 skip_next=""
  local run_fx="" run_game="" run_interact=0
  local clean_display="${FF_CLEAN_DISPLAY:-0}"
  local -a pass_args=()
  local arg=""
  for arg in "$@"; do
    if [ "$skip_next" = "fps" ]; then
      is_numeric "$arg" && req_fps="$arg"
      skip_next=""
      continue
    elif [ "$skip_next" = "vol" ]; then
      if is_numeric "$arg"; then
        FF_AUDIO_VOL="$arg"
        [ "$FF_AUDIO_VOL" -gt 100 ] && FF_AUDIO_VOL=100
      fi
      skip_next=""
      continue
    elif [ "$skip_next" = "speed" ]; then
      FF_VIDEO_SPEED="$arg"
      skip_next=""
      continue
    elif [ "$skip_next" = "start" ]; then
      FF_VIDEO_START=$(_parse_time_sec "$arg")
      skip_next=""
      continue
    elif [ "$skip_next" = "duration" ]; then
      FF_VIDEO_DURATION=$(_parse_time_sec "$arg")
      skip_next=""
      continue
    elif [ "$skip_next" = "fx" ]; then
      run_fx="$arg"
      skip_next=""
      continue
    elif [ "$skip_next" = "game" ]; then
      run_game="$arg"
      skip_next=""
      continue
    fi
    case "$arg" in
      --static|--no-fx|--fx-off) force_static=1 ;;
      --fx-toggle|--toggle-fx) run_ff_fx toggle; return $? ;;
      --sync-theme) sync_theme auto; return $? ;;
      --sync-theme=*) sync_theme "${arg#--sync-theme=}"; return $? ;;
      --chafa)  force_chafa=1 ;;
      --audio)  play_audio=1 ;;
      --once|--no-loop) FF_VIDEO_LOOP=0 ;;
      --loop)   FF_VIDEO_LOOP=1 ;;
      --clean|--no-controls) clean_display=1 ;;
      --fps)    skip_next="fps" ;;
      --fps=*)  is_numeric "${arg#--fps=}" && req_fps="${arg#--fps=}" ;;
      --speed)  skip_next="speed" ;;
      --speed=*) FF_VIDEO_SPEED="${arg#--speed=}" ;;
      --start)  skip_next="start" ;;
      --start=*) FF_VIDEO_START=$(_parse_time_sec "${arg#--start=}") ;;
      --duration) skip_next="duration" ;;
      --duration=*) FF_VIDEO_DURATION=$(_parse_time_sec "${arg#--duration=}") ;;
      --volume|--vol) skip_next="vol" ;;
      --volume=*|--vol=*)
        local _v="${arg#*=}"
        if is_numeric "$_v"; then
          FF_AUDIO_VOL="$_v"
          [ "$FF_AUDIO_VOL" -gt 100 ] && FF_AUDIO_VOL=100
        fi ;;
      --fx|--effect) skip_next="fx" ;;
      --fx=*|--effect=*) run_fx="${arg#*=}" ;;
      --3d|--spin) run_fx="3d" ;;
      --hand|--grab) run_fx="hand" ;;
      --chomp|--pacman) run_fx="chomp" ;;
      --laser|--beam) run_fx="laser" ;;
      --gravity|--physics) run_fx="gravity" ;;
      --vortex|--blackhole) run_fx="vortex" ;;
      --fireworks) run_fx="fireworks" ;;
      --pulse|--sysmon|--monitor) run_fx="pulse" ;;
      --matrix) run_fx="matrix" ;;
      --rainbow) run_fx="rainbow" ;;
      --glitch) run_fx="glitch" ;;
      --fire) run_fx="fire" ;;
      --wave) run_fx="wave" ;;
      --canvas) run_fx="canvas" ;;
      --game|--play) skip_next="game" ;;
      --game=*|--play=*) run_game="${arg#*=}" ;;
      --doom|--raycaster) run_game="doom" ;;
      --snake) run_game="snake" ;;
      --breakout) run_game="breakout" ;;
      --tetris) run_game="tetris" ;;
      --invaders) run_game="invaders" ;;
      --pong) run_game="pong" ;;
      --2048) run_game="2048" ;;
      --flappy) run_game="flappy" ;;
      --life) run_game="life" ;;
      --interact|--sandbox) run_interact=1 ;;
      --logo|--logo-type|--logo-type=*|--logo=*|-l)
        has_logo_override=1
        pass_args+=("$arg") ;;
      *) pass_args+=("$arg") ;;
    esac
  done
  if [ "$req_fps" -gt 120 ]; then req_fps=120; fi

  if [ -t 1 ] && [ -t 0 ]; then
    if [ "$run_interact" -eq 1 ]; then
      FF_CLEAN_DISPLAY="$clean_display" run_ff_interact
      return $?
    elif [ -n "$run_game" ]; then
      run_ff_game "$run_game"
      return $?
    elif [ -n "$run_fx" ]; then
      FF_CLEAN_DISPLAY="$clean_display" run_ff_fx "$run_fx"
      return $?
    elif [ "$force_static" -eq 0 ] && [ -s "$ACTIVE_FX_FILE" ]; then
      local saved_fx=""
      IFS= read -r saved_fx < "$ACTIVE_FX_FILE" 2>/dev/null || saved_fx=""
      if [ -n "$saved_fx" ] && [ "$saved_fx" != "off" ] && [ "$saved_fx" != "none" ]; then
        FF_FROM_ACTIVE_FX=1 FF_CLEAN_DISPLAY=1 run_ff_fx "$saved_fx"
        return $?
      fi
    fi
  fi

  if [ -n "${FF_CFG_LOADED:-}" ]; then
    t="$FF_CFG_TYPE"; src="$FF_CFG_SRC"; pos="$FF_CFG_POS"
  else
    _read_logo_cfg_fast
    t="$FF_CFG_TYPE"; src="$FF_CFG_SRC"; pos="$FF_CFG_POS"
  fi
  eff_t="${FF_RUNTIME_LOGO_TYPE:-$t}"
  [ "$force_chafa" -eq 1 ] && is_image_type "$eff_t" && eff_t="chafa"
  if [ -n "$src" ] && resolved=$(_resolve_logo_file "$src" 1); then
    src="$resolved"
  fi

  local -a extra=()
  if [ -t 1 ] && [ "$has_logo_override" -eq 0 ]; then
    # Responsive Auto-Layout: adapt logo placement automatically on narrow panes without editing config.jsonc
    if [ -f "$CONFIG_DIR/.responsive_mode" ]; then
      local _rcols="${COLUMNS:-}"
      is_numeric "$_rcols" || _rcols=$(tput cols 2>/dev/null || echo 100)
      if is_numeric "$_rcols"; then
        if [ "$_rcols" -lt 46 ]; then
          extra+=(--logo none)
          has_logo_override=1
        elif [ "$_rcols" -lt 68 ] && [ "$pos" != "top" ]; then
          extra+=(--logo-position top)
          pos="top"
        fi
      fi
    fi
  fi
  if [ -t 1 ] && [ "$has_logo_override" -eq 0 ]; then
    if is_image_type "$eff_t" && [ -n "$src" ] && [ -f "$src" ]; then
      # Stream videos of ANY length live at up to 60fps right in the logo area
      # (true 24-bit RGB24 Kitty protocol or compact chafa, optional synced --audio).
      if [ "$force_static" -eq 0 ] && [ -t 0 ] && is_video_ext "$src"; then
        local v_mode="chafa"
        case "$eff_t" in
          kitty|kitty-direct|kitty-icat) v_mode="kitty" ;;
        esac
        if _stream_video_in_logo_area "$src" "$v_mode" "$play_audio" "$req_fps" "${pass_args[@]}"; then
          return 0
        fi
      fi
      # Animated GIF, animated WebP, or APNG in non-Kitty terminals:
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
    exec fastfetch --logo-type file --logo "$scaled" "${extra[@]}" "${pass_args[@]}"
  fi
  if [ "${#extra[@]}" -gt 0 ]; then
    exec fastfetch "${extra[@]}" "${pass_args[@]}"
  fi
  exec fastfetch "${pass_args[@]}"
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

# Display settings
manage_display() {
  local sub="${1:-}" val="${2:-}" val2="${3:-}"
  case "$sub" in
    ""|show|status)
      local _resp="off"
      [ -f "$CONFIG_DIR/.responsive_mode" ] && _resp="on (<68 top, <46 hide logo)"
      echo "Display settings:"
      jq_read -r '.display // {} | "  separator: \(.separator // ": ")\n  key color: \(.color.keys // "default")\n  title color: \(.color.title // "default")\n  key width: \(.key.width // "auto")\n  key icons: \(.key.type // "string")\n  percent bars: \(if (.percent.type // 0) == 2 or (.percent.type // 0) == 3 then "on (width " + ((.bar.width // 10) | tostring) + ")" else "off" end)\n  compact: \(.disableLinewrap // false)"' "$CONFIG_FILE"
      echo "  responsive: $_resp" ;;
    responsive|auto-layout)
      case "${val,,}" in
        on|enable|true|1)
          mkdir -p "$CONFIG_DIR"
          printf '1\n' > "$CONFIG_DIR/.responsive_mode"
          ok "Responsive auto-layout ON (narrow panes <68 cols move logo to top, <46 hide logo)" ;;
        off|disable|false|0)
          rm -f "$CONFIG_DIR/.responsive_mode" 2>/dev/null || true
          ok "Responsive auto-layout OFF" ;;
        toggle)
          if [ -f "$CONFIG_DIR/.responsive_mode" ]; then
            rm -f "$CONFIG_DIR/.responsive_mode" 2>/dev/null || true
            ok "Responsive auto-layout OFF"
          else
            mkdir -p "$CONFIG_DIR"
            printf '1\n' > "$CONFIG_DIR/.responsive_mode"
            ok "Responsive auto-layout ON"
          fi ;;
        ""|status)
          if [ -f "$CONFIG_DIR/.responsive_mode" ]; then
            echo "Responsive auto-layout: ON (<68 cols -> top logo, <46 cols -> hide logo)"
          else
            echo "Responsive auto-layout: OFF"
          fi ;;
        *)
          echo "Usage: ff display responsive <on|off|toggle|status>"
          return 1 ;;
      esac ;;
    separator|sep)
      [ -z "$val" ] && { echo "Usage: ff display separator <str|reset>"; return 1; }
      if [ "$val" = "reset" ] || [ "$val" = "auto" ]; then
        jq_apply 'del(.display.separator)'
        echo "Display separator reset to default"
      else
        jq_apply --arg s "$val" '.display = ((.display // {}) + {separator: $s})'
        echo "Display separator set to: '$val'"
      fi ;;
    color|keycolor)
      [ -z "$val" ] && { echo "Usage: ff display color <color|reset> [title-color]"; return 1; }
      if [ "$val" = "reset" ] || [ "$val" = "auto" ]; then
        jq_apply 'del(.display.color)'
        echo "Display colors reset to default"
      else
        local hex="" thex=""
        hex=$(resolve_color "$val")
        thex="$hex"
        [ -n "$val2" ] && thex=$(resolve_color "$val2")
        _check_color "$hex" && _check_color "$thex" || return 1
        jq_apply --arg c "$hex" --arg t "$thex" '.display = ((.display // {}) + {color: ((.display.color // {}) + {keys: $c, title: $t})})'
        echo "Display colors set: keys=$hex title=$thex"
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
          echo "Usage: ff display compact <on|off>" ;;
      esac ;;
    bars|bar)
      case "$val" in
        on|blocks|block)
          jq_apply '.display = ((.display // {}) + {percent: {type: 3}, bar: {char: {elapsed: "█", total: "░"}, width: 10}})'
          ok "Progress bars enabled (blocks: █░, width 10)" ;;
        line|slim)
          jq_apply '.display = ((.display // {}) + {percent: {type: 3}, bar: {char: {elapsed: "━", total: "─"}, width: 12}})'
          ok "Progress bars enabled (slim line: ━─, width 12)" ;;
        pill|segment)
          jq_apply '.display = ((.display // {}) + {percent: {type: 3}, bar: {char: {elapsed: "▰", total: "▱"}, width: 10}})'
          ok "Progress bars enabled (segments: ▰▱, width 10)" ;;
        dots|dot)
          jq_apply '.display = ((.display // {}) + {percent: {type: 3}, bar: {char: {elapsed: "●", total: "○"}, width: 10}})'
          ok "Progress bars enabled (dots: ●○, width 10)" ;;
        width)
          is_numeric "$val2" && [ "$val2" -ge 4 ] && [ "$val2" -le 30 ] || { echo "Usage: ff display bars width <4-30>"; return 1; }
          jq_apply --argjson w "$val2" '.display = ((.display // {}) + {percent: {type: 3}, bar: ((.display.bar // {}) + {width: $w})})'
          ok "Progress bar width set to $val2" ;;
        off|none|reset)
          jq_apply 'del(.display.percent, .display.bar)'
          ok "Progress bars disabled" ;;
        *)
          echo "Usage: ff display bars <on|blocks|line|pill|dots|width N|off>" ;;
      esac ;;
    keywidth|kw)
      if [ "$val" = "auto" ] || [ "$val" = "reset" ]; then
        jq_apply 'del(.display.key.width)'
        ok "Key column width reset to auto"
      elif is_numeric "$val" && [ "$val" -ge 4 ] && [ "$val" -le 40 ]; then
        jq_apply --argjson w "$val" '.display = ((.display // {}) + {key: ((.display.key // {}) + {width: $w})})'
        ok "Key column width aligned to $val cols"
      else
        echo "Usage: ff display keywidth <4-40|auto>"
        return 1
      fi ;;
    icons|icon)
      case "$val" in
        nerd|both)
          jq_apply '.display = ((.display // {}) + {key: ((.display.key // {}) + {type: "both"})})'
          ok "Module key style: Nerd Font icon + label" ;;
        icon-only|only)
          jq_apply '.display = ((.display // {}) + {key: ((.display.key // {}) + {type: "icon"})})'
          ok "Module key style: icon only" ;;
        ascii|string|text)
          jq_apply '.display = ((.display // {}) + {key: ((.display.key // {}) + {type: "string"})})'
          ok "Module key style: clean text labels" ;;
        none|off)
          jq_apply '.display = ((.display // {}) + {key: ((.display.key // {}) + {type: "none"})})'
          ok "Module key labels hidden" ;;
        *)
          echo "Usage: ff display icons <nerd|icon-only|ascii|none>"
          return 1 ;;
      esac ;;
    frame)
      case "$val" in
        rounded)
          jq_apply '.display = ((.display // {}) + {separator: " │ ", key: ((.display.key // {}) + {width: 14})})'
          set_module_text separator "─" >/dev/null 2>&1 || true
          ok "Applied display frame style: rounded" ;;
        sharp)
          jq_apply '.display = ((.display // {}) + {separator: " ┃ ", key: ((.display.key // {}) + {width: 14})})'
          set_module_text separator "━" >/dev/null 2>&1 || true
          ok "Applied display frame style: sharp" ;;
        double)
          jq_apply '.display = ((.display // {}) + {separator: " ║ ", key: ((.display.key // {}) + {width: 14})})'
          set_module_text separator "═" >/dev/null 2>&1 || true
          ok "Applied display frame style: double" ;;
        minimal)
          jq_apply '.display = ((.display // {}) + {separator: "  ", key: ((.display.key // {}) + {width: 12})})'
          set_module_text separator "·" >/dev/null 2>&1 || true
          ok "Applied display frame style: minimal" ;;
        none|reset)
          jq_apply 'del(.display.separator, .display.key.width)'
          set_module_text separator "auto" >/dev/null 2>&1 || true
          ok "Reset display frame style to default" ;;
        *)
          echo "Usage: ff display frame <rounded|sharp|double|minimal|none>"
          return 1 ;;
      esac ;;
    reset)
      jq_apply 'del(.display)'
      rm -f "$CONFIG_DIR/.responsive_mode" 2>/dev/null || true
      echo "All display settings reset to default" ;;
    *)
      echo "Usage: ff display <show|separator|color|compact|bars|keywidth|icons|frame|responsive|reset> [value]" ;;
  esac
}

# Image & Animated GIF rendering (Kitty / Chafa)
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
  [ -z "$raw" ] && { echo "Usage: ff gif <file|play [--audio] [file]>"; return 1; }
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
  _term_dims
  cols="$TERM_COLS"
  lines="$TERM_LINES"

  # Capture colored Fastfetch system info lines (without logo)
  local mod_cnt=""
  mod_cnt=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 1)
  local -a info_lines=()
  local line=""
  if [ "${mod_cnt:-0}" -gt 0 ]; then
    while IFS= read -r line; do
      info_lines+=("$line")
    done < <(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe false "$@" 2>/dev/null)
  fi
  local n_info=${#info_lines[@]}

  # Measure actual visible width of info lines (0 when all info modules are removed)
  if [ "$n_info" -eq 0 ]; then
    info_w=0
  else
    info_w=$(printf '%s\n' "${info_lines[@]}" \
      | awk '{ gsub(/\033\[[0-9;?]*[a-zA-Z]/, ""); if (length($0) > m) m = length($0) } END { print m+0 }')
    [ "${info_w:-0}" -lt 20 ] && info_w=40
  fi

  local pos="" pad_top="0" pad_left="0" pad_right="4" cfg_w="" cfg_h=""
  IFS=$'\x1f' read -r pos pad_top pad_left pad_right cfg_w cfg_h < <(
    jq_read -r '[.logo.position // "left", (.logo.padding.top // 0 | tostring), (.logo.padding.left // 0 | tostring), (.logo.padding.right // 4 | tostring), (.logo.width // "" | tostring), (.logo.height // "" | tostring)] | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf 'left\x1f0\x1f0\x1f4\x1f\x1f'
  )
  [ -z "$pos" ] && pos="left"
  is_numeric "$pad_top" || pad_top=0
  is_numeric "$pad_left" || pad_left=0
  is_numeric "$pad_right" || pad_right=4

  # Keep chafa animated box slightly compact (~82%) next to info, or wider in logo-only mode
  if [ "$n_info" -eq 0 ]; then
    cw=$(( (cols - pad_left - 2) * 88 / 100 ))
    [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 64 ] && cw=64
    ch=$(( (lines - pad_top - 3) * 88 / 100 ))
    [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 28 ] && ch=28
  elif [ "$pos" = "top" ]; then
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

_parse_time_sec() {
  local raw="${1:-}"
  [ -z "$raw" ] && { echo ""; return 0; }
  awk -v s="$raw" 'BEGIN {
    n = split(s, a, ":")
    if (n == 3) val = a[1]*3600 + a[2]*60 + a[3]
    else if (n == 2) val = a[1]*60 + a[2]
    else val = a[1] + 0
    if (val < 0) val = 0
    if (val == int(val)) printf "%d", val
    else printf "%.2f", val
  }' 2>/dev/null || echo ""
}

_start_video_audio() {
  local src="$1" sdir="$2" player="" vol="${FF_AUDIO_VOL:-100}" lmode="${FF_VIDEO_LOOP:-1}" spd="${FF_VIDEO_SPEED:-1}"
  local st_s="" dur_s=""
  st_s=$(_parse_time_sec "${FF_VIDEO_START:-}")
  dur_s=$(_parse_time_sec "${FF_VIDEO_DURATION:-}")
  case "$spd" in 0.5|0.75|1|1.0|1.25|1.5|2|2.0) ;; *) spd="1" ;; esac
  FF_AUDIO_PIDS=()
  _video_has_audio "$src" || return 1
  player=$(_detect_audio_player 2>/dev/null || true)
  [ -z "$player" ] && return 2
  case "$player" in
    ffplay)
      local ff_loop=0
      [ "$lmode" -eq 0 ] && ff_loop=1
      local -a fargs=(-nodisp -vn -loglevel quiet -volume "$vol" -loop "$ff_loop")
      [ -n "$st_s" ] && fargs+=(-ss "$st_s")
      [ -n "$dur_s" ] && fargs+=(-t "$dur_s")
      [ "$spd" != "1" ] && [ "$spd" != "1.0" ] && fargs+=(-af "atempo=${spd}")
      ffplay "${fargs[@]}" "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    mpv)
      local mpv_loop="--loop-file=inf"
      [ "$lmode" -eq 0 ] && mpv_loop="--loop-file=no"
      local -a margs=(--no-video "$mpv_loop" "--volume=$vol" "--speed=$spd" --really-quiet --no-terminal)
      [ -n "$st_s" ] && margs+=("--start=$st_s")
      [ -n "$dur_s" ] && margs+=("--length=$dur_s")
      mpv "${margs[@]}" "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    cvlc)
      local -a vargs=(--no-video "--rate=$spd" --quiet)
      [ "$lmode" -eq 1 ] && vargs+=(--loop) || vargs+=(--play-and-exit)
      [ -n "$st_s" ] && vargs+=("--start-time=$st_s")
      [ -n "$dur_s" ] && vargs+=("--run-time=$dur_s")
      cvlc "${vargs[@]}" "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    paplay|pw-play|aplay)
      local fifo="$sdir/audio.pcm"
      rm -f "$fifo" 2>/dev/null || true
      mkfifo "$fifo" 2>/dev/null || return 2
      local sloop="-1" af_flt="volume=${vol}/100"
      [ "$lmode" -eq 0 ] && sloop="0"
      [ "$spd" != "1" ] && [ "$spd" != "1.0" ] && af_flt="atempo=${spd},${af_flt}"
      local -a ffa=(-v error -nostdin -stream_loop "$sloop")
      [ -n "$st_s" ] && ffa+=(-ss "$st_s")
      [ -n "$dur_s" ] && ffa+=(-t "$dur_s")
      ffmpeg "${ffa[@]}" -i "$src" -vn -af "$af_flt" -f s16le -acodec pcm_s16le -ar 44100 -ac 2 - >"$fifo" 2>/dev/null &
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
          [ "$lmode" -eq 0 ] && break
        done
      ) &
      FF_AUDIO_PIDS+=($!) ;;
  esac
  return 0
}

_stop_video_audio() {
  local pid=""
  for pid in ${FF_AUDIO_PIDS[@]+"${FF_AUDIO_PIDS[@]}"}; do
    [ -n "$pid" ] && kill -CONT "$pid" 2>/dev/null || true
    [ -n "$pid" ] && kill -TERM "$pid" 2>/dev/null || true
  done
  for pid in ${FF_AUDIO_PIDS[@]+"${FF_AUDIO_PIDS[@]}"}; do
    [ -n "$pid" ] && wait "$pid" 2>/dev/null || true
  done
  FF_AUDIO_PIDS=()
}

# Detect native source video FPS (capped at 60)
_video_fps() {
  local src="$1" rate=""
  if command -v ffprobe &>/dev/null; then
    rate=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of default=nw=1:nk=1 "$src" 2>/dev/null | head -n 1 || true)
    if [ -n "$rate" ]; then
      local val=""
      val=$(awk -v r="$rate" 'BEGIN {
        n = split(r, a, "/")
        fps = (n == 2 && a[2]+0 > 0) ? (a[1]+0)/(a[2]+0) : (a[1]+0)
        if (fps < 1 || fps > 240) exit
        if (fps > 60) fps = 60
        printf "%d", int(fps + 0.5)
      }' 2>/dev/null || true)
      if is_numeric "${val:-}" && [ "$val" -ge 1 ]; then
        echo "$val"
        return 0
      fi
    fi
  fi
  echo 60
}

# Streams video frames over the Kitty graphics protocol, double-buffered in /dev/shm.
# Works in Kitty, Ghostty, WezTerm, Konsole, and Warp without calling kitten.
_stream_video_kitty_60fps() {
  local src="$1" bw="$2" bh="$3" logo_row="$4" logo_col="$5" fps="$6" play_audio="$7" stream_dir="$8" hint_row="${9:-0}"
  command -v python3 &>/dev/null || return 1
  local px="" pw=16 ph=9 out_w=384 out_h=216
  px=$(_image_pixel_dims "$src" 2>/dev/null || true)
  if [ -n "$px" ]; then
    read -r pw ph <<< "$px"
  fi
  if is_numeric "${pw:-}" && is_numeric "${ph:-}" && [ "$pw" -gt 0 ] && [ "$ph" -gt 0 ]; then
    local max_w=420 max_h=300
    if [ "${bw:-0}" -gt 54 ] || [ "${bh:-0}" -gt 26 ]; then
      max_w=560; max_h=360
    fi
    if [ $(( max_w * ph )) -le $(( max_h * pw )) ]; then
      out_w="$max_w"
      out_h=$(( max_w * ph / pw ))
    else
      out_h="$max_h"
      out_w=$(( max_h * pw / ph ))
    fi
    out_w=$(( (out_w / 2) * 2 ))
    out_h=$(( (out_h / 2) * 2 ))
    [ "$out_w" -lt 16 ] && out_w=16
    [ "$out_h" -lt 16 ] && out_h=16
  fi

  local aplayer=""
  if [ "$play_audio" -eq 1 ] && _video_has_audio "$src"; then
    aplayer=$(_detect_audio_player 2>/dev/null || true)
  fi
  local shm_base="$stream_dir"
  [ -d /dev/shm ] && [ -w /dev/shm ] && shm_base="/dev/shm"

  local st_s="" dur_s=""
  st_s=$(_parse_time_sec "${FF_VIDEO_START:-}")
  dur_s=$(_parse_time_sec "${FF_VIDEO_DURATION:-}")
  python3 - "$src" "$out_w" "$out_h" "$bw" "$bh" "$logo_row" "$logo_col" "$fps" "$aplayer" "$shm_base" "${FF_VIDEO_LOOP:-1}" "${FF_AUDIO_VOL:-100}" "$LOGOS_DIR" "${FF_VIDEO_SPEED:-1}" "$hint_row" "$st_s" "$dur_s" << 'PYSTREAM'
import base64, os, re, select, signal, struct, subprocess, sys, tempfile, termios, time, zlib

src = sys.argv[1]
out_w, out_h = int(sys.argv[2]), int(sys.argv[3])
bw, bh = int(sys.argv[4]), int(sys.argv[5])
logo_row, logo_col = int(sys.argv[6]), int(sys.argv[7])
fps = max(1, min(120, int(sys.argv[8])))
aplayer = sys.argv[9]
shm_base = sys.argv[10]
loop_mode = int(sys.argv[11]) if len(sys.argv) > 11 else 1
vol = max(0, min(100, int(sys.argv[12]))) if len(sys.argv) > 12 else 100
logos_dir = sys.argv[13] if len(sys.argv) > 13 else ""
speed_opts = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
try:
    req_spd = float(sys.argv[14]) if len(sys.argv) > 14 else 1.0
except Exception:
    req_spd = 1.0
spd_idx = min(range(len(speed_opts)), key=lambda i: abs(speed_opts[i] - req_spd))
hint_row = int(sys.argv[15]) if len(sys.argv) > 15 else 0
start_sec = sys.argv[16] if len(sys.argv) > 16 else ""
dur_sec = sys.argv[17] if len(sys.argv) > 17 else ""

frame_bytes = out_w * out_h * 3
frame_dt = 1.0 / fps
stop_flag = False

def _on_sig(signum, frame):
    global stop_flag
    stop_flag = True

signal.signal(signal.SIGINT, _on_sig)
signal.signal(signal.SIGTERM, _on_sig)
if hasattr(signal, "SIGHUP"):
    signal.signal(signal.SIGHUP, _on_sig)

work_dir = tempfile.mkdtemp(prefix="ff-k60-", dir=shm_base)
buf_paths = [os.path.join(work_dir, "a.rgb"), os.path.join(work_dir, "b.rgb")]
seqs = [
    f"\x1b[?2026h\x1b[s\x1b[{logo_row};{logo_col}H\x1b_Ga=T,f=24,t=f,i=42069,p=1,s={out_w},v={out_h},c={bw},r={bh},C=1,q=2;{base64.b64encode(p.encode()).decode('ascii')}\x1b\\\x1b[u\x1b[?2026l".encode("ascii")
    for p in buf_paths
]

def write_rgb_png(path, rgb_bytes, w, h):
    def _chunk(tag, data):
        return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    stride = w * 3
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw.extend(rgb_bytes[y * stride:(y + 1) * stride])
    png = bytearray(b"\x89PNG\r\n\x1a\n")
    png.extend(_chunk(b"IHDR", struct.pack("!IIBBBBB", w, h, 8, 2, 0, 0, 0)))
    png.extend(_chunk(b"IDAT", zlib.compress(bytes(raw), 6)))
    png.extend(_chunk(b"IEND", b""))
    with open(path, "wb") as pf:
        pf.write(png)

def read_exact(pipe, n):
    chunks = []
    rem = n
    while rem > 0 and not stop_flag:
        data = pipe.read(rem)
        if not data:
            return None
        chunks.append(data)
        rem -= len(data)
    if rem != 0:
        return None
    return b"".join(chunks) if len(chunks) > 1 else chunks[0]

def start_audio(spd):
    procs = []
    if not aplayer:
        return procs
    devnull = subprocess.DEVNULL
    try:
        if aplayer == "ffplay":
            floop = "0" if loop_mode else "1"
            cmd = ["ffplay", "-nodisp", "-vn", "-loglevel", "quiet", "-volume", str(vol), "-loop", floop]
            if start_sec: cmd += ["-ss", start_sec]
            if dur_sec: cmd += ["-t", dur_sec]
            if abs(spd - 1.0) > 0.01:
                cmd += ["-af", f"atempo={spd}"]
            cmd.append(src)
            procs.append(subprocess.Popen(cmd, stdin=devnull, stdout=devnull, stderr=devnull))
        elif aplayer == "mpv":
            mloop = "--loop-file=inf" if loop_mode else "--loop-file=no"
            mcmd = ["mpv", "--no-video", mloop, f"--volume={vol}", f"--speed={spd}", "--really-quiet", "--no-terminal"]
            if start_sec: mcmd.append(f"--start={start_sec}")
            if dur_sec: mcmd.append(f"--length={dur_sec}")
            mcmd.append(src)
            procs.append(subprocess.Popen(mcmd, stdin=devnull, stdout=devnull, stderr=devnull))
        elif aplayer == "cvlc":
            varg = "--loop" if loop_mode else "--play-and-exit"
            vcmd = ["cvlc", "--no-video", varg, f"--rate={spd}", "--quiet"]
            if start_sec: vcmd.append(f"--start-time={start_sec}")
            if dur_sec: vcmd.append(f"--run-time={dur_sec}")
            vcmd.append(src)
            procs.append(subprocess.Popen(vcmd, stdin=devnull, stdout=devnull, stderr=devnull))
        elif aplayer in ("paplay", "pw-play", "aplay"):
            sloop = "-1" if loop_mode else "0"
            af_flt = f"atempo={spd},volume={vol}/100" if abs(spd - 1.0) > 0.01 else f"volume={vol}/100"
            ac_ff = ["ffmpeg", "-v", "error", "-nostdin", "-stream_loop", sloop]
            if start_sec: ac_ff += ["-ss", start_sec]
            if dur_sec: ac_ff += ["-t", dur_sec]
            ac_ff += ["-i", src, "-vn", "-af", af_flt, "-f", "s16le", "-acodec", "pcm_s16le", "-ar", "44100", "-ac", "2", "-"]
            p1 = subprocess.Popen(ac_ff, stdin=devnull, stdout=subprocess.PIPE, stderr=devnull)
            if aplayer == "paplay":
                acmd = ["paplay", "--raw", "--format=s16le", "--rate=44100", "--channels=2"]
            elif aplayer == "pw-play":
                acmd = ["pw-play", "--raw", "--format=s16", "--rate=44100", "--channels=2", "-"]
            else:
                acmd = ["aplay", "-q", "-f", "S16_LE", "-r", "44100", "-c", "2", "-t", "raw", "-"]
            p2 = subprocess.Popen(acmd, stdin=p1.stdout, stdout=devnull, stderr=devnull)
            if p1.stdout:
                p1.stdout.close()
            procs.extend([p1, p2])
        elif aplayer == "afplay":
            af_cmd = 'trap "kill $ap 2>/dev/null; exit 0" TERM INT; while true; do afplay "$1" </dev/null >/dev/null 2>&1 & ap=$!; wait $ap || break; [ "$2" = "0" ] && break; done'
            procs.append(subprocess.Popen(
                ["bash", "-c", af_cmd, "_", src, str(loop_mode)],
                stdin=devnull, stdout=devnull, stderr=devnull
            ))
    except Exception:
        pass
    return procs

def stop_procs(procs, ff_p):
    for p in procs:
        try: p.terminate()
        except Exception: pass
    if ff_p is not None:
        try: ff_p.terminate()
        except Exception: pass
    for p in procs:
        try: p.wait(timeout=0.25)
        except Exception:
            try: p.kill()
            except Exception: pass
    if ff_p is not None:
        try: ff_p.wait(timeout=0.25)
        except Exception:
            try: ff_p.kill()
            except Exception: pass

def set_procs_paused(procs, ff_p, pause_state):
    sig = getattr(signal, "SIGSTOP", None) if pause_state else getattr(signal, "SIGCONT", None)
    if sig is None:
        return
    for p in procs:
        try:
            os.kill(p.pid, sig)
        except Exception:
            pass
    if ff_p is not None:
        try:
            os.kill(ff_p.pid, sig)
        except Exception:
            pass

def start_ffmpeg(spd):
    sloop = "-1" if loop_mode else "0"
    vf = f"setpts=PTS/{spd},fps={fps},scale={out_w}:{out_h}:flags=fast_bilinear,format=rgb24" if abs(spd - 1.0) > 0.01 else f"fps={fps},scale={out_w}:{out_h}:flags=fast_bilinear,format=rgb24"
    cmd = ["ffmpeg", "-v", "error", "-nostdin", "-stream_loop", sloop]
    if start_sec: cmd += ["-ss", start_sec]
    if dur_sec: cmd += ["-t", dur_sec]
    cmd += ["-i", src, "-vf", vf, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    return subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        bufsize=frame_bytes * 4,
    )

def update_hint(msg):
    if tty_fd is not None and hint_row > 0:
        try:
            os.write(tty_fd, f"\x1b[s\x1b[{hint_row};1H\x1b[2m{msg}\x1b[0m\x1b[K\x1b[u".encode("utf-8", errors="ignore"))
        except Exception:
            pass

tty_fd = None
old_attrs = None
ff_proc = None
audio_procs = []

try:
    tty_fd = os.open("/dev/tty", os.O_RDWR)
    old_attrs = termios.tcgetattr(tty_fd)
    new_attrs = termios.tcgetattr(tty_fd)
    new_attrs[3] &= ~(termios.ICANON | termios.ECHO)
    new_attrs[6][termios.VMIN] = 0
    new_attrs[6][termios.VTIME] = 0
    termios.tcsetattr(tty_fd, termios.TCSADRAIN, new_attrs)

    cur_spd = speed_opts[spd_idx]
    ff_proc = start_ffmpeg(cur_spd)
    idx = 0
    t0 = None
    last_frame = None
    while not stop_flag:
        frame = read_exact(ff_proc.stdout, frame_bytes)
        if frame is None:
            break
        last_frame = frame
        if t0 is None:
            t0 = time.monotonic()
            audio_procs = start_audio(cur_spd)

        slot = idx & 1
        with open(buf_paths[slot], "wb") as bf:
            bf.write(frame)
        os.write(tty_fd, seqs[slot])
        idx += 1

        target = t0 + idx * frame_dt
        rem = target - time.monotonic()
        key_data = b""
        if rem > 0.001:
            r, _, _ = select.select([tty_fd], [], [], min(rem, 0.2))
            if r:
                key_data = os.read(tty_fd, 16)
        else:
            r, _, _ = select.select([tty_fd], [], [], 0)
            if r:
                key_data = os.read(tty_fd, 16)
            elif rem < -(frame_dt * 2.0):
                skipped = read_exact(ff_proc.stdout, frame_bytes)
                if skipped is None:
                    break
                last_frame = skipped
                idx += 1

        if key_data:
            if key_data in (b" ", b"p", b"P"):
                t_pause = time.monotonic()
                set_procs_paused(audio_procs, ff_proc, True)
                update_hint(f"  (PAUSED @ {cur_spd:g}x - [Space/p] resume  [q] stop)")
                while not stop_flag:
                    pr, _, _ = select.select([tty_fd], [], [], 0.2)
                    if pr:
                        pk = os.read(tty_fd, 16)
                        if pk in (b" ", b"p", b"P"):
                            set_procs_paused(audio_procs, ff_proc, False)
                            t0 += (time.monotonic() - t_pause)
                            update_hint(f"  (playing @ {fps}fps {cur_spd:g}x - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)")
                            break
                        else:
                            set_procs_paused(audio_procs, ff_proc, False)
                            stop_flag = True
                            break
                if stop_flag:
                    break
            elif key_data in (b"[", b"-", b"<", b"]", b"+", b"=", b">"):
                old_i = spd_idx
                if key_data in (b"[", b"-", b"<"):
                    spd_idx = max(0, spd_idx - 1)
                else:
                    spd_idx = min(len(speed_opts) - 1, spd_idx + 1)
                if spd_idx != old_i:
                    cur_spd = speed_opts[spd_idx]
                    stop_procs(audio_procs, ff_proc)
                    audio_procs = []
                    ff_proc = start_ffmpeg(cur_spd)
                    idx = 0
                    t0 = None
                update_hint(f"  (speed: {cur_spd:g}x @ {fps}fps - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)")
            elif key_data in (b"r", b"R"):
                stop_procs(audio_procs, ff_proc)
                audio_procs = []
                ff_proc = start_ffmpeg(cur_spd)
                idx = 0
                t0 = None
                update_hint(f"  (restarted @ {cur_spd:g}x - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)")
            elif key_data in (b"c", b"C"):
                if last_frame is not None and logos_dir:
                    try:
                        os.makedirs(logos_dir, exist_ok=True)
                        base = re.sub(r"[^A-Za-z0-9._-]+", "_", os.path.splitext(os.path.basename(src))[0])[:28] or "video"
                        snap_name = f"snap_{base}_{int(time.time())}.png"
                        write_rgb_png(os.path.join(logos_dir, snap_name), last_frame, out_w, out_h)
                        update_hint(f"  (saved snapshot: logos/{snap_name})")
                    except Exception:
                        update_hint("  (snapshot failed)")
            else:
                break
finally:
    set_procs_paused(audio_procs, ff_proc, False)
    stop_procs(audio_procs, ff_proc)
    if tty_fd is not None:
        if old_attrs is not None:
            try:
                termios.tcsetattr(tty_fd, termios.TCSADRAIN, old_attrs)
            except Exception:
                pass
        try:
            os.close(tty_fd)
        except Exception:
            pass
    time.sleep(0.03)
    for p in buf_paths:
        try:
            os.unlink(p)
        except Exception:
            pass
    try:
        os.rmdir(work_dir)
    except Exception:
        pass
PYSTREAM
}

# Stream a video of ANY length (seconds to hours!) live right inside Fastfetch's logo area.
# In Kitty-protocol terminals: true 60fps RGB24 RAM double-buffered streaming (zero kitten forks!).
# In other terminals: compact sliding-window chafa streaming (<300KB temp usage).
# Args: src render_mode(kitty|chafa) play_audio(0|1) req_fps(0=auto) [fastfetch_args...]
_stream_video_in_logo_area() {
  local src="$1" render_mode="${2:-chafa}" play_audio="${3:-0}" req_fps="${4:-0}"
  shift 4 2>/dev/null || shift $#
  command -v ffmpeg &>/dev/null || return 1
  if [ "$render_mode" = "kitty" ]; then
    in_kitty || render_mode="chafa"
  fi
  if [ "$render_mode" = "chafa" ]; then
    command -v chafa &>/dev/null || return 1
  fi

  local cols="" lines="" info_w="" cw="" ch="" bw="" bh=""
  _term_dims
  cols="$TERM_COLS"
  lines="$TERM_LINES"

  local mod_cnt=""
  mod_cnt=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 1)
  local -a info_lines=()
  local line=""
  if [ "${mod_cnt:-0}" -gt 0 ]; then
    while IFS= read -r line; do
      info_lines+=("$line")
    done < <(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe false "$@" 2>/dev/null)
  fi
  local n_info=${#info_lines[@]}

  if [ "$n_info" -eq 0 ]; then
    info_w=0
  else
    info_w=$(printf '%s\n' "${info_lines[@]}" \
      | awk '{ gsub(/\033\[[0-9;?]*[a-zA-Z]/, ""); if (length($0) > m) m = length($0) } END { print m+0 }')
    [ "${info_w:-0}" -lt 20 ] && info_w=40
  fi

  local pos="" pad_top="0" pad_left="0" pad_right="4" cfg_w="" cfg_h=""
  IFS=$'\x1f' read -r pos pad_top pad_left pad_right cfg_w cfg_h < <(
    jq_read -r '[.logo.position // "left", (.logo.padding.top // 0 | tostring), (.logo.padding.left // 0 | tostring), (.logo.padding.right // 4 | tostring), (.logo.width // "" | tostring), (.logo.height // "" | tostring)] | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf 'left\x1f0\x1f0\x1f4\x1f\x1f'
  )
  [ -z "$pos" ] && pos="left"
  is_numeric "$pad_top" || pad_top=0
  is_numeric "$pad_left" || pad_left=0
  is_numeric "$pad_right" || pad_right=4

  if [ "$render_mode" = "kitty" ]; then
    if [ "$n_info" -eq 0 ]; then
      cw=$(( cols - pad_left - 2 ))
      [ "$cw" -lt 16 ] && cw=16; [ "$cw" -gt 84 ] && cw=84
      ch=$(( lines - pad_top - 3 ))
      [ "$ch" -lt 8 ] && ch=8;   [ "$ch" -gt 38 ] && ch=38
    elif [ "$pos" = "top" ]; then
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
    # Compact ~82% box for chafa (or larger theater player box when n_info == 0)
    if [ "$n_info" -eq 0 ]; then
      cw=$(( (cols - pad_left - 2) * 88 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 68 ] && cw=68
      ch=$(( (lines - pad_top - 3) * 88 / 100 ))
      [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 30 ] && ch=30
    elif [ "$pos" = "top" ]; then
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

  # For Kitty mode, query anchor cursor row via DSR (\033[6n)
  local logo_x="$pad_left" logo_y=0 logo_row=1 logo_col=$(( pad_left + 1 )) icat_bin="" has_img_id=0 hint_row=0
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
      logo_row=$(( row_str + pad_top ))
      hint_row=$(( row_str + total_h ))
      if command -v kitten &>/dev/null; then
        icat_bin="kitten icat"
      elif command -v kitty &>/dev/null; then
        icat_bin="kitty +kitten icat"
      fi
      [ -n "$icat_bin" ] && { $icat_bin --help 2>&1 | grep -q -- '--image-id' && has_img_id=1 || true; }
    else
      render_mode="chafa"
      command -v chafa &>/dev/null || { rm -rf "$stream_dir"; return 1; }
    fi
  fi

  # Pick target FPS: up to 60fps in Kitty protocol (auto-matched to source FPS), 24fps in chafa
  local fps=24
  if [ "$req_fps" -gt 0 ]; then
    fps="$req_fps"
  elif [ "$render_mode" = "kitty" ]; then
    if command -v python3 &>/dev/null; then
      fps=$(_video_fps "$src")
    else
      fps=20
    fi
  else
    fps=24
  fi

  local -a speed_opts=(0.5 0.75 1 1.25 1.5 2)
  local spd_idx=2 cur_spd="${FF_VIDEO_SPEED:-1}" si_k=0
  for si_k in 0 1 2 3 4 5; do
    [ "${speed_opts[$si_k]}" = "$cur_spd" ] && { spd_idx="$si_k"; break; }
  done
  [ "$cur_spd" = "1.0" ] && { spd_idx=2; cur_spd="1"; }
  [ "$cur_spd" = "2.0" ] && { spd_idx=5; cur_spd="2"; }
  FF_VIDEO_SPEED="${speed_opts[$spd_idx]}"
  cur_spd="$FF_VIDEO_SPEED"

  local status_hint="  (playing @ ${fps}fps ${cur_spd}x - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
  if [ "$play_audio" -eq 1 ]; then
    if ! _video_has_audio "$src"; then
      status_hint="  (playing @ ${fps}fps ${cur_spd}x no audio - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
    elif _detect_audio_player >/dev/null 2>&1; then
      status_hint="  (playing @ ${fps}fps ${cur_spd}x + audio - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
    else
      status_hint="  (playing @ ${fps}fps ${cur_spd}x install ffplay/mpv - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
    fi
  fi

  # In Kitty mode, print Fastfetch text layout ONCE; graphics layer paints independently!
  if [ "$render_mode" = "kitty" ]; then
    printf '\033[?25l'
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

    # Fast path: direct 60fps Kitty Graphics Protocol RGB24 streamer (zero kitten forks!)
    if command -v python3 &>/dev/null; then
      _stream_video_kitty_60fps "$src" "$bw" "$bh" "$logo_row" "$logo_col" "$fps" "$play_audio" "$stream_dir" "$hint_row" || true
      rm -rf "$stream_dir" 2>/dev/null || true
      printf '\r\033[K\033[?25h'
      return 0
    fi
    if [ -z "$icat_bin" ]; then
      render_mode="chafa"
      command -v chafa &>/dev/null || { rm -rf "$stream_dir"; printf '\r\033[K\033[?25h'; return 1; }
    fi
  fi

  local scale_w=320
  [ "$render_mode" = "kitty" ] && scale_w=480
  local frame_ms=$(( 1000 / fps ))

  local sloop="-1" ff_pid=0
  [ "${FF_VIDEO_LOOP:-1}" -eq 0 ] && sloop="0"
  _launch_chafa_ff() {
    local spd_val="$1" vf_str="" st_s="" dur_s=""
    st_s=$(_parse_time_sec "${FF_VIDEO_START:-}")
    dur_s=$(_parse_time_sec "${FF_VIDEO_DURATION:-}")
    rm -f "$stream_dir"/f_*.jpg 2>/dev/null || true
    vf_str="fps=${fps},scale='min(${scale_w},iw)':-1:flags=lanczos"
    [ "$spd_val" != "1" ] && vf_str="setpts=PTS/${spd_val},${vf_str}"
    local -a ffc=(-v error -nostdin -stream_loop "$sloop")
    [ -n "$st_s" ] && ffc+=(-ss "$st_s")
    [ -n "$dur_s" ] && ffc+=(-t "$dur_s")
    ffmpeg "${ffc[@]}" -i "$src" \
      -vf "$vf_str" -q:v 4 "$stream_dir/f_%06d.jpg" >/dev/null 2>&1 &
    ff_pid=$!
  }
  _launch_chafa_ff "$cur_spd"

  local vid_stop=0 ff_paused=0 audio_started=0 audio_active=0 start_ms=0
  _stream_cleanup() {
    _stop_video_audio
    if [ "${ff_pid:-0}" -gt 0 ]; then
      kill -CONT "$ff_pid" 2>/dev/null || true
      kill -TERM "$ff_pid" 2>/dev/null || true
      wait "$ff_pid" 2>/dev/null || true
    fi
    rm -rf "$stream_dir" 2>/dev/null || true
  }
  trap 'vid_stop=1' INT TERM HUP
  printf '\033[?25l'

  local cur_idx=1 fcur="" fnext="" fhi="" flo="" wait_t=0 rrc=0 kch="" need_rewind=0
  while [ "$vid_stop" -eq 0 ]; do
    printf -v fcur  '%s/f_%06d.jpg' "$stream_dir" "$cur_idx"
    printf -v fnext '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 1 ))
    printf -v fhi   '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 14 ))
    printf -v flo   '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 6 ))

    if [ -f "$fhi" ] && [ "$ff_paused" -eq 0 ]; then
      kill -STOP "$ff_pid" 2>/dev/null || true
      ff_paused=1
    elif [ ! -f "$flo" ] && [ "$ff_paused" -eq 1 ]; then
      kill -CONT "$ff_pid" 2>/dev/null || true
      ff_paused=0
    fi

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
      IFS= read -rsn1 -t 0.02 kch </dev/tty 2>/dev/null || rrc=$?
      [ "$rrc" -eq 0 ] && { vid_stop=1; break; }
      [ "$rrc" -eq 2 ] && sleep 0.02 2>/dev/null || true
      wait_t=$((wait_t + 1))
      [ "$wait_t" -gt 200 ] && { vid_stop=1; break; }
    done
    [ "$vid_stop" -ne 0 ] && break
    [ -f "$fcur" ] || { cur_idx=$((cur_idx + 1)); continue; }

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

    local sleep_t="0.04"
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
        if [ "$audio_active" -eq 1 ] && [ "$rem_ms" -lt -120 ]; then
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
    kch=""
    need_rewind=0
    IFS= read -rsn1 -t "$sleep_t" kch </dev/tty 2>/dev/null || rrc=$?
    if [ "$rrc" -eq 0 ]; then
      if [ "$kch" = " " ] || [ "$kch" = "p" ] || [ "$kch" = "P" ]; then
        local p_ms=$(_now_ms) apid=""
        for apid in ${FF_AUDIO_PIDS[@]+"${FF_AUDIO_PIDS[@]}"}; do [ -n "$apid" ] && kill -STOP "$apid" 2>/dev/null || true; done
        while [ "$vid_stop" -eq 0 ]; do
          kch=""
          if IFS= read -rsn1 kch </dev/tty 2>/dev/null; then
            if [ "$kch" = " " ] || [ "$kch" = "p" ] || [ "$kch" = "P" ]; then
              for apid in ${FF_AUDIO_PIDS[@]+"${FF_AUDIO_PIDS[@]}"}; do [ -n "$apid" ] && kill -CONT "$apid" 2>/dev/null || true; done
              [ "$start_ms" -gt 0 ] && [ "$p_ms" -gt 0 ] && start_ms=$(( start_ms + $(_now_ms) - p_ms ))
              break
            else
              vid_stop=1
              break
            fi
          fi
        done
        [ "$vid_stop" -ne 0 ] && break
      elif [ "$kch" = "[" ] || [ "$kch" = "-" ] || [ "$kch" = "]" ] || [ "$kch" = "+" ] || [ "$kch" = "=" ] || [ "$kch" = "r" ] || [ "$kch" = "R" ]; then
        if [ "$kch" = "[" ] || [ "$kch" = "-" ]; then
          [ "$spd_idx" -gt 0 ] && spd_idx=$((spd_idx - 1))
        elif [ "$kch" = "]" ] || [ "$kch" = "+" ] || [ "$kch" = "=" ]; then
          [ "$spd_idx" -lt 5 ] && spd_idx=$((spd_idx + 1))
        fi
        FF_VIDEO_SPEED="${speed_opts[$spd_idx]}"
        cur_spd="$FF_VIDEO_SPEED"
        _stop_video_audio
        if [ "${ff_pid:-0}" -gt 0 ]; then
          kill -CONT "$ff_pid" 2>/dev/null || true
          kill -TERM "$ff_pid" 2>/dev/null || true
          wait "$ff_pid" 2>/dev/null || true
        fi
        ff_paused=0
        _launch_chafa_ff "$cur_spd"
        audio_started=0
        audio_active=0
        start_ms=0
        cur_idx=1
        need_rewind=1
        status_hint="  (speed ${cur_spd}x @ ${fps}fps - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
      elif [ "$kch" = "c" ] || [ "$kch" = "C" ]; then
        if [ -f "$fcur" ]; then
          mkdir -p "$LOGOS_DIR"
          local _sbase="${src##*/}"; _sbase="${_sbase%.*}"; _sbase=$(printf '%s' "$_sbase" | tr -cd 'A-Za-z0-9._-')
          local _sfile="snap_${_sbase:-video}_$(date +%s 2>/dev/null || echo $$).png"
          if ffmpeg -v error -y -i "$fcur" "$LOGOS_DIR/$_sfile" >/dev/null 2>&1; then
            status_hint="  (saved snapshot: logos/${_sfile})"
          else
            _sfile="${_sfile%.png}.jpg"
            cp -f "$fcur" "$LOGOS_DIR/$_sfile" 2>/dev/null && status_hint="  (saved snapshot: logos/${_sfile})"
          fi
        fi
      else
        break
      fi
    elif [ "$rrc" -eq 2 ]; then
      sleep "$sleep_t" 2>/dev/null || sleep 1
    fi

    [ "$need_rewind" -eq 0 ] && rm -f "$fcur" 2>/dev/null || true
    [ "$vid_stop" -ne 0 ] && break
    [ "$render_mode" = "chafa" ] && printf '\033[%dA\r' "$total_h"
    [ "$need_rewind" -eq 0 ] && cur_idx=$((cur_idx + 1))
  done

  _stream_cleanup
  printf '\r\033[K\033[?25h'
  trap - INT TERM HUP
  return 0
}

play_gif_fetch() {
  local src="" raw="${1:-}" play_audio="${2:-0}" req_fps="${3:-0}"
  if [ -n "$raw" ]; then
    raw=$(_expand_path "$raw")
    src=$(_resolve_logo_file "$raw" 1 || true)
    if [ -z "$src" ] || [ ! -f "$src" ]; then
      echo "File not found: $raw" >&2
      return 1
    fi
  else
    raw=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
    [ -n "$raw" ] && src=$(_resolve_logo_file "$raw" 1 || true)
  fi
  if [ -z "$src" ] || [ ! -f "$src" ]; then
    echo "No GIF or video logo set yet. Set one first with: ff logo /path/to/file.gif (or .mp4/.webp)"
    return 1
  fi
  if is_video_ext "$src"; then
    local v_mode="chafa"
    in_kitty && v_mode="kitty"
    _stream_video_in_logo_area "$src" "$v_mode" "$play_audio" "$req_fps" && return 0
  fi
  if in_kitty_native && has_kitten; then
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
  if _render_gif_in_logo_area "$src"; then
    return 0
  fi
  if command -v chafa &>/dev/null; then
    local cols="" lines="" bw="" bh="" play_src=""
    play_src=$(_prepare_media_for_fastfetch "$src" "chafa" "static" 2>/dev/null || echo "$src")
    _term_dims
    cols="$TERM_COLS"
    lines="$TERM_LINES"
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
FF_CFG_LOADED=""
FF_CFG_TYPE="auto"
FF_CFG_SRC=""
FF_CFG_POS="left"

FF_CFG_SIG=""
_read_logo_cfg_fast() {
  local sig="" csig="" ct="" cs="" cp=""
  # Reuse the memoised signature so a warm run does not fork a subshell here.
  if [ -n "$_FF_SIG_CACHE" ] && [ "$_FF_SIG_CACHE_FILE" = "$CONFIG_FILE" ]; then
    sig="$_FF_SIG_CACHE"
  else
    sig=$(_file_sig "$CONFIG_FILE")
  fi
  FF_CFG_SIG="$sig"
  if [ -f "$FAST_META" ]; then
    IFS=$'\x1f' read -r csig ct cs cp < "$FAST_META" 2>/dev/null || true
    if [ "$csig" = "$sig" ] && [ -n "$ct" ]; then
      FF_CFG_TYPE="$ct"
      FF_CFG_SRC="$cs"
      FF_CFG_POS="${cp:-left}"
      FF_CFG_LOADED=1
      return 0
    fi
  fi
  IFS=$'\x1f' read -r FF_CFG_TYPE FF_CFG_SRC FF_CFG_POS < <(
    jq_read -r '[.logo.type // "auto", .logo.source // "", .logo.position // "left"] | map(tostring) | join("\u001f")' "$CONFIG_FILE"
  )
  [ -z "$FF_CFG_TYPE" ] && FF_CFG_TYPE="auto"
  [ -z "$FF_CFG_POS" ] && FF_CFG_POS="left"
  FF_CFG_LOADED=1
  printf '%s\x1f%s\x1f%s\x1f%s\n' "$sig" "$FF_CFG_TYPE" "$FF_CFG_SRC" "$FF_CFG_POS" > "$FAST_META" 2>/dev/null || true
}

auto_logo_mode() {
  local src="" t="" resolved=""
  # Read first so _heal_os_off can reuse the config signature without a second stat.
  _read_logo_cfg_fast
  _heal_os_off
  t="$FF_CFG_TYPE"; src="$FF_CFG_SRC"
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
          FF_RUNTIME_LOGO_TYPE=$(_best_kitty_type "$src")
          return 0 ;;
      esac
    else
      case "$t" in
        chafa|chafaRaw|iterm|sixel) return 0 ;;
        *) FF_RUNTIME_LOGO_TYPE="chafa"; return 0 ;;
      esac
    fi
  else
    if is_image_type "$t"; then
      FF_RUNTIME_LOGO_TYPE="auto"
    fi
  fi
}

# Auto-heal configs where an earlier version saved "OS: off" ({type:"custom", key:"OS", format:"off"})
_heal_os_off() {
  [ -f "$CONFIG_FILE" ] || return 0
  # Skip the two greps on every run when this exact config file was already healed.
  local sig="" prev=""
  sig="${FF_CFG_SIG:-}"
  [ -n "$sig" ] || sig=$(_file_sig "$CONFIG_FILE")
  if [ -f "$OS_HEAL_SIG" ]; then
    IFS= read -r prev < "$OS_HEAL_SIG" 2>/dev/null || prev=""
    [ "$prev" = "$sig" ] && return 0
  fi
  if grep -Fq '"OS"' "$CONFIG_FILE" 2>/dev/null && grep -Eiq '"format"[[:space:]]*:[[:space:]]*"(off|hide|none|disable)"' "$CONFIG_FILE" 2>/dev/null; then
    _SKIP_UNDO=1
    jq_apply '
      .modules = [.modules[] | select(if (type == "object" and .type == "custom" and .key == "OS" and ((.format // "" | ascii_downcase) | IN("off","hide","none","disable"))) then false else true end)] |
      if ([.modules[] | select(if type == "string" then (. != "separator" and . != "break") else (.type != "separator" and .type != "break") end)] | length) == 0 then
        .modules = [] | .logo.printRemaining = true
      else . end
    ' 2>/dev/null || true
    _SKIP_UNDO=0
    sig=$(_file_sig "$CONFIG_FILE")
  fi
  printf '%s\n' "$sig" > "$OS_HEAL_SIG" 2>/dev/null || true
}

clear_all_modules() {
  jq_apply '.modules = [] | .logo.printRemaining = true'
  echo "All info modules removed (Logo-Only / YouTube Player mode). Run 'ff preset default' to restore."
}

# OS Name
get_osname() {
  _heal_os_off
  if [ "$(module_exists os)" -eq 0 ]; then
    echo "hidden"
    return 0
  fi
  local val
  val=$(jq_read -r '.modules[] | select(type == "object") | select((.type == "custom" and .key == "OS") or .type == "os") | .format // ""' "$CONFIG_FILE" | head -n 1)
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
  local nlow
  nlow=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
  case "$nlow" in
    off|hide|disable|remove|rm|none)
      remove_module os
      return 0 ;;
    on|show|enable|add)
      if [ "$(module_exists os)" -eq 0 ]; then
        add_module os
      else
        reset_module os
      fi
      return 0 ;;
    auto|reset|default)
      if [ "$(module_exists os)" -gt 0 ]; then
        jq_apply '
          ([.modules | to_entries[] | select(.value | if type == "string" then . == "os" elif (.type == "custom" and .key == "OS") then true else .type == "os" end) | .key] | first) as $idx |
          if $idx != null then .modules[$idx] = {type: "os", keyIcon: "\uf17c"} else . end
        '
      else
        add_module os >/dev/null 2>&1 || true
      fi
      echo "OS name set to auto-detection"
      return 0 ;;
    toggle)
      toggle_module os
      return 0 ;;
    random|rand)
      set_osname_random
      return 0 ;;
  esac
  local has_custom
  has_custom=$(jq_read '[.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS")] | length' "$CONFIG_FILE")
  if [ "$has_custom" -gt 0 ]; then
    jq_apply --arg n "$name" '(.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS") | .format) = $n'
  else
    jq_apply --arg n "$name" '
      ([.modules | to_entries[] | select(.value | if type == "string" then . == "os" else .type == "os" end) | .key] | first) as $idx |
      if $idx != null then .modules[$idx] = {type: "custom", key: "OS", format: $n}
      else .modules += [{type: "custom", key: "OS", format: $n}] end
    '
  fi
  echo "OS name set to: $name"
}

# Logo Colors & Themes
get_colors() {
  jq_read -r '(.logo.color // {}) | to_entries[] | select(.value != "") | "\(.key): \(.value)"' "$CONFIG_FILE" 2>/dev/null || true
}

set_color() {
  local slot="${1:-}" raw_c="${2:-}"
  [ -z "$slot" ] || [ -z "$raw_c" ] && { echo "Usage: ff color <slot(1-9)> <color>" >&2; return 1; }
  local color_val; color_val=$(resolve_color "$raw_c")
  _check_color "$color_val" || return 1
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

# Color themes
# Format: name<TAB>c1 c2 c3 c4 c5 c6
_theme_registry() {
  cat <<'THEMES'
nord	#88C0D0 #81A1C1 #5E81AC #8FBCBB #A3BE8C #B48EAD
catppuccin	#CBA6F7 #89B4FA #94E2D5 #F5C2E7 #FAB387 #A6E3A1
dracula	#BD93F9 #FF79C6 #8BE9FD #50FA7B #FFB86C #FF5555
gruvbox	#FABD2F #FE8019 #FB4934 #B8BB26 #83A598 #D3869B
tokyonight	#7AA2F7 #7DCFFF #BB9AF7 #9ECE6A #E0AF68 #F7768E
rosepine	#EBBCBA #C4A7E7 #9CCFD8 #F6C177 #31748F #EB6F92
monokai	#A6E22E #F92672 #66D9EF #FD971F #AE81FF #E6DB74
everforest	#A7C080 #83C092 #7FBBB3 #DBBC7F #E69875 #D699B6
kanagawa	#7E9CD8 #7FB4CA #957FB8 #98BB6C #E6C384 #E46876
onedark	#61AFEF #C678DD #56B6C2 #98C379 #E5C07B #E06C75
solarized	#268BD2 #2AA198 #859900 #B58900 #CB4B16 #D33682
ayu	#FFB454 #59C2FF #AAD94C #F29668 #D2A6FF #F07178
material	#82AAFF #C792EA #89DDFF #C3E88D #FFCB6B #F07178
synthwave	#FF7EDB #36F9F6 #FEDE5D #72F1B8 #FE4450 #B893CE
gruvbox-light	#B57614 #AF3A03 #9D0006 #79740E #427B58 #8F3F71
matrix	#00FF7F #32CD32 #228B22 #006400 #7CFC00 #98FB98
sunset	#FF6347 #FF8C00 #FFD700 #DC143C #FF1493 #FF7F50
ocean	#00FFFF #00BFFF #1E90FF #40E0D0 #4169E1 #7FFFD4
THEMES
}

_sync_fx_theme_accents() {
  local hex1="$1" hex2="${2:-$1}" tname="${3:-}"
  [ "${FF_DRY_RUN:-0}" -eq 1 ] && return 0
  command -v python3 &>/dev/null || return 0
  python3 - "$CONFIG_DIR/.fx_prefs.json" "$hex1" "$hex2" "$tname" << 'PYFXSYNC' 2>/dev/null || true
import json, os, sys
p, h1, h2 = sys.argv[1], sys.argv[2].lstrip("#"), sys.argv[3].lstrip("#")
tname = sys.argv[4] if len(sys.argv) > 4 else ""
if len(h1) != 6 or len(h2) != 6:
    sys.exit(0)
rgb1 = [int(h1[i:i+2], 16) for i in (0, 2, 4)]
rgb2 = [int(h2[i:i+2], 16) for i in (0, 2, 4)]
d = {}
if os.path.isfile(p):
    try:
        with open(p, "r", encoding="utf-8") as fh:
            d = json.load(fh)
    except Exception:
        d = {}
d["theme_accent_rgb"] = rgb1
d["theme_secondary_rgb"] = rgb2
if tname:
    d["theme_name"] = tname
os.makedirs(os.path.dirname(p), exist_ok=True)
with open(p, "w", encoding="utf-8") as fh:
    json.dump(d, fh, indent=2)
PYFXSYNC
}

apply_color_theme() {
  local theme="${1:-}"
  case "$theme" in
    list)
      echo "Available color themes:"
      local _tn="" _tc="" _c="" _sw=""
      while IFS=$'\t' read -r _tn _tc; do
        _sw=""
        for _c in $_tc; do _sw+="$(_hex_swatch "$_c") "; done
        printf "  %-15s %b\n" "$_tn" "$_sw"
      done < <(_theme_registry)
      return 0 ;;
    mocha) theme="catppuccin" ;;
    tokyo) theme="tokyonight" ;;
    rose) theme="rosepine" ;;
    hacker) theme="matrix" ;;
    fire) theme="sunset" ;;
    cyan) theme="ocean" ;;
    forest) theme="everforest" ;;
    wave) theme="kanagawa" ;;
    random|rand)
      local -a all_themes=()
      local _tn=""
      while IFS=$'\t' read -r _tn _; do
        [ -n "$_tn" ] && all_themes+=("$_tn")
      done < <(_theme_registry)
      theme="${all_themes[$(( RANDOM % ${#all_themes[@]} ))]}" ;;
  esac
  local cols=""
  cols=$(_theme_registry | awk -F'\t' -v t="$theme" '$1 == t { print $2; exit }')
  if [ -z "$cols" ]; then
    echo "Unknown color theme: $theme"
    echo "Available: $(_theme_registry | cut -f1 | tr '\n' ' ')random"
    return 1
  fi
  local c1="" c2="" c3="" c4="" c5="" c6=""
  read -r c1 c2 c3 c4 c5 c6 <<< "$cols"
  jq_apply --arg c1 "$c1" --arg c2 "$c2" --arg c3 "$c3" --arg c4 "$c4" --arg c5 "$c5" --arg c6 "$c6" \
    '.logo.color = {"1":$c1,"2":$c2,"3":$c3,"4":$c4,"5":$c5,"6":$c6}'
  _sync_fx_theme_accents "$c1" "$c2" "$theme"
  echo -e "Applied color theme: ${C_BOLD}${theme}${C_RST} $(_hex_swatch "$c1")$(_hex_swatch "$c2")$(_hex_swatch "$c3")$(_hex_swatch "$c4")"
}

# Smooth 6-stop RGB Gradient Colorizer (named presets or any two colors)
apply_color_gradient() {
  local arg1="${1:-list}" arg2="${2:-}"
  local c_start="" c_end="" gname=""
  case "${arg1,,}" in
    ""|list|ls)
      echo "Available gradient presets (or pass any two hex/named colors: ff color gradient #38bdf8 #f472b6):"
      local _g="" _a="" _b=""
      while IFS='|' read -r _g _a _b; do
        printf "  %-10s %b -> %b  (%s -> %s)\n" "$_g" "$(_hex_swatch "$_a")" "$(_hex_swatch "$_b")" "$_a" "$_b"
      done << 'GPRESETS'
cyber|#00f5ff|#ff2a9d
aurora|#34d399|#818cf8
ember|#fb923c|#ef4444
mint|#2dd4bf|#a7f3d0
vapor|#c084fc|#38bdf8
gold|#fde047|#f97316
ocean|#0284c7|#22d3ee
sunset|#f472b6|#fbbf24
GPRESETS
      return 0 ;;
    cyber)  gname="cyber";  c_start="#00f5ff"; c_end="#ff2a9d" ;;
    aurora) gname="aurora"; c_start="#34d399"; c_end="#818cf8" ;;
    ember)  gname="ember";  c_start="#fb923c"; c_end="#ef4444" ;;
    mint)   gname="mint";   c_start="#2dd4bf"; c_end="#a7f3d0" ;;
    vapor)  gname="vapor";  c_start="#c084fc"; c_end="#38bdf8" ;;
    gold)   gname="gold";   c_start="#fde047"; c_end="#f97316" ;;
    ocean)  gname="ocean";  c_start="#0284c7"; c_end="#22d3ee" ;;
    sunset) gname="sunset"; c_start="#f472b6"; c_end="#fbbf24" ;;
    *)
      if [ -z "$arg2" ]; then
        warn "Provide a preset (cyber/aurora/ember/mint/vapor/gold/ocean/sunset) or two colors: ff color gradient <c1> <c2>"
        return 1
      fi
      c_start=$(resolve_color "$arg1")
      c_end=$(resolve_color "$arg2")
      gname="${c_start}->${c_end}" ;;
  esac
  command -v python3 &>/dev/null || { warn "python3 is required for RGB gradient interpolation"; return 1; }
  local stops=""
  stops=$(python3 - "$c_start" "$c_end" << 'PYGRAD'
import sys
def parse_hex(s):
    s = s.strip().lstrip("#")
    if len(s) == 6 and all(c in "0123456789abcdefABCDEF" for c in s):
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
    return None
a = parse_hex(sys.argv[1])
b = parse_hex(sys.argv[2])
if not a or not b:
    sys.exit(1)
out = []
for i in range(6):
    t = i / 5.0
    r = int(round(a[0] + (b[0] - a[0]) * t))
    g = int(round(a[1] + (b[1] - a[1]) * t))
    bl = int(round(a[2] + (b[2] - a[2]) * t))
    out.append(f"#{r:02x}{g:02x}{bl:02x}")
print(" ".join(out))
PYGRAD
  ) || { warn "Invalid gradient colors (use #RRGGBB or named palette colors)"; return 1; }
  local s1="" s2="" s3="" s4="" s5="" s6=""
  read -r s1 s2 s3 s4 s5 s6 <<< "$stops"
  jq_apply --arg c1 "$s1" --arg c2 "$s2" --arg c3 "$s3" --arg c4 "$s4" --arg c5 "$s5" --arg c6 "$s6" \
    '.logo.color = {"1":$c1,"2":$c2,"3":$c3,"4":$c4,"5":$c5,"6":$c6} | .display = ((.display // {}) + {color: ((.display.color // {}) + {keys: $c2, title: $c1, separator: $c4})})'
  _sync_fx_theme_accents "$s1" "$s6" "gradient:${gname}"
  echo -e "Applied smooth gradient ${C_BOLD}${gname}${C_RST}: $(_hex_swatch "$s1")$(_hex_swatch "$s2")$(_hex_swatch "$s3")$(_hex_swatch "$s4")$(_hex_swatch "$s5")$(_hex_swatch "$s6")"
}

# ff color audit (WCAG 2.1 contrast)
audit_colors() {
  local fix=0 bg_mode="auto" arg=""
  for arg in "$@"; do
    case "$arg" in
      --fix|-f) fix=1 ;;
      --light)  bg_mode="light" ;;
      --dark)   bg_mode="dark" ;;
    esac
  done
  command -v python3 &>/dev/null || { warn "python3 is required for color contrast audit"; return 1; }
  local raw=""
  raw=$(strip_jsonc "$CONFIG_FILE" 2>/dev/null || cat "$CONFIG_FILE")
  local fixed_json=""
  fixed_json=$(FF_AUDIT_RAW="$raw" COLORFGBG="${COLORFGBG:-}" python3 - "$bg_mode" "$fix" << 'PYAUDIT'
import json, os, sys

bg_mode = sys.argv[1]
do_fix = sys.argv[2] == "1"
try:
    cfg = json.loads(os.environ.get("FF_AUDIT_RAW", "{}"))
except Exception as e:
    sys.stderr.write(f"Invalid JSON in config: {e}\n")
    sys.exit(2)

if bg_mode == "auto":
    fgbg = os.environ.get("COLORFGBG", "")
    bg_is_light = False
    if ";" in fgbg:
        try:
            bg_idx = int(fgbg.split(";")[-1])
            if bg_idx in (7, 15):
                bg_is_light = True
        except Exception:
            pass
    bg_rgb = (246, 246, 248) if bg_is_light else (18, 20, 26)
    bg_label = "light" if bg_is_light else "dark"
else:
    bg_is_light = (bg_mode == "light")
    bg_rgb = (246, 246, 248) if bg_is_light else (18, 20, 26)
    bg_label = bg_mode

def rel_lum(r, g, b):
    def ch(v):
        x = v / 255.0
        return x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)

def contrast(c1, c2):
    l1, l2 = rel_lum(*c1), rel_lum(*c2)
    hi, lo = (l1, l2) if l1 >= l2 else (l2, l1)
    return (hi + 0.05) / (lo + 0.05)

def parse_hex(val):
    if not isinstance(val, str):
        return None
    s = val.strip().lstrip("#")
    if len(s) == 6 and all(ch in "0123456789abcdefABCDEF" for ch in s):
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
    return None

def adjust_contrast(rgb, target_bg, min_ratio=4.5):
    r, g, b = rgb
    for step in range(1, 22):
        t = step / 22.0
        if bg_is_light:
            cand = (int(r * (1.0 - t)), int(g * (1.0 - t)), int(b * (1.0 - t)))
        else:
            cand = (int(r + (255 - r) * t), int(g + (255 - g) * t), int(b + (255 - b) * t))
        if contrast(cand, target_bg) >= min_ratio:
            return cand
    return (24, 24, 28) if bg_is_light else (235, 240, 250)

def to_hex(rgb):
    return "#%02X%02X%02X" % rgb

targets = []
lcols = (cfg.get("logo") or {}).get("color") or {}
if isinstance(lcols, dict):
    for k in sorted(lcols.keys()):
        targets.append(("logo.color." + str(k), lcols, k))
dcols = (cfg.get("display") or {}).get("color") or {}
if isinstance(dcols, dict):
    for k in ("keys", "title"):
        if k in dcols:
            targets.append(("display.color." + k, dcols, k))

sys.stderr.write(f"WCAG 2.1 Color Contrast Audit (terminal bg: {bg_label})\n")
low_count = 0
checked = 0
changed = 0
for label, container, key in targets:
    val = container.get(key)
    rgb = parse_hex(val)
    if rgb is None:
        continue
    checked += 1
    ratio = contrast(rgb, bg_rgb)
    status = "PASS" if ratio >= 4.5 else ("AA-Large" if ratio >= 3.0 else "LOW")
    if ratio < 4.5:
        low_count += 1
        if do_fix:
            new_rgb = adjust_contrast(rgb, bg_rgb, 4.8)
            new_hex = to_hex(new_rgb)
            new_ratio = contrast(new_rgb, bg_rgb)
            container[key] = new_hex
            changed += 1
            sys.stderr.write(f"  [FIXED] {label:<18} {val} ({ratio:.2f}:1) -> {new_hex} ({new_ratio:.2f}:1)\n")
        else:
            sys.stderr.write(f"  [{status:<8}] {label:<18} {val} ({ratio:.2f}:1 - recommend >= 4.5:1)\n")
    else:
        sys.stderr.write(f"  [PASS    ] {label:<18} {val} ({ratio:.2f}:1)\n")

if checked == 0:
    sys.stderr.write("  No hex colors set in logo.color or display.color (using terminal defaults).\n")
elif low_count == 0:
    sys.stderr.write(f"All {checked} hex color(s) pass WCAG AA contrast.\n")
elif not do_fix:
    sys.stderr.write(f"{low_count}/{checked} color(s) below 4.5:1. Run 'ff color audit --fix' to harmonize.\n")

if do_fix and changed > 0:
    print(json.dumps(cfg, indent=2))
PYAUDIT
  )
  if [ "$fix" -eq 1 ] && [ -n "$fixed_json" ]; then
    _push_undo_snapshot
    printf '%s\n' "$fixed_json" > "$CONFIG_FILE"
    rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
    ok "Fixed the low-contrast colors (run 'ff undo' to revert)"
  fi
}

reset_colors() { jq_apply '.logo.color = {}'; echo "All logo color overrides cleared"; }

_detect_active_wallpaper() {
  local wp=""
  # 1. GNOME / Cinnamon / MATE
  if command -v gsettings &>/dev/null; then
    local scheme=""
    scheme=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null || true)
    if [[ "$scheme" == *dark* ]]; then
      wp=$(gsettings get org.gnome.desktop.background picture-uri-dark 2>/dev/null | tr -d "'" || true)
    fi
    [ -z "$wp" ] && wp=$(gsettings get org.gnome.desktop.background picture-uri 2>/dev/null | tr -d "'" || true)
    wp="${wp#file://}"
    wp="${wp//%20/ }"
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  # 2. KDE Plasma
  local kde_rc="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
  if [ -f "$kde_rc" ]; then
    wp=$(awk -F= '/^Image=/{gsub(/^file:\/\//, "", $2); p=$2} END{print p}' "$kde_rc" 2>/dev/null || true)
    wp="${wp//%20/ }"
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  # 3. Hyprpaper / swww / feh / nitrogen
  if command -v swww &>/dev/null; then
    wp=$(swww query 2>/dev/null | sed -nE 's/.*image: (.*)$/\1/p' | head -n 1 || true)
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  if command -v hyprctl &>/dev/null; then
    wp=$(hyprctl hyprpaper listactive 2>/dev/null | awk -F= '{gsub(/^[[:space:]]+/, "", $2); print $2}' | head -n 1 || true)
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  if [ -f "$HOME/.fehbg" ]; then
    wp=$(sed -nE "s/.*'([^']+)'.*/\1/p" "$HOME/.fehbg" | head -n 1 || true)
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  if [ -f "$HOME/.config/nitrogen/bg-saved.cfg" ]; then
    wp=$(awk -F= '/^file=/{print $2; exit}' "$HOME/.config/nitrogen/bg-saved.cfg" 2>/dev/null || true)
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  return 1
}

# Auto-Theme & Contrast Synchronizer (--sync-theme [wallpaper|terminal|yt:<id>|<file>])
sync_theme() {
  local req="${1:-auto}"
  command -v python3 &>/dev/null || { echo "Error: python3 is required for --sync-theme"; return 1; }

  local src_path="" src_label="terminal-palette" tmp_thumb=""
  if [ "$req" = "wallpaper" ]; then
    src_path=$(_detect_active_wallpaper 2>/dev/null || true)
    [ -n "$src_path" ] && src_label="wallpaper:${src_path##*/}"
  elif [ "$req" = "terminal" ]; then
    src_path=""
    src_label="terminal-palette"
  elif [[ "$req" == yt:* ]]; then
    local yid="${req#yt:}"
    tmp_thumb=$(mktemp "${TMPDIR:-/tmp}/ff_sync_yt.XXXXXX.jpg")
    CLEANUP_FILES+=("$tmp_thumb")
    if command -v curl &>/dev/null && curl -fsSL --max-time 6 "https://i.ytimg.com/vi/${yid}/hqdefault.jpg" -o "$tmp_thumb" 2>/dev/null && [ -s "$tmp_thumb" ]; then
      src_path="$tmp_thumb"
      src_label="youtube-thumb:${yid}"
    fi
  elif [ "$req" != "auto" ] && [ -f "$(_expand_path "$req")" ]; then
    src_path=$(_expand_path "$req")
    src_label="media:${src_path##*/}"
  else
    # Auto order: active image/video logo -> active wallpaper -> last YouTube thumbnail -> terminal palette
    local cur_src=""
    cur_src=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
    if [ -n "$cur_src" ] && [ -f "$cur_src" ] && { is_image_ext "$cur_src" || is_video_ext "$cur_src"; }; then
      src_path="$cur_src"
      src_label="logo:${cur_src##*/}"
    elif src_path=$(_detect_active_wallpaper 2>/dev/null) && [ -n "$src_path" ]; then
      src_label="wallpaper:${src_path##*/}"
    elif [ -f "$YT_INDEX_FILE" ] && command -v curl &>/dev/null; then
      local last_yid=""
      IFS=$'\t' read -r last_yid _ < "$YT_INDEX_FILE" 2>/dev/null || true
      if [ -n "$last_yid" ] && [[ "$last_yid" != file:* ]]; then
        tmp_thumb=$(mktemp "${TMPDIR:-/tmp}/ff_sync_yt.XXXXXX.jpg")
        CLEANUP_FILES+=("$tmp_thumb")
        if curl -fsSL --max-time 5 "https://i.ytimg.com/vi/${last_yid}/hqdefault.jpg" -o "$tmp_thumb" 2>/dev/null && [ -s "$tmp_thumb" ]; then
          src_path="$tmp_thumb"
          src_label="youtube-thumb:${last_yid}"
        fi
      fi
    fi
  fi

  local bg_mode="dark"
  if [ -n "${COLORFGBG:-}" ]; then
    local bg_idx="${COLORFGBG##*;}"
    if is_numeric "$bg_idx" && [ "$bg_idx" -ge 7 ] && [ "$bg_idx" -ne 8 ]; then
      bg_mode="light"
    fi
  fi

  local res=""
  res=$(python3 -c '
import colorsys, json, math, os, shutil, struct, subprocess, sys, zlib

src_path = sys.argv[1]
bg_mode = sys.argv[2]
fx_prefs_path = sys.argv[3]
src_label = sys.argv[4]

bg_rgb = (244, 246, 250) if bg_mode == "light" else (18, 21, 30)

def rel_lum(r, g, b):
    def ch(v):
        v /= 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)

def contrast_ratio(c1, c2):
    l1, l2 = rel_lum(*c1), rel_lum(*c2)
    hi, lo = max(l1, l2), min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)

def ensure_contrast(rgb, bg, target=4.5):
    if contrast_ratio(rgb, bg) >= target:
        return rgb
    r, g, b = rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    s = max(0.35, min(0.95, s))
    step = 0.03 if bg_mode == "dark" else -0.03
    for _ in range(34):
        l = max(0.08, min(0.92, l + step))
        nr, ng, nb = colorsys.hls_to_rgb(h, l, s)
        cand = (int(round(nr * 255)), int(round(ng * 255)), int(round(nb * 255)))
        if contrast_ratio(cand, bg) >= target:
            return cand
    return (210, 232, 255) if bg_mode == "dark" else (24, 48, 86)

def hex_of(rgb):
    return "#{:02X}{:02X}{:02X}".format(*rgb)

def decode_ppm_or_png(path):
    # Pure-stdlib fallback for PPM (P6) and non-interlaced 8-bit RGB/RGBA PNG
    try:
        data = open(path, "rb").read()
    except Exception:
        return []
    if data[:2] == b"P6":
        i = 2
        toks = []
        while len(toks) < 3 and i < len(data):
            while i < len(data) and data[i:i+1] in b" \t\r\n":
                i += 1
            if i < len(data) and data[i:i+1] == b"#":
                while i < len(data) and data[i:i+1] != b"\n":
                    i += 1
                continue
            j = i
            while j < len(data) and data[j:j+1] not in b" \t\r\n":
                j += 1
            toks.append(data[i:j])
            i = j
        i += 1
        raw = data[i:]
        return [(raw[k], raw[k+1], raw[k+2]) for k in range(0, len(raw) - 2, 3)]
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        pos = 8
        w = h = bitd = ctype = 0
        idat = bytearray()
        while pos + 8 <= len(data):
            ln = struct.unpack(">I", data[pos:pos+4])[0]
            tag = data[pos+4:pos+8]
            chunk = data[pos+8:pos+8+ln]
            pos += 12 + ln
            if tag == b"IHDR" and len(chunk) >= 10:
                w, h, bitd, ctype = struct.unpack(">IIBB", chunk[:10])
            elif tag == b"IDAT":
                idat.extend(chunk)
            elif tag == b"IEND":
                break
        if bitd == 8 and ctype in (2, 6) and w > 0 and h > 0:
            bpp = 3 if ctype == 2 else 4
            raw = zlib.decompress(bytes(idat))
            stride = w * bpp
            out = []
            prev = bytearray(stride)
            idx = 0
            for _ in range(h):
                if idx >= len(raw):
                    break
                flt = raw[idx]; idx += 1
                row = bytearray(raw[idx:idx+stride]); idx += stride
                if len(row) < stride:
                    break
                if flt == 1:
                    for x in range(bpp, stride):
                        row[x] = (row[x] + row[x - bpp]) & 0xFF
                elif flt == 2:
                    for x in range(stride):
                        row[x] = (row[x] + prev[x]) & 0xFF
                elif flt == 3:
                    for x in range(stride):
                        a = row[x - bpp] if x >= bpp else 0
                        row[x] = (row[x] + ((a + prev[x]) >> 1)) & 0xFF
                elif flt == 4:
                    for x in range(stride):
                        a = row[x - bpp] if x >= bpp else 0
                        b = prev[x]
                        c = prev[x - bpp] if x >= bpp else 0
                        p = a + b - c
                        pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                        pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                        row[x] = (row[x] + pr) & 0xFF
                prev = row
                step = max(1, (w // 32)) * bpp
                for x in range(0, stride - 2, step):
                    out.append((row[x], row[x+1], row[x+2]))
            return out
    return []

pixels = []
if src_path and os.path.isfile(src_path):
    if shutil.which("ffmpeg"):
        try:
            proc = subprocess.run(
                ["ffmpeg", "-v", "error", "-i", src_path, "-vframes", "1", "-vf", "scale=48:48:flags=area", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=5
            )
            raw = proc.stdout
            if len(raw) >= 3:
                pixels = [(raw[k], raw[k+1], raw[k+2]) for k in range(0, len(raw) - 2, 3)]
        except Exception:
            pixels = []
    if not pixels:
        pixels = decode_ppm_or_png(src_path)

if pixels:
    buckets = {}
    for r, g, b in pixels:
        h, l, s = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
        if l < 0.08 or l > 0.94:
            continue
        key = (r >> 4, g >> 4, b >> 4)
        wgt = 1.0 + s * 3.2 + (0.6 if 0.25 <= l <= 0.75 else 0.0)
        cur = buckets.get(key)
        if cur is None:
            buckets[key] = [wgt, r * wgt, g * wgt, b * wgt]
        else:
            cur[0] += wgt; cur[1] += r * wgt; cur[2] += g * wgt; cur[3] += b * wgt
    ranked = sorted(buckets.values(), key=lambda x: x[0], reverse=True)
    chosen = []
    for wgt, sr, sg, sb in ranked:
        cand = (int(sr / wgt), int(sg / wgt), int(sb / wgt))
        if all(math.dist(cand, ex) >= 48.0 for ex in chosen):
            chosen.append(cand)
        if len(chosen) >= 4:
            break
    if not chosen:
        chosen = [(110, 200, 245)]
    while len(chosen) < 4:
        base = chosen[0]
        h, l, s = colorsys.rgb_to_hls(base[0]/255.0, base[1]/255.0, base[2]/255.0)
        nh = (h + 0.14 * len(chosen)) % 1.0
        nr, ng, nb = colorsys.hls_to_rgb(nh, max(0.45, min(0.75, l)), max(0.55, s))
        chosen.append((int(nr * 255), int(ng * 255), int(nb * 255)))
else:
    # Deterministic terminal palette fallback (high-contrast Tokyo/Cyan harmony)
    chosen = [(122, 162, 247), (125, 207, 255), (187, 154, 247), (158, 206, 106)]

palette = [ensure_contrast(c, bg_rgb, 4.6) for c in chosen[:4]]
ratios = [round(contrast_ratio(c, bg_rgb), 2) for c in palette]

# Persist 3D FX shader accents into .fx_prefs.json
prefs = {}
try:
    if os.path.isfile(fx_prefs_path):
        prefs = json.load(open(fx_prefs_path, "r", encoding="utf-8"))
except Exception:
    prefs = {}
prefs["theme_accent_rgb"] = list(palette[0])
prefs["theme_secondary_rgb"] = list(palette[1])
prefs["theme_tertiary_rgb"] = list(palette[2])
prefs["theme_border_rgb"] = list(palette[3])
prefs["theme_source"] = src_label
prefs["theme_contrast"] = ratios
try:
    os.makedirs(os.path.dirname(fx_prefs_path), exist_ok=True)
    with open(fx_prefs_path, "w", encoding="utf-8") as f:
        json.dump(prefs, f, indent=2)
except Exception:
    pass

print("\t".join([hex_of(c) for c in palette] + [str(min(ratios)), src_label]))
' "$src_path" "$bg_mode" "$CONFIG_DIR/.fx_prefs.json" "$src_label" 2>/dev/null || true)

  if [ -z "$res" ]; then
    echo "Error: failed to extract palette for --sync-theme"
    return 1
  fi
  local c1="" c2="" c3="" c4="" min_cr="" used_src=""
  IFS=$'\t' read -r c1 c2 c3 c4 min_cr used_src <<< "$res"
  jq_apply --arg c1 "$c1" --arg c2 "$c2" --arg c3 "$c3" --arg c4 "$c4" \
    '.logo.color = {"1":$c1,"2":$c2,"3":$c3,"4":$c4} | .display.color.keys = $c1 | .display.color.title = $c2 | .display.color.separator = $c3'
  echo -e "Synced harmonized theme from ${C_CYAN_B}${used_src}${C_RST} (min contrast ${min_cr}:1 vs ${bg_mode} bg):"
  echo -e "  Primary: $(_hex_swatch "$c1") $c1  Secondary: $(_hex_swatch "$c2") $c2  Accent: $(_hex_swatch "$c3") $c3  Border: $(_hex_swatch "$c4") $c4"
  return 0
}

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
  return 0
}

# Modules
get_default_pos() {
  case "$1" in
    title) echo 0 ;; separator) echo 1 ;; os) echo 2 ;; host) echo 3 ;;
    kernel) echo 4 ;; uptime) echo 5 ;; packages) echo 6 ;; shell) echo 7 ;;
    de) echo 8 ;; wm) echo 9 ;; terminal) echo 10 ;; terminalfont) echo 11 ;;
    cpu) echo 12 ;; memory) echo 13 ;; swap) echo 14 ;; gpu) echo 15 ;;
    disk) echo 16 ;; locale) echo 17 ;; break) echo 18 ;; colors) echo 19 ;;
    *) echo -1 ;;
  esac
}

list_modules() {
  _heal_os_off
  jq_read -r '.modules[] | if type == "object" then (if .type == "custom" and .key == "OS" then "os" else .type end) else . end' "$CONFIG_FILE"
}
show_module() {
  local name="${1:-}" cmod=""
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  jq_read --arg n "$name" '.modules[] | select(if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)' "$CONFIG_FILE"
}
module_exists() {
  local name="${1:-}" cmod=""
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  jq_read -r --arg n "$name" '[.modules[] | select(if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)] | length' "$CONFIG_FILE"
}

# An unknown name in .modules makes every fastfetch run fail, so check first.
_known_module() {
  local list=""
  list=$(fastfetch --list-modules 2>/dev/null | sed -n 's/^[0-9]*) *\([A-Za-z]*\).*/\1/p' | tr '[:upper:]' '[:lower:]')
  [ -z "$list" ] && return 0
  grep -qxF -- "$1" <<< "$list"
}

add_module() {
  local name="${1:-}" cmod=""
  [ -z "$name" ] && return 0
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  [ "$(module_exists "$name")" -gt 0 ] && { echo "Module '$name' already exists"; return 0; }
  name=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
  if ! _known_module "$name"; then
    err "Unknown module '$name' ('fastfetch --list-modules' prints them all)"
    return 1
  fi
  local pos; pos=$(get_default_pos "$name")
  if [ "$name" = "title" ]; then
    if [ "$(module_exists separator)" -eq 0 ]; then
      jq_apply '.modules = (["title", "separator"] + .modules)'
    else
      jq_apply '.modules = (["title"] + .modules)'
    fi
  elif [ "$name" = "colors" ]; then
    if [ "$(module_exists break)" -eq 0 ] && [ "$(jq_read '(.modules // []) | length' "$CONFIG_FILE")" -gt 0 ]; then
      jq_apply '.modules += ["break", "colors"]'
    else
      jq_apply '.modules += ["colors"]'
    fi
  elif [ "$pos" -ge 0 ]; then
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

# Custom static label module (e.g. ff module custom "Quote" "Stay curious")
add_custom_module() {
  local key="${1:-}" fmt="${2:-}"
  if [ -z "$key" ] || [ -z "$fmt" ]; then
    echo "Usage: ff module custom <label> <text>"
    return 1
  fi
  jq_apply --arg k "$key" --arg f "$fmt" '.modules += [{type: "custom", key: $k, format: $f}]'
  ok "Added custom module '$key' -> '$fmt'"
}

# Dynamic shell-command module (e.g. ff module cmd "Git" "git rev-parse --abbrev-ref HEAD 2>/dev/null || echo none")
add_command_module() {
  local key="${1:-}" cmd_text="${2:-}"
  if [ -z "$key" ] || [ -z "$cmd_text" ]; then
    echo "Usage: ff module cmd <label> \"<shell-command>\""
    return 1
  fi
  jq_apply --arg k "$key" --arg t "$cmd_text" '.modules += [{type: "command", key: $k, text: $t}]'
  ok "Added dynamic command module '$key'"
}

# Direct JSONC dot-path getter / setter with automatic undo snapshot
get_config_path() {
  local path="${1:-.}"
  jq_read -r "$(_jq_path_expr "$path")" "$CONFIG_FILE"
}

set_config_path() {
  local path="${1:-}" val="${2:-}" expr="" rc=1
  if [ -z "$path" ] || [ $# -lt 2 ]; then
    echo "Usage: ff set <dot.path> <value>"
    return 1
  fi
  expr=$(_jq_path_expr "$path")
  case "$val" in
    true|false|null)
      _jq_apply_raw --argjson v "$val" "$expr = \$v" && rc=0 ;;
    *)
      if [[ "$val" =~ ^-?[0-9]+$ ]]; then
        _jq_apply_raw --argjson v "$val" "$expr = \$v" && rc=0
        [ "$rc" -eq 0 ] || { _jq_apply_raw --arg v "$val" "$expr = \$v" && rc=0; }
      elif [[ "$val" =~ ^[\{\[] ]]; then
        # Object/array values must be valid JSON - report it instead of silently failing.
        _jq_apply_raw --argjson v "$val" "$expr = \$v" && rc=0
      else
        _jq_apply_raw --arg v "$val" "$expr = \$v" && rc=0
      fi ;;
  esac
  if [ "$rc" -ne 0 ]; then
    err "Could not set $path (value is not valid JSON for this path)"
    return 1
  fi
  ok "Set $path = $val"
}

remove_module() {
  local name="${1:-}" cmod=""
  [ -z "$name" ] && return 0
  case "$name" in
    all|none|clear|empty|'*')
      clear_all_modules
      return 0 ;;
  esac
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  _heal_os_off
  if [ "$(module_exists "$name")" -eq 0 ]; then
    echo "Module '$name' not found (already removed)"
    return 0
  fi
  jq_apply --arg n "$name" '
    .modules = [.modules[] | select(if type == "string" then . != $n elif ($n == "os" and .type == "custom" and .key == "OS") then false else .type != $n end)] |
    if $n == "title" and (.modules | length) > 0 and ((.modules[0] | if type == "string" then . else .type end) == "separator") then
      .modules = .modules[1:]
    elif $n == "colors" and (.modules | length) > 0 and ((.modules[(.modules | length) - 1] | if type == "string" then . else .type end) == "break") then
      .modules = .modules[:(.modules | length) - 1]
    else . end |
    if ([.modules[] | select(if type == "string" then (. != "separator" and . != "break") else (.type != "separator" and .type != "break") end)] | length) == 0 then
      .modules = [] | .logo.printRemaining = true
    else . end
  '
  echo "Removed module: $name"
}

# Set a property, keeping booleans, null and integers as they are
set_module() {
  local name="$1" key="$2" value="$3" cmod=""
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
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
  local name="${1:-}" cmod=""
  [ -z "$name" ] && return 0
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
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
  local name="${1:-}" new_pos="${2:-}" cmod=""
  [ -z "$name" ] || [ -z "$new_pos" ] && return 0
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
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
  local name="$1" cmod=""
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  if [ "$(module_exists "$name")" -gt 0 ]; then
    remove_module "$name"
  else
    add_module "$name"
  fi
}

# Shorthand Module Setters (e.g. `ff cpu "butt"`, `ff os off`, `ff colors off`)
_canonical_module() {
  local raw="${1:-}"
  [ -z "$raw" ] && return 1
  if [[ "$raw" =~ [A-Z] ]]; then
    raw=$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')
  fi
  local norm="${raw//[ _-]/}"
  case "$norm" in
    os|osname|distro)              printf 'os'; return 0 ;;
    title|header|user|username|hostname|userhost) printf 'title'; return 0 ;;
    separator|sep|line|underline|rule|hr) printf 'separator'; return 0 ;;
    ram|mem|memory)                printf 'memory'; return 0 ;;
    pkgs|pkg|packages)             printf 'packages'; return 0 ;;
    term|terminal)                 printf 'terminal'; return 0 ;;
    termfont|terminalfont)         printf 'terminalfont'; return 0 ;;
    termsize|terminalsize)         printf 'terminalsize'; return 0 ;;
    termtheme|terminaltheme)       printf 'terminaltheme'; return 0 ;;
    ip|lan|localip)                printf 'localip'; return 0 ;;
    pubip|wan|publicip)            printf 'publicip'; return 0 ;;
    bat|batt|battery)              printf 'battery'; return 0 ;;
    power|ac|poweradapter)         printf 'poweradapter'; return 0 ;;
    res|resolution|monitor|monitors|display) printf 'display'; return 0 ;;
    proc|procs|processes)          printf 'processes'; return 0 ;;
    load|loadavg)                  printf 'loadavg'; return 0 ;;
    audio|vol|volume|sound)        printf 'sound'; return 0 ;;
    bt|bluetooth)                  printf 'bluetooth'; return 0 ;;
    net|netio)                     printf 'netio'; return 0 ;;
    init|initsystem)               printf 'initsystem'; return 0 ;;
    mobo|motherboard|board)        printf 'board'; return 0 ;;
    music|song|player)             printf 'player'; return 0 ;;
    colors|colorblocks|palette|blocks) printf 'colors'; return 0 ;;
    break|spacer|blank|newline)    printf 'break'; return 0 ;;
    all|every|everything|logoonly) printf 'all'; return 0 ;;
    host|bios|bootmgr|chassis|kernel|uptime|shell|brightness|lm|de|wm|wmtheme|theme|icons|font|cursor|cpu|cpuusage|gpu|swap|disk|diskio|physicaldisk|physicalmemory|btrfs|zpool|media|dns|wifi|datetime|locale|vulkan|opengl|opencl|users|bluetoothradio|camera|gamepad|weather|wallpaper)
      printf '%s' "$norm"; return 0 ;;
    *) return 1 ;;
  esac
}

set_module_text() {
  local name="$1" val="$2"
  if [ "$name" = "os" ]; then
    set_osname "$val"
    return $?
  fi
  if [ "$(module_exists "$name")" -eq 0 ]; then
    add_module "$name" >/dev/null 2>&1 || true
  fi
  local prop="format"
  if [ "$name" = "separator" ]; then
    prop="string"
  elif [ "$name" = "colors" ]; then
    prop="symbol"
    local vlow
    vlow=$(printf '%s' "$val" | tr '[:upper:]' '[:lower:]')
    case "$vlow" in
      block|background|circle|diamond|triangle|star) val="$vlow" ;;
      *) echo "Tip: valid color block symbols are: block, circle, diamond, triangle, star, background"; val="block" ;;
    esac
  fi
  local is_string=""
  is_string=$(jq_read -r --arg n "$name" '[.modules[] | select(type == "string" and . == $n)] | length' "$CONFIG_FILE")
  if [ "$is_string" -gt 0 ]; then
    jq_apply --arg n "$name" --arg k "$prop" --arg v "$val" '
      (.modules | to_entries[] | select(.value == $n)) as $e |
      .modules[$e.key] = {type: $n, ($k): $v}
    '
  else
    jq_apply --arg n "$name" --arg k "$prop" --arg v "$val" \
      '(.modules[] | select(type == "object" and .type == $n))[$k] = $v'
  fi
  echo "Set $name -> $val  (run 'ff $name auto' to restore default)"
}

quick_module_cmd() {
  local mod="$1"; shift
  # Support unquoted two-word module names like `ff terminal font off` or `ff os name off`
  if [ "$mod" = "terminal" ] && [ $# -ge 1 ]; then
    case "${1:-}" in
      font)  mod="terminalfont"; shift ;;
      size)  mod="terminalsize"; shift ;;
      theme) mod="terminaltheme"; shift ;;
    esac
  elif [ "$mod" = "os" ] && [ "${1:-}" = "name" ] && [ $# -ge 2 ]; then
    shift
  fi

  if [ $# -eq 0 ]; then
    if [ "$mod" = "os" ]; then
      echo "Current OS name: $(get_osname)"
      echo "Tip: ff os \"custom text\"  |  ff os auto  |  ff os off"
      return 0
    fi
    if [ "$(module_exists "$mod")" -gt 0 ]; then
      echo "Current '$mod' module:"
      show_module "$mod"
      echo "Tip: ff $mod \"custom text\"  |  ff $mod auto  |  ff $mod off"
    else
      echo "Module '$mod' is currently disabled."
      echo "Tip: ff $mod on  |  ff $mod \"custom text\""
    fi
    return 0
  fi

  if [ $# -eq 1 ]; then
    local act_low
    act_low=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    case "$act_low" in
      auto|reset|default)
        if [ "$mod" = "os" ]; then
          set_osname auto
        elif [ "$(module_exists "$mod")" -gt 0 ]; then
          reset_module "$mod"
        else
          add_module "$mod"
        fi
        return 0 ;;
      off|hide|disable|remove|rm|none)
        remove_module "$mod"
        return 0 ;;
      on|show|enable|add)
        if [ "$mod" = "os" ]; then
          set_osname on
        else
          add_module "$mod"
        fi
        return 0 ;;
      toggle)
        toggle_module "$mod"
        return 0 ;;
    esac
  fi

  if [ "$mod" = "os" ]; then
    set_osname "$*"
    return $?
  fi
  set_module_text "$mod" "$*"
}

# YouTube
YT_INDEX_FILE="$CONFIG_DIR/.yt_index"
YT_HIST_FILE="$CONFIG_DIR/.yt_history"
YT_COOKIE_CFG="$CONFIG_DIR/.yt_cookies"
YT_COOKIE_AUTO="$CONFIG_DIR/.yt_cookies_auto"
YT_LOCAL_BIN="$CONFIG_DIR/.bin/yt-dlp"

_yt_find_bin() {
  if [ -x "$YT_LOCAL_BIN" ]; then
    echo "$YT_LOCAL_BIN"
    return 0
  elif command -v yt-dlp &>/dev/null; then
    echo "yt-dlp"
    return 0
  elif command -v youtube-dl &>/dev/null; then
    echo "youtube-dl"
    return 0
  fi
  return 1
}

_yt_is_ytdlp() {
  [[ "${1:-}" == *yt-dlp* ]]
}

# Auto-download latest official standalone yt-dlp into ~/.config/fastfetch/.bin/yt-dlp
# when distro yt-dlp is missing or outdated and blocked by YouTube player API changes.
_yt_bootstrap_latest_bin() {
  local channel="${1:-latest}"
  local repo="yt-dlp/yt-dlp"
  [ "$channel" = "nightly" ] && repo="yt-dlp/yt-dlp-nightly-builds"
  mkdir -p "$CONFIG_DIR/.bin"
  local arch="" url="https://github.com/${repo}/releases/latest/download/yt-dlp"
  arch=$(uname -m 2>/dev/null || echo "")
  local os_s=""
  os_s=$(uname -s 2>/dev/null || echo "Linux")
  if [ "$os_s" = "Darwin" ]; then
    url="https://github.com/${repo}/releases/latest/download/yt-dlp_macos"
  elif [ "$arch" = "x86_64" ] || [ "$arch" = "amd64" ]; then
    url="https://github.com/${repo}/releases/latest/download/yt-dlp_linux"
  elif [ "$arch" = "aarch64" ] || [ "$arch" = "arm64" ]; then
    url="https://github.com/${repo}/releases/latest/download/yt-dlp_linux_aarch64"
  fi
  echo "Updating local yt-dlp extractor ($channel)..."
  local tmp_bin="$YT_LOCAL_BIN.tmp.$$"
  if curl -fsSL --connect-timeout 8 --max-time 45 "$url" -o "$tmp_bin" 2>/dev/null && [ -s "$tmp_bin" ]; then
    chmod +x "$tmp_bin" 2>/dev/null || true
    mv -f "$tmp_bin" "$YT_LOCAL_BIN"
    "$YT_LOCAL_BIN" --rm-cache-dir >/dev/null 2>&1 || true
    return 0
  fi
  rm -f "$tmp_bin" 2>/dev/null || true
  return 1
}

_YT_RT_ARGS=()
_yt_populate_runtime_args() {
  local bin="${1:-yt-dlp}"
  _YT_RT_ARGS=()
  _yt_is_ytdlp "$bin" || return 0
  local help_txt=""
  help_txt=$("$bin" --help 2>/dev/null || true)
  if printf '%s' "$help_txt" | grep -q -- '--remote-components'; then
    _YT_RT_ARGS+=(--remote-components "ejs:github")
  fi
  if printf '%s' "$help_txt" | grep -q -- '--js-runtimes'; then
    local js_rt=""
    if command -v deno &>/dev/null; then
      js_rt="deno"
    elif command -v node &>/dev/null; then
      js_rt="node"
    elif command -v nodejs &>/dev/null; then
      js_rt="node:$(command -v nodejs)"
    elif command -v bun &>/dev/null; then
      js_rt="bun"
    elif command -v qjs &>/dev/null; then
      js_rt="quickjs"
    fi
    [ -n "$js_rt" ] && _YT_RT_ARGS+=(--js-runtimes "$js_rt")
  fi
}

# Detect installed browser cookie stores (supports native, Flatpak, Snap, Zen, LibreWolf, Floorp, Firefox, Brave, Chrome, Chromium, Vivaldi, Edge)
_yt_list_browser_cookie_specs() {
  local -a specs=()
  local seen="|"
  _add_spec() {
    local s="$1"
    [[ "$seen" == *"|$s|"* ]] && return 0
    seen+="${s}|"
    specs+=("$s")
  }

  # 1. User-configured or previously verified working browser spec first
  if [ -n "${FF_YT_BROWSER:-}" ]; then
    _add_spec "$FF_YT_BROWSER"
  fi
  if [ -f "$YT_COOKIE_CFG" ]; then
    local cfg_s=""
    IFS= read -r cfg_s < "$YT_COOKIE_CFG" 2>/dev/null || true
    [ -n "$cfg_s" ] && [[ "$cfg_s" != file:* ]] && _add_spec "$cfg_s"
  fi
  if [ -f "$YT_COOKIE_AUTO" ]; then
    local auto_s=""
    IFS= read -r auto_s < "$YT_COOKIE_AUTO" 2>/dev/null || true
    [ -n "$auto_s" ] && _add_spec "$auto_s"
  fi

  # 2. Scan existing browser profile directories on disk (Linux + macOS + Flatpak + Snap)
  [ -d "$HOME/.mozilla/firefox" ] && _add_spec "firefox"
  [ -d "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox" ] && _add_spec "firefox:$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox"
  [ -d "$HOME/snap/firefox/common/.mozilla/firefox" ] && _add_spec "firefox:$HOME/snap/firefox/common/.mozilla/firefox"
  [ -d "$HOME/.zen" ] && _add_spec "firefox:$HOME/.zen"
  [ -d "$HOME/.var/app/app.zen_browser.zen/.zen" ] && _add_spec "firefox:$HOME/.var/app/app.zen_browser.zen/.zen"
  [ -d "$HOME/.librewolf" ] && _add_spec "firefox:$HOME/.librewolf"
  [ -d "$HOME/.var/app/io.gitlab.librewolf-community/.librewolf" ] && _add_spec "firefox:$HOME/.var/app/io.gitlab.librewolf-community/.librewolf"
  [ -d "$HOME/.floorp" ] && _add_spec "firefox:$HOME/.floorp"
  [ -d "$HOME/.waterfox" ] && _add_spec "firefox:$HOME/.waterfox"
  [ -d "$HOME/.config/BraveSoftware/Brave-Browser" ] && _add_spec "brave"
  [ -d "$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser" ] && _add_spec "brave:$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser"
  [ -d "$HOME/.config/chromium" ] && _add_spec "chromium"
  [ -d "$HOME/.var/app/org.chromium.Chromium/config/chromium" ] && _add_spec "chromium:$HOME/.var/app/org.chromium.Chromium/config/chromium"
  [ -d "$HOME/snap/chromium/common/chromium" ] && _add_spec "chromium:$HOME/snap/chromium/common/chromium"
  [ -d "$HOME/.config/google-chrome" ] && _add_spec "chrome"
  [ -d "$HOME/.var/app/com.google.Chrome/config/google-chrome" ] && _add_spec "chrome:$HOME/.var/app/com.google.Chrome/config/google-chrome"
  [ -d "$HOME/.config/vivaldi" ] && _add_spec "vivaldi"
  [ -d "$HOME/.config/microsoft-edge" ] && _add_spec "edge"
  [ -d "$HOME/.config/opera" ] && _add_spec "opera"
  # macOS paths
  [ -d "$HOME/Library/Application Support/Firefox" ] && _add_spec "firefox"
  [ -d "$HOME/Library/Application Support/Zen" ] && _add_spec "firefox:$HOME/Library/Application Support/Zen"
  [ -d "$HOME/Library/Application Support/BraveSoftware/Brave-Browser" ] && _add_spec "brave"
  [ -d "$HOME/Library/Application Support/Google/Chrome" ] && _add_spec "chrome"
  [ -d "$HOME/Library/Application Support/Chromium" ] && _add_spec "chromium"

  local sp=""
  for sp in "${specs[@]}"; do
    printf '%s\n' "$sp"
  done
}

_yt_get_cookie_file() {
  if [ -n "${FF_YT_COOKIES:-}" ] && [ -s "$FF_YT_COOKIES" ]; then
    printf '%s' "$FF_YT_COOKIES"
    return 0
  fi
  if [ -f "$YT_COOKIE_CFG" ]; then
    local cfg_s=""
    IFS= read -r cfg_s < "$YT_COOKIE_CFG" 2>/dev/null || true
    if [[ "$cfg_s" == file:* ]]; then
      local cf="${cfg_s#file:}"
      [ -s "$cf" ] && { printf '%s' "$cf"; return 0; }
    elif [ -s "$cfg_s" ]; then
      printf '%s' "$cfg_s"
      return 0
    fi
  fi
  if [ -s "$CONFIG_DIR/cookies.txt" ]; then
    printf '%s' "$CONFIG_DIR/cookies.txt"
    return 0
  fi
  return 1
}

manage_youtube_cookies() {
  local sub="${1:-}"
  case "$sub" in
    ""|status|detect)
      echo "YouTube Authentication & Cookie Status:"
      local cf=""
      if cf=$(_yt_get_cookie_file); then
        echo "  Active cookie file: $cf"
      fi
      if [ -f "$YT_COOKIE_CFG" ]; then
        echo "  Configured source:  $(cat "$YT_COOKIE_CFG" 2>/dev/null)"
      elif [ -f "$YT_COOKIE_AUTO" ]; then
        echo "  Auto-detected:      $(cat "$YT_COOKIE_AUTO" 2>/dev/null)"
      fi
      local -a bspecs=()
      local bs=""
      while IFS= read -r bs; do
        [ -n "$bs" ] && bspecs+=("$bs")
      done < <(_yt_list_browser_cookie_specs)
      if [ "${#bspecs[@]}" -gt 0 ]; then
        echo "  Detected browsers:  ${bspecs[*]}"
      else
        echo "  Detected browsers:  (none in standard paths)"
      fi
      echo ""
      echo "Usage:"
      echo "  ff youtube cookies <firefox|brave|chrome|chromium|zen|librewolf|vivaldi|edge>"
      echo "  ff youtube cookies /path/to/cookies.txt"
      echo "  ff youtube cookies auto      (auto-detect browser cookies & player bypass)"
      return 0 ;;
    auto|reset|clear)
      rm -f "$YT_COOKIE_CFG" "$YT_COOKIE_AUTO" 2>/dev/null || true
      echo "Reset YouTube cookies to automatic detection."
      return 0 ;;
    *)
      mkdir -p "$CONFIG_DIR"
      if [ -f "$sub" ]; then
        local abs_c=""
        abs_c=$(cd "$(dirname "$sub")" 2>/dev/null && pwd)/$(basename "$sub")
        printf 'file:%s\n' "$abs_c" > "$YT_COOKIE_CFG"
        echo "Saved YouTube cookies.txt file -> $abs_c"
      else
        local norm_b="$sub"
        case "$sub" in
          firefox)
            if [ ! -d "$HOME/.mozilla/firefox" ] && [ ! -d "$HOME/Library/Application Support/Firefox" ]; then
              if [ -d "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox" ]; then
                norm_b="firefox:$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox"
              elif [ -d "$HOME/snap/firefox/common/.mozilla/firefox" ]; then
                norm_b="firefox:$HOME/snap/firefox/common/.mozilla/firefox"
              fi
            fi ;;
          zen)
            if [ -d "$HOME/.zen" ]; then norm_b="firefox:$HOME/.zen"
            elif [ -d "$HOME/.var/app/app.zen_browser.zen/.zen" ]; then norm_b="firefox:$HOME/.var/app/app.zen_browser.zen/.zen"
            elif [ -d "$HOME/Library/Application Support/Zen" ]; then norm_b="firefox:$HOME/Library/Application Support/Zen"
            fi ;;
          librewolf)
            if [ -d "$HOME/.librewolf" ]; then norm_b="firefox:$HOME/.librewolf"
            elif [ -d "$HOME/.var/app/io.gitlab.librewolf-community/.librewolf" ]; then norm_b="firefox:$HOME/.var/app/io.gitlab.librewolf-community/.librewolf"
            fi ;;
          floorp) [ -d "$HOME/.floorp" ] && norm_b="firefox:$HOME/.floorp" ;;
          waterfox) [ -d "$HOME/.waterfox" ] && norm_b="firefox:$HOME/.waterfox" ;;
          brave)
            if [ ! -d "$HOME/.config/BraveSoftware/Brave-Browser" ] && [ -d "$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser" ]; then
              norm_b="brave:$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser"
            fi ;;
          chrome)
            if [ ! -d "$HOME/.config/google-chrome" ] && [ -d "$HOME/.var/app/com.google.Chrome/config/google-chrome" ]; then
              norm_b="chrome:$HOME/.var/app/com.google.Chrome/config/google-chrome"
            fi ;;
          chromium)
            if [ ! -d "$HOME/.config/chromium" ]; then
              if [ -d "$HOME/.var/app/org.chromium.Chromium/config/chromium" ]; then
                norm_b="chromium:$HOME/.var/app/org.chromium.Chromium/config/chromium"
              elif [ -d "$HOME/snap/chromium/common/chromium" ]; then
                norm_b="chromium:$HOME/snap/chromium/common/chromium"
              fi
            fi ;;
        esac
        printf '%s\n' "$norm_b" > "$YT_COOKIE_CFG"
        printf '%s\n' "$norm_b" > "$YT_COOKIE_AUTO"
        echo "Saved preferred YouTube cookie browser -> $norm_b"
      fi
      return 0 ;;
  esac
}

_yt_print_missing() {
  echo "Error: yt-dlp is required for 'ff youtube'."
  echo "Install it with one of:"
  echo "  Arch:   sudo pacman -S yt-dlp"
  echo "  Debian: sudo apt install yt-dlp"
  echo "  Fedora: sudo dnf install yt-dlp"
  echo "  macOS:  brew install yt-dlp"
  echo "  NixOS:  nix profile install nixpkgs#yt-dlp"
  echo "  pipx:   pipx install yt-dlp"
}

# Produce a clean, human-readable filename from a YouTube video title
_yt_safe_filename() {
  local raw="${1:-}" out=""
  out=$(printf '%s' "$raw" \
    | tr '\t\r\n' '   ' \
    | sed -e 's/[?*<>"]//g' \
          -e 's/[\/\\:|]/-/g' \
          -e 's/[[:cntrl:]]//g' \
          -e 's/  */ /g' \
          -e 's/^[. -]*//' \
          -e 's/[. -]*$//' \
    | cut -c1-72 \
    | sed -e 's/[. -]*$//')
  [ -z "$out" ] && out="YouTube Video"
  printf '%s' "$out"
}

_yt_index_lookup() {
  local want_id="${1:-}" iid="" ifile="" ititle="" ichan="" idur=""
  [ -n "$want_id" ] && [ -f "$YT_INDEX_FILE" ] || return 1
  while IFS=$'\t' read -r iid ifile ititle ichan idur; do
    if [ "$iid" = "$want_id" ] && [ -n "$ifile" ] && [ -s "$LOGOS_DIR/$ifile" ]; then
      printf '%s' "$LOGOS_DIR/$ifile"
      return 0
    fi
  done < "$YT_INDEX_FILE"
  return 1
}

_yt_index_save() {
  local vid_id="$1" fname="$2" title="$3" chan="${4:-}" dur="${5:-}"
  mkdir -p "$CONFIG_DIR"
  local clean_t="" clean_c="" clean_d=""
  clean_t=$(printf '%s' "$title" | tr '\t\r\n' '   ')
  clean_c=$(printf '%s' "$chan"  | tr '\t\r\n' '   ')
  clean_d=$(printf '%s' "$dur"   | tr '\t\r\n' '   ')
  local tmp="$CONFIG_DIR/.yt_index.tmp.$$"
  {
    printf '%s\t%s\t%s\t%s\t%s\n' "$vid_id" "$fname" "$clean_t" "$clean_c" "$clean_d"
    if [ -f "${YT_INDEX_FILE:-}" ]; then
      local iid="" rest=""
      while IFS=$'\t' read -r iid rest; do
        [ -n "$iid" ] && [ "$iid" != "$vid_id" ] && printf '%s\t%s\n' "$iid" "$rest"
      done < "$YT_INDEX_FILE"
    fi
  } > "$tmp" 2>/dev/null && mv -f "$tmp" "$YT_INDEX_FILE" || rm -f "$tmp"
}

_yt_hist_save() {
  local q="${1:-}"
  [ -z "$q" ] && return 0
  mkdir -p "$CONFIG_DIR"
  local tmp="$CONFIG_DIR/.yt_hist.tmp.$$"
  {
    printf '%s\n' "$q"
    if [ -f "$YT_HIST_FILE" ]; then
      grep -Fvx "$q" "$YT_HIST_FILE" 2>/dev/null | head -n 9 || true
    fi
  } > "$tmp" 2>/dev/null && mv -f "$tmp" "$YT_HIST_FILE" || rm -f "$tmp"
}

_yt_fmt_views() {
  local v="${1:-}"
  if ! is_numeric "$v"; then
    echo ""; return 0
  fi
  if [ "$v" -ge 1000000000 ]; then
    awk -v n="$v" 'BEGIN { printf "%.1fB", n/1000000000 }'
  elif [ "$v" -ge 1000000 ]; then
    awk -v n="$v" 'BEGIN { printf "%.1fM", n/1000000 }'
  elif [ "$v" -ge 1000 ]; then
    awk -v n="$v" 'BEGIN { printf "%.1fK", n/1000 }'
  else
    printf '%s' "$v"
  fi
}

_yt_fmt_dur() {
  local ds="${1:-}" sec="${2:-}"
  if [ -n "$ds" ] && [ "$ds" != "NA" ] && [ "$ds" != "None" ] && [ "$ds" != "null" ]; then
    printf '%s' "$ds"
    return 0
  fi
  sec="${sec%%.*}"
  if is_numeric "${sec:-}" && [ "$sec" -gt 0 ]; then
    local h=$(( sec / 3600 )) m=$(( (sec % 3600) / 60 )) s=$(( sec % 60 ))
    if [ "$h" -gt 0 ]; then
      printf '%d:%02d:%02d' "$h" "$m" "$s"
    else
      printf '%d:%02d' "$m" "$s"
    fi
    return 0
  fi
  echo "live"
}

_yt_preview_thumbnail() {
  local vid_id="$1" vid_title="$2"
  local tmp_jpg=""
  tmp_jpg=$(mktemp "${TMPDIR:-/tmp}/ff-yt-thumb.XXXXXX.jpg" 2>/dev/null || echo "${TMPDIR:-/tmp}/ff-yt-thumb-$$.jpg")
  CLEANUP_FILES+=("$tmp_jpg")
  _cursor_show
  printf '\033[2J\033[H'
  echo -e "${C_CYAN_B}${C_BOLD}Thumbnail Preview:${C_RST} ${C_WHITE}${vid_title}${C_RST}"
  echo -e "${C_DIM}Fetching thumbnail...${C_RST}"
  if curl -fsSL --connect-timeout 6 --max-time 12 "https://i.ytimg.com/vi/${vid_id}/hqdefault.jpg" -o "$tmp_jpg" 2>/dev/null && [ -s "$tmp_jpg" ]; then
    printf '\033[2J\033[H'
    echo -e "${C_CYAN_B}${C_BOLD}${vid_title}${C_RST}"
    echo ""
    if in_kitty && has_kitten; then
      kitten icat --align left --place "48x18@2x3" "$tmp_jpg" 2>/dev/null || true
      printf '\033[22;1H'
    elif command -v chafa &>/dev/null; then
      chafa --size=56x20 "$tmp_jpg" 2>/dev/null || true
      echo ""
    else
      echo -e "${C_YELLOW}Install chafa or use Kitty/Ghostty to preview thumbnails.${C_RST}"
    fi
  else
    echo -e "${C_RED}Could not download thumbnail.${C_RST}"
  fi
  rm -f "$tmp_jpg" 2>/dev/null || true
  echo -e "  ${C_DIM}Press any key to return...${C_RST}"
  _read_key
}

_yt_suggest_fetch() {
  local q="${1:-}"
  [ -z "$q" ] && return 0
  command -v curl &>/dev/null || return 0
  local enc="" raw=""
  enc=$(_url_encode "$q")
  raw=$(curl -fsSL --connect-timeout 2 --max-time 3 -A "Mozilla/5.0" \
    "https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&q=${enc}" 2>/dev/null || true)
  [ -n "$raw" ] || return 0
  if command -v python3 &>/dev/null; then
    python3 -c 'import json, sys
try:
    data = json.load(sys.stdin)
    if isinstance(data, list) and len(data) > 1 and isinstance(data[1], list):
        for s in data[1][:8]:
            if isinstance(s, str) and s.strip():
                print(s.strip())
except Exception:
    pass' <<< "$raw" 2>/dev/null || true
  elif command -v jq &>/dev/null; then
    printf '%s' "$raw" | jq -r '.[1][]? // empty' 2>/dev/null | head -n 8 || true
  fi
}

# Fast YouTube search via curl + ytInitialData JSON (~250ms, 5-10x faster than yt-dlp cold start)
_yt_fast_search() {
  local q="$1" lim="${2:-15}"
  command -v curl &>/dev/null && command -v python3 &>/dev/null || return 1
  local enc="" html=""
  enc=$(_url_encode "$q")
  html=$(curl -fsSL --connect-timeout 4 --max-time 8 -H "Accept-Language: en-US,en;q=0.9" \
    -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36" \
    "https://www.youtube.com/results?search_query=${enc}&sp=EgIQAQ%253D%253D" 2>/dev/null || true)
  [ -n "$html" ] || return 1
  python3 -c '
import json, re, sys

lim = max(1, int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 15)
html = sys.stdin.read()

m = re.search(r"(?:var\s+ytInitialData|window\[\x22ytInitialData\x22\])\s*=\s*(\{.*?\});\s*(?:</script>|var\s+)", html, re.S)
if not m:
    idx = html.find("ytInitialData")
    if idx < 0:
        sys.exit(1)
    brace = html.find("{", idx)
    if brace < 0:
        sys.exit(1)
    dec = json.JSONDecoder()
    data, _ = dec.raw_decode(html[brace:])
else:
    data = json.loads(m.group(1))

def text_of(obj):
    if not isinstance(obj, dict):
        return ""
    if "simpleText" in obj:
        return str(obj["simpleText"])
    if "runs" in obj and isinstance(obj["runs"], list):
        return "".join(str(r.get("text", "")) for r in obj["runs"] if isinstance(r, dict))
    return ""

seen = set()
results = []
stack = [data]
while stack and len(results) < lim:
    cur = stack.pop()
    if isinstance(cur, dict):
        vr = cur.get("videoRenderer")
        if isinstance(vr, dict):
            vid = str(vr.get("videoId") or "").strip()
            title = text_of(vr.get("title")).replace("\t", " ").replace("\n", " ").strip()
            chan = (text_of(vr.get("ownerText")) or text_of(vr.get("longBylineText")) or "YouTube").replace("\t", " ").strip()
            dur = (text_of(vr.get("lengthText")) or "").replace("\t", " ").strip()
            vw = (text_of(vr.get("shortViewCountText")) or text_of(vr.get("viewCountText")) or "").replace("\t", " ").replace(" views", "").replace(" view", "").strip()
            if vid and title and vid not in seen:
                seen.add(vid)
                results.append(f"{vid}\t{title}\t{chan}\t\t{dur}\t0\t{vw}")
            continue
        for v in reversed(list(cur.values())):
            if isinstance(v, (dict, list)):
                stack.append(v)
    elif isinstance(cur, list):
        for v in reversed(cur):
            if isinstance(v, (dict, list)):
                stack.append(v)

if not results:
    sys.exit(1)
for r in results:
    print(r)
' "$lim" <<< "$html"
}

# Fast single-video metadata extractor via curl (oEmbed + watch HTML videoDetails ~250ms)
_yt_fast_meta() {
  local url="$1"
  command -v curl &>/dev/null || return 1
  local vid_id="" title="" chan="" dur=""
  vid_id=$(printf '%s' "$url" | sed -nE 's/.*(v=|youtu\.be\/|shorts\/|live\/)([A-Za-z0-9_-]{11}).*/\2/p' | head -n 1)
  if command -v python3 &>/dev/null && [ -n "$vid_id" ]; then
    local html=""
    html=$(curl -fsSL --connect-timeout 3 --max-time 6 -H "Accept-Language: en-US,en;q=0.9" \
      -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36" \
      "https://www.youtube.com/watch?v=${vid_id}" 2>/dev/null || true)
    if [ -n "$html" ]; then
      IFS=$'\t' read -r title chan dur < <(python3 -c '
import json, re, sys
html = sys.stdin.read()
m = re.search(r"ytInitialPlayerResponse\s*=\s*(\{.*?\});", html, re.S)
if not m:
    idx = html.find("ytInitialPlayerResponse")
    if idx < 0: sys.exit(1)
    b = html.find("{", idx)
    if b < 0: sys.exit(1)
    data, _ = json.JSONDecoder().raw_decode(html[b:])
else:
    data = json.loads(m.group(1))
vd = data.get("videoDetails") or {}
t = str(vd.get("title") or "").replace("\t", " ").replace("\n", " ").strip()
c = str(vd.get("author") or "").replace("\t", " ").replace("\n", " ").strip()
sec_raw = str(vd.get("lengthSeconds") or "").strip()
dur = ""
if sec_raw.isdigit() and int(sec_raw) > 0:
    s = int(sec_raw)
    h, m2, s2 = s // 3600, (s % 3600) // 60, s % 60
    dur = f"{h}:{m2:02d}:{s2:02d}" if h > 0 else f"{m2}:{s2:02d}"
elif vd.get("isLiveContent"):
    dur = "live"
if not t:
    sys.exit(1)
print(f"{t}\t{c}\t{dur}")
' <<< "$html" 2>/dev/null || true)
    fi
  fi
  if [ -z "$title" ]; then
    local oembed=""
    oembed=$(curl -fsSL --connect-timeout 3 --max-time 5 "https://www.youtube.com/oembed?url=${url}&format=json" 2>/dev/null || true)
    if [ -n "$oembed" ]; then
      title=$(printf '%s' "$oembed" | jq -r '.title // ""' 2>/dev/null || true)
      chan=$(printf '%s' "$oembed" | jq -r '.author_name // ""' 2>/dev/null || true)
    fi
  fi
  [ -n "$title" ] || return 1
  printf '%s\t%s\t%s\t%s\n' "${vid_id:-yt}" "$title" "$chan" "$dur"
}

# Asks whether to include audio when a video is picked
# Sets _YT_MODAL_CHOICE to: "audio" | "muted" | "player" | "apply" | "cancel"
_YT_MODAL_CHOICE="cancel"
_tui_yt_audio_modal() {
  local vid_id="$1" vid_title="$2" vid_chan="$3" vid_dur="$4" vid_views="$5" is_cached="$6"
  local sel=0 count=6
  _YT_MODAL_CHOICE="cancel"
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    _term_dims
    local cols="$TERM_COLS"
    local mw=$(( cols - 4 ))
    [ "$mw" -gt 72 ] && mw=72
    [ "$mw" -lt 54 ] && mw=54
    local inner=$(( mw - 2 ))
    local bar_d="" bar_s=""
    bar_d=$(_dyn_bar "─" "$inner")
    bar_s=$(_dyn_bar "─" "$inner")

    local t1="$vid_title" t2=""
    local max_t=$(( inner - 4 ))
    if [ "${#t1}" -gt "$max_t" ]; then
      t2="${t1:$max_t:$max_t}"
      t1="${t1:0:$max_t}"
      [ "${#vid_title}" -gt $((max_t * 2)) ] && t2="${t2:0:$((max_t - 3))}..."
    fi
    local meta_str="${vid_chan:-YouTube}"
    [ -n "$vid_dur" ] && meta_str+="  |  ${vid_dur}"
    [ -n "$vid_views" ] && meta_str+="  |  ${vid_views} views"
    [ "${#meta_str}" -gt "$max_t" ] && meta_str="${meta_str:0:$((max_t - 3))}..."
    local cache_lbl="${C_YELLOW_B}Download <=480p MP4${C_RST}"
    [ "$is_cached" = "1" ] && cache_lbl="${C_GREEN_B}Already cached in logos folder (instant)${C_RST}"

    _frame_begin
    _frame_add ""
    _frame_add "${C_CYAN_B}╭${bar_d}╮${C_RST}"
    _f_dyn_center "$mw" "${C_CYAN_B}${C_BOLD}YouTube Video Logo & Playback${C_RST}"
    _frame_add "${C_CYAN_B}├${bar_s}┤${C_RST}"
    _f_dyn_row "$mw" "  ${C_WHITE}${C_BOLD}${t1}${C_RST}"
    [ -n "$t2" ] && _f_dyn_row "$mw" "  ${C_WHITE}${C_BOLD}${t2}${C_RST}"
    _f_dyn_row "$mw" "  ${C_DIM}${meta_str}${C_RST}"
    _f_dyn_row "$mw" "  ${C_DIM}Status:${C_RST} ${cache_lbl}"
    _frame_add "${C_CYAN_B}├${bar_s}┤${C_RST}"
    _f_dyn_row "$mw" "  ${C_YELLOW_B}${C_BOLD}Choose launch mode:${C_RST}"
    _f_dyn_row "$mw" ""

    local -a opts=(
      "Y|Video + Audio Loop (logo viewport + synced sound)|$C_GREEN_B"
      "N|Video Only / Muted (logo + OS title)|$C_CYAN_B"
      "P|Player Mode (hide all info + play video w/ Audio)|$C_GREEN_B"
      "S|Apply Only (set logo & OS title, run 'ff' later)|$C_YELLOW_B"
      "T|Preview Thumbnail & Sync Theme Palette|$C_MAGENTA_B"
      "0|Cancel (back to YouTube results)|$C_RED_B"
    )
    local oi=0 okey="" olbl="" ocol=""
    for ((oi=0; oi<count; oi++)); do
      IFS='|' read -r okey olbl ocol <<< "${opts[$oi]}"
      [ "${#olbl}" -gt $((inner - 9)) ] && olbl="${olbl:0:$((inner - 12))}..."
      _hit_add "$_FRAME_ROW" 1 "$mw" "opt:${oi}"
      if [ "$oi" -eq "$sel" ]; then
        _f_dyn_row "$mw" "${C_SEL_BG} ${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${ocol}${okey})${C_RST}${C_SEL_BG} ${C_WHITE}${C_BOLD}${olbl}${C_RST}"
      else
        _f_dyn_row "$mw" "   ${ocol}${okey})${C_RST} ${olbl}"
      fi
    done
    _f_dyn_row "$mw" ""
    _frame_add "${C_CYAN_B}╰${bar_d}╯${C_RST}"
    _frame_add "  ${C_DIM}[Y] Video+Audio  [N] Muted  [P] Player  [S] Apply  [T] Thumb+Theme  [Esc] Back${C_RST}"
    _frame_flush

    _read_key
    local pick=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            opt:*) sel="${_HIT_MATCH#opt:}"; pick="$sel" ;;
          esac
        fi ;;
      MOUSE_RIGHT|ESC|q|Q|0) _YT_MODAL_CHOICE="cancel"; return 0 ;;
      ENTER|SPACE) pick="$sel" ;;
      y|Y|1) pick="0" ;;
      n|N|2) pick="1" ;;
      p|P|3) pick="2" ;;
      s|S|4) pick="3" ;;
      t|T|5) pick="4" ;;
      *) continue ;;
    esac

    case "$pick" in
      0) _YT_MODAL_CHOICE="audio";     return 0 ;;
      1) _YT_MODAL_CHOICE="muted";     return 0 ;;
      2) _YT_MODAL_CHOICE="player";    return 0 ;;
      3) _YT_MODAL_CHOICE="apply";     return 0 ;;
      4) _yt_preview_thumbnail "$vid_id" "$vid_title"; [[ "$vid_id" != file:* ]] && sync_theme "yt:${vid_id}" >/dev/null 2>&1 || true; printf '\033[2J\033[H' ;;
      5) _YT_MODAL_CHOICE="cancel";    return 0 ;;
    esac
  done
}

# ff youtube search [query]
tui_youtube_search() {
  local yt_bin=""
  yt_bin=$(_yt_find_bin 2>/dev/null || true)

  local query="$*"
  local mode="search" limit=15 own_alt=0 sel=0 scroll=0 toast="" filter_txt=""
  local -a yt_ids=() yt_titles=() yt_chans=() yt_durs=() yt_views=() yt_cached=()
  local -a all_ids=() all_titles=() all_chans=() all_durs=() all_views=() all_cached=()

  _yt_sync_all_snapshot() {
    all_ids=("${yt_ids[@]+"${yt_ids[@]}"}")
    all_titles=("${yt_titles[@]+"${yt_titles[@]}"}")
    all_chans=("${yt_chans[@]+"${yt_chans[@]}"}")
    all_durs=("${yt_durs[@]+"${yt_durs[@]}"}")
    all_views=("${yt_views[@]+"${yt_views[@]}"}")
    all_cached=("${yt_cached[@]+"${yt_cached[@]}"}")
  }

  _yt_apply_list_filter() {
    local fq="${1:-}"
    filter_txt="$fq"
    if [ -z "$fq" ]; then
      yt_ids=("${all_ids[@]+"${all_ids[@]}"}")
      yt_titles=("${all_titles[@]+"${all_titles[@]}"}")
      yt_chans=("${all_chans[@]+"${all_chans[@]}"}")
      yt_durs=("${all_durs[@]+"${all_durs[@]}"}")
      yt_views=("${all_views[@]+"${all_views[@]}"}")
      yt_cached=("${all_cached[@]+"${all_cached[@]}"}")
      sel=0; scroll=0
      return 0
    fi
    local -a ranked_idx=()
    local line="" ri=""
    while IFS=$'\t' read -r ri _; do
      is_numeric "$ri" && ranked_idx+=("$ri")
    done < <(
      local idx=0
      for ((idx=0; idx<${#all_ids[@]}; idx++)); do
        printf '%d\t%s %s\n' "$idx" "${all_titles[$idx]}" "${all_chans[$idx]}"
      done | _fuzzy_rank "$fq" 0 2
    )
    if [ "${#ranked_idx[@]}" -eq 0 ]; then
      filter_txt=""
      toast="No fuzzy matches for '${fq}'"
      return 1
    fi
    yt_ids=(); yt_titles=(); yt_chans=(); yt_durs=(); yt_views=(); yt_cached=()
    for ri in "${ranked_idx[@]}"; do
      yt_ids+=("${all_ids[$ri]}")
      yt_titles+=("${all_titles[$ri]}")
      yt_chans+=("${all_chans[$ri]}")
      yt_durs+=("${all_durs[$ri]}")
      yt_views+=("${all_views[$ri]}")
      yt_cached+=("${all_cached[$ri]}")
    done
    sel=0; scroll=0
    return 0
  }

  _yt_load_cached_list() {
    yt_ids=(); yt_titles=(); yt_chans=(); yt_durs=(); yt_views=(); yt_cached=()
    filter_txt=""
    local iid="" ifile="" ititle="" ichan="" idur=""
    if [ -f "${YT_INDEX_FILE:-}" ]; then
      while IFS=$'\t' read -r iid ifile ititle ichan idur; do
        if [ -n "$ifile" ] && [ -s "$LOGOS_DIR/$ifile" ]; then
          yt_ids+=("${iid:-local}")
          yt_titles+=("${ititle:-${ifile%.*}}")
          yt_chans+=("${ichan:-Downloaded}")
          yt_durs+=("${idur:-}")
          yt_views+=("")
          yt_cached+=("1")
        fi
      done < "$YT_INDEX_FILE"
    fi
    shopt -s nullglob
    local vf="" vb="" found=0
    for vf in "$LOGOS_DIR"/*; do
      [ -f "$vf" ] && is_video_ext "$vf" || continue
      vb=$(basename "$vf")
      found=0
      if [ -f "$YT_INDEX_FILE" ] && grep -Fq $'\t'"$vb"$'\t' "$YT_INDEX_FILE" 2>/dev/null; then
        found=1
      fi
      if [ "$found" -eq 0 ]; then
        yt_ids+=("file:$vb")
        yt_titles+=("${vb%.*}")
        yt_chans+=("Local video")
        yt_durs+=("")
        yt_views+=("")
        yt_cached+=("1")
      fi
    done
    shopt -u nullglob
    _yt_sync_all_snapshot
    sel=0; scroll=0
  }

  _yt_delete_selected() {
    local idx="${1:-0}"
    [ "${#yt_ids[@]}" -gt 0 ] || return 0
    local del_vid="${yt_ids[$idx]}" del_title="${yt_titles[$idx]}" del_file=""
    if [[ "$del_vid" == file:* ]]; then
      del_file="$LOGOS_DIR/${del_vid#file:}"
    else
      del_file=$(_yt_index_lookup "$del_vid" 2>/dev/null | head -n1 || true)
      if [ -z "$del_file" ] || [ ! -f "$del_file" ]; then
        local safe_n=""
        safe_n=$(_yt_safe_filename "$del_title")
        [ -f "$LOGOS_DIR/${safe_n}.mp4" ] && del_file="$LOGOS_DIR/${safe_n}.mp4"
      fi
    fi
    if [ -n "$del_file" ] && [ -f "$del_file" ]; then
      remove_custom_logo "${del_file##*/}" >/dev/null 2>&1 || rm -f "$del_file" 2>/dev/null || true
      yt_cached[$idx]="0"
      toast="Deleted cached video: ${del_file##*/}"
      [ "$mode" = "cached" ] && { _yt_load_cached_list; printf '\033[2J\033[H'; }
    else
      toast="Video is not downloaded locally yet"
    fi
  }

  _yt_do_search() {
    local q="$1" lim="${2:-15}"
    [ -z "$q" ] && return 1
    filter_txt=""
    _yt_hist_save "$q"
    _cursor_hide
    _frame_begin
    _frame_add ""
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}YouTube Search${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _f_center "${C_YELLOW_B}Searching YouTube for:${C_RST}"
    local qdisp="$q"
    [ "${#qdisp}" -gt 48 ] && qdisp="${qdisp:0:45}..."
    _f_center "${C_WHITE}${C_BOLD}${qdisp}${C_RST}"
    _f_center "${C_DIM}(fast search for top ${lim} videos...)${C_RST}"
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    _frame_flush

    yt_ids=(); yt_titles=(); yt_chans=(); yt_durs=(); yt_views=(); yt_cached=()
    local is_url=0 search_target="ytsearch${lim}:${q}"
    if [[ "$q" =~ ^https?://(www\.|m\.)?(youtube\.com|youtu\.be)/ ]] || [[ "$q" =~ ^(www\.|m\.)?(youtube\.com|youtu\.be)/ ]]; then
      search_target="$q"
      is_url=1
    fi
    local raw=""
    if [ "$is_url" -eq 0 ]; then
      raw=$(_yt_fast_search "$q" "$lim" 2>/dev/null || true)
    fi
    if [ -z "$raw" ]; then
      if [ -z "$yt_bin" ]; then
        yt_bin=$(_yt_find_bin 2>/dev/null || true)
        if [ -z "$yt_bin" ]; then
          _yt_bootstrap_latest_bin >/dev/null 2>&1 || true
          yt_bin=$(_yt_find_bin 2>/dev/null || true)
        fi
      fi
      if [ -n "$yt_bin" ]; then
        if _yt_is_ytdlp "$yt_bin"; then
          raw=$("$yt_bin" --flat-playlist --no-warnings --skip-download \
            --print $'%(id)s\t%(title)s\t%(channel)s\t%(uploader)s\t%(duration_string)s\t%(duration)s\t%(view_count)s' \
            "$search_target" 2>/dev/null || true)
        else
          raw=$("$yt_bin" --flat-playlist --no-warnings --dump-json "$search_target" 2>/dev/null \
            | jq -r '[.id // "", .title // "", .channel // "", .uploader // "", .duration_string // "", (.duration // "" | tostring), (.view_count // "" | tostring)] | @tsv' 2>/dev/null || true)
        fi
      fi
    fi

    local rid="" rtitle="" rchan="" rupl="" rds="" rsec="" rvc="" ch="" dur="" vw="" cflag="" safe_n=""
    while IFS=$'\t' read -r rid rtitle rchan rupl rds rsec rvc; do
      [ -n "$rid" ] && [ -n "$rtitle" ] || continue
      ch="$rchan"
      { [ -z "$ch" ] || [ "$ch" = "NA" ] || [ "$ch" = "None" ]; } && ch="$rupl"
      { [ -z "$ch" ] || [ "$ch" = "NA" ] || [ "$ch" = "None" ]; } && ch="YouTube"
      dur=$(_yt_fmt_dur "$rds" "$rsec")
      vw="$rvc"
      is_numeric "${rvc:-}" && vw=$(_yt_fmt_views "$rvc")
      cflag="0"
      if _yt_index_lookup "$rid" >/dev/null 2>&1; then
        cflag="1"
      else
        safe_n=$(_yt_safe_filename "$rtitle")
        [ -s "$LOGOS_DIR/${safe_n}.mp4" ] && cflag="1"
      fi
      yt_ids+=("$rid")
      yt_titles+=("$rtitle")
      yt_chans+=("$ch")
      yt_durs+=("$dur")
      yt_views+=("$vw")
      yt_cached+=("$cflag")
    done <<< "$raw"

    _yt_sync_all_snapshot
    sel=0; scroll=0
    if [ "${#yt_ids[@]}" -eq 0 ]; then
      toast="No results found for '${q}' (check internet or yt-dlp)"
      return 1
    fi
    return 0
  }

  _yt_prompt_query() {
    local inp="" sug_sel=0 last_fetch_q="" last_edit_ms=0 dirty_sug=1
    local -a hist_pool=() cached_pool=() sug_labels=() sug_values=() sug_kinds=()
    local hline=""
    if [ -f "$YT_HIST_FILE" ]; then
      while IFS= read -r hline; do
        [ -n "$hline" ] && hist_pool+=("$hline")
      done < "$YT_HIST_FILE"
    fi
    if [ -f "${YT_INDEX_FILE:-}" ]; then
      local iid="" ifile="" ititle="" _rest=""
      while IFS=$'\t' read -r iid ifile ititle _rest; do
        if [ -n "$ititle" ] && [ -n "$ifile" ] && [ -s "$LOGOS_DIR/$ifile" ]; then
          cached_pool+=("${ititle}"$'\t'"https://www.youtube.com/watch?v=${iid}")
        fi
      done < "$YT_INDEX_FILE"
    fi

    _build_suggestions() {
      local qnow="$1" fetch_remote="${2:-0}"
      sug_labels=(); sug_values=(); sug_kinds=()
      local seen="|"
      # 1. Fuzzy matches from cached downloaded videos
      if [ "${#cached_pool[@]}" -gt 0 ]; then
        local ctitle="" curl_v=""
        while IFS=$'\t' read -r ctitle curl_v; do
          [ -n "$ctitle" ] || continue
          [[ "$seen" == *"|${ctitle}|"* ]] && continue
          seen+="${ctitle}|"
          sug_labels+=("$ctitle")
          sug_values+=("$curl_v")
          sug_kinds+=("cached")
        done < <(printf '%s\n' "${cached_pool[@]}" | _fuzzy_rank "$qnow" 4 1)
      fi
      # 2. Fuzzy matches from recent search history
      if [ "${#hist_pool[@]}" -gt 0 ]; then
        local hcand=""
        while IFS= read -r hcand; do
          [ -n "$hcand" ] || continue
          [[ "$seen" == *"|${hcand}|"* ]] && continue
          seen+="${hcand}|"
          sug_labels+=("$hcand")
          sug_values+=("$hcand")
          sug_kinds+=("history")
        done < <(printf '%s\n' "${hist_pool[@]}" | _fuzzy_rank "$qnow" 4 1)
      fi
      # 3. Live YouTube autocomplete suggestions (debounced)
      if [ "$fetch_remote" -eq 1 ] && [ "${#qnow}" -ge 2 ] && [[ "$qnow" != http* ]]; then
        last_fetch_q="$qnow"
        local rline=""
        while IFS= read -r rline; do
          [ -n "$rline" ] || continue
          [[ "$seen" == *"|${rline}|"* ]] && continue
          seen+="${rline}|"
          sug_labels+=("$rline")
          sug_values+=("$rline")
          sug_kinds+=("youtube")
        done < <(_yt_suggest_fetch "$qnow")
      fi
      [ "$sug_sel" -ge "${#sug_labels[@]}" ] && sug_sel=0
      [ "$sug_sel" -lt 0 ] && sug_sel=0
      return 0
    }

    _build_suggestions "" 0
    printf '\033[2J\033[H'
    while true; do
      _cursor_hide
      _term_dims
      local bw=$(( TERM_COLS - 4 ))
      [ "$bw" -gt 78 ] && bw=78
      [ "$bw" -lt 54 ] && bw=54
      local inner=$(( bw - 2 ))
      local bar_d="" bar_s=""
      bar_d=$(_dyn_bar "═" "$inner")
      bar_s=$(_dyn_bar "─" "$inner")

      if [ "$dirty_sug" -eq 1 ]; then
        local now_ms=0
        now_ms=$(_now_ms)
        if [ -z "$inp" ] || [ "$now_ms" -eq 0 ] || [ $((now_ms - last_edit_ms)) -ge 240 ]; then
          local do_rem=0
          [ -n "$inp" ] && [ "$inp" != "$last_fetch_q" ] && do_rem=1
          _build_suggestions "$inp" "$do_rem"
          dirty_sug=0
        fi
      fi

      _frame_begin
      _frame_add ""
      _frame_add "${C_CYAN_B}╔${bar_d}╗${C_RST}"
      _f_dyn_center "$bw" "${C_RED_B}${C_BOLD}▶${C_RST} ${C_CYAN_B}${C_BOLD}YouTube Search & Live Suggestions${C_RST}"
      _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"
      local inp_disp="$inp"
      local max_inp=$(( inner - 14 ))
      [ "${#inp_disp}" -gt "$max_inp" ] && inp_disp="...${inp_disp:$((${#inp_disp}-max_inp+3))}"
      _f_dyn_row "$bw" "  ${C_CYAN_B}▸ Query:${C_RST} ${C_WHITE}${C_BOLD}${inp_disp}${C_CYAN_B}█${C_RST}"
      _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"
      if [ "${#sug_labels[@]}" -eq 0 ]; then
        _f_dyn_row "$bw" "  ${C_DIM}Type to get live YouTube autocomplete + fuzzy library matches${C_RST}"
      else
        local si=0 max_s=8
        [ "${#sug_labels[@]}" -lt "$max_s" ] && max_s=${#sug_labels[@]}
        for ((si=0; si<max_s; si++)); do
          local s_k="${sug_kinds[$si]}" s_tag="" s_lbl="${sug_labels[$si]}"
          case "$s_k" in
            cached)  s_tag="${C_GREEN_B}[cached]${C_RST}" ;;
            history) s_tag="${C_YELLOW_B}[recent]${C_RST}" ;;
            *)       s_tag="${C_CYAN_B}[yt sug]${C_RST}" ;;
          esac
          local lmax=$(( inner - 16 ))
          [ "${#s_lbl}" -gt "$lmax" ] && s_lbl="${s_lbl:0:$((lmax - 3))}..."
          if [ "$si" -eq "$sug_sel" ] && [ -n "$inp" ]; then
            _f_dyn_row "$bw" "${C_SEL_BG} ${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${s_tag} ${C_WHITE}${C_BOLD}${s_lbl}${C_RST}"
          elif [ "$si" -eq "$sug_sel" ] && [ -z "$inp" ]; then
            _f_dyn_row "$bw" "${C_SEL_BG} ${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${s_tag} ${C_WHITE}${C_BOLD}${s_lbl}${C_RST}"
          else
            _f_dyn_row "$bw" "   ${s_tag} ${s_lbl}"
          fi
        done
      fi
      _frame_add "${C_CYAN_B}╚${bar_d}╝${C_RST}"
      _frame_add "  ${C_DIM}[Type] Live Suggest  [↑/↓] Pick  [Tab] Fill  [Enter] Search  [Esc] Cached/Back${C_RST}"
      _frame_flush

      local rk="" rk_rc=0
      IFS= read -rsn1 -t 0.14 rk </dev/tty 2>/dev/null || rk_rc=$?
      if [ "$rk_rc" -ne 0 ]; then
        if [ "$dirty_sug" -eq 1 ]; then
          continue
        fi
        continue
      fi
      case "$rk" in
        $'\033')
          local sq=""
          IFS= read -rsn2 -t 0.03 sq </dev/tty 2>/dev/null || sq=""
          case "$sq" in
            "[A") [ "${#sug_labels[@]}" -gt 0 ] && sug_sel=$(( (sug_sel - 1 + ${#sug_labels[@]}) % ${#sug_labels[@]} )) ;;
            "[B") [ "${#sug_labels[@]}" -gt 0 ] && sug_sel=$(( (sug_sel + 1) % ${#sug_labels[@]} )) ;;
            "")
              inp=""
              break ;;
          esac ;;
        ""|$'\n'|$'\r')
          if [ -z "$inp" ] && [ "${#sug_values[@]}" -gt 0 ]; then
            inp="${sug_values[$sug_sel]}"
          fi
          break ;;
        $'\t')
          if [ "${#sug_labels[@]}" -gt 0 ]; then
            if [ "${sug_kinds[$sug_sel]}" = "cached" ]; then
              inp="${sug_values[$sug_sel]}"
            else
              inp="${sug_labels[$sug_sel]}"
            fi
            last_edit_ms=$(_now_ms)
            dirty_sug=1
          fi ;;
        $'\x7f'|$'\x08')
          if [ -n "$inp" ]; then
            inp="${inp%?}"
            last_edit_ms=$(_now_ms)
            dirty_sug=1
          fi ;;
        *)
          if [[ "$rk" != [[:cntrl:]] ]]; then
            inp+="$rk"
            last_edit_ms=$(_now_ms)
            dirty_sug=1
          fi ;;
      esac
    done

    inp="${inp#"${inp%%[![:space:]]*}"}"
    inp="${inp%"${inp##*[![:space:]]}"}"
    if [ -n "$inp" ]; then
      query="$inp"
      mode="search"
      limit=15
      if [[ "$query" =~ ^https?://(www\.|m\.)?(youtube\.com|youtu\.be)/ ]] || [[ "$query" =~ ^(www\.|m\.)?(youtube\.com|youtu\.be)/ ]]; then
        _yt_do_search "$query" 1 || true
      else
        _yt_do_search "$query" "$limit" || true
      fi
    elif [ "${#yt_ids[@]}" -eq 0 ]; then
      mode="cached"
      _yt_load_cached_list
    fi
    printf '\033[2J\033[H'
  }

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  if [ -n "$query" ]; then
    _yt_do_search "$query" "$limit" || true
  else
    _yt_prompt_query
  fi

  while true; do
    _cursor_hide
    _term_dims
    local cols="$TERM_COLS" rows="$TERM_LINES"
    local bw=$(( cols - 2 ))
    [ "$bw" -gt 96 ] && bw=96
    [ "$bw" -lt 58 ] && bw=58
    local inner=$(( bw - 2 ))
    local bar_d="" bar_s=""
    bar_d=$(_dyn_bar "═" "$inner")
    bar_s=$(_dyn_bar "─" "$inner")

    local total=${#yt_ids[@]}
    local win=$(( rows - 12 ))
    [ "$win" -lt 6 ] && win=6
    [ "$win" -gt 16 ] && win=16
    [ "$total" -gt 0 ] && [ "$sel" -ge "$total" ] && sel=$((total - 1))
    [ "$sel" -lt 0 ] && sel=0
    if [ "$sel" -lt "$scroll" ]; then
      scroll="$sel"
    elif [ "$sel" -ge $((scroll + win)) ]; then
      scroll=$((sel - win + 1))
    fi
    [ "$scroll" -lt 0 ] && scroll=0

    local hdr_sub=""
    if [ "$mode" = "cached" ]; then
      hdr_sub="Downloaded & Local Videos (${total})"
    else
      local qshow="$query"
      [ "${#qshow}" -gt $((inner - 34)) ] && qshow="${qshow:0:$((inner - 37))}..."
      hdr_sub="Search: \"${qshow}\" (${total} results)"
    fi
    [ -n "$filter_txt" ] && hdr_sub+=" | Filter: ${filter_txt}"

    _frame_begin
    _frame_add "${C_CYAN_B}╔${bar_d}╗${C_RST}"
    _f_dyn_center "$bw" "${C_RED_B}${C_BOLD}▶${C_RST} ${C_CYAN_B}${C_BOLD}YouTube Video Browser${C_RST}  ${C_DIM}${hdr_sub}${C_RST}"
    _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"

    # Clickable toolbar row
    local tb_row="$_FRAME_ROW"
    _hit_add "$tb_row" 2 11  "act:search"
    _hit_add "$tb_row" 12 21 "act:filter"
    _hit_add "$tb_row" 22 30 "act:more"
    _hit_add "$tb_row" 31 41 "act:cached"
    _hit_add "$tb_row" 42 51 "act:thumb"
    _hit_add "$tb_row" 52 62 "act:player"
    _hit_add "$tb_row" 63 71 "act:delete"
    _hit_add "$tb_row" 72 "$bw" "act:quit"
    _f_dyn_row "$bw" "  ${C_GREEN_B}[S]${C_RST}Search ${C_CYAN_B}[F]${C_RST}Filter ${C_CYAN_B}[M]${C_RST}More ${C_YELLOW_B}[C]${C_RST}Cached ${C_MAGENTA_B}[T]${C_RST}Thumb ${C_GREEN_B}[P]${C_RST}Player ${C_RED_B}[D]${C_RST}Del ${C_RED_B}[Q]${C_RST}Back"
    _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"

    if [ "$total" -eq 0 ]; then
      _f_dyn_row "$bw" "  ${C_DIM}No videos listed yet. Press [S] or click Search to find YouTube videos!${C_RST}"
      local j=0
      for ((j=1; j<win; j++)); do
        _f_dyn_row "$bw" ""
      done
    else
      local end=$(( scroll + win - 1 ))
      [ "$end" -ge "$total" ] && end=$((total - 1))
      local i=0
      for ((i=scroll; i<=end; i++)); do
        local num=""
        printf -v num "%2d" $((i + 1))
        local dur_s="${yt_durs[$i]}"
        local vw_s="${yt_views[$i]}"
        local ctag=""
        [ "${yt_cached[$i]}" = "1" ] && ctag=" *"
        local right_meta=""
        [ -n "$dur_s" ] && right_meta="[${dur_s}]"
        [ -n "$vw_s" ] && right_meta="${right_meta:+$right_meta }${vw_s}"
        local rm_len=$(( ${#right_meta} + ${#ctag} ))
        local title_max=$(( inner - 10 - rm_len ))
        [ "$title_max" -lt 16 ] && title_max=16
        local tdisp="${yt_titles[$i]}"
        [ "${#tdisp}" -gt "$title_max" ] && tdisp="${tdisp:0:$((title_max - 3))}..."
        local tpad=$(( title_max - ${#tdisp} ))
        [ "$tpad" -lt 0 ] && tpad=0
        local sp=""
        printf -v sp '%*s' "$tpad" ""

        local ctag_col=""
        [ -n "$ctag" ] && ctag_col="${C_GREEN_B}★${C_RST}"

        _hit_add "$_FRAME_ROW" 1 "$bw" "vid:${i}"
        if [ "$i" -eq "$sel" ]; then
          _f_dyn_row "$bw" "${C_SEL_BG} ${C_CYAN_B}▸${C_RST}${C_SEL_BG}${C_GREEN_B}${num}${C_RST}${C_SEL_BG}) ${C_WHITE}${C_BOLD}${tdisp}${C_RST}${C_SEL_BG}${sp} ${C_YELLOW_B}${right_meta}${C_RST}${C_SEL_BG}${ctag_col}${C_RST}"
        else
          _f_dyn_row "$bw" "  ${C_GREEN_B}${num}${C_RST}) ${tdisp}${sp} ${C_DIM}${right_meta}${C_RST}${ctag_col}"
        fi
      done
      local shown=$(( end - scroll + 1 ))
      local j=0
      for ((j=shown; j<win; j++)); do
        _f_dyn_row "$bw" ""
      done
    fi

    _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"
    if [ "$total" -gt 0 ]; then
      local ft="${yt_titles[$sel]}"
      [ "${#ft}" -gt $((inner - 4)) ] && ft="${ft:0:$((inner - 7))}..."
      local fm="${yt_chans[$sel]}"
      [ -n "${yt_durs[$sel]}" ] && fm+="  |  ${yt_durs[$sel]}"
      [ -n "${yt_views[$sel]}" ] && fm+="  |  ${yt_views[$sel]} views"
      [ "${yt_cached[$sel]}" = "1" ] && fm+="  |  cached"
      [ "${#fm}" -gt $((inner - 4)) ] && fm="${fm:0:$((inner - 7))}..."
      _f_dyn_row "$bw" "  ${C_WHITE}${C_BOLD}${ft}${C_RST}"
      _f_dyn_row "$bw" "  ${C_DIM}${fm}${C_RST}"
    else
      _f_dyn_row "$bw" "  ${C_DIM}Tip: click any video or press Enter to choose audio and apply it as your logo.${C_RST}"
      _f_dyn_row "$bw" ""
    fi
    _frame_add "${C_CYAN_B}╚${bar_d}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Pick  [/ or s] Search  [f] Fuzzy Filter  [r] Reset  [c] Cached  [d] Del  [p] Player  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local pick_idx=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)
        [ "$total" -gt 0 ] && sel=$(( (sel - 1 + total) % total ))
        continue ;;
      DOWN|j|J|WHEEL_DOWN)
        [ "$total" -gt 0 ] && sel=$(( (sel + 1) % total ))
        continue ;;
      PGUP)
        [ "$total" -gt 0 ] && { sel=$((sel - win)); [ "$sel" -lt 0 ] && sel=0; }
        continue ;;
      PGDN)
        [ "$total" -gt 0 ] && { sel=$((sel + win)); [ "$sel" -ge "$total" ] && sel=$((total - 1)); }
        continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  [ "$total" -gt 0 ] && sel=$((total - 1)); continue ;;
      "/"|s|S)
        _yt_prompt_query
        continue ;;
      f|F)
        if [ "${#all_ids[@]}" -gt 0 ]; then
          _cursor_show
          local f_inp=""
          read -r -p "$(echo -e " ${C_CYAN_B}▸ Fuzzy filter results (empty to clear):${C_RST} ")" f_inp </dev/tty 2>/dev/null || f_inp=""
          _yt_apply_list_filter "$f_inp" || true
          printf '\033[2J\033[H'
        fi
        continue ;;
      r|R)
        if [ -n "$filter_txt" ]; then
          _yt_apply_list_filter "" || true
          toast="Cleared filter"
        fi
        continue ;;
      m|M)
        if [ "$mode" = "search" ] && [ -n "$query" ]; then
          limit=$((limit + 15))
          [ "$limit" -gt 60 ] && limit=60
          _yt_do_search "$query" "$limit" || true
          printf '\033[2J\033[H'
        else
          toast="Search for something first with [S]"
        fi
        continue ;;
      c|C|TAB)
        if [ "$mode" = "cached" ] && [ -n "$query" ]; then
          mode="search"
          _yt_do_search "$query" "$limit" || true
        else
          mode="cached"
          _yt_load_cached_list
          [ "${#yt_ids[@]}" -eq 0 ] && toast="No downloaded videos yet - press [S] to search!"
        fi
        printf '\033[2J\033[H'
        continue ;;
      p|P)
        local cur_mcount=0
        cur_mcount=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 0)
        if [ "$cur_mcount" -gt 0 ]; then
          clear_all_modules >/dev/null 2>&1 || true
          toast="Player Mode ON (all info hidden - pure video player!)"
        else
          apply_preset default >/dev/null 2>&1 || true
          toast="Player Mode OFF (restored default info modules)"
        fi
        continue ;;
      t|T)
        if [ "$total" -gt 0 ] && [[ "${yt_ids[$sel]}" != file:* ]]; then
          _yt_preview_thumbnail "${yt_ids[$sel]}" "${yt_titles[$sel]}"
          printf '\033[2J\033[H'
        else
          toast="No thumbnail available for this item"
        fi
        continue ;;
      d|D|DELETE)
        _yt_delete_selected "$sel"
        continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            vid:*)
              sel="${_HIT_MATCH#vid:}"
              pick_idx="$sel" ;;
            act:search) _yt_prompt_query; continue ;;
            act:filter)
              if [ "${#all_ids[@]}" -gt 0 ]; then
                _cursor_show
                local f_inp=""
                read -r -p "$(echo -e " ${C_CYAN_B}▸ Fuzzy filter results (empty to clear):${C_RST} ")" f_inp </dev/tty 2>/dev/null || f_inp=""
                _yt_apply_list_filter "$f_inp" || true
                printf '\033[2J\033[H'
              fi
              continue ;;
            act:more)
              if [ "$mode" = "search" ] && [ -n "$query" ]; then
                limit=$((limit + 15)); [ "$limit" -gt 60 ] && limit=60
                _yt_do_search "$query" "$limit" || true
                printf '\033[2J\033[H'
              fi
              continue ;;
            act:cached)
              mode="cached"; _yt_load_cached_list; printf '\033[2J\033[H'; continue ;;
            act:thumb)
              if [ "$total" -gt 0 ] && [[ "${yt_ids[$sel]}" != file:* ]]; then
                _yt_preview_thumbnail "${yt_ids[$sel]}" "${yt_titles[$sel]}"
                printf '\033[2J\033[H'
              fi
              continue ;;
            act:delete)
              _yt_delete_selected "$sel"
              continue ;;
            act:player)
              local cur_mcount=0
              cur_mcount=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 0)
              if [ "$cur_mcount" -gt 0 ]; then
                clear_all_modules >/dev/null 2>&1 || true
                toast="Player Mode ON (all info hidden - pure video player!)"
              else
                apply_preset default >/dev/null 2>&1 || true
                toast="Player Mode OFF (restored default info modules)"
              fi
              continue ;;
            act:quit) break ;;
          esac
        fi ;;
      MOUSE_RIGHT|q|Q|ESC) break ;;
      ENTER|SPACE)
        [ "$total" -gt 0 ] && pick_idx="$sel" ;;
      *) continue ;;
    esac

    if [ -n "$pick_idx" ] && [ "$pick_idx" -ge 0 ] && [ "$pick_idx" -lt "$total" ]; then
      local pid="${yt_ids[$pick_idx]}"
      local ptitle="${yt_titles[$pick_idx]}"
      local pchan="${yt_chans[$pick_idx]}"
      local pdur="${yt_durs[$pick_idx]}"
      local pviews="${yt_views[$pick_idx]}"
      local pcached="${yt_cached[$pick_idx]}"

      _tui_yt_audio_modal "$pid" "$ptitle" "$pchan" "$pdur" "$pviews" "$pcached"
      if [ "$_YT_MODAL_CHOICE" = "cancel" ]; then
        printf '\033[2J\033[H'
        continue
      fi
      if [ "$_YT_MODAL_CHOICE" = "player" ]; then
        clear_all_modules >/dev/null 2>&1 || true
        _YT_MODAL_CHOICE="audio"
      fi

      local -a yt_args=()
      if [[ "$pid" == file:* ]]; then
        local local_f="$LOGOS_DIR/${pid#file:}"
        if [ "$_YT_MODAL_CHOICE" = "apply" ]; then
          [ "$(module_exists os)" -gt 0 ] && { set_osname "$ptitle" >/dev/null 2>&1 || true; }
          set_logo "$local_f" >/dev/null 2>&1 || true
          toast="Applied '${ptitle}'! Run 'ff' or 'ff --audio' anytime."
          printf '\033[2J\033[H'
          continue
        fi
        _alt_leave; _cursor_show
        [ "$(module_exists os)" -gt 0 ] && set_osname "$ptitle"
        set_logo "$local_f"
        auto_logo_mode
        local prev_int=""
        prev_int=$(trap -p INT 2>/dev/null || true)
        trap ':' INT
        if [ "$_YT_MODAL_CHOICE" = "audio" ]; then
          auto_fit_and_run --audio || true
        else
          auto_fit_and_run || true
        fi
        if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        if [ "$own_alt" -eq 1 ]; then
          return 0
        else
          echo ""; _tui_pause; _alt_enter; printf '\033[2J\033[H'
        fi
        continue
      fi

      yt_args=("https://www.youtube.com/watch?v=${pid}" "--id" "$pid" "--title" "$ptitle" "--channel" "$pchan" "--duration" "$pdur")
      if [ "$_YT_MODAL_CHOICE" = "audio" ]; then
        yt_args+=(--audio)
      elif [ "$_YT_MODAL_CHOICE" = "muted" ]; then
        yt_args+=(--play)
      fi

      if [ "$_YT_MODAL_CHOICE" = "apply" ]; then
        _cursor_show
        printf '\033[2J\033[H'
        if set_youtube_logo "${yt_args[@]}"; then
          yt_cached[$pick_idx]="1"
          toast="Applied '${ptitle}'! Run 'ff' or 'ff --audio' to play."
        else
          toast="Failed to download video"
          _tui_pause
        fi
        printf '\033[2J\033[H'
      else
        _alt_leave; _cursor_show
        local prev_int=""
        prev_int=$(trap -p INT 2>/dev/null || true)
        trap ':' INT
        set_youtube_logo "${yt_args[@]}" || true
        if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        if [ "$own_alt" -eq 1 ]; then
          return 0
        else
          yt_cached[$pick_idx]="1"
          echo ""; _tui_pause; _alt_enter; printf '\033[2J\033[H'
        fi
      fi
    fi
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

# Resilient multi-stage YouTube downloader that automatically bypasses
# "Sign in to confirm you're not a bot" using:
#  1) Explicit cookie file / browser if configured
#  2) android_vr / tv_embedded / ios / mweb player clients (bypasses tv samsung / visionos bot gate)
#  3) Auto-detected installed browser cookies (Firefox, Zen, LibreWolf, Brave, Chrome, Chromium, Vivaldi, Edge across native/Flatpak/Snap)
#  4) Auto-bootstrapped latest standalone yt-dlp binary if the distro package is outdated
_yt_download_with_fallbacks() {
  local yt_bin="$1" fmt="$2" out_tpl="$3" url="$4" opt_browser="${5:-}" opt_cookie_file="${6:-}"
  local prog_fmt="best[height<=480][ext=mp4]/18/best[ext=mp4]/best"
  local err_log=""
  err_log=$(mktemp "${TMPDIR:-/tmp}/ff-yt-err.XXXXXX" 2>/dev/null || echo "${TMPDIR:-/tmp}/ff-yt-err-$$.log")
  CLEANUP_FILES+=("$err_log")
  local cache_cleared=0
  local -a speed_opts=()
  if _yt_is_ytdlp "$yt_bin"; then
    speed_opts+=(--concurrent-fragments 8 --no-mtime)
    if command -v aria2c &>/dev/null; then
      speed_opts+=(--downloader aria2c --downloader-args "aria2c:-x 8 -k 1M -q")
    fi
  fi

  _try_yt_dl_fmt() {
    local bin="$1" dl_fmt="$2"; shift 2
    rm -f "$out_tpl" "$out_tpl".* 2>/dev/null || true
    "$bin" --no-playlist --no-warnings "${speed_opts[@]+"${speed_opts[@]}"}" -f "$dl_fmt" --merge-output-format mp4 -o "$out_tpl" "$@" "$url" 2>"$err_log"
  }

  _try_auth_combos() {
    local bin="$1" a_flag="$2" a_val="$3"
    # 1. Standard invocation with auth
    if _try_yt_dl_fmt "$bin" "$fmt" "$a_flag" "$a_val"; then
      return 0
    fi
    # 2. On failure (e.g. HTTP 403 / SABR / stale cipher), clear cache & add EJS + JS runtime + IPv4
    if [ "$cache_cleared" -eq 0 ] && _yt_is_ytdlp "$bin"; then
      "$bin" --rm-cache-dir >/dev/null 2>&1 || true
      cache_cleared=1
    fi
    _yt_populate_runtime_args "$bin"
    local -a rt_opts=("${_YT_RT_ARGS[@]+"${_YT_RT_ARGS[@]}"}")
    if _yt_is_ytdlp "$bin"; then
      if _try_yt_dl_fmt "$bin" "$fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" "$a_flag" "$a_val" --extractor-args "youtube:player_client=web_embedded,web,tv"; then
        return 0
      fi
      if _try_yt_dl_fmt "$bin" "$fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" "$a_flag" "$a_val" --extractor-args "youtube:player_client=tv,mweb"; then
        return 0
      fi
      if _try_yt_dl_fmt "$bin" "$fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" "$a_flag" "$a_val"; then
        return 0
      fi
      # Progressive MP4 fallback (format 18 / progressive mp4 bypasses DASH/SABR 403)
      if _try_yt_dl_fmt "$bin" "$prog_fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" "$a_flag" "$a_val" --extractor-args "youtube:player_client=android_vr,tv_embedded,web_embedded,tv"; then
        return 0
      fi
    else
      if _try_yt_dl_fmt "$bin" "$prog_fmt" -4 "$a_flag" "$a_val"; then
        return 0
      fi
    fi
    return 1
  }

  _try_cookieless_combos() {
    local bin="$1"
    _yt_is_ytdlp "$bin" || return 1
    _yt_populate_runtime_args "$bin"
    local -a rt_opts=("${_YT_RT_ARGS[@]+"${_YT_RT_ARGS[@]}"}")
    if _try_yt_dl_fmt "$bin" "$fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" --extractor-args "youtube:player_client=android_vr,tv_embedded,ios,mweb"; then
      return 0
    fi
    if _try_yt_dl_fmt "$bin" "$prog_fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" --extractor-args "youtube:player_client=android_vr,tv_embedded,web_embedded,tv"; then
      return 0
    fi
    return 1
  }

  local cfile="${opt_cookie_file:-}"
  [ -z "$cfile" ] && cfile=$(_yt_get_cookie_file 2>/dev/null || true)

  local pref_b="${opt_browser:-}"
  if [ -z "$pref_b" ] && [ -n "${FF_YT_BROWSER:-}" ]; then
    pref_b="$FF_YT_BROWSER"
  fi
  if [ -z "$pref_b" ] && [ -f "$YT_COOKIE_CFG" ]; then
    local cfg_s=""
    IFS= read -r cfg_s < "$YT_COOKIE_CFG" 2>/dev/null || true
    [ -n "$cfg_s" ] && [[ "$cfg_s" != file:* ]] && pref_b="$cfg_s"
  fi
  if [ -z "$pref_b" ] && [ -f "$YT_COOKIE_AUTO" ]; then
    IFS= read -r pref_b < "$YT_COOKIE_AUTO" 2>/dev/null || true
  fi

  local ok=1
  # Stage 1: Explicit cookie file
  if [ -n "$cfile" ] && [ -s "$cfile" ]; then
    if _try_auth_combos "$yt_bin" --cookies "$cfile"; then ok=0; fi
  fi

  # Stage 2: Explicit / configured browser cookies
  if [ "$ok" -ne 0 ] && [ -n "$pref_b" ]; then
    if _try_auth_combos "$yt_bin" --cookies-from-browser "$pref_b"; then
      mkdir -p "$CONFIG_DIR"
      printf '%s\n' "$pref_b" > "$YT_COOKIE_AUTO" 2>/dev/null || true
      ok=0
    fi
  fi

  # Stage 3: Fast cookieless bypass (android_vr / tv_embedded / ios + IPv4 + EJS)
  if [ "$ok" -ne 0 ]; then
    if _try_cookieless_combos "$yt_bin"; then ok=0; fi
  fi

  # Stage 4: Scan remaining detected browsers (native, Flatpak, Snap, Zen, LibreWolf)
  if [ "$ok" -ne 0 ] && _yt_is_ytdlp "$yt_bin"; then
    local bspec=""
    while IFS= read -r bspec; do
      [ -n "$bspec" ] || continue
      [ "$bspec" = "$pref_b" ] && continue
      echo "Trying browser cookies (${bspec%%:*})..."
      if _try_auth_combos "$yt_bin" --cookies-from-browser "$bspec"; then
        mkdir -p "$CONFIG_DIR"
        printf '%s\n' "$bspec" > "$YT_COOKIE_AUTO" 2>/dev/null || true
        ok=0
        break
      fi
    done < <(_yt_list_browser_cookie_specs)
  fi

  # Stage 5: Update local yt-dlp (even if already present; tries latest then nightly) and retry!
  if [ "$ok" -ne 0 ]; then
    local old_bin="$yt_bin"
    local refreshed=0
    if [ "$old_bin" != "$YT_LOCAL_BIN" ]; then
      _yt_bootstrap_latest_bin latest && refreshed=1
    else
      "$YT_LOCAL_BIN" --update-to nightly >/dev/null 2>&1 && refreshed=1 || { _yt_bootstrap_latest_bin nightly && refreshed=1; }
    fi
    if [ "$refreshed" -eq 1 ]; then
      yt_bin="$YT_LOCAL_BIN"
      cache_cleared=0
      [ -n "$cfile" ] && [ -s "$cfile" ] && _try_auth_combos "$yt_bin" --cookies "$cfile" && ok=0
      [ "$ok" -ne 0 ] && [ -n "$pref_b" ] && _try_auth_combos "$yt_bin" --cookies-from-browser "$pref_b" && ok=0
      [ "$ok" -ne 0 ] && _try_cookieless_combos "$yt_bin" && ok=0
      if [ "$ok" -ne 0 ]; then
        local bspec2=""
        while IFS= read -r bspec2; do
          [ -n "$bspec2" ] || continue
          [ "$bspec2" = "$pref_b" ] && continue
          if _try_auth_combos "$yt_bin" --cookies-from-browser "$bspec2"; then
            mkdir -p "$CONFIG_DIR"
            printf '%s\n' "$bspec2" > "$YT_COOKIE_AUTO" 2>/dev/null || true
            ok=0
            break
          fi
        done < <(_yt_list_browser_cookie_specs)
      fi
      if [ "$ok" -ne 0 ] && [ "$old_bin" != "$YT_LOCAL_BIN" ]; then
        if "$YT_LOCAL_BIN" --update-to nightly >/dev/null 2>&1 || _yt_bootstrap_latest_bin nightly; then
          cache_cleared=0
          [ -n "$cfile" ] && [ -s "$cfile" ] && _try_auth_combos "$yt_bin" --cookies "$cfile" && ok=0
          [ "$ok" -ne 0 ] && [ -n "$pref_b" ] && _try_auth_combos "$yt_bin" --cookies-from-browser "$pref_b" && ok=0
          [ "$ok" -ne 0 ] && _try_cookieless_combos "$yt_bin" && ok=0
        fi
      fi
    fi
  fi

  if [ "$ok" -eq 0 ]; then
    rm -f "$err_log" 2>/dev/null || true
    return 0
  fi

  local err_txt=""
  [ -s "$err_log" ] && err_txt=$(cat "$err_log" 2>/dev/null || true)
  rm -f "$err_log" 2>/dev/null || true
  if [ -n "$err_txt" ]; then
    printf '%s\n' "$err_txt" >&2
  fi
  echo ""
  if printf '%s' "$err_txt" | grep -qiE "403|Forbidden"; then
    echo "Tip: YouTube returned HTTP 403 Forbidden from googlevideo.com:"
    if [ -n "$pref_b" ] && [[ "$pref_b" == firefox* ]]; then
      echo "  - If Firefox is running, close Firefox completely or export cookies.txt ('ff youtube cookies /path/to/cookies.txt')"
    elif [ -z "$cfile" ] && [ -z "$pref_b" ]; then
      echo "  - Pass logged-in browser cookies: ff youtube cookies firefox  (or chrome/brave)"
    fi
    if ! command -v deno &>/dev/null && ! command -v node &>/dev/null && ! command -v nodejs &>/dev/null && ! command -v bun &>/dev/null; then
      echo "  - Install a JS runtime ('deno' or 'nodejs') so yt-dlp can solve YouTube n-challenges"
    fi
    echo "  - Or force nightly extractor update: ff youtube update-ytdlp nightly"
  else
    echo "Tip: YouTube requested bot verification. If you are logged into YouTube in a browser, run:"
    echo "  ff youtube cookies firefox    (or: brave, chrome, chromium, zen, librewolf, vivaldi, edge)"
    echo "  ff youtube cookies /path/to/cookies.txt"
  fi
  return 1
}

set_youtube_logo() {
  case "${1:-}" in
    search|s|browse|tui|find)
      shift
      tui_youtube_search "$@"
      return $? ;;
    cookies|cookie|auth)
      shift
      manage_youtube_cookies "$@"
      return $? ;;
    update-ytdlp|upgrade-ytdlp)
      _yt_bootstrap_latest_bin "${2:-latest}" && echo "Updated local yt-dlp -> $YT_LOCAL_BIN"
      return $? ;;
    -h|--help|help)
      echo "Usage: ff youtube <url> [--audio] [--play] [--player] [--fps N] [--cookies-from-browser BROWSER] [-f]"
      echo "       ff youtube search [query]         Open interactive YouTube Search TUI"
      echo "       ff youtube cookies [browser|file] Configure or auto-detect browser cookies"
      echo "  Downloads the YouTube video (<=480p mp4) into ~/.config/fastfetch/logos/"
      echo "  named after the video title, sets your OS name to the title, and sets your logo."
      echo "  Pass --player (or run 'ff logo-only') to hide all info and use it as a pure video player."
      return 0 ;;
  esac

  if [ $# -eq 0 ]; then
    if [ -t 0 ] && [ -t 1 ]; then
      tui_youtube_search
      return $?
    fi
    echo "Usage: ff youtube <url> [--audio] [--play] [--player] [--fps N] [-f]"
    echo "       ff youtube search [query]"
    return 1
  fi

  local url="" play_audio=0 auto_play=0 force_dl=0 req_fps="" player_mode=0
  local pre_id="" pre_title="" pre_chan="" pre_dur="" opt_browser="" opt_cookie_file=""
  local trim_start="" trim_dur=""
  local arg=""
  while [ $# -gt 0 ]; do
    arg="$1"; shift
    case "$arg" in
      --audio) play_audio=1; auto_play=1 ;;
      --play)  auto_play=1 ;;
      --start)   [ $# -gt 0 ] && { trim_start=$(_parse_time_sec "$1"); shift; } ;;
      --start=*) trim_start=$(_parse_time_sec "${arg#--start=}") ;;
      --trim)    [ $# -gt 0 ] && { trim_dur=$(_parse_time_sec "$1"); shift; } ;;
      --trim=*)  trim_dur=$(_parse_time_sec "${arg#--trim=}") ;;
      --player|--logo-only|--no-info) player_mode=1 ;;
      -f|--force) force_dl=1 ;;
      --fps)      [ $# -gt 0 ] && { req_fps="$1"; shift; } ;;
      --fps=*)    req_fps="${arg#--fps=}" ;;
      --id)       [ $# -gt 0 ] && { pre_id="$1"; shift; } ;;
      --title)    [ $# -gt 0 ] && { pre_title="$1"; shift; } ;;
      --channel)  [ $# -gt 0 ] && { pre_chan="$1"; shift; } ;;
      --duration)
        if [ $# -gt 0 ]; then
          pre_dur="$1"
          shift
        fi ;;
      --duration=*) trim_dur=$(_parse_time_sec "${arg#--duration=}") ;;
      --cookies-from-browser) [ $# -gt 0 ] && { opt_browser="$1"; shift; } ;;
      --cookies-from-browser=*) opt_browser="${arg#--cookies-from-browser=}" ;;
      --cookies)  [ $# -gt 0 ] && { opt_cookie_file="$1"; shift; } ;;
      --cookies=*) opt_cookie_file="${arg#--cookies=}" ;;
      -*) ;;
      *) [ -z "$url" ] && url="$arg" ;;
    esac
  done

  if [ -n "$trim_start" ]; then FF_VIDEO_START="$trim_start"; fi
  if [ -n "$trim_dur" ]; then FF_VIDEO_DURATION="$trim_dur"; fi

  if [ -z "$url" ]; then
    echo "Usage: ff youtube <url> [--audio] [--play] [--start SEC] [--duration SEC] [--player] [--fps N] [-f]"
    echo "       ff youtube search [query]"
    return 1
  fi

  local yt_bin=""
  if ! yt_bin=$(_yt_find_bin); then
    if ! _yt_bootstrap_latest_bin || ! yt_bin=$(_yt_find_bin); then
      _yt_print_missing
      return 1
    fi
  fi

  # Accept bare 11-char YouTube video IDs or partial URLs too
  case "$url" in
    http://*|https://*) ;;
    www.youtube.com/*|youtube.com/*|youtu.be/*|m.youtube.com/*) url="https://$url" ;;
    *)
      if [[ "$url" =~ ^[A-Za-z0-9_-]{11}$ ]]; then
        url="https://www.youtube.com/watch?v=$url"
      fi ;;
  esac

  local vid_id="$pre_id" vid_title="$pre_title" vid_chan="$pre_chan" vid_dur="$pre_dur"
  if [ -z "$vid_title" ] || [ -z "$vid_id" ]; then
    echo "Fetching YouTube video info..."
    local fast_meta=""
    if fast_meta=$(_yt_fast_meta "$url" 2>/dev/null); then
      local fm_id="" fm_t="" fm_c="" fm_d=""
      IFS=$'\t' read -r fm_id fm_t fm_c fm_d <<< "$fast_meta"
      [ -z "$vid_id" ]    && vid_id="$fm_id"
      [ -z "$vid_title" ] && vid_title="$fm_t"
      [ -z "$vid_chan" ]  && vid_chan="$fm_c"
      [ -z "$vid_dur" ]   && vid_dur="$fm_d"
    fi
  fi
  if [ -z "$vid_title" ] || [ -z "$vid_id" ]; then
    if _yt_is_ytdlp "$yt_bin"; then
      local -a mlines=()
      local ml="" meta_cfile=""
      meta_cfile="${opt_cookie_file:-}"
      [ -z "$meta_cfile" ] && meta_cfile=$(_yt_get_cookie_file 2>/dev/null || true)
      if [ -n "$meta_cfile" ] && [ -s "$meta_cfile" ]; then
        while IFS= read -r ml; do
          mlines+=("$ml")
        done < <("$yt_bin" --no-playlist --no-warnings --cookies "$meta_cfile" --print id --print title --print channel --print duration_string "$url" 2>/dev/null | head -n 4 || true)
      fi
      if [ "${#mlines[@]}" -lt 2 ]; then
        while IFS= read -r ml; do
          mlines+=("$ml")
        done < <("$yt_bin" --no-playlist --no-warnings --extractor-args "youtube:player_client=android_vr,tv_embedded,ios,mweb" --print id --print title --print channel --print duration_string "$url" 2>/dev/null | head -n 4 || true)
      fi
      if [ "${#mlines[@]}" -lt 2 ]; then
        local bsp=""
        while IFS= read -r bsp; do
          [ -n "$bsp" ] || continue
          mlines=()
          while IFS= read -r ml; do
            mlines+=("$ml")
          done < <("$yt_bin" --no-playlist --no-warnings --cookies-from-browser "$bsp" --print id --print title --print channel --print duration_string "$url" 2>/dev/null | head -n 4 || true)
          if [ "${#mlines[@]}" -ge 2 ]; then
            mkdir -p "$CONFIG_DIR"
            printf '%s\n' "$bsp" > "$YT_COOKIE_AUTO" 2>/dev/null || true
            break
          fi
        done < <(_yt_list_browser_cookie_specs)
      fi
      [ -z "$vid_id" ]    && vid_id="${mlines[0]:-}"
      [ -z "$vid_title" ] && vid_title="${mlines[1]:-}"
      [ -z "$vid_chan" ]  && vid_chan="${mlines[2]:-}"
      [ -z "$vid_dur" ]   && vid_dur="${mlines[3]:-}"
      [ "$vid_chan" = "NA" ] && vid_chan=""
      [ "$vid_dur" = "NA" ]  && vid_dur=""
    fi
    if [ -z "$vid_title" ]; then
      [ -z "$vid_id" ] && vid_id=$("$yt_bin" --no-playlist --get-id "$url" 2>/dev/null | head -n 1 || true)
      vid_title=$("$yt_bin" --no-playlist --get-title "$url" 2>/dev/null | head -n 1 || true)
    fi
  fi
  if [ -z "$vid_title" ]; then
    echo "Error: could not read video info from '$url'. Check the URL or run 'ff youtube cookies firefox'."
    return 1
  fi

  vid_id=$(printf '%s' "${vid_id:-yt}" | tr -cd 'a-zA-Z0-9_-')
  local clean_name=""
  clean_name=$(_yt_safe_filename "$vid_title")
  mkdir -p "$LOGOS_DIR"
  local dest="$LOGOS_DIR/${clean_name}.mp4"

  # Reuse previously cached file by ID (and migrate legacy yt_<id>_* filenames to clean video titles)
  local cached_path=""
  if [ "$force_dl" -eq 0 ]; then
    if cached_path=$(_yt_index_lookup "$vid_id"); then
      dest="$cached_path"
    elif [ ! -s "$dest" ] && [ -n "$vid_id" ] && [ "$vid_id" != "yt" ]; then
      shopt -s nullglob
      local legacy=""
      for legacy in "$LOGOS_DIR"/yt_"${vid_id}"_*.mp4; do
        if [ -s "$legacy" ]; then
          mv -f "$legacy" "$dest" 2>/dev/null || dest="$legacy"
          break
        fi
      done
      shopt -u nullglob
    fi
  fi

  if [ -s "$dest" ] && [ "$force_dl" -eq 0 ]; then
    echo "Using cached YouTube video: $(basename "$dest")"
  else
    echo "Downloading: $vid_title"
    local tmp_dl="$LOGOS_DIR/.yt_${vid_id}_$$.mp4"
    rm -f "$tmp_dl" 2>/dev/null || true
    local fmt="best[height<=480][ext=mp4]/best[height<=480]/best"
    if command -v ffmpeg &>/dev/null; then
      fmt="bestvideo[height<=480][ext=mp4]+bestaudio[ext=m4a]/best[height<=480][ext=mp4]/best[height<=480]/best"
    fi
    if ! _yt_download_with_fallbacks "$yt_bin" "$fmt" "$tmp_dl" "$url" "$opt_browser" "$opt_cookie_file"; then
      rm -f "$tmp_dl" "$tmp_dl".* 2>/dev/null || true
      echo "Error: failed to download YouTube video."
      return 1
    fi
    # yt-dlp occasionally appends .mp4/.mkv/.webm when merging
    if [ ! -s "$tmp_dl" ]; then
      local cand=""
      for cand in "${tmp_dl}".*; do
        [ -s "$cand" ] && { mv -f "$cand" "$dest"; break; }
      done
    else
      mv -f "$tmp_dl" "$dest"
    fi
    if [ ! -s "$dest" ]; then
      echo "Error: downloaded file not found."
      return 1
    fi
  fi

  _yt_index_save "$vid_id" "$(basename "$dest")" "$vid_title" "$vid_chan" "$vid_dur"
  if [ "$player_mode" -eq 1 ]; then
    clear_all_modules >/dev/null 2>&1 || true
  fi
  # Only set OS name if the os module is active (preserve logo-only / removed-os setups)
  if [ "$(module_exists os)" -gt 0 ]; then
    set_osname "$vid_title"
  fi
  set_logo "$dest"
  echo ""
  echo "YouTube logo applied!"
  if [ "$(module_exists os)" -gt 0 ]; then
    echo "  OS name: $vid_title"
  else
    echo "  Mode:    Logo-only / YouTube player (OS line hidden)"
  fi
  echo "  Logo:    $(basename "$dest")"
  echo "Run 'ff' to play (or 'ff --audio' for sound)."

  if [ "$auto_play" -eq 1 ]; then
    local run_args=()
    [ "$play_audio" -eq 1 ] && run_args+=(--audio)
    [ -n "$req_fps" ] && run_args+=(--fps "$req_fps")
    auto_logo_mode
    auto_fit_and_run "${run_args[@]}"
  fi
}

# Module presets
preset_modules() {
  case "$1" in
    default) gen_default_config | jq -c '.modules' ;;
    none|empty|logo|logo-only|logoonly|player|youtube|clean)
      printf '%s' '[]' ;;
    minimal)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","shell","cpu","memory","break","colors"]' ;;
    pfetch)
      printf '%s' '["title",{"type":"os","key":"os"},"host","kernel","uptime","packages","memory"]' ;;
    neofetch)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","packages","shell","display","de","wm","wmtheme","theme","icons","terminal","terminalfont","cpu","gpu","memory","break","colors"]' ;;
    dev|developer)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"kernel","uptime","packages","shell","editor","terminal","terminalfont","cpu","gpu","memory",{"type":"disk","folders":"/"},"localip","break","colors"]' ;;
    laptop|mobile)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","shell","display","cpu","gpu","memory","battery","poweradapter","brightness","wifi","bluetooth","break","colors"]' ;;
    compact-nerd|nerd)
      printf '%s' '["title","separator",{"type":"os","key":"󰣇 OS"},{"type":"kernel","key":" Ker"},{"type":"uptime","key":"󰅐 Up"},{"type":"packages","key":"󰏖 Pkg"},{"type":"shell","key":" Sh"},{"type":"cpu","key":" CPU"},{"type":"memory","key":"󰍛 RAM"},{"type":"disk","folders":"/","key":"󰋊 Dsk"},"break","colors"]' ;;
    hardware)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","board","bios","kernel","cpu","gpu","vulkan","memory","swap",{"type":"disk","folders":"/"},"battery","power","break","colors"]' ;;
    server)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","packages","shell","cpu","memory","swap",{"type":"disk","folders":"/"},"localip","loadavg","processes","users","break","colors"]' ;;
    full)
      printf '%s' '[
        "title","separator",{"type":"os","keyIcon":"\uf17c"},
        "host","board","bios","chassis","kernel","bootmgr","version","uptime",
        "packages","shell","terminal","terminalfont","font","cursor",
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
    default|minimal|pfetch|neofetch|dev|developer|laptop|mobile|compact-nerd|nerd|hardware|server|full|none|empty|logo|logo-only|logoonly|player|youtube|clean) ;;
    "") echo "Usage: ff preset <default|minimal|pfetch|neofetch|dev|laptop|compact-nerd|hardware|server|full|logo-only>"; return 1 ;;
    *) echo "Unknown preset: $name"; echo "Presets: default, minimal, pfetch, neofetch, dev, laptop, compact-nerd, hardware, server, full, logo-only"; return 1 ;;
  esac
  mods=$(preset_modules "$name")
  [ -n "$mods" ] || { echo "Couldn't build the '$name' preset"; return 1; }
  count=$(printf '%s' "$mods" | jq 'length')
  backup_config "pre-preset-$name-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  if [ "$count" -eq 0 ]; then
    jq_apply --argjson m "$mods" '.modules = $m | .logo.printRemaining = true'
    echo "Applied '$name' preset (0 modules - logo-only / YouTube player mode, backup saved)"
  else
    jq_apply --argjson m "$mods" '.modules = $m'
    echo "Applied '$name' preset ($count modules, backup saved)"
  fi
}

# ff style
apply_style_recipe() {
  local name="${1:-list}"
  case "${name,,}" in
    ""|list|ls)
      echo -e "${C_ACC_B}${C_BOLD}Styles${C_RST} (theme, modules, frame and bars in one go):"
      echo "  minimal-mac    few modules, slate colors, no bars"
      echo "  cyberpunk      synthwave gradient, sharp frame, pill bars"
      echo "  nordic         Nord ice palette, rounded frame, slim line bars, laptop modules"
      echo "  retro-crt      green on black, double border, neofetch layout"
      echo "  clean-dev      Tokyo Night palette, aligned 12-col keys, slim bars, dev modules"
      echo "  ultra-minimal  six lines like pfetch, Catppuccin colors"
      echo "  tokyo-glass    Rose Pine pastels, dotted bars, icons only"
      return 0 ;;
    minimal-mac|cyberpunk|nordic|retro-crt|clean-dev|ultra-minimal|tokyo-glass) ;;
    *)
      warn "Unknown style: '$name'"
      echo "Available: minimal-mac, cyberpunk, nordic, retro-crt, clean-dev, ultra-minimal, tokyo-glass"
      return 1 ;;
  esac

  _push_undo_snapshot
  _SKIP_UNDO=1
  case "${name,,}" in
    minimal-mac)
      apply_preset minimal >/dev/null 2>&1 || true
      apply_color_gradient "#94a3b8" "#e2e8f0" >/dev/null 2>&1 || true
      manage_display frame minimal >/dev/null 2>&1 || true
      manage_display bars off >/dev/null 2>&1 || true
      manage_display icons ascii >/dev/null 2>&1 || true
      manage_display separator " · " >/dev/null 2>&1 || true ;;
    cyberpunk)
      apply_preset dev >/dev/null 2>&1 || true
      apply_color_gradient cyber >/dev/null 2>&1 || true
      manage_display frame sharp >/dev/null 2>&1 || true
      manage_display bars pill >/dev/null 2>&1 || true
      manage_display icons nerd >/dev/null 2>&1 || true ;;
    nordic)
      apply_preset laptop >/dev/null 2>&1 || true
      apply_color_theme nord >/dev/null 2>&1 || true
      manage_display color "#88c0d0" "#81a1c1" >/dev/null 2>&1 || true
      manage_display frame rounded >/dev/null 2>&1 || true
      manage_display bars line >/dev/null 2>&1 || true
      manage_display icons nerd >/dev/null 2>&1 || true ;;
    retro-crt)
      apply_preset neofetch >/dev/null 2>&1 || true
      apply_color_theme matrix >/dev/null 2>&1 || true
      manage_display color "#00ff41" "#00ff9c" >/dev/null 2>&1 || true
      manage_display frame double >/dev/null 2>&1 || true
      manage_display bars blocks >/dev/null 2>&1 || true
      manage_display icons ascii >/dev/null 2>&1 || true ;;
    clean-dev)
      apply_preset dev >/dev/null 2>&1 || true
      apply_color_theme tokyonight >/dev/null 2>&1 || true
      manage_display color "#7aa2f7" "#bb9af7" >/dev/null 2>&1 || true
      manage_display frame rounded >/dev/null 2>&1 || true
      manage_display keywidth 12 >/dev/null 2>&1 || true
      manage_display bars line >/dev/null 2>&1 || true
      manage_display icons ascii >/dev/null 2>&1 || true ;;
    ultra-minimal)
      apply_preset pfetch >/dev/null 2>&1 || true
      apply_color_theme catppuccin >/dev/null 2>&1 || true
      manage_display color "#b4befe" "#cba6f7" >/dev/null 2>&1 || true
      manage_display frame minimal >/dev/null 2>&1 || true
      manage_display bars off >/dev/null 2>&1 || true
      manage_display icons ascii >/dev/null 2>&1 || true ;;
    tokyo-glass)
      apply_preset compact-nerd >/dev/null 2>&1 || true
      apply_color_theme rosepine >/dev/null 2>&1 || true
      manage_display color "#ebbcba" "#c4a7e7" >/dev/null 2>&1 || true
      manage_display frame rounded >/dev/null 2>&1 || true
      manage_display bars dots >/dev/null 2>&1 || true
      manage_display icons icon-only >/dev/null 2>&1 || true ;;
  esac
  _SKIP_UNDO=0
  ok "Applied style: ${C_BOLD}${name,,}${C_RST} ('ff undo' reverts it)"
}

# ff logo ascii
convert_logo_ascii() {
  local src="${1:-}" width="${2:-34}" style="${3:-blocks}"
  [ -n "$src" ] || { echo "Usage: ff logo ascii <image-path> [width=34] [blocks|braille|ascii]"; return 1; }
  src=$(_expand_path "$src")
  if [ ! -f "$src" ]; then
    local resolved=""
    if resolved=$(_resolve_logo_file "$src" 1 2>/dev/null); then
      src="$resolved"
    else
      warn "Image file not found: $src"
      return 1
    fi
  fi
  is_numeric "$width" || width=34
  [ "$width" -lt 10 ] && width=10
  [ "$width" -gt 72 ] && width=72
  style="${style,,}"
  case "$style" in
    blocks|half|block) style="blocks" ;;
    braille|dots)      style="braille" ;;
    ascii|text)        style="ascii" ;;
    *) style="blocks" ;;
  esac

  mkdir -p "$LOGOS_DIR"
  local base="${src##*/}"
  base="${base%.*}"
  local slug=""
  slug=$(_safe_slug "$base" 2>/dev/null || echo "custom")
  local out_file="$LOGOS_DIR/${slug}-${style}.txt"

  if command -v chafa &>/dev/null; then
    local sym="half"
    [ "$style" = "braille" ] && sym="braille"
    [ "$style" = "ascii" ] && sym="ascii"
    local height=$(( width / 2 ))
    [ "$height" -lt 8 ] && height=8
    if chafa --format=symbols --symbols="$sym" --size="${width}x${height}" "$src" > "$out_file" 2>/dev/null && [ -s "$out_file" ]; then
      jq_apply --arg p "$out_file" '.logo.type = "file" | .logo.source = $p | del(.logo.width, .logo.height, .logo.preserveAspectRatio)'
      ok "Converted image -> $out_file (${width}w, $style via chafa) and activated"
      return 0
    fi
  fi

  command -v python3 &>/dev/null || { warn "Install 'chafa' or 'python3' to convert images to ASCII/Unicode logos"; return 1; }
  if python3 - "$src" "$out_file" "$width" "$style" << 'PYASCII'
import struct, subprocess, sys, zlib

src, dst, target_w, style = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]

def load_rgb_pil(path):
    from PIL import Image
    im = Image.open(path).convert("RGB")
    return im.size[0], im.size[1], im.tobytes()

def load_rgb_png_stdlib(path):
    raw = open(path, "rb").read()
    if not raw.startswith(b"\x89PNG\r\n\x1a\n"):
        return None
    pos = 8
    w = h = bd = ct = 0
    idat = bytearray()
    while pos + 8 <= len(raw):
        ln, typ = struct.unpack(">I4s", raw[pos:pos+8])
        chunk = raw[pos+8:pos+8+ln]
        pos += 12 + ln
        if typ == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", chunk[:10])
        elif typ == b"IDAT":
            idat.extend(chunk)
        elif typ == b"IEND":
            break
    if bd != 8 or ct not in (2, 6) or w <= 0 or h <= 0:
        return None
    bpp = 3 if ct == 2 else 4
    data = zlib.decompress(bytes(idat))
    stride = w * bpp
    recon = bytearray(h * stride)
    di = 0
    for y in range(h):
        ftype = data[di]; di += 1
        row_off = y * stride
        for x in range(stride):
            v = data[di]; di += 1
            a = recon[row_off + x - bpp] if x >= bpp else 0
            b = recon[row_off - stride + x] if y > 0 else 0
            c = recon[row_off - stride + x - bpp] if (y > 0 and x >= bpp) else 0
            if ftype == 1: v = (v + a) & 255
            elif ftype == 2: v = (v + b) & 255
            elif ftype == 3: v = (v + ((a + b) >> 1)) & 255
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                v = (v + pr) & 255
            recon[row_off + x] = v
    if bpp == 3:
        return w, h, bytes(recon)
    rgb = bytearray(w * h * 3)
    oi = 0
    for i in range(0, len(recon), 4):
        rgb[oi:oi+3] = recon[i:i+3]
        oi += 3
    return w, h, bytes(rgb)

def load_rgb_ffmpeg(path, out_w, out_h):
    cmd = ["ffmpeg", "-nostdin", "-loglevel", "quiet", "-i", path, "-frames:v", "1",
           "-vf", f"scale={out_w}:{out_h}:flags=area", "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1"]
    out = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, timeout=8)
    if len(out) == out_w * out_h * 3:
        return out_w, out_h, out
    return None

img = None
try:
    img = load_rgb_pil(src)
except Exception:
    pass
if img is None:
    try:
        img = load_rgb_png_stdlib(src)
    except Exception:
        pass

if img is None:
    est_h = max(8, target_w)
    try:
        img = load_rgb_ffmpeg(src, target_w, est_h)
    except Exception:
        pass

if img is None:
    sys.stderr.write("Unable to decode image (install chafa, Pillow, or ffmpeg)\n")
    sys.exit(1)

sw, sh, buf = img
aspect = sh / max(1.0, float(sw))
if style == "blocks":
    pw = target_w
    ph = max(4, int(round(pw * aspect)))
    if ph % 2 == 1: ph += 1
elif style == "braille":
    pw = target_w * 2
    ph = max(8, int(round(target_w * aspect * 2.0)))
    ph = ((ph + 3) // 4) * 4
else:
    pw = target_w
    ph = max(6, int(round(pw * aspect * 0.52)))

def sample(x, y):
    sx = min(sw - 1, int(x * sw / pw))
    sy = min(sh - 1, int(y * sh / ph))
    idx = (sy * sw + sx) * 3
    return buf[idx], buf[idx+1], buf[idx+2]

lines = []
if style == "blocks":
    for y in range(0, ph, 2):
        row = []
        for x in range(pw):
            r1, g1, b1 = sample(x, y)
            r2, g2, b2 = sample(x, min(ph - 1, y + 1))
            row.append(f"\033[38;2;{r1};{g1};{b1};48;2;{r2};{g2};{b2}m▀")
        lines.append("".join(row) + "\033[0m")
elif style == "braille":
    dot_bits = ((0, 0, 0x01), (0, 1, 0x02), (0, 2, 0x04), (1, 0, 0x08),
                (1, 1, 0x10), (1, 2, 0x20), (0, 3, 0x40), (1, 3, 0x80))
    for y in range(0, ph, 4):
        row = []
        for x in range(0, pw, 2):
            mask = 0
            ar = ag = ab = cnt = 0
            for dx, dy, bit in dot_bits:
                r, g, b = sample(min(pw - 1, x + dx), min(ph - 1, y + dy))
                lum = 0.299 * r + 0.587 * g + 0.114 * b
                if lum > 58:
                    mask |= bit
                    ar += r; ag += g; ab += b; cnt += 1
            ch = chr(0x2800 + mask)
            if cnt > 0:
                row.append(f"\033[38;2;{ar//cnt};{ag//cnt};{ab//cnt}m{ch}")
            else:
                row.append(" ")
        lines.append("".join(row) + "\033[0m")
else:
    ramp = " .:-=+*#%@"
    for y in range(ph):
        row = []
        for x in range(pw):
            r, g, b = sample(x, y)
            lum = int(0.299 * r + 0.587 * g + 0.114 * b)
            ch = ramp[min(len(ramp) - 1, lum * len(ramp) // 256)]
            row.append(f"\033[38;2;{r};{g};{b}m{ch}")
        lines.append("".join(row) + "\033[0m")

with open(dst, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
PYASCII
  then
    jq_apply --arg p "$out_file" '.logo.type = "file" | .logo.source = $p | del(.logo.width, .logo.height, .logo.preserveAspectRatio)'
    ok "Converted image -> $out_file (${width}w, $style) and activated"
    return 0
  fi
  return 1
}

# ff logo fetch <url|gh:user> [--ascii]
fetch_remote_logo() {
  local spec="${1:-}" opt="${2:-}"
  [ -n "$spec" ] || { echo "Usage: ff logo fetch <url|gh:username> [--ascii]"; return 1; }
  local url="" slug="remote" ext="png"
  if [[ "$spec" == gh:* ]] || [[ "$spec" == github:* ]]; then
    local user="${spec#*:}"
    user=$(_safe_slug "$user" 2>/dev/null || true)
    [ -n "$user" ] || { warn "Invalid GitHub username"; return 1; }
    url="https://github.com/${user}.png?size=256"
    slug="gh-${user}"
    ext="png"
  elif [[ "$spec" =~ ^https?:// ]]; then
    url="$spec"
    local bn="${spec%%\?*}"
    bn="${bn##*/}"
    local cand_ext="${bn##*.}"
    case "${cand_ext,,}" in
      png|jpg|jpeg|webp|gif|txt) ext="${cand_ext,,}" ;;
    esac
    slug=$(_safe_slug "${bn%.*}" 2>/dev/null || echo "remote-logo")
  else
    warn "Provide an http(s):// image URL or gh:<username>"
    return 1
  fi

  mkdir -p "$LOGOS_DIR"
  local dest="$LOGOS_DIR/${slug}.${ext}"
  info "Fetching logo from $url ..."
  if command -v curl &>/dev/null; then
    curl -fsSL --max-time 20 -o "$dest" "$url" || { rm -f "$dest"; warn "Download failed: $url"; return 1; }
  elif command -v wget &>/dev/null; then
    wget -qO "$dest" "$url" || { rm -f "$dest"; warn "Download failed: $url"; return 1; }
  else
    warn "curl or wget is required to fetch remote logos"
    return 1
  fi
  [ -s "$dest" ] || { rm -f "$dest"; warn "Downloaded file was empty"; return 1; }
  if [ "$opt" = "--ascii" ] || [ "$opt" = "ascii" ]; then
    convert_logo_ascii "$dest" 34 blocks
  else
    set_logo "$dest"
  fi
}

# Real Binary Lookup (skips ~/.local/bin wrapper)
_find_real_bin() {
  local target="$1" self_dir="$HOME/.local/bin" p=""
  local script_dir=""
  script_dir=$(cd "$(dirname "$0")" 2>/dev/null && pwd || echo "$self_dir")
  IFS=: read -r -a _pdirs <<< "$PATH"
  for p in "${_pdirs[@]}"; do
    [ -z "$p" ] && continue
    [ "$p" = "$self_dir" ] && continue
    [ "$p" = "$script_dir" ] && continue
    if [ -x "$p/$target" ]; then
      printf '%s' "$p/$target"
      return 0
    fi
  done
  return 1
}

# One-shot Fastfetch Preset Styles
run_fetch_style() {
  local style="${1:-}"
  case "$style" in
    default|minimal|pfetch|neofetch|dev|developer|laptop|mobile|compact-nerd|nerd|hardware|server|full|none|empty|logo|logo-only|logoonly|player|youtube|clean) shift ;;
    *)
      auto_logo_mode
      check_update_quiet
      [ "$FF_IS_IMAGE" -eq 1 ] && [ -t 1 ] && set -- "$@" --pipe false
      auto_fit_and_run "$@"
      return $? ;;
  esac

  local mods="" tmp_cfg=""
  mods=$(preset_modules "$style") || return 1
  tmp_cfg=$(mktemp "${TMPDIR:-/tmp}/ff-style-${style}.XXXXXX.jsonc") || return 1

  if [ "$style" = "pfetch" ]; then
    jq_read --argjson m "$mods" '.modules = $m | .display.separator = "  "' "$CONFIG_FILE" > "$tmp_cfg" 2>/dev/null \
      || { rm -f "$tmp_cfg"; return 1; }
  else
    jq_read --argjson m "$mods" '.modules = $m' "$CONFIG_FILE" > "$tmp_cfg" 2>/dev/null \
      || { rm -f "$tmp_cfg"; return 1; }
  fi

  local orig_cfg="$CONFIG_FILE" rc=0
  CONFIG_FILE="$tmp_cfg"
  FF_CFG_LOADED=""
  auto_logo_mode
  [ "$FF_IS_IMAGE" -eq 1 ] && [ -t 1 ] && set -- "$@" --pipe false
  auto_fit_and_run "$@" || rc=$?
  CONFIG_FILE="$orig_cfg"
  FF_CFG_LOADED=""
  rm -f "$tmp_cfg" 2>/dev/null || true
  return "$rc"
}

# fetch (areofyl/fetch 3D Spinning Logo) Config Editor & TUI
# Edits ~/.config/fetch/config and ~/.config/fetch/logo.txt
FETCH_CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fetch"
FETCH_CFG_FILE="$FETCH_CFG_DIR/config"
FETCH_LOGO_FILE="$FETCH_CFG_DIR/logo.txt"
FETCH_LOGO_META="$FETCH_CFG_DIR/.logo_name"
FETCH_UNDO_FILE="$FETCH_CFG_DIR/.undo_config"

_fetch_write_default_config() {
  mkdir -p "$FETCH_CFG_DIR"
  cat > "$FETCH_CFG_FILE" << 'EOF'
# fetch configuration (~/.config/fetch/config)
# Managed by fastfetch-config (run 'fetch tui' or 'fetch gallery')

# Appearance
label_color=cyan
separator=─
box=0
show_title=1

# 3D Logo & Shading
logo_outer=cyan
logo_inner=white
light=top-left
spin=xy
speed=1.0
size=1.0
depth=1.0
solid_edges=1
shading_mode=ascii

# Fields (comment out with # to hide, or add custom_Name=Value)
os
host
kernel
uptime
packages
shell
cpu
gpu
memory
disk
EOF
}

_fetch_ensure_config() {
  mkdir -p "$FETCH_CFG_DIR"
  if [ ! -f "$FETCH_CFG_FILE" ]; then
    _fetch_write_default_config
  fi
}

_fetch_save_undo() {
  [ -f "$FETCH_CFG_FILE" ] && cp -f "$FETCH_CFG_FILE" "$FETCH_UNDO_FILE" 2>/dev/null || true
}

_fetch_get_kv() {
  local key="$1" def="${2:-}" val=""
  [ -f "$FETCH_CFG_FILE" ] || { printf '%s' "$def"; return 0; }
  val=$(awk -v k="$key" '
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      line = $0
      sub(/^[[:space:]]+/, "", line)
      if (index(line, k "=") == 1) {
        v = substr(line, length(k) + 2)
        sub(/[[:space:]]+$/, "", v)
        if (k != "shading" && k != "separator" && k != "disk") {
          sub(/[[:space:]]*\(.*$/, "", v)
        }
        found = v
      }
    }
    END { if (found != "") print found }
  ' "$FETCH_CFG_FILE" 2>/dev/null || true)
  printf '%s' "${val:-$def}"
}

_fetch_set_kv() {
  local key="$1" val="$2"
  _fetch_ensure_config
  _fetch_save_undo
  local tmp_f=""
  tmp_f=$(mktemp "${FETCH_CFG_DIR}/.cfg.XXXXXX") || return 1
  awk -v k="$key" -v v="$val" '
    BEGIN { done = 0 }
    {
      raw = $0
      trimmed = raw
      sub(/^[[:space:]]*#?[[:space:]]*/, "", trimmed)
      if (!done && index(trimmed, k "=") == 1) {
        print k "=" v
        done = 1
      } else {
        print raw
      }
    }
    END { if (!done) print k "=" v }
  ' "$FETCH_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$FETCH_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_fetch_remove_kv() {
  local key="$1"
  [ -f "$FETCH_CFG_FILE" ] || return 0
  _fetch_save_undo
  local tmp_f=""
  tmp_f=$(mktemp "${FETCH_CFG_DIR}/.cfg.XXXXXX") || return 1
  awk -v k="$key" '
    {
      trimmed = $0
      sub(/^[[:space:]]*#?[[:space:]]*/, "", trimmed)
      if (index(trimmed, k "=") == 1) next
      print $0
    }
  ' "$FETCH_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$FETCH_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_fetch_toggle_field() {
  local field="$1" want="${2:-toggle}"
  _fetch_ensure_config
  _fetch_save_undo
  local tmp_f=""
  tmp_f=$(mktemp "${FETCH_CFG_DIR}/.cfg.XXXXXX") || return 1
  awk -v f="$field" -v want="$want" '
    BEGIN { done = 0 }
    {
      raw = $0
      if (!done && raw ~ "^[[:space:]]*" f "[[:space:]]*$") {
        if (want == "off" || want == "toggle") { print "# " f }
        else { print f }
        done = 1
      } else if (!done && raw ~ "^[[:space:]]*#[[:space:]]*" f "[[:space:]]*$") {
        if (want == "on" || want == "toggle") { print f }
        else { print raw }
        done = 1
      } else {
        print raw
      }
    }
    END {
      if (!done && (want == "on" || want == "toggle")) print f
    }
  ' "$FETCH_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$FETCH_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_fetch_field_active() {
  local field="$1"
  [ -f "$FETCH_CFG_FILE" ] && grep -Eq "^[[:space:]]*${field}[[:space:]]*$" "$FETCH_CFG_FILE" 2>/dev/null
}

_fetch_capture_logo_txt() {
  local name="$1" out="$2"
  mkdir -p "$CONFIG_DIR" "$(dirname "$out")"
  local logo_only_cfg="$CONFIG_DIR/.logo_only.jsonc"
  if [ ! -f "$logo_only_cfg" ]; then
    printf '{"logo":{"printRemaining":true},"modules":[]}\n' > "$logo_only_cfg" 2>/dev/null || return 1
  fi
  local raw=""
  raw=$(fastfetch --config "$logo_only_cfg" --logo-type builtin --logo "$name" --logo-padding 0 --pipe false 2>/dev/null \
    | awk '{
        gsub(/\033\[[0-9;?]*[A-LN-Za-ln-z]/, "");
        sub(/\r$/, "");
        lines[NR] = $0;
        tmp = $0; gsub(/\033\[[0-9;]*m/, "", tmp); gsub(/[ \t]+/, "", tmp);
        if (length(tmp) > 0) last = NR
      }
      END { for (i = 1; i <= last; i++) print lines[i] }' || true)
  [ -n "$raw" ] || return 1
  printf '%s\n' "$raw" > "$out"
}

_fetch_get_logo_name() {
  if [ ! -f "$FETCH_LOGO_FILE" ]; then
    echo "auto (distro default)"
  elif [ -f "$FETCH_LOGO_META" ]; then
    IFS= read -r _ln < "$FETCH_LOGO_META" 2>/dev/null || _ln="custom (logo.txt)"
    echo "${_ln:-custom (logo.txt)}"
  else
    echo "custom ($FETCH_LOGO_FILE)"
  fi
}

_fetch_set_logo() {
  local target="${1:-}"
  [ -z "$target" ] && { echo "Current fetch spinning logo: $(_fetch_get_logo_name)"; return 0; }
  _fetch_ensure_config
  case "$target" in
    auto|reset|default)
      rm -f "$FETCH_LOGO_FILE" "$FETCH_LOGO_META" 2>/dev/null || true
      echo "Fetch logo reset to auto-detect (removed $FETCH_LOGO_FILE)"
      return 0 ;;
  esac

  local resolved=""
  if resolved=$(_resolve_logo_file "$target" 1 2>/dev/null); then
    if is_image_ext "$resolved"; then
      if command -v chafa &>/dev/null; then
        chafa --format symbols --symbols ascii --size 34x18 "$resolved" > "$FETCH_LOGO_FILE" 2>/dev/null \
          || { echo "Failed to convert image to ASCII for fetch 3D logo."; return 1; }
        printf '%s\n' "$(basename "$resolved") (converted to 3D ASCII)" > "$FETCH_LOGO_META"
        echo "Converted image to 3D spinning ASCII logo -> $FETCH_LOGO_FILE"
        return 0
      else
        echo "chafa is required to convert images into ASCII for fetch's 3D logo."
        return 1
      fi
    elif is_video_ext "$resolved"; then
      echo "fetch renders 3D spinning ASCII logos from text art (pick an ASCII file or built-in distro logo)."
      return 1
    else
      cp -f "$resolved" "$FETCH_LOGO_FILE"
      printf '%s\n' "$(basename "$resolved")" > "$FETCH_LOGO_META"
      echo "Set fetch spinning logo -> $(basename "$resolved") ($FETCH_LOGO_FILE)"
      return 0
    fi
  fi

  # Built-in Fastfetch distro logo -> write ANSI-colored ASCII art to ~/.config/fetch/logo.txt
  if _fetch_capture_logo_txt "$target" "$FETCH_LOGO_FILE"; then
    printf '%s\n' "$target" > "$FETCH_LOGO_META"
    echo "Set fetch spinning logo -> $target ($FETCH_LOGO_FILE)"
    return 0
  fi
  echo "Could not find logo '$target' (tried files in $LOGOS_DIR and fastfetch built-in logos)."
  return 1
}

# Launch real `fetch` to spin a candidate logo live in 3D, safely restoring ~/.config/fetch/logo.txt after
_fetch_spin_preview_live() {
  local mode="$1" name="$2"
  local real_fetch=""
  real_fetch=$(_find_real_bin fetch 2>/dev/null || true)
  if [ -z "$real_fetch" ]; then
    echo -e "${C_YELLOW_B}Note:${C_RST} 'fetch' (areofyl/fetch) is not installed, showing static ASCII preview instead."
    echo -e "${C_DIM}Install areofyl/fetch from https://github.com/areofyl/fetch for live 3D spinning logos.${C_RST}"
    echo ""
    if [ "$mode" = "custom" ]; then
      cat "$LOGOS_DIR/$name" 2>/dev/null || true
    else
      local _ptmp=""
      _ptmp=$(mktemp "${TMPDIR:-/tmp}/ff-fprev.XXXXXX") || return 0
      _fetch_capture_logo_txt "$name" "$_ptmp" 2>/dev/null && cat "$_ptmp" || true
      rm -f "$_ptmp" 2>/dev/null || true
    fi
    return 0
  fi

  mkdir -p "$FETCH_CFG_DIR"
  local had_logo=0 bak_logo=""
  if [ -f "$FETCH_LOGO_FILE" ]; then
    had_logo=1
    bak_logo=$(mktemp "${FETCH_CFG_DIR}/.logo_bak.XXXXXX") || bak_logo=""
    [ -n "$bak_logo" ] && mv -f "$FETCH_LOGO_FILE" "$bak_logo" 2>/dev/null || true
  fi

  local ok_prep=1
  if [ "$mode" = "custom" ]; then
    local src="$LOGOS_DIR/$name"
    if is_image_ext "$src" && command -v chafa &>/dev/null; then
      chafa --format symbols --symbols ascii --size 34x18 "$src" > "$FETCH_LOGO_FILE" 2>/dev/null || ok_prep=0
    elif [ -f "$src" ] && ! is_video_ext "$src"; then
      cp -f "$src" "$FETCH_LOGO_FILE" 2>/dev/null || ok_prep=0
    else
      ok_prep=0
    fi
  else
    _fetch_capture_logo_txt "$name" "$FETCH_LOGO_FILE" 2>/dev/null || ok_prep=0
  fi

  printf '\033[2J\033[H'
  echo -e "${C_CYAN_B}${C_BOLD}Spinning 3D Preview: ${name}${C_RST}  ${C_DIM}(press Ctrl+C or q to stop spinning)${C_RST}"
  echo ""
  local prev_int=""
  prev_int=$(trap -p INT 2>/dev/null || true)
  trap ':' INT
  if [ "$ok_prep" -eq 1 ]; then
    "$real_fetch" </dev/tty || true
  else
    "$real_fetch" -l "$name" </dev/tty || true
  fi
  if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
  rm -f "$FETCH_LOGO_FILE" 2>/dev/null || true
  if [ "$had_logo" -eq 1 ] && [ -n "$bak_logo" ] && [ -f "$bak_logo" ]; then
    mv -f "$bak_logo" "$FETCH_LOGO_FILE" 2>/dev/null || true
  fi
}

# Spinning 3D Logo Gallery for `fetch` (`fetch gallery` / `fetch tui` -> option 1)
fetch_gallery() {
  local mode="builtin"
  local logos=() builtin_orig=() custom_orig=() orig=()
  local page=1 per_page=15 total=0 filter="${1:-}"
  local name="" start=0 end=0 choice="" idx=0 cursor=0
  local cur_active="" toast="" own_alt=0
  local real_fetch=""
  real_fetch=$(_find_real_bin fetch 2>/dev/null || true)

  while IFS= read -r name; do
    [ -n "$name" ] && builtin_orig+=("$name")
  done < <(list_builtin_logos)
  while IFS= read -r name; do
    if [ -n "$name" ] && ! is_video_ext "$LOGOS_DIR/$name"; then
      custom_orig+=("$name")
    fi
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

  cur_active=$(_fetch_get_logo_name)

  while true; do
    _cursor_hide
    local total_pages=$(( (total + per_page - 1) / per_page ))
    [ "$total_pages" -lt 1 ] && total_pages=1
    [ "$page" -gt "$total_pages" ] && page="$total_pages"
    [ "$page" -lt 1 ] && page=1

    start=$(( (page - 1) * per_page ))
    end=$(( start + per_page - 1 ))
    [ "$end" -ge "$total" ] && end=$(( total - 1 ))
    local page_len=$(( end - start + 1 ))
    [ "$cursor" -ge "$page_len" ] && cursor=$(( page_len - 1 ))
    [ "$cursor" -lt 0 ] && cursor=0

    local src_lbl="Built-in 3D"
    [ "$mode" = "custom" ] && src_lbl="Custom"

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Fetch Spinning Logo Gallery ${C_DIM}[${src_lbl}] (${page}/${total_pages})${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    if [ -n "$real_fetch" ]; then
      _frame_add "  ${C_DIM}Active: ${C_GREEN_B}${cur_active}${C_RST}  ${C_DIM}(3D spin ready)${C_RST}"
    else
      _frame_add "  ${C_DIM}Active: ${cur_active}  (${C_YELLOW_B}areofyl/fetch not installed${C_DIM})${C_RST}"
    fi
    [ -n "$filter" ] && _frame_add "  ${C_DIM}Filter: ${C_YELLOW_B}${filter}${C_RST} ${C_DIM}(${total} matches)${C_RST}"
    local row=0
    for ((i=start; i<=end; i++)); do
      local mark=" "
      [ "${logos[$i]}" = "$cur_active" ] && mark="${C_GREEN_B}*${C_RST}"
      _hit_add "$_FRAME_ROW" 1 "$TUI_W" "row:${row}"
      if [ "$row" -eq "$cursor" ]; then
        _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG}${mark}${C_WHITE}${C_BOLD}${logos[$i]}${C_RST}"
      else
        _f_gpad " ${mark}${logos[$i]}"
      fi
      row=$((row + 1))
    done
    local pad_rows=$(( per_page - page_len ))
    for ((j=0; j<pad_rows; j++)); do
      _frame_add "${C_CYAN_B}║${C_RST}                                                         ${C_CYAN_B}║${C_RST}"
    done
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Spin 3D  [Wheel/↑↓] Move  [a] Apply  [Tab] Custom  [/] Search  [x] Rand  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    choice=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          row:*) cursor="${_HIT_MATCH#row:}"; _KEY="ENTER" ;;
        esac
      else
        continue
      fi
    fi
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K|WHEEL_UP)
        if [ "$cursor" -gt 0 ]; then
          cursor=$((cursor - 1))
        elif [ "$page" -gt 1 ]; then
          page=$((page - 1)); cursor=$((per_page - 1))
        fi
        continue ;;
      DOWN|j|J|WHEEL_DOWN)
        if [ "$cursor" -lt $((page_len - 1)) ]; then
          cursor=$((cursor + 1))
        elif [ "$page" -lt "$total_pages" ]; then
          page=$((page + 1)); cursor=0
        fi
        continue ;;
      RIGHT|n|N|PGDN)
        [ "$page" -lt "$total_pages" ] && { page=$((page + 1)); cursor=0; }
        continue ;;
      LEFT|p|P|PGUP)
        [ "$page" -gt 1 ] && { page=$((page - 1)); cursor=0; }
        continue ;;
      HOME|g)   page=1; cursor=0; continue ;;
      END|G)    page="$total_pages"; cursor=0; continue ;;
      MOUSE_RIGHT) break ;;
      TAB)
        if [ "$mode" = "builtin" ]; then
          if [ ${#custom_orig[@]} -gt 0 ]; then
            mode="custom"; orig=("${custom_orig[@]}")
          else
            toast="No custom ASCII logos in $LOGOS_DIR"
          fi
        else
          mode="builtin"; orig=("${builtin_orig[@]}")
        fi
        filter=""; logos=("${orig[@]}"); total=${#logos[@]}; page=1; cursor=0; continue ;;
      "/")
        _cursor_show
        local q=""
        read -r -p "$(echo -e "${C_CYAN_B}/${C_RST} Search logos (empty clears): ")" q </dev/tty
        filter="$q"
        if [ -z "$filter" ]; then
          logos=("${orig[@]}")
        else
          logos=()
          shopt -s nocasematch
          for name in "${orig[@]}"; do
            [[ "$name" == *"$filter"* ]] && logos+=("$name")
          done
          shopt -u nocasematch
          if [ ${#logos[@]} -eq 0 ]; then
            logos=("${orig[@]}"); filter=""; toast="No matches for '$q'"
          fi
        fi
        total=${#logos[@]}; page=1; cursor=0
        printf '\033[2J\033[H'; continue ;;
      a|A)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          _fetch_set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
          cur_active=$(_fetch_get_logo_name)
          toast="Applied spinning logo '${logos[$idx]}' to ~/.config/fetch/logo.txt!"
        fi
        continue ;;
      r|R)
        _fetch_set_logo "auto" >/dev/null 2>&1 || true
        cur_active=$(_fetch_get_logo_name)
        toast="Reset fetch logo to auto-detect"
        continue ;;
      x|X)
        if [ "$total" -gt 0 ]; then
          idx=$(( total > 0 ? RANDOM % total : 0 ))
          page=$(( (idx / per_page) + 1 ))
          cursor=$(( idx % per_page ))
        fi
        continue ;;
      ENTER|SPACE)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          while true; do
            _cursor_show
            _fetch_spin_preview_live "$mode" "${logos[$idx]}"
            echo ""
            echo -e "  ${C_CYAN_B}Logo ($((idx + 1))/${total}): ${C_BOLD}${logos[$idx]}${C_RST}"
            echo -e "  ${C_DIM}[y/Enter] Apply to fetch  [s] Spin again  [←/→] Prev/Next  [x] Random  [q/Esc] Gallery${C_RST}"
            echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} ")"
            _read_key
            case "$_KEY" in
              y|Y|ENTER)
                _fetch_set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
                cur_active=$(_fetch_get_logo_name)
                toast="Applied spinning logo '${logos[$idx]}'!"
                break ;;
              s|S|SPACE) continue ;;
              RIGHT|n|N)
                idx=$(( (idx + 1) % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              LEFT|p|P)
                idx=$(( (idx - 1 + total) % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              x|X)
                idx=$(( total > 0 ? RANDOM % total : 0 ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              q|Q|ESC|*) break ;;
            esac
          done
          printf '\033[2J\033[H'
        fi ;;
      q|Q|ESC) break ;;
    esac
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

_fetch_quick_field_cmd() {
  local mod="$1"; shift
  local fkey="$mod" label=""
  case "$mod" in
    os|osname) fkey="os"; label="OS" ;;
    host) fkey="host"; label="Host" ;;
    kernel) fkey="kernel"; label="Kernel" ;;
    uptime) fkey="uptime"; label="Uptime" ;;
    packages|pkgs) fkey="packages"; label="Packages" ;;
    shell) fkey="shell"; label="Shell" ;;
    cpu) fkey="cpu"; label="CPU" ;;
    gpu) fkey="gpu"; label="GPU" ;;
    memory|ram|mem) fkey="memory"; label="Memory" ;;
    disk) fkey="disk"; label="Disk" ;;
    battery|bat) fkey="battery"; label="Battery" ;;
    de) fkey="de"; label="DE" ;;
    wm) fkey="wm"; label="WM" ;;
    terminal|term) fkey="terminal"; label="Terminal" ;;
    display|res|resolution) fkey="resolution"; label="Resolution" ;;
    localip|ip) fkey="local_ip"; label="Local IP" ;;
    publicip) fkey="public_ip"; label="Public IP" ;;
    *) fkey="$mod"; label="$mod" ;;
  esac
  _fetch_ensure_config
  if [ $# -eq 0 ]; then
    local cur_c=""
    cur_c=$(_fetch_get_kv "custom_${label}" "")
    if [ -n "$cur_c" ]; then
      echo "fetch custom_${label}=${cur_c}"
    elif _fetch_field_active "$fkey"; then
      echo "fetch field '${fkey}' is enabled (auto-detect)"
    else
      echo "fetch field '${fkey}' is disabled"
    fi
    echo "Tip: fetch $mod \"custom text\"  |  fetch $mod auto  |  fetch $mod off  |  fetch $mod on"
    return 0
  fi
  if [ $# -eq 1 ]; then
    case "$1" in
      auto|reset|default)
        _fetch_remove_kv "custom_${label}"
        _fetch_toggle_field "$fkey" on
        echo "Restored fetch field '$fkey' to auto-detect"
        return 0 ;;
      off|hide|disable|remove|rm|none)
        _fetch_remove_kv "custom_${label}"
        _fetch_toggle_field "$fkey" off
        echo "Disabled fetch field '$fkey'"
        return 0 ;;
      on|show|enable|add)
        _fetch_toggle_field "$fkey" on
        echo "Enabled fetch field '$fkey'"
        return 0 ;;
    esac
  fi
  _fetch_toggle_field "$fkey" off
  _fetch_set_kv "custom_${label}" "$*"
  echo "Set fetch custom_${label}=$*  (run 'fetch $mod auto' to restore real detection)"
}

tui_fetch() {
  _fetch_ensure_config
  local own_alt=0 sel=0 count=9 dirty=1 toast=""
  local real_fetch="" f_logo="" f_speed="" f_spin="" f_size="" f_shade="" f_col="" f_box=""
  real_fetch=$(_find_real_bin fetch 2>/dev/null || true)

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      f_logo=$(_fetch_get_logo_name)
      f_speed=$(_fetch_get_kv speed "1.0")
      f_spin=$(_fetch_get_kv spin "xy")
      f_size=$(_fetch_get_kv size "1.0")
      f_shade=$(_fetch_get_kv shading_mode "ascii")
      f_col=$(_fetch_get_kv label_color "cyan")
      f_box=$(_fetch_get_kv box "0")
      dirty=0
    fi

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Fetch 3D Config Manager  ${C_DIM}(~/.config/fetch)${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    if [ -n "$real_fetch" ]; then
      _frame_add "  ${C_DIM}Binary: ${C_GREEN_B}${real_fetch}${C_RST}"
    else
      _frame_add "  ${C_DIM}Binary: ${C_YELLOW_B}not installed${C_RST} ${C_DIM}(github.com/areofyl/fetch)${C_RST}"
    fi
    _frame_add "  ${C_DIM}Logo: ${C_WHITE}${f_logo}${C_RST}  ${C_DIM}spin:${f_spin} speed:${f_speed} size:${f_size} mode:${f_shade}${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Spinning 3D Logo Gallery (browse, live spin & apply)" 3
    _f_item 1 "$sel" "2" "Set Logo by name / file / auto"
    _f_item 2 "$sel" "3" "3D Spin & Geometry (speed, spin axis, size, depth, light)"
    _f_item 3 "$sel" "4" "Shading & Colors (${f_shade}, label:${f_col}, box:${f_box})"
    _f_item 4 "$sel" "5" "Fields & Custom Text (toggle fields or set custom values)"
    _f_item 5 "$sel" "6" "Preview live spinning fetch now" 2
    _f_item 6 "$sel" "7" "Edit ~/.config/fetch/config in \$EDITOR"
    _f_item 7 "$sel" "8" "Undo / Reset fetch config"
    _f_item 8 "$sel" "9" "Exit" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Select  [Wheel/↑↓] Move  [1-9/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G) sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; act=$((sel + 1)) ;;
          esac
        else
          continue
        fi ;;
      MOUSE_RIGHT|ESC) break ;;
      ENTER) act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|8|9|q|Q) act="$_KEY" ;;
      *) continue ;;
    esac

    case "$act" in
      1) fetch_gallery; dirty=1; printf '\033[2J\033[H' ;;
      2)
        _cursor_show
        local lname=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Distro logo name, ASCII file, or 'auto': ")" lname </dev/tty
        [ -n "$lname" ] && { _fetch_set_logo "$lname" || true; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      3)
        _cursor_show
        echo "Current 3D settings: speed=${f_speed}, spin=${f_spin}, size=${f_size}, depth=$(_fetch_get_kv depth 1.0), light=$(_fetch_get_kv light top-left), solid_edges=$(_fetch_get_kv solid_edges 1)"
        echo "  1) speed (e.g. 0.5, 1.0, 2.5)"
        echo "  2) spin axis (x, y, z, xy, xz, yz, xyz)"
        echo "  3) size (0.5 - 5.0)"
        echo "  4) depth (e.g. 0.5, 1.0, 2.0)"
        echo "  5) light (top-left, top-right, top, left, right, front, bottom-left, bottom-right)"
        echo "  6) solid_edges (0 or 1)"
        local gch="" gval=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-6 (empty to cancel): ")" gch </dev/tty
        case "$gch" in
          1) read -r -p "New speed: " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv speed "$gval"; toast="Set speed=$gval"; dirty=1; } ;;
          2) read -r -p "New spin (x/y/z/xy/xz/yz/xyz): " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv spin "$gval"; toast="Set spin=$gval"; dirty=1; } ;;
          3) read -r -p "New size (0.5-5.0): " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv size "$gval"; toast="Set size=$gval"; dirty=1; } ;;
          4) read -r -p "New depth: " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv depth "$gval"; toast="Set depth=$gval"; dirty=1; } ;;
          5) read -r -p "New light direction: " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv light "$gval"; toast="Set light=$gval"; dirty=1; } ;;
          6) read -r -p "solid_edges (1 or 0): " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv solid_edges "$gval"; toast="Set solid_edges=$gval"; dirty=1; } ;;
        esac
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        echo "Current colors & shading: shading_mode=${f_shade}, label_color=${f_col}, logo_outer=$(_fetch_get_kv logo_outer cyan), logo_inner=$(_fetch_get_kv logo_inner white), box=${f_box}, show_title=$(_fetch_get_kv show_title 1)"
        echo "  1) shading_mode (ascii, blocks, sextants)"
        echo "  2) label_color (red, green, yellow, blue, magenta, cyan, white, or ANSI)"
        echo "  3) logo_outer (3D side walls color)"
        echo "  4) logo_inner (3D front/back face color)"
        echo "  5) separator (title separator char)"
        echo "  6) Toggle box border (currently ${f_box})"
        echo "  7) Toggle show_title (currently $(_fetch_get_kv show_title 1))"
        local cch="" cval=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-7 (empty to cancel): ")" cch </dev/tty
        case "$cch" in
          1) read -r -p "shading_mode (ascii/blocks/sextants): " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv shading_mode "$cval"; toast="Set shading_mode=$cval"; dirty=1; } ;;
          2) read -r -p "label_color: " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv label_color "$cval"; toast="Set label_color=$cval"; dirty=1; } ;;
          3) read -r -p "logo_outer: " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv logo_outer "$cval"; toast="Set logo_outer=$cval"; dirty=1; } ;;
          4) read -r -p "logo_inner: " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv logo_inner "$cval"; toast="Set logo_inner=$cval"; dirty=1; } ;;
          5) read -r -p "separator: " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv separator "$cval"; toast="Set separator=$cval"; dirty=1; } ;;
          6) [ "$f_box" = "1" ] && { _fetch_set_kv box 0; toast="Box border OFF"; } || { _fetch_set_kv box 1; toast="Box border ON"; }; dirty=1 ;;
          7) [ "$(_fetch_get_kv show_title 1)" = "1" ] && { _fetch_set_kv show_title 0; toast="Title OFF"; } || { _fetch_set_kv show_title 1; toast="Title ON"; }; dirty=1 ;;
        esac
        printf '\033[2J\033[H' ;;
      5)
        _cursor_show
        echo "Fields in $FETCH_CFG_FILE:"
        local fld=""
        for fld in os host kernel uptime packages shell cpu gpu memory disk battery; do
          _fetch_field_active "$fld" && echo "  [x] $fld" || echo "  [ ] $fld"
        done
        echo ""
        echo "Enter a field name to toggle (e.g. 'battery'), or '<field> <text>' to set custom text (e.g. 'cpu butt' or 'cpu auto'):"
        local finp="" f1="" frest=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} ")" finp </dev/tty
        if [ -n "$finp" ]; then
          f1="${finp%% *}"
          if [[ "$finp" == *" "* ]]; then
            frest="${finp#* }"
            _fetch_quick_field_cmd "$f1" "$frest"
          else
            _fetch_toggle_field "$f1" toggle
            echo "Toggled field '$f1'"
          fi
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      6)
        _cursor_show
        printf '\033[2J\033[H'
        if [ -n "$real_fetch" ]; then
          echo -e "${C_DIM}Running live spinning fetch (press Ctrl+C or q to return)...${C_RST}"
          local prev_int=""
          prev_int=$(trap -p INT 2>/dev/null || true)
          trap ':' INT
          "$real_fetch" </dev/tty || true
          if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        else
          echo "areofyl/fetch is not installed yet. Install from: https://github.com/areofyl/fetch"
          _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      7)
        _cursor_show
        local ed="${VISUAL:-${EDITOR:-nano}}"
        _fetch_save_undo
        "$ed" "$FETCH_CFG_FILE" </dev/tty || true
        dirty=1; printf '\033[2J\033[H' ;;
      8)
        _cursor_show
        echo "  1) Undo last edit to $FETCH_CFG_FILE"
        echo "  2) Reset $FETCH_CFG_FILE to defaults (keeps backup)"
        local uch=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-2: ")" uch </dev/tty
        case "$uch" in
          1)
            if [ -f "$FETCH_UNDO_FILE" ]; then
              cp -f "$FETCH_UNDO_FILE" "$FETCH_CFG_FILE"
              toast="Undid last change to fetch config"
              dirty=1
            else
              toast="Nothing to undo"
            fi ;;
          2)
            cp -f "$FETCH_CFG_FILE" "$FETCH_CFG_DIR/config.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
            _fetch_write_default_config
            rm -f "$FETCH_LOGO_FILE" "$FETCH_LOGO_META" 2>/dev/null || true
            toast="Reset fetch config to defaults"
            dirty=1 ;;
        esac
        printf '\033[2J\033[H' ;;
      9|q|Q) break ;;
    esac
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

manage_fetch_cmd() {
  local sub="${1:-}"
  case "$sub" in
    "" )
      local real_fetch=""
      if real_fetch=$(_find_real_bin fetch 2>/dev/null); then
        exec "$real_fetch"
      else
        run_fetch_style
      fi ;;
    help|-h|--help)
      echo "Usage: fetch <command> [args]   (or: ff fetch <command> [args])"
      echo "Edits ~/.config/fetch/config and ~/.config/fetch/logo.txt for areofyl/fetch."
      echo ""
      echo "  tui|menu                Open the interactive Fetch 3D Config TUI"
      echo "  gallery|browse [term]   Open the Spinning 3D Logo Gallery (live 3D spin + apply)"
      echo "  logo <name|file|auto>   Set spinning 3D logo (~/.config/fetch/logo.txt)"
      echo "  speed <float>           Set 3D rotation speed (e.g. 1.5)"
      echo "  spin <axis>             Set rotation axes (x, y, z, xy, xz, yz, xyz)"
      echo "  size <float>            Set logo scale (0.5 - 5.0)"
      echo "  depth <float>           Set 3D extrusion depth"
      echo "  light <direction>       Set light direction (top-left, front, right, ...)"
      echo "  shading <mode>          Set shading_mode (ascii, blocks, sextants)"
      echo "  solid-edges <on|off>    Toggle solid extruded side walls"
      echo "  box <on|off>            Toggle Unicode info border box"
      echo "  title <on|off>          Toggle user@host title line"
      echo "  color <label|outer|inner> <c>  Set label_color, logo_outer, or logo_inner"
      echo "  separator <str>         Set title separator character"
      echo "  <field> \"<text>\"|auto|off|on   Quick-set or toggle a field (e.g. fetch cpu \"butt\")"
      echo "  custom <Name> <Value>   Add/update a custom_<Name>=<Value> line"
      echo "  status                  Show current ~/.config/fetch/config settings"
      echo "  edit                    Open ~/.config/fetch/config in \$EDITOR"
      echo "  undo / reset            Undo last edit or reset fetch config to defaults"
      echo "  style <preset>          One-shot fastfetch run (minimal/pfetch/neofetch/hardware/server/full)"
      return 0 ;;
    tui|menu|interactive) tui_fetch ;;
    gallery|browse|logos) shift; fetch_gallery "${1:-}" ;;
    list-logos) list_builtin_logos | head -n 100 ;;
    logo) shift; _fetch_set_logo "${1:-}" ;;
    speed) [ -n "${2:-}" ] && { _fetch_set_kv speed "$2"; echo "Set fetch speed=$2"; } || echo "speed=$(_fetch_get_kv speed 1.0)" ;;
    spin) [ -n "${2:-}" ] && { _fetch_set_kv spin "$2"; echo "Set fetch spin=$2"; } || echo "spin=$(_fetch_get_kv spin xy)" ;;
    size) [ -n "${2:-}" ] && { _fetch_set_kv size "$2"; echo "Set fetch size=$2"; } || echo "size=$(_fetch_get_kv size 1.0)" ;;
    depth) [ -n "${2:-}" ] && { _fetch_set_kv depth "$2"; echo "Set fetch depth=$2"; } || echo "depth=$(_fetch_get_kv depth 1.0)" ;;
    light) [ -n "${2:-}" ] && { _fetch_set_kv light "$2"; echo "Set fetch light=$2"; } || echo "light=$(_fetch_get_kv light top-left)" ;;
    shading|shading-mode) [ -n "${2:-}" ] && { _fetch_set_kv shading_mode "$2"; echo "Set fetch shading_mode=$2"; } || echo "shading_mode=$(_fetch_get_kv shading_mode ascii)" ;;
    solid-edges)
      case "${2:-}" in
        on|1|true) _fetch_set_kv solid_edges 1; echo "Set fetch solid_edges=1" ;;
        off|0|false) _fetch_set_kv solid_edges 0; echo "Set fetch solid_edges=0" ;;
        *) echo "solid_edges=$(_fetch_get_kv solid_edges 1)" ;;
      esac ;;
    box)
      case "${2:-}" in
        on|1|true) _fetch_set_kv box 1; echo "Set fetch box=1" ;;
        off|0|false) _fetch_set_kv box 0; echo "Set fetch box=0" ;;
        *) echo "box=$(_fetch_get_kv box 0)" ;;
      esac ;;
    title)
      case "${2:-}" in
        on|1|true) _fetch_set_kv show_title 1; echo "Set fetch show_title=1" ;;
        off|0|false) _fetch_set_kv show_title 0; echo "Set fetch show_title=0" ;;
        *) echo "show_title=$(_fetch_get_kv show_title 1)" ;;
      esac ;;
    color|colors)
      case "${2:-}" in
        label) [ -n "${3:-}" ] && { _fetch_set_kv label_color "$3"; echo "Set fetch label_color=$3"; } || echo "label_color=$(_fetch_get_kv label_color cyan)" ;;
        outer) [ -n "${3:-}" ] && { _fetch_set_kv logo_outer "$3"; echo "Set fetch logo_outer=$3"; } || echo "logo_outer=$(_fetch_get_kv logo_outer cyan)" ;;
        inner) [ -n "${3:-}" ] && { _fetch_set_kv logo_inner "$3"; echo "Set fetch logo_inner=$3"; } || echo "logo_inner=$(_fetch_get_kv logo_inner white)" ;;
        "") echo "label_color=$(_fetch_get_kv label_color cyan), logo_outer=$(_fetch_get_kv logo_outer cyan), logo_inner=$(_fetch_get_kv logo_inner white)" ;;
        *) _fetch_set_kv label_color "$2"; echo "Set fetch label_color=$2" ;;
      esac ;;
    separator|sep)
      [ -n "${2:-}" ] && { _fetch_set_kv separator "$2"; echo "Set fetch separator=$2"; } || echo "separator=$(_fetch_get_kv separator ─)" ;;
    custom)
      [ -z "${2:-}" ] || [ -z "${3:-}" ] && { echo "Usage: fetch custom <Name> <Value>"; return 1; }
      local cname="$2"; shift 2
      _fetch_set_kv "custom_${cname}" "$*"
      echo "Set fetch custom_${cname}=$*" ;;
    field|fields|module|modules)
      shift
      case "${1:-}" in
        ""|list)
          _fetch_ensure_config
          echo "Fields in $FETCH_CFG_FILE:"
          grep -Ev '^[[:space:]]*#|^[[:space:]]*$|=' "$FETCH_CFG_FILE" 2>/dev/null | sed 's/^/  /' || true ;;
        toggle) [ -n "${2:-}" ] && { _fetch_toggle_field "$2" toggle; echo "Toggled '$2'"; } ;;
        add|on) [ -n "${2:-}" ] && { _fetch_toggle_field "$2" on; echo "Enabled '$2'"; } ;;
        remove|rm|off) [ -n "${2:-}" ] && { _fetch_toggle_field "$2" off; echo "Disabled '$2'"; } ;;
        *) echo "Usage: fetch field <list|add|remove|toggle> [name]" ;;
      esac ;;
    status)
      _fetch_ensure_config
      local rf=""
      rf=$(_find_real_bin fetch 2>/dev/null || echo "not installed")
      echo "fetch binary:   $rf"
      echo "Config file:    $FETCH_CFG_FILE"
      echo "Spinning logo:  $(_fetch_get_logo_name)"
      echo "3D spin/speed:  spin=$(_fetch_get_kv spin xy), speed=$(_fetch_get_kv speed 1.0), size=$(_fetch_get_kv size 1.0), depth=$(_fetch_get_kv depth 1.0)"
      echo "Shading/light:  shading_mode=$(_fetch_get_kv shading_mode ascii), light=$(_fetch_get_kv light top-left), solid_edges=$(_fetch_get_kv solid_edges 1)"
      echo "Colors/UI:      label_color=$(_fetch_get_kv label_color cyan), logo_outer=$(_fetch_get_kv logo_outer cyan), logo_inner=$(_fetch_get_kv logo_inner white), box=$(_fetch_get_kv box 0)" ;;
    edit)
      _fetch_ensure_config; _fetch_save_undo
      "${VISUAL:-${EDITOR:-nano}}" "$FETCH_CFG_FILE" ;;
    backup)
      _fetch_ensure_config
      local bak="$FETCH_CFG_DIR/config.bak.$(date +%Y%m%d-%H%M%S)"
      cp -f "$FETCH_CFG_FILE" "$bak"
      echo "Backed up fetch config -> $bak" ;;
    undo)
      if [ -f "$FETCH_UNDO_FILE" ]; then
        cp -f "$FETCH_UNDO_FILE" "$FETCH_CFG_FILE"
        echo "Restored previous fetch config"
      else
        echo "Nothing to undo for fetch config"
      fi ;;
    reset)
      [ -f "$FETCH_CFG_FILE" ] && cp -f "$FETCH_CFG_FILE" "$FETCH_CFG_DIR/config.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
      _fetch_write_default_config
      rm -f "$FETCH_LOGO_FILE" "$FETCH_LOGO_META" 2>/dev/null || true
      echo "Reset ~/.config/fetch/config to defaults" ;;
    style)
      shift; run_fetch_style "$@" ;;
    default|minimal|pfetch|neofetch|hardware|server|full)
      run_fetch_style "$@" ;;
    os|osname|host|kernel|uptime|packages|pkgs|shell|cpu|gpu|memory|ram|mem|disk|battery|bat|de|wm|terminal|term|display|res|resolution|localip|ip|publicip)
      shift; _fetch_quick_field_cmd "$sub" "$@" ;;
    *)
      local real_fetch=""
      if real_fetch=$(_find_real_bin fetch 2>/dev/null); then
        exec "$real_fetch" "$@"
      else
        run_fetch_style "$@"
      fi ;;
  esac
}

# Neofetch Config Editor, Logo Gallery, TUI & Fastfetch Import
# Directly edits ~/.config/neofetch/config.conf when installed
NF_CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/neofetch"
NF_CFG_FILE="$NF_CFG_DIR/config.conf"
NF_UNDO_FILE="$NF_CFG_DIR/.undo_config.conf"

_nf_write_default_config() {
  mkdir -p "$NF_CFG_DIR"
  local real_nf=""
  if real_nf=$(_find_real_bin neofetch 2>/dev/null); then
    if "$real_nf" --print_config > "$NF_CFG_FILE" 2>/dev/null && [ -s "$NF_CFG_FILE" ]; then
      return 0
    fi
  fi
  cat > "$NF_CFG_FILE" << 'EOF'
# Neofetch config (~/.config/neofetch/config.conf)
# Managed by fastfetch-config (run 'neofetch tui' or 'neofetch gallery')

print_info() {
    info title
    info underline

    info "OS" distro
    info "Host" model
    info "Kernel" kernel
    info "Uptime" uptime
    info "Packages" packages
    info "Shell" shell
    info "Resolution" resolution
    info "DE" de
    info "WM" wm
    info "WM Theme" wm_theme
    info "Theme" theme
    info "Icons" icons
    info "Terminal" term
    info "Terminal Font" term_font
    info "CPU" cpu
    info "GPU" gpu
    info "Memory" memory

    # info "Disk" disk
    # info "Battery" battery
    # info "Song" song
    # info "Local IP" local_ip
    # info "Public IP" public_ip
    # info "Users" users
    # info "Locale" locale

    info cols
}

title_fqdn="off"
kernel_shorthand="on"
distro_shorthand="off"
os_arch="on"
uptime_shorthand="on"
memory_percent="off"
package_managers="on"
shell_path="off"
shell_version="on"
speed_type="bios_limit"
cpu_brand="on"
cpu_speed="on"
cpu_cores="logical"
cpu_temp="off"
gpu_brand="on"
gpu_type="all"
refresh_rate="off"
separator=":"
underline_enabled="on"
underline_char="-"
color_blocks="on"
block_width=3
block_height=1
colors=(distro)
bold="on"
image_backend="ascii"
image_source="auto"
ascii_distro="auto"
ascii_colors=(distro)
ascii_bold="on"
EOF
}

_nf_ensure_config() {
  mkdir -p "$NF_CFG_DIR"
  [ -f "$NF_CFG_FILE" ] || _nf_write_default_config
}

_nf_save_undo() {
  [ -f "$NF_CFG_FILE" ] && cp -f "$NF_CFG_FILE" "$NF_UNDO_FILE" 2>/dev/null || true
}

_nf_get_var() {
  local key="$1" def="${2:-}" val=""
  [ -f "$NF_CFG_FILE" ] || { printf '%s' "$def"; return 0; }
  val=$(awk -v k="$key" '
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      line = $0
      sub(/^[[:space:]]+/, "", line)
      if (index(line, k "=") == 1) {
        v = substr(line, length(k) + 2)
        sub(/[[:space:]]*#.*$/, "", v)
        sub(/[[:space:]]+$/, "", v)
        gsub(/^["'\'']|["'\'']$/, "", v)
        found = v
      }
    }
    END { if (found != "") print found }
  ' "$NF_CFG_FILE" 2>/dev/null || true)
  printf '%s' "${val:-$def}"
}

_nf_set_var() {
  local key="$1" val="$2" raw_mode="${3:-quoted}"
  _nf_ensure_config
  _nf_save_undo
  local rhs=""
  if [ "$raw_mode" = "raw" ]; then
    rhs="$val"
  else
    # Escape double quotes inside value
    local esc="${val//\"/\\\"}"
    rhs="\"${esc}\""
  fi
  local tmp_f=""
  tmp_f=$(mktemp "${NF_CFG_DIR}/.nf.XXXXXX") || return 1
  awk -v k="$key" -v rhs="$rhs" '
    BEGIN { done = 0 }
    {
      raw = $0
      trimmed = raw
      sub(/^[[:space:]]*#?[[:space:]]*/, "", trimmed)
      if (!done && index(trimmed, k "=") == 1) {
        print k "=" rhs
        done = 1
      } else {
        print raw
      }
    }
    END { if (!done) print k "=" rhs }
  ' "$NF_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$NF_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_nf_set_logo() {
  local target="${1:-}"
  if [ -z "$target" ]; then
    echo "Neofetch logo: ascii_distro=$(_nf_get_var ascii_distro auto), image_backend=$(_nf_get_var image_backend ascii), image_source=$(_nf_get_var image_source auto)"
    return 0
  fi
  _nf_ensure_config
  case "$target" in
    auto|reset|default)
      _nf_set_var image_backend "ascii"
      _nf_set_var image_source "auto"
      _nf_set_var ascii_distro "auto"
      echo "Reset Neofetch logo to auto-detect ($NF_CFG_FILE)"
      return 0 ;;
    off|none)
      _nf_set_var image_backend "off"
      echo "Disabled Neofetch logo (image_backend=\"off\" in $NF_CFG_FILE)"
      return 0 ;;
  esac

  local resolved=""
  if resolved=$(_resolve_logo_file "$target" 1 2>/dev/null); then
    if is_image_ext "$resolved"; then
      local be="chafa"
      in_kitty && be="kitty"
      _nf_set_var image_backend "$be"
      _nf_set_var image_source "$resolved"
      echo "Set Neofetch image logo -> $resolved (image_backend=\"$be\" in $NF_CFG_FILE)"
      return 0
    elif is_video_ext "$resolved"; then
      echo "Neofetch does not support video logos natively (use 'ff logo $target' for video logos)."
      return 1
    else
      _nf_set_var image_backend "ascii"
      _nf_set_var image_source "$resolved"
      echo "Set Neofetch custom ASCII logo -> $resolved ($NF_CFG_FILE)"
      return 0
    fi
  fi

  _nf_set_var image_backend "ascii"
  _nf_set_var image_source "auto"
  _nf_set_var ascii_distro "$target"
  echo "Set Neofetch ascii_distro=\"$target\" in $NF_CFG_FILE"
}

_nf_map_module() {
  local raw="$1"
  if [[ "$raw" =~ [A-Z] ]]; then
    raw=$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')
  fi
  case "$raw" in
    os|osname|distro) printf 'distro\tOS' ;;
    host|model) printf 'model\tHost' ;;
    kernel) printf 'kernel\tKernel' ;;
    uptime) printf 'uptime\tUptime' ;;
    packages|pkgs|pkg) printf 'packages\tPackages' ;;
    shell) printf 'shell\tShell' ;;
    display|res|resolution) printf 'resolution\tResolution' ;;
    de) printf 'de\tDE' ;;
    wm) printf 'wm\tWM' ;;
    wmtheme|wm_theme) printf 'wm_theme\tWM Theme' ;;
    theme) printf 'theme\tTheme' ;;
    icons) printf 'icons\tIcons' ;;
    terminal|term) printf 'term\tTerminal' ;;
    terminalfont|termfont|term_font) printf 'term_font\tTerminal Font' ;;
    cpu) printf 'cpu\tCPU' ;;
    gpu) printf 'gpu\tGPU' ;;
    memory|ram|mem) printf 'memory\tMemory' ;;
    disk) printf 'disk\tDisk' ;;
    battery|bat|batt) printf 'battery\tBattery' ;;
    song|music|player) printf 'song\tSong' ;;
    localip|ip|local_ip) printf 'local_ip\tLocal IP' ;;
    publicip|pubip|public_ip) printf 'public_ip\tPublic IP' ;;
    users) printf 'users\tUsers' ;;
    locale) printf 'locale\tLocale' ;;
    *) return 1 ;;
  esac
}

_nf_edit_print_info() {
  local nf_key="$1" label="$2" action="$3" custom_val="${4:-}"
  _nf_ensure_config
  _nf_save_undo
  local esc_val="${custom_val//\"/\\\"}"
  local tmp_f=""
  tmp_f=$(mktemp "${NF_CFG_DIR}/.nf.XXXXXX") || return 1
  awk -v k="$nf_key" -v lbl="$label" -v act="$action" -v val="$esc_val" '
    BEGIN { in_fn = 0; done = 0 }
    /^[[:space:]]*print_info\(\)/ { in_fn = 1; print; next }
    in_fn && /^[[:space:]]*}/ {
      if (!done) {
        if (act == "set") {
          printf "    prin \"%s\" \"%s\"\n", lbl, val
        } else if (act == "on" || act == "auto") {
          printf "    info \"%s\" %s\n", lbl, k
        }
        done = 1
      }
      in_fn = 0
      print
      next
    }
    in_fn {
      # Match either info "<lbl>" <k> (commented or not) or prin "<lbl>" ...
      if (!done && ($0 ~ "^[[:space:]]*#?[[:space:]]*info[[:space:]]+.*([[:space:]]|\")" k "([[:space:]]|$)" || $0 ~ "^[[:space:]]*#?[[:space:]]*prin[[:space:]]+\"" lbl "\"")) {
        if (act == "set") {
          printf "    prin \"%s\" \"%s\"\n", lbl, val
        } else if (act == "auto" || act == "on") {
          printf "    info \"%s\" %s\n", lbl, k
        } else if (act == "off") {
          printf "    # info \"%s\" %s\n", lbl, k
        }
        done = 1
        next
      }
      if (!done && $0 ~ /^[[:space:]]*info[[:space:]]+cols/) {
        if (act == "set") {
          printf "    prin \"%s\" \"%s\"\n", lbl, val
          done = 1
        } else if (act == "on" || act == "auto") {
          printf "    info \"%s\" %s\n", lbl, k
          done = 1
        }
      }
      print
      next
    }
    { print }
  ' "$NF_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$NF_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_nf_quick_module() {
  local mod="$1"; shift
  local mapped="" nf_key="" nf_lbl=""
  mapped=$(_nf_map_module "$mod") || { echo "Unknown Neofetch module: $mod"; return 1; }
  IFS=$'\t' read -r nf_key nf_lbl <<< "$mapped"
  _nf_ensure_config
  if [ $# -eq 0 ]; then
    echo "Current Neofetch '$nf_lbl' line in $NF_CFG_FILE:"
    grep -E "info[[:space:]].*${nf_key}([[:space:]]|$)|prin[[:space:]]+\"${nf_lbl}\"" "$NF_CFG_FILE" 2>/dev/null | head -n 3 || echo "  (not listed)"
    echo "Tip: neofetch $mod \"custom text\"  |  neofetch $mod auto  |  neofetch $mod off  |  neofetch $mod on"
    return 0
  fi
  if [ $# -eq 1 ]; then
    case "$1" in
      auto|reset|default)
        _nf_edit_print_info "$nf_key" "$nf_lbl" auto
        echo "Restored Neofetch '$nf_lbl' ($nf_key) to auto-detect in $NF_CFG_FILE"
        return 0 ;;
      off|hide|disable|remove|rm|none)
        _nf_edit_print_info "$nf_key" "$nf_lbl" off
        echo "Disabled Neofetch '$nf_lbl' in $NF_CFG_FILE"
        return 0 ;;
      on|show|enable|add)
        _nf_edit_print_info "$nf_key" "$nf_lbl" on
        echo "Enabled Neofetch '$nf_lbl' in $NF_CFG_FILE"
        return 0 ;;
    esac
  fi
  _nf_edit_print_info "$nf_key" "$nf_lbl" set "$*"
  echo "Set Neofetch $nf_lbl -> $* in $NF_CFG_FILE (run 'neofetch $mod auto' to restore)"
}

nf_gallery() {
  _nf_ensure_config
  local mode="builtin"
  local logos=() builtin_orig=() custom_orig=() orig=()
  local page=1 per_page=15 total=0 filter="${1:-}"
  local name="" start=0 end=0 idx=0 cursor=0
  local cur_active="" toast="" own_alt=0
  local real_nf=""
  real_nf=$(_find_real_bin neofetch 2>/dev/null || true)

  while IFS= read -r name; do
    [ -n "$name" ] && builtin_orig+=("$name")
  done < <(list_builtin_logos)
  while IFS= read -r name; do
    if [ -n "$name" ] && ! is_video_ext "$LOGOS_DIR/$name"; then
      custom_orig+=("$name")
    fi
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

  cur_active=$(_nf_get_var ascii_distro "auto")

  while true; do
    _cursor_hide
    local total_pages=$(( (total + per_page - 1) / per_page ))
    [ "$total_pages" -lt 1 ] && total_pages=1
    [ "$page" -gt "$total_pages" ] && page="$total_pages"
    [ "$page" -lt 1 ] && page=1
    start=$(( (page - 1) * per_page ))
    end=$(( start + per_page - 1 ))
    [ "$end" -ge "$total" ] && end=$(( total - 1 ))
    local page_len=$(( end - start + 1 ))
    [ "$cursor" -ge "$page_len" ] && cursor=$(( page_len - 1 ))
    [ "$cursor" -lt 0 ] && cursor=0

    local src_lbl="Distro"
    [ "$mode" = "custom" ] && src_lbl="Custom"

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Neofetch Logo Gallery ${C_DIM}[${src_lbl}] (${page}/${total_pages})${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _frame_add "  ${C_DIM}Active ascii_distro: ${C_GREEN_B}${cur_active}${C_RST}"
    [ -n "$filter" ] && _frame_add "  ${C_DIM}Filter: ${C_YELLOW_B}${filter}${C_RST} ${C_DIM}(${total} matches)${C_RST}"
    local row=0
    for ((i=start; i<=end; i++)); do
      local mark=" "
      [ "${logos[$i]}" = "$cur_active" ] && mark="${C_GREEN_B}*${C_RST}"
      _hit_add "$_FRAME_ROW" 1 "$TUI_W" "row:${row}"
      if [ "$row" -eq "$cursor" ]; then
        _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG}${mark}${C_WHITE}${C_BOLD}${logos[$i]}${C_RST}"
      else
        _f_gpad " ${mark}${logos[$i]}"
      fi
      row=$((row + 1))
    done
    local pad_rows=$(( per_page - page_len ))
    for ((j=0; j<pad_rows; j++)); do
      _frame_add "${C_CYAN_B}║${C_RST}                                                         ${C_CYAN_B}║${C_RST}"
    done
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Preview  [Wheel/↑↓] Move  [a] Apply  [Tab] Custom  [/] Search  [x] Rand  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          row:*) cursor="${_HIT_MATCH#row:}"; _KEY="ENTER" ;;
        esac
      else
        continue
      fi
    fi
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)
        if [ "$cursor" -gt 0 ]; then
          cursor=$((cursor - 1))
        elif [ "$page" -gt 1 ]; then
          page=$((page - 1)); cursor=$((per_page - 1))
        fi
        continue ;;
      DOWN|j|J|WHEEL_DOWN)
        if [ "$cursor" -lt $((page_len - 1)) ]; then
          cursor=$((cursor + 1))
        elif [ "$page" -lt "$total_pages" ]; then
          page=$((page + 1)); cursor=0
        fi
        continue ;;
      RIGHT|n|N|PGDN) [ "$page" -lt "$total_pages" ] && { page=$((page + 1)); cursor=0; }; continue ;;
      LEFT|p|P|PGUP) [ "$page" -gt 1 ] && { page=$((page - 1)); cursor=0; }; continue ;;
      MOUSE_RIGHT) break ;;
      TAB)
        if [ "$mode" = "builtin" ]; then
          [ ${#custom_orig[@]} -gt 0 ] && { mode="custom"; orig=("${custom_orig[@]}"); } || toast="No custom files in $LOGOS_DIR"
        else
          mode="builtin"; orig=("${builtin_orig[@]}")
        fi
        filter=""; logos=("${orig[@]}"); total=${#logos[@]}; page=1; cursor=0; continue ;;
      "/")
        _cursor_show
        local q=""
        read -r -p "$(echo -e "${C_CYAN_B}/${C_RST} Search logos (empty clears): ")" q </dev/tty
        filter="$q"
        if [ -z "$filter" ]; then
          logos=("${orig[@]}")
        else
          logos=()
          shopt -s nocasematch
          for name in "${orig[@]}"; do
            [[ "$name" == *"$filter"* ]] && logos+=("$name")
          done
          shopt -u nocasematch
          [ ${#logos[@]} -eq 0 ] && { logos=("${orig[@]}"); filter=""; toast="No matches for '$q'"; }
        fi
        total=${#logos[@]}; page=1; cursor=0; printf '\033[2J\033[H'; continue ;;
      a|A)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          _nf_set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
          cur_active="${logos[$idx]}"
          toast="Applied '${logos[$idx]}' to ~/.config/neofetch/config.conf!"
        fi
        continue ;;
      x|X)
        if [ "$total" -gt 0 ]; then
          idx=$(( total > 0 ? RANDOM % total : 0 ))
          page=$(( (idx / per_page) + 1 ))
          cursor=$(( idx % per_page ))
        fi
        continue ;;
      ENTER|SPACE)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          while true; do
            _cursor_show
            printf '\033[2J\033[H'
            in_kitty && printf '\033_Ga=d,d=A\033\\' || true
            echo -e "\n  ${C_CYAN}╭${_TUI_BAR_S}╮${C_RST}"
            echo -e "  ${C_CYAN}│${C_RST} ${C_BOLD}Neofetch Preview ($((idx + 1))/${total}):${C_RST} ${C_CYAN_B}${logos[$idx]}${C_RST}"
            echo -e "  ${C_CYAN}╰${_TUI_BAR_S}╯${C_RST}\n"
            if [ -n "$real_nf" ]; then
              if [ "$mode" = "custom" ]; then
                "$real_nf" --source "$LOGOS_DIR/${logos[$idx]}" 2>&1 || true
              else
                "$real_nf" --ascii_distro "${logos[$idx]}" 2>&1 || true
              fi
            else
              if [ "$mode" = "custom" ]; then
                fastfetch --config "$CONFIG_FILE" --logo-type file --logo "$LOGOS_DIR/${logos[$idx]}" --pipe false 2>&1 || true
              else
                fastfetch --config "$CONFIG_FILE" --logo-type builtin --logo "${logos[$idx]}" --pipe false 2>&1 || true
              fi
            fi
            echo -e "\n  ${C_DIM}${_TUI_BAR_S}${C_RST}"
            echo -e "  ${C_DIM}[y/Enter] Apply to neofetch  [←/→] Prev/Next  [x] Random  [q/Esc] Gallery${C_RST}"
            echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} ")"
            _read_key
            case "$_KEY" in
              y|Y|ENTER)
                _nf_set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
                cur_active="${logos[$idx]}"
                toast="Applied '${logos[$idx]}' to ~/.config/neofetch/config.conf!"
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
                idx=$(( total > 0 ? RANDOM % total : 0 ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              q|Q|ESC|*) break ;;
            esac
          done
          printf '\033[2J\033[H'
        fi ;;
      q|Q|ESC) break ;;
    esac
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

tui_neofetch() {
  _nf_ensure_config
  local own_alt=0 sel=0 count=9 dirty=1 toast=""
  local real_nf="" nf_distro="" nf_be="" nf_src="" nf_sep="" nf_blk=""
  real_nf=$(_find_real_bin neofetch 2>/dev/null || true)

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      nf_distro=$(_nf_get_var ascii_distro "auto")
      nf_be=$(_nf_get_var image_backend "ascii")
      nf_src=$(_nf_get_var image_source "auto")
      nf_sep=$(_nf_get_var separator ":")
      nf_blk=$(_nf_get_var color_blocks "on")
      dirty=0
    fi

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Neofetch Config Manager  ${C_DIM}(~/.config/neofetch)${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    if [ -n "$real_nf" ]; then
      _frame_add "  ${C_DIM}Binary: ${C_GREEN_B}${real_nf}${C_RST}"
    else
      _frame_add "  ${C_DIM}Binary: ${C_YELLOW_B}not installed${C_RST} ${C_DIM}('neofetch' falls back to fastfetch)${C_RST}"
    fi
    _frame_add "  ${C_DIM}Distro: ${C_WHITE}${nf_distro}${C_RST}  ${C_DIM}backend:${nf_be} sep:'${nf_sep}' blocks:${nf_blk}${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Neofetch Logo Gallery (browse, preview & apply)" 3
    _f_item 1 "$sel" "2" "Set Logo / Distro / Image / auto / off"
    _f_item 2 "$sel" "3" "Quick-edit module text (e.g. cpu \"butt\", os \"MyOS\")"
    _f_item 3 "$sel" "4" "Toggle modules in print_info()"
    _f_item 4 "$sel" "5" "Display & Backend (backend, separator, bold, blocks)"
    _f_item 5 "$sel" "6" "Preview neofetch now" 2
    _f_item 6 "$sel" "7" "Import ~/.config/neofetch/config.conf into Fastfetch (ff)"
    _f_item 7 "$sel" "8" "Edit config.conf in \$EDITOR / Undo / Reset"
    _f_item 8 "$sel" "9" "Exit" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Select  [Wheel/↑↓] Move  [1-9/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G) sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; act=$((sel + 1)) ;;
          esac
        else
          continue
        fi ;;
      MOUSE_RIGHT|ESC) break ;;
      ENTER) act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|8|9|q|Q) act="$_KEY" ;;
      *) continue ;;
    esac

    case "$act" in
      1) nf_gallery; dirty=1; printf '\033[2J\033[H' ;;
      2)
        _cursor_show
        local nlogo=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Distro name, file path, 'auto', or 'off': ")" nlogo </dev/tty
        [ -n "$nlogo" ] && { _nf_set_logo "$nlogo" || true; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      3)
        _cursor_show
        echo "Examples: 'cpu butt', 'os MyOS 95', 'gpu RTX 9090', 'cpu auto', 'gpu off'"
        local qin="" qm="" qv=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Module and value: ")" qin </dev/tty
        if [ -n "$qin" ]; then
          qm="${qin%% *}"
          if [[ "$qin" == *" "* ]]; then
            qv="${qin#* }"
            _nf_quick_module "$qm" "$qv" || true
          else
            _nf_quick_module "$qm" || true
          fi
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        echo "Toggle a module on or off in print_info():"
        echo "  Modules: os, host, kernel, uptime, packages, shell, display, de, wm, theme, icons, terminal, cpu, gpu, memory, disk, battery, song, localip, publicip, users, locale"
        local tm="" tact=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Module name (e.g. battery): ")" tm </dev/tty
        if [ -n "$tm" ]; then
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Action (on / off / auto): ")" tact </dev/tty
          [ -n "$tact" ] && { _nf_quick_module "$tm" "$tact" || true; dirty=1; _tui_pause; }
        fi
        printf '\033[2J\033[H' ;;
      5)
        _cursor_show
        echo "  1) image_backend (ascii, kitty, chafa, off) [current: ${nf_be}]"
        echo "  2) separator [current: '${nf_sep}']"
        echo "  3) Toggle color_blocks [current: ${nf_blk}]"
        echo "  4) Toggle ascii_bold [current: $(_nf_get_var ascii_bold on)]"
        echo "  5) Toggle underline_enabled [current: $(_nf_get_var underline_enabled on)]"
        local dch="" dval=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-5: ")" dch </dev/tty
        case "$dch" in
          1) read -r -p "image_backend (ascii/kitty/chafa/off): " dval </dev/tty; [ -n "$dval" ] && { _nf_set_var image_backend "$dval"; toast="Set image_backend=$dval"; dirty=1; } ;;
          2) read -r -p "separator (e.g. '->' or ':'): " dval </dev/tty; [ -n "$dval" ] && { _nf_set_var separator "$dval"; toast="Set separator=$dval"; dirty=1; } ;;
          3) [ "$nf_blk" = "on" ] && { _nf_set_var color_blocks off; toast="color_blocks=off"; } || { _nf_set_var color_blocks on; toast="color_blocks=on"; }; dirty=1 ;;
          4) [ "$(_nf_get_var ascii_bold on)" = "on" ] && { _nf_set_var ascii_bold off; toast="ascii_bold=off"; } || { _nf_set_var ascii_bold on; toast="ascii_bold=on"; }; dirty=1 ;;
          5) [ "$(_nf_get_var underline_enabled on)" = "on" ] && { _nf_set_var underline_enabled off; toast="underline_enabled=off"; } || { _nf_set_var underline_enabled on; toast="underline_enabled=on"; }; dirty=1 ;;
        esac
        printf '\033[2J\033[H' ;;
      6)
        _cursor_show
        printf '\033[2J\033[H'
        if [ -n "$real_nf" ]; then
          "$real_nf" || true
        else
          run_fetch_style neofetch || true
        fi
        echo ""; _tui_pause; printf '\033[2J\033[H' ;;
      7)
        _cursor_show
        import_neofetch_config "$NF_CFG_FILE" || true
        _tui_pause; printf '\033[2J\033[H' ;;
      8)
        _cursor_show
        echo "  1) Edit $NF_CFG_FILE in \$EDITOR"
        echo "  2) Undo last edit to $NF_CFG_FILE"
        echo "  3) Reset $NF_CFG_FILE to defaults (keeps backup)"
        local ech=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-3: ")" ech </dev/tty
        case "$ech" in
          1) _nf_save_undo; "${VISUAL:-${EDITOR:-nano}}" "$NF_CFG_FILE" </dev/tty || true; dirty=1 ;;
          2) [ -f "$NF_UNDO_FILE" ] && { cp -f "$NF_UNDO_FILE" "$NF_CFG_FILE"; toast="Undid last neofetch config change"; dirty=1; } || toast="Nothing to undo" ;;
          3) cp -f "$NF_CFG_FILE" "$NF_CFG_DIR/config.conf.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true; _nf_write_default_config; toast="Reset neofetch config.conf"; dirty=1 ;;
        esac
        printf '\033[2J\033[H' ;;
      9|q|Q) break ;;
    esac
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

import_neofetch_config() {
  local src=""
  src=$(_expand_path "${1:-$NF_CFG_FILE}")
  if [ ! -f "$src" ]; then
    echo "Neofetch config not found at: $src"
    echo "Pass a custom path with: ff neofetch import /path/to/config.conf"
    return 1
  fi

  backup_config "pre-neofetch-import-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true

  local mods_json="" sep="" ascii_d="" img_src="" img_be=""
  local line="" in_print=0 key="" mapped="" mod_list=()
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    [ -z "$line" ] && continue
    case "$line" in \#*) continue ;; esac

    case "$line" in
      print_info\(\)*) in_print=1; continue ;;
      "}") [ "$in_print" -eq 1 ] && in_print=0; continue ;;
    esac

    if [ "$in_print" -eq 1 ]; then
      case "$line" in
        info\ *)
          key=$(printf '%s' "$line" | awk '{print $NF}' | tr -d "\"'")
          mapped=""
          case "$key" in
            title) mapped="title" ;;
            underline) mapped="separator" ;;
            os|distro) mapped="os" ;;
            model|host) mapped="host" ;;
            kernel) mapped="kernel" ;;
            uptime) mapped="uptime" ;;
            packages) mapped="packages" ;;
            shell) mapped="shell" ;;
            resolution) mapped="display" ;;
            de) mapped="de" ;;
            wm) mapped="wm" ;;
            wm_theme) mapped="wmtheme" ;;
            theme) mapped="theme" ;;
            icons) mapped="icons" ;;
            term) mapped="terminal" ;;
            term_font) mapped="terminalfont" ;;
            cpu) mapped="cpu" ;;
            gpu) mapped="gpu" ;;
            memory) mapped="memory" ;;
            disk) mapped="disk" ;;
            battery) mapped="battery" ;;
            song) mapped="player" ;;
            local_ip) mapped="localip" ;;
            public_ip) mapped="publicip" ;;
            users) mapped="users" ;;
            locale) mapped="locale" ;;
            cols) mapped="colors" ;;
          esac
          [ -n "$mapped" ] && mod_list+=("$mapped") ;;
        cols*) mod_list+=("break" "colors") ;;
      esac
    else
      case "$line" in
        separator=*)
          sep="${line#separator=}"; sep="${sep%%#*}"
          sep="${sep#\"}"; sep="${sep%\"}"; sep="${sep#\'}"; sep="${sep%\'}" ;;
        ascii_distro=*)
          ascii_d="${line#ascii_distro=}"; ascii_d="${ascii_d%%#*}"
          ascii_d=$(printf '%s' "$ascii_d" | tr -d "\"' ") ;;
        image_source=*)
          img_src="${line#image_source=}"; img_src="${img_src%%#*}"
          img_src="${img_src#\"}"; img_src="${img_src%\"}"; img_src="${img_src#\'}"; img_src="${img_src%\'}" ;;
        image_backend=*)
          img_be="${line#image_backend=}"; img_be="${img_be%%#*}"
          img_be=$(printf '%s' "$img_be" | tr -d "\"' ") ;;
      esac
    fi
  done < "$src"

  local imported=0
  if [ ${#mod_list[@]} -gt 0 ]; then
    mods_json=$(printf '%s\n' "${mod_list[@]}" | jq -R . | jq -s '
      map(
        if . == "os" then {type: "os", keyIcon: "\uf17c"}
        elif . == "disk" then {type: "disk", folders: "/"}
        else .
        end
      )
    ')
    if [ -n "$mods_json" ]; then
      _SKIP_UNDO=1
      jq_apply --argjson m "$mods_json" '.modules = $m'
      _SKIP_UNDO=0
      echo "Imported ${#mod_list[@]} modules from $src"
      imported=1
    fi
  fi

  if [ -n "$sep" ]; then
    _SKIP_UNDO=1
    jq_apply --arg s " $sep " '.display.separator = $s'
    _SKIP_UNDO=0
    echo "Imported separator: '$sep'"
    imported=1
  fi

  if [ -n "$img_src" ] && [ "$img_src" != "auto" ] && [ "$img_src" != "ascii" ] && [ "$img_src" != "wallpaper" ]; then
    local exp_img=""
    exp_img=$(_expand_path "$img_src")
    if [ -f "$exp_img" ]; then
      _SKIP_UNDO=1
      set_logo "$exp_img"
      [ "$img_be" = "kitty" ] && set_kitty on "$exp_img"
      _SKIP_UNDO=0
      imported=1
    fi
  elif [ -n "$ascii_d" ] && [ "$ascii_d" != "auto" ]; then
    _SKIP_UNDO=1
    set_logo "$ascii_d"
    _SKIP_UNDO=0
    imported=1
  fi

  if [ "$imported" -eq 0 ]; then
    echo "No custom modules or logo overrides found in $src (applied neofetch preset instead)."
    apply_preset neofetch
  else
    ok "Neofetch config imported into Fastfetch! Run 'ff' to preview or 'ff undo' to revert."
  fi
}

run_neofetch_compat() {
  local sub="${1:-}"
  case "$sub" in
    help|-h|--help)
      echo "Usage: neofetch <command> [args]   (or: ff neofetch <command> [args])"
      echo "Edits ~/.config/neofetch/config.conf directly (runs real neofetch when installed)."
      echo ""
      echo "  tui|menu                Open the interactive Neofetch Config TUI"
      echo "  gallery|browse [term]   Open the Neofetch Logo Gallery (preview & apply)"
      echo "  logo <name|file|auto|off> Set ascii_distro or image_source in config.conf"
      echo "  <module> \"<text>\"|auto|off|on  Quick-edit print_info() (e.g. neofetch cpu \"butt\")"
      echo "  backend <ascii|kitty|chafa|off> Set image_backend in config.conf"
      echo "  separator <str>         Set separator in config.conf"
      echo "  status                  Show current ~/.config/neofetch/config.conf settings"
      echo "  edit                    Open ~/.config/neofetch/config.conf in \$EDITOR"
      echo "  undo / reset            Undo last edit or reset config.conf to defaults"
      echo "  import [path]           Import ~/.config/neofetch/config.conf into Fastfetch (ff)"
      echo "  apply                   Switch Fastfetch (ff) preset to Neofetch layout"
      echo "  real [args...]          Force-run the system neofetch binary"
      return 0 ;;
    tui|menu|interactive) tui_neofetch; return $? ;;
    gallery|browse|logos) shift; nf_gallery "${1:-}"; return $? ;;
    list-logos) list_builtin_logos | head -n 100; return 0 ;;
    logo) shift; _nf_set_logo "${1:-}"; return $? ;;
    backend|image)
      if [ -n "${2:-}" ]; then
        _nf_set_var image_backend "$2"
        echo "Set Neofetch image_backend=\"$2\" in $NF_CFG_FILE"
      else
        echo "image_backend=$(_nf_get_var image_backend ascii)"
      fi
      return 0 ;;
    separator|sep)
      if [ -n "${2:-}" ]; then
        _nf_set_var separator "$2"
        echo "Set Neofetch separator=\"$2\" in $NF_CFG_FILE"
      else
        echo "separator=$(_nf_get_var separator :)"
      fi
      return 0 ;;
    color|colors)
      if [ -n "${2:-}" ]; then
        shift
        _nf_set_var colors "($*)" raw
        echo "Set Neofetch colors=($*) in $NF_CFG_FILE"
      else
        echo "colors=$(_nf_get_var colors "(distro)")"
      fi
      return 0 ;;
    status)
      _nf_ensure_config
      local rnf=""
      rnf=$(_find_real_bin neofetch 2>/dev/null || echo "not installed")
      echo "neofetch binary: $rnf"
      echo "Config file:     $NF_CFG_FILE"
      echo "ascii_distro:    $(_nf_get_var ascii_distro auto)"
      echo "image_backend:   $(_nf_get_var image_backend ascii)"
      echo "image_source:    $(_nf_get_var image_source auto)"
      echo "separator:       $(_nf_get_var separator :)"
      echo "color_blocks:    $(_nf_get_var color_blocks on)"
      return 0 ;;
    edit)
      _nf_ensure_config; _nf_save_undo
      "${VISUAL:-${EDITOR:-nano}}" "$NF_CFG_FILE"
      return $? ;;
    backup)
      _nf_ensure_config
      local bak="$NF_CFG_DIR/config.conf.bak.$(date +%Y%m%d-%H%M%S)"
      cp -f "$NF_CFG_FILE" "$bak"
      echo "Backed up neofetch config -> $bak"
      return 0 ;;
    undo)
      if [ -f "$NF_UNDO_FILE" ]; then
        cp -f "$NF_UNDO_FILE" "$NF_CFG_FILE"
        echo "Restored previous neofetch config.conf"
      else
        echo "Nothing to undo for neofetch config.conf"
      fi
      return 0 ;;
    reset)
      [ -f "$NF_CFG_FILE" ] && cp -f "$NF_CFG_FILE" "$NF_CFG_DIR/config.conf.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
      _nf_write_default_config
      echo "Reset ~/.config/neofetch/config.conf to defaults"
      return 0 ;;
    apply|preset)
      apply_preset neofetch
      return $? ;;
    import)
      import_neofetch_config "${2:-}"
      return $? ;;
    real)
      shift
      local real_nf=""
      if real_nf=$(_find_real_bin neofetch 2>/dev/null); then
        exec "$real_nf" "$@"
      else
        echo "No system 'neofetch' binary found."
        return 1
      fi ;;
    os|osname|distro|host|model|kernel|uptime|packages|pkgs|pkg|shell|display|res|resolution|de|wm|wmtheme|wm_theme|theme|icons|terminal|term|terminalfont|termfont|term_font|cpu|gpu|memory|ram|mem|disk|battery|bat|batt|song|music|player|localip|ip|local_ip|publicip|pubip|public_ip|users|locale)
      shift; _nf_quick_module "$sub" "$@"
      return $? ;;
    --compat)
      shift ;;
    *)
      # If real neofetch is installed and caller ran `ff neofetch [flags]`, run real neofetch
      local real_nf=""
      if real_nf=$(_find_real_bin neofetch 2>/dev/null); then
        exec "$real_nf" "$@"
      fi ;;
  esac

  # Fallback when real neofetch isn't installed: translate flags & run fastfetch in Neofetch layout
  local ff_args=() arg=""
  while [ $# -gt 0 ]; do
    arg="$1"; shift
    case "$arg" in
      --off) ff_args+=(--logo none) ;;
      --ascii_distro|--ascii-distro)
        [ $# -gt 0 ] && { ff_args+=(--logo "$1"); shift; } ;;
      --ascii_distro=*|--ascii-distro=*)
        ff_args+=(--logo "${arg#*=}") ;;
      --source)
        [ $# -gt 0 ] && { ff_args+=(--logo "$1"); shift; } ;;
      --source=*)
        ff_args+=(--logo "${arg#*=}") ;;
      --stdout)
        ff_args+=(--logo none --pipe true) ;;
      --kitty)
        ff_args+=(--logo-type kitty-icat) ;;
      --chafa)
        ff_args+=(--chafa) ;;
      --config)
        if [ $# -gt 0 ]; then
          local cpath="$1"; shift
          case "$cpath" in
            *.json|*.jsonc) ff_args+=(--config "$cpath") ;;
            *) echo "Tip: import a Neofetch config.conf permanently with: ff neofetch import \"$cpath\"" >&2 ;;
          esac
        fi ;;
      *)
        ff_args+=("$arg") ;;
    esac
  done

  run_fetch_style neofetch "${ff_args[@]}"
}

# diff -u for GNU, BSD and busybox
_safe_diff() {
  local f1="$1" f2="$2"
  if command -v diff &>/dev/null; then
    if diff --color=auto -u /dev/null /dev/null >/dev/null 2>&1; then
      diff --color=auto -u "$f1" "$f2" || true
    else
      diff -u "$f1" "$f2" || true
    fi
  else
    echo "diff not found - install diffutils to see a proper diff"
    echo "--- $f1"
    cat "$f1"
    echo ""
    echo "+++ $f2"
    cat "$f2"
  fi
}

# Named Profiles (save, load, clone, rename, diff, export, delete)
manage_profile() {
  local sub="${1:-}" name="${2:-}" arg3="${3:-}"
  mkdir -p "$PROFILES_DIR"
  case "$sub" in
    list|"")
      shopt -s nullglob; local files=("$PROFILES_DIR"/*.jsonc); shopt -u nullglob
      if [ ${#files[@]} -eq 0 ]; then
        echo "No saved profiles in $PROFILES_DIR"
        echo "Save one with: ff profile save <name>"
        return 0
      fi
      echo "Saved profiles (${#files[@]}):"
      for f in "${files[@]}"; do
        local pmods=""
        pmods=$(jq_read -r '(.modules // []) | length' "$f" 2>/dev/null || echo "?")
        printf '  %-24s  (%2s mods, %s)\n' "$(basename "$f" .jsonc)" "$pmods" "$(stat_mtime_str "$f")"
      done ;;
    save|create)
      [ -z "$name" ] && { echo "Usage: ff profile save <name>"; return 1; }
      local slug=""
      slug=$(_safe_slug "$name") || { err "Invalid profile name: '$name'"; return 1; }
      cp -f "$CONFIG_FILE" "$PROFILES_DIR/$slug.jsonc"
      ok "Saved profile '$slug'" ;;
    load|use|apply)
      [ -z "$name" ] && { echo "Usage: ff profile load <name>"; return 1; }
      local slug=""
      slug=$(_safe_slug "$name") || { err "Invalid profile name: '$name'"; return 1; }
      local src="$PROFILES_DIR/$slug.jsonc"
      [ ! -f "$src" ] && { echo "Profile '$slug' not found"; return 1; }
      _push_undo_snapshot
      cp -f "$src" "$CONFIG_FILE"
      rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
      ok "Loaded profile '$slug'" ;;
    clone|cp|copy)
      [ -z "$name" ] || [ -z "$arg3" ] && { echo "Usage: ff profile clone <src> <dest>"; return 1; }
      local s1="" s2=""
      s1=$(_safe_slug "$name") || { err "Invalid source profile name"; return 1; }
      s2=$(_safe_slug "$arg3") || { err "Invalid destination profile name"; return 1; }
      [ ! -f "$PROFILES_DIR/$s1.jsonc" ] && { echo "Profile '$s1' not found"; return 1; }
      cp -f "$PROFILES_DIR/$s1.jsonc" "$PROFILES_DIR/$s2.jsonc"
      ok "Cloned profile '$s1' -> '$s2'" ;;
    rename|mv)
      [ -z "$name" ] || [ -z "$arg3" ] && { echo "Usage: ff profile rename <old> <new>"; return 1; }
      local s1="" s2=""
      s1=$(_safe_slug "$name") || { err "Invalid source profile name"; return 1; }
      s2=$(_safe_slug "$arg3") || { err "Invalid new profile name"; return 1; }
      [ ! -f "$PROFILES_DIR/$s1.jsonc" ] && { echo "Profile '$s1' not found"; return 1; }
      mv -f "$PROFILES_DIR/$s1.jsonc" "$PROFILES_DIR/$s2.jsonc"
      ok "Renamed profile '$s1' -> '$s2'" ;;
    diff)
      [ -z "$name" ] && { echo "Usage: ff profile diff <name> [other]"; return 1; }
      local s1="" s2="" f1="" f2="$CONFIG_FILE"
      s1=$(_safe_slug "$name") || { err "Invalid profile name"; return 1; }
      f1="$PROFILES_DIR/$s1.jsonc"
      [ ! -f "$f1" ] && { echo "Profile '$s1' not found"; return 1; }
      if [ -n "$arg3" ]; then
        s2=$(_safe_slug "$arg3") || { err "Invalid second profile name"; return 1; }
        f2="$PROFILES_DIR/$s2.jsonc"
        [ ! -f "$f2" ] && { echo "Profile '$s2' not found"; return 1; }
      fi
      _safe_diff "$f1" "$f2" ;;
    export)
      [ -z "$name" ] && { echo "Usage: ff profile export <name> [out.ffpack]"; return 1; }
      local s1=""
      s1=$(_safe_slug "$name") || { err "Invalid profile name"; return 1; }
      local src="$PROFILES_DIR/$s1.jsonc"
      [ ! -f "$src" ] && { echo "Profile '$s1' not found"; return 1; }
      local out="${arg3:-${s1}.ffpack}"
      local saved_cfg="$CONFIG_FILE"
      CONFIG_FILE="$src"
      export_config "$out"
      local rc=$?
      CONFIG_FILE="$saved_cfg"
      return "$rc" ;;
    delete|remove|rm)
      [ -z "$name" ] && { echo "Usage: ff profile delete <name>"; return 1; }
      local slug=""
      slug=$(_safe_slug "$name") || { err "Invalid profile name: '$name'"; return 1; }
      local src="$PROFILES_DIR/$slug.jsonc"
      [ ! -f "$src" ] && { echo "Profile '$slug' not found"; return 1; }
      rm -f "$src"
      echo "Deleted profile '$slug'" ;;
    *)
      echo "Usage: ff profile <list|save|load|clone|rename|diff|export|delete> [name] [arg]" ;;
  esac
}

# Shared concise config summary helper (used by status, stats, and diag)
_print_config_summary() {
  local logo_type="" logo_src="" mod_count="0" os_name=""
  IFS=$'\x1f' read -r logo_type logo_src mod_count os_name < <(jq_read -r '[.logo.type // "auto", (.logo.source // ""), ((.modules // []) | length | tostring), ([.modules[]? | select(type == "object" and (.type == "custom") and ((.key // "" | ascii_downcase) == "os")) | (.format // "")] | first // "")] | map(tostring) | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf 'auto\x1f\x1f0\x1f')
  local img_mode="disabled"
  is_image_type "$logo_type" && img_mode="enabled ($logo_type)"
  echo "  Version:    $VERSION"
  echo "  Config:     $CONFIG_FILE"
  echo "  Logo:       ${logo_src:-auto} ($logo_type)"
  echo "  Image:      $img_mode"
  [ -n "$os_name" ] || os_name=$(get_osname)
  echo "  OS name:    $os_name"
  echo "  Modules:    $mod_count"
  mkdir -p "$BACKUP_DIR" "$PROFILES_DIR"
  shopt -s nullglob
  local baks=("$BACKUP_DIR"/*.jsonc)
  local profs=("$PROFILES_DIR"/*.jsonc)
  shopt -u nullglob
  echo "  Backups:    ${#baks[@]}  |  Profiles: ${#profs[@]}  |  Undo depth: $(_undo_depth)"
}

show_diag() {
  local r=""
  r="$r$(command -v jq &>/dev/null && echo "jq: $(jq --version 2>/dev/null || echo '?')" || echo "jq: NOT FOUND")"
  r="$r\nfastfetch: $(fastfetch --version 2>/dev/null | head -n 1 || echo 'NOT FOUND')"
  r="$r\nBash: ${BASH_VERSION:-?}"
  r="$r\nShell: ${SHELL:-?} / Terminal: ${TERM:-?} (COLORTERM=${COLORTERM:-none})"
  r="$r\nLogos: $LOGOS_DIR ($([ -d "$LOGOS_DIR" ] && echo "$(ls "$LOGOS_DIR" 2>/dev/null | wc -l | tr -d ' ') files" || echo 'MISSING'))"
  local _and=0 _andc=0
  if [ -d "$ANIMS_DIR" ]; then
    shopt -s nullglob
    local -a _adirs=("$ANIMS_DIR"/*)
    shopt -u nullglob
    _andc=${#_adirs[@]}
    _and=0
    local _ad=""
    for _ad in "${_adirs[@]}"; do [ -d "$_ad" ] && _and=$((_and + 1)); done
  fi
  r="$r\nAnimations: $ANIMS_DIR ($_and folder(s))"
  r="$r\nJournal: $([ -s "$JOURNAL_FILE" ] && echo "$(wc -l < "$JOURNAL_FILE" | tr -d ' ') entries" || echo 'empty')"
  r="$r\nLogo cache: $([ -f "$LOGOS_CACHE" ] && echo "warm ($(($(wc -l < "$LOGOS_CACHE" | tr -d ' ') - 1)) logos)" || echo "cold")"
  echo -e "$r"
  if command -v jq &>/dev/null && [ -f "$CONFIG_FILE" ]; then
    echo "Config summary:"
    _print_config_summary
    echo "  Active mods: $(list_modules | tr '\n' ' ')"
  fi
}

# Backup / Restore
backup_config() {
  local name="${1:-}"
  [ -f "$CONFIG_FILE" ] || { err "No config file found at $CONFIG_FILE"; return 1; }
  mkdir -p "$BACKUP_DIR"
  if [ -z "$name" ]; then
    name="backup-$(date +%Y%m%d-%H%M%S)"
  else
    name=$(_safe_slug "$name") || { err "Invalid backup name"; return 1; }
  fi
  local dest="$BACKUP_DIR/$name.jsonc"
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Would save backup: $dest"
    return 0
  fi
  if [ -f "$dest" ]; then
    echo -n "Backup '$name' already exists. Overwrite? (y/N): "
    local ans=""
    read -r ans </dev/tty 2>/dev/null || { echo "Non-interactive shell - aborting"; return 0; }
    [ "$ans" != "y" ] && [ "$ans" != "Y" ] && { echo "Canceled"; return 0; }
  fi
  cp "$CONFIG_FILE" "$dest"
  echo "Backup saved: $dest"
}

# Memoised so one run pays for at most one `stat` per file.
_FF_SIG_CACHE=""
_FF_SIG_CACHE_FILE=""
_file_sig() {
  local f="${1:-}" out=""
  if [ -n "$_FF_SIG_CACHE" ] && [ "$_FF_SIG_CACHE_FILE" = "$f" ]; then
    printf '%s' "$_FF_SIG_CACHE"
    return 0
  fi
  if [ ! -e "$f" ]; then
    out="0:0"
  else
    out=$(stat -c '%Y:%s' "$f" 2>/dev/null || stat -f '%m:%z' "$f" 2>/dev/null || echo "0:0")
  fi
  _FF_SIG_CACHE="$out"
  _FF_SIG_CACHE_FILE="$f"
  printf '%s' "$out"
}
stat_mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0
}
stat_mtime_str() {
  local s=""
  s=$(stat -c "%y" "$1" 2>/dev/null) && { echo "${s%%.*}"; return 0; }
  stat -f "%Sm" "$1" 2>/dev/null || echo "unknown"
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
  [ -z "$name" ] && { err "No backup name specified"; return 1; }
  name=$(_safe_slug "$name") || { err "Invalid backup name"; return 1; }
  local src="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$src" ] && { err "Backup '$name' not found (use 'ff backup list' to see available backups)"; return 1; }
  if ! jq_read empty "$src" >/dev/null 2>&1; then
    err "Backup '$name' contains invalid JSON/JSONC - aborting restore"
    return 1
  fi
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Would restore backup '$name' -> $CONFIG_FILE:"
    diff -u "$CONFIG_FILE" "$src" 2>/dev/null || true
    return 0
  fi
  _push_undo_snapshot
  cp -f "$src" "$CONFIG_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  echo "Restored backup: $name"
}

remove_backup() {
  local name="${1:-}"
  [ -z "$name" ] && { echo "Usage: ff backup remove <name>"; return 0; }
  name=$(_safe_slug "$name") || { err "Invalid backup name"; return 1; }
  local file="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$file" ] && { err "Backup '$name' not found (see 'ff backup list')"; return 1; }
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
  else
    name=$(_safe_slug "$name") || { err "Invalid backup name"; return 1; }
  fi
  local src="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$src" ] && { err "Backup '$name' not found (see 'ff backup list')"; return 1; }
  _safe_diff "$src" "$CONFIG_FILE"
}

# Quick stats
show_stats() {
  echo -e "${C_BORDER}╭────────────────────────────────────────────────────────╮${C_RST}"
  echo -e "${C_BORDER}│${C_RST}  ${C_ACC_B}${C_BOLD}System & Config Overview${C_RST}                              ${C_BORDER}│${C_RST}"
  echo -e "${C_BORDER}╰────────────────────────────────────────────────────────╯${C_RST}"
  if command -v fastfetch &>/dev/null; then
    fastfetch --logo-type none --pipe 2>/dev/null | head -12 || echo "  (fastfetch unavailable)"
  fi
  echo
  echo -e "${C_ACC_B}${C_BOLD}Config Summary:${C_RST}"
  _print_config_summary
}

# Search config
search_config() {
  local term="${1:-}"
  [ -z "$term" ] && { echo "Usage: ff search <term>"; return 0; }
  local found=0 exact_m="" fuzzy_m=""
  local -a mods_all=()
  while IFS= read -r mod; do
    [ -n "$mod" ] && mods_all+=("$mod")
  done < <(list_modules)

  shopt -s nocasematch
  if [ "${#mods_all[@]}" -gt 0 ]; then
    for mod in "${mods_all[@]}"; do
      [[ "$mod" == *"$term"* ]] && exact_m+="${mod}"$'\n'
    done
  fi
  shopt -u nocasematch

  if [ -n "$exact_m" ]; then
    echo -e "${C_BOLD}Matching active modules:${C_RST}"
    while IFS= read -r mod; do
      [ -n "$mod" ] && echo "  $mod"
    done <<< "$exact_m"
    found=1
  elif [ "${#mods_all[@]}" -gt 0 ]; then
    fuzzy_m=$(printf '%s\n' "${mods_all[@]}" | _fuzzy_rank "$term" 12 1 2>/dev/null || true)
    if [ -n "$fuzzy_m" ]; then
      echo -e "${C_BOLD}Fuzzy-matching active modules:${C_RST}"
      while IFS= read -r mod; do
        [ -n "$mod" ] && echo "  $mod"
      done <<< "$fuzzy_m"
      found=1
    fi
  fi

  local cols exact_c="" fuzzy_c=""
  cols=$(get_colors 2>/dev/null || true)
  if [ -n "$cols" ]; then
    shopt -s nocasematch
    while IFS= read -r c; do
      [[ "$c" == *"$term"* ]] && exact_c+="${c}"$'\n'
    done <<< "$cols"
    shopt -u nocasematch
    if [ -n "$exact_c" ]; then
      echo -e "${C_BOLD}Matching logo colors:${C_RST}"
      while IFS= read -r c; do
        [ -n "$c" ] && echo "  $c"
      done <<< "$exact_c"
      found=1
    else
      fuzzy_c=$(printf '%s\n' "$cols" | _fuzzy_rank "$term" 8 1 2>/dev/null || true)
      if [ -n "$fuzzy_c" ]; then
        echo -e "${C_BOLD}Fuzzy-matching logo colors:${C_RST}"
        while IFS= read -r c; do
          [ -n "$c" ] && echo "  $c"
        done <<< "$fuzzy_c"
        found=1
      fi
    fi
  fi

  local known_c=""
  known_c=$(printf '%s\n' "${COLOR_NAMES[@]+"${COLOR_NAMES[@]}"}" | _fuzzy_rank "$term" 10 1 2>/dev/null || true)
  if [ -n "$known_c" ]; then
    echo -e "${C_BOLD}Matching color palette names:${C_RST}"
    while IFS= read -r c; do
      [ -n "$c" ] && echo -e "  $(_hex_swatch "$c") $c"
    done <<< "$known_c"
    found=1
  fi

  if [ "$found" -eq 0 ]; then
    echo "  No matches found"
  fi
}

# Open config in $EDITOR with post-edit validation & auto-revert
edit_config() {
  local ed="${VISUAL:-${EDITOR:-}}"
  if [ -z "$ed" ]; then
    for cand in nano vim nvim vi; do
      command -v "$cand" &>/dev/null && { ed="$cand"; break; }
    done
  fi
  [ -z "$ed" ] && die "No editor found - set \$EDITOR"
  _push_undo_snapshot
  while true; do
    "$ed" "$CONFIG_FILE"
    if jq_read . "$CONFIG_FILE" >/dev/null 2>&1; then
      rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
      ok "Config saved and validated"
      return 0
    fi
    warn "Invalid JSON/JSONC syntax detected in $CONFIG_FILE!"
    if [ -t 0 ]; then
      local ans=""
      read -r -p "[r] Re-edit, [u] Auto-revert to previous, or [k] Keep anyway? [r/U/k]: " ans </dev/tty 2>/dev/null || ans="u"
      case "$ans" in
        r|R) continue ;;
        k|K) warn "Kept broken config (run 'ff undo' to revert)"; return 1 ;;
        *)   undo_last >/dev/null 2>&1 || true; ok "Auto-reverted to previous valid config"; return 1 ;;
      esac
    else
      undo_last >/dev/null 2>&1 || true
      warn "Non-interactive shell - auto-reverted broken config"
      return 1
    fi
  done
}

# Self-update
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
    # A cut-off download would otherwise run up to wherever it stopped.
    if ! bash -n "$tmp_inst" 2>/dev/null; then
      rm -f "$tmp_inst"
      err "The download is incomplete. Try again."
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

  if [ "$mode" = "force" ] || [ "$mode" = "--force" ] || [ "$mode" = "-f" ] || [ "$target" = "force" ] || [ "$target" = "--force" ] || [ "$target" = "-f" ]; then
    echo "Force-reinstalling the latest stable build..."
    do_install "$STABLE_SCRIPT"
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
  remote_version=$(curl -fsSL --connect-timeout 5 --max-time 10 "$VERSION_FILE" 2>/dev/null | tr -d '[:space:]' || true)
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
  [ -d "$BACKUP_DIR" ] || mkdir -p "$BACKUP_DIR"
  local cache_file="$BACKUP_DIR/.update_check" remote_version=""
  if [ -f "$cache_file" ]; then
    local now="${EPOCHSECONDS:-}"
    [ -z "$now" ] && now=$(date +%s)
    local age=$(( now - $(stat_mtime "$cache_file") ))
    if [ "$age" -lt 86400 ]; then
      IFS= read -r remote_version < "$cache_file" 2>/dev/null || true
      remote_version="${remote_version//[[:space:]]/}"
      if [ -n "$remote_version" ] && version_lt "$VERSION" "$remote_version"; then
        echo "[update] Version $remote_version available! Run 'ff update' to install the latest build."
      fi
      return 0
    fi
  fi
  # Refresh update cache asynchronously so `ff` never blocks on network latency
  (
    rv=$(curl -fsSL --connect-timeout 2 --max-time 3 \
      "https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/autoupdate_latestversion" 2>/dev/null \
      | tr -d '[:space:]' || true)
    [ -n "$rv" ] && printf '%s\n' "$rv" > "$cache_file"
  ) >/dev/null 2>&1 &
}

# Logo preview / export / import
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

_ffpack_export() {
  local out_file="$1"
  command -v python3 &>/dev/null || { echo "Error: python3 is required for .ffpack export"; return 1; }
  _detect_term_caps 0 0
  local caps_tsv="${CAP_PROTO}"$'\t'"${CAP_COLOR}"$'\t'"${CAP_SSH}"$'\t'"${CAP_TIER}"
  python3 -c '
import datetime, hashlib, io, json, os, re, sys, tarfile

out_path, cfg_file, cfg_dir, logos_dir, version, caps_tsv, yt_idx_file, yt_hist_file, active_fx_file, anims_dir, active_anim_file = sys.argv[1:12]
c_proto, c_color, c_ssh, c_tier = (caps_tsv.split("\t") + ["ascii", "256", "0", "256-ascii"])[:4]

def strip_jsonc(text):
    out = []
    i, n = 0, len(text)
    in_str = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1]); i += 2; continue
            if ch == "\"":
                in_str = False
            i += 1
        else:
            if ch == "\"":
                in_str = True; out.append(ch); i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "/":
                while i < n and text[i] != "\n":
                    i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "*":
                i += 2
                while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                    i += 1
                i += 2
            else:
                out.append(ch); i += 1
    cleaned = "".join(out)
    cleaned = re.sub(r",(\s*[}\]])", r"\1", cleaned)
    return cleaned

if not os.path.isfile(cfg_file):
    sys.stderr.write(f"Error: config file not found: {cfg_file}\n")
    sys.exit(1)

raw_cfg = open(cfg_file, "r", encoding="utf-8").read()
cfg_obj = json.loads(strip_jsonc(raw_cfg))

bundled_files = []  # (arcname, src_path, kind)
seen_arc = set()
def add_asset(arcname, src_path, kind):
    if arcname in seen_arc or not os.path.isfile(src_path):
        return
    if os.path.islink(src_path):
        src_path = os.path.realpath(src_path)
        if not os.path.isfile(src_path):
            return
    seen_arc.add(arcname)
    bundled_files.append((arcname, src_path, kind))

# Rewrite active logo.source to portable placeholder if it points to a local file
logo_obj = cfg_obj.get("logo")
if isinstance(logo_obj, dict):
    lsrc = str(logo_obj.get("source") or "")
    if lsrc:
        exp = os.path.expanduser(lsrc)
        if os.path.isfile(exp):
            base = os.path.basename(exp)
            add_asset(f"assets/logos/{base}", exp, "logo")
            logo_obj["source"] = f"__FFPACK_LOGOS__/{base}"

# Bundle custom logos/videos/shaders/sounds from LOGOS_DIR (skip temp files & giant >40MB blobs unless active)
if os.path.isdir(logos_dir):
    for fn in sorted(os.listdir(logos_dir)):
        if fn.startswith("."):
            continue
        fp = os.path.join(logos_dir, fn)
        if not os.path.isfile(fp):
            continue
        sz = os.path.getsize(fp)
        if sz > 41943040 and f"assets/logos/{fn}" not in seen_arc:
            continue
        ext = os.path.splitext(fn)[1].lower()
        kind = "video" if ext in (".mp4", ".webm", ".mkv", ".mov", ".gif") else ("sound" if ext in (".mp3", ".wav", ".ogg", ".flac", ".m4a") else "logo")
        add_asset(f"assets/logos/{fn}", fp, kind)

# Bundle animations: each one is a folder of plain-text frames plus a meta file
anim_assets = 0
if os.path.isdir(anims_dir):
    for aname in sorted(os.listdir(anims_dir)):
        adir = os.path.join(anims_dir, aname)
        if aname.startswith(".") or not os.path.isdir(adir):
            continue
        for fn in sorted(os.listdir(adir)):
            fp = os.path.join(adir, fn)
            if fn.startswith(".") or not os.path.isfile(fp):
                continue
            if os.path.getsize(fp) > 2097152:
                continue
            add_asset(f"assets/anims/{aname}/{fn}", fp, "anim")
            anim_assets += 1

active_anim_val = ""
if os.path.isfile(active_anim_file):
    try:
        active_anim_val = open(active_anim_file, "r", encoding="utf-8").read().strip()
    except Exception:
        active_anim_val = ""

fx_prefs = os.path.join(cfg_dir, ".fx_prefs.json")
if os.path.isfile(fx_prefs):
    add_asset("assets/fx_prefs.json", fx_prefs, "shader")

active_fx_val = ""
if os.path.isfile(active_fx_file):
    try:
        active_fx_val = open(active_fx_file, "r", encoding="utf-8").read().strip()
    except Exception:
        active_fx_val = ""

yt_presets = []
if os.path.isfile(yt_idx_file):
    add_asset("assets/yt_index.tsv", yt_idx_file, "youtube")
    try:
        for line in open(yt_idx_file, "r", encoding="utf-8", errors="ignore"):
            parts = line.rstrip("\r\n").split("\t")
            if len(parts) >= 3 and parts[0] and not parts[0].startswith("file:"):
                yt_presets.append({
                    "id": parts[0],
                    "file": parts[1],
                    "title": parts[2],
                    "channel": parts[3] if len(parts) > 3 else "",
                    "duration": parts[4] if len(parts) > 4 else "",
                })
    except Exception:
        pass
if os.path.isfile(yt_hist_file):
    add_asset("assets/yt_history.txt", yt_hist_file, "youtube")

cfg_bytes = (json.dumps(cfg_obj, indent=2) + "\n").encode("utf-8")
checksums = {"config.jsonc": hashlib.sha256(cfg_bytes).hexdigest()}
assets_meta = []
for arc, src_p, kind in bundled_files:
    data = open(src_p, "rb").read()
    digest = hashlib.sha256(data).hexdigest()
    checksums[arc] = digest
    assets_meta.append({"path": arc, "kind": kind, "bytes": len(data), "sha256": digest})

manifest = {
    "format": "ffpack",
    "schema_version": 1,
    "app_version": version,
    "created_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "source_caps": {"protocol": c_proto, "color": c_color, "ssh": int(c_ssh), "tier": c_tier},
    "active_fx": active_fx_val,
    "active_anim": active_anim_val,
    "animation_count": anim_assets,
    "assets": assets_meta,
    "youtube_presets": yt_presets,
    "checksums": checksums,
}
manifest_bytes = (json.dumps(manifest, indent=2) + "\n").encode("utf-8")

os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
with tarfile.open(out_path, "w:gz") as tf:
    for name, payload in [("manifest.json", manifest_bytes), ("config.jsonc", cfg_bytes)]:
        ti = tarfile.TarInfo(name=name)
        ti.size = len(payload)
        ti.mode = 0o644
        tf.addfile(ti, io.BytesIO(payload))
    for arc, src_p, _ in bundled_files:
        tf.add(src_p, arcname=arc, recursive=False)

print(f"Exported portable .ffpack -> {out_path} ({len(assets_meta)} assets, {anim_assets} animation frames, {len(yt_presets)} YouTube presets)")
' "$out_file" "$CONFIG_FILE" "$CONFIG_DIR" "$LOGOS_DIR" "$VERSION" "$caps_tsv" "$YT_INDEX_FILE" "$YT_HIST_FILE" "$ACTIVE_FX_FILE" "$ANIMS_DIR" "$ACTIVE_ANIM_FILE"
}

_ffpack_import() {
  local src_spec="$1"
  command -v python3 &>/dev/null || { echo "Error: python3 is required for .ffpack import"; return 1; }
  local work_file="$src_spec" tmp_dl=""
  if [[ "$src_spec" == http://* || "$src_spec" == https://* ]]; then
    command -v curl &>/dev/null || { echo "Error: curl is required to import from URL"; return 1; }
    tmp_dl=$(mktemp "${TMPDIR:-/tmp}/ffpack_dl.XXXXXX.ffpack")
    CLEANUP_FILES+=("$tmp_dl")
    echo "Downloading .ffpack from $src_spec ..."
    if ! curl -fsSL --proto '=http,https' --max-filesize 104857600 --max-time 30 "$src_spec" -o "$tmp_dl"; then
      echo "Error: failed to download '$src_spec'"
      return 1
    fi
    work_file="$tmp_dl"
  else
    work_file=$(_expand_path "$src_spec")
  fi
  [ -f "$work_file" ] || { echo "File not found: $work_file"; return 1; }

  # Automatic full backup of ~/.config/fastfetch before applying bundle
  local ts=""
  ts=$(date +%Y%m%d-%H%M%S)
  backup_config "pre-import-${ts}" >/dev/null 2>&1 || true
  _push_undo_snapshot

  _detect_term_caps 0 0
  local has_chafa=0
  command -v chafa &>/dev/null && has_chafa=1
  local target_caps="${CAP_PROTO}"$'\t'"${CAP_COLOR}"$'\t'"${CAP_SSH}"$'\t'"${CAP_KITTY}"$'\t'"${CAP_ITERM}"$'\t'"${CAP_SIXEL}"$'\t'"${CAP_FF_TYPE}"$'\t'"${has_chafa}"

  python3 -c '
import hashlib, json, os, posixpath, re, shutil, sys, tarfile

pack_path, cfg_file, cfg_dir, logos_dir, backup_dir, active_fx_file, yt_idx_file, yt_hist_file, target_caps, ts, anims_dir, active_anim_file = sys.argv[1:13]
t_proto, t_color, t_ssh, t_kitty, t_iterm, t_sixel, t_ff_type, t_chafa = target_caps.split("\t")

def strip_jsonc(text):
    out = []
    i, n = 0, len(text)
    in_str = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1]); i += 2; continue
            if ch == "\"":
                in_str = False
            i += 1
        else:
            if ch == "\"":
                in_str = True; out.append(ch); i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "/":
                while i < n and text[i] != "\n":
                    i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "*":
                i += 2
                while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                    i += 1
                i += 2
            else:
                out.append(ch); i += 1
    return re.sub(r",(\s*[}\]])", r"\1", "".join(out))

def fail(msg):
    sys.stderr.write(f"Error: .ffpack validation failed: {msg}\n")
    sys.exit(1)

if not tarfile.is_tarfile(pack_path):
    fail("archive is not a valid tar/gzip .ffpack bundle")

payloads = {}
with tarfile.open(pack_path, "r:*") as tf:
    members = tf.getmembers()
    if len(members) > 512:
        fail("too many archive members")
    total_sz = 0
    for m in members:
        if m.issym() or m.islnk() or m.isdev() or m.isfifo():
            fail(f"unsafe link/device entry: {m.name}")
        norm = posixpath.normpath(m.name)
        if m.name.startswith("/") or "\\" in m.name or norm.startswith("..") or "/../" in f"/{norm}/":
            fail(f"unsafe path traversal entry: {m.name}")
        if not (norm in ("manifest.json", "config.jsonc") or norm.startswith("assets/")):
            fail(f"unexpected archive path: {m.name}")
        if m.isfile():
            total_sz += m.size
            if total_sz > 157286400:
                fail("archive exceeds 150MB safety limit")
            fobj = tf.extractfile(m)
            if fobj is None:
                fail(f"unreadable member: {norm}")
            payloads[norm] = fobj.read()

if "manifest.json" not in payloads or "config.jsonc" not in payloads:
    fail("missing required manifest.json or config.jsonc")

try:
    manifest = json.loads(payloads["manifest.json"].decode("utf-8"))
except Exception as e:
    fail(f"corrupt manifest.json ({e})")

if not isinstance(manifest, dict) or manifest.get("format") != "ffpack":
    fail("manifest.format must be \"ffpack\"")
if manifest.get("schema_version") != 1:
    sv = manifest.get("schema_version")
    fail(f"unsupported schema_version: {sv}")
checksums = manifest.get("checksums")
if not isinstance(checksums, dict) or "config.jsonc" not in checksums:
    fail("manifest.checksums missing config.jsonc digest")

for rel_path, expected_sha in checksums.items():
    if rel_path not in payloads:
        fail(f"missing checksummed file: {rel_path}")
    got_sha = hashlib.sha256(payloads[rel_path]).hexdigest()
    if got_sha != expected_sha:
        fail(f"SHA-256 mismatch on {rel_path}")

try:
    cfg_obj = json.loads(strip_jsonc(payloads["config.jsonc"].decode("utf-8")))
except Exception as e:
    fail(f"invalid config.jsonc ({e})")
if not isinstance(cfg_obj, dict):
    fail("config.jsonc root must be a JSON object")

# Snapshot existing ~/.config/fastfetch before mutating
os.makedirs(backup_dir, exist_ok=True)
snap_tar = os.path.join(backup_dir, f"pre-ffpack-import-{ts}.tar.gz")
if os.path.isdir(cfg_dir):
    try:
        with tarfile.open(snap_tar, "w:gz") as btf:
            for item in os.listdir(cfg_dir):
                if item == "backups":
                    continue
                fp = os.path.join(cfg_dir, item)
                if os.path.exists(fp):
                    btf.add(fp, arcname=item)
    except Exception:
        pass

os.makedirs(cfg_dir, exist_ok=True)
os.makedirs(logos_dir, exist_ok=True)

restored_assets = 0
restored_anims = 0
for norm, data in payloads.items():
    if norm.startswith("assets/anims/"):
        parts = norm.split("/")
        if len(parts) == 4 and parts[2] and parts[3]:
            aname, fname = parts[2], parts[3]
            if ".." not in aname and "/" not in fname and not fname.startswith("."):
                adir = os.path.join(anims_dir, aname)
                os.makedirs(adir, exist_ok=True)
                with open(os.path.join(adir, fname), "wb") as an_f:
                    an_f.write(data)
                restored_anims += 1
    elif norm.startswith("assets/logos/"):
        base = os.path.basename(norm)
        if base and not base.startswith("."):
            with open(os.path.join(logos_dir, base), "wb") as out_f:
                out_f.write(data)
            restored_assets += 1
    elif norm == "assets/fx_prefs.json":
        with open(os.path.join(cfg_dir, ".fx_prefs.json"), "wb") as out_f:
            out_f.write(data)
    elif norm == "assets/yt_index.tsv":
        with open(yt_idx_file, "wb") as out_f:
            out_f.write(data)
    elif norm == "assets/yt_history.txt":
        with open(yt_hist_file, "wb") as out_f:
            out_f.write(data)

# Rewrite portable placeholders & apply target-machine terminal capability fallback
fallback_note = ""
logo_obj = cfg_obj.get("logo")
if isinstance(logo_obj, dict):
    lsrc = str(logo_obj.get("source") or "")
    if lsrc.startswith("__FFPACK_LOGOS__/"):
        logo_obj["source"] = os.path.join(logos_dir, lsrc[len("__FFPACK_LOGOS__/"):])
    ltype = str(logo_obj.get("type") or "auto")
    if ltype in ("kitty", "kitty-direct", "kitty-icat") and t_kitty != "1":
        logo_obj["type"] = t_ff_type
        fallback_note = f"{ltype} -> {t_ff_type} (target terminal lacks Kitty protocol)"
    elif ltype == "iterm" and t_iterm != "1":
        logo_obj["type"] = t_ff_type
        fallback_note = f"iterm -> {t_ff_type} (target terminal lacks iTerm2 protocol)"
    elif ltype == "sixel" and t_sixel != "1":
        logo_obj["type"] = t_ff_type
        fallback_note = f"sixel -> {t_ff_type} (target terminal lacks Sixel)"
    elif ltype in ("chafa", "chafa-raw") and t_chafa != "1":
        logo_obj["type"] = "auto"
        fallback_note = f"{ltype} -> auto (chafa not installed)"

with open(cfg_file, "w", encoding="utf-8") as cf:
    cf.write(json.dumps(cfg_obj, indent=2) + "\n")

active_fx = str(manifest.get("active_fx") or "").strip()
if active_fx and active_fx not in ("off", "none"):
    with open(active_fx_file, "w", encoding="utf-8") as af:
        af.write(active_fx + "\n")

active_anim = str(manifest.get("active_anim") or "").strip()
if active_anim and active_anim not in ("off", "none"):
    if os.path.isdir(os.path.join(anims_dir, active_anim)):
        os.makedirs(os.path.dirname(os.path.abspath(active_anim_file)) or ".", exist_ok=True)
        with open(active_anim_file, "w", encoding="utf-8") as anaf:
            anaf.write(active_anim + "\n")

yt_count = len(manifest.get("youtube_presets") or [])
print(f"Imported .ffpack bundle ({restored_assets} assets, {restored_anims} animation frames, {yt_count} YouTube presets; backup -> {os.path.basename(snap_tar)})")
if fallback_note:
    print(f"  Capability fallback applied: {fallback_note}")
' "$work_file" "$CONFIG_FILE" "$CONFIG_DIR" "$LOGOS_DIR" "$BACKUP_DIR" "$ACTIVE_FX_FILE" "$YT_INDEX_FILE" "$YT_HIST_FILE" "$target_caps" "$ts" "$ANIMS_DIR" "$ACTIVE_ANIM_FILE" || return 1

  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  return 0
}

export_config() {
  local raw="${1:-fastfetch-config-export-$(date +%Y%m%d).jsonc}"
  local file=""
  file=$(_expand_path "$raw")
  case "$file" in
    *.ffpack|*.ffpack.tar.gz|*.tar.gz)
      _ffpack_export "$file"
      return $? ;;
  esac
  cp "$CONFIG_FILE" "$file"
  echo "Config exported to $file"
}

import_config() {
  local raw="${1:-}"
  [ -z "$raw" ] && { echo "Usage: ff import <file.jsonc|file.ffpack|url>"; return 1; }
  if [[ "$raw" == http://* || "$raw" == https://* || "$raw" == *.ffpack || "$raw" == *.ffpack.tar.gz || "$raw" == *.tar.gz ]]; then
    _ffpack_import "$raw"
    return $?
  fi
  local file=""
  file=$(_expand_path "$raw")
  [ ! -f "$file" ] && { echo "File not found: $file"; return 1; }
  # Auto-detect gzip/tar .ffpack even if renamed
  if head -c 2 "$file" 2>/dev/null | od -An -tx1 2>/dev/null | grep -q '1f 8b'; then
    _ffpack_import "$file"
    return $?
  fi
  if ! jq_read . "$file" >/dev/null 2>&1; then
    echo "Error: '$file' is not valid JSON/JSONC - import aborted"
    return 1
  fi
  backup_config "pre-import-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  _push_undo_snapshot
  cp -f "$file" "$CONFIG_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  echo "Config imported from $file (backup saved)"
}

# Randomize logo + theme combo & Benchmark
shuffle_setup() {
  _push_undo_snapshot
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
  if [ "${1:-}" = "--modules" ] || [ "${1:-}" = "modules" ] || [ "${1:-}" = "-m" ]; then
    command -v fastfetch &>/dev/null || die "fastfetch is not installed"
    command -v python3 &>/dev/null || die "python3 is required for per-module latency profiling"
    local -a active_mods=()
    local m=""
    while IFS= read -r m; do
      case "$m" in
        ""|break|separator|custom|command) continue ;;
        *) active_mods+=("$m") ;;
      esac
    done < <(list_modules)
    [ "${#active_mods[@]}" -eq 0 ] && { echo "No built-in modules active to profile."; return 0; }
    echo "Profiling ${#active_mods[@]} active module(s) individually..."
    python3 - "$CONFIG_FILE" "${active_mods[@]}" << 'PYMODPROF'
import subprocess, sys, time

cfg = sys.argv[1]
mods = sys.argv[2:]
results = []
for m in mods:
    t0 = time.perf_counter()
    try:
        subprocess.run(
            ["fastfetch", "--config", cfg, "--logo-type", "none", "--structure", m, "--pipe"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5.0
        )
    except Exception:
        pass
    ms = (time.perf_counter() - t0) * 1000.0
    results.append((ms, m))

results.sort(reverse=True)
max_ms = max([r[0] for r in results] + [1.0])
total_ms = sum(r[0] for r in results)
print(f"\n  {'Module':<16} {'Latency':>9}   Bar")
print("  " + "-" * 48)
for ms, m in results:
    bar_w = max(1, int(round((ms / max_ms) * 20)))
    flag = "  [SLOW]" if ms >= 80.0 else ""
    bar = "#" * bar_w
    print(f"  {m:<16} {ms:7.1f} ms   {bar}{flag}")
print("  " + "-" * 48)
print(f"  Sum of individual module calls: {total_ms:.1f} ms")
if results and results[0][0] >= 80.0:
    print(f"  Tip: Removing slow module '{results[0][1]}' with 'ff {results[0][1]} off' speeds up startup.")
PYMODPROF
    return 0
  fi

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
  echo "Tip: Run 'ff bench --modules' to rank individual module latencies."
}

# Export Fetch Snapshot (SVG Terminal Card / ANSI / Markdown / Plain Text)
export_snapshot() {
  local fmt="${1:-svg}" out="${2:-}"
  case "$fmt" in
    svg|ansi|md|markdown|txt|text) ;;
    *)
      echo "Usage: ff snapshot <svg|ansi|md|txt> [output-file]"
      return 1 ;;
  esac
  [ "$fmt" = "markdown" ] && fmt="md"
  [ "$fmt" = "text" ] && fmt="txt"
  if [ -z "$out" ]; then
    out="fastfetch-snapshot-$(date +%Y%m%d-%H%M%S).${fmt}"
  fi
  local raw=""
  if command -v fastfetch &>/dev/null; then
    raw=$(fastfetch --config "$CONFIG_FILE" --pipe false 2>/dev/null || fastfetch --config "$CONFIG_FILE" 2>/dev/null || true)
  fi
  if [ -z "$raw" ]; then
    raw=$(printf '\033[1;36mfastfetch-config %s\033[0m\nConfig: %s\nLogo: %s\nOS: %s\nModules: %s\n' \
      "$VERSION" "$CONFIG_FILE" "$(get_logo 2>/dev/null || echo auto)" "$(get_osname 2>/dev/null || echo auto)" "$(list_modules 2>/dev/null | wc -l | tr -d ' ')")
  fi
  case "$fmt" in
    ansi)
      printf '%s\n' "$raw" > "$out"
      ok "Saved raw ANSI snapshot -> $out" ;;
    txt)
      printf '%s\n' "$raw" | sed -E 's/\x1B\[[0-9;?]*[a-zA-Z]//g' > "$out"
      ok "Saved plain-text snapshot -> $out" ;;
    md)
      {
        echo '```text'
        printf '%s\n' "$raw" | sed -E 's/\x1B\[[0-9;?]*[a-zA-Z]//g'
        echo '```'
      } > "$out"
      ok "Saved Markdown snapshot -> $out" ;;
    svg)
      command -v python3 &>/dev/null || die "python3 is required for SVG snapshot rendering"
      FF_SNAP_RAW="$raw" python3 - "$out" "$VERSION" << 'PYSVG'
import html, os, re, sys

out_path = sys.argv[1]
ver = sys.argv[2]
raw_text = os.environ.get("FF_SNAP_RAW", "")

# Strip non-SGR escape sequences (OSC, cursor moves, etc.)
raw_text = re.sub(r'\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)', '', raw_text)
raw_text = re.sub(r'\x1b\[[0-9;?]*[A-LN-Za-ln-z]', '', raw_text)
lines = raw_text.splitlines() or ["(empty)"]

PAL16 = {
    30: "#1e222a", 31: "#e06c75", 32: "#98c379", 33: "#e5c07b",
    34: "#61afef", 35: "#c678dd", 36: "#56b6c2", 37: "#dcdfe4",
    90: "#5c6370", 91: "#ff7a85", 92: "#a6e3a1", 93: "#f9e2af",
    94: "#89b4fa", 95: "#cba6f7", 96: "#94e2d5", 97: "#ffffff",
}

def idx256_hex(n):
    if n < 16:
        base = [
            "#1e222a","#e06c75","#98c379","#e5c07b","#61afef","#c678dd","#56b6c2","#dcdfe4",
            "#5c6370","#ff7a85","#a6e3a1","#f9e2af","#89b4fa","#cba6f7","#94e2d5","#ffffff"
        ]
        return base[n]
    if n < 232:
        n -= 16
        r, g, b = n // 36, (n % 36) // 6, n % 6
        vals = [0, 95, 135, 175, 215, 255]
        return "#%02x%02x%02x" % (vals[r], vals[g], vals[b])
    v = 8 + (n - 232) * 10
    return "#%02x%02x%02x" % (v, v, v)

sgr_re = re.compile(r'\x1b\[([0-9;]*)m')
default_fg = "#d8dee9"
parsed_lines = []
max_cols = 40

for ln in lines:
    fg = default_fg
    bold = False
    dim = False
    spans = []
    pos = 0
    vis_len = 0
    for m in sgr_re.finditer(ln):
        chunk = ln[pos:m.start()]
        if chunk:
            spans.append((chunk, fg, bold, dim))
            vis_len += len(chunk)
        codes = [int(x) for x in m.group(1).split(";") if x.isdigit()] if m.group(1) else [0]
        i = 0
        while i < len(codes):
            c = codes[i]
            if c == 0:
                fg = default_fg; bold = False; dim = False
            elif c == 1:
                bold = True
            elif c == 2:
                dim = True
            elif c == 22:
                bold = False; dim = False
            elif c in PAL16:
                fg = PAL16[c]
            elif c == 39:
                fg = default_fg
            elif c == 38 and i + 1 < len(codes):
                if codes[i + 1] == 5 and i + 2 < len(codes):
                    fg = idx256_hex(codes[i + 2] % 256)
                    i += 2
                elif codes[i + 1] == 2 and i + 4 < len(codes):
                    fg = "#%02x%02x%02x" % (codes[i + 2] & 255, codes[i + 3] & 255, codes[i + 4] & 255)
                    i += 4
            i += 1
        pos = m.end()
    tail = ln[pos:]
    if tail:
        spans.append((tail, fg, bold, dim))
        vis_len += len(tail)
    max_cols = max(max_cols, vis_len)
    parsed_lines.append(spans)

char_w = 8.4
line_h = 19
pad_x = 24
header_h = 38
pad_y = 20
width = int(max(520, min(1400, max_cols * char_w + pad_x * 2)))
height = int(header_h + pad_y * 2 + len(parsed_lines) * line_h)

svg = [
    f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
    '  <defs>',
    '    <linearGradient id="bg" x1="0" y1="0" x2="1" y2="1">',
    '      <stop offset="0%" stop-color="#141821"/>',
    '      <stop offset="100%" stop-color="#1b2230"/>',
    '    </linearGradient>',
    '  </defs>',
    f'  <rect width="{width}" height="{height}" rx="12" fill="url(#bg)" stroke="#2e384d" stroke-width="1.2"/>',
    f'  <rect x="0" y="0" width="{width}" height="{header_h}" rx="12" fill="#10141c"/>',
    f'  <rect x="0" y="{header_h - 10}" width="{width}" height="10" fill="#10141c"/>',
    f'  <line x1="0" y1="{header_h}" x2="{width}" y2="{header_h}" stroke="#252e40" stroke-width="1"/>',
    '  <circle cx="22" cy="19" r="5.5" fill="#ff5f56"/>',
    '  <circle cx="40" cy="19" r="5.5" fill="#ffbd2e"/>',
    '  <circle cx="58" cy="19" r="5.5" fill="#27c93f"/>',
    f'  <text x="{width // 2}" y="23" text-anchor="middle" fill="#7c8aa5" font-family="ui-monospace,SFMono-Regular,Menlo,Consolas,monospace" font-size="12">fastfetch-config {html.escape(ver)}</text>',
    '  <g font-family="ui-monospace,SFMono-Regular,Menlo,Consolas,Liberation Mono,monospace" font-size="13.5" xml:space="preserve">',
]

y = header_h + pad_y + 12
for spans in parsed_lines:
    if not spans:
        y += line_h
        continue
    parts = [f'    <text x="{pad_x}" y="{y}">']
    for txt, fg, bold, dim in spans:
        esc = html.escape(txt)
        attrs = [f'fill="{fg}"']
        if bold:
            attrs.append('font-weight="700"')
        if dim:
            attrs.append('opacity="0.65"')
        parts.append(f'<tspan {" ".join(attrs)}>{esc}</tspan>')
    parts.append('</text>')
    svg.append("".join(parts))
    y += line_h

svg.append('  </g>')
svg.append('</svg>')
with open(out_path, "w", encoding="utf-8") as fh:
    fh.write("\n".join(svg) + "\n")
PYSVG
      ok "Rendered SVG terminal card -> $out" ;;
  esac
}

# ff lint
lint_config() {
  local fix=0
  [ "${1:-}" = "--fix" ] || [ "${1:-}" = "-f" ] && fix=1
  local score=100 issues=0 fixed=0
  echo -e "${C_CYAN_B}${C_BOLD}Config check${C_RST}  ${C_DIM}(${CONFIG_FILE})${C_RST}"
  echo ""

  # 1. File existence & JSONC validity
  if [ ! -f "$CONFIG_FILE" ]; then
    err "Config file missing: $CONFIG_FILE"
    if [ "$fix" -eq 1 ]; then
      gen_default_config > "$CONFIG_FILE"
      ok "Created default config.jsonc"
      fixed=$((fixed + 1))
    else
      echo "Score: 0/100"
      return 1
    fi
  fi

  if jq empty "$CONFIG_FILE" 2>/dev/null; then
    ok "[PASS] Strict JSON syntax valid"
  elif strip_jsonc "$CONFIG_FILE" | jq empty 2>/dev/null; then
    warn "[INFO] JSONC comments/trailing commas present (valid via stripper)"
    if [ "$fix" -eq 1 ]; then
      _push_undo_snapshot
      local clean_tmp=""
      clean_tmp=$(mktemp "$CONFIG_DIR/.lint.XXXXXX")
      CLEANUP_FILES+=("$clean_tmp")
      strip_jsonc "$CONFIG_FILE" | jq '.' > "$clean_tmp" && mv -f "$clean_tmp" "$CONFIG_FILE"
      ok "  Normalized JSONC to strict JSON"
      fixed=$((fixed + 1))
    fi
  else
    err "[FAIL] Invalid JSON/JSONC syntax (-40 pts)"
    score=$((score - 40))
    issues=$((issues + 1))
    echo "Score: ${score}/100"
    return 1
  fi

  # 2. Custom logo file existence
  local ltype="" lsrc=""
  IFS=$'\t' read -r ltype lsrc < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  if is_image_type "$ltype" || [ "$ltype" = "file" ]; then
    if [ -n "$lsrc" ] && [ ! -f "$lsrc" ] && [ ! -f "$LOGOS_DIR/$lsrc" ]; then
      warn "[WARN] Logo file not found: $lsrc (-20 pts)"
      score=$((score - 20))
      issues=$((issues + 1))
      if [ "$fix" -eq 1 ]; then
        jq_apply '.logo.type = "auto" | .logo.source = ""'
        ok "  Reset missing logo source back to auto"
        fixed=$((fixed + 1))
      fi
    else
      ok "[PASS] Logo source resolves cleanly (${lsrc:-auto})"
    fi
  else
    ok "[PASS] Logo mode: ${ltype} (${lsrc:-auto})"
  fi

  # 3. Terminal compatibility check for logo.type
  local cap_proto="ansi"
  _detect_term_caps 0 0 2>/dev/null || true
  cap_proto="${CAP_PROTO:-ansi}"
  if [[ "$ltype" == kitty* ]] && [ "$cap_proto" != "kitty" ]; then
    warn "[WARN] logo.type='$ltype' but terminal protocol is '${cap_proto:-ansi}' (-15 pts)"
    score=$((score - 15))
    issues=$((issues + 1))
    if [ "$fix" -eq 1 ]; then
      local fallback_type="chafa"
      command -v chafa &>/dev/null || fallback_type="auto"
      jq_apply --arg t "$fallback_type" '.logo.type = $t'
      ok "  Switched logo.type -> $fallback_type for terminal compatibility"
      fixed=$((fixed + 1))
    fi
  else
    ok "[PASS] Renderer '$ltype' compatible with terminal (${cap_proto:-ansi})"
  fi

  # 4. Duplicate modules check
  local dup_list=""
  dup_list=$(list_modules | grep -vE '^(break|separator|custom|command)$' | sort | uniq -d || true)
  if [ -n "$dup_list" ]; then
    local dup_inline=""
    dup_inline=$(printf '%s' "$dup_list" | tr '\n' ' ')
    warn "[WARN] Duplicate modules detected: ${dup_inline} (-10 pts)"
    score=$((score - 10))
    issues=$((issues + 1))
    if [ "$fix" -eq 1 ] && command -v python3 &>/dev/null; then
      local deduped=""
      deduped=$(strip_jsonc "$CONFIG_FILE" | python3 -c '
import json, sys
cfg = json.load(sys.stdin)
seen = set()
out = []
for m in cfg.get("modules", []):
    t = m if isinstance(m, str) else (m.get("type", "") if isinstance(m, dict) else "")
    if t in ("break", "separator", "custom", "command") or t not in seen:
        if t:
            seen.add(t)
        out.append(m)
cfg["modules"] = out
print(json.dumps(cfg, indent=2))
' 2>/dev/null || true)
      if [ -n "$deduped" ]; then
        _push_undo_snapshot
        printf '%s\n' "$deduped" > "$CONFIG_FILE"
        ok "  Removed duplicate module entries"
        fixed=$((fixed + 1))
      fi
    fi
  else
    ok "[PASS] No duplicate module entries"
  fi

  # 5. Slow network/external modules hint
  if list_modules | grep -qE '^(publicip|weather)$'; then
    warn "[HINT] Network module (publicip/weather) active - may add 150-500ms latency (-5 pts)"
    score=$((score - 5))
  fi

  [ "$score" -lt 0 ] && score=0
  echo ""
  local scol="$C_GREEN_B"
  [ "$score" -lt 85 ] && scol="$C_YELLOW_B"
  [ "$score" -lt 60 ] && scol="$C_RED_B"
  echo -e "Score: ${scol}${score}/100${C_RST}  (issues: ${issues}, auto-fixed: ${fixed})"
  [ "$issues" -gt 0 ] && [ "$fix" -eq 0 ] && echo "Run 'ff lint --fix' to repair automatically."
  return 0
}

# ff cache
manage_cache() {
  local sub="${1:-status}"
  local yt_cache="$CONFIG_DIR/.yt_cache"
  _dir_kb() {
    [ -e "$1" ] || { echo 0; return 0; }
    du -sk "$1" 2>/dev/null | awk '{print $1}' || echo 0
  }
  _fmt_kb() {
    local kb="${1:-0}"
    if [ "$kb" -ge 1024 ]; then
      awk -v k="$kb" 'BEGIN{printf "%.1f MB", k/1024}'
    else
      printf "%d KB" "$kb"
    fi
  }
  case "$sub" in
    status|""|info)
      local k_logos=0 k_yt=0 k_bak=0 k_hist=0 k_tmp=0 k_anims=0
      k_logos=$(_dir_kb "$LOGOS_DIR")
      k_anims=$(_dir_kb "$ANIMS_DIR")
      k_yt=$(_dir_kb "$yt_cache")
      k_bak=$(_dir_kb "$BACKUP_DIR")
      k_hist=$(( $(_dir_kb "$HISTORY_DIR") + $(_dir_kb "$REDO_DIR") ))
      for f in "$LOGOS_CACHE" "$FIT_CACHE" "$SCALED_CACHE" "$SCALED_META" "$FAST_META"; do
        [ -f "$f" ] && k_tmp=$(( k_tmp + $(_dir_kb "$f") ))
      done
      local total=$(( k_logos + k_anims + k_yt + k_bak + k_hist + k_tmp ))
      echo -e "${C_CYAN_B}${C_BOLD}Fastfetch Cache & Storage Overview${C_RST}"
      printf "  %-22s %s\n" "Custom Logos & Media:" "$(_fmt_kb "$k_logos")"
      printf "  %-22s %s\n" "Animations:" "$(_fmt_kb "$k_anims")"
      printf "  %-22s %s\n" "YouTube/Media Cache:" "$(_fmt_kb "$k_yt")"
      printf "  %-22s %s\n" "Config Backups:" "$(_fmt_kb "$k_bak")"
      printf "  %-22s %s\n" "Undo/Redo History:" "$(_fmt_kb "$k_hist")"
      printf "  %-22s %s\n" "Runtime Fit Caches:" "$(_fmt_kb "$k_tmp")"
      printf "  %-22s %s\n" "Total:" "$(_fmt_kb "$total")"
      echo ""
      echo "Run 'ff cache prune' to safely clear temporary caches, thumbnails & old backups." ;;
    prune|clean|clear)
      rm -f "$LOGOS_CACHE" "$FIT_CACHE" "$SCALED_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
      rm -rf "$yt_cache" 2>/dev/null || true
      clean_backups 30 >/dev/null 2>&1 || true
      ok "Pruned runtime caches, YouTube temp cache, and backups older than 30 days (logos, animations & config preserved)" ;;
    *)
      echo "Usage: ff cache <status|prune>"
      return 1 ;;
  esac
}

# ff autostart
manage_autostart() {
  local sub="${1:-status}"
  local sh_name="${SHELL##*/}" rc_file=""
  case "$sh_name" in
    bash) rc_file="$HOME/.bashrc" ;;
    zsh)  rc_file="$HOME/.zshrc" ;;
    fish) rc_file="$HOME/.config/fish/config.fish" ;;
    *)    rc_file="$HOME/.bashrc"; sh_name="bash" ;;
  esac
  local mark_start="# >>> fastfetch-config autostart >>>"
  local mark_end="# <<< fastfetch-config autostart <<<"

  case "$sub" in
    status|"")
      if [ -f "$rc_file" ] && grep -qF "$mark_start" "$rc_file" 2>/dev/null; then
        ok "Shell autostart is ENABLED in $rc_file"
      else
        info "Shell autostart is OFF ($rc_file)"
        echo "  Enable with: ff autostart on"
      fi ;;
    on|enable)
      local rc_target=""
      [ -L "$rc_file" ] && rc_target=$(readlink -f "$rc_file" 2>/dev/null || readlink "$rc_file" 2>/dev/null || echo "")
      if [[ "$rc_target" == /nix/store/* ]] || { { [ -e "$rc_file" ] || [ -L "$rc_file" ]; } && [ ! -w "$rc_file" ]; }; then
        warn "$rc_file is read-only (managed by NixOS/Home Manager)."
        info "Add manually to your shell init: [ -t 1 ] && command -v ff >/dev/null && ff"
        return 1
      fi
      mkdir -p "$(dirname "$rc_file")"
      [ ! -f "$rc_file" ] && touch "$rc_file"
      # Remove any prior block cleanly
      if grep -qF "$mark_start" "$rc_file" 2>/dev/null; then
        local tmp_rc=""
        tmp_rc=$(mktemp "${TMPDIR:-/tmp}/ff-rc.XXXXXX")
        CLEANUP_FILES+=("$tmp_rc")
        awk -v s="$mark_start" -v e="$mark_end" '
          $0 == s { skip=1; next }
          $0 == e { skip=0; next }
          !skip { print }
        ' "$rc_file" > "$tmp_rc" && _overwrite_file "$tmp_rc" "$rc_file"
      fi
      local ff_cmd="ff"
      {
        echo ""
        echo "$mark_start"
        if [ "$sh_name" = "fish" ]; then
          echo "if status is-interactive; and isatty stdout; and type -q ff"
          echo "  $ff_cmd"
          echo "end"
        else
          echo "if [ -t 1 ] && [[ \$- == *i* ]] && command -v ff >/dev/null 2>&1; then"
          echo "  $ff_cmd"
          echo "fi"
        fi
        echo "$mark_end"
      } >> "$rc_file"
      ok "ff now runs when you open a shell. Added to $rc_file" ;;
    off|disable|remove)
      if [ ! -f "$rc_file" ] || ! grep -qF "$mark_start" "$rc_file" 2>/dev/null; then
        info "Shell autostart is already off in $rc_file"
        return 0
      fi
      [ ! -w "$rc_file" ] && { warn "$rc_file is read-only"; return 1; }
      local tmp_rc=""
      tmp_rc=$(mktemp "${TMPDIR:-/tmp}/ff-rc.XXXXXX")
      CLEANUP_FILES+=("$tmp_rc")
      awk -v s="$mark_start" -v e="$mark_end" '
        $0 == s { skip=1; next }
        $0 == e { skip=0; next }
        !skip { print }
      ' "$rc_file" > "$tmp_rc" && _overwrite_file "$tmp_rc" "$rc_file"
      ok "Removed autostart block from $rc_file" ;;
    *)
      echo "Usage: ff autostart <status|on|off>"
      return 1 ;;
  esac
}

# ff watch (handy in a tmux pane)
run_watch_mode() {
  local sec="${1:-2}"
  if ! [[ "$sec" =~ ^[0-9]+([.][0-9]+)?$ ]]; then sec="2"; fi
  command -v fastfetch &>/dev/null || die "fastfetch is not installed"
  local prev_int=""
  prev_int=$(trap -p INT 2>/dev/null || true)
  local stop_watch=0
  trap 'stop_watch=1' INT TERM
  _alt_enter
  _cursor_hide
  while [ "$stop_watch" -eq 0 ]; do
    local out=""
    out=$(fastfetch --config "$CONFIG_FILE" --pipe false 2>&1 || true)
    printf '\033[H\033[?2026h\n  \033[1;36mfastfetch watch\033[0m \033[2m(every %ss | %s | [q] quit)\033[0m\033[K\n\033[K\n' "$sec" "$(date +%H:%M:%S)"
    printf '%s\n' "$out" | sed 's/^/  /; s/$/\x1b[K/'
    printf '\033[J\033[?2026l'
    local k=""
    if IFS= read -rsn1 -t "$sec" k </dev/tty 2>/dev/null; then
      case "$k" in
        q|Q|$'\x1b') break ;;
      esac
    fi
  done
  _cursor_show
  _alt_leave
  if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
}

# ff card
show_spec_card() {
  command -v python3 &>/dev/null || { show_stats; return 0; }
  local cfg_raw=""
  cfg_raw=$(strip_jsonc "$CONFIG_FILE" 2>/dev/null || cat "$CONFIG_FILE" 2>/dev/null || echo "{}")
  FF_CARD_CFG="$cfg_raw" FF_CARD_ACC="$TUI_ACCENT_NAME" FF_CARD_VER="$VERSION" python3 - << 'PYCARD'
import getpass, json, os, platform, socket, subprocess, time

acc_map = {
    "cyan":     ((56, 189, 248), (125, 242, 255)),
    "lavender": ((140, 132, 224), (196, 167, 255)),
    "emerald":  ((52, 184, 138), (80, 250, 165)),
    "amber":    ((226, 158, 64), (255, 208, 112)),
    "rose":     ((226, 104, 136), (255, 122, 162)),
    "mono":     ((130, 138, 152), (235, 240, 248)),
}
acc = os.environ.get("FF_CARD_ACC", "cyan")
c_bdr, c_hi = acc_map.get(acc, acc_map["cyan"])
BDR = f"\033[38;2;{c_bdr[0]};{c_bdr[1]};{c_bdr[2]}m"
HI  = f"\033[1;38;2;{c_hi[0]};{c_hi[1]};{c_hi[2]}m"
DIM = "\033[38;2;120;130;148m"
WHT = "\033[1;97m"
RST = "\033[0m"

def bar(pct, w=18):
    pct = max(0.0, min(100.0, float(pct)))
    fill = int(round(pct / 100.0 * w))
    if pct >= 85:
        rgb = (248, 113, 113)
    elif pct >= 65:
        rgb = (251, 191, 36)
    else:
        rgb = c_hi
    return f"\033[38;2;{rgb[0]};{rgb[1]};{rgb[2]}m{'━' * fill}\033[38;2;54;60;74m{'─' * (w - fill)}{RST}"

def strip_ansi(s):
    out = []
    i = 0
    n = len(s)
    while i < n:
        if s[i] == "\033" and i + 1 < n and s[i + 1] == "[":
            i += 2
            while i < n and not ("@" <= s[i] <= "~"):
                i += 1
            i += 1
        else:
            out.append(s[i])
            i += 1
    return "".join(out)

# Fast /proc metrics (zero artificial delay)
def read_cpu_pct():
    try:
        def snap():
            with open("/proc/stat") as f:
                p = f.readline().split()
            vals = [int(x) for x in p[1:9]]
            idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
            return idle, sum(vals)
        i1, t1 = snap()
        time.sleep(0.04)
        i2, t2 = snap()
        dt = max(1, t2 - t1)
        return max(0.0, min(100.0, (1.0 - (i2 - i1) / dt) * 100.0))
    except Exception:
        return 0.0

def read_mem():
    info = {}
    try:
        with open("/proc/meminfo") as f:
            for line in f:
                p = line.split()
                if len(p) >= 2:
                    info[p[0].rstrip(":")] = int(p[1])
    except Exception:
        pass
    tot = info.get("MemTotal", 0)
    avail = info.get("MemAvailable", info.get("MemFree", 0))
    used = max(0, tot - avail)
    gb = 1024.0 * 1024.0
    return used / gb, tot / gb, (used / tot * 100.0) if tot > 0 else 0.0

def read_os():
    try:
        with open("/etc/os-release") as f:
            for line in f:
                if line.startswith("PRETTY_NAME="):
                    return line.split("=", 1)[1].strip().strip('"')
    except Exception:
        pass
    return f"{platform.system()} {platform.release()}"

def read_uptime():
    try:
        sec = int(float(open("/proc/uptime").read().split()[0]))
        d, rem = divmod(sec, 86400)
        h, rem = divmod(rem, 3600)
        m, _ = divmod(rem, 60)
        parts = []
        if d: parts.append(f"{d}d")
        if h: parts.append(f"{h}h")
        parts.append(f"{m}m")
        return " ".join(parts)
    except Exception:
        return "n/a"

def read_battery():
    base = "/sys/class/power_supply"
    if os.path.isdir(base):
        for d in sorted(os.listdir(base)):
            if d.startswith("BAT"):
                cp = os.path.join(base, d, "capacity")
                sp = os.path.join(base, d, "status")
                if os.path.isfile(cp):
                    try:
                        return int(open(cp).read().strip()), (open(sp).read().strip() if os.path.isfile(sp) else "")
                    except Exception:
                        pass
    return None, ""

def read_top3():
    try:
        out = subprocess.check_output(
            ["ps", "-eo", "pcpu,pmem,comm", "--sort=-pcpu"],
            stderr=subprocess.DEVNULL, timeout=0.6
        ).decode("utf-8", errors="ignore").splitlines()
        res = []
        for ln in out[1:4]:
            p = ln.split(None, 2)
            if len(p) == 3:
                res.append((p[0], p[1], p[2][:18]))
        return res
    except Exception:
        return []

cpu_p = read_cpu_pct()
mem_u, mem_t, mem_p = read_mem()
try:
    stv = os.statvfs("/")
    dk_t = (stv.f_blocks * stv.f_frsize) / (1024.0 ** 3)
    dk_u = ((stv.f_blocks - stv.f_bfree) * stv.f_frsize) / (1024.0 ** 3)
    dk_p = (dk_u / dk_t * 100.0) if dk_t > 0 else 0.0
except Exception:
    dk_u = dk_t = dk_p = 0.0
try:
    la = os.getloadavg()
except Exception:
    la = (0.0, 0.0, 0.0)

bat_p, bat_s = read_battery()
cores = os.cpu_count() or 1
user = getpass.getuser()
host = socket.gethostname()
os_name = read_os()[:38]
kern = platform.release()[:24]
up_s = read_uptime()
procs = read_top3()

cfg = {}
try:
    cfg = json.loads(os.environ.get("FF_CARD_CFG", "{}"))
except Exception:
    cfg = {}
logo_src = (cfg.get("logo") or {}).get("source") or "auto"
logo_src = os.path.basename(str(logo_src))[:18] or "auto"
mod_cnt = len(cfg.get("modules") or [])
colors = (cfg.get("logo") or {}).get("color") or {}

swatches = []
for k in sorted(colors.keys()):
    val = str(colors[k]).strip().lstrip("#")
    if len(val) == 6 and all(ch in "0123456789abcdefABCDEF" for ch in val):
        r, g, b = int(val[0:2], 16), int(val[2:4], 16), int(val[4:6], 16)
        swatches.append(f"\033[38;2;{r};{g};{b}m██\033[0m")
if not swatches:
    for r, g, b in ((248,113,113),(251,191,36),(74,222,128),(56,189,248),(167,139,250),(244,114,182)):
        swatches.append(f"\033[38;2;{r};{g};{b}m██\033[0m")

W = 62
inner = W - 2
def row(text=""):
    vis = len(strip_ansi(text))
    pad = max(0, inner - 2 - vis)
    print(f"  {BDR}│{RST} {text}{' ' * pad} {BDR}│{RST}")

print()
print(f"  {BDR}╭{'─' * inner}╮{RST}")
row(f"{HI}{user}@{host}{RST}  {DIM}·  {os.environ.get('FF_CARD_VER', '')}{RST}")
row(f"{DIM}{os_name}  ({kern}){RST}")
print(f"  {DIM}├{'─' * inner}┤{RST}")
row(f"{HI}CPU {RST} {bar(cpu_p)}  {WHT}{cpu_p:4.1f}%{RST}  {DIM}{cores} cores  load {la[0]:.2f}{RST}")
row(f"{HI}MEM {RST} {bar(mem_p)}  {WHT}{mem_p:4.0f}%{RST}   {DIM}{mem_u:.1f} / {mem_t:.1f} GiB{RST}")
row(f"{HI}DSK {RST} {bar(dk_p)}  {WHT}{dk_p:4.0f}%{RST}   {DIM}{dk_u:.0f} / {dk_t:.0f} GiB (/){RST}")
if bat_p is not None:
    row(f"{HI}BAT {RST} {bar(bat_p)}  {WHT}{bat_p:4d}%{RST}   {DIM}{bat_s}{RST}")
row(f"{HI}UP  {RST} {WHT}{up_s:<14}{RST}  {DIM}logo:{logo_src}  mods:{mod_cnt}{RST}")
if procs:
    print(f"  {DIM}├{'─' * inner}┤{RST}")
    top_str = "   ".join(f"{WHT}{c}{RST} {DIM}{pc}%{RST}" for pc, _, c in procs[:3])
    row(f"{DIM}TOP {RST} {top_str}")
print(f"  {DIM}├{'─' * inner}┤{RST}")
row(f"{DIM}PAL {RST} {' '.join(swatches[:8])}   {DIM}accent:{acc}{RST}")
print(f"  {BDR}╰{'─' * inner}╯{RST}")
print()
PYCARD
}

# ff clock
run_clock_mode() {
  command -v python3 &>/dev/null || { date; return 0; }
  local mode24="1" once="0" arg=""
  for arg in "$@"; do
    case "${arg,,}" in
      12|12h) mode24="0" ;;
      24|24h) mode24="1" ;;
      --once|once) once="1" ;;
    esac
  done
  [ ! -t 1 ] || [ ! -t 0 ] && once="1"
  FF_CLK_24="$mode24" FF_CLK_ONCE="$once" FF_CLK_ACC="$TUI_ACCENT_NAME" python3 - << 'PYCLOCK'
import os, select, shutil, sys, termios, time, tty

DIGITS = {
    "0": ["█▀▀█", "█  █", "█  █", "█  █", "█▄▄█"],
    "1": ["  ▄█", "   █", "   █", "   █", "   █"],
    "2": ["█▀▀█", "   █", "▄▀▀█", "█   ", "█▄▄█"],
    "3": ["█▀▀█", "   █", " ▀▀█", "   █", "█▄▄█"],
    "4": ["█  █", "█  █", "█▄▄█", "   █", "   █"],
    "5": ["█▀▀▀", "█   ", "▀▀▀█", "   █", "█▄▄█"],
    "6": ["█▀▀▀", "█   ", "█▀▀█", "█  █", "█▄▄█"],
    "7": ["▀▀▀█", "   █", "  █ ", "  █ ", "  █ "],
    "8": ["█▀▀█", "█  █", "█▀▀█", "█  █", "█▄▄█"],
    "9": ["█▀▀█", "█  █", "█▄▄█", "   █", "▄▄▄█"],
    ":": ["    ", "  ▄ ", "    ", "  ▄ ", "    "],
    " ": ["    ", "    ", "    ", "    ", "    "],
}
ACCENTS = [
    ("cyan",     (56, 189, 248),  (125, 242, 255)),
    ("lavender", (140, 132, 224), (196, 167, 255)),
    ("emerald",  (52, 184, 138),  (80, 250, 165)),
    ("amber",    (226, 158, 64),  (255, 208, 112)),
    ("rose",     (226, 104, 136), (255, 122, 162)),
    ("mono",     (150, 158, 172), (240, 245, 250)),
]
init_acc = os.environ.get("FF_CLK_ACC", "cyan")
acc_idx = 0
for i, (n, _, _) in enumerate(ACCENTS):
    if n == init_acc:
        acc_idx = i
        break

use_24 = os.environ.get("FF_CLK_24", "1") == "1"
show_sec = True
once = os.environ.get("FF_CLK_ONCE", "0") == "1"

def mini_sys():
    try:
        la = os.getloadavg()[0]
    except Exception:
        la = 0.0
    mem_pct = 0.0
    try:
        info = {}
        with open("/proc/meminfo") as f:
            for ln in f:
                p = ln.split()
                if len(p) >= 2: info[p[0].rstrip(":")] = int(p[1])
        mt = info.get("MemTotal", 0)
        ma = info.get("MemAvailable", info.get("MemFree", 0))
        if mt > 0:
            mem_pct = (mt - ma) / mt * 100.0
    except Exception:
        pass
    return f"LOAD {la:.2f}   ·   RAM {mem_pct:.0f}%"

def render_lines():
    _, bdr_rgb, hi_rgb = ACCENTS[acc_idx]
    bdr = f"\033[38;2;{bdr_rgb[0]};{bdr_rgb[1]};{bdr_rgb[2]}m"
    hi = f"\033[1;38;2;{hi_rgb[0]};{hi_rgb[1]};{hi_rgb[2]}m"
    dim = "\033[38;2;125;135;152m"
    rst = "\033[0m"
    now = time.localtime()
    fmt = "%H:%M:%S" if (use_24 and show_sec) else ("%H:%M" if use_24 else ("%I:%M:%S" if show_sec else "%I:%M"))
    tstr = time.strftime(fmt, now)
    ampm = "" if use_24 else time.strftime(" %p", now)
    dstr = time.strftime("%A, %B %d, %Y", now)
    rows = [""] * 5
    for ch in tstr:
        g = DIGITS.get(ch, DIGITS[" "])
        for r in range(5):
            rows[r] += g[r] + " "
    out = [f"{hi}{r.rstrip()}{rst}" for r in rows]
    out.append("")
    out.append(f"{bdr}{dstr}{ampm}{rst}")
    out.append(f"{dim}{mini_sys()}{rst}")
    return out, len(rows[0].rstrip())

if once:
    lines, _ = render_lines()
    print()
    for ln in lines:
        print("  " + ln)
    print()
    sys.exit(0)

fd = sys.stdin.fileno()
old_tty = termios.tcgetattr(fd)
try:
    tty.setraw(fd)
    sys.stdout.write("\033[?1049h\033[?25l\033[2J")
    sys.stdout.flush()
    while True:
        cols, rows = shutil.get_terminal_size((80, 24))
        art, art_w = render_lines()
        top_pad = max(1, (rows - len(art) - 2) // 2)
        buf = ["\033[?2026h\033[2J"]
        for idx, line in enumerate(art):
            # Center clock art cleanly
            vis_w = art_w if idx < 5 else len(line) - line.count("\033") * 12
            if idx >= 5:
                # Accurate strip length
                clean = ""
                i = 0
                while i < len(line):
                    if line[i] == "\033" and i + 1 < len(line) and line[i+1] == "[":
                        i += 2
                        while i < len(line) and not ("@" <= line[i] <= "~"):
                            i += 1
                        i += 1
                    else:
                        clean += line[i]
                        i += 1
                vis_w = len(clean)
            left = max(1, (cols - vis_w) // 2)
            buf.append(f"\033[{top_pad + idx};{left}H{line}")
        hint = "[1/2] 12h/24h   [S] Seconds   [C] Accent   [Q/Esc] Exit"
        hleft = max(1, (cols - len(hint)) // 2)
        buf.append(f"\033[{max(1, rows - 1)};{hleft}H\033[2m{hint}\033[0m\033[?2026l")
        sys.stdout.write("".join(buf))
        sys.stdout.flush()

        rlist, _, _ = select.select([fd], [], [], 0.25)
        if rlist:
            ch = os.read(fd, 8)
            if ch in (b"q", b"Q", b"\x1b", b"\x03"):
                break
            elif ch in (b"1", b"2"):
                use_24 = not use_24
            elif ch in (b"s", b"S"):
                show_sec = not show_sec
            elif ch in (b"c", b"C"):
                acc_idx = (acc_idx + 1) % len(ACCENTS)
finally:
    termios.tcsetattr(fd, termios.TCSADRAIN, old_tty)
    sys.stdout.write("\033[?25h\033[?1049l")
    sys.stdout.flush()
PYCLOCK
}

# ff copy
copy_snapshot() {
  local fmt="${1:-txt}"
  command -v fastfetch &>/dev/null || die "fastfetch is not installed"
  local raw="" payload=""
  raw=$(fastfetch --config "$CONFIG_FILE" --pipe false 2>&1 || true)
  case "${fmt,,}" in
    ansi|raw)
      payload="$raw" ;;
    md|markdown)
      local clean=""
      clean=$(printf '%s\n' "$raw" | sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g')
      payload=$'```text\n'"${clean}"$'\n```' ;;
    txt|text|plain|"")
      payload=$(printf '%s\n' "$raw" | sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g') ;;
    *)
      echo "Usage: ff copy [txt|md|ansi]"
      return 1 ;;
  esac

  if command -v wl-copy &>/dev/null && [ -n "${WAYLAND_DISPLAY:-}" ]; then
    printf '%s' "$payload" | wl-copy && { ok "Copied fastfetch ($fmt) to Wayland clipboard via wl-copy"; return 0; }
  fi
  if command -v xclip &>/dev/null && [ -n "${DISPLAY:-}" ]; then
    printf '%s' "$payload" | xclip -selection clipboard && { ok "Copied fastfetch ($fmt) to clipboard via xclip"; return 0; }
  fi
  if command -v xsel &>/dev/null && [ -n "${DISPLAY:-}" ]; then
    printf '%s' "$payload" | xsel --clipboard --input && { ok "Copied fastfetch ($fmt) to clipboard via xsel"; return 0; }
  fi
  if command -v pbcopy &>/dev/null; then
    printf '%s' "$payload" | pbcopy && { ok "Copied fastfetch ($fmt) to macOS clipboard via pbcopy"; return 0; }
  fi
  if command -v clip.exe &>/dev/null; then
    printf '%s' "$payload" | clip.exe && { ok "Copied fastfetch ($fmt) to Windows clipboard via clip.exe"; return 0; }
  fi
  # OSC 52 terminal clipboard fallback (works over SSH in Kitty/WezTerm/Ghostty/iTerm2/Alacritty/tmux)
  if command -v base64 &>/dev/null; then
    local b64=""
    b64=$(printf '%s' "$payload" | base64 | tr -d '\n')
    if [ -t 1 ]; then
      printf '\033]52;c;%s\007' "$b64"
    fi
    ok "Sent fastfetch ($fmt, ${#payload} bytes) to terminal clipboard via OSC 52"
    return 0
  fi
  warn "No clipboard utility found (install wl-copy, xclip, xsel, or pbcopy)"
  return 1
}

# ff history
tui_history_browser() {
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  shopt -s nullglob
  local -a snaps=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  local n=${#snaps[@]}

  if [ "${1:-}" = "list" ] || [ ! -t 0 ] || [ ! -t 1 ]; then
    list_undo_history
    return 0
  fi

  local own_alt=0
  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  fi
  local sel=0 toast="" win=10

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    shopt -s nullglob
    snaps=("$HISTORY_DIR"/*.jsonc)
    shopt -u nullglob
    n=${#snaps[@]}
    [ "$sel" -ge "$n" ] && [ "$n" -gt 0 ] && sel=$((n - 1))
    [ "$sel" -lt 0 ] && sel=0

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_ACC_B}${C_BOLD}Undo History${C_RST}  ${C_DIM}(${n} snapshots)${C_RST}"
    _f_center "${C_DIM}Browse & restore any point in your config history${C_RST}"
    _f_blank
    _f_sep
    _f_blank

    if [ "$n" -eq 0 ]; then
      _f_center "${C_DIM}No undo snapshots yet.${C_RST}"
      _f_center "${C_DIM}Snapshots are saved automatically before every config edit.${C_RST}"
      local j=0
      for ((j=0; j<win-2; j++)); do _f_blank; done
    else
      local start=0
      [ "$sel" -ge "$win" ] && start=$((sel - win + 1))
      local end=$((start + win - 1))
      [ "$end" -ge "$n" ] && end=$((n - 1))
      local row_i=0
      for ((row_i=start; row_i<=end; row_i++)); do
        local rev_idx=$((n - 1 - row_i))
        local sf="${snaps[$rev_idx]}"
        local bn="${sf##*/}"
        local ts="${bn:0:15}"
        local s_logo="" s_mods=""
        IFS=$'\t' read -r s_logo s_mods < <(jq_read -r '[((.logo.source // "") | if . == "" then "auto" else . end), ((.modules // []) | length | tostring)] | @tsv' "$sf" 2>/dev/null || printf 'auto\t?')
        s_logo="${s_logo##*/}"
        [ "${#s_logo}" -gt 14 ] && s_logo="${s_logo:0:11}..."
        local rcol=$(( TUI_W + _TUI_LM_W ))
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) "$rcol" "row:${row_i}"
        local lbl=""
        printf -v lbl '#%-2d  %-15s  logo:%-14s  %s mods' "$((row_i + 1))" "$ts" "$s_logo" "$s_mods"
        if [ "$row_i" -eq "$sel" ]; then
          _f_gpad "${C_SEL_BG}${C_ACC_B}▸${C_RST}${C_SEL_BG} ${C_WHITE}${C_BOLD}${lbl}${C_RST}"
        else
          _f_gpad "  ${C_DIM}${lbl}${C_RST}"
        fi
      done
      local pad_r=$(( win - (end - start + 1) )) j=0
      for ((j=0; j<pad_r; j++)); do _f_blank; done
    fi

    _f_blank
    _f_sep
    _f_center "${C_GREEN_B}[Enter]${C_RST}Restore   ${C_ACC_B}[D]${C_RST}View Diff   ${C_YELLOW_B}[R]${C_RST}Redo   ${C_RED_B}[Q/Esc]${C_RST}Back"
    _f_bot
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Browse timeline   [Enter] Restore selected snapshot${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     [ "$n" -gt 0 ] && sel=$(( (sel - 1 + n) % n )); continue ;;
      DOWN|j|J|WHEEL_DOWN) [ "$n" -gt 0 ] && sel=$(( (sel + 1) % n )); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            row:*)
              local crow="${_HIT_MATCH#row:}"
              if [ "$crow" -eq "$sel" ]; then _KEY="ENTER"; else sel="$crow"; continue; fi ;;
          esac
        else
          continue
        fi ;;
      MOUSE_RIGHT|q|Q|ESC) break ;;
      r|R)
        if [ "$(_redo_depth)" -gt 0 ]; then
          redo_last >/dev/null 2>&1 || true
          toast="Redid next snapshot"
        else
          toast="Nothing to redo"
        fi
        continue ;;
    esac

    if [ "$n" -gt 0 ]; then
      local pick_sf="${snaps[$((n - 1 - sel))]}"
      case "$_KEY" in
        ENTER)
          _push_undo_snapshot
          cp -f "$pick_sf" "$CONFIG_FILE" 2>/dev/null || true
          rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
          toast="Restored snapshot #$((sel + 1)) (current config saved to undo)" ;;
        d|D)
          _cursor_show; printf '\033[2J\033[H'
          echo -e "${C_ACC_B}${C_BOLD}Diff: snapshot #$((sel + 1)) -> current config${C_RST}\n"
          _safe_diff "$pick_sf" "$CONFIG_FILE" || true
          echo ""
          _tui_pause
          printf '\033[2J\033[H' ;;
      esac
    fi
  done
  [ "$own_alt" -eq 1 ] && _alt_leave
  _cursor_show
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
}

# ff dotfiles
manage_dotfiles() {
  local sub="${1:-export}" dest="${2:-$HOME/dotfiles/fastfetch}"
  case "$sub" in
    export|sync)
      dest=$(_expand_path "$dest")
      mkdir -p "$dest/logos"
      if strip_jsonc "$CONFIG_FILE" | jq '.' > "$dest/config.jsonc" 2>/dev/null; then
        :
      else
        cp -f "$CONFIG_FILE" "$dest/config.jsonc"
      fi
      local copied=0
      shopt -s nullglob
      for f in "$LOGOS_DIR"/*; do
        [ -f "$f" ] || continue
        local sz=""
        sz=$(stat -c %s "$f" 2>/dev/null || stat -f %z "$f" 2>/dev/null || echo 0)
        # Keep dotfiles lean: skip huge >5MB video files automatically
        if [ "$sz" -le 5242880 ]; then
          cp -f "$f" "$dest/logos/" 2>/dev/null && copied=$((copied + 1))
        fi
      done
      shopt -u nullglob
      # Animations are plain text, so they always travel with dotfiles.
      local acopied=0 afile="" aname=""
      if [ -d "$ANIMS_DIR" ]; then
        shopt -s nullglob
        for afile in "$ANIMS_DIR"/*/*; do
          [ -f "$afile" ] || continue
          aname="${afile#"$ANIMS_DIR"/}"
          aname="${aname%%/*}"
          mkdir -p "$dest/anims/$aname" 2>/dev/null || continue
          cp -f "$afile" "$dest/anims/$aname/" 2>/dev/null && acopied=$((acopied + 1))
        done
        shopt -u nullglob
      fi
      [ -s "$ACTIVE_ANIM_FILE" ] && cp -f "$ACTIVE_ANIM_FILE" "$dest/.active_anim" 2>/dev/null || true
      ok "Exported clean config.jsonc + ${copied} logo asset(s) + ${acopied} animation frame(s) -> $dest"
      echo "  Restore on any machine: cp -r \"$dest\"/* ~/.config/fastfetch/" ;;
    *)
      echo "Usage: ff dotfiles export [dir]"
      return 1 ;;
  esac
}

# Effects, games and ff interact. The drawing is all in src/py/fx_engine.py.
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
import json, math, os, random, re, select, signal, shutil, subprocess, sys, termios, time, tty, unicodedata

category = sys.argv[1]
mode = sys.argv[2].lower()
logo_file, info_raw_file, info_ansi_file, mods_file, cfg_file, self_bin, active_fx_file, init_cols_raw = sys.argv[3:11]
logo_ansi_file = sys.argv[11] if len(sys.argv) > 11 else ""
term_caps_raw = sys.argv[12] if len(sys.argv) > 12 else "ansi|truecolor|0|halfblock|auto"
_tc_parts = (term_caps_raw.split("|") + ["ansi", "truecolor", "0", "halfblock", "auto"])[:5]
cap_proto, cap_color, cap_ssh_s, cap_tier, cap_ff_type = _tc_parts
cap_ssh = (cap_ssh_s == "1")

def load_lines(p):
    try:
        with open(p, "r", encoding="utf-8", errors="replace") as f:
            return [line.rstrip("\r\n") for line in f]
    except Exception:
        return []

raw_logo_lines = load_lines(logo_file)
raw_logo_ansi = load_lines(logo_ansi_file) if logo_ansi_file else []
raw_info_lines = load_lines(info_raw_file)
raw_info_ansi = load_lines(info_ansi_file)
mod_names = [m.strip() for m in load_lines(mods_file) if m.strip()]

if not raw_logo_lines:
    raw_logo_lines = ["   /\\   ", "  /  \\  ", " / /\\ \\ ", "/_/  \\_\\"]
if not raw_info_lines:
    raw_info_lines = [
        "user@fastfetch",
        "--------------",
        "OS: Linux (fastfetch-config)",
        "Kernel: 6.12-fastfetch",
        "CPU: Ultra-Core 60fps Engine",
        "GPU: Terminal Graphics 24-bit",
        "Memory: 4.20 GiB / 32.00 GiB",
    ]


stop_flag = False
resized_flag = False
def _on_sig(signum, _frame):
    global stop_flag
    stop_flag = True
def _on_winch(signum, _frame):
    global resized_flag
    resized_flag = True

signal.signal(signal.SIGINT, _on_sig)
signal.signal(signal.SIGTERM, _on_sig)
if hasattr(signal, "SIGWINCH"):
    signal.signal(signal.SIGWINCH, _on_winch)

tty_fd = None
old_tattr = None
try:
    tty_fd = os.open("/dev/tty", os.O_RDWR)
    old_tattr = termios.tcgetattr(tty_fd)
    tty.setraw(tty_fd)
except Exception:
    sys.exit(1)

def write_tty(s):
    try:
        os.write(tty_fd, s.encode("utf-8", errors="replace"))
    except Exception:
        pass

def enter_screen():
    write_tty("\x1b[?1049h\x1b[?25l\x1b[?1000h\x1b[?1002h\x1b[?1003h\x1b[?1006h\x1b[2J\x1b[H")

def clear_mode_screen():
    write_tty("\x1b[0m\x1b[2J\x1b[H")

def leave_screen():
    write_tty("\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[?25h\x1b[?1049l\x1b[0m")
    if old_tattr is not None and tty_fd is not None:
        try:
            termios.tcsetattr(tty_fd, termios.TCSADRAIN, old_tattr)
        except Exception:
            pass

def get_term_size():
    sz = shutil.get_terminal_size((100, 32))
    return max(60, sz.columns), max(20, sz.lines)

def hsv_to_rgb(h, s, v):
    h = h % 1.0
    i = int(h * 6.0)
    f = (h * 6.0) - i
    p = int(255 * v * (1.0 - s))
    q = int(255 * v * (1.0 - f * s))
    t = int(255 * v * (1.0 - (1.0 - f) * s))
    v255 = int(255 * v)
    i %= 6
    if i == 0: return v255, t, p
    if i == 1: return q, v255, p
    if i == 2: return p, v255, t
    if i == 3: return p, q, v255
    if i == 4: return t, p, v255
    return v255, p, q

def rgb_fg(r, g, b):
    return f"\x1b[38;2;{max(0,min(255,int(r)))};{max(0,min(255,int(g)))};{max(0,min(255,int(b)))}m"

def rgb_bg(r, g, b):
    return f"\x1b[48;2;{max(0,min(255,int(r)))};{max(0,min(255,int(g)))};{max(0,min(255,int(b)))}m"

_ANSI16_RGB = {
    30: (40, 44, 52), 31: (224, 92, 92), 32: (98, 210, 120), 33: (235, 195, 85),
    34: (95, 165, 245), 35: (205, 120, 230), 36: (75, 215, 235), 37: (225, 230, 240),
    90: (125, 132, 148), 91: (255, 115, 115), 92: (125, 245, 145), 93: (255, 225, 110),
    94: (125, 195, 255), 95: (235, 150, 255), 96: (110, 245, 255), 97: (255, 255, 255),
}

def ansi256_to_rgb(idx):
    idx = max(0, min(255, int(idx)))
    if idx < 8:
        return _ANSI16_RGB.get(30 + idx, (200, 200, 200))
    if idx < 16:
        return _ANSI16_RGB.get(90 + (idx - 8), (255, 255, 255))
    if idx < 232:
        n = idx - 16
        r = n // 36
        g = (n % 36) // 6
        b = n % 6
        steps = (0, 95, 135, 175, 215, 255)
        return (steps[r], steps[g], steps[b])
    v = 8 + (idx - 232) * 10
    return (v, v, v)

_CSI_RE = re.compile(r"\x1b\[([0-9;?]*)([A-Za-z])")
_OSC_RE = re.compile(r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)")

def parse_ansi_line(line, fallback_sgr=""):
    clean = _OSC_RE.sub("", line.rstrip("\r\n"))
    bold = False
    dim = False
    fg_seq = ""
    bg_seq = ""
    fg_rgb = None
    bg_rgb = None
    cells = []
    pos = 0
    n = len(clean)

    def cur_sgr():
        parts = []
        if bold: parts.append("\x1b[1m")
        if dim: parts.append("\x1b[2m")
        if fg_seq: parts.append(fg_seq)
        if bg_seq: parts.append(bg_seq)
        return "".join(parts)

    while pos < n:
        ch = clean[pos]
        if ch == "\x1b":
            m = _CSI_RE.match(clean, pos)
            if m:
                params_s, cmd = m.group(1), m.group(2)
                if cmd == "m":
                    raw_p = [int(x) for x in params_s.split(";") if x.isdigit()] if params_s else [0]
                    if not raw_p:
                        raw_p = [0]
                    i = 0
                    while i < len(raw_p):
                        p = raw_p[i]
                        if p == 0:
                            bold = dim = False
                            fg_seq = bg_seq = ""
                            fg_rgb = bg_rgb = None
                        elif p == 1:
                            bold = True
                        elif p == 2:
                            dim = True
                        elif p == 22:
                            bold = dim = False
                        elif p == 39:
                            fg_seq = ""; fg_rgb = None
                        elif p == 49:
                            bg_seq = ""; bg_rgb = None
                        elif (30 <= p <= 37) or (90 <= p <= 97):
                            fg_seq = f"\x1b[{p}m"
                            fg_rgb = _ANSI16_RGB.get(p)
                        elif (40 <= p <= 47) or (100 <= p <= 107):
                            bg_seq = f"\x1b[{p}m"
                            bg_rgb = _ANSI16_RGB.get(p - 10)
                        elif p == 38 and i + 1 < len(raw_p):
                            if raw_p[i + 1] == 5 and i + 2 < len(raw_p):
                                idx = raw_p[i + 2]
                                fg_seq = f"\x1b[38;5;{idx}m"
                                fg_rgb = ansi256_to_rgb(idx)
                                i += 2
                            elif raw_p[i + 1] == 2 and i + 4 < len(raw_p):
                                r, g, b = raw_p[i + 2], raw_p[i + 3], raw_p[i + 4]
                                fg_seq = f"\x1b[38;2;{r};{g};{b}m"
                                fg_rgb = (r, g, b)
                                i += 4
                        elif p == 48 and i + 1 < len(raw_p):
                            if raw_p[i + 1] == 5 and i + 2 < len(raw_p):
                                idx = raw_p[i + 2]
                                bg_seq = f"\x1b[48;5;{idx}m"
                                bg_rgb = ansi256_to_rgb(idx)
                                i += 2
                            elif raw_p[i + 1] == 2 and i + 4 < len(raw_p):
                                r, g, b = raw_p[i + 2], raw_p[i + 3], raw_p[i + 4]
                                bg_seq = f"\x1b[48;2;{r};{g};{b}m"
                                bg_rgb = (r, g, b)
                                i += 4
                        i += 1
                elif cmd == "C":
                    cnt = int(params_s) if params_s.isdigit() else 1
                    sgr_now = cur_sgr()
                    cells.extend([(" ", sgr_now, bg_rgb)] * min(80, max(1, cnt)))
                pos = m.end()
                continue
            pos += 1
            continue
        if ch == "\t":
            sgr_now = cur_sgr()
            cells.extend([(" ", sgr_now, bg_rgb)] * 4)
            pos += 1
            continue
        if ord(ch) < 32:
            pos += 1
            continue
        if (unicodedata.combining(ch) or ch in ("\ufe0e", "\ufe0f", "\u200d")) and cells:
            pc, ps, pr = cells[-1]
            cells[-1] = (pc + ch, ps, pr)
            pos += 1
            continue
        sgr_now = cur_sgr()
        if not sgr_now and ch != " " and fallback_sgr:
            sgr_now = fallback_sgr
        c_rgb = fg_rgb if (ch != " " and fg_rgb is not None) else (bg_rgb if bg_rgb is not None else fg_rgb)
        cells.append((ch, sgr_now, c_rgb))
        pos += 1
    return cells

def cells_to_ansi(cells, max_w=None, tint_sgr=None, bg_sgr=""):
    if max_w is not None:
        cells = cells[:max_w]
    if not cells:
        return ""
    out = []
    last_sgr = None
    for ch, sgr, _rgb in cells:
        eff_sgr = tint_sgr if (tint_sgr and ch != " ") else sgr
        if eff_sgr != last_sgr:
            out.append("\x1b[0m")
            if bg_sgr:
                out.append(bg_sgr)
            if eff_sgr:
                out.append(eff_sgr)
            last_sgr = eff_sgr
        elif bg_sgr and last_sgr is None:
            out.append(bg_sgr)
        out.append(ch)
    out.append("\x1b[0m")
    return "".join(out)

def format_info_line(txt, max_w, is_sel=False, ptr="", row_idx=None):
    hl = "\x1b[48;5;236m" if is_sel else ""
    mw = max(8, max_w)
    use_idx = row_idx
    if use_idx is None:
        use_idx = _info_text_to_idx.get(txt)
    if use_idx is not None and 0 <= use_idx < len(info_ansi_cells) and info_ansi_cells[use_idx]:
        return ptr + cells_to_ansi(info_ansi_cells[use_idx], max_w=mw, bg_sgr=hl)
    txt = txt[:mw]
    if ":" in txt:
        k_p, v_p = txt.split(":", 1)
        return f"{ptr}{hl}{key_c_ansi}{k_p}:\x1b[0m{hl}\x1b[1;37m{v_p}\x1b[0m"
    if txt.startswith("-") or txt.startswith("─") or txt.startswith("="):
        return f"{ptr}{hl}\x1b[2;36m{txt}\x1b[0m"
    return f"{ptr}{hl}{title_c_ansi}{txt}\x1b[0m"

def render_logo_row(r, tint_sgr=None, bg_sgr=""):
    if 0 <= r < len(logo_cells):
        return cells_to_ansi(logo_cells[r], max_w=logo_w, tint_sgr=tint_sgr, bg_sgr=bg_sgr)
    return (bg_sgr + (" " * logo_w) + "\x1b[0m") if bg_sgr else (" " * logo_w)

clean_mode = (os.environ.get("FF_CLEAN_DISPLAY") == "1") or (category == "clean")
body_top = 1 if clean_mode else 3

def finish_frame(out, drawn_body_rows, rows, footer_str, toast_str=None):
    start_row = body_top + drawn_body_rows
    if clean_mode:
        for ry in range(start_row, rows + 1):
            out.append(f"\x1b[{ry};1H\x1b[K")
        out.append("\x1b[0m\x1b[?2026l")
        write_tty("".join(out))
        return
    # Explicitly clear every remaining row down to rows-1 so old text never bleeds through
    end_row = (rows - 1) if toast_str is not None else rows
    for ry in range(start_row, end_row):
        out.append(f"\x1b[{ry};1H\x1b[K")
    if toast_str is not None:
        out.append(f"\x1b[{rows-1};1H{toast_str}\x1b[K\x1b[0m")
    out.append(f"\x1b[{rows};1H{footer_str}\x1b[K\x1b[0m\x1b[?2026l")
    write_tty("".join(out))

mouse_re = re.compile(r"\x1b\[<(\d+);(\d+);(\d+)([Mm])")

def poll_inputs():
    events = []
    while True:
        r, _, _ = select.select([tty_fd], [], [], 0)
        if not r:
            break
        try:
            data = os.read(tty_fd, 1024).decode("utf-8", errors="ignore")
        except Exception:
            break
        if not data:
            break
        pos = 0
        while pos < len(data):
            m = mouse_re.match(data, pos)
            if m:
                btn, col, row, state = int(m.group(1)), int(m.group(2)), int(m.group(3)), m.group(4)
                events.append(("MOUSE", btn, col, row, state))
                pos = m.end()
                continue
            if data.startswith("\x1b[A", pos): events.append(("KEY", "UP")); pos += 3; continue
            if data.startswith("\x1b[B", pos): events.append(("KEY", "DOWN")); pos += 3; continue
            if data.startswith("\x1b[C", pos): events.append(("KEY", "RIGHT")); pos += 3; continue
            if data.startswith("\x1b[D", pos): events.append(("KEY", "LEFT")); pos += 3; continue
            if data.startswith("\x1b[3~", pos): events.append(("KEY", "DEL")); pos += 4; continue
            if data[pos] == "\x1b":
                if pos + 1 == len(data):
                    events.append(("KEY", "ESC"))
                pos += 1
                continue
            ch = data[pos]
            if ch in ("\r", "\n"):
                events.append(("KEY", "ENTER"))
            elif ch == "\t":
                events.append(("KEY", "TAB"))
            elif ch == "\x03":
                events.append(("KEY", "QUIT"))
            elif ch in ("\x7f", "\x08"):
                events.append(("KEY", "BACKSPACE"))
            else:
                events.append(("KEY", ch))
            pos += 1
    return events

def parse_color_ansi(spec, fallback="\x1b[1;36m"):
    s = (spec or "").strip().lower()
    if not s:
        return fallback
    if s.startswith("#") and len(s) in (4, 7):
        try:
            hx = s[1:]
            if len(hx) == 3:
                hx = "".join(c * 2 for c in hx)
            return f"\x1b[1m\x1b[38;2;{int(hx[0:2],16)};{int(hx[2:4],16)};{int(hx[4:6],16)}m"
        except Exception:
            return fallback
    cmap = {
        "black": "\x1b[1;30m", "red": "\x1b[1;31m", "green": "\x1b[1;32m",
        "yellow": "\x1b[1;33m", "blue": "\x1b[1;34m", "magenta": "\x1b[1;35m",
        "cyan": "\x1b[1;36m", "white": "\x1b[1;37m",
        "light_black": "\x1b[1;90m", "light_red": "\x1b[1;91m", "light_green": "\x1b[1;92m",
        "light_yellow": "\x1b[1;93m", "light_blue": "\x1b[1;94m", "light_magenta": "\x1b[1;95m",
        "light_cyan": "\x1b[1;96m", "light_white": "\x1b[1;97m",
    }
    return cmap.get(s, fallback)

_col_parts = (init_cols_raw.split("|") + ["", "", "", "0", "2", "4"])[:6]
logo_c1_ansi = parse_color_ansi(_col_parts[0], "\x1b[1;36m")
key_c_ansi = parse_color_ansi(_col_parts[1], logo_c1_ansi)
title_c_ansi = parse_color_ansi(_col_parts[2], "\x1b[1;32m")
try:
    logo_pad_top = max(0, min(6, int(_col_parts[3] or 0)))
except Exception:
    logo_pad_top = 0
try:
    logo_pad_left = max(1, min(12, int(_col_parts[4] or 2)))
except Exception:
    logo_pad_left = 2
try:
    logo_pad_right = max(2, min(12, int(_col_parts[5] or 4)))
except Exception:
    logo_pad_right = 4

def build_logo_state(plain_fallback, ansi_lines):
    term_c, _ = get_term_size()
    max_lw = max(24, term_c - 26)
    src = ansi_lines if ansi_lines else plain_fallback
    parsed = [parse_ansi_line(l, logo_c1_ansi) for l in src]
    plain = ["".join(c[0] for c in row) for row in parsed]
    if not any(l.strip() for l in plain):
        parsed = [parse_ansi_line(l, logo_c1_ansi) for l in plain_fallback]
        plain = ["".join(c[0] for c in row) for row in parsed]
    lh = len(plain)
    lw = max((len(l) for l in plain), default=12)
    lw = max(12, min(max_lw, lw))
    grid = [l.ljust(lw)[:lw] for l in plain]
    cells = []
    for row in parsed:
        r_cells = row[:lw]
        if len(r_cells) < lw:
            r_cells = r_cells + [(" ", "", None)] * (lw - len(r_cells))
        cells.append(r_cells)
    return plain, lh, lw, grid, cells

def build_info_state(plain_lines, ansi_lines):
    non_empty_ansi = [l for l in ansi_lines if "".join(c[0] for c in parse_ansi_line(l)).strip()]
    if non_empty_ansi:
        cells = [parse_ansi_line(l) for l in non_empty_ansi]
        plain = ["".join(c[0] for c in row) for row in cells]
    else:
        plain = list(plain_lines)
        cells = [[] for _ in plain]
    idx_map = {}
    for i, t in enumerate(plain):
        idx_map.setdefault(t, i)
    return plain, cells, idx_map

logo_lines, logo_h, logo_w, logo_grid, logo_cells = build_logo_state(raw_logo_lines, raw_logo_ansi)
info_lines, info_ansi_cells, _info_text_to_idx = build_info_state(raw_info_lines, raw_info_ansi)

persist_fx_route = (not clean_mode) and ((category == "interact") or (os.environ.get("FF_FROM_ACTIVE_FX") == "1"))
fx_prefs_file = os.path.join(os.path.dirname(cfg_file), ".fx_prefs.json")

def load_fx_prefs():
    try:
        if os.path.isfile(fx_prefs_file):
            with open(fx_prefs_file, "r", encoding="utf-8", errors="replace") as f:
                data = json.load(f)
                if isinstance(data, dict):
                    return data
    except Exception:
        pass
    return {}

def save_fx_prefs():
    try:
        d = os.path.dirname(fx_prefs_file)
        os.makedirs(d, exist_ok=True)
        tmp = fx_prefs_file + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(fx_prefs, f, separators=(",", ":"))
        os.replace(tmp, fx_prefs_file)
    except Exception:
        pass

fx_prefs = load_fx_prefs()

last_fx_file = os.path.join(os.path.dirname(active_fx_file), ".last_effect") if active_fx_file else ""

def read_active_fx():
    try:
        if active_fx_file and os.path.isfile(active_fx_file):
            with open(active_fx_file, "r", encoding="utf-8", errors="replace") as f:
                v = f.read().strip().lower()
                if v and v not in ("off", "none"):
                    return v
    except Exception:
        pass
    return "none"

def read_last_fx():
    try:
        if last_fx_file and os.path.isfile(last_fx_file):
            with open(last_fx_file, "r", encoding="utf-8", errors="replace") as f:
                v = f.read().strip().lower()
                if v and v not in ("off", "none"):
                    return v
    except Exception:
        pass
    return "rainbow"

def save_active_fx(fx_name):
    if not active_fx_file:
        return
    try:
        cfg_dir = os.path.dirname(cfg_file)
        fast_meta = os.path.join(cfg_dir, ".fast_meta")
        if os.path.exists(fast_meta):
            os.remove(fast_meta)
        val = (fx_name or "").strip().lower()
        if not val or val in ("off", "none", "clear", "reset"):
            prev = read_active_fx()
            if prev != "none" and last_fx_file:
                os.makedirs(os.path.dirname(last_fx_file), exist_ok=True)
                with open(last_fx_file, "w", encoding="utf-8") as lf:
                    lf.write(prev + "\n")
            if os.path.exists(active_fx_file):
                os.remove(active_fx_file)
        else:
            os.makedirs(os.path.dirname(active_fx_file), exist_ok=True)
            with open(active_fx_file, "w", encoding="utf-8") as f:
                f.write(val + "\n")
            if last_fx_file:
                with open(last_fx_file, "w", encoding="utf-8") as lf:
                    lf.write(val + "\n")
    except Exception:
        pass

def reload_canvas_state(reload_logo=True, reload_info=True):
    global info_lines, info_ansi_cells, _info_text_to_idx, mod_names, logo_lines, logo_h, logo_w, logo_grid, logo_cells, logo_c1_ansi, key_c_ansi, title_c_ansi, logo_pad_top, logo_pad_left, logo_pad_right
    if reload_logo:
        try:
            dump = subprocess.check_output([self_bin, "_interact-dump"], stderr=subprocess.DEVNULL).decode("utf-8", errors="replace")
            if "\n__FF_MODS__\n" in dump or dump.endswith("\n__FF_MODS__"):
                head_part, mod_part = dump.split("__FF_MODS__", 1)
                head_lines = [l.rstrip("\r") for l in head_part.splitlines()]
                if head_lines and head_lines[0].startswith("COLORS\t"):
                    cp = (head_lines[0].split("\t") + ["", "", "", "0", "2", "4"])[1:7]
                    logo_c1_ansi = parse_color_ansi(cp[0], "\x1b[1;36m")
                    key_c_ansi = parse_color_ansi(cp[1], logo_c1_ansi)
                    title_c_ansi = parse_color_ansi(cp[2], "\x1b[1;32m")
                    try: logo_pad_top = max(0, min(6, int(cp[3] or 0)))
                    except Exception: pass
                    try: logo_pad_left = max(1, min(12, int(cp[4] or 2)))
                    except Exception: pass
                    try: logo_pad_right = max(2, min(12, int(cp[5] or 4)))
                    except Exception: pass
                    head_lines = head_lines[1:]
                if head_lines:
                    logo_lines, logo_h, logo_w, logo_grid, logo_cells = build_logo_state(head_lines, head_lines)
                mod_names = [m.strip() for m in mod_part.splitlines() if m.strip()]
        except Exception:
            pass
    if reload_info:
        try:
            out = subprocess.check_output(["fastfetch", "--config", cfg_file, "--logo", "none", "--pipe", "false"], stderr=subprocess.DEVNULL).decode("utf-8", errors="replace")
            ansi_out = [l.rstrip("\r") for l in out.splitlines()]
            raw = [re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", l).rstrip("\r") for l in ansi_out if re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", l).strip()]
            info_lines, info_ansi_cells, _info_text_to_idx = build_info_state(raw, ansi_out)
        except Exception:
            pass

def reload_fastfetch_info():
    reload_canvas_state(reload_logo=True, reload_info=True)

def prompt_inline_text(prompt_label, default_val=""):
    cols, rows = get_term_size()
    buf = list(default_val)
    while not stop_flag:
        s = "".join(buf)
        bar = f"\x1b[{rows-1};1H\x1b[48;5;236m\x1b[1;36m ▸ {prompt_label}: \x1b[1;37m{s}█\x1b[K\x1b[0m"
        write_tty("\x1b[?2026h" + bar + "\x1b[?2026l")
        r, _, _ = select.select([tty_fd], [], [], 0.05)
        if not r:
            continue
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("ESC", "QUIT"):
                    return None
                if k == "ENTER":
                    return "".join(buf)
                if k == "BACKSPACE":
                    if buf:
                        buf.pop()
                elif len(k) == 1 and ord(k) >= 32:
                    buf.append(k)
    return None

# ff fx hand
def run_hand_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    target_row = min(max(0, len(info_lines) - 1), max(0, int(fx_prefs.get("hand_target_row", min(2, max(0, len(info_lines) - 1))))))
    auto_mode = bool(fx_prefs.get("hand_auto", True))
    hand_state = "IDLE"
    hand_x = logo_w + 1
    grabbed_idx = -1
    grabbed_text = ""
    stolen_lines = {}
    crunch_particles = []
    shake_t = 0.0
    auto_timer = time.monotonic() + 0.6
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1

    def persist_hand():
        fx_prefs["hand_auto"] = auto_mode
        fx_prefs["hand_target_row"] = target_row
        save_fx_prefs()

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    persist_hand()
                    return None
                elif k == "TAB" and not clean_mode:
                    persist_hand()
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    persist_hand()
                    return "__SANDBOX__"
                elif k in ("UP", "k", "K", "w", "W"):
                    target_row = (target_row - 1) % max(1, len(info_lines))
                    auto_mode = False
                    persist_hand()
                elif k in ("DOWN", "j", "J", "s", "S"):
                    target_row = (target_row + 1) % max(1, len(info_lines))
                    auto_mode = False
                    persist_hand()
                elif k in (" ", "ENTER", "g", "G"):
                    if hand_state == "IDLE" and target_row not in stolen_lines:
                        hand_state = "REACHING"
                        grabbed_idx = target_row
                        hand_x = logo_w
                elif k in ("t", "T"):
                    if stolen_lines:
                        restore_i = sorted(stolen_lines.keys())[-1]
                        grabbed_idx = restore_i
                        grabbed_text = stolen_lines.pop(restore_i)
                        hand_x = max(4, logo_w // 2)
                        hand_state = "THROWING"
                elif k in ("a", "A"):
                    auto_mode = not auto_mode
                    auto_timer = t0 + 0.4
                    persist_hand()
                elif k in ("r", "R"):
                    stolen_lines.clear()
                    hand_state = "IDLE"
                    crunch_particles.clear()
                    auto_mode = True
                    persist_hand()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                line_idx = mr - body_top
                if 0 <= line_idx < len(info_lines):
                    target_row = line_idx
                if st == "M" and (btn & 3) == 0 and hand_state == "IDLE":
                    if target_row in stolen_lines:
                        grabbed_idx = target_row
                        grabbed_text = stolen_lines.pop(target_row)
                        hand_x = max(4, logo_w // 2)
                        hand_state = "THROWING"
                    else:
                        hand_state = "REACHING"
                        grabbed_idx = target_row
                        hand_x = logo_w
                        auto_mode = False
                        persist_hand()
                elif st == "M" and (btn & 3) == 2 and stolen_lines:
                    restore_i = sorted(stolen_lines.keys())[-1]
                    grabbed_idx = restore_i
                    grabbed_text = stolen_lines.pop(restore_i)
                    hand_x = max(4, logo_w // 2)
                    hand_state = "THROWING"

        if auto_mode and hand_state == "IDLE" and t0 >= auto_timer:
            avail = [i for i in range(len(info_lines)) if i not in stolen_lines and info_lines[i].strip()]
            if avail:
                target_row = random.choice(avail)
                grabbed_idx = target_row
                hand_x = logo_w
                hand_state = "REACHING"
            else:
                stolen_lines.clear()
                auto_timer = t0 + 1.0

        if hand_state == "REACHING":
            hand_x += 2.6
            if hand_x >= info_col + 2:
                hand_x = info_col + 2
                hand_state = "GRABBING"
                shake_t = t0 + 0.32
                grabbed_text = info_lines[grabbed_idx] if 0 <= grabbed_idx < len(info_lines) else ""
                stolen_lines[grabbed_idx] = grabbed_text
        elif hand_state == "GRABBING":
            if t0 >= shake_t:
                hand_state = "PULLING"
        elif hand_state == "PULLING":
            hand_x -= 2.4
            if hand_x <= max(4, logo_w // 2):
                hand_state = "CRUNCHING"
                hy = body_top + grabbed_idx
                for _ in range(22):
                    ch = random.choice(list(grabbed_text.strip() or "*#@%!"))
                    crunch_particles.append([float(max(4, logo_w // 2)), float(hy), random.uniform(-1.8, 2.2), random.uniform(-0.9, 0.9), ch, random.uniform(0.0, 1.0), 18])
                shake_t = t0 + 0.35
        elif hand_state == "CRUNCHING":
            if t0 >= shake_t:
                hand_state = "IDLE"
                auto_timer = t0 + 0.9
        elif hand_state == "THROWING":
            hand_x += 3.0
            if hand_x >= info_col:
                hand_state = "IDLE"
                auto_timer = t0 + 0.9

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH INTERACTIVE GRABBER HAND\x1b[0m  \x1b[2m|  Stolen Specs: \x1b[1;33m{len(stolen_lines)}/{len(info_lines)}\x1b[0m  \x1b[2m|  Auto: \x1b[1;32m{'ON' if auto_mode else 'OFF'}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)) + (0 if clean_mode else 2))
        for r in range(max_h):
            l_col = "\x1b[1;31m" if hand_state == "CRUNCHING" else None
            l_rendered = render_logo_row(r, tint_sgr=l_col)
            line_buf = (" " * logo_pad_left) + l_rendered + gap_spaces
            if r < len(info_lines):
                is_sel = (not clean_mode) and (r == target_row)
                ptr = "\x1b[1;33m▸\x1b[0m " if is_sel else "  "
                if r in stolen_lines:
                    if hand_state in ("GRABBING", "PULLING") and r == grabbed_idx:
                        pass
                    else:
                        ghost = "░" * min(28, max(8, len(info_lines[r])))
                        line_buf += f"{ptr}\x1b[2;31m[SNATCHED BY LOGO] {ghost}\x1b[0m"
                else:
                    line_buf += format_info_line(info_lines[r], cols - info_col - 4, is_sel, ptr, row_idx=r)
            out.append(line_buf + "\x1b[K\r\n")

        active_r = grabbed_idx if hand_state != "IDLE" else target_row
        hy = body_top + max(0, min(max_avail - 1, active_r))
        arm_start = max(4, logo_pad_left + logo_w - 2)
        hx = int(hand_x)
        if hand_state == "IDLE":
            out.append(f"\x1b[{hy};{arm_start}H\x1b[1;33m═══╣🖐\x1b[0m")
        else:
            if hand_state == "GRABBING":
                jitter_y = hy + random.choice([-1, 0, 1]) if random.random() < 0.5 else hy
                hy = max(body_top, min(rows - (1 if clean_mode else 3), jitter_y))
            arm_len = max(1, hx - arm_start)
            arm_str = "═" * (arm_len - 1) + "╬"
            claw = "🖐" if hand_state == "REACHING" else ("✊" if hand_state in ("GRABBING", "PULLING") else "💥")
            out.append(f"\x1b[{hy};{arm_start}H\x1b[1;33m{arm_str}{claw}\x1b[0m")
            if hand_state in ("GRABBING", "PULLING", "THROWING") and grabbed_text:
                yank_col = max(2, min(cols - 15, hx + 2))
                clipped = grabbed_text[:max(6, cols - yank_col - 2)]
                out.append(f"\x1b[{hy};{yank_col}H\x1b[48;2;180;30;60m\x1b[1;37m {clipped} \x1b[0m")

        next_p = []
        p_ymax = rows if clean_mode else (rows - 3)
        for p in crunch_particles:
            p[0] += p[2]; p[1] += p[3]; p[3] += 0.08; p[6] -= 1
            px, py = int(p[0]), int(p[1])
            if p[6] > 0 and 2 <= px < cols - 1 and body_top <= py <= p_ymax:
                r_c, g_c, b_c = hsv_to_rgb(p[5], 0.9, 1.0)
                out.append(f"\x1b[{py};{px}H{rgb_fg(r_c, g_c, b_c)}\x1b[1m{p[4]}\x1b[0m")
                next_p.append(p)
        crunch_particles = next_p

        footer = "\x1b[48;5;235m\x1b[1;36m [Click/Space]\x1b[0m\x1b[48;5;235m Grab  \x1b[1;33m[↑/↓]\x1b[0m\x1b[48;5;235m Aim  \x1b[1;32m[t]\x1b[0m\x1b[48;5;235m Throw  \x1b[1;35m[a]\x1b[0m\x1b[48;5;235m Auto  \x1b[1;37m[r]\x1b[0m\x1b[48;5;235m Reset  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;33m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        dt = time.monotonic() - t0
        if dt < 0.025:
            time.sleep(0.025 - dt)

# ff 3d
def run_3d_fx():
    clear_mode_screen()
    pts_raw = []
    min_c, max_c, min_r, max_r = logo_w, 0, logo_h, 0
    for r, row_cells in enumerate(logo_cells):
        for c, (ch, _sgr, c_rgb) in enumerate(row_cells):
            if ch != " ":
                pts_raw.append((c, r, ch, c_rgb or (90, 215, 245)))
                if c < min_c: min_c = c
                if c > max_c: max_c = c
                if r < min_r: min_r = r
                if r > max_r: max_r = r
    if not pts_raw:
        pts_raw = [(0, 0, "#", (90, 215, 245))]
        min_c = max_c = min_r = max_r = 0

    span_c = max(2.0, (max_c - min_c + 1) * 0.5)
    span_r = max(2.0, float(max_r - min_r + 1))
    mid_c = (min_c + max_c) / 2.0
    mid_r = (min_r + max_r) / 2.0
    norm_r = 10.0 / max(1.0, max(span_c * 0.5, span_r * 0.5))
    pts_2d = [((c - mid_c) * 0.5 * norm_r, (r - mid_r) * norm_r, ch, c_rgb) for c, r, ch, c_rgb in pts_raw]

    shader_names = ["True-Color 3D", "Voxel Depth (█▓▒░)", "Rainbow 3D Chrome", "Cyber Hologram", "Extruded ASCII", "Synced Theme 3D"]
    theme_acc = fx_prefs.get("theme_accent_rgb") or [90, 215, 245]
    theme_sec = fx_prefs.get("theme_secondary_rgb") or [160, 120, 255]
    if not (isinstance(theme_acc, list) and len(theme_acc) == 3):
        theme_acc = [90, 215, 245]
    if not (isinstance(theme_sec, list) and len(theme_sec) == 3):
        theme_sec = [160, 120, 255]
    yaw = float(fx_prefs.get("3d_yaw", 0.0))
    pitch = float(fx_prefs.get("3d_pitch", 0.15))
    auto_spin = bool(fx_prefs.get("3d_auto_spin", True))
    zoom = max(0.45, min(2.2, float(fx_prefs.get("3d_zoom", 1.05))))
    depth_layers = max(2, min(9, int(fx_prefs.get("3d_depth", 5))))
    shader_mode = int(fx_prefs.get("3d_shader", 0)) % len(shader_names)
    drag_last = None

    def persist_3d():
        fx_prefs["3d_yaw"] = round(yaw, 4)
        fx_prefs["3d_pitch"] = round(pitch, 4)
        fx_prefs["3d_auto_spin"] = auto_spin
        fx_prefs["3d_zoom"] = round(zoom, 3)
        fx_prefs["3d_depth"] = depth_layers
        fx_prefs["3d_shader"] = shader_mode
        save_fx_prefs()

    try:
      while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        max_avail = (rows - 1) if clean_mode else (rows - 4)
        box_w = min(max(30, cols - 26), max(34, logo_w + 10))
        box_h = min(max_avail, max(18, logo_h + 4))
        info_col = box_w + max(4, logo_pad_right + 1)
        gap_spaces = " " * max(2, logo_pad_right)

        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    persist_3d()
                    return None
                elif k == "TAB" and not clean_mode:
                    persist_3d()
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    persist_3d()
                    return "__SANDBOX__"
                elif k in ("LEFT", "a", "A", "h"):
                    yaw -= 0.14; auto_spin = False; persist_3d()
                elif k in ("RIGHT", "l"):
                    yaw += 0.14; auto_spin = False; persist_3d()
                elif k in ("UP", "w", "W", "k"):
                    pitch -= 0.12; auto_spin = False; persist_3d()
                elif k in ("DOWN", "j"):
                    pitch += 0.12; auto_spin = False; persist_3d()
                elif k == " ":
                    auto_spin = not auto_spin; persist_3d()
                elif k in ("+", "="):
                    zoom = min(2.2, zoom + 0.12); persist_3d()
                elif k in ("-", "_"):
                    zoom = max(0.45, zoom - 0.12); persist_3d()
                elif k in ("d", "D", "[", "]"):
                    depth_layers = 2 + ((depth_layers - 1) % 8); persist_3d()
                elif k in ("s", "S", "c", "C"):
                    shader_mode = (shader_mode + 1) % len(shader_names); persist_3d()
                elif k in ("r", "R"):
                    yaw, pitch, zoom, depth_layers, shader_mode, auto_spin = 0.0, 0.15, 1.05, 5, 0, True
                    persist_3d()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if btn == 64:
                    zoom = min(2.2, zoom + 0.1); persist_3d()
                elif btn == 65:
                    zoom = max(0.45, zoom - 0.1); persist_3d()
                elif (btn & 32) and drag_last is not None:
                    yaw += (mc - drag_last[0]) * 0.07
                    pitch += (mr - drag_last[1]) * 0.06
                    drag_last = (mc, mr)
                    auto_spin = False
                    persist_3d()
                elif st == "M" and (btn & 3) == 0:
                    drag_last = (mc, mr)
                elif st == "m":
                    drag_last = None

        if auto_spin:
            yaw += 0.065
            pitch = math.sin(t0 * 0.9) * 0.25

        cos_y, sin_y = math.cos(yaw), math.sin(yaw)
        cos_x, sin_x = math.cos(pitch), math.sin(pitch)
        zbuf = [[-999.0] * box_w for _ in range(box_h)]
        cbuf = [[" "] * box_w for _ in range(box_h)]
        colbuf = [[""] * box_w for _ in range(box_h)]

        half_w = box_w / 2.0
        half_h = box_h / 2.0
        fit_s = min((box_w - 4) / 46.0, (box_h - 3) / 23.0)
        shades = "·░▒▓█"

        for z_idx in range(depth_layers):
            z0 = (z_idx - (depth_layers - 1) / 2.0) * (3.2 / max(1, depth_layers - 1))
            is_front = (z_idx == depth_layers - 1)
            is_edge = (z_idx == 0 or is_front)
            for x0, y0, ch, (cr, cg, cb) in pts_2d:
                rx = x0 * cos_y + z0 * sin_y
                rz = -x0 * sin_y + z0 * cos_y
                ry = y0 * cos_x - rz * sin_x
                rz2 = y0 * sin_x + rz * cos_x
                fov = 34.0
                persp = (fov / max(8.0, fov - rz2)) * fit_s * zoom
                sx = int(round(half_w + rx * persp * 2.0))
                sy = int(round(half_h + ry * persp))
                if 0 <= sx < box_w and 0 <= sy < box_h and rz2 > zbuf[sy][sx]:
                    zbuf[sy][sx] = rz2
                    lum = max(0.0, min(1.0, (rz2 + 10.0) / 20.0))
                    if is_edge:
                        lum = min(1.0, lum + 0.18)
                    if shader_mode == 0:
                        lit = 0.42 + 0.68 * lum
                        cbuf[sy][sx] = ch if is_edge else ("▓" if lum > 0.55 else "▒")
                        colbuf[sy][sx] = rgb_fg(min(255, cr * lit), min(255, cg * lit), min(255, cb * lit))
                    elif shader_mode == 1:
                        s_ch = shades[min(len(shades) - 1, int(lum * len(shades)))]
                        cbuf[sy][sx] = s_ch
                        colbuf[sy][sx] = rgb_fg(40 + 180 * lum, 140 + 115 * lum, 200 + 55 * lum)
                    elif shader_mode == 2:
                        s_ch = shades[min(len(shades) - 1, int(lum * len(shades)))]
                        hue = (t0 * 0.25 + (sx + sy) * 0.03) % 1.0
                        r_c, g_c, b_c = hsv_to_rgb(hue, 0.85, 0.35 + 0.65 * lum)
                        cbuf[sy][sx] = s_ch
                        colbuf[sy][sx] = rgb_fg(r_c, g_c, b_c)
                    elif shader_mode == 3:
                        scan = 1.0 if (sy + int(t0 * 15)) % 3 != 0 else 0.55
                        cbuf[sy][sx] = "▓" if is_edge else "░"
                        colbuf[sy][sx] = rgb_fg(20 * scan, 255 * lum * scan, 180 * lum * scan)
                    elif shader_mode == 4:
                        cbuf[sy][sx] = ch if is_edge else "▒"
                        colbuf[sy][sx] = rgb_fg(70 + 185 * lum, 170 + 85 * lum, 255)
                    else:
                        t_mix = max(0.0, min(1.0, (sy / max(1.0, float(box_h - 1))) * 0.65 + (1.0 - lum) * 0.35))
                        tr = theme_acc[0] * (1.0 - t_mix) + theme_sec[0] * t_mix
                        tg = theme_acc[1] * (1.0 - t_mix) + theme_sec[1] * t_mix
                        tb = theme_acc[2] * (1.0 - t_mix) + theme_sec[2] * t_mix
                        lit = 0.45 + 0.65 * lum
                        cbuf[sy][sx] = ch if is_edge else ("▓" if lum > 0.5 else "░")
                        colbuf[sy][sx] = rgb_fg(min(255, tr * lit), min(255, tg * lit), min(255, tb * lit))

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH 3D EXTRUDED LOGO ENGINE\x1b[0m  \x1b[2m|  Shader: \x1b[1;33m{shader_names[shader_mode]}\x1b[0m  \x1b[2m|  Depth: \x1b[1;32m{depth_layers}x\x1b[0m  \x1b[2m|  Zoom: \x1b[1;37m{zoom:.2f}x\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 94)) + "\x1b[0m\x1b[K\r\n")

        total_rows = min(max_avail, max(box_h, len(info_lines)))
        for r in range(total_rows):
            row_chars = []
            if r < box_h:
                for c in range(box_w):
                    if cbuf[r][c] != " ":
                        row_chars.append(f"{colbuf[r][c]}{cbuf[r][c]}\x1b[0m")
                    else:
                        row_chars.append(" ")
            else:
                row_chars.append(" " * box_w)
            line_str = " " + "".join(row_chars) + gap_spaces
            if r < len(info_lines):
                line_str += format_info_line(info_lines[r], cols - info_col - 2, row_idx=r)
            out.append(line_str + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;36m [Drag/Arrows]\x1b[0m\x1b[48;5;235m Spin  \x1b[1;33m[+/-]\x1b[0m\x1b[48;5;235m Zoom  \x1b[1;32m[c]\x1b[0m\x1b[48;5;235m Shader  \x1b[1;35m[d]\x1b[0m\x1b[48;5;235m Depth  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;33m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_rows, rows, footer)
        dt = time.monotonic() - t0
        if dt < 0.022:
            time.sleep(0.022 - dt)
    finally:
        persist_3d()

# ff chomp
def run_chomp_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
    eaten = [set() for _ in range(len(info_lines))]
    pac_row = min(max(0, len(info_lines) - 1), max(0, int(fx_prefs.get("chomp_row", min(2, max(0, len(info_lines) - 1))))))
    pac_x = float(logo_pad_left + logo_w + 1)
    bytes_eaten = 0
    crumbs = []

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("UP", "w", "W", "k"):
                    pac_row = (pac_row - 1) % max(1, len(info_lines))
                    pac_x = float(info_col)
                    fx_prefs["chomp_row"] = pac_row; save_fx_prefs()
                elif k in ("DOWN", "s", "S", "j"):
                    pac_row = (pac_row + 1) % max(1, len(info_lines))
                    pac_x = float(info_col)
                    fx_prefs["chomp_row"] = pac_row; save_fx_prefs()
                elif k in ("r", "R"):
                    eaten = [set() for _ in range(len(info_lines))]
                    bytes_eaten = 0
                    pac_x = float(logo_w + 1)
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and 0 <= mr - body_top < len(info_lines):
                    pac_row = mr - body_top
                    pac_x = float(info_col)
                    fx_prefs["chomp_row"] = pac_row; save_fx_prefs()

        pac_x += 1.15
        rel_c = int(pac_x) - info_col
        if 0 <= pac_row < len(info_lines):
            line_len = len(info_lines[pac_row])
            for c_idx in range(max(0, rel_c - 1), min(line_len, rel_c + 1)):
                if c_idx not in eaten[pac_row] and info_lines[pac_row][c_idx] != " ":
                    eaten[pac_row].add(c_idx)
                    bytes_eaten += 1
                    crumbs.append([float(info_col + c_idx), float(body_top + pac_row), random.uniform(-0.8, -0.2), random.uniform(-0.5, 0.5), 12])
            if rel_c > line_len + 4:
                uneaten_rows = [i for i in range(len(info_lines)) if len(eaten[i]) < len(info_lines[i].replace(" ", ""))]
                if uneaten_rows:
                    pac_row = uneaten_rows[0]
                    pac_x = float(logo_w + 1)
                else:
                    eaten = [set() for _ in range(len(info_lines))]
                    pac_row = 0
                    pac_x = float(logo_w + 1)

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;33mFASTFETCH LOGO CHOMPER\x1b[0m  \x1b[2m|  Hardware Specs Eaten: \x1b[1;32m{bytes_eaten} B\x1b[0m  \x1b[2m|  Target Line: \x1b[1;36m#{pac_row + 1}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[33m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)))
        for r in range(max_h):
            row_buf = (" " * logo_pad_left) + render_logo_row(r) + gap_spaces
            if r < len(info_lines):
                chars = []
                row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
                for idx, ch in enumerate(info_lines[r][:max(10, cols - info_col - 2)]):
                    if idx in eaten[r]:
                        chars.append("\x1b[2;33m·\x1b[0m" if idx % 3 == 0 else " ")
                    else:
                        sc = row_c[idx][1] if idx < len(row_c) and row_c[idx][1] else "\x1b[1;37m"
                        chars.append(f"{sc}{ch}\x1b[0m")
                row_buf += "".join(chars)
            out.append(row_buf + "\x1b[K\r\n")

        mouth_open = (int(t0 * 14) % 2 == 0)
        pac_sprite = "\x1b[1;33mᗧ\x1b[0m" if mouth_open else "\x1b[1;33m●\x1b[0m"
        py = body_top + pac_row
        px = max(2, min(cols - 3, int(pac_x)))
        y_max = rows if clean_mode else (rows - 1)
        if body_top <= py <= y_max:
            out.append(f"\x1b[{py};{px}H{pac_sprite}")

        next_c = []
        for cr in crumbs:
            cr[0] += cr[2]; cr[1] += cr[3]; cr[4] -= 1
            if cr[4] > 0 and 2 <= int(cr[0]) < cols - 1 and body_top <= int(cr[1]) <= y_max:
                out.append(f"\x1b[{int(cr[1])};{int(cr[0])}H\x1b[1;33m*\x1b[0m")
                next_c.append(cr)
        crumbs = next_c

        footer = "\x1b[48;5;235m\x1b[1;33m [↑/↓/Click]\x1b[0m\x1b[48;5;235m Steer  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Respawn  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        time.sleep(0.025)

# ff laser
def run_laser_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
    aim_row = min(max(0, len(info_lines) - 1), max(0, int(fx_prefs.get("laser_row", min(2, max(0, len(info_lines) - 1))))))
    firing = bool(fx_prefs.get("laser_firing", True))
    heat_map = {}
    sparks = []

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    fx_prefs["laser_row"] = aim_row
                    fx_prefs["laser_firing"] = firing
                    save_fx_prefs()
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("UP", "w", "W", "k"):
                    aim_row = (aim_row - 1) % max(1, len(info_lines))
                    fx_prefs["laser_row"] = aim_row; save_fx_prefs()
                elif k in ("DOWN", "s", "S", "j"):
                    aim_row = (aim_row + 1) % max(1, len(info_lines))
                    fx_prefs["laser_row"] = aim_row; save_fx_prefs()
                elif k == " ":
                    firing = not firing
                    fx_prefs["laser_firing"] = firing; save_fx_prefs()
                elif k in ("r", "R"):
                    heat_map.clear()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if btn == 64:
                    aim_row = (aim_row - 1) % max(1, len(info_lines))
                    fx_prefs["laser_row"] = aim_row; save_fx_prefs()
                elif btn == 65:
                    aim_row = (aim_row + 1) % max(1, len(info_lines))
                    fx_prefs["laser_row"] = aim_row; save_fx_prefs()
                elif 0 <= mr - body_top < len(info_lines):
                    aim_row = mr - body_top
                    fx_prefs["laser_row"] = aim_row
                if st == "M" and (btn & 3) == 0 and btn not in (64, 65):
                    firing = True
                    fx_prefs["laser_firing"] = True; save_fx_prefs()

        if firing and 0 <= aim_row < len(info_lines):
            line = info_lines[aim_row]
            hit_c = len(line)
            for idx, ch in enumerate(line):
                if ch != " " and heat_map.get((aim_row, idx), 0.0) < 1.5:
                    hit_c = idx
                    heat_map[(aim_row, idx)] = heat_map.get((aim_row, idx), 0.0) + 0.38
                    break
            beam_end_x = min(cols - 2, info_col + hit_c)
            for _ in range(4):
                sparks.append([float(beam_end_x), float(body_top + aim_row), random.uniform(-1.5, 1.5), random.uniform(-0.8, 0.8), random.choice(["*", "+", "·", "×"]), 10])
        else:
            beam_end_x = logo_w // 2

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;31mFASTFETCH LOGO LASER CANNON\x1b[0m  \x1b[2m|  Laser: \x1b[1;33m{'FIRING' if firing else 'STANDBY'}\x1b[0m  \x1b[2m|  Target Row: \x1b[1;36m#{aim_row + 1}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[31m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)))
        for r in range(max_h):
            row_buf = (" " * logo_pad_left) + render_logo_row(r) + gap_spaces
            if r < len(info_lines):
                chars = []
                row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
                for idx, ch in enumerate(info_lines[r][:max(10, cols - info_col - 2)]):
                    h = heat_map.get((r, idx), 0.0)
                    if h >= 1.5:
                        chars.append("\x1b[2;31m░\x1b[0m" if ch != " " else " ")
                    elif h > 0.8:
                        chars.append(f"\x1b[1;37;41m{ch}\x1b[0m")
                    elif h > 0.2:
                        chars.append(f"\x1b[1;33m{ch}\x1b[0m")
                    else:
                        sc = row_c[idx][1] if idx < len(row_c) and row_c[idx][1] else "\x1b[1;37m"
                        chars.append(f"{sc}{ch}\x1b[0m")
                row_buf += "".join(chars)
            out.append(row_buf + "\x1b[K\r\n")

        origin_x = max(4, logo_pad_left + logo_w // 2 + 1)
        target_y = body_top + aim_row
        y_max = rows if clean_mode else (rows - 1)
        if firing and body_top <= target_y <= y_max and beam_end_x > origin_x:
            beam_len = beam_end_x - origin_x
            core_ch = "═" if int(t0 * 30) % 2 == 0 else "━"
            out.append(f"\x1b[{target_y};{origin_x}H\x1b[1;37;41m◉\x1b[0m\x1b[1;31m{core_ch * max(0, beam_len - 1)}\x1b[1;33m✸\x1b[0m")

        next_s = []
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[3] += 0.07; sp[5] -= 1
            if sp[5] > 0 and 2 <= int(sp[0]) < cols - 1 and body_top <= int(sp[1]) <= y_max:
                col_s = "\x1b[1;33m" if sp[5] > 5 else "\x1b[1;31m"
                out.append(f"\x1b[{int(sp[1])};{int(sp[0])}H{col_s}{sp[4]}\x1b[0m")
                next_s.append(sp)
        sparks = next_s

        footer = "\x1b[48;5;235m\x1b[1;31m [Hover/↑/↓]\x1b[0m\x1b[48;5;235m Aim  \x1b[1;33m[Click/Space]\x1b[0m\x1b[48;5;235m Fire  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Repair  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;37m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        time.sleep(0.025)

# ff gravity
def run_gravity_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    info_col = logo_pad_left + logo_w + max(2, logo_pad_right) + 1
    particles = []
    # Each particle: [x, y, vx, vy, ch, col, home_x, home_y, delay, settled]
    for r, line in enumerate(logo_grid):
        r_cells = logo_cells[r] if r < len(logo_cells) else []
        for c, ch in enumerate(line):
            if ch != " ":
                pcol = r_cells[c][1] if c < len(r_cells) and r_cells[c][1] else logo_c1_ansi
                hx = float(logo_pad_left + 1 + c)
                hy = float(body_top + r)
                particles.append([hx, hy, 0.0, 0.0, ch, pcol, hx, hy, (logo_h - r) * 0.025 + random.uniform(0.0, 0.15), False])
    for r, line in enumerate(info_lines):
        row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
        for c, ch in enumerate(line[:max(10, cols - info_col - 2)]):
            if ch != " ":
                col = row_c[c][1] if c < len(row_c) and row_c[c][1] else (key_c_ansi if c < line.find(":") + 1 else "\x1b[1;37m")
                particles.append([float(info_col + c), float(body_top + r), 0.0, 0.0, ch, col, float(info_col + c), float(body_top + r), (len(info_lines) - r) * 0.03 + random.uniform(0.02, 0.25), False])

    start_t = time.monotonic()
    rewinding = False
    grav_dir = float(fx_prefs.get("grav_dir", 1.0))  # 1.0 = down, -1.0 = ceiling, 0.0 = zero-G
    if grav_dir not in (-1.0, 0.0, 1.0):
        grav_dir = 1.0

    def blast(bx, by):
        nonlocal rewinding
        rewinding = False
        for p in particles:
            dx = p[0] - bx
            dy = (p[1] - by) * 1.8
            dist = max(1.1, math.hypot(dx, dy))
            force = min(4.8, 24.0 / dist)
            p[2] += (dx / dist) * force + random.uniform(-0.8, 0.8)
            p[3] += (dy / dist) * force - random.uniform(0.9, 2.4) * grav_dir
            p[8] = 0.0
            p[9] = False

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        floor_y = rows if clean_mode else (rows - 2)
        ceil_y = body_top
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k == " ":
                    blast(cols / 2.0, float(floor_y - 2))
                elif k in ("g", "G"):
                    grav_dir = -1.0 if grav_dir == 1.0 else (0.0 if grav_dir == -1.0 else 1.0)
                    fx_prefs["grav_dir"] = grav_dir; save_fx_prefs()
                    rewinding = False
                    for p in particles:
                        p[9] = False
                        p[3] += grav_dir * 0.4 + random.uniform(-0.4, 0.4)
                elif k in ("r", "R"):
                    rewinding = not rewinding
                    if not rewinding:
                        start_t = time.monotonic()
                        for p in particles:
                            p[9] = False
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and (btn & 3) == 0:
                    blast(float(mc), float(mr))

        elapsed = t0 - start_t
        grid = {}
        occupied = set()

        if rewinding:
            for p in particles:
                dx = p[6] - p[0]
                dy = p[7] - p[1]
                if abs(dx) < 0.45 and abs(dy) < 0.45:
                    p[0], p[1] = p[6], p[7]
                    p[2], p[3] = 0.0, 0.0
                else:
                    p[0] += dx * 0.26
                    p[1] += dy * 0.26
                    p[2] *= 0.4; p[3] *= 0.4
                gx, gy = int(round(p[0])), int(round(p[1]))
                if 1 <= gx < cols and ceil_y <= gy <= floor_y:
                    grid[(gx, gy)] = (p[5], p[4])
        else:
            # First reserve positions of particles still waiting on their crumble delay
            for p in particles:
                if elapsed < p[8]:
                    gx, gy = int(round(p[0])), int(round(p[1]))
                    occupied.add((gx, gy))
                    grid[(gx, gy)] = (p[5], p[4])

            # Process active particles from bottom-to-top (or top-to-bottom if inverted gravity)
            # so falling characters collide with and stack on top of characters below them!
            active_ps = [p for p in particles if elapsed >= p[8]]
            active_ps.sort(key=lambda item: -item[1] if grav_dir >= 0 else item[1])

            for p in active_ps:
                p[3] += 0.14 * grav_dir
                if grav_dir == 0.0:
                    p[2] *= 0.98; p[3] *= 0.98
                nx = p[0] + p[2]
                ny = p[1] + p[3]
                if nx < 1.0:
                    nx = 1.0; p[2] = -p[2] * 0.65
                elif nx >= cols - 2:
                    nx = float(cols - 2); p[2] = -p[2] * 0.65
                if ny < ceil_y:
                    ny = float(ceil_y); p[3] = -p[3] * 0.45; p[2] *= 0.8
                elif ny > floor_y:
                    ny = float(floor_y); p[3] = -p[3] * 0.45; p[2] *= 0.8

                gx = max(1, min(cols - 2, int(round(nx))))
                gy = max(ceil_y, min(floor_y, int(round(ny))))

                # Particle-to-particle collision & sand-pile stacking
                if (gx, gy) in occupied:
                    step_y = 1 if grav_dir >= 0 else -1
                    prev_gx = max(1, min(cols - 2, int(round(p[0]))))
                    prev_gy = max(ceil_y, min(floor_y, int(round(p[1]))))
                    # Try diagonal slide (left or right) like real falling debris
                    dirs = [-1, 1] if ((gx + gy) % 2 == 0) else [1, -1]
                    placed = False
                    for d_x in dirs:
                        cand_x = max(1, min(cols - 2, prev_gx + d_x))
                        cand_y = max(ceil_y, min(floor_y, prev_gy + step_y))
                        if (cand_x, cand_y) not in occupied:
                            gx, gy = cand_x, cand_y
                            nx, ny = float(gx), float(gy)
                            p[2] = d_x * 0.25
                            p[3] *= 0.3
                            placed = True
                            break
                    if not placed:
                        # Rest directly on top of the blocking text character
                        if (prev_gx, prev_gy) not in occupied:
                            gx, gy = prev_gx, prev_gy
                        else:
                            # Search nearest unoccupied cell above/around
                            for lift in range(1, rows):
                                test_y = gy - step_y * lift
                                if ceil_y <= test_y <= floor_y and (gx, test_y) not in occupied:
                                    gy = test_y
                                    break
                                found_side = False
                                for dx_s in (-1, 1, -2, 2):
                                    tx = max(1, min(cols - 2, gx + dx_s))
                                    ty = max(ceil_y, min(floor_y, gy - step_y * (lift - 1)))
                                    if (tx, ty) not in occupied:
                                        gx, gy = tx, ty
                                        found_side = True
                                        break
                                if found_side:
                                    break
                        nx, ny = float(gx), float(gy)
                        p[3] = -p[3] * 0.25 if abs(p[3]) > 0.5 else 0.0
                        p[2] *= 0.6

                p[0], p[1] = nx, ny
                occupied.add((gx, gy))
                grid[(gx, gy)] = (p[5], p[4])

        g_lbl = "MAGNET REWIND" if rewinding else ("FLOOR COLLISION" if grav_dir > 0 else ("CEILING GRAVITY" if grav_dir < 0 else "ZERO-G FLOAT"))
        out = ["\x1b[?2026h\x1b[2J\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;35mFASTFETCH 2D RIGID-BODY TEXT PHYSICS\x1b[0m  \x1b[2m|  Letters: \x1b[1;33m{len(particles)}\x1b[0m  \x1b[2m|  Mode: \x1b[1;32m{g_lbl}\x1b[0m\r\n")
            out.append("\x1b[35m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\r\n")
        for (gx, gy), (col, ch) in grid.items():
            out.append(f"\x1b[{gy};{gx}H{col}{ch}\x1b[0m")
        if not clean_mode:
            out.append(f"\x1b[{rows};1H\x1b[48;5;235m\x1b[1;33m [Click/Space]\x1b[0m\x1b[48;5;235m Blast  \x1b[1;36m[g]\x1b[0m\x1b[48;5;235m Gravity  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Rewind  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit\x1b[K\x1b[0m")
        out.append("\x1b[?2026l")
        write_tty("".join(out))
        time.sleep(0.024)

# ff vortex
def run_vortex_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    info_col = logo_pad_left + logo_w + max(2, logo_pad_right) + 1
    pts = []
    for r, line in enumerate(logo_grid):
        r_cells = logo_cells[r] if r < len(logo_cells) else []
        for c, ch in enumerate(line):
            if ch != " ":
                pcol = r_cells[c][1] if c < len(r_cells) and r_cells[c][1] else logo_c1_ansi
                hx = float(logo_pad_left + 1 + c)
                hy = float(body_top + r)
                pts.append([hx, hy, ch, pcol, hx, hy])
    for r, line in enumerate(info_lines):
        row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
        for c, ch in enumerate(line[:max(10, cols - info_col - 2)]):
            if ch != " ":
                pcol = row_c[c][1] if c < len(row_c) and row_c[c][1] else (key_c_ansi if c < line.find(":") + 1 else "\x1b[1;37m")
                pts.append([float(info_col + c), float(body_top + r), ch, pcol, float(info_col + c), float(body_top + r)])

    cx = cols * max(0.05, min(0.95, float(fx_prefs.get("vortex_cx_rel", 0.5))))
    cy = rows * max(0.15, min(0.9, float(fx_prefs.get("vortex_cy_rel", 0.5))))
    rewinding = False
    repel = bool(fx_prefs.get("vortex_repel", False))

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        y_max = rows if clean_mode else (rows - 2)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    fx_prefs["vortex_cx_rel"] = round(cx / max(1, cols), 3)
                    fx_prefs["vortex_cy_rel"] = round(cy / max(1, rows), 3)
                    save_fx_prefs()
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("r", "R"):
                    rewinding = not rewinding
                    if not rewinding:
                        cx, cy = cols / 2.0, rows / 2.0
                        fx_prefs["vortex_cx_rel"] = 0.5; fx_prefs["vortex_cy_rel"] = 0.5; save_fx_prefs()
                elif k == " ":
                    repel = not repel
                    fx_prefs["vortex_repel"] = repel; save_fx_prefs()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                cx, cy = float(mc), float(max(body_top + 1, min(y_max, mr)))
                if st == "M" and (btn & 3) == 0:
                    rewinding = False
                    fx_prefs["vortex_cx_rel"] = round(cx / max(1, cols), 3)
                    fx_prefs["vortex_cy_rel"] = round(cy / max(1, rows), 3)
                    save_fx_prefs()

        grid = {}
        for p in pts:
            if rewinding:
                p[0] += (p[4] - p[0]) * 0.22
                p[1] += (p[5] - p[1]) * 0.22
            else:
                dx = p[0] - cx
                dy = (p[1] - cy) * 2.0
                dist = max(1.5, math.hypot(dx, dy))
                ang = math.atan2(dy, dx) + (0.18 / math.sqrt(dist * 0.25))
                rad = dist + (0.45 if repel else -0.18)
                rad = max(2.2, min(float(cols * 0.55), rad))
                p[0] = cx + math.cos(ang) * rad
                p[1] = cy + (math.sin(ang) * rad) * 0.5
            gx, gy = int(round(p[0])), int(round(p[1]))
            if 1 <= gx < cols - 1 and body_top <= gy <= y_max:
                if rewinding and abs(p[0] - p[4]) < 4.0 and abs(p[1] - p[5]) < 2.0:
                    grid[(gx, gy)] = (p[3], p[2])
                else:
                    hue = (math.atan2(gy - cy, gx - cx) / (2 * math.pi) + t0 * 0.3) % 1.0
                    rc, gc, bc = hsv_to_rgb(hue, 0.85, 1.0)
                    grid[(gx, gy)] = (rgb_fg(rc, gc, bc), p[2])

        out = ["\x1b[?2026h\x1b[2J\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH BLACK HOLE SINGULARITY VORTEX\x1b[0m  \x1b[2m|  Core: ({int(cx)}, {int(cy)})  |  Mode: \x1b[1;33m{'REWIND' if rewinding else ('SUPERNOVA' if repel else 'ACCRETION DISK')}\x1b[0m\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\r\n")
        for (gx, gy), (col, ch) in grid.items():
            out.append(f"\x1b[{gy};{gx}H{col}{ch}\x1b[0m")
        if body_top <= int(cy) <= y_max and 2 <= int(cx) < cols - 2:
            out.append(f"\x1b[{int(cy)};{int(cx)}H\x1b[1;37;45m◎\x1b[0m")
        if not clean_mode:
            out.append(f"\x1b[{rows};1H\x1b[48;5;235m\x1b[1;36m [Click/Move]\x1b[0m\x1b[48;5;235m Core  \x1b[1;33m[Space]\x1b[0m\x1b[48;5;235m Supernova  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Restore  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit\x1b[K\x1b[0m")
        out.append("\x1b[?2026l")
        write_tty("".join(out))
        time.sleep(0.025)

# ff fireworks
def run_fireworks_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
    rockets = []
    sparks = []
    next_launch = time.monotonic()

    def spawn_burst(bx, by):
        hue = random.random()
        chars = ["*", "✦", "✧", "+", "·", "•"]
        for i in range(36):
            ang = (i / 36.0) * 2.0 * math.pi + random.uniform(-0.1, 0.1)
            spd = random.uniform(0.6, 2.2)
            sparks.append([float(bx), float(by), math.cos(ang) * spd, math.sin(ang) * spd * 0.55, random.choice(chars), (hue + random.uniform(-0.08, 0.08)) % 1.0, random.randint(16, 28)])

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k == " ":
                    spawn_burst(random.randint(8, cols - 8), random.randint(body_top + 2, max(body_top + 3, rows - 8)))
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M":
                    spawn_burst(mc, max(body_top + 1, min(rows - 2, mr)))

        if t0 >= next_launch:
            next_launch = t0 + random.uniform(0.35, 0.75)
            rockets.append([float(random.randint(4, max(6, logo_w))), float(body_top + logo_h // 2), random.uniform(0.5, 2.2), random.uniform(-0.9, -0.35), random.random(), random.randint(10, 22)])

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;33mFASTFETCH 24-BIT LOGO FIREWORKS\x1b[0m  \x1b[2m|  Active Sparks: \x1b[1;36m{len(sparks)}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[33m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)))
        for r in range(max_h):
            line_buf = (" " * logo_pad_left) + render_logo_row(r) + gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2, row_idx=r)
            out.append(line_buf + "\x1b[K\r\n")

        y_max = rows if clean_mode else (rows - 1)
        next_r = []
        for rk in rockets:
            rk[0] += rk[2]; rk[1] += rk[3]; rk[3] += 0.035; rk[5] -= 1
            if rk[5] <= 0 or rk[1] <= body_top + 1:
                spawn_burst(rk[0], max(float(body_top + 1), rk[1]))
            else:
                rx_i, ry_i = int(rk[0]), int(rk[1])
                if 2 <= rx_i < cols - 1 and body_top <= ry_i <= y_max:
                    out.append(f"\x1b[{ry_i};{rx_i}H\x1b[1;33m▲\x1b[0m")
                next_r.append(rk)
        rockets = next_r

        next_sp = []
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[3] += 0.04; sp[2] *= 0.96; sp[6] -= 1
            sx_i, sy_i = int(sp[0]), int(sp[1])
            if sp[6] > 0 and 2 <= sx_i < cols - 1 and body_top <= sy_i <= y_max:
                rc, gc, bc = hsv_to_rgb(sp[5], 0.85, min(1.0, sp[6] / 14.0))
                out.append(f"\x1b[{sy_i};{sx_i}H{rgb_fg(rc, gc, bc)}\x1b[1m{sp[4]}\x1b[0m")
                next_sp.append(sp)
        sparks = next_sp

        footer = "\x1b[48;5;235m\x1b[1;33m [Click/Space]\x1b[0m\x1b[48;5;235m Launch Burst  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q/Esc]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        time.sleep(0.025)

# ff pulse
def read_pulse_metrics(prev_stat):
    cpu_pct = 0.0
    cur_stat = prev_stat
    try:
        with open("/proc/stat", "r", encoding="utf-8", errors="ignore") as f:
            parts = f.readline().split()
            if parts and parts[0] == "cpu":
                vals = [int(x) for x in parts[1:8]]
                tot = sum(vals)
                idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
                if prev_stat is not None:
                    dt = max(1, tot - prev_stat[0])
                    di = max(0, idle - prev_stat[1])
                    cpu_pct = max(0.0, min(100.0, (1.0 - di / float(dt)) * 100.0))
                cur_stat = (tot, idle)
    except Exception:
        pass
    mem_pct, mem_used, mem_tot = 0.0, 0.0, 0.0
    try:
        info = {}
        with open("/proc/meminfo", "r", encoding="utf-8", errors="ignore") as f:
            for line in f:
                if ":" in line:
                    k, v = line.split(":", 1)
                    num = v.strip().split()[0]
                    if num.isdigit():
                        info[k] = int(num)
        mtot = info.get("MemTotal", 0)
        mavail = info.get("MemAvailable", info.get("MemFree", 0) + info.get("Buffers", 0) + info.get("Cached", 0))
        if mtot > 0:
            mused = max(0, mtot - mavail)
            mem_pct = (mused / float(mtot)) * 100.0
            mem_used = mused / 1048576.0
            mem_tot = mtot / 1048576.0
    except Exception:
        pass
    load_s = "0.00 0.00 0.00"
    try:
        l1, l5, l15 = os.getloadavg()
        load_s = f"{l1:.2f} {l5:.2f} {l15:.2f}"
    except Exception:
        pass
    return cpu_pct, mem_pct, mem_used, mem_tot, load_s, cur_stat

def run_pulse_fx():
    clear_mode_screen()
    style_names = ["Spectrum Bars", "Neon Pulse Logo", "Compact Meters"]
    style_mode = int(fx_prefs.get("pulse_style", 0)) % len(style_names)
    prev_stat = None
    cpu_pct, mem_pct, mem_used, mem_tot, load_s, prev_stat = read_pulse_metrics(prev_stat)
    cpu_hist = [cpu_pct] * 20
    last_sample = 0.0
    sparks = "▁▂▃▄▅▆▇█"

    def make_bar(pct, width):
        w = max(8, width)
        fill = int(round((max(0.0, min(100.0, pct)) / 100.0) * w))
        parts = []
        for idx in range(w):
            ratio = idx / float(max(1, w - 1))
            if idx < fill:
                hue = max(0.0, min(0.36, 0.36 * (1.0 - ratio)))
                rc, gc, bc = hsv_to_rgb(hue, 0.9, 1.0)
                parts.append(f"{rgb_fg(rc, gc, bc)}█")
            else:
                parts.append("\x1b[38;2;55;60;72m░")
        return "".join(parts) + "\x1b[0m"

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("a", "A", "m", "M", " "):
                    style_mode = (style_mode + 1) % len(style_names)
                    fx_prefs["pulse_style"] = style_mode; save_fx_prefs()
                elif k in ("r", "R"):
                    cpu_hist = [0.0] * 20
                    last_sample = 0.0

        if t0 - last_sample >= 0.25:
            last_sample = t0
            cpu_pct, mem_pct, mem_used, mem_tot, load_s, prev_stat = read_pulse_metrics(prev_stat)
            cpu_hist = (cpu_hist + [cpu_pct])[-24:]

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;32mFASTFETCH LIVE PULSE MONITOR\x1b[0m  \x1b[2m|  Style: \x1b[1;36m{style_names[style_mode]}\x1b[0m  \x1b[2m|  CPU: \x1b[1;33m{cpu_pct:4.1f}%\x1b[0m  \x1b[2m|  RAM: \x1b[1;35m{mem_pct:4.1f}%\x1b[0m\x1b[K\r\n")
            out.append("\x1b[32m" + ("─" * min(cols - 1, 94)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        extra_rows = 2 if style_mode == 2 else 3
        body_h = min(max(1, max_avail - extra_rows), max(logo_h, len(info_lines)))
        pulse_hue = (max(0.0, 0.55 - (cpu_pct / 100.0) * 0.45) + math.sin(t0 * 3.0) * 0.04) % 1.0
        pr, pg, pb = hsv_to_rgb(pulse_hue, 0.85, 0.95)
        pulse_sgr = f"\x1b[1m{rgb_fg(pr, pg, pb)}" if style_mode == 1 else None

        for r in range(body_h):
            line_buf = (" " * logo_pad_left) + render_logo_row(r, tint_sgr=pulse_sgr) + gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2, row_idx=r)
            out.append(line_buf + "\x1b[K\r\n")

        sp_str = "".join(sparks[min(7, max(0, int((v / 100.0) * 7.9)))] for v in cpu_hist[-20:])
        bar_w = min(28, max(10, cols - 48))
        if style_mode == 2:
            out.append(f"  \x1b[1;36mCPU\x1b[0m {cpu_pct:4.1f}% {make_bar(cpu_pct, min(16, bar_w))}  \x1b[1;35mRAM\x1b[0m {mem_used:.1f}/{mem_tot:.1f}G ({mem_pct:4.1f}%)  \x1b[1;33mLoad\x1b[0m {load_s}\x1b[K\r\n")
            out.append(f"  \x1b[2mHistory:\x1b[0m \x1b[1;32m{sp_str}\x1b[0m\x1b[K\r\n")
        else:
            out.append("  \x1b[2m" + ("─" * min(cols - 6, 66)) + "\x1b[0m\x1b[K\r\n")
            out.append(f"  \x1b[1;36mCPU \x1b[0m {make_bar(cpu_pct, bar_w)} \x1b[1;33m{cpu_pct:5.1f}%\x1b[0m  \x1b[1;32m{sp_str}\x1b[0m\x1b[K\r\n")
            out.append(f"  \x1b[1;35mRAM \x1b[0m {make_bar(mem_pct, bar_w)} \x1b[1;37m{mem_used:4.1f}/{mem_tot:.1f}G\x1b[0m  \x1b[2mLoad:\x1b[0m \x1b[1;36m{load_s}\x1b[0m\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;32m [a/Space]\x1b[0m\x1b[48;5;235m Style  \x1b[1;33m[r]\x1b[0m\x1b[48;5;235m Reset  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q/Esc]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, body_h + extra_rows, rows, footer)
        time.sleep(0.05)

# ff matrix, rainbow, glitch, wave and fire
def run_shader_fx(kind):
    clear_mode_screen()
    cols, rows = get_term_size()
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
    shader_modes = ["matrix", "rainbow", "glitch", "fire", "wave"]
    if kind not in shader_modes:
        kind = "matrix"
    palette_idx = int(fx_prefs.get("shader_palette", 0)) % 4
    drops = [random.randint(-20, rows) for _ in range(250)]
    decode_start = time.monotonic()
    glyphs = "0123456789ABCDEF@#$%&*+<>?/|~"

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("m", "M", " "):
                    kind = shader_modes[(shader_modes.index(kind) + 1) % len(shader_modes)]
                    decode_start = time.monotonic()
                    if persist_fx_route or clean_mode:
                        save_active_fx(kind)
                elif k in ("c", "C"):
                    palette_idx = (palette_idx + 1) % 4
                    fx_prefs["shader_palette"] = palette_idx; save_fx_prefs()
                elif k in ("r", "R"):
                    decode_start = time.monotonic()

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            title_map = {
                "matrix": "MATRIX DIGITAL RAIN DECODER",
                "glitch": "CYBERPUNK CRT CHROMATIC GLITCH",
                "wave": "60FPS SINE-WAVE RIPPLE SHADER",
                "rainbow": "24-BIT HSV PRISM RAINBOW SHADER",
                "fire": "THERMAL PLASMA FIRE SHADER",
            }
            out.append(f" \x1b[1;36mFASTFETCH {title_map.get(kind, kind.upper())}\x1b[0m  \x1b[2m|  [m/Space] Switch Shader  [c] Palette  [r] Replay  [q] Quit\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)) + (0 if clean_mode else 2))
        if kind == "matrix":
            for c_i in range(min(len(drops), cols)):
                if c_i % 2 == 0:
                    drops[c_i] = (drops[c_i] + 1) % (max_h + 12)
        elapsed = t0 - decode_start

        for r in range(max_h):
            l_part = logo_grid[r] if r < logo_h else (" " * logo_w)
            i_part = info_lines[r] if r < len(info_lines) else ""
            raw_line = ((" " * logo_pad_left) + l_part + gap_spaces + i_part)[:cols - 2]
            l_cells_r = logo_cells[r] if r < len(logo_cells) else []
            i_cells_r = info_ansi_cells[r] if r < len(info_ansi_cells) else []

            shift_x = 0
            if kind == "wave":
                shift_x = int(round(math.sin(t0 * 5.0 + r * 0.45) * 3.0))
                if shift_x > 0:
                    raw_line = (" " * shift_x) + raw_line
                elif shift_x < 0:
                    raw_line = raw_line[min(len(raw_line), -shift_x):]
            elif kind == "glitch" and random.random() < 0.18:
                slice_shift = random.choice([-4, -2, 2, 4])
                shift_x = slice_shift
                if slice_shift > 0:
                    raw_line = (" " * slice_shift) + raw_line
                else:
                    raw_line = raw_line[min(len(raw_line), -slice_shift):]

            rendered = []
            for c, ch in enumerate(raw_line):
                if kind == "matrix":
                    d_y = drops[c % len(drops)]
                    if ch != " ":
                        if elapsed * 18.0 > c + r * 1.6:
                            cols_p = ("\x1b[1;32m", "\x1b[1;36m", "\x1b[1;31m", "\x1b[1;33m")
                            rendered.append(f"{cols_p[palette_idx]}{ch}\x1b[0m")
                        else:
                            rendered.append(f"\x1b[1;37m{random.choice(glyphs)}\x1b[0m")
                    else:
                        if r == d_y:
                            rendered.append(f"\x1b[1;37m{random.choice(glyphs)}\x1b[0m")
                        elif 0 < d_y - r < 6:
                            rendered.append(f"\x1b[2;32m{random.choice(glyphs)}\x1b[0m")
                        else:
                            rendered.append(" ")
                elif kind in ("rainbow", "wave"):
                    if ch == " ":
                        rendered.append(" ")
                    else:
                        hue = (c * 0.015 + r * 0.045 - t0 * 0.45 + palette_idx * 0.25) % 1.0
                        rc, gc, bc = hsv_to_rgb(hue, 0.85, 1.0)
                        rendered.append(f"{rgb_fg(rc, gc, bc)}{ch}\x1b[0m")
                elif kind == "fire":
                    if ch == " ":
                        if r > max_h - 4 and random.random() < 0.25:
                            rendered.append("\x1b[2;31m.\x1b[0m")
                        else:
                            rendered.append(" ")
                    else:
                        heat = max(0.0, min(1.0, (r / max(1.0, max_h - 1.0)) + math.sin(c * 0.35 + t0 * 8.0) * 0.22))
                        rc = 255
                        gc = int(255 * min(1.0, heat * 1.35))
                        bc = int(180 * max(0.0, heat - 0.65) * 2.5)
                        rendered.append(f"{rgb_fg(rc, gc, bc)}\x1b[1m{ch}\x1b[0m")
                elif kind == "glitch":
                    if ch == " ":
                        rendered.append(" ")
                    elif random.random() < 0.04:
                        rendered.append(f"\x1b[1;35m{random.choice(glyphs)}\x1b[0m")
                    elif random.random() < 0.08:
                        col = "\x1b[1;31m" if (c % 2 == 0) else "\x1b[1;36m"
                        rendered.append(f"{col}{ch}\x1b[0m")
                    else:
                        orig_c = c - shift_x
                        info_off = (info_col - 1)
                        if logo_pad_left <= orig_c < logo_pad_left + logo_w and (orig_c - logo_pad_left) < len(l_cells_r):
                            col = l_cells_r[orig_c - logo_pad_left][1] or logo_c1_ansi
                        elif orig_c >= info_off and (orig_c - info_off) < len(i_cells_r):
                            col = i_cells_r[orig_c - info_off][1] or "\x1b[1;37m"
                        else:
                            col = logo_c1_ansi if orig_c < info_off else "\x1b[1;37m"
                        rendered.append(f"{col}{ch}\x1b[0m")
            out.append("".join(rendered) + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;32m [m/Space]\x1b[0m\x1b[48;5;235m Switch Shader  \x1b[1;36m[c]\x1b[0m\x1b[48;5;235m Palette  \x1b[1;33m[r]\x1b[0m\x1b[48;5;235m Replay  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        time.sleep(0.025)

# ff game snake
def run_snake_game():
    clear_mode_screen()
    cols, rows = get_term_size()
    bw = max(26, min(38, logo_w + 4))
    bh = max(14, min(20, logo_h + 2))
    info_col = bw + 6
    unbounded = False
    eaten_specs = set()
    snake = [(bw // 2, bh // 2), (bw // 2 - 1, bh // 2), (bw // 2 - 2, bh // 2), (bw // 2 - 3, bh // 2)]
    dx, dy = 1, 0
    score = 0
    high_score = 0
    paused = False
    game_over = False
    bonus_star = None  # (x, y, expire_t)
    sparks = []

    def spawn_apple():
        for _ in range(100):
            ax = random.randint(1, bw - 2)
            ay = random.randint(1, bh - 2)
            if (ax, ay) not in snake:
                return (ax, ay)
        return (2, 2)

    apple = spawn_apple()

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        info_col = bw + 6
        gap_spaces = " " * max(2, info_col - (2 + bw) - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("UP", "w", "W", "k") and dy == 0:
                    dx, dy = 0, -1
                elif k in ("DOWN", "s", "S", "j") and dy == 0:
                    dx, dy = 0, 1
                elif k in ("LEFT", "a", "A", "h") and dx == 0:
                    dx, dy = -1, 0
                elif k in ("RIGHT", "d", "D", "l") and dx == 0:
                    dx, dy = 1, 0
                elif k in ("u", "U"):
                    unbounded = not unbounded
                elif k in ("p", "P", " "):
                    if game_over:
                        snake = [(bw // 2, bh // 2), (bw // 2 - 1, bh // 2), (bw // 2 - 2, bh // 2), (bw // 2 - 3, bh // 2)]
                        dx, dy = 1, 0; score = 0; eaten_specs.clear(); game_over = False
                    else:
                        paused = not paused
                elif k in ("r", "R"):
                    snake = [(bw // 2, bh // 2), (bw // 2 - 1, bh // 2), (bw // 2 - 2, bh // 2), (bw // 2 - 3, bh // 2)]
                    dx, dy = 1, 0; score = 0; eaten_specs.clear(); game_over = False
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and (btn & 3) == 0:
                    hx, hy = snake[0]
                    tx, ty = mc - 3, mr - body_top
                    if abs(tx - hx) > abs(ty - hy):
                        if tx > hx and dx == 0: dx, dy = 1, 0
                        elif tx < hx and dx == 0: dx, dy = -1, 0
                    else:
                        if ty > hy and dy == 0: dx, dy = 0, 1
                        elif ty < hy and dy == 0: dx, dy = 0, -1

        max_x = (cols - 5) if unbounded else (bw - 2)
        max_y = max(bh - 2, min(rows - (2 if clean_mode else 5), len(info_lines) - 1)) if unbounded else (bh - 2)

        if bonus_star is None and random.random() < 0.015:
            bx_s, by_s = spawn_apple()
            if (bx_s, by_s) != apple:
                bonus_star = (bx_s, by_s, t0 + 6.0)
        elif bonus_star is not None and t0 > bonus_star[2]:
            bonus_star = None

        if not paused and not game_over:
            hx, hy = snake[0]
            nx, ny = hx + dx, hy + dy
            if unbounded:
                if nx < 1: nx = max_x
                elif nx > max_x: nx = 1
                if ny < 1: ny = max_y
                elif ny > max_y: ny = 1
            else:
                if nx < 1 or nx > bw - 2 or ny < 1 or ny > bh - 2:
                    game_over = True
            if not game_over and (nx, ny) in snake:
                game_over = True

            if not game_over:
                snake.insert(0, (nx, ny))
                grew = False
                if (nx, ny) == apple:
                    score += 10
                    high_score = max(high_score, score)
                    for _ in range(8):
                        sparks.append([float(3 + nx), float(body_top + ny), random.uniform(-1.2, 1.2), random.uniform(-0.7, 0.7), 8])
                    apple = spawn_apple()
                    grew = True
                elif bonus_star is not None and (nx, ny) == (bonus_star[0], bonus_star[1]):
                    score += 35
                    high_score = max(high_score, score)
                    bonus_star = None
                    grew = True
                info_c = (nx + 3) - info_col
                if unbounded and 0 <= ny < len(info_lines) and 0 <= info_c < len(info_lines[ny]):
                    if (ny, info_c) not in eaten_specs and info_lines[ny][info_c] != " ":
                        eaten_specs.add((ny, info_c))
                        score += 5
                        high_score = max(high_score, score)
                        if len(eaten_specs) % 3 == 0:
                            grew = True
                if not grew:
                    snake.pop()

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            ub_lbl = "\x1b[1;35mUNBOUNDED (EATING SPECS!)\x1b[0m" if unbounded else "\x1b[1;36mLOGO ARENA\x1b[0m"
            out.append(f" \x1b[1;32mFASTFETCH LOGO SNAKE\x1b[0m  |  Score: \x1b[1;33m{score}\x1b[0m (Best: {high_score})  |  Len: \x1b[1;36m{len(snake)}\x1b[0m  |  {ub_lbl}\x1b[K\r\n")
            out.append("\x1b[32m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r < bh:
                if r == 0:
                    line_buf = "  \x1b[1;36m╔" + ("═" * (bw - 2)) + ("╡\x1b[0m" if unbounded else "╗\x1b[0m")
                elif r == bh - 1:
                    line_buf = "  \x1b[1;36m╚" + ("═" * (bw - 2)) + ("╡\x1b[0m" if unbounded else "╝\x1b[0m")
                else:
                    r_wall = "\x1b[1;35m·\x1b[0m" if unbounded else "\x1b[1;36m║\x1b[0m"
                    wm = []
                    r_cells = logo_cells[r - 1] if (r - 1) < len(logo_cells) else []
                    for c_i in range(1, bw - 1):
                        if r - 1 < logo_h and c_i - 1 < len(logo_grid[r - 1]) and logo_grid[r - 1][c_i - 1] != " ":
                            wcol = r_cells[c_i - 1][1] if (c_i - 1) < len(r_cells) and r_cells[c_i - 1][1] else "\x1b[2;36m"
                            wm.append(f"\x1b[2m{wcol}{logo_grid[r - 1][c_i - 1]}\x1b[0m")
                        else:
                            wm.append("\x1b[2;30m·\x1b[0m" if (r + c_i) % 2 == 0 else " ")
                    line_buf = f"  \x1b[1;36m║\x1b[0m" + "".join(wm) + r_wall
            else:
                line_buf = " " * (2 + bw)
            line_buf += gap_spaces
            if r < len(info_lines):
                chars = []
                row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
                for idx, ch in enumerate(info_lines[r][:max(10, cols - info_col - 2)]):
                    if (r, idx) in eaten_specs:
                        chars.append("\x1b[2;32m·\x1b[0m")
                    else:
                        col = row_c[idx][1] if idx < len(row_c) and row_c[idx][1] else ("\x1b[1;36m" if idx <= info_lines[r].find(":") else "\x1b[1;37m")
                        chars.append(f"{col}{ch}\x1b[0m")
                line_buf += "".join(chars)
            out.append(line_buf + "\x1b[K\r\n")

        ap_col = "\x1b[1;31m" if int(t0 * 8) % 2 == 0 else "\x1b[38;2;255;90;90m"
        out.append(f"\x1b[{body_top + apple[1]};{2 + apple[0] + 1}H{ap_col}●\x1b[0m")
        if bonus_star is not None:
            out.append(f"\x1b[{body_top + bonus_star[1]};{2 + bonus_star[0] + 1}H\x1b[1;33m★\x1b[0m")

        s_len = max(1, len(snake))
        y_lim = rows if clean_mode else (rows - 1)
        for idx in range(len(snake) - 1, -1, -1):
            sx, sy = snake[idx]
            scr_x = 2 + sx + 1
            scr_y = body_top + sy
            if 2 <= scr_x < cols - 1 and body_top <= scr_y < y_lim:
                if idx == 0:
                    head_ch = "▶" if dx > 0 else ("◀" if dx < 0 else ("▲" if dy < 0 else "▼"))
                    out.append(f"\x1b[{scr_y};{scr_x}H\x1b[1;33m{head_ch}\x1b[0m")
                else:
                    ratio = 1.0 - (idx / float(s_len))
                    rc, gc, bc = int(30 * ratio), int(140 + 115 * ratio), int(110 + 120 * (1.0 - ratio))
                    ch = "█" if idx < s_len * 0.6 else "▓"
                    out.append(f"\x1b[{scr_y};{scr_x}H{rgb_fg(rc, gc, bc)}{ch}\x1b[0m")

        next_sp = []
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[4] -= 1
            if sp[4] > 0 and 2 <= int(sp[0]) < cols - 1 and body_top <= int(sp[1]) < y_lim:
                out.append(f"\x1b[{int(sp[1])};{int(sp[0])}H\x1b[1;33m*\x1b[0m")
                next_sp.append(sp)
        sparks = next_sp

        if game_over:
            out.append(f"\x1b[{body_top + bh // 2};{4 + max(1, bw // 2 - 11)}H\x1b[41;1;37m GAME OVER! [Space/r] \x1b[0m")

        footer = "\x1b[48;5;235m\x1b[1;32m [Arrows/WASD/Click]\x1b[0m\x1b[48;5;235m Steer  \x1b[1;35m[u]\x1b[0m\x1b[48;5;235m Unbounded Mode (Eat Output!)  \x1b[1;33m[Space]\x1b[0m\x1b[48;5;235m Pause/Restart  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.062 if dx != 0 else 0.08)

# ff game breakout
def run_breakout_game():
    clear_mode_screen()
    cols, rows = get_term_size()
    bw = max(30, min(42, logo_w + 6))
    bh = max(18, min(22, logo_h + 6))
    info_col = bw + 6
    unbounded = False

    def build_bricks():
        bmap = {}
        for r, line in enumerate(logo_grid):
            if r + 2 >= bh - 5:
                break
            for c, ch in enumerate(line):
                if ch != " " and 1 <= c + 2 < bw - 1:
                    bmap[(c + 2, r + 2)] = ch
        return bmap

    bricks = build_bricks()
    base_paddle_w = 8
    paddle_w = base_paddle_w
    paddle_x = float(bw // 2 - paddle_w // 2)
    balls = [[float(bw // 2), float(bh - 4), 0.65, -0.55]]
    ball_trail = []
    powerups = []  # [x, y, kind] where kind in ('W', 'M')
    sparks = []
    score = 0
    lives = 3

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        info_col = bw + 6
        gap_spaces = " " * max(2, info_col - (2 + bw) - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("LEFT", "a", "A", "h"):
                    paddle_x = max(1.0, paddle_x - 3.2)
                elif k in ("RIGHT", "d", "D", "l"):
                    paddle_x = min(float(bw - 1 - paddle_w), paddle_x + 3.2)
                elif k in ("u", "U"):
                    unbounded = not unbounded
                    if unbounded:
                        for r, line in enumerate(info_lines):
                            if 1 <= r < bh - 3:
                                for c, ch in enumerate(line[:max(8, cols - info_col - 4)]):
                                    if ch != " ":
                                        bricks[(info_col - 2 + c, r)] = ch
                elif k in ("r", "R"):
                    bricks = build_bricks(); paddle_w = base_paddle_w
                    score = 0; lives = 3
                    balls = [[float(bw // 2), float(bh - 4), 0.65, -0.55]]
                    powerups.clear()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                paddle_x = max(1.0, min(float(bw - 1 - paddle_w), float(mc - 3 - paddle_w // 2)))

        max_arena_x = (cols - 5) if unbounded else (bw - 2)
        next_balls = []
        for b in balls:
            ball_trail.append([b[0], b[1], 4])
            b[0] += b[2]
            b[1] += b[3]
            if b[0] <= 1:
                b[0] = 1.0; b[2] = abs(b[2])
            elif b[0] >= max_arena_x:
                b[0] = float(max_arena_x); b[2] = -abs(b[2])
            if b[1] <= 1:
                b[1] = 1.0; b[3] = abs(b[3])

            if int(round(b[1])) == bh - 2 and paddle_x - 0.9 <= b[0] <= paddle_x + paddle_w + 0.9 and b[3] > 0:
                b[3] = -abs(b[3])
                offset = (b[0] - (paddle_x + paddle_w / 2.0)) / (paddle_w / 2.0)
                b[2] = max(-1.15, min(1.15, offset * 0.98))

            cell = (int(round(b[0])), int(round(b[1])))
            if cell in bricks:
                del bricks[cell]
                b[3] = -b[3]
                score += 15
                for _ in range(5):
                    sparks.append([float(3 + cell[0]), float(body_top + cell[1]), random.uniform(-1.1, 1.1), random.uniform(-0.6, 0.6), 7])
                if random.random() < 0.14 and cell[0] < bw - 2:
                    powerups.append([float(cell[0]), float(cell[1]), random.choice(["W", "M"])])
                if not bricks:
                    bricks = build_bricks()

            if b[1] < bh - 1:
                next_balls.append(b)

        balls = next_balls
        if not balls:
            lives -= 1
            paddle_w = base_paddle_w
            if lives <= 0:
                bricks = build_bricks(); score = 0; lives = 3
            balls = [[paddle_x + paddle_w / 2.0, float(bh - 3), 0.65, -0.55]]

        next_pu = []
        for pu in powerups:
            pu[1] += 0.25
            if int(round(pu[1])) == bh - 2 and paddle_x - 1.0 <= pu[0] <= paddle_x + paddle_w + 1.0:
                score += 50
                if pu[2] == "W":
                    paddle_w = min(14, paddle_w + 3)
                elif pu[2] == "M" and len(balls) < 4:
                    bx0, by0 = balls[0][0], balls[0][1]
                    balls.append([bx0, by0, -0.65, -0.55])
            elif pu[1] < bh - 1:
                next_pu.append(pu)
        powerups = next_pu

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH LOGO BRICK-BREAKER\x1b[0m  |  Score: \x1b[1;33m{score}\x1b[0m  |  Bricks: \x1b[1;32m{len(bricks)}\x1b[0m  |  Lives: \x1b[1;31m{'♥ ' * lives}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r < bh:
                if r == 0:
                    line_buf = "  \x1b[1;36m╔" + ("═" * (bw - 2)) + ("╡\x1b[0m" if unbounded else "╗\x1b[0m")
                elif r == bh - 1:
                    line_buf = "  \x1b[1;36m╚" + ("═" * (bw - 2)) + "╝\x1b[0m"
                else:
                    r_wall = " " if unbounded else "\x1b[1;36m║\x1b[0m"
                    line_buf = f"  \x1b[1;36m║\x1b[0m" + (" " * (bw - 2)) + r_wall
            else:
                line_buf = " " * (2 + bw)
            line_buf += gap_spaces
            if r < len(info_lines) and not unbounded:
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        y_lim = rows if clean_mode else (rows - 1)
        for (cx, cy), ch in bricks.items():
            scr_x = 2 + cx + 1
            scr_y = body_top + cy
            if 2 <= scr_x < cols - 1 and body_top <= scr_y < y_lim:
                hue = (cy * 0.08 + cx * 0.015) % 1.0
                rc, gc, bc = hsv_to_rgb(hue, 0.82, 1.0)
                out.append(f"\x1b[{scr_y};{scr_x}H{rgb_fg(rc, gc, bc)}\x1b[1m{ch}\x1b[0m")

        for pu in powerups:
            px_u, py_u = 3 + int(round(pu[0])), body_top + int(round(pu[1]))
            if body_top <= py_u < y_lim:
                col_u = "\x1b[1;32m" if pu[2] == "W" else "\x1b[1;35m"
                out.append(f"\x1b[{py_u};{px_u}H{col_u}[{pu[2]}]\x1b[0m")

        next_tr = []
        for tr in ball_trail:
            tr[2] -= 1
            if tr[2] > 0:
                tx_i, ty_i = 3 + int(round(tr[0])), body_top + int(round(tr[1]))
                if 3 <= tx_i < cols - 1 and body_top <= ty_i < y_lim:
                    out.append(f"\x1b[{ty_i};{tx_i}H\x1b[2;36m·\x1b[0m")
                next_tr.append(tr)
        ball_trail = next_tr

        px_i = 2 + int(round(paddle_x)) + 1
        pad_str = "◖" + ("═" * max(1, paddle_w - 2)) + "◗"
        out.append(f"\x1b[{body_top + bh - 2};{px_i}H\x1b[1;33m{pad_str}\x1b[0m")
        for b in balls:
            ball_x = max(3, min(cols - 2, 2 + int(round(b[0])) + 1))
            ball_y = max(body_top, min(y_lim - 1, body_top + int(round(b[1]))))
            out.append(f"\x1b[{ball_y};{ball_x}H\x1b[1;37m●\x1b[0m")

        next_sp = []
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[4] -= 1
            if sp[4] > 0 and 2 <= int(sp[0]) < cols - 1 and body_top <= int(sp[1]) < y_lim:
                out.append(f"\x1b[{int(sp[1])};{int(sp[0])}H\x1b[1;33m*\x1b[0m")
                next_sp.append(sp)
        sparks = next_sp

        footer = "\x1b[48;5;235m\x1b[1;33m [Mouse / ←/→ / A/D]\x1b[0m\x1b[48;5;235m Move Paddle  \x1b[1;35m[u]\x1b[0m\x1b[48;5;235m Smash Output Too!  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Reset  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.025)

# ff game tetris
def run_tetris_game():
    clear_mode_screen()
    W, H = 10, 18
    board = [[0] * W for _ in range(H)]
    shapes = [
        ([[1, 1, 1, 1]], "\x1b[38;2;0;240;255m\x1b[1m"),      # I Cyan
        ([[1, 1], [1, 1]], "\x1b[38;2;255;220;0m\x1b[1m"),    # O Gold
        ([[0, 1, 0], [1, 1, 1]], "\x1b[38;2;200;80;255m\x1b[1m"), # T Purple
        ([[1, 0, 0], [1, 1, 1]], "\x1b[38;2;60;130;255m\x1b[1m"), # J Blue
        ([[0, 0, 1], [1, 1, 1]], "\x1b[38;2;255;140;30m\x1b[1m"), # L Orange
        ([[0, 1, 1], [1, 1, 0]], "\x1b[38;2;50;235;100m\x1b[1m"), # S Green
        ([[1, 1, 0], [0, 1, 1]], "\x1b[38;2;255;65;85m\x1b[1m"),  # Z Red
    ]
    score = 0
    lines_cleared = 0
    combo = 0
    cur_idx = random.randrange(len(shapes))
    next_idx = random.randrange(len(shapes))
    hold_idx = -1
    can_hold = True
    piece = [row[:] for row in shapes[cur_idx][0]]
    p_col = shapes[cur_idx][1]
    px, py = W // 2 - len(piece[0]) // 2, 0
    last_fall = time.monotonic()
    game_over = False

    def collides(mat, cx, cy):
        for r, row in enumerate(mat):
            for c, val in enumerate(row):
                if val:
                    nx, ny = cx + c, cy + r
                    if nx < 0 or nx >= W or ny >= H:
                        return True
                    if ny >= 0 and board[ny][nx]:
                        return True
        return False

    def rotate(mat):
        return [list(x) for x in zip(*mat[::-1])]

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        panel_w = 12  # Side panel for NEXT, HOLD, LEVEL
        box_total_w = 2 + (W * 2 + 2) + panel_w
        info_col = box_total_w + 3
        gap_spaces = "   "

        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                if game_over:
                    if k in ("r", "R", " ", "ENTER"):
                        board = [[0] * W for _ in range(H)]
                        score = 0; lines_cleared = 0; combo = 0; game_over = False
                    continue
                if k in ("LEFT", "a", "A", "h") and not collides(piece, px - 1, py):
                    px -= 1
                elif k in ("RIGHT", "d", "D", "l") and not collides(piece, px + 1, py):
                    px += 1
                elif k in ("DOWN", "s", "S", "j") and not collides(piece, px, py + 1):
                    py += 1; score += 1
                elif k in ("UP", "w", "W", "k"):
                    rot = rotate(piece)
                    if not collides(rot, px, py):
                        piece = rot
                    elif not collides(rot, px - 1, py):
                        px -= 1; piece = rot
                    elif not collides(rot, px + 1, py):
                        px += 1; piece = rot
                elif k in ("c", "C") and can_hold:
                    can_hold = False
                    if hold_idx == -1:
                        hold_idx = cur_idx
                        cur_idx = next_idx
                        next_idx = random.randrange(len(shapes))
                    else:
                        hold_idx, cur_idx = cur_idx, hold_idx
                    piece = [row[:] for row in shapes[cur_idx][0]]
                    p_col = shapes[cur_idx][1]
                    px, py = W // 2 - len(piece[0]) // 2, 0
                elif k == " ":
                    while not collides(piece, px, py + 1):
                        py += 1; score += 2
                    last_fall = 0.0

        level = 1 + (lines_cleared // 5)
        fall_delay = max(0.10, 0.50 - (level - 1) * 0.045)
        if not game_over and t0 - last_fall >= fall_delay:
            last_fall = t0
            if not collides(piece, px, py + 1):
                py += 1
            else:
                for r, row in enumerate(piece):
                    for c, val in enumerate(row):
                        if val and 0 <= py + r < H and 0 <= px + c < W:
                            board[py + r][px + c] = p_col
                new_b = [row for row in board if not all(row)]
                cleared = H - len(new_b)
                if cleared > 0:
                    combo += 1
                    lines_cleared += cleared
                    score += (cleared * cleared * 100 * level) + (combo * 25)
                    board = [[0] * W for _ in range(cleared)] + new_b
                else:
                    combo = 0
                cur_idx = next_idx
                next_idx = random.randrange(len(shapes))
                piece = [row[:] for row in shapes[cur_idx][0]]
                p_col = shapes[cur_idx][1]
                px, py = W // 2 - len(piece[0]) // 2, 0
                can_hold = True
                if collides(piece, px, py):
                    game_over = True

        gy = py
        while not collides(piece, px, gy + 1):
            gy += 1

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;35mFASTFETCH LOGO TETRIS\x1b[0m  |  Score: \x1b[1;33m{score}\x1b[0m  |  Lines: \x1b[1;32m{lines_cleared}\x1b[0m  |  Level: \x1b[1;36m{level}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[35m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        next_mat, next_col = shapes[next_idx]
        hold_mat, hold_col = (shapes[hold_idx] if hold_idx >= 0 else ([], ""))

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(H + 2, len(info_lines)))
        for r in range(total_h):
            if r == 0:
                line_buf = "  \x1b[1;36m╔" + ("══" * W) + "╗\x1b[0m" + (" " * panel_w)
            elif r == H + 1:
                line_buf = "  \x1b[1;36m╚" + ("══" * W) + "╝\x1b[0m" + (" " * panel_w)
            elif 1 <= r <= H:
                br = r - 1
                cells = []
                for bc in range(W):
                    cell_col = board[br][bc]
                    pr, pc = br - py, bc - px
                    gr, gc = br - gy, bc - px
                    if 0 <= pr < len(piece) and 0 <= pc < len(piece[0]) and piece[pr][pc]:
                        cells.append(f"{p_col}▛▀\x1b[0m")
                    elif 0 <= gr < len(piece) and 0 <= gc < len(piece[0]) and piece[gr][gc]:
                        cells.append("\x1b[2;36m░░\x1b[0m")
                    elif cell_col:
                        cells.append(f"{cell_col}▛▀\x1b[0m")
                    else:
                        cells.append("\x1b[2;30m ·\x1b[0m" if (br + bc) % 2 == 0 else "  ")
                # Build 12-char side HUD for NEXT / HOLD / COMBO
                side_str = " " * panel_w
                if br == 0:
                    side_str = " \x1b[1;33mNEXT:\x1b[0m      "
                elif br in (1, 2):
                    nr = br - 1
                    if nr < len(next_mat):
                        p_vis = "".join((f"{next_col}▛▀\x1b[0m" if v else "  ") for v in next_mat[nr])
                        pad_w = max(0, panel_w - 2 - len(next_mat[nr]) * 2)
                        side_str = "  " + p_vis + (" " * pad_w)
                elif br == 4:
                    side_str = " \x1b[1;36mHOLD [c]:\x1b[0m  "
                elif br in (5, 6):
                    hr = br - 5
                    if hold_idx >= 0 and hr < len(hold_mat):
                        p_vis = "".join((f"{hold_col}▛▀\x1b[0m" if v else "  ") for v in hold_mat[hr])
                        pad_w = max(0, panel_w - 2 - len(hold_mat[hr]) * 2)
                        side_str = "  " + p_vis + (" " * pad_w)
                elif br == 9:
                    s_txt = f" LVL: {level}"
                    side_str = f"\x1b[1;32m{s_txt.ljust(panel_w)}\x1b[0m"
                elif br == 11 and combo > 1:
                    c_txt = f" {combo}x COMBO!"
                    side_str = f"\x1b[1;35m{c_txt.ljust(panel_w)}\x1b[0m"
                line_buf = "  \x1b[1;36m║\x1b[0m" + "".join(cells) + "\x1b[1;36m║\x1b[0m" + side_str
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        if game_over:
            out.append(f"\x1b[{body_top + H // 2};5H\x1b[41;1;37m GAME OVER [Space] \x1b[0m")
        footer = "\x1b[48;5;235m\x1b[1;36m [←/→/A/D]\x1b[0m\x1b[48;5;235m Move  \x1b[1;33m[↑/W]\x1b[0m\x1b[48;5;235m Rotate  \x1b[1;32m[↓/S]\x1b[0m\x1b[48;5;235m Drop  \x1b[1;35m[Space]\x1b[0m\x1b[48;5;235m Hard Drop  \x1b[1;37m[c]\x1b[0m\x1b[48;5;235m Hold  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.025)

# ff game doom
def run_doom_game():
    clear_mode_screen()
    world_map = [
        "11111111111111",
        "10000010000001",
        "10110010220201",
        "10100000000201",
        "10000330000001",
        "10200330011001",
        "10200000010001",
        "10001100000301",
        "10000000200001",
        "11111111111111",
    ]
    map_h = len(world_map)
    map_w = len(world_map[0])
    # Guaranteed open spawn cell (1.5, 1.5) is '0'
    px, py = 1.5, 1.5
    pa = 0.25
    vw = 38
    vh = 18
    pix_h = vh * 2  # 36 vertical subpixels via half-block '▀'
    fov = 1.05
    show_map = True
    health = 100
    ammo = 32
    kills = 0
    muzzle_timer = 0
    walk_phase = 0.0
    damage_flash = 0

    def spawn_demons():
        return [
            {"x": 4.5, "y": 1.5, "hp": 3, "alive": True, "vx": 0.03, "vy": 0.02, "hurt": 0},
            {"x": 8.5, "y": 3.5, "hp": 3, "alive": True, "vx": -0.02, "vy": 0.03, "hurt": 0},
            {"x": 3.5, "y": 6.5, "hp": 3, "alive": True, "vx": 0.03, "vy": -0.02, "hurt": 0},
            {"x": 10.5, "y": 6.5, "hp": 4, "alive": True, "vx": -0.03, "vy": -0.02, "hurt": 0},
            {"x": 7.5, "y": 8.2, "hp": 4, "alive": True, "vx": 0.04, "vy": 0.0, "hurt": 0},
        ]

    demons = spawn_demons()

    def is_free(x, y, pad=0.22):
        for dx in (-pad, pad):
            for dy in (-pad, pad):
                tx, ty = int(x + dx), int(y + dy)
                if ty < 0 or ty >= map_h or tx < 0 or tx >= map_w:
                    return False
                if world_map[ty][tx] != "0":
                    return False
        return True

    def try_move(step_x, step_y):
        nonlocal px, py, walk_phase
        moved = False
        if is_free(px + step_x, py):
            px += step_x
            moved = True
        if is_free(px, py + step_y):
            py += step_y
            moved = True
        if moved:
            walk_phase += 0.45

    def fire_shotgun():
        nonlocal ammo, muzzle_timer, kills
        if ammo <= 0:
            ammo = 16
        ammo -= 1
        muzzle_timer = 3
        best_d = None
        best_dist = 999.0
        for d in demons:
            if not d["alive"]:
                continue
            dx, dy = d["x"] - px, d["y"] - py
            dist = math.hypot(dx, dy)
            ang = math.atan2(dy, dx) - pa
            while ang > math.pi:
                ang -= 2.0 * math.pi
            while ang < -math.pi:
                ang += 2.0 * math.pi
            if abs(ang) < 0.22 and dist < best_dist:
                best_dist = dist
                best_d = d
        if best_d is not None:
            best_d["hp"] -= 2
            best_d["hurt"] = 4
            if best_d["hp"] <= 0:
                best_d["alive"] = False
                kills += 1
                if all(not dm["alive"] for dm in demons):
                    for dm in spawn_demons():
                        demons.append(dm)

    while not stop_flag:
        cols, rows = get_term_size()
        box_total_w = vw + 4
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)

        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("LEFT", "a", "A"):
                    pa -= 0.14
                elif k in ("RIGHT", "d", "D"):
                    pa += 0.14
                elif k in ("UP", "w", "W"):
                    try_move(math.cos(pa) * 0.26, math.sin(pa) * 0.26)
                elif k in ("DOWN", "s", "S"):
                    try_move(-math.cos(pa) * 0.24, -math.sin(pa) * 0.24)
                elif k in ("e", "E"):
                    try_move(math.cos(pa + math.pi / 2) * 0.22, math.sin(pa + math.pi / 2) * 0.22)
                elif k in ("r", "R"):
                    px, py, pa = 1.5, 1.5, 0.25
                    health, ammo, kills = 100, 32, 0
                    demons = spawn_demons()
                elif k in ("m", "M"):
                    show_map = not show_map
                elif k in (" ", "f", "F", "ENTER"):
                    fire_shotgun()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and (btn & 3) == 0:
                    fire_shotgun()
                elif btn == 64:
                    try_move(math.cos(pa) * 0.24, math.sin(pa) * 0.24)
                elif btn == 65:
                    try_move(-math.cos(pa) * 0.22, -math.sin(pa) * 0.22)

        # Update demon AI patrol & player proximity attack
        for d in demons:
            if not d["alive"]:
                continue
            if d["hurt"] > 0:
                d["hurt"] -= 1
            nx, ny = d["x"] + d["vx"], d["y"] + d["vy"]
            if is_free(nx, d["y"], 0.25):
                d["x"] = nx
            else:
                d["vx"] = -d["vx"]
            if is_free(d["x"], ny, 0.25):
                d["y"] = ny
            else:
                d["vy"] = -d["vy"]
            dist_p = math.hypot(d["x"] - px, d["y"] - py)
            if dist_p < 3.6 and dist_p > 0.45:
                d["x"] += ((px - d["x"]) / dist_p) * 0.018
                d["y"] += ((py - d["y"]) / dist_p) * 0.018
            if dist_p < 0.65:
                health = max(0, health - 1)
                damage_flash = 2
                if health == 0:
                    px, py, health, ammo = 1.5, 1.5, 100, 32

        # Initialize 38x36 24-bit subpixel framebuffer
        fb = [[(0, 0, 0) for _ in range(vw)] for _ in range(pix_h)]
        zbuf = [999.0] * vw

        # True DDA raycasting with procedural wall textures
        for c in range(vw):
            ra = (pa - fov / 2.0) + (c / float(vw)) * fov
            rdx, rdy = math.cos(ra), math.sin(ra)
            if abs(rdx) < 1e-6:
                rdx = 1e-6
            if abs(rdy) < 1e-6:
                rdy = 1e-6

            map_x, map_y = int(px), int(py)
            ddx, ddy = abs(1.0 / rdx), abs(1.0 / rdy)
            if rdx < 0:
                step_x = -1
                side_x = (px - map_x) * ddx
            else:
                step_x = 1
                side_x = (map_x + 1.0 - px) * ddx
            if rdy < 0:
                step_y = -1
                side_y = (py - map_y) * ddy
            else:
                step_y = 1
                side_y = (map_y + 1.0 - py) * ddy

            hit_tile = "1"
            side = 0
            for _ in range(48):
                if side_x < side_y:
                    side_x += ddx
                    map_x += step_x
                    side = 0
                else:
                    side_y += ddy
                    map_y += step_y
                    side = 1
                if map_y < 0 or map_y >= map_h or map_x < 0 or map_x >= map_w:
                    hit_tile = "1"
                    break
                if world_map[map_y][map_x] != "0":
                    hit_tile = world_map[map_y][map_x]
                    break

            if side == 0:
                perp_d = (map_x - px + (1 - step_x) / 2.0) / rdx
                wall_x = py + perp_d * rdy
            else:
                perp_d = (map_y - py + (1 - step_y) / 2.0) / rdy
                wall_x = px + perp_d * rdx
            perp_d = max(0.15, abs(perp_d))
            zbuf[c] = perp_d
            wall_x -= math.floor(wall_x)
            tex_x = int(wall_x * 8.0) & 7

            line_h = int(pix_h / perp_d)
            draw_start = (pix_h - line_h) // 2
            draw_end = draw_start + line_h
            shade = max(0.18, min(1.0, 1.15 / (1.0 + perp_d * 0.28)))
            if side == 1:
                shade *= 0.74
            if muzzle_timer > 0:
                shade = min(1.25, shade + 0.22)

            for y in range(pix_h):
                if y < draw_start:
                    # Depth-shaded industrial ceiling
                    cd = (pix_h / 2.0 - y) / (pix_h / 2.0)
                    cr = int(18 * cd)
                    cg = int(24 * cd)
                    cb = int(46 * cd)
                    fb[y][c] = (cr, cg, cb)
                elif y <= draw_end:
                    tex_y = int(((y - draw_start) / max(1.0, float(line_h))) * 8.0) & 7
                    mortar = (tex_y in (0, 4)) or ((tex_x + (4 if tex_y >= 4 else 0)) % 8 == 0)
                    if hit_tile == "1":
                        base = (35, 110, 145) if mortar else (65, 200, 245)
                    elif hit_tile == "2":
                        stripe = ((tex_x + tex_y) % 4 < 2)
                        base = (230, 175, 30) if stripe else (110, 75, 18)
                    else:
                        base = (110, 25, 30) if mortar else (225, 55, 65)
                    fb[y][c] = (
                        min(255, int(base[0] * shade)),
                        min(255, int(base[1] * shade)),
                        min(255, int(base[2] * shade)),
                    )
                else:
                    # Perspective floor with checkerboard tiles
                    fd = (y - pix_h / 2.0) / (pix_h / 2.0)
                    f_bright = max(0.2, min(1.0, fd * 0.95))
                    checker = ((c // 2 + y) % 2 == 0)
                    base_f = (38, 62, 48) if checker else (26, 44, 34)
                    fb[y][c] = (
                        int(base_f[0] * f_bright),
                        int(base_f[1] * f_bright),
                        int(base_f[2] * f_bright),
                    )

        # Project & render 3D Cyber-Demon sprites sorted back-to-front
        alive_demons = [d for d in demons if d["alive"]]
        alive_demons.sort(key=lambda d: math.hypot(d["x"] - px, d["y"] - py), reverse=True)
        for d in alive_demons:
            dx, dy = d["x"] - px, d["y"] - py
            dist = math.hypot(dx, dy)
            if dist < 0.25 or dist > 11.0:
                continue
            ang = math.atan2(dy, dx) - pa
            while ang > math.pi:
                ang -= 2.0 * math.pi
            while ang < -math.pi:
                ang += 2.0 * math.pi
            if abs(ang) > fov * 0.7:
                continue
            sx = int((0.5 + (ang / fov)) * vw)
            sp_h = max(4, min(pix_h, int(pix_h / dist)))
            sp_w = max(3, int(sp_h * 0.65))
            top_y = (pix_h - sp_h) // 2
            left_x = sx - sp_w // 2
            for sc in range(left_x, left_x + sp_w):
                if 0 <= sc < vw and dist < zbuf[sc]:
                    u = (sc - left_x) / max(1.0, float(sp_w - 1))
                    for sy in range(max(0, top_y), min(pix_h, top_y + sp_h)):
                        v = (sy - top_y) / max(1.0, float(sp_h - 1))
                        # Demon silhouette + glowing yellow eyes + horns
                        in_horns = (v < 0.22 and (0.12 < u < 0.30 or 0.70 < u < 0.88))
                        in_head = (0.15 <= v < 0.48 and 0.20 <= u <= 0.80)
                        in_torso = (0.48 <= v < 0.82 and 0.12 <= u <= 0.88)
                        in_legs = (v >= 0.82 and (0.18 <= u <= 0.42 or 0.58 <= u <= 0.82))
                        if in_horns or in_head or in_torso or in_legs:
                            if d["hurt"] > 0:
                                fb[sy][sc] = (255, 255, 255)
                            elif 0.24 <= v <= 0.35 and (0.28 <= u <= 0.42 or 0.58 <= u <= 0.72):
                                fb[sy][sc] = (255, 240, 40)  # Glowing demon eyes
                            elif in_horns:
                                fb[sy][sc] = (210, 190, 150)
                            else:
                                shade_d = max(0.35, min(1.0, 1.2 / (1.0 + dist * 0.25)))
                                fb[sy][sc] = (int(235 * shade_d), int(45 * shade_d), int(75 * shade_d))

        # Render first-person shotgun + walk bob + muzzle flash at bottom center
        bob_x = int(math.sin(walk_phase) * 1.6)
        bob_y = int(abs(math.cos(walk_phase)) * 1.2)
        gx_c = vw // 2 + bob_x
        gy_b = pix_h - 1 + bob_y
        if muzzle_timer > 0:
            for fy in range(max(0, gy_b - 9), max(0, gy_b - 4)):
                for fx in range(max(0, gx_c - 3), min(vw, gx_c + 4)):
                    if abs(fx - gx_c) + abs(fy - (gy_b - 7)) <= 3:
                        fb[fy][fx] = (255, 220, 60) if (fx + fy) % 2 == 0 else (255, 130, 20)
            muzzle_timer -= 1
        for gy in range(max(0, gy_b - 5), pix_h):
            for gx in range(max(0, gx_c - 2), min(vw, gx_c + 3)):
                if gx in (gx_c - 1, gx_c + 1) and gy < gy_b - 1:
                    fb[gy][gx] = (165, 175, 190)  # Twin shotgun barrels
                elif gx == gx_c and gy < gy_b - 1:
                    fb[gy][gx] = (75, 85, 95)     # Center barrel groove
                else:
                    fb[gy][gx] = (130, 85, 45)    # Wood stock

        # Center targeting crosshair
        cy_m, cx_m = pix_h // 2, vw // 2
        fb[cy_m][cx_m] = (80, 255, 120)

        # Overlay compact radar mini-map in top-left corner if enabled
        if show_map:
            for my in range(min(map_h, 9)):
                for mx in range(min(map_w, 12)):
                    if world_map[my][mx] != "0":
                        fb[my + 1][mx + 1] = (90, 210, 250)
                    else:
                        fb[my + 1][mx + 1] = (20, 30, 40)
            for d in alive_demons:
                dmx, dmy = int(d["x"]), int(d["y"])
                if 0 <= dmy < 9 and 0 <= dmx < 12:
                    fb[dmy + 1][dmx + 1] = (255, 50, 60)
            pmx, pmy = int(px), int(py)
            if 0 <= pmy < 9 and 0 <= pmx < 12:
                fb[pmy + 1][pmx + 1] = (80, 255, 100)

        if damage_flash > 0:
            damage_flash -= 1

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;31mFASTFETCH DOOM 3D ENGINE\x1b[0m  |  HP: \x1b[1;32m{health}%\x1b[0m  |  Ammo: \x1b[1;33m{ammo}\x1b[0m  |  Kills: \x1b[1;35m{kills}\x1b[0m  |  Pos: ({px:.1f},{py:.1f})\x1b[K\r\n")
            out.append("\x1b[31m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(vh + 2, len(info_lines)))
        b_col = "\x1b[1;31m" if damage_flash > 0 else "\x1b[1;36m"
        for r in range(total_h):
            if r == 0:
                line_buf = f"  {b_col}╔" + ("═" * vw) + "╗\x1b[0m"
            elif r == vh + 1:
                line_buf = f"  {b_col}╚" + ("═" * vw) + "╝\x1b[0m"
            elif 1 <= r <= vh:
                vr = r - 1
                y_top = vr * 2
                y_bot = vr * 2 + 1
                row_cells = []
                for c in range(vw):
                    tr, tg, tb = fb[y_top][c]
                    br, bg, bb = fb[y_bot][c]
                    row_cells.append(f"\x1b[38;2;{tr};{tg};{tb};48;2;{br};{bg};{bb}m▀")
                line_buf = f"  {b_col}║\x1b[0m" + "".join(row_cells) + f"\x1b[0m{b_col}║\x1b[0m"
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;33m [W/S/↑/↓]\x1b[0m\x1b[48;5;235m Walk  \x1b[1;36m[A/D/←/→]\x1b[0m\x1b[48;5;235m Turn  \x1b[1;31m[Space/Click]\x1b[0m\x1b[48;5;235m Fire Shotgun  \x1b[1;32m[m]\x1b[0m\x1b[48;5;235m Radar Map  \x1b[1;35m[r]\x1b[0m\x1b[48;5;235m Respawn  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.025)

# ff game flappy
def run_flappy_game():
    clear_mode_screen()
    bw, bh = 36, 16
    bird_y = float(bh // 2)
    bird_v = 0.0
    pipes = [[bw - 3, random.randint(2, bh - 7)]]
    score = 0
    best = 0
    tick = 0

    while not stop_flag:
        cols, rows = get_term_size()
        box_total_w = bw + 2
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in (" ", "UP", "w", "W"):
                    bird_v = -0.66
            elif ev[0] == "MOUSE":
                if ev[4] == "M":
                    bird_v = -0.66

        bird_v += 0.082
        bird_y += bird_v
        tick += 1
        if tick % 2 == 0:
            for p in pipes:
                p[0] -= 1
            if pipes and pipes[-1][0] < bw - 14:
                pipes.append([bw - 3, random.randint(2, bh - 7)])
            if pipes and pipes[0][0] < 1:
                pipes.pop(0)
                score += 1
                best = max(best, score)

        by_i = int(round(bird_y))
        if by_i < 1 or by_i >= bh - 1:
            bird_y = float(bh // 2); bird_v = 0.0; pipes = [[bw - 3, random.randint(2, bh - 7)]]; score = 0
        for px, gap_y in pipes:
            if px in (5, 6, 7) and not (gap_y <= by_i <= gap_y + 3):
                bird_y = float(bh // 2); bird_v = 0.0; pipes = [[bw - 3, random.randint(2, bh - 7)]]; score = 0

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;33mFASTFETCH FLAPPY ARCADE\x1b[0m  |  Score: \x1b[1;32m{score}\x1b[0m  |  Best: \x1b[1;36m{best}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[33m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r < bh:
                if r == 0:
                    line_buf = "  \x1b[1;36m╔" + ("═" * (bw - 2)) + "╗\x1b[0m"
                elif r == bh - 1:
                    line_buf = "  \x1b[1;32m╚" + ("▀" * (bw - 2)) + "╝\x1b[0m"
                else:
                    row_c = ["\x1b[2;34m·\x1b[0m" if ((r * 7 + c + tick // 2) % 19 == 0) else " " for c in range(bw - 2)]
                    for px, gap_y in pipes:
                        for dx, pch in ((0, "▐"), (1, "█"), (2, "▌")):
                            cx = px - 1 + dx
                            if 0 <= cx < bw - 2 and not (gap_y <= r <= gap_y + 3):
                                col_p = "\x1b[38;2;60;220;100m" if dx != 1 else "\x1b[38;2;120;255;150m"
                                if r == gap_y - 1 or r == gap_y + 4:
                                    col_p = "\x1b[38;2;180;255;190m"
                                row_c[cx] = f"{col_p}{pch}\x1b[0m"
                    if r == by_i:
                        wing = "⋑" if bird_v < 0 else "⋐"
                        row_c[4] = f"\x1b[38;2;255;215;40m{wing}\x1b[0m"
                        row_c[5] = "\x1b[38;2;255;235;80m●\x1b[0m"
                        row_c[6] = "\x1b[38;2;255;110;40m▸\x1b[0m"
                    line_buf = "  \x1b[1;36m║\x1b[0m" + "".join(row_c) + "\x1b[1;36m║\x1b[0m"
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;33m [Space / Up / W / Click]\x1b[0m\x1b[48;5;235m Flap Wings  \x1b[1;31m[q/Esc]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.035)

def run_life_game():
    clear_mode_screen()
    cols, rows = get_term_size()
    info_col = logo_w + 5

    def seed_cells():
        live = {}
        for r, line in enumerate(logo_grid):
            for c, ch in enumerate(line):
                if ch != " ":
                    live[(2 + c, r)] = 1
        for r, line in enumerate(info_lines):
            for c, ch in enumerate(line[:max(10, cols - info_col - 2)]):
                if ch != " ":
                    live[(info_col + c, r)] = 1
        return live

    cells = seed_cells()
    paused = False
    gen = 0

    while not stop_flag:
        cols, rows = get_term_size()
        max_h = (rows - 1) if clean_mode else (rows - 4)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k == " ":
                    paused = not paused
                elif k in ("r", "R"):
                    cells = seed_cells(); gen = 0
                elif k in ("g", "G"):
                    # Spawn a glider at random position
                    gx, gy = random.randint(4, max(6, cols - 10)), random.randint(2, max(4, max_h - 6))
                    for dx, dy in ((1, 0), (2, 1), (0, 2), (1, 2), (2, 2)):
                        cells[(gx + dx, gy + dy)] = 1
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and body_top <= mr < (rows if clean_mode else rows - 1):
                    for dx, dy in ((0, 0), (1, 0), (0, 1), (-1, 0)):
                        cells[(mc + dx, mr - body_top + dy)] = 1

        if not paused:
            counts = {}
            for (cx, cy) in cells:
                for nx in (cx - 1, cx, cx + 1):
                    for ny in (cy - 1, cy, cy + 1):
                        if (nx, ny) != (cx, cy) and 1 <= nx < cols - 1 and 0 <= ny < max_h:
                            counts[(nx, ny)] = counts.get((nx, ny), 0) + 1
            next_cells = {}
            for pt, cnt in counts.items():
                if cnt == 3 or (cnt == 2 and pt in cells):
                    next_cells[pt] = min(20, cells.get(pt, 0) + 1)
            cells = next_cells
            gen += 1

        out = ["\x1b[?2026h\x1b[2J\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH CONWAY'S GAME OF LIFE (24-BIT AGE SPECTRUM)\x1b[0m  |  Gen: \x1b[1;33m{gen}\x1b[0m  |  Live Cells: \x1b[1;32m{len(cells)}\x1b[0m\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\r\n")
        for (cx, cy), age in cells.items():
            if 1 <= cx < cols - 1 and 0 <= cy < max_h:
                if age == 1:
                    col = "\x1b[38;2;160;255;255m"
                elif age < 4:
                    col = "\x1b[38;2;60;235;160m"
                elif age < 9:
                    col = "\x1b[38;2;255;210;60m"
                else:
                    col = "\x1b[38;2;255;75;145m"
                out.append(f"\x1b[{body_top + cy};{cx}H{col}█\x1b[0m")
        if not clean_mode:
            out.append(f"\x1b[{rows};1H\x1b[48;5;235m\x1b[1;33m [Click/Drag]\x1b[0m\x1b[48;5;235m Paint  \x1b[1;35m[g]\x1b[0m\x1b[48;5;235m Spawn Glider  \x1b[1;32m[Space]\x1b[0m\x1b[48;5;235m Pause  \x1b[1;36m[r]\x1b[0m\x1b[48;5;235m Reset to Logo & Specs  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit\x1b[K\x1b[0m")
        out.append("\x1b[?2026l")
        write_tty("".join(out))
        time.sleep(0.055)

# ff game invaders
def run_invaders_game():
    clear_mode_screen()
    bw, bh = 38, 17
    ship_x = bw // 2
    bullets = []
    enemy_bullets = []
    particles = []
    score = 0
    lives = 3
    wave = 1
    tick = 0
    inv_dir = 1

    def spawn_wave(w_num):
        inv = []
        glyphs = ["👾", "🛸", "👾", "👾"]
        colors = [
            "\x1b[38;2;255;80;120m",
            "\x1b[38;2;255;180;50m",
            "\x1b[38;2;80;240;140m",
            "\x1b[38;2;90;200;255m",
        ]
        for r in range(4):
            for c in range(7):
                inv.append({
                    "x": 4 + c * 4,
                    "y": 2 + r * 2,
                    "col": colors[r % len(colors)],
                    "g1": "▛██▜" if r % 2 == 0 else "╭██╮",
                    "g2": "▝▀▀▘" if r % 2 == 0 else "╰══╯",
                    "alive": True,
                })
        return inv

    invaders = spawn_wave(wave)

    while not stop_flag:
        cols, rows = get_term_size()
        box_total_w = bw + 2
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("LEFT", "a", "A"):
                    ship_x = max(3, ship_x - 2)
                elif k in ("RIGHT", "d", "D"):
                    ship_x = min(bw - 4, ship_x + 2)
                elif k in (" ", "UP", "w", "W", "f", "F"):
                    if len(bullets) < 5:
                        bullets.append([ship_x, bh - 3])
                elif k in ("r", "R"):
                    score = 0; lives = 3; wave = 1
                    invaders = spawn_wave(wave); bullets.clear(); enemy_bullets.clear()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                ship_x = max(3, min(bw - 4, mc - 3))
                if st == "M" and (btn & 3) == 0 and len(bullets) < 5:
                    bullets.append([ship_x, bh - 3])

        tick += 1
        # Update player bullets
        next_b = []
        for bx, by in bullets:
            by -= 1
            if by <= 0:
                continue
            hit = False
            for inv in invaders:
                if inv["alive"] and inv["y"] == by and (inv["x"] - 1 <= bx <= inv["x"] + 2):
                    inv["alive"] = False
                    hit = True
                    score += 25
                    for _ in range(5):
                        particles.append([float(bx), float(by), random.uniform(-0.8, 0.8), random.uniform(-0.5, 0.5), 6, inv["col"]])
                    break
            if not hit:
                next_b.append([bx, by])
        bullets = next_b

        # March invaders
        alive_inv = [i for i in invaders if i["alive"]]
        if not alive_inv:
            wave += 1
            invaders = spawn_wave(wave)
            alive_inv = invaders
            bullets.clear()
        step_mod = max(3, 10 - wave)
        if tick % step_mod == 0:
            min_x = min(i["x"] for i in alive_inv)
            max_x = max(i["x"] + 2 for i in alive_inv)
            if (inv_dir > 0 and max_x >= bw - 3) or (inv_dir < 0 and min_x <= 2):
                inv_dir = -inv_dir
                for i in alive_inv:
                    i["y"] += 1
                    if i["y"] >= bh - 3:
                        lives = max(0, lives - 1)
                        invaders = spawn_wave(wave)
                        break
            else:
                for i in alive_inv:
                    i["x"] += inv_dir
            if alive_inv and random.random() < 0.45:
                shooter = random.choice(alive_inv)
                enemy_bullets.append([shooter["x"] + 1, shooter["y"] + 1])

        # Update enemy bullets
        next_eb = []
        for ebx, eby in enemy_bullets:
            if tick % 2 == 0:
                eby += 1
            if eby >= bh - 1:
                continue
            if eby == bh - 2 and abs(ebx - ship_x) <= 1:
                lives -= 1
                for _ in range(8):
                    particles.append([float(ship_x), float(bh - 2), random.uniform(-1.0, 1.0), random.uniform(-0.7, 0.3), 8, "\x1b[38;2;255;90;40m"])
                if lives <= 0:
                    score = 0; lives = 3; wave = 1
                    invaders = spawn_wave(wave); bullets.clear(); enemy_bullets.clear()
                    break
                continue
            next_eb.append([ebx, eby])
        enemy_bullets = next_eb

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            hearts = "♥ " * lives
            out.append(f" \x1b[1;35mFASTFETCH SPACE INVADERS\x1b[0m  |  Score: \x1b[1;32m{score}\x1b[0m  |  Wave: \x1b[1;36m{wave}\x1b[0m  |  Lives: \x1b[1;31m{hearts}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[35m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        grid = [[" " for _ in range(bw - 2)] for _ in range(bh - 2)]
        for inv in invaders:
            if inv["alive"]:
                iy = inv["y"] - 1
                ix = inv["x"] - 1
                if 0 <= iy < bh - 2:
                    sprite = "/▲▼\\" if (tick // 5) % 2 == 0 else "\\▼▲/"
                    for dc, ch in enumerate(sprite):
                        if 0 <= ix + dc < bw - 2:
                            grid[iy][ix + dc] = f"{inv['col']}{ch}\x1b[0m"
        for bx, by in bullets:
            if 1 <= by < bh - 1 and 1 <= bx < bw - 1:
                grid[by - 1][bx - 1] = "\x1b[38;2;120;255;255m┃\x1b[0m"
        for ebx, eby in enemy_bullets:
            if 1 <= eby < bh - 1 and 1 <= ebx < bw - 1:
                grid[eby - 1][ebx - 1] = "\x1b[38;2;255;70;90m⚡\x1b[0m" if False else "\x1b[38;2;255;70;90m!\x1b[0m"
        next_p = []
        for px_f, py_f, vx_f, vy_f, life, pcol in particles:
            px_f += vx_f; py_f += vy_f; life -= 1
            if life > 0:
                next_p.append([px_f, py_f, vx_f, vy_f, life, pcol])
                ix, iy = int(round(px_f)) - 1, int(round(py_f)) - 1
                if 0 <= iy < bh - 2 and 0 <= ix < bw - 2:
                    grid[iy][ix] = f"{pcol}✦\x1b[0m"
        particles = next_p

        # Draw defender ship
        sy = bh - 3
        for dc, sch in enumerate("◢▲◣"):
            sx = ship_x - 2 + dc
            if 0 <= sy < bh - 2 and 0 <= sx < bw - 2:
                grid[sy][sx] = f"\x1b[38;2;80;255;180m{sch}\x1b[0m"

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r == 0:
                line_buf = "  \x1b[1;35m╔" + ("═" * (bw - 2)) + "╗\x1b[0m"
            elif r == bh - 1:
                line_buf = "  \x1b[1;35m╚" + ("═" * (bw - 2)) + "╝\x1b[0m"
            elif 1 <= r < bh - 1:
                line_buf = "  \x1b[1;35m║\x1b[0m" + "".join(grid[r - 1]) + "\x1b[1;35m║\x1b[0m"
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;36m [←/→ / A/D / Mouse]\x1b[0m\x1b[48;5;235m Move Defender  \x1b[1;33m[Space / Click]\x1b[0m\x1b[48;5;235m Fire Plasma  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Restart  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.03)

# ff game pong
def run_pong_game():
    clear_mode_screen()
    bw, bh = 38, 17
    p_y = float(bh // 2 - 2)
    ai_y = float(bh // 2 - 2)
    pad_h = 4
    bx, by = float(bw // 2), float(bh // 2)
    vx, vy = 0.85, 0.42
    p_score, ai_score = 0, 0
    trail = []

    while not stop_flag:
        cols, rows = get_term_size()
        box_total_w = bw + 2
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("UP", "w", "W"):
                    p_y = max(1.0, p_y - 1.5)
                elif k in ("DOWN", "s", "S"):
                    p_y = min(float(bh - 1 - pad_h), p_y + 1.5)
                elif k in ("r", "R"):
                    p_score, ai_score = 0, 0
                    bx, by = float(bw // 2), float(bh // 2)
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if btn == 64:
                    p_y = max(1.0, p_y - 1.2)
                elif btn == 65:
                    p_y = min(float(bh - 1 - pad_h), p_y + 1.2)
                else:
                    p_y = max(1.0, min(float(bh - 1 - pad_h), float(mr - (body_top + 1))))

        trail.append((int(round(bx)), int(round(by))))
        if len(trail) > 5:
            trail.pop(0)

        bx += vx
        by += vy
        if by <= 1.2:
            by = 1.2; vy = abs(vy)
        elif by >= bh - 2.2:
            by = bh - 2.2; vy = -abs(vy)

        # AI paddle tracks ball smoothly
        ai_center = ai_y + pad_h / 2.0
        if by > ai_center + 0.5:
            ai_y = min(float(bh - 1 - pad_h), ai_y + 0.36)
        elif by < ai_center - 0.5:
            ai_y = max(1.0, ai_y - 0.36)

        # Left player paddle collision
        if bx <= 3.2 and vx < 0:
            if p_y - 0.8 <= by <= p_y + pad_h + 0.4:
                bx = 3.2
                vx = min(1.35, abs(vx) * 1.05)
                vy = (by - (p_y + pad_h / 2.0)) * 0.35
            elif bx < 1.0:
                ai_score += 1
                bx, by = float(bw // 2), float(bh // 2)
                vx, vy = 0.82, random.choice([-0.38, 0.38])
                trail.clear()

        # Right AI paddle collision
        if bx >= bw - 4.2 and vx > 0:
            if ai_y - 0.8 <= by <= ai_y + pad_h + 0.4:
                bx = bw - 4.2
                vx = -min(1.35, abs(vx) * 1.05)
                vy = (by - (ai_y + pad_h / 2.0)) * 0.35
            elif bx > bw - 2.0:
                p_score += 1
                bx, by = float(bw // 2), float(bh // 2)
                vx, vy = -0.82, random.choice([-0.38, 0.38])
                trail.clear()

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH NEON ARCADE PONG\x1b[0m  |  YOU: \x1b[1;32m{p_score}\x1b[0m  vs  FASTFETCH AI: \x1b[1;35m{ai_score}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        grid = [[" " for _ in range(bw - 2)] for _ in range(bh - 2)]
        for r_i in range(bh - 2):
            if r_i % 2 == 0:
                grid[r_i][(bw - 2) // 2] = "\x1b[2;36m┊\x1b[0m"
        for idx, (tx, ty) in enumerate(trail):
            if 1 <= ty < bh - 1 and 1 <= tx < bw - 1:
                grid[ty - 1][tx - 1] = "\x1b[38;2;80;160;220m·\x1b[0m" if idx < 3 else "\x1b[38;2;140;220;255m•\x1b[0m"
        py_i = int(round(p_y))
        ai_i = int(round(ai_y))
        for dy in range(pad_h):
            if 1 <= py_i + dy < bh - 1:
                grid[py_i + dy - 1][1] = "\x1b[38;2;80;255;160m█\x1b[0m"
            if 1 <= ai_i + dy < bh - 1:
                grid[ai_i + dy - 1][bw - 4] = "\x1b[38;2;255;90;180m█\x1b[0m"
        ibx, iby = int(round(bx)), int(round(by))
        if 1 <= iby < bh - 1 and 1 <= ibx < bw - 1:
            grid[iby - 1][ibx - 1] = "\x1b[38;2;255;245;100m●\x1b[0m"

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r == 0:
                line_buf = "  \x1b[1;36m╔" + ("═" * (bw - 2)) + "╗\x1b[0m"
            elif r == bh - 1:
                line_buf = "  \x1b[1;36m╚" + ("═" * (bw - 2)) + "╝\x1b[0m"
            elif 1 <= r < bh - 1:
                line_buf = "  \x1b[1;36m║\x1b[0m" + "".join(grid[r - 1]) + "\x1b[1;36m║\x1b[0m"
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;36m [W/S / ↑/↓ / Mouse / Wheel]\x1b[0m\x1b[48;5;235m Move Paddle  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Reset Score  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.025)

# ff game 2048
def run_2048_game():
    clear_mode_screen()
    board = [[0] * 4 for _ in range(4)]
    score = 0
    best = 0

    def add_tile():
        empty = [(r, c) for r in range(4) for c in range(4) if board[r][c] == 0]
        if empty:
            r, c = random.choice(empty)
            board[r][c] = 4 if random.random() < 0.12 else 2

    add_tile()
    add_tile()

    def slide_row_left(row):
        nonlocal score, best
        vals = [v for v in row if v != 0]
        merged = []
        i = 0
        while i < len(vals):
            if i + 1 < len(vals) and vals[i] == vals[i + 1]:
                nv = vals[i] * 2
                merged.append(nv)
                score += nv
                best = max(best, score)
                i += 2
            else:
                merged.append(vals[i])
                i += 1
        return merged + [0] * (4 - len(merged))

    def move_board(direction):
        nonlocal board
        old = [r[:] for r in board]
        if direction == "LEFT":
            board = [slide_row_left(r) for r in board]
        elif direction == "RIGHT":
            board = [ list(reversed(slide_row_left(list(reversed(r))))) for r in board ]
        elif direction == "UP":
            for c in range(4):
                col = slide_row_left([board[r][c] for r in range(4)])
                for r in range(4):
                    board[r][c] = col[r]
        elif direction == "DOWN":
            for c in range(4):
                col = list(reversed(slide_row_left([board[r][c] for r in range(3, -1, -1)])))
                for r in range(4):
                    board[r][c] = col[r]
        if board != old:
            add_tile()

    tile_styles = {
        0:    ("\x1b[48;2;28;32;42m\x1b[38;2;90;100;120m",  "   ·   "),
        2:    ("\x1b[48;2;55;75;110m\x1b[1;38;2;230;245;255m", "   2   "),
        4:    ("\x1b[48;2;45;115;135m\x1b[1;38;2;235;255;255m", "   4   "),
        8:    ("\x1b[48;2;45;155;115m\x1b[1;38;2;255;255;255m", "   8   "),
        16:   ("\x1b[48;2;115;165;45m\x1b[1;38;2;255;255;255m", "  16   "),
        32:   ("\x1b[48;2;195;140;35m\x1b[1;38;2;255;255;255m", "  32   "),
        64:   ("\x1b[48;2;220;85;45m\x1b[1;38;2;255;255;255m",  "  64   "),
        128:  ("\x1b[48;2;215;45;105m\x1b[1;38;2;255;255;255m", "  128  "),
        256:  ("\x1b[48;2;165;50;205m\x1b[1;38;2;255;255;255m", "  256  "),
        512:  ("\x1b[48;2;95;65;235m\x1b[1;38;2;255;255;255m",  "  512  "),
        1024: ("\x1b[48;2;40;175;235m\x1b[1;38;2;255;255;255m", " 1024  "),
        2048: ("\x1b[48;2;245;195;30m\x1b[1;38;2;20;20;20m",    " ★2048 "),
    }

    while not stop_flag:
        cols, rows = get_term_size()
        box_w = 34
        box_total_w = box_w + 2
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("LEFT", "a", "A", "h", "H"):
                    move_board("LEFT")
                elif k in ("RIGHT", "d", "D", "l", "L"):
                    move_board("RIGHT")
                elif k in ("UP", "w", "W", "k", "K"):
                    move_board("UP")
                elif k in ("DOWN", "s", "S", "j", "J"):
                    move_board("DOWN")
                elif k in ("r", "R"):
                    board = [[0] * 4 for _ in range(4)]
                    score = 0
                    add_tile(); add_tile()

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;33mFASTFETCH 2048 PUZZLE (INSIDE LOGO)\x1b[0m  |  Score: \x1b[1;32m{score}\x1b[0m  |  Best: \x1b[1;36m{best}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[33m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        # Build 14-row board view (4 tile rows * 3 lines each + top/bottom border)
        board_rows = ["  \x1b[1;36m╔" + ("═" * 32) + "╗\x1b[0m"]
        for tr in range(4):
            top_l = []
            mid_l = []
            bot_l = []
            for tc in range(4):
                val = board[tr][tc]
                st_col, label = tile_styles.get(val, ("\x1b[48;2;250;210;50m\x1b[1;30m", f"{val:^7d}"))
                top_l.append(f"{st_col}       \x1b[0m")
                mid_l.append(f"{st_col}{label}\x1b[0m")
                bot_l.append(f"{st_col}       \x1b[0m")
            board_rows.append("  \x1b[1;36m║\x1b[0m " + " ".join(top_l) + " \x1b[1;36m║\x1b[0m")
            board_rows.append("  \x1b[1;36m║\x1b[0m " + " ".join(mid_l) + " \x1b[1;36m║\x1b[0m")
            board_rows.append("  \x1b[1;36m║\x1b[0m " + " ".join(bot_l) + " \x1b[1;36m║\x1b[0m")
        board_rows.append("  \x1b[1;36m╚" + ("═" * 32) + "╝\x1b[0m")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(len(board_rows), len(info_lines)))
        for r in range(total_h):
            if r < len(board_rows):
                line_buf = board_rows[r]
            else:
                line_buf = " " * box_total_w
            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;36m [Arrow Keys / WASD / HJKL]\x1b[0m\x1b[48;5;235m Slide & Merge Tiles  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m New Board  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.03)

# ff interact
_MOD_KEY_ALIASES = {
    "os": "os", "osname": "os", "distro": "os",
    "host": "host", "kernel": "kernel", "uptime": "uptime",
    "packages": "packages", "pkgs": "packages", "shell": "shell",
    "display": "display", "resolution": "display", "de": "de", "wm": "wm",
    "wmtheme": "wmtheme", "theme": "theme", "icons": "icons", "font": "font",
    "cursor": "cursor", "terminal": "terminal", "terminalfont": "terminalfont",
    "termfont": "terminalfont", "terminalsize": "terminalsize", "terminaltheme": "terminaltheme",
    "cpu": "cpu", "cpuusage": "cpuusage", "gpu": "gpu",
    "memory": "memory", "ram": "memory", "swap": "swap", "disk": "disk",
    "diskio": "diskio", "physicaldisk": "physicaldisk", "physicalmemory": "physicalmemory",
    "battery": "battery", "poweradapter": "poweradapter",
    "localip": "localip", "publicip": "publicip", "wifi": "wifi", "dns": "dns",
    "datetime": "datetime", "date": "datetime", "locale": "locale",
    "vulkan": "vulkan", "opengl": "opengl", "opencl": "opencl",
    "users": "users", "sound": "sound", "audio": "sound",
    "bluetooth": "bluetooth", "camera": "camera", "gamepad": "gamepad",
    "weather": "weather", "wallpaper": "wallpaper", "player": "player", "media": "media",
    "processes": "processes", "loadavg": "loadavg", "initsystem": "initsystem",
    "board": "board", "bios": "bios", "chassis": "chassis", "bootmgr": "bootmgr",
    "brightness": "brightness", "lm": "lm", "btrfs": "btrfs", "zpool": "zpool",
}

def resolve_line_module(idx):
    if not (0 <= idx < len(info_lines)):
        return ("", None, "")
    cur = info_lines[idx]
    stripped = cur.strip()
    if ":" in cur:
        k_p = cur.split(":", 1)[0].strip()
        for ci, m in enumerate(mod_names):
            if m.startswith("custom:") and m[7:].strip().lower() == k_p.lower():
                return (m, ci, k_p)
        base_k = re.sub(r"\s*\([^)]*\)$", "", k_p).strip()
        norm = re.sub(r"[\s_\-]+", "", base_k.lower())
        norm_no_num = re.sub(r"\d+$", "", norm)
        canon = _MOD_KEY_ALIASES.get(norm) or _MOD_KEY_ALIASES.get(norm_no_num)
        if canon:
            for ci, m in enumerate(mod_names):
                if m == canon:
                    return (canon, ci, k_p)
            return (canon, None, k_p)
        if 0 <= idx < len(mod_names):
            return (mod_names[idx], idx, k_p)
        return ("", None, k_p)
    if stripped and set(stripped) <= set("-─═=_~*.") and "separator" in mod_names:
        return ("separator", mod_names.index("separator"), "separator")
    if idx == 0 and ("title" in mod_names or "@" in stripped):
        ci = mod_names.index("title") if "title" in mod_names else None
        return ("title", ci, "title")
    if "colors" in mod_names and (
        "██" in cur or "●" in cur or "◆" in cur or "▲" in cur or "★" in cur
        or idx >= len(info_lines) - 2
    ):
        ci = len(mod_names) - 1 - mod_names[::-1].index("colors")
        return ("colors", ci, "colors")
    if 0 <= idx < len(mod_names):
        return (mod_names[idx], idx, mod_names[idx])
    return ("", None, "")

def run_interact_sandbox():
    clear_mode_screen()
    cols, rows = get_term_size()
    sel = min(max(0, len(info_lines) - 1), max(0, int(fx_prefs.get("canvas_sel", min(2, max(0, len(info_lines) - 1))))))
    overlays = ["none", "rainbow", "matrix", "glitch", "fire", "wave"]
    cur_active = read_active_fx()
    ov_idx = overlays.index(cur_active) if cur_active in overlays else 0
    toast = "Click/↑↓ line [Enter]Edit [+]Add [x]Del [s]Shader [a]Toggle ffFX [Tab]FX"
    drops = [random.randint(-15, 30) for _ in range(250)]
    glyphs = "0123456789ABCDEF@#$%&*+"
    sparks = []

    def spawn_sparks(sx, sy):
        hue = random.random()
        for _ in range(18):
            sparks.append([float(sx), float(sy), random.uniform(-1.6, 1.6), random.uniform(-0.8, 0.8), random.choice(["✦", "*", "+", "·"]), (hue + random.uniform(-0.08, 0.08)) % 1.0, random.randint(10, 18)])

    def do_edit_line(target_idx):
        nonlocal sel, toast
        if not (0 <= target_idx < len(info_lines)):
            return
        cur_line = info_lines[target_idx]
        mod_guess, cfg_idx, k_p = resolve_line_module(target_idx)
        val_part = cur_line.split(":", 1)[1].strip() if ":" in cur_line else cur_line
        label_name = mod_guess[7:] if mod_guess.startswith("custom:") else (mod_guess or k_p or f"line {target_idx + 1}")
        hint = " (block/circle/diamond/triangle/star/off)" if mod_guess == "colors" else " (or 'auto' / 'off')"
        new_txt = prompt_inline_text(f"Set '{label_name}'{hint}", val_part)
        if new_txt is not None and new_txt != "":
            if mod_guess.startswith("custom:"):
                if new_txt.strip().lower() in ("off", "hide", "remove", "rm", "none") and cfg_idx is not None:
                    subprocess.run([self_bin, "_interact-del-idx", str(cfg_idx)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    toast = f"Removed custom '{k_p or label_name}' from `ff`"
                else:
                    subprocess.run([self_bin, "_interact-custom-set", str(cfg_idx if cfg_idx is not None else -1), k_p or label_name, new_txt], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    toast = f"Saved custom '{k_p or label_name}' -> {new_txt}"
            elif mod_guess:
                subprocess.run([self_bin, mod_guess, new_txt], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                toast = f"Saved: ff {mod_guess} \"{new_txt}\" (applies to `ff`)"
            else:
                subprocess.run([self_bin, "_interact-custom-set", "-1", k_p or f"Line {target_idx + 1}", new_txt], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                toast = f"Saved line to config -> {new_txt}"
            reload_canvas_state(reload_logo=True, reload_info=True)
            sel = min(sel, max(0, len(info_lines) - 1))
            fx_prefs["canvas_sel"] = sel; save_fx_prefs()
            spawn_sparks(logo_pad_left + logo_w + 6, body_top + sel)
        clear_mode_screen()

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif not clean_mode:
                    if k == "TAB":
                        return "__NEXT_FX__"
                    elif k in ("UP", "k", "K"):
                        sel = (sel - 1) % max(1, len(info_lines))
                        fx_prefs["canvas_sel"] = sel; save_fx_prefs()
                    elif k in ("DOWN", "j", "J"):
                        sel = (sel + 1) % max(1, len(info_lines))
                        fx_prefs["canvas_sel"] = sel; save_fx_prefs()
                    elif k in ("a", "A"):
                        cur_fx_now = read_active_fx()
                        if cur_fx_now != "none":
                            save_active_fx("none")
                            toast = f"Normal 'ff' FX: OFF (instant fastfetch; [a] restores '{cur_fx_now}')"
                        else:
                            ov_cur = overlays[ov_idx]
                            tgt_fx = ov_cur if ov_cur != "none" else read_last_fx()
                            save_active_fx(tgt_fx)
                            if tgt_fx in overlays:
                                ov_idx = overlays.index(tgt_fx)
                            toast = f"Normal 'ff' FX: ON ({tgt_fx} on `ff`)"
                    elif k in ("s", "S"):
                        ov_idx = (ov_idx + 1) % len(overlays)
                        ov_name = overlays[ov_idx]
                        save_active_fx(ov_name)
                        toast = f"Saved `ff` shader: {ov_name.upper()} (applies on normal `ff`)" if ov_name != "none" else "Saved `ff` shader: OFF (normal fastfetch)"
                    elif k in ("o", "O"):
                        subprocess.run([self_bin, "logo", "random"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        try:
                            l_out = subprocess.check_output([self_bin, "logo"], stderr=subprocess.DEVNULL).decode("utf-8", errors="replace").strip()
                            toast = f"Saved logo: {l_out} ([z] Undo)"
                        except Exception:
                            toast = "Saved random logo!"
                        reload_canvas_state(reload_logo=True, reload_info=True)
                        clear_mode_screen()
                        spawn_sparks(max(4, logo_w // 2), 6)
                    elif k in ("t", "T"):
                        subprocess.run([self_bin, "color", "theme", "random"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        reload_canvas_state(reload_logo=True, reload_info=True)
                        toast = "Saved random color theme! ([z] Undo)"
                        spawn_sparks(max(4, logo_w // 2), 6)
                    elif k in ("+", "="):
                        add_txt = prompt_inline_text("Add module (e.g. weather, cpu, disk, colors, custom:Key:Val)", "")
                        if add_txt and add_txt.strip():
                            val = add_txt.strip()
                            if val.lower().startswith("custom:") and ":" in val[7:]:
                                ck, cv = val[7:].split(":", 1)
                                subprocess.run([self_bin, "_interact-custom-set", "-1", ck.strip(), cv.strip()], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            else:
                                subprocess.run([self_bin, "_interact-add", val], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = max(0, len(info_lines) - 1)
                            toast = f"Added '{val}' to config!"
                        clear_mode_screen()
                    elif k == "ENTER" or k in ("e", "E"):
                        do_edit_line(sel)
                    elif k in ("x", "X", "DEL"):
                        mod_guess, cfg_idx, _ = resolve_line_module(sel)
                        if cfg_idx is not None and 0 <= cfg_idx < len(mod_names):
                            subprocess.run([self_bin, "_interact-del-idx", str(cfg_idx)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = min(sel, max(0, len(info_lines) - 1))
                            toast = f"Removed '{mod_guess or 'module'}' from `ff` ([z] to undo)"
                            spawn_sparks(info_col + 4, body_top + sel)
                        elif mod_guess:
                            subprocess.run([self_bin, mod_guess, "off"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = min(sel, max(0, len(info_lines) - 1))
                            toast = f"Removed '{mod_guess}' from `ff` ([z] to undo)"
                            spawn_sparks(info_col + 4, body_top + sel)
                    elif k in ("z", "Z"):
                        subprocess.run([self_bin, "undo"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        reload_canvas_state(reload_logo=True, reload_info=True)
                        sel = min(sel, max(0, len(info_lines) - 1))
                        clear_mode_screen()
                        toast = "Undid last config change!"
                    elif k in ("[", "u", "U"):
                        mod_guess, cfg_idx, _ = resolve_line_module(sel)
                        if cfg_idx is not None and cfg_idx > 0:
                            subprocess.run([self_bin, "_interact-swap-idx", str(cfg_idx), str(cfg_idx - 1)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = max(0, sel - 1)
                            toast = f"Moved '{mod_guess}' up (saved to `ff`)"
                    elif k in ("]", "d", "D"):
                        mod_guess, cfg_idx, _ = resolve_line_module(sel)
                        if cfg_idx is not None and cfg_idx < len(mod_names) - 1:
                            subprocess.run([self_bin, "_interact-swap-idx", str(cfg_idx), str(cfg_idx + 1)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = min(max(0, len(info_lines) - 1), sel + 1)
                            toast = f"Moved '{mod_guess}' down (saved to `ff`)"
                    elif k in ("g", "G"):
                        return "hand"
                    elif k == "3":
                        return "3d"
                    elif k in ("l", "L"):
                        return "laser"
                    elif k in ("c", "C"):
                        return "chomp"
                    elif k in ("p", "P"):
                        return "gravity"
                    elif k in ("v", "V"):
                        return "vortex"
                    elif k in ("w", "W", "f", "F"):
                        return "fireworks"
                    elif k in ("b", "B"):
                        return "pulse"
                    elif k in ("1", "2", "4", "5", "6", "7", "8", "9", "0"):
                        game_map = {
                            "1": ("doom", run_doom_game),
                            "2": ("snake", run_snake_game),
                            "4": ("breakout", run_breakout_game),
                            "5": ("tetris", run_tetris_game),
                            "6": ("invaders", run_invaders_game),
                            "7": ("2048", run_2048_game),
                            "8": ("pong", run_pong_game),
                            "9": ("flappy", run_flappy_game),
                            "0": ("life", run_life_game),
                        }
                        g_name, g_fn = game_map[k]
                        save_active_fx(g_name)
                        g_fn()
                        clear_mode_screen()
                        toast = f"Saved game '{g_name.upper()}' for `ff` ([a] toggles FX)"
            elif ev[0] == "MOUSE" and not clean_mode:
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if btn == 64:
                    sel = (sel - 1) % max(1, len(info_lines))
                elif btn == 65:
                    sel = (sel + 1) % max(1, len(info_lines))
                elif st == "M" and (btn & 3) == 0:
                    if 0 <= mr - body_top < len(info_lines) and mc >= info_col - 2:
                        if sel == mr - body_top:
                            do_edit_line(sel)
                        else:
                            sel = mr - body_top
                    elif mc <= logo_pad_left + logo_w + 2:
                        return "3d"

        ov = overlays[ov_idx]
        max_avail = (rows - 1) if clean_mode else (rows - 5)
        max_h = min(max_avail, max(logo_h, len(info_lines)))
        if ov == "matrix":
            for c_i in range(min(len(drops), cols)):
                if c_i % 2 == 0:
                    drops[c_i] = (drops[c_i] + 1) % (max_h + 10)

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            ov_tag = f"  \x1b[1;35m[Shader: {ov.upper()}]\x1b[0m" if ov != "none" else ""
            ff_cur = read_active_fx()
            ff_tag = f"  \x1b[1;32m[ff FX: {ff_cur.upper()}]\x1b[0m" if ff_cur != "none" else "  \x1b[2m[ff FX: OFF]\x1b[0m"
            out.append(f" \x1b[1;36mEDIT ON SCREEN\x1b[0m{ov_tag}{ff_tag}\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 96)) + "\x1b[0m\x1b[K\r\n")

        for r in range(max_h):
            l_str = logo_grid[r] if r < logo_h else (" " * logo_w)
            is_sel = (not clean_mode) and (r == sel)
            ptr = "\x1b[1;33m▸\x1b[0m " if is_sel else "  "
            txt = info_lines[r][:max(10, cols - info_col - 4)] if r < len(info_lines) else ""
            raw_full = ((" " * logo_pad_left) + l_str + gap_spaces + ("  " + txt if r < len(info_lines) else ""))[:cols - 2]

            if ov == "none":
                line_buf = (" " * logo_pad_left) + render_logo_row(r) + gap_spaces
                if r < len(info_lines):
                    line_buf += format_info_line(txt, cols - info_col - 4, is_sel, ptr, row_idx=r)
                out.append(line_buf + "\x1b[K\r\n")
            else:
                shift_x = 0
                if ov == "wave":
                    shift_x = int(round(math.sin(t0 * 5.0 + r * 0.45) * 2.0))
                    if shift_x > 0: raw_full = (" " * shift_x) + raw_full
                    elif shift_x < 0: raw_full = raw_full[min(len(raw_full), -shift_x):]
                elif ov == "glitch" and random.random() < 0.14:
                    shift_x = random.choice([-2, 2])
                    if shift_x > 0: raw_full = (" " * shift_x) + raw_full
                    else: raw_full = raw_full[min(len(raw_full), -shift_x):]
                l_cells_r = logo_cells[r] if r < len(logo_cells) else []
                i_cells_r = info_ansi_cells[r] if r < len(info_ansi_cells) else []
                rendered = []
                bg = "\x1b[48;5;236m" if is_sel else ""
                for c, ch in enumerate(raw_full):
                    use_bg = bg if (is_sel and c >= info_col - 3) else ""
                    if ov == "matrix":
                        d_y = drops[c % len(drops)]
                        if ch != " ":
                            rendered.append(f"{use_bg}\x1b[1;32m{ch}\x1b[0m")
                        elif r == d_y:
                            rendered.append(f"{use_bg}\x1b[1;37m{random.choice(glyphs)}\x1b[0m")
                        elif 0 < d_y - r < 5:
                            rendered.append(f"{use_bg}\x1b[2;32m{random.choice(glyphs)}\x1b[0m")
                        else:
                            rendered.append(f"{use_bg} ")
                    elif ov in ("rainbow", "wave"):
                        if ch == " ":
                            rendered.append(f"{use_bg} ")
                        else:
                            hue = (c * 0.015 + r * 0.045 - t0 * 0.45) % 1.0
                            rc, gc, bc = hsv_to_rgb(hue, 0.85, 1.0)
                            rendered.append(f"{use_bg}{rgb_fg(rc, gc, bc)}{ch}\x1b[0m")
                    elif ov == "fire":
                        if ch == " ":
                            rendered.append(f"{use_bg} ")
                        else:
                            heat = max(0.0, min(1.0, (r / max(1.0, max_h - 1.0)) + math.sin(c * 0.35 + t0 * 8.0) * 0.2))
                            rendered.append(f"{use_bg}{rgb_fg(255, int(255 * min(1.0, heat * 1.35)), int(170 * max(0.0, heat - 0.65) * 2.5))}\x1b[1m{ch}\x1b[0m")
                    else:
                        if ch == " ":
                            rendered.append(f"{use_bg} ")
                        elif random.random() < 0.03:
                            rendered.append(f"{use_bg}\x1b[1;35m{random.choice(glyphs)}\x1b[0m")
                        else:
                            orig_c = c - shift_x
                            info_off = (info_col - 1) + 2
                            if logo_pad_left <= orig_c < logo_pad_left + logo_w and (orig_c - logo_pad_left) < len(l_cells_r):
                                col_s = l_cells_r[orig_c - logo_pad_left][1] or logo_c1_ansi
                            elif orig_c >= info_off and (orig_c - info_off) < len(i_cells_r):
                                col_s = i_cells_r[orig_c - info_off][1] or "\x1b[1;37m"
                            else:
                                col_s = logo_c1_ansi if orig_c < info_col - 1 else "\x1b[1;37m"
                            rendered.append(f"{use_bg}{col_s}{ch}\x1b[0m")
                out.append("".join(rendered) + "\x1b[K\r\n")

        next_sp = []
        sp_ymax = rows if clean_mode else (rows - 3)
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[3] += 0.05; sp[6] -= 1
            sx_i, sy_i = int(sp[0]), int(sp[1])
            if sp[6] > 0 and 2 <= sx_i < cols - 1 and body_top <= sy_i <= sp_ymax:
                rc, gc, bc = hsv_to_rgb(sp[5], 0.9, 1.0)
                out.append(f"\x1b[{sy_i};{sx_i}H{rgb_fg(rc, gc, bc)}\x1b[1m{sp[4]}\x1b[0m")
                next_sp.append(sp)
        sparks = next_sp

        if clean_mode:
            for r in range(body_top + max_h, rows + 1):
                out.append(f"\x1b[{r};1H\x1b[K")
            out.append("\x1b[0m\x1b[?2026l")
        else:
            for r in range(body_top + max_h, rows - 1):
                out.append(f"\x1b[{r};1H\x1b[K")
            out.append(f"\x1b[{rows-1};1H \x1b[1;32m{toast}\x1b[K\x1b[0m")
            out.append(f"\x1b[{rows};1H\x1b[48;5;235m\x1b[1;36m [Enter]\x1b[0m\x1b[48;5;235mEdit \x1b[1;32m[+/x]\x1b[0m\x1b[48;5;235mAdd/Del \x1b[1;32m[[/]]\x1b[0m\x1b[48;5;235mMove \x1b[1;35m[s]\x1b[0m\x1b[48;5;235mShader \x1b[1;32m[a]\x1b[0m\x1b[48;5;235mffFX \x1b[1;33m[o/t]\x1b[0m\x1b[48;5;235mRand \x1b[1;35m[g/3/b/p/v/l/f]\x1b[0m\x1b[48;5;235mFX \x1b[1;33m[1-9,0]\x1b[0m\x1b[48;5;235mGames \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235mFX \x1b[1;31m[q]\x1b[0m\x1b[48;5;235mQuit\x1b[K\x1b[0m\x1b[?2026l")
        write_tty("".join(out))
        time.sleep(0.028)

fx_cycle = ["hand", "3d", "gravity", "vortex", "laser", "chomp", "fireworks", "pulse", "matrix", "rainbow", "glitch", "fire", "wave"]
fx_aliases = {
    "grab": "hand", "claw": "hand", "snatch": "hand",
    "spin": "3d", "holo": "3d", "extrude": "3d", "cube": "3d",
    "eat": "chomp", "pacman": "chomp",
    "beam": "laser", "vaporize": "laser",
    "physics": "gravity", "shatter": "gravity", "fall": "gravity",
    "blackhole": "vortex", "singularity": "vortex", "galaxy": "vortex",
    "celebrate": "fireworks", "party": "fireworks", "sparks": "fireworks",
    "monitor": "pulse", "statsfx": "pulse", "sysmon": "pulse", "telemetry": "pulse",
    "rain": "matrix", "hacker": "matrix",
    "cyberpunk": "glitch", "crt": "glitch",
    "ripple": "wave", "flag": "wave",
    "flame": "fire", "burn": "fire",
    "prism": "rainbow", "rgb": "rainbow",
    "interact": "canvas", "sandbox": "canvas", "live": "canvas",
}

game_aliases = {
    "doom": "doom", "raycaster": "doom", "3dmaze": "doom", "wolf": "doom", "dungeon": "doom",
    "snake": "snake",
    "breakout": "breakout", "brick": "breakout", "bricks": "breakout",
    "tetris": "tetris", "blocks": "tetris",
    "invaders": "invaders", "spaceinvaders": "invaders", "space": "invaders", "galaga": "invaders",
    "2048": "2048", "tiles": "2048", "puzzle": "2048",
    "pong": "pong", "pingpong": "pong",
    "flappy": "flappy", "bird": "flappy", "tux": "flappy",
    "life": "life", "conway": "life",
}

def dispatch_game_name(gn):
    gn = game_aliases.get((gn or "").lower(), "")
    if gn == "snake": return run_snake_game()
    if gn == "breakout": return run_breakout_game()
    if gn == "pong": return run_pong_game()
    if gn == "tetris": return run_tetris_game()
    if gn == "doom": return run_doom_game()
    if gn == "invaders": return run_invaders_game()
    if gn == "2048": return run_2048_game()
    if gn == "flappy": return run_flappy_game()
    if gn == "life": return run_life_game()
    return None

def dispatch_fx_name(fn):
    fn = fx_aliases.get(fn, game_aliases.get(fn, fn))
    if fn in game_aliases: return dispatch_game_name(fn)
    if fn == "canvas": return run_interact_sandbox()
    if fn == "hand": return run_hand_fx()
    if fn == "3d": return run_3d_fx()
    if fn == "chomp": return run_chomp_fx()
    if fn == "laser": return run_laser_fx()
    if fn == "gravity": return run_gravity_fx()
    if fn == "vortex": return run_vortex_fx()
    if fn == "fireworks": return run_fireworks_fx()
    if fn == "pulse": return run_pulse_fx()
    if fn in ("matrix", "rainbow", "glitch", "fire", "wave"): return run_shader_fx(fn)
    return run_hand_fx()

try:
    enter_screen()
    if category == "game":
        if mode in game_aliases:
            dispatch_game_name(mode)
        else:
            run_doom_game()
    else:
        cur_cat = category
        cur_mode = fx_aliases.get(mode, game_aliases.get(mode, mode))
        if cur_cat == "fx" and cur_mode not in fx_cycle and cur_mode != "canvas" and cur_mode not in game_aliases:
            cur_mode = "hand"
        while not stop_flag:
            if cur_cat == "interact":
                res = run_interact_sandbox()
                if res is None:
                    break
                elif res == "__NEXT_FX__":
                    cur_cat, cur_mode = "fx", fx_cycle[0]
                    if persist_fx_route:
                        save_active_fx(cur_mode)
                elif res in fx_cycle:
                    cur_cat, cur_mode = "fx", res
                    if persist_fx_route:
                        save_active_fx(cur_mode)
                else:
                    break
            else:
                res = dispatch_fx_name(cur_mode)
                if res is None:
                    break
                elif res == "__SANDBOX__":
                    cur_cat = "interact"
                elif res == "__NEXT__":
                    nxt_i = (fx_cycle.index(cur_mode) + 1) % len(fx_cycle)
                    if nxt_i == 0 and category == "interact":
                        cur_cat = "interact"
                    else:
                        cur_mode = fx_cycle[nxt_i]
                        if persist_fx_route:
                            save_active_fx(cur_mode)
                else:
                    break
finally:
    leave_screen()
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
      echo "  matrix     digital rain that decodes your specs"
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

# Doctor (with --fix auto-repair)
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
  command -v python3 &>/dev/null && echo "  [OK] python3 found (60fps Kitty video streaming ready)" \
    || echo "  [INFO] python3 not found (optional, unlocks 60fps direct Kitty video streaming)"
  if command -v yt-dlp &>/dev/null; then
    echo "  [OK] yt-dlp found ('ff youtube <url>' ready)"
  elif command -v youtube-dl &>/dev/null; then
    echo "  [OK] youtube-dl found ('ff youtube <url>' ready)"
  else
    echo "  [INFO] yt-dlp not found (optional: install yt-dlp for 'ff youtube <url>')"
  fi
  local _rf="" _rnf=""
  if _rf=$(_find_real_bin fetch 2>/dev/null); then
    echo "  [OK] fetch found ($_rf) ('fetch tui' & 'fetch gallery' edit ~/.config/fetch/config)"
  else
    echo "  [INFO] fetch not installed (optional: github.com/areofyl/fetch for spinning 3D logos)"
  fi
  if _rnf=$(_find_real_bin neofetch 2>/dev/null); then
    echo "  [OK] neofetch found ($_rnf) ('neofetch tui' & 'neofetch gallery' edit ~/.config/neofetch/config.conf)"
  else
    echo "  [INFO] neofetch not installed (optional: 'neofetch' falls back to fastfetch Neofetch layout)"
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
  for d in "$LOGOS_DIR" "$BACKUP_DIR" "$PROFILES_DIR" "$ANIMS_DIR"; do
    if [ -d "$d" ]; then
      echo "  [OK] Directory exists: $d"
    elif [ "$autofix" -eq 1 ]; then
      mkdir -p "$d"
      echo "  [FIXED] Created directory: $d"
    else
      echo "  [WARN] Missing directory: $d"
    fi
  done
  local an_total=0 an_bad=0 an_active="" an_name=""
  if [ -f "$ACTIVE_ANIM_FILE" ]; then
    IFS= read -r an_active < "$ACTIVE_ANIM_FILE" 2>/dev/null || an_active=""
  fi
  if [ -d "$ANIMS_DIR" ]; then
    shopt -s nullglob
    for an_name in "$ANIMS_DIR"/*; do
      [ -d "$an_name" ] || continue
      an_total=$((an_total + 1))
      [ "$(_anim_frame_count "$an_name")" -eq 0 ] && an_bad=$((an_bad + 1))
    done
    shopt -u nullglob
  fi
  if [ "$an_total" -eq 0 ]; then
    echo "  [INFO] No animations yet (create one with 'ff anim new <name>')"
  elif [ "$an_bad" -gt 0 ]; then
    echo "  [WARN] $an_total animation(s), $an_bad with no frames (see 'ff anim list')"
  else
    echo "  [OK] $an_total animation(s) ready${an_active:+ (active: $an_active)}"
  fi
  if [ -f "$RULES_FLAG" ]; then
    local rcount=0
    rcount=$(_rules_each 2>/dev/null | grep -c . 2>/dev/null) || rcount=0
    echo "  [OK] Context rules are on ($rcount rule(s))"
  fi
  if [ "$autofix" -eq 1 ]; then
    rm -f "$LOGOS_CACHE" "$FIT_CACHE" "$SCALED_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
    echo "  [FIXED] Cleared stale logo & terminal fit caches"
  fi
  [ "$issues" -eq 0 ] && echo "All good!" || echo "$issues issue(s) found"
}

# Install custom logos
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

  cat > "$LOGOS_DIR/hand" << 'LOGO'
       _.-._
     _| | | |
    | | | | |
    | | | | | _
    |       |/ \
    |        / /
     \      / /
      |    | /
      |____|/
LOGO

  cat > "$LOGOS_DIR/cube3d" << 'LOGO'
      +--------+
     /        /|
    /        / |
   +--------+  |
   |   +----+--+
   |  /     | /
   | /      |/
   +--------+
LOGO

  cat > "$LOGOS_DIR/arcade" << 'LOGO'
    .__________.
    | [FAST]   |
    | .______. |
    | | >_   | |
    | '------' |
    |  (O) +   |
    | /      \ |
    |__________|
LOGO
  ok "Custom logos installed in $LOGOS_DIR"
}

# Shell completions
print_completions() {
  local shell="${1:-}"
  case "$shell" in
    bash)
      sed "s/@COMMANDS@/$FF_COMMANDS/" <<'EOF'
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
    uninstall) COMPREPLY=( $(compgen -W "--purge --yes" -- "$cur") ); return ;;
    rules)     COMPREPLY=( $(compgen -W "list add remove test apply on off" -- "$cur") ); return ;;
    anim)      COMPREPLY=( $(compgen -W "list new add import show play render set off remove" -- "$cur") ); return ;;
    alias)     COMPREPLY=( $(compgen -W "list set remove" -- "$cur") ); return ;;
    log)       COMPREPLY=( $(compgen -W "list note clear" -- "$cur") ); return ;;
    doctor|check) COMPREPLY=( $(compgen -W "--fix" -- "$cur") ); return ;;
    fx|effect|effects) COMPREPLY=( $(compgen -W "tui list toggle on off set status canvas hand grab 3d spin chomp pacman laser gravity physics vortex blackhole fireworks pulse sysmon matrix glitch wave rainbow fire random" -- "$cur") ); return ;;
    game|games|play|arcade) COMPREPLY=( $(compgen -W "tui list doom raycaster snake breakout tetris invaders pong 2048 flappy life random" -- "$cur") ); return ;;
  esac
  COMPREPLY=( $(compgen -W "@COMMANDS@ --dry-run --start --duration --sync-theme --watch --audio --once --no-loop --volume --speed --static --chafa --fps --fx --game --interact cpu gpu ram memory host kernel uptime shell packages de wm disk battery terminal localip wifi weather font separator colors title" -- "$cur") )
}
complete -F _ff_complete ff
complete -F _ff_complete fetch
complete -F _ff_complete neofetch
complete -F _ff_complete fastfetch-config
EOF
      ;;
    zsh)
      sed "s/@COMMANDS@/$FF_COMMANDS/" <<'EOF'
#compdef ff fetch neofetch fastfetch-config
# ff completions for zsh. Save it on your $fpath as _ff, or run:
#   ff completions install zsh
_ff() {
  local -a cmds
  cmds=(@COMMANDS@ --dry-run --start --duration --sync-theme --watch --audio --once --no-loop --volume --speed --static --chafa --fps --fx --game --interact cpu gpu ram memory host kernel uptime shell packages de wm disk battery terminal localip wifi weather font separator colors title)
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
    uninstall) _values 'uninstall' --purge --yes ;;
    rules)     _values 'rules' list add remove test apply on off ;;
    anim)      _values 'anim' list new add import show play render set off remove ;;
    alias)     _values 'alias' list set remove ;;
    log)       _values 'log' list note clear ;;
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
complete -c ff -n '__fish_use_subcommand' -a uninstall -d 'Remove ff'
complete -c ff -n '__fish_seen_subcommand_from uninstall' -a '--purge --yes'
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
complete -c ff -n '__fish_use_subcommand' -a color -d 'Logo colors and themes'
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
complete -c ff -n '__fish_use_subcommand' -a autostart -d 'Run ff when a shell opens'
complete -c ff -n '__fish_use_subcommand' -a watch -d 'Run fastfetch every few seconds'
complete -c ff -n '__fish_use_subcommand' -a snapshot -d 'Export SVG terminal card, ANSI, Markdown, or text'
complete -c ff -n '__fish_use_subcommand' -a snap -d 'Alias for snapshot'
complete -c ff -n '__fish_use_subcommand' -a dotfiles -d 'Export clean git/stow dotfiles folder'
complete -c ff -n '__fish_use_subcommand' -a workspace -d 'Profiles and export menu'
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
complete -c ff -n '__fish_use_subcommand' -a fx -d 'Logo effects'
complete -c ff -n '__fish_use_subcommand' -a toggle-fx -d 'Toggle interactive FX on normal ff'
complete -c ff -n '__fish_use_subcommand' -a style -d 'Theme, modules and frame in one go'
complete -c ff -n '__fish_use_subcommand' -a recipe -d 'Alias for style'
complete -c ff -n '__fish_use_subcommand' -a card -d 'Hardware summary'
complete -c ff -n '__fish_use_subcommand' -a flex -d 'Alias for card'
complete -c ff -n '__fish_use_subcommand' -a clock -d 'Centered big-font digital clock screen'
complete -c ff -n '__fish_use_subcommand' -a copy -d 'Copy fastfetch output to clipboard (OSC 52 fallback)'
complete -c ff -n '__fish_use_subcommand' -a history -d 'Browse old versions of the config'
complete -c ff -n '__fish_use_subcommand' -a tui-theme -d 'Switch TUI accent theme (cyan/lavender/emerald/amber/rose/mono)'
complete -c ff -n '__fish_use_subcommand' -a sync-theme -d 'Auto-extract contrast-checked palette from wallpaper/thumbnail'
complete -c ff -n '__fish_use_subcommand' -a caps -d 'What this terminal can display'
complete -c ff -n '__fish_use_subcommand' -a interact -d 'Click on the output to edit it'
complete -c ff -n '__fish_use_subcommand' -a help -d 'Show help'
complete -c ff -n '__fish_use_subcommand' -a completions -d 'Print or install shell completions'
complete -c ff -n '__fish_use_subcommand' -l watch -d 'Run fastfetch every few seconds'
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
      echo "Usage: ff completions <bash|zsh|fish|install [shell]>"
      echo "  bash     Print a bash completion script (eval it or source it)"
      echo "  zsh      Print a zsh completion script (save as _ff on your fpath)"
      echo "  fish     Print fish completions (source it or save to completions/)"
      echo "  install  Install completions automatically for your shell"
      return 1 ;;
  esac
}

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
uninstall_ff() {
  local purge=0 yes=0 arg="" f="" ans="" bin_dir=""
  for arg in "$@"; do
    case "$arg" in
      --purge) purge=1 ;;
      -y|--yes) yes=1 ;;
      *)
        echo "Usage: ff uninstall [--purge] [--yes]"
        echo "  --purge  Also delete $CONFIG_DIR (config, logos, backups, profiles)"
        echo "  --yes    Don't ask first"
        case "$arg" in -h|--help|help) return 0 ;; esac
        return 1 ;;
    esac
  done

  bin_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  local -a files=()
  # The wrappers are only ours if they mention us: fetch and neofetch could be
  # the real programs.
  for f in ff fetch neofetch; do
    if [ -f "$bin_dir/$f" ] && grep -q 'fastfetch-config' "$bin_dir/$f" 2>/dev/null; then
      files+=("$bin_dir/$f")
    fi
  done
  local data="${XDG_DATA_HOME:-$HOME/.local/share}"
  for f in "$data"/bash-completion/completions/{ff,fetch,neofetch,fastfetch-config} \
           "$data/zsh/site-functions/_ff" \
           "${XDG_CONFIG_HOME:-$HOME/.config}/fish/completions/ff.fish"; do
    if [ -f "$f" ] && grep -q '^# ff completions for' "$f" 2>/dev/null; then
      files+=("$f")
    fi
  done
  files+=("$bin_dir/fastfetch-config")

  echo "This removes:"
  printf '  %s\n' "${files[@]}"
  if [ "$purge" -eq 1 ]; then
    echo "  $CONFIG_DIR (config, logos, backups, profiles)"
  else
    echo "Your config stays in $CONFIG_DIR."
  fi
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Nothing was removed."
    return 0
  fi
  if [ "$yes" -eq 0 ]; then
    printf 'Go ahead? (y/N): '
    { read -r ans </dev/tty; } 2>/dev/null || { echo; err "No terminal to ask on. Use --yes."; return 1; }
    case "$ans" in y|Y|yes) ;; *) echo "Canceled"; return 0 ;; esac
  fi

  manage_autostart off >/dev/null 2>&1 || true
  rm -f "${files[@]}"
  [ "$purge" -eq 1 ] && rm -rf "$CONFIG_DIR"
  ok "Uninstalled."
  echo "~/.local/bin is still on your PATH, since other programs use it too."
  echo "To undo that, delete the line under '# Added by fastfetch-config installer' in your shell rc."
}

_tui_pause() {
  _cursor_show
  echo -n "Press enter..."
  read -r _ </dev/tty 2>/dev/null || true
}

# Module menu
tui_module_studio() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[123]$ ]] || tab=1
  local sel=0 dirty=1 toast="" win=13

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

  local -a mods=() mod_fmts=()
  local -a c_names=() c_state=() c_val=() c_desc=()
  local active_total=0 cat_total=0

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      _heal_os_off
      mods=(); mod_fmts=()
      local raw_map="" mt="" mf="" mi=0 exists_in_c=0 qm="" found=0 val=""
      raw_map=$(jq_read -r '.modules[]? | if type == "string" then [., ""] elif (.type == "custom" and .key == "OS") then ["os", (.format // "")] else [(.type // ""), (.format // .string // .symbol // "")] end | @tsv' "$CONFIG_FILE" 2>/dev/null || true)
      while IFS=$'\t' read -r mt mf; do
        [ -n "$mt" ] && { mods+=("$mt"); mod_fmts+=("$mf"); }
      done <<< "$raw_map"
      active_total=${#mods[@]}

      c_names=("${cat_names[@]}")
      c_desc=("${cat_desc[@]}")
      c_state=(); c_val=()
      for ((mi=0; mi<active_total; mi++)); do
        mt="${mods[$mi]}"
        exists_in_c=0
        for qm in "${c_names[@]}"; do
          [ "$qm" = "$mt" ] && { exists_in_c=1; break; }
        done
        if [ "$exists_in_c" -eq 0 ]; then
          c_names+=("$mt")
          c_desc+=("Custom config module")
        fi
      done
      cat_total=${#c_names[@]}

      for qm in "${c_names[@]}"; do
        found=0; val=""
        for ((mi=0; mi<active_total; mi++)); do
          if [ "${mods[$mi]}" = "$qm" ]; then
            found=1; val="${mod_fmts[$mi]}"; break
          fi
        done
        c_state+=("$found")
        c_val+=("$val")
      done
      dirty=0
    fi

    local total=0
    if [ "$tab" -eq 1 ]; then
      total="$active_total"
    elif [ "$tab" -eq 2 ]; then
      total="$cat_total"
    else
      total=12
    fi
    if [ "$total" -gt 0 ]; then
      [ "$sel" -ge "$total" ] && sel=$((total - 1))
      [ "$sel" -lt 0 ] && sel=0
    else
      sel=0
    fi

    local t1="${C_DIM}  Active Order   ${C_RST}"
    local t2="${C_DIM}  40+ Catalog    ${C_RST}"
    local t3="${C_DIM}  Presets & UI   ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD}▸ Active Order   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_YELLOW_B}${C_BOLD}▸ 40+ Catalog    ${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_GREEN_B}${C_BOLD}▸ Presets & UI   ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}Modules${C_RST}   ${C_DIM}(${active_total} active)${C_RST}"
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" 4  23 "tab:1"
    _hit_add "$tab_row" 24 44 "tab:2"
    _hit_add "$tab_row" 45 68 "tab:3"
    _f_row "   ${t1}  ${t2}  ${t3}"
    _f_sep
    _f_blank

    if [ "$tab" -eq 1 ]; then
      if [ "$active_total" -eq 0 ]; then
        _f_gpad "${C_YELLOW_B}0 active modules - Logo-Only / Media Player mode${C_RST}"
        _f_gpad "${C_DIM}Press [Tab] for 40+ Catalog, [a] Add, [+] Custom, or [0] Defaults${C_RST}"
        local j=0
        for ((j=2; j<win; j++)); do
          _f_gpad ""
        done
      else
        local start=0 end=0 i=0
        if [ "$active_total" -gt "$win" ]; then
          start=$(( sel - win / 2 ))
          [ "$start" -lt 0 ] && start=0
          [ $((start + win)) -gt "$active_total" ] && start=$((active_total - win))
        fi
        end=$(( start + win - 1 ))
        [ "$end" -ge "$active_total" ] && end=$((active_total - 1))
        for ((i=start; i<=end; i++)); do
          local num="" fdisp="" mtxt="${mods[$i]}"
          printf -v num "%2d" $((i + 1))
          [ "${#mtxt}" -gt 18 ] && mtxt="${mtxt:0:15}..."
          local pad_m=$(( 18 - ${#mtxt} ))
          local spm=""
          printf -v spm '%*s' "$pad_m" ""
          if [ -n "${mod_fmts[$i]}" ]; then
            fdisp="${mod_fmts[$i]}"
            [ "${#fdisp}" -gt 30 ] && fdisp="${fdisp:0:27}..."
            fdisp=" -> \"${fdisp}\""
          fi
          _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
          if [ "$i" -eq "$sel" ]; then
            _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}${C_SEL_BG}. ${C_WHITE}${C_BOLD}${mtxt}${C_RST}${C_SEL_BG}${spm}${C_YELLOW_B}${fdisp}${C_RST}"
          else
            _f_gpad " ${C_DIM}${num}.${C_RST} ${mtxt}${spm}${C_YELLOW_B}${fdisp}${C_RST}"
          fi
        done
        local pad_rows=$(( win - (end - start + 1) ))
        local j=0
        for ((j=0; j<pad_rows; j++)); do
          _f_gpad ""
        done
      fi
    elif [ "$tab" -eq 2 ]; then
      local start=0 end=0 i=0
      if [ "$cat_total" -gt "$win" ]; then
        start=$(( sel - win / 2 ))
        [ "$start" -lt 0 ] && start=0
        [ $((start + win)) -gt "$cat_total" ] && start=$((cat_total - win))
      fi
      end=$(( start + win - 1 ))
      [ "$end" -ge "$cat_total" ] && end=$((cat_total - 1))
      for ((i=start; i<=end; i++)); do
        local nm="${c_names[$i]}"
        local st="${c_state[$i]}"
        local vl="${c_val[$i]}"
        local ds="${c_desc[$i]}"
        local mark="${C_DIM}[ ]${C_RST}"
        [ "$st" -eq 1 ] && mark="${C_GREEN_B}[✓]${C_RST}"
        local nmd="$nm"
        [ "${#nmd}" -gt 14 ] && nmd="${nmd:0:11}..."
        local pad_n=$(( 15 - ${#nmd} ))
        [ "$pad_n" -lt 1 ] && pad_n=1
        local sp=""
        printf -v sp '%*s' "$pad_n" ""
        local vdisp=""
        if [ -n "$vl" ] && [ "$st" -eq 1 ]; then
          local vcut="$vl"
          [ "${#vcut}" -gt 38 ] && vcut="${vcut:0:35}..."
          vdisp="${C_YELLOW_B}\"${vcut}\"${C_RST}"
        else
          local dcut="$ds"
          [ "${#dcut}" -gt 40 ] && dcut="${dcut:0:37}..."
          vdisp="${C_DIM}${dcut}${C_RST}"
        fi
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
        if [ "$i" -eq "$sel" ]; then
          _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${mark}${C_SEL_BG} ${C_WHITE}${C_BOLD}${nmd}${C_RST}${C_SEL_BG}${sp}${vdisp}${C_RST}"
        else
          _f_gpad "  ${mark} ${nmd}${sp}${vdisp}"
        fi
      done
    else
      local -a p_keys=("1" "2" "3" "4" "5" "6" "7" "8" "9" "a" "b" "0")
      local -a p_lbls=(
        "Default       (18 modules)"
        "Minimal       (11 modules)"
        "Dev           (editor, shell, terminal, CPU/GPU/RAM)"
        "Laptop        (battery, power, brightness, Wi-Fi/BT)"
        "Compact Nerd  (Nerd Font icons, tight spacing)"
        "Pfetch        (ultra-compact 6 lines)"
        "Neofetch      (classic neofetch layout)"
        "Hardware      (CPU, GPU, Vulkan, disks, power)"
        "Server        (IP, loadavg, procs, users)"
        "Full          (45+ modules)"
        "Logo-Only     (0 modules - media player mode)"
        "Back to Main Menu"
      )
      local -a p_cols=("$C_GREEN_B" "$C_GREEN_B" "$C_CYAN_B" "$C_CYAN_B" "$C_CYAN_B" "$C_GREEN_B" "$C_GREEN_B" "$C_GREEN_B" "$C_GREEN_B" "$C_YELLOW_B" "$C_MAGENTA_B" "$C_RED_B")
      local pi=0
      for ((pi=0; pi<12; pi++)); do
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${pi}"
        if [ "$pi" -eq "$sel" ]; then
          _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${p_cols[$pi]}${p_keys[$pi]})${C_RST}${C_SEL_BG}  ${C_WHITE}${C_BOLD}${p_lbls[$pi]}${C_RST}"
        else
          _f_gpad "  ${p_cols[$pi]}${p_keys[$pi]})${C_RST}  ${p_lbls[$pi]}"
        fi
      done
      _f_blank
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    elif [ "$tab" -eq 1 ]; then
      _frame_add " ${C_DIM}[Enter] Edit  [[/]] Move  [a] Add  [+] Custom  [!] Shell Cmd  [x] Rm  [q] Back${C_RST}"
    elif [ "$tab" -eq 2 ]; then
      _frame_add " ${C_DIM}[Space] Toggle  [Enter] Custom Text  [r] Auto  [c] Clear  [Tab] Presets  [q] Back${C_RST}"
    else
      _frame_add " ${C_DIM}[Enter] Apply Preset  [y] Display & Bars  [v] Preview  [z] Undo  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
          row:*)
            local crow="${_HIT_MATCH#row:}"
            if [ "$tab" -eq 1 ]; then
              if [ "$crow" -eq "$sel" ]; then _KEY="e"; else sel="$crow"; continue; fi
            elif [ "$tab" -eq 2 ]; then
              sel="$crow"; _KEY="SPACE"
            else
              sel="$crow"; _KEY="ENTER"
            fi ;;
        esac
      else
        continue
      fi
    fi

    case "$_KEY" in
      RESIZE) continue ;;
      TAB) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      LEFT|h) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      RIGHT|l) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)     [ "$total" -gt 0 ] && sel=$(( (sel - 1 + total) % total )); continue ;;
      DOWN|j|J|WHEEL_DOWN) [ "$total" -gt 0 ] && sel=$(( (sel + 1) % total )); continue ;;
      PGUP) [ "$total" -gt 0 ] && { sel=$(( sel - win )); [ "$sel" -lt 0 ] && sel=0; }; continue ;;
      PGDN) [ "$total" -gt 0 ] && { sel=$(( sel + win )); [ "$sel" -ge "$total" ] && sel=$((total - 1)); }; continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  [ "$total" -gt 0 ] && sel=$((total - 1)); continue ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H'; continue ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1; continue ;;
      y|Y) tui_display; dirty=1; printf '\033[2J\033[H'; continue ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac

    if [ "$tab" -eq 1 ]; then
      case "$_KEY" in
        "["|u|U|SHIFT_UP)
          if [ "$active_total" -gt 0 ] && [ "$sel" -gt 0 ]; then
            swap_module_idx "$sel" $((sel - 1))
            sel=$((sel - 1))
            dirty=1
          fi ;;
        "]"|d|D|SHIFT_DOWN)
          if [ "$active_total" -gt 0 ] && [ "$sel" -lt $((active_total - 1)) ]; then
            swap_module_idx "$sel" $((sel + 1))
            sel=$((sel + 1))
            dirty=1
          fi ;;
        e|E|ENTER)
          if [ "$active_total" -gt 0 ]; then
            _cursor_show
            local emod="${mods[$sel]}" etxt=""
            if [ "$emod" = "separator" ]; then
              read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Divider string for 'separator' (e.g. '═', '─', '=', 'auto', 'off'): ")" etxt </dev/tty
            elif [ "$emod" = "colors" ]; then
              read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Symbol for 'colors' (block, circle, diamond, triangle, star, auto, off): ")" etxt </dev/tty
            else
              read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Custom text for '${emod}' (or 'auto' to reset, 'off' to remove): ")" etxt </dev/tty
            fi
            if [ -n "$etxt" ]; then
              quick_module_cmd "$emod" "$etxt" >/dev/null 2>&1 || true
              toast="Updated ${emod} -> ${etxt}"
              dirty=1
            fi
            printf '\033[2J\033[H'
          fi ;;
        m|M)
          if [ "$active_total" -gt 0 ]; then
            _cursor_show
            local pmod="${mods[$sel]}" pkey="" pval=""
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} JSON property key for '${pmod}' (e.g. key, format, keyColor): ")" pkey </dev/tty
            if [ -n "$pkey" ]; then
              read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Value for '${pmod}.${pkey}': ")" pval </dev/tty
              if [ -n "$pval" ]; then
                set_module "$pmod" "$pkey" "$pval" >/dev/null 2>&1 || true
                toast="Set ${pmod}.${pkey} = ${pval}"
                dirty=1
              fi
            fi
            printf '\033[2J\033[H'
          fi ;;
        r|R)
          if [ "$active_total" -gt 0 ]; then
            local rmod="${mods[$sel]}"
            reset_module "$rmod" >/dev/null 2>&1 || true
            toast="Reset ${rmod} to auto"
            dirty=1
          fi ;;
        c|C)
          clear_all_modules >/dev/null 2>&1 || true
          toast="Cleared all modules (Logo-Only / YouTube Player mode!)"
          dirty=1 ;;
        0)
          apply_preset default >/dev/null 2>&1 || true
          toast="Restored default modules"
          dirty=1 ;;
        a|A)
          _cursor_show
          local new_m=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Module name to add (e.g. os, title, cpu, colors, battery): ")" new_m </dev/tty
          if [ -n "$new_m" ]; then
            add_module "$new_m" >/dev/null 2>&1 && toast="Added: ${new_m}" || toast="Unknown module: ${new_m}"
            dirty=1
          fi
          printf '\033[2J\033[H' ;;
        "+")
          _cursor_show
          local ck="" cf=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Custom module label (e.g. Quote, Role, Location): ")" ck </dev/tty
          if [ -n "$ck" ]; then
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Display text for '${ck}': ")" cf </dev/tty
            [ -n "$cf" ] && { add_custom_module "$ck" "$cf" >/dev/null 2>&1 || true; toast="Added custom module: ${ck}"; dirty=1; }
          fi
          printf '\033[2J\033[H' ;;
        "!")
          _cursor_show
          local dk="" dcmd=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Dynamic command label (e.g. Git, Docker, Weather): ")" dk </dev/tty
          if [ -n "$dk" ]; then
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Shell command for '${dk}': ")" dcmd </dev/tty
            [ -n "$dcmd" ] && { add_command_module "$dk" "$dcmd" >/dev/null 2>&1 || true; toast="Added dynamic command module: ${dk}"; dirty=1; }
          fi
          printf '\033[2J\033[H' ;;
        x|X|SPACE|BACKSPACE|DELETE)
          if [ "$active_total" -gt 0 ]; then
            local rem="${mods[$sel]}"
            remove_module "$rem" >/dev/null 2>&1 || true
            toast="Removed: ${rem}"
            dirty=1
          fi ;;
      esac
    elif [ "$tab" -eq 2 ]; then
      case "$_KEY" in
        ENTER|e|E)
          _cursor_show
          local em="${c_names[$sel]}" et=""
          if [ "$em" = "break" ]; then
            if [ "${c_state[$sel]}" -eq 1 ]; then
              quick_module_cmd "$em" off >/dev/null 2>&1 || true
              toast="Removed module: ${em}"
            else
              quick_module_cmd "$em" on >/dev/null 2>&1 || true
              toast="Added module: ${em}"
            fi
            dirty=1
          elif [ "$em" = "separator" ]; then
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Divider string for 'separator' (e.g. '═', '─', '=', 'auto', 'off'): ")" et </dev/tty
            [ -n "$et" ] && { quick_module_cmd "$em" "$et" >/dev/null 2>&1 || true; toast="Updated separator -> ${et}"; dirty=1; }
          elif [ "$em" = "colors" ]; then
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Symbol for 'colors' (block, circle, diamond, triangle, star, auto, off): ")" et </dev/tty
            [ -n "$et" ] && { quick_module_cmd "$em" "$et" >/dev/null 2>&1 || true; toast="Updated colors -> ${et}"; dirty=1; }
          else
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Custom text for '${em}' (or 'auto' to reset, 'off' to remove): ")" et </dev/tty
            [ -n "$et" ] && { quick_module_cmd "$em" "$et" >/dev/null 2>&1 || true; toast="Updated ${em} -> ${et}"; dirty=1; }
          fi
          printf '\033[2J\033[H' ;;
        t|T|SPACE)
          local tm="${c_names[$sel]}"
          if [ "${c_state[$sel]}" -eq 1 ]; then
            quick_module_cmd "$tm" off >/dev/null 2>&1 || true
            toast="Removed module: ${tm}"
          else
            quick_module_cmd "$tm" on >/dev/null 2>&1 || true
            toast="Enabled module: ${tm}"
          fi
          dirty=1 ;;
        r|R)
          local rm="${c_names[$sel]}"
          quick_module_cmd "$rm" auto >/dev/null 2>&1 || true
          toast="Reset ${rm} to auto-detect"
          dirty=1 ;;
        x|X|DELETE|BACKSPACE)
          local xm="${c_names[$sel]}"
          quick_module_cmd "$xm" off >/dev/null 2>&1 || true
          toast="Removed module: ${xm}"
          dirty=1 ;;
        c|C)
          clear_all_modules >/dev/null 2>&1 || true
          toast="Cleared all modules (Logo-Only mode)"
          dirty=1 ;;
        d|D|0)
          apply_preset default >/dev/null 2>&1 || true
          toast="Restored default modules"
          dirty=1 ;;
      esac
    else
      case "$_KEY" in
        ENTER)
          case "$sel" in
            0) act="1" ;; 1) act="2" ;; 2) act="3" ;; 3) act="4" ;; 4) act="5" ;;
            5) act="6" ;; 6) act="7" ;; 7) act="8" ;; 8) act="9" ;; 9) act="a" ;;
            10) act="b" ;; 11) act="0" ;;
          esac ;;
        1|2|3|4|5|6|7|8|9|a|A|b|B|0) act="$_KEY" ;;
      esac
      case "$act" in
        1) apply_preset default >/dev/null 2>&1 || true; toast="Applied preset: default"; dirty=1 ;;
        2) apply_preset minimal >/dev/null 2>&1 || true; toast="Applied preset: minimal"; dirty=1 ;;
        3) apply_preset dev >/dev/null 2>&1 || true; toast="Applied preset: dev"; dirty=1 ;;
        4) apply_preset laptop >/dev/null 2>&1 || true; toast="Applied preset: laptop"; dirty=1 ;;
        5) apply_preset compact-nerd >/dev/null 2>&1 || true; toast="Applied preset: compact-nerd"; dirty=1 ;;
        6) apply_preset pfetch >/dev/null 2>&1 || true; toast="Applied preset: pfetch"; dirty=1 ;;
        7) apply_preset neofetch >/dev/null 2>&1 || true; toast="Applied preset: neofetch"; dirty=1 ;;
        8) apply_preset hardware >/dev/null 2>&1 || true; toast="Applied preset: hardware"; dirty=1 ;;
        9) apply_preset server >/dev/null 2>&1 || true; toast="Applied preset: server"; dirty=1 ;;
        a|A) apply_preset full >/dev/null 2>&1 || true; toast="Applied preset: full"; dirty=1 ;;
        b|B) apply_preset logo-only >/dev/null 2>&1 || true; toast="Logo-Only / Media Player mode active"; dirty=1 ;;
        0) _cursor_show; break ;;
      esac
    fi
  done
}

# Workspace menu
tui_workspace_hub() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[123]$ ]] || tab=1
  local sel=0 dirty=1 toast=""
  local -a p_files=()
  local p_total=0

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      mkdir -p "$PROFILES_DIR"
      shopt -s nullglob; p_files=("$PROFILES_DIR"/*.jsonc); shopt -u nullglob
      p_total=${#p_files[@]}
      dirty=0
    fi

    local total=6
    [ "$tab" -eq 1 ] && total="$p_total"
    [ "$tab" -eq 3 ] && total=6
    if [ "$total" -gt 0 ]; then
      [ "$sel" -ge "$total" ] && sel=$((total - 1))
      [ "$sel" -lt 0 ] && sel=0
    else
      sel=0
    fi

    local t1="${C_DIM}  Profiles (${p_total})   ${C_RST}"
    local t2="${C_DIM}  Export & Card  ${C_RST}"
    local t3="${C_DIM}  Shell & Tools  ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD}▸ Profiles (${p_total})   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_GREEN_B}${C_BOLD}▸ Export & Card  ${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_YELLOW_B}${C_BOLD}▸ Shell & Tools  ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}Workspace, Profiles & Portable Export${C_RST}"
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" 4  23 "tab:1"
    _hit_add "$tab_row" 24 44 "tab:2"
    _hit_add "$tab_row" 45 68 "tab:3"
    _f_row "   ${t1}  ${t2}  ${t3}"
    _f_sep
    _f_blank

    if [ "$tab" -eq 1 ]; then
      local win=9
      if [ "$p_total" -eq 0 ]; then
        _f_gpad "${C_DIM}No saved profiles yet.${C_RST}"
        _f_gpad "${C_DIM}Press [s] to save your current config as a named profile.${C_RST}"
        local j=0
        for ((j=2; j<win; j++)); do _f_blank; done
      else
        local start=0 end=0 i=0
        if [ "$p_total" -gt "$win" ]; then
          start=$(( sel - win / 2 ))
          [ "$start" -lt 0 ] && start=0
          [ $((start + win)) -gt "$p_total" ] && start=$((p_total - win))
        fi
        end=$(( start + win - 1 ))
        [ "$end" -ge "$p_total" ] && end=$((p_total - 1))
        for ((i=start; i<=end; i++)); do
          local pn="${p_files[$i]##*/}"; pn="${pn%.jsonc}"
          [ "${#pn}" -gt 48 ] && pn="${pn:0:45}..."
          local num=""
          printf -v num "%2d" $((i + 1))
          _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
          if [ "$i" -eq "$sel" ]; then
            _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}${C_SEL_BG}) ${C_WHITE}${C_BOLD}${pn}${C_RST}"
          else
            _f_gpad " ${C_GREEN_B}${num}${C_RST}) ${pn}"
          fi
        done
        local pad_r=$(( win - (end - start + 1) )) j=0
        for ((j=0; j<pad_r; j++)); do _f_blank; done
      fi
      _f_blank
      _f_sep
      _f_gpad "${C_GREEN_B}s${C_RST}) Save  ${C_CYAN_B}Enter${C_RST}) Load  ${C_YELLOW_B}c${C_RST}) Clone  ${C_YELLOW_B}n${C_RST}) Rename  ${C_CYAN_B}d${C_RST}) Diff  ${C_MAGENTA_B}e${C_RST}) .ffpack  ${C_RED_B}x${C_RST}) Del"
    elif [ "$tab" -eq 2 ]; then
      _f_menu_item 0 "$sel" "1" "Export .ffpack Bundle"   "config + logos + FX + YT presets" "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Import .ffpack / .jsonc" "validated with auto-backup"       "$C_CYAN_B"
      _f_blank
      _f_menu_item 2 "$sel" "3" "Render SVG Card"         "standalone README terminal card"  "$C_MAGENTA_B"
      _f_menu_item 3 "$sel" "4" "Export Markdown / Text"  "clean .md or .txt snapshot"       "$C_CYAN_B"
      _f_blank
      _f_menu_item 4 "$sel" "5" "Export Clean Dotfiles"   "strip local caches to a dir"      "$C_YELLOW_B"
      _f_menu_item 5 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    else
      _f_menu_item 0 "$sel" "1" "Shell Autostart: On"     "runs ff in new shells"  "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Shell Autostart: Off"    "remove startup block cleanly"     "$C_YELLOW_B"
      _f_menu_item 2 "$sel" "3" "Copy Output (Clipboard)" "plain/md via wl-copy/xclip/OSC52" "$C_CYAN_B"
      _f_blank
      _f_menu_item 3 "$sel" "4" "Watch Mode (Sidebar)"    "lightweight auto-refresh loop"    "$C_MAGENTA_B"
      _f_menu_item 4 "$sel" "5" "Direct JSONC Get / Set"  "inspect or patch any dot.path"    "$C_CYAN_B"
      _f_menu_item 5 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Tab] Switch Section  [Enter] Select  [v] Preview  [q/Esc] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
          item:*|row:*)
            local crow="${_HIT_MATCH#*:}"
            if [ "$tab" -eq 1 ]; then
              if [ "$crow" -eq "$sel" ]; then _KEY="ENTER"; else sel="$crow"; continue; fi
            else
              sel="$crow"; _KEY="ENTER"
            fi ;;
        esac
      else
        continue
      fi
    fi

    case "$_KEY" in
      RESIZE) continue ;;
      TAB|RIGHT|l) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB|LEFT|h) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)     [ "$total" -gt 0 ] && sel=$(( (sel - 1 + total) % total )); continue ;;
      DOWN|j|J|WHEEL_DOWN) [ "$total" -gt 0 ] && sel=$(( (sel + 1) % total )); continue ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H'; continue ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac

    if [ "$tab" -eq 1 ]; then
      local cur_pn=""
      if [ "$p_total" -gt 0 ]; then
        cur_pn="${p_files[$sel]##*/}"; cur_pn="${cur_pn%.jsonc}"
      fi
      case "$_KEY" in
        s|S)
          _cursor_show
          local np=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Save current config as profile name: ")" np </dev/tty
          [ -n "$np" ] && { manage_profile save "$np" >/dev/null 2>&1 && toast="Saved profile: $np" || toast="Invalid profile name"; dirty=1; }
          printf '\033[2J\033[H' ;;
        ENTER)
          [ -n "$cur_pn" ] && { manage_profile load "$cur_pn" >/dev/null 2>&1 || true; toast="Loaded profile: ${cur_pn}"; dirty=1; } ;;
        c|C)
          if [ -n "$cur_pn" ]; then
            _cursor_show
            local destp=""
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Clone '${cur_pn}' to new name: ")" destp </dev/tty
            [ -n "$destp" ] && { manage_profile clone "$cur_pn" "$destp" >/dev/null 2>&1 && toast="Cloned ${cur_pn} -> ${destp}" || toast="Clone failed"; dirty=1; }
            printf '\033[2J\033[H'
          fi ;;
        n|N)
          if [ -n "$cur_pn" ]; then
            _cursor_show
            local newp=""
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Rename '${cur_pn}' to: ")" newp </dev/tty
            [ -n "$newp" ] && { manage_profile rename "$cur_pn" "$newp" >/dev/null 2>&1 && toast="Renamed ${cur_pn} -> ${newp}" || toast="Rename failed"; dirty=1; }
            printf '\033[2J\033[H'
          fi ;;
        d|D)
          if [ -n "$cur_pn" ]; then
            _cursor_show; printf '\033[2J\033[H'
            manage_profile diff "$cur_pn" || true
            echo ""; _tui_pause; printf '\033[2J\033[H'
          fi ;;
        e|E)
          if [ -n "$cur_pn" ]; then
            _cursor_show; printf '\033[2J\033[H'
            manage_profile export "$cur_pn" "${cur_pn}.ffpack" || true
            echo ""; _tui_pause; printf '\033[2J\033[H'
          fi ;;
        x|X|DELETE|BACKSPACE)
          if [ -n "$cur_pn" ]; then
            manage_profile delete "$cur_pn" >/dev/null 2>&1 || true
            toast="Deleted profile: ${cur_pn}"; dirty=1
          fi ;;
      esac
    elif [ "$tab" -eq 2 ]; then
      local act=""
      [ "$_KEY" = "ENTER" ] && { [ "$sel" -eq 5 ] && act="0" || act=$((sel + 1)); }
      case "$_KEY" in 1|2|3|4|5|0) act="$_KEY" ;; esac
      case "$act" in
        1)
          _cursor_show; printf '\033[2J\033[H'
          local eout=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Output path (Enter for fastfetch-bundle.ffpack): ")" eout </dev/tty
          export_config "${eout:-fastfetch-bundle.ffpack}" || true
          echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        2)
          _cursor_show; printf '\033[2J\033[H'
          local isrc=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Path or URL to .ffpack or .jsonc: ")" isrc </dev/tty
          [ -n "$isrc" ] && { import_config "$isrc" || true; echo ""; _tui_pause; dirty=1; }
          printf '\033[2J\033[H' ;;
        3)
          _cursor_show; printf '\033[2J\033[H'
          local sout=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} SVG output path (Enter for timestamped .svg): ")" sout </dev/tty
          export_snapshot svg "$sout" || true
          echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        4)
          _cursor_show; printf '\033[2J\033[H'
          local sfmt=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Format (md / txt / ansi): ")" sfmt </dev/tty
          [ -n "$sfmt" ] && { export_snapshot "$sfmt" || true; echo ""; _tui_pause; }
          printf '\033[2J\033[H' ;;
        5)
          _cursor_show; printf '\033[2J\033[H'
          local ddir=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Target dotfiles dir (Enter for ~/dotfiles/fastfetch): ")" ddir </dev/tty
          manage_dotfiles export "${ddir:-$HOME/dotfiles/fastfetch}" || true
          echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        0) _cursor_show; break ;;
      esac
    else
      local act=""
      [ "$_KEY" = "ENTER" ] && { [ "$sel" -eq 5 ] && act="0" || act=$((sel + 1)); }
      case "$_KEY" in 1|2|3|4|5|0) act="$_KEY" ;; esac
      case "$act" in
        1) toast=$(manage_autostart on 2>&1 | head -n 1 || echo "Autostart updated") ;;
        2) toast=$(manage_autostart off 2>&1 | head -n 1 || echo "Autostart removed") ;;
        3) toast=$(copy_snapshot txt 2>&1 | head -n 1 || echo "Copied snapshot to clipboard") ;;
        4)
          _cursor_show
          local wsec=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Refresh interval in seconds (Enter for 2s): ")" wsec </dev/tty
          run_watch_mode "${wsec:-2}"
          _alt_enter; printf '\033[2J\033[H' ;;
        5)
          _cursor_show; printf '\033[2J\033[H'
          local jpath="" jval=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} JSON dot path (e.g. .logo.type or .display.separator): ")" jpath </dev/tty
          if [ -n "$jpath" ]; then
            echo "Current value:"
            get_config_path "$jpath" 2>&1 || true
            echo ""
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} New value (Enter to keep read-only): ")" jval </dev/tty
            [ -n "$jval" ] && set_config_path "$jpath" "$jval" || true
            echo ""; _tui_pause
          fi
          printf '\033[2J\033[H' ;;
        0) _cursor_show; break ;;
      esac
    fi
  done
}

# System menu
tui_system_hub() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[123]$ ]] || tab=1
  local sel=0 dirty=1 toast=""
  local st_logo="" st_img="" st_mcnt="0" st_undo="0" st_redo="0"
  local -a b_files=()
  local b_total=0

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\t' read -r st_logo st_img st_mcnt < <(
        jq_read -r '[
          (if (.logo.source // "") == "" then "auto" else .logo.source end),
          (.logo.type // "auto"),
          ((.modules // []) | length | tostring)
        ] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\tauto\t0'
      )
      st_logo="${st_logo##*/}"
      [ "${#st_logo}" -gt 20 ] && st_logo="${st_logo:0:17}..."
      st_undo=$(_undo_depth)
      st_redo=$(_redo_depth)
      mkdir -p "$BACKUP_DIR"
      shopt -s nullglob; b_files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
      b_total=${#b_files[@]}
      dirty=0
    fi

    local total=7
    [ "$tab" -eq 2 ] && total="$b_total"
    [ "$tab" -eq 3 ] && total=7
    if [ "$total" -gt 0 ]; then
      [ "$sel" -ge "$total" ] && sel=$((total - 1))
      [ "$sel" -lt 0 ] && sel=0
    else
      sel=0
    fi

    local t1="${C_DIM}  Health & Speed ${C_RST}"
    local t2="${C_DIM}  Backups & Cache${C_RST}"
    local t3="${C_DIM}  History & Reset${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD}▸ Health & Speed ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_YELLOW_B}${C_BOLD}▸ Backups & Cache${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_RED_B}${C_BOLD}▸ History & Reset${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}System${C_RST}   ${C_DIM}${VERSION}${C_RST}"
    _f_center "${C_DIM}logo: ${C_WHITE}${st_logo}${C_DIM} (${st_img})  |  mods: ${st_mcnt}  |  undo: ${st_undo}  redo: ${st_redo}${C_RST}"
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" 4  23 "tab:1"
    _hit_add "$tab_row" 24 44 "tab:2"
    _hit_add "$tab_row" 45 68 "tab:3"
    _f_row "   ${t1}  ${t2}  ${t3}"
    _f_sep
    _f_blank

    if [ "$tab" -eq 1 ]; then
      _f_menu_item 0 "$sel" "1" "Config Linter & Score"   "0-100 audit (syntax/caps/dups)" "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Auto-Fix Lint Issues"    "clean JSONC, dups & fallback"   "$C_CYAN_B"
      _f_menu_item 2 "$sel" "3" "Module Latency Profiler" "rank slowest modules in ms"     "$C_MAGENTA_B"
      _f_blank
      _f_menu_item 3 "$sel" "4" "Doctor Diagnostics"      "check dependencies & repair"    "$C_YELLOW_B"
      _f_menu_item 4 "$sel" "5" "Terminal Capabilities"   "Kitty/Sixel/Truecolor matrix"   "$C_CYAN_B"
      _f_menu_item 5 "$sel" "6" "Edit Raw config.jsonc"   "validated with auto-revert"     "$C_GREEN_B"
      _f_menu_item 6 "$sel" "0" "Back to Main Menu"       ""                               "$C_RED_B"
    elif [ "$tab" -eq 2 ]; then
      local win=9
      if [ "$b_total" -eq 0 ]; then
        _f_gpad "${C_DIM}No backups yet - press [c] to create one, or [s] for Cache Overview.${C_RST}"
        local j=0
        for ((j=1; j<win; j++)); do _f_blank; done
      else
        local start=0 end=0 i=0
        if [ "$b_total" -gt "$win" ]; then
          start=$(( sel - win / 2 ))
          [ "$start" -lt 0 ] && start=0
          [ $((start + win)) -gt "$b_total" ] && start=$((b_total - win))
        fi
        end=$(( start + win - 1 ))
        [ "$end" -ge "$b_total" ] && end=$((b_total - 1))
        for ((i=start; i<=end; i++)); do
          local bn="${b_files[$i]##*/}"; bn="${bn%.jsonc}"
          [ "${#bn}" -gt 52 ] && bn="${bn:0:49}..."
          local num=""
          printf -v num "%2d" $((i + 1))
          _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
          if [ "$i" -eq "$sel" ]; then
            _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}${C_SEL_BG}) ${C_WHITE}${C_BOLD}${bn}${C_RST}"
          else
            _f_gpad " ${C_GREEN_B}${num}${C_RST}) ${bn}"
          fi
        done
        local pad_rows=$(( win - (end - start + 1) )) j=0
        for ((j=0; j<pad_rows; j++)); do _f_blank; done
      fi
      _f_blank
      _f_sep
      _f_gpad "${C_GREEN_B}c${C_RST}) Backup  ${C_CYAN_B}Enter${C_RST}) Restore  ${C_CYAN_B}d${C_RST}) Diff  ${C_RED_B}x${C_RST}) Del  ${C_YELLOW_B}s${C_RST}) Cache Info  ${C_MAGENTA_B}p${C_RST}) Prune"
    else
      _f_menu_item 0 "$sel" "1" "Undo Previous Step"      "${st_undo} step(s) in history"    "$C_CYAN_B"
      _f_menu_item 1 "$sel" "2" "Redo Next Step"          "${st_redo} step(s) available"     "$C_GREEN_B"
      _f_menu_item 2 "$sel" "3" "Undo History"       "browse, diff & restore snapshots" "$C_YELLOW_B"
      _f_blank
      _f_menu_item 3 "$sel" "4" "Reset Single Module"     "restore one module to auto"       "$C_YELLOW_B"
      _f_menu_item 4 "$sel" "5" "Reset Default Modules"   "restore 18 default modules"       "$C_YELLOW_B"
      _f_menu_item 5 "$sel" "6" "Factory Reset Config"    "fresh default config.jsonc"       "$C_RED_B"
      _f_menu_item 6 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Tab] Switch Section  [Enter] Run  [z] Undo  [r] Redo  [v] Preview  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
          item:*|row:*)
            local crow="${_HIT_MATCH#*:}"
            if [ "$tab" -eq 2 ]; then
              if [ "$crow" -eq "$sel" ]; then _KEY="ENTER"; else sel="$crow"; continue; fi
            else
              sel="$crow"; _KEY="ENTER"
            fi ;;
        esac
      else
        continue
      fi
    fi

    case "$_KEY" in
      RESIZE) continue ;;
      TAB|RIGHT|l) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB|LEFT|h) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)     [ "$total" -gt 0 ] && sel=$(( (sel - 1 + total) % total )); continue ;;
      DOWN|j|J|WHEEL_DOWN) [ "$total" -gt 0 ] && sel=$(( (sel + 1) % total )); continue ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid previous step"; dirty=1; continue ;;
      r|R) [ "$tab" -ne 2 ] && { redo_last >/dev/null 2>&1 || true; toast="Redid next step"; dirty=1; continue; } ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H'; continue ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac

    if [ "$tab" -eq 1 ]; then
      local act=""
      [ "$_KEY" = "ENTER" ] && { [ "$sel" -eq 6 ] && act="0" || act=$((sel + 1)); }
      case "$_KEY" in 1|2|3|4|5|6|0) act="$_KEY" ;; esac
      case "$act" in
        1) _cursor_show; printf '\033[2J\033[H'; lint_config || true; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        2) _cursor_show; printf '\033[2J\033[H'; lint_config --fix || true; echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
        3) _cursor_show; printf '\033[2J\033[H'; bench_fastfetch --modules || true; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        4) _cursor_show; printf '\033[2J\033[H'; doctor || true; echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
        5) _cursor_show; printf '\033[2J\033[H'; print_term_caps; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        6)
          local was_alt="$_ALT_ACTIVE"
          _alt_leave; _cursor_show
          edit_config || true
          [ "$was_alt" -eq 1 ] && _alt_enter
          dirty=1; printf '\033[2J\033[H' ;;
        0) _cursor_show; break ;;
      esac
    elif [ "$tab" -eq 2 ]; then
      case "$_KEY" in
        c|C)
          _cursor_show
          local bname=""
          read -r -p "Backup name (Enter for timestamp): " bname </dev/tty
          backup_config "$bname" >/dev/null 2>&1 || true
          toast="Backup saved${bname:+: $bname}"; dirty=1
          printf '\033[2J\033[H' ;;
        r|R|ENTER)
          if [ "$b_total" -gt 0 ]; then
            local bn="${b_files[$sel]##*/}"; bn="${bn%.jsonc}"
            restore_config "$bn" >/dev/null 2>&1 || true
            toast="Restored backup: ${bn}"; dirty=1
          fi ;;
        d|D)
          if [ "$b_total" -gt 0 ]; then
            _cursor_show; printf '\033[2J\033[H'
            local bn="${b_files[$sel]##*/}"; bn="${bn%.jsonc}"
            diff_config "$bn" || true; echo ""; _tui_pause; printf '\033[2J\033[H'
          fi ;;
        x|X|DELETE|BACKSPACE)
          if [ "$b_total" -gt 0 ]; then
            local bn="${b_files[$sel]##*/}"; bn="${bn%.jsonc}"
            remove_backup "$bn" >/dev/null 2>&1 || true
            toast="Deleted backup: ${bn}"; dirty=1
          fi ;;
        s|S)
          _cursor_show; printf '\033[2J\033[H'
          manage_cache status || true; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        p|P)
          manage_cache prune >/dev/null 2>&1 || true
          toast="Pruned temporary caches & old backups"; dirty=1 ;;
      esac
    else
      local act=""
      [ "$_KEY" = "ENTER" ] && { [ "$sel" -eq 6 ] && act="0" || act=$((sel + 1)); }
      case "$_KEY" in 1|2|3|4|5|6|0) act="$_KEY" ;; esac
      case "$act" in
        1) undo_last >/dev/null 2>&1 || true; toast="Undid previous step"; dirty=1 ;;
        2) redo_last >/dev/null 2>&1 || true; toast="Redid next step"; dirty=1 ;;
        3) tui_history_browser; dirty=1; printf '\033[2J\033[H' ;;
        4)
          _cursor_show
          local rname=""
          read -r -p "Module name to reset: " rname </dev/tty
          [ -n "$rname" ] && { reset_module "$rname"; dirty=1; _tui_pause; }
          printf '\033[2J\033[H' ;;
        5) apply_preset default >/dev/null 2>&1 || true; toast="Default modules restored"; dirty=1 ;;
        6) _cursor_show; reset_config; dirty=1; _tui_pause; printf '\033[2J\033[H' ;;
        0) _cursor_show; break ;;
      esac
    fi
  done
}

# Display menu
tui_display() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[123]$ ]] || tab=1
  local sel=0 dirty=1 toast=""
  local cur_sep="(default)" cur_kcol="(default)" cur_tcol="(default)" cur_comp="off" cur_bars="off" cur_kw="auto" cur_icons="string" cur_os="auto" cur_fx_disp="off" cur_resp="off"
  local -a recipes=(minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass)
  local -a recipe_desc=(
    "macOS minimal, slate palette, clean spacing"
    "neon cyber gradient, sharp frame, pill bars"
    "Nord ice palette, rounded frame, slim bars"
    "phosphor Matrix green, double border, blocks"
    "Tokyo Night, 12-col aligned keys, slim bars"
    "6-line pfetch ultra-fast, Catppuccin palette"
    "Rose-Pine glass look, dots bars, icon-only"
  )
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\x1f' read -r cur_sep cur_kcol cur_tcol cur_comp cur_bars cur_kw cur_icons < <(jq_read -r '[
        (.display.separator // "(default)"),
        (.display.color.keys // "(default)"),
        (.display.color.title // "(default)"),
        (if .display.disableLinewrap == true then "on" else "off" end),
        (if (.display.percent.type // 0) >= 2 then (.display.bar.char.elapsed // "blocks") else "off" end),
        ((.display.key.width // "auto") | tostring),
        (.display.key.type // "string")
      ] | map(tostring) | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf '(default)\x1f(default)\x1f(default)\x1foff\x1foff\x1fauto\x1fstring')
      cur_os=$(get_osname 2>/dev/null || echo "auto")
      [ "${#cur_os}" -gt 38 ] && cur_os="${cur_os:0:35}..."
      cur_fx_disp="off"
      [ -s "$ACTIVE_FX_FILE" ] && IFS= read -r cur_fx_disp < "$ACTIVE_FX_FILE" 2>/dev/null || cur_fx_disp="off"
      [ -z "$cur_fx_disp" ] && cur_fx_disp="off"
      cur_resp="off"
      [ -f "$CONFIG_DIR/.responsive_mode" ] && cur_resp="on"
      dirty=0
    fi

    local count=10
    [ "$tab" -eq 2 ] && count=7
    [ "$tab" -eq 3 ] && count=8
    [ "$sel" -ge "$count" ] && sel=$((count - 1))

    local t1="${C_DIM}  Layout & Bars   ${C_RST}"
    local t2="${C_DIM}  OS & Header     ${C_RST}"
    local t3="${C_DIM}  Style Recipes   ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_ACC_B}${C_BOLD}▸ Layout & Bars   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_GREEN_B}${C_BOLD}▸ OS & Header     ${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_MAGENTA_B}${C_BOLD}▸ Style Recipes   ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_ACC_B}${C_BOLD}Display, Recipes & OS Header${C_RST}"
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" $((4 + _TUI_LM_W))  $((23 + _TUI_LM_W)) "tab:1"
    _hit_add "$tab_row" $((24 + _TUI_LM_W)) $((44 + _TUI_LM_W)) "tab:2"
    _hit_add "$tab_row" $((45 + _TUI_LM_W)) $((66 + _TUI_LM_W)) "tab:3"
    _f_row "   ${t1}  ${t2}  ${t3}"
    _f_sep
    _f_blank

    if [ "$tab" -eq 1 ]; then
      _f_gpad "${C_DIM}Sep:${C_RST} '${cur_sep}'  ${C_DIM}Bars:${C_RST} ${C_ACC}${cur_bars}${C_RST}  ${C_DIM}KeyW:${C_RST} ${cur_kw}  ${C_DIM}Resp:${C_RST} ${cur_resp}"
      _f_blank
      _f_menu_item 0 "$sel" "1" "Cycle Key Separator"     "currently: '${cur_sep}'"         "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Cycle Progress Bars"     "blocks / line / pill / dots / off" "$C_ACC_B"
      _f_menu_item 2 "$sel" "3" "Cycle Frame Style"       "rounded / sharp / double / min" "$C_ACC_B"
      _f_menu_item 3 "$sel" "4" "Align Key Column Width"  "currently: ${cur_kw}"            "$C_GREEN_B"
      _f_menu_item 4 "$sel" "5" "Cycle Key Icon Style"    "nerd / icon-only / ascii / none" "$C_MAGENTA_B"
      _f_menu_item 5 "$sel" "6" "Key & Title Color"       "keys:${cur_kcol}"                "$C_YELLOW_B"
      _f_menu_item 6 "$sel" "7" "Responsive Auto-Layout"  "narrow panes auto-fit: ${cur_resp}" "$C_GREEN_B"
      _f_menu_item 7 "$sel" "8" "Toggle Compact Mode"     "currently: ${cur_comp}"          "$C_GREEN_B"
      _f_menu_item 8 "$sel" "9" "Startup FX on 'ff'"      "currently: ${cur_fx_disp}"       "$C_ACC_B"
      _f_menu_item 9 "$sel" "0" "Back to Main Menu"       ""                                "$C_RED_B"
    elif [ "$tab" -eq 2 ]; then
      _f_gpad "${C_DIM}Current OS line:${C_RST} ${C_WHITE}${cur_os}${C_RST}"
      _f_blank
      _f_menu_item 0 "$sel" "1" "Set Custom OS Name"      "override OS label cleanly"       "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Roll Random OS Name"     "150+ distros & retro OSes"       "$C_ACC_B"
      _f_menu_item 2 "$sel" "3" "Restore Auto OS"         "detect real system OS"           "$C_GREEN_B"
      _f_menu_item 3 "$sel" "4" "Hide OS Line"            "remove OS row (ff os off)"       "$C_YELLOW_B"
      _f_menu_item 4 "$sel" "5" "Toggle User@Host Title"  "show/hide header & divider"      "$C_YELLOW_B"
      _f_menu_item 5 "$sel" "6" "Logo-Only Mode"          "hide all info rows"              "$C_MAGENTA_B"
      _f_menu_item 6 "$sel" "0" "Back to Main Menu"       ""                                "$C_RED_B"
    else
      _f_gpad "${C_DIM}Theme, preset, frame and bars together (1 undo step)${C_RST}"
      _f_blank
      local ri=0
      for ((ri=0; ri<${#recipes[@]}; ri++)); do
        _f_menu_item "$ri" "$sel" "$((ri + 1))" "${recipes[$ri]}" "${recipe_desc[$ri]}" "$C_ACC_B"
      done
      _f_menu_item 7 "$sel" "0" "Back to Main Menu" "" "$C_RED_B"
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Tab] Switch Tab  [Enter] Apply  [r] Reset Display  [v] Preview  [z] Undo  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
          item:*) sel="${_HIT_MATCH#item:}"; _KEY="ENTER" ;;
        esac
      else
        continue
      fi
    fi

    case "$_KEY" in
      RESIZE) continue ;;
      TAB|RIGHT|l) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB|LEFT|h) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H'; continue ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1; continue ;;
      r|R) manage_display reset >/dev/null 2>&1 || true; toast="Display overrides reset"; dirty=1; continue ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac

    local act=""
    if [ "$_KEY" = "ENTER" ]; then
      [ "$sel" -eq $((count - 1)) ] && act="0" || act=$((sel + 1))
    else
      act="$_KEY"
    fi

    if [ "$tab" -eq 1 ]; then
      case "$act" in
        1)
          local next_sep=" -> "
          case "$cur_sep" in
            "(default)"|": ") next_sep=" -> " ;;
            " -> ")           next_sep=" :: " ;;
            " :: ")           next_sep=" │ " ;;
            " │ "|" | ")      next_sep=" > " ;;
            *)                next_sep=": " ;;
          esac
          manage_display separator "$next_sep" >/dev/null 2>&1 || true
          toast="Separator -> '${next_sep}'"; dirty=1 ;;
        2)
          local nbar="blocks"
          case "$cur_bars" in
            off) nbar="blocks" ;;
            "█") nbar="line" ;;
            "━") nbar="pill" ;;
            "▰") nbar="dots" ;;
            *)   nbar="off" ;;
          esac
          manage_display bars "$nbar" >/dev/null 2>&1 || true
          toast="Progress bars: ${nbar}"; dirty=1 ;;
        3)
          local nfr="rounded"
          case "$cur_sep" in
            " │ ") nfr="sharp" ;;
            " ┃ ") nfr="double" ;;
            " ║ ") nfr="minimal" ;;
            "  ")  nfr="none" ;;
            *)     nfr="rounded" ;;
          esac
          manage_display frame "$nfr" >/dev/null 2>&1 || true
          toast="Frame style: ${nfr}"; dirty=1 ;;
        4)
          local nkw="12"
          case "$cur_kw" in
            auto) nkw="10" ;;
            10)   nkw="12" ;;
            12)   nkw="14" ;;
            14)   nkw="16" ;;
            *)    nkw="auto" ;;
          esac
          manage_display keywidth "$nkw" >/dev/null 2>&1 || true
          toast="Key column width: ${nkw}"; dirty=1 ;;
        5)
          local nic="nerd"
          case "$cur_icons" in
            string) nic="nerd" ;;
            both)   nic="icon-only" ;;
            icon)   nic="none" ;;
            *)      nic="ascii" ;;
          esac
          manage_display icons "$nic" >/dev/null 2>&1 || true
          toast="Key icons: ${nic}"; dirty=1 ;;
        6)
          _cursor_show
          local kcol="" tcol=""
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Key color (blue, cyan, #7AA2F7, or 'reset'): ")" kcol </dev/tty
          if [ -n "$kcol" ]; then
            [ "$kcol" != "reset" ] && [ "$kcol" != "auto" ] && read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Title color (Enter for same): ")" tcol </dev/tty
            manage_display color "$kcol" "${tcol:-$kcol}" >/dev/null 2>&1 || true
            toast="Updated display colors"; dirty=1
          fi
          printf '\033[2J\033[H' ;;
        7)
          manage_display responsive toggle >/dev/null 2>&1 || true
          [ -f "$CONFIG_DIR/.responsive_mode" ] && toast="Responsive auto-layout: ON" || toast="Responsive auto-layout: OFF"
          dirty=1 ;;
        8)
          local ncomp="on"
          [ "$cur_comp" = "on" ] && ncomp="off"
          manage_display compact "$ncomp" >/dev/null 2>&1 || true
          toast="Compact mode: ${ncomp}"; dirty=1 ;;
        9)
          toast=$(run_ff_fx toggle 2>/dev/null | head -n 1 || echo "Toggled startup FX"); dirty=1 ;;
        0) _cursor_show; break ;;
      esac
    elif [ "$tab" -eq 2 ]; then
      case "$act" in
        1)
          _cursor_show
          local name=""
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} OS name (or 'auto' / 'off'): ")" name </dev/tty
          [ -n "$name" ] && { set_osname "$name" >/dev/null 2>&1 || true; toast="OS updated"; dirty=1; }
          printf '\033[2J\033[H' ;;
        2) toast=$(set_osname_random 2>&1 | head -n 1 || echo "Rolled OS name"); dirty=1 ;;
        3) set_osname auto >/dev/null 2>&1 || true; toast="OS restored to auto"; dirty=1 ;;
        4) set_osname off >/dev/null 2>&1 || true; toast="OS line hidden"; dirty=1 ;;
        5)
          if [ "$(module_exists title)" -gt 0 ]; then
            remove_module title >/dev/null 2>&1 || true
            toast="Removed User@Host title"
          else
            add_module title >/dev/null 2>&1 || true
            toast="Restored User@Host title"
          fi
          dirty=1 ;;
        6) clear_all_modules >/dev/null 2>&1 || true; toast="Logo-Only mode active"; dirty=1 ;;
        0) _cursor_show; break ;;
      esac
    else
      case "$act" in
        1|2|3|4|5|6|7)
          local rname="${recipes[$((act - 1))]}"
          apply_style_recipe "$rname" >/dev/null 2>&1 || true
          toast="Applied style recipe: ${rname} (press [v] to preview)"; dirty=1 ;;
        0) _cursor_show; break ;;
      esac
    fi
  done
}

# Logo menu
tui_logo() {
  local sel=0 count=11 dirty=1 toast=""
  local ltype="auto" lsrc="auto" lpos="left" cur_img="disabled" cap_proto="ansi"
  _detect_term_caps 0 0 2>/dev/null || true
  cap_proto="${CAP_PROTO:-ansi}"

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\t' read -r ltype lsrc lpos < <(jq_read -r '[.logo.type // "auto", (if (.logo.source // "") == "" then "auto" else .logo.source end), .logo.position // "left"] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\tauto\tleft')
      cur_img=$(get_image 2>/dev/null || echo "disabled")
      dirty=0
    fi
    local ldisp="${lsrc##*/}"
    [ "${#ldisp}" -gt 24 ] && ldisp="${ldisp:0:21}..."

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_ACC_B}${C_BOLD}Logo${C_RST}"
    _f_center "${C_DIM}logo: ${C_WHITE}${ldisp}${C_DIM} (${ltype}, ${lpos})  ·  caps: ${C_ACC}${cap_proto}${C_RST}"
    _f_blank
    _f_sep
    _f_blank
    _f_menu_item 0  "$sel" "1" "Logo Gallery"            "browse built-in & custom art"     "$C_ACC_B"
    _f_menu_item 1  "$sel" "2" "Set Logo / Image / URL"  "name, file, GIF, video, or YT"    "$C_GREEN_B"
    _f_menu_item 2  "$sel" "3" "Image -> ASCII / Blocks" "convert PNG/JPG to portable .txt" "$C_MAGENTA_B"
    _f_menu_item 3  "$sel" "4" "Fetch URL / GitHub"      "gh:username or direct image URL"  "$C_ACC_B"
    _f_blank
    _f_menu_item 4  "$sel" "5" "Play Animated Preview"   "GIF/video in logo viewport"       "$C_MAGENTA_B"
    _f_menu_item 5  "$sel" "6" "Cycle Image Renderer"    "Auto / Kitty / Chafa / Raw"       "$C_YELLOW_B"
    _f_menu_item 6  "$sel" "7" "Resize, Fit & Presets"   "width, WxH, compact/banner/pad"   "$C_GREEN_B"
    _f_menu_item 7  "$sel" "8" "Position & Padding"      "left / top / right + margins"     "$C_GREEN_B"
    _f_blank
    _f_menu_item 8  "$sel" "9" "Roll Random Logo"        "instant random built-in logo"     "$C_ACC_B"
    _f_menu_item 9  "$sel" "r" "Reset to Auto OS Logo"   "clear custom overrides"           "$C_YELLOW_B"
    _f_menu_item 10 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Enter] Select  [v] Preview  [z] Undo  [0/q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    local -a logo_keys=("1" "2" "3" "4" "5" "6" "7" "8" "9" "r" "0")
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; act="${logo_keys[$sel]}" ;;
          esac
        else
          continue
        fi ;;
      ENTER) act="${logo_keys[$sel]}" ;;
      v|V|z|Z|r|R|1|2|3|4|5|6|7|8|9|0|q|Q) act="$_KEY" ;;
      MOUSE_RIGHT|ESC) _cursor_show; break ;;
      *) continue ;;
    esac

    case "$act" in
      1) gallery; dirty=1; printf '\033[2J\033[H' ;;
      2)
        _cursor_show
        local name="" resolved=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Logo name, file/GIF/video path, YouTube URL, or 'none': ")" name </dev/tty
        if [ -n "$name" ]; then
          if [[ "$name" =~ ^https?:// ]] && [[ "$name" == *"youtu"* ]]; then
            set_youtube_logo "$name" || true
          elif resolved=$(_resolve_logo_file "$name" 1 2>/dev/null); then
            set_logo "$resolved"
          else
            set_logo "$name"
          fi
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      3)
        _cursor_show
        local img_p="" img_w="" img_st=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Image path (PNG/JPG/WebP): ")" img_p </dev/tty
        if [ -n "$img_p" ]; then
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Width in cols (Enter for 34): ")" img_w </dev/tty
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Style (blocks / braille / ascii, Enter for blocks): ")" img_st </dev/tty
          convert_logo_ascii "$img_p" "${img_w:-34}" "${img_st:-blocks}" || true
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        local fspec="" fasc=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} GitHub (gh:username) or https:// image URL: ")" fspec </dev/tty
        if [ -n "$fspec" ]; then
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Convert to portable ANSI blocks? (y/N): ")" fasc </dev/tty
          if [[ "${fasc,,}" == y* ]]; then
            fetch_remote_logo "$fspec" --ascii || true
          else
            fetch_remote_logo "$fspec" || true
          fi
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      5)
        _cursor_show; printf '\033[2J\033[H'
        play_gif_fetch || true
        echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      6)
        case "$ltype" in
          auto|builtin|file|none)
            if in_kitty; then set_kitty on >/dev/null 2>&1 || true; toast="Renderer: Kitty native"
            else set_chafa on >/dev/null 2>&1 || true; toast="Renderer: Chafa"; fi ;;
          kitty|kitty-direct|kitty-icat)
            set_chafa on >/dev/null 2>&1 || true; toast="Renderer: Chafa" ;;
          chafa)
            set_chafa raw >/dev/null 2>&1 || true; toast="Renderer: Chafa Raw" ;;
          *)
            set_chafa off >/dev/null 2>&1 || true; toast="Renderer: Auto / ASCII" ;;
        esac
        dirty=1 ;;
      7)
        _cursor_show
        local sz=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Width (32), WxH (36x18), preset (compact/balanced/cinematic/banner), or Enter=fit: ")" sz </dev/tty
        case "$sz" in
          "") set_logo_fit ;;
          compact|balanced|cinematic|banner) set_logo_preset "$sz" ;;
          *)
            if is_numeric "$sz"; then logo_width "$sz"; else set_logo_size "$sz"; fi ;;
        esac
        dirty=1; _tui_pause; printf '\033[2J\033[H' ;;
      8)
        _cursor_show
        local pos="" p1="" p2="" p3=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Position (left / top / right, Enter to keep '${lpos}'): ")" pos </dev/tty
        [ -n "$pos" ] && { set_logo_position "$pos" || true; dirty=1; }
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Padding (e.g. '4', '1 4 2', 'reset', or Enter to skip): ")" p1 p2 p3 </dev/tty
        [ -n "$p1" ] && { set_logo_padding "$p1" "$p2" "$p3" || true; dirty=1; }
        toast="Updated position/padding"; printf '\033[2J\033[H' ;;
      9)
        local picked=""
        picked=$(set_random_logo 2>&1 | head -n 1 || true)
        toast="${picked:-Rolled random logo}"; dirty=1 ;;
      r|R)
        set_logo "auto" >/dev/null 2>&1 || true
        toast="Logo reset to auto-detect"; dirty=1 ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1 ;;
      0|q|Q) _cursor_show; break ;;
    esac
  done
}

# Color menu
tui_colors() {
  local -a themes=() swatches=() pre_sw=() pre_pad=()
  local _tn="" _tc="" _c="" _sw="" _pad=""
  while IFS=$'\t' read -r _tn _tc; do
    [ -z "$_tn" ] && continue
    themes+=("$_tn")
    swatches+=("$_tc")
    _sw=""
    for _c in $_tc; do _sw+="$(_hex_swatch "$_c") "; done
    pre_sw+=("$_sw")
    local plen=$((16 - ${#_tn}))
    [ "$plen" -lt 1 ] && plen=1
    printf -v _pad '%*s' "$plen" ""
    pre_pad+=("$_pad")
  done < <(_theme_registry)

  local sel=0 count=${#themes[@]} win=10 dirty=1 toast=""
  local cur_slots="(default palette)" cur_dcol="auto"

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      local cols="" line="" sw_acc="" scnt=0
      cols=$(get_colors 2>/dev/null || true)
      if [ -n "$cols" ]; then
        while IFS= read -r line; do
          local snum="${line%%:*}" sval="${line#*: }"
          sw_acc+="${snum}:$(_hex_swatch "$sval") "
          scnt=$((scnt + 1))
          [ "$scnt" -ge 5 ] && break
        done <<< "$cols"
        cur_slots="$sw_acc"
      else
        cur_slots="${C_DIM}(default logo palette)${C_RST}"
      fi
      cur_dcol=$(jq_read -r '.display.color.keys // "auto"' "$CONFIG_FILE" 2>/dev/null || echo "auto")
      [ "${#cur_dcol}" -gt 14 ] && cur_dcol="${cur_dcol:0:11}..."
      dirty=0
    fi

    local start=0 end=0 i=0
    if [ "$count" -gt "$win" ]; then
      start=$(( sel - win / 2 ))
      [ "$start" -lt 0 ] && start=0
      [ $((start + win)) -gt "$count" ] && start=$((count - win))
    fi
    end=$(( start + win - 1 ))
    [ "$end" -ge "$count" ] && end=$((count - 1))

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}Colors & Themes${C_RST}   ${C_DIM}(${count} themes, $((sel + 1))/${count})${C_RST}"
    _f_center "${C_DIM}Slots:${C_RST} ${cur_slots}  ${C_DIM}Keys:${C_RST} ${C_CYAN}${cur_dcol}${C_RST}"
    _f_blank
    _f_sep
    _f_blank
    for ((i=start; i<=end; i++)); do
      _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
      if [ "$i" -eq "$sel" ]; then
        _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${C_WHITE}${C_BOLD}${themes[$i]}${C_RST}${C_SEL_BG}${pre_pad[$i]} ${pre_sw[$i]}${C_RST}"
      else
        _f_gpad "  ${themes[$i]}${pre_pad[$i]} ${pre_sw[$i]}"
      fi
    done
    _f_blank
    _f_sep
    local ar1="$_FRAME_ROW"
    _hit_add "$ar1" $((4 + _TUI_LM_W))  $((24 + _TUI_LM_W)) "act:g"
    _hit_add "$ar1" $((25 + _TUI_LM_W)) $((46 + _TUI_LM_W)) "act:w"
    _hit_add "$ar1" $((47 + _TUI_LM_W)) $((66 + _TUI_LM_W)) "act:a"
    _f_gpad "${C_MAGENTA_B}g${C_RST}) RGB Gradient     ${C_ACC_B}w${C_RST}) Sync Wallpaper     ${C_GREEN_B}a${C_RST}) WCAG Contrast Fix"
    local ar2="$_FRAME_ROW"
    _hit_add "$ar2" $((4 + _TUI_LM_W))  $((24 + _TUI_LM_W)) "act:s"
    _hit_add "$ar2" $((25 + _TUI_LM_W)) $((46 + _TUI_LM_W)) "act:c"
    _hit_add "$ar2" $((47 + _TUI_LM_W)) $((66 + _TUI_LM_W)) "act:0"
    _f_gpad "${C_GREEN_B}s${C_RST}) Edit Slot 1-9    ${C_YELLOW_B}c${C_RST}) Key Color          ${C_RED_B}0${C_RST}) Reset Palette"
    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Enter] Apply  [r] Random  [/] Search 175+  [v] Preview  [z] Undo  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          row:*) sel="${_HIT_MATCH#row:}"; _KEY="ENTER" ;;
          act:*) _KEY="${_HIT_MATCH#act:}" ;;
        esac
      else
        continue
      fi
    fi
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )) ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )) ;;
      HOME) sel=0 ;;
      END|G)  sel=$((count - 1)) ;;
      g)
        _cursor_show
        local gspec="" g1="" g2=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Gradient preset (cyber/aurora/ember/mint/vapor/gold/ocean/sunset) or 'hex1 hex2': ")" gspec </dev/tty
        if [ -n "$gspec" ]; then
          read -r g1 g2 <<< "$gspec"
          apply_color_gradient "$g1" "$g2" >/dev/null 2>&1 && toast="Applied RGB gradient: ${gspec}" || toast="Invalid gradient input"
          dirty=1
        fi
        printf '\033[2J\033[H' ;;
      ENTER)
        apply_color_theme "${themes[$sel]}" >/dev/null 2>&1 || true
        toast="Applied theme: ${themes[$sel]} (+ synced 3D FX accents)"
        dirty=1 ;;
      w|W)
        _cursor_show; printf '\033[2J\033[H'
        sync_theme auto || true
        echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      a|A)
        _cursor_show; printf '\033[2J\033[H'
        audit_colors --fix || true
        echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      c|C)
        _cursor_show
        local dc=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Display key/title color (name, hex, or 'reset'): ")" dc </dev/tty
        [ -n "$dc" ] && { manage_display color "$dc" >/dev/null 2>&1 && toast="Key/title color -> ${dc}" || toast="Unknown color: ${dc}"; dirty=1; }
        printf '\033[2J\033[H' ;;
      s|S|1|2|3|4|5|6|7|8|9)
        _cursor_show
        local slot="" color=""
        if [[ "$_KEY" =~ ^[1-9]$ ]]; then slot="$_KEY"
        else read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Color slot (1-9): ")" slot </dev/tty; fi
        if [ -n "$slot" ] && [ "$slot" != "q" ]; then
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Color for slot ${slot} (name, hex, or ANSI): ")" color </dev/tty
          [ -n "$color" ] && { set_color "$slot" "$color" >/dev/null 2>&1 && toast="Slot ${slot} -> ${color}" || toast="Can't use '${color}' for slot ${slot}"; dirty=1; }
        fi
        printf '\033[2J\033[H' ;;
      "/")
        _cursor_show
        local term=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Search 175+ color names: ")" term </dev/tty
        [ -n "$term" ] && { search_colors "$term"; _tui_pause; }
        printf '\033[2J\033[H' ;;
      r|R)
        sel=$(( RANDOM % count ))
        apply_color_theme "${themes[$sel]}" >/dev/null 2>&1 || true
        toast="Rolled theme: ${themes[$sel]}"; dirty=1 ;;
      0) reset_colors >/dev/null 2>&1 || true; toast="Cleared logo color overrides"; dirty=1 ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1 ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac
  done
}

# Live preview
tui_live_preview() {
  local -a preview_themes=()
  local _tn=""
  while IFS=$'\t' read -r _tn _; do
    [ -n "$_tn" ] && preview_themes+=("$_tn")
  done < <(_theme_registry)
  [ "${#preview_themes[@]}" -eq 0 ] && preview_themes=(nord catppuccin dracula gruvbox tokyonight rosepine)
  local -a pv_recipes=(minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass)
  local -a pv_frames=(rounded sharp double minimal none)
  local -a pv_bars=(blocks line pill dots off)
  local pt_idx=0 pr_idx=0 pf_idx=0 pb_idx=0 status_msg=""
  while true; do
    _cursor_hide
    printf '\033[2J\033[H'
    in_kitty && printf '\033_Ga=d,d=A\033\\' || true
    _frame_begin
    _f_top
    if [ -n "$status_msg" ]; then
      _f_center "${C_ACC_B}${C_BOLD}Live Fastfetch Preview${C_RST}   ${C_GREEN_B}${status_msg}${C_RST}"
    else
      _f_center "${C_ACC_B}${C_BOLD}Live Fastfetch Preview${C_RST}"
    fi
    _f_bot
    _frame_flush
    echo ""
    local pv_is_anim=0
    if command -v fastfetch &>/dev/null; then
      auto_logo_mode
      local pv_t="" pv_src="" pv_rsrc="" pv_eff="" pv_play="" pv_mode="auto" pv_dims="" pv_ax="" pv_v1="" pv_v2=""
      IFS=$'\t' read -r pv_t pv_src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\t')
      [ -n "$pv_src" ] && pv_rsrc=$(_resolve_logo_file "$pv_src" 1 2>/dev/null || true)
      [ -n "$pv_rsrc" ] && pv_src="$pv_rsrc"
      pv_eff="${FF_RUNTIME_LOGO_TYPE:-$pv_t}"
      local -a pv_extra=()
      if is_image_type "$pv_eff" && [ -n "$pv_src" ] && [ -f "$pv_src" ]; then
        if is_video_ext "$pv_src" || _is_animated_media "$pv_src"; then
          pv_is_anim=1
        fi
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
    if [ "$pv_is_anim" -eq 1 ]; then
      echo -e "  ${C_GREEN_B}[a] Audio  [p] Animate${C_RST}  ${C_DIM}[e] Recipe  [c] Theme  [f] Frame  [d] Bars  [y] Copy  [s] SVG  [z] Undo  [q] Back${C_RST}"
    else
      echo -e "  ${C_DIM}[e] Recipe  [c] Theme  [f] Frame  [d] Bars  [x] Shuffle  [l] Logo  [y] Copy  [s] SVG  [z] Undo  [q] Back${C_RST}"
    fi

    _read_key
    status_msg=""
    case "$_KEY" in
      RESIZE|r|R) continue ;;
      a|A)
        _cursor_show; printf '\033[2J\033[H'
        local prev_int=""
        prev_int=$(trap -p INT 2>/dev/null || true)
        trap ':' INT
        auto_logo_mode
        auto_fit_and_run --audio || true
        if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        echo ""; _tui_pause ;;
      p|P)
        _cursor_show; printf '\033[2J\033[H'
        local prev_int=""
        prev_int=$(trap -p INT 2>/dev/null || true)
        trap ':' INT
        auto_logo_mode
        auto_fit_and_run || true
        if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        echo ""; _tui_pause ;;
      e|E)
        local rcp="${pv_recipes[$pr_idx]}"
        apply_style_recipe "$rcp" >/dev/null 2>&1 || true
        pr_idx=$(( (pr_idx + 1) % ${#pv_recipes[@]} ))
        status_msg="(recipe: ${rcp})" ;;
      f|F)
        local frm="${pv_frames[$pf_idx]}"
        manage_display frame "$frm" >/dev/null 2>&1 || true
        pf_idx=$(( (pf_idx + 1) % ${#pv_frames[@]} ))
        status_msg="(frame: ${frm})" ;;
      d|D)
        local br="${pv_bars[$pb_idx]}"
        manage_display bars "$br" >/dev/null 2>&1 || true
        pb_idx=$(( (pb_idx + 1) % ${#pv_bars[@]} ))
        status_msg="(bars: ${br})" ;;
      y|Y)
        copy_snapshot txt >/dev/null 2>&1 && status_msg="(copied to clipboard)" || status_msg="(clipboard unavailable)" ;;
      s|S)
        local svg_out="fastfetch-card-$(date +%Y%m%d-%H%M%S).svg"
        export_snapshot svg "$svg_out" >/dev/null 2>&1 && status_msg="(saved ${svg_out})" || status_msg="(svg failed)" ;;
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
      MOUSE_RIGHT|q|Q|ESC|ENTER)
        in_kitty && printf '\033_Ga=d,d=A\033\\' || true
        _cursor_show; break ;;
    esac
  done
}

# Quick tools menu
tui_quick_tools() {
  local sel=0 count=6 toast=""
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_ACC_B}${C_BOLD}Quick Tools${C_RST}"
    _f_blank
    _f_sep
    _f_blank
    _f_menu_item 0 "$sel" "1" "Spec Card"       "live CPU/RAM/Disk bars + palette" "$C_ACC_B"
    _f_menu_item 1 "$sel" "2" "Big-Font Digital Clock"  "clean centered clock + sys strip" "$C_MAGENTA_B"
    _f_menu_item 2 "$sel" "3" "Copy Snapshot (Plain)"   "clipboard via wl-copy/xclip/OSC52" "$C_GREEN_B"
    _f_menu_item 3 "$sel" "4" "Copy Snapshot (Markdown)" "fenced code block for GitHub/chat" "$C_GREEN_B"
    _f_menu_item 4 "$sel" "5" "Watch Mode (2s Sidebar)" "refreshes every 2 seconds"   "$C_YELLOW_B"
    _f_menu_item 5 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Enter/Click] Launch   [q/Esc] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; [ "$sel" -eq 5 ] && act="0" || act=$((sel + 1)) ;;
          esac
        else
          continue
        fi ;;
      ENTER) [ "$sel" -eq 5 ] && act="0" || act=$((sel + 1)) ;;
      1|2|3|4|5|0|q|Q) act="$_KEY" ;;
      MOUSE_RIGHT|ESC) _cursor_show; break ;;
      *) continue ;;
    esac

    case "$act" in
      1) _cursor_show; printf '\033[2J\033[H'; show_spec_card || true; _tui_pause; printf '\033[2J\033[H' ;;
      2) run_clock_mode; _alt_enter; printf '\033[2J\033[H' ;;
      3) toast=$(copy_snapshot txt 2>&1 | head -n 1 || echo "Copied plain snapshot") ;;
      4) toast=$(copy_snapshot md 2>&1 | head -n 1 || echo "Copied Markdown snapshot") ;;
      5) run_watch_mode 2; _alt_enter; printf '\033[2J\033[H' ;;
      0|q|Q) _cursor_show; break ;;
    esac
  done
}

# fetch and neofetch menu
tui_other_fetchers() {
  local sel=0 count=6 toast=""
  local has_fetch="" has_nf=""
  has_fetch=$(_find_real_bin fetch 2>/dev/null || true)
  has_nf=$(_find_real_bin neofetch 2>/dev/null || true)
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    local f_st="${C_YELLOW_B}not installed${C_RST}"
    [ -n "$has_fetch" ] && f_st="${C_GREEN_B}installed${C_RST}"
    local n_st="${C_YELLOW_B}fallback mode${C_RST}"
    [ -n "$has_nf" ] && n_st="${C_GREEN_B}installed${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}Fetch (3D) & Neofetch Managers${C_RST}"
    _f_center "${C_DIM}fetch (areofyl): ${f_st}${C_RST}  ${C_DIM}·  neofetch: ${n_st}${C_RST}"
    _f_blank
    _f_sep
    _f_blank
    _f_item 0 "$sel" "1" "Fetch 3D Spinning Logo Gallery" 3
    _f_item 1 "$sel" "2" "Fetch 3D Config Manager (~/.config/fetch/config)" 3
    _f_item 2 "$sel" "3" "Neofetch Logo Gallery (~/.config/neofetch)" 2
    _f_item 3 "$sel" "4" "Neofetch Config Manager (~/.config/neofetch/config.conf)" 2
    _f_item 4 "$sel" "5" "Import Neofetch config.conf into Fastfetch (ff)"
    _f_blank
    _f_item 5 "$sel" "6" "Back" 1
    _f_blank
    _f_bot
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Enter/Click] Select   [↑/↓] Move   [1-6] Jump   [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; act=$((sel + 1)) ;;
          esac
        else
          continue
        fi ;;
      ENTER) act=$((sel + 1)) ;;
      1|2|3|4|5|6|q|Q) act="$_KEY" ;;
      MOUSE_RIGHT|ESC) _cursor_show; break ;;
      *) continue ;;
    esac
    case "$act" in
      1) fetch_gallery; printf '\033[2J\033[H' ;;
      2) tui_fetch; printf '\033[2J\033[H' ;;
      3) nf_gallery; printf '\033[2J\033[H' ;;
      4) tui_neofetch; printf '\033[2J\033[H' ;;
      5) _cursor_show; printf '\033[2J\033[H'; import_neofetch_config "$NF_CFG_FILE" || true; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
      6|q|Q) _cursor_show; break ;;
    esac
  done
}

# Effects and games menu
tui_fx_studio() {
  local tab="${1:-1}" sel=0 toast="" own_alt=0
  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi
  local -a fx_names=(hand 3d gravity vortex laser chomp fireworks pulse matrix rainbow glitch fire wave)
  local -a game_names=(doom snake breakout tetris invaders pong 2048 flappy life)

  while true; do
    _cursor_hide
    local cur_fx="off"
    [ -s "$ACTIVE_FX_FILE" ] && cur_fx=$(cat "$ACTIVE_FX_FILE" 2>/dev/null || echo "off")
    [ "${#cur_fx}" -gt 16 ] && cur_fx="${cur_fx:0:13}..."

    local t1="${C_DIM}   Interactive FX   ${C_RST}"
    local t2="${C_DIM}   Arcade Games     ${C_RST}"
    local t3="${C_DIM}   Sandbox & Init   ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD} ▸ Interactive FX   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_YELLOW_B}${C_BOLD} ▸ Arcade Games     ${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_GREEN_B}${C_BOLD} ▸ Sandbox & Init   ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_MAGENTA_B}${C_BOLD}Effects & Games${C_RST}"
    if [ "$cur_fx" != "off" ] && [ "$cur_fx" != "none" ]; then
      _f_center "${C_DIM}FX on 'ff': ${C_GREEN_B}ON (${cur_fx})${C_DIM}   ·   [t] Toggle   [Tab] Switch Tab${C_RST}"
    else
      _f_center "${C_DIM}FX on 'ff': ${C_YELLOW_B}OFF${C_DIM}   ·   [t] Toggle   [Tab] Switch Tab${C_RST}"
    fi
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" 4  24 "tab:1"
    _hit_add "$tab_row" 25 45 "tab:2"
    _hit_add "$tab_row" 46 68 "tab:3"
    _f_row "  ${t1} ${t2} ${t3}"
    _f_sep
    _f_blank

    if [ "$tab" -eq 1 ]; then
      [ "$sel" -ge 14 ] && sel=0
      _f_2col_box "$sel" 0 "1" "Hand Grabber FX"   7  "8" "Pulse Telemetry"   "$C_GREEN_B" "$C_CYAN_B"
      _f_2col_box "$sel" 1 "2" "3D Extruded Spin"  8  "9" "Matrix Rain"       "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 2 "3" "Gravity Physics"   9  "A" "Rainbow Prism"     "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 3 "4" "Black Hole Vortex" 10 "B" "Cyber CRT Glitch"  "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 4 "5" "Logo Laser Beam"   11 "C" "Plasma Fire"       "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 5 "6" "Pac-Man Chomper"   12 "D" "Sine Wave Flag"    "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 6 "7" "Logo Fireworks"    13 "R" "Random FX"         "$C_YELLOW_B" "$C_CYAN_B"
    elif [ "$tab" -eq 2 ]; then
      [ "$sel" -ge 10 ] && sel=0
      _f_2col_box "$sel" 0 "1" "DOOM 3D Engine"    5 "6" "Neon Arcade Pong"   "$C_YELLOW_B" "$C_YELLOW_B"
      _f_2col_box "$sel" 1 "2" "Arcade Snake"      6 "7" "2048 Tile Puzzle"   "$C_YELLOW_B" "$C_YELLOW_B"
      _f_2col_box "$sel" 2 "3" "Logo BrickBreaker" 7 "8" "Flappy Arcade"      "$C_YELLOW_B" "$C_YELLOW_B"
      _f_2col_box "$sel" 3 "4" "Bevel Tetris"      8 "9" "Conway's Life"      "$C_YELLOW_B" "$C_YELLOW_B"
      _f_2col_box "$sel" 4 "5" "Space Invaders"    9 "0" "Back to Main Menu"  "$C_RED_B"    "$C_YELLOW_B"
    else
      [ "$sel" -ge 6 ] && sel=0
      local -a s_keys=("1" "2" "3" "4" "5" "0")
      local -a s_lbls=(
        "Launch Live Output Sandbox (ff interact)"
        "Launch Random Interactive Effect"
        "Launch Random Logo Arcade Game"
        "Toggle Startup FX on 'ff' (now: ${cur_fx})"
        "Pick Startup FX Name / Clear Off"
        "Back to Main Menu"
      )
      local -a s_cols=("$C_CYAN_B" "$C_YELLOW_B" "$C_YELLOW_B" "$C_GREEN_B" "$C_GREEN_B" "$C_RED_B")
      local si=0
      for ((si=0; si<6; si++)); do
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "item:${si}"
        if [ "$si" -eq "$sel" ]; then
          _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${s_cols[$si]}${s_keys[$si]})${C_RST}${C_SEL_BG}  ${C_WHITE}${C_BOLD}${s_lbls[$si]}${C_RST}"
        else
          _f_gpad "  ${s_cols[$si]}${s_keys[$si]})${C_RST}  ${s_lbls[$si]}"
        fi
      done
    fi

    _f_blank
    _f_bot
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    elif [ "$tab" -eq 1 ]; then
      _frame_add "  ${C_DIM}[Enter] Launch   [t] Toggle ff   [s] Set on ff   [x] Off   [q] Back${C_RST}"
    elif [ "$tab" -eq 2 ]; then
      _frame_add "  ${C_DIM}[Enter] Play   [t] Toggle ff   [s] Set on ff   [x] Off   [r] Rand   [q] Back${C_RST}"
    else
      _frame_add "  ${C_DIM}[Enter/Click] Select   [t] Toggle ff FX   [Tab] FX   [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    local max_c=14 col_h=7
    [ "$tab" -eq 2 ] && { max_c=10; col_h=5; }
    [ "$tab" -eq 3 ] && { max_c=6; col_h=6; }

    case "$_KEY" in
      RESIZE) continue ;;
      TAB) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)
        if [ "$tab" -eq 3 ]; then
          sel=$(( (sel - 1 + max_c) % max_c ))
        elif [ "$sel" -lt "$col_h" ]; then
          sel=$(( (sel - 1 + col_h) % col_h ))
        else
          sel=$(( col_h + (sel - col_h - 1 + col_h) % col_h ))
        fi
        continue ;;
      DOWN|j|J|WHEEL_DOWN)
        if [ "$tab" -eq 3 ]; then
          sel=$(( (sel + 1) % max_c ))
        elif [ "$sel" -lt "$col_h" ]; then
          sel=$(( (sel + 1) % col_h ))
        else
          sel=$(( col_h + (sel - col_h + 1) % col_h ))
        fi
        continue ;;
      LEFT|h)
        if [ "$tab" -eq 3 ]; then
          tab=2; sel=0
        elif [ "$sel" -ge "$col_h" ]; then
          sel=$(( sel - col_h ))
        else
          tab=$(( ((tab + 1) % 3) + 1 )); sel=0
        fi
        continue ;;
      RIGHT|l)
        if [ "$tab" -eq 3 ]; then
          tab=1; sel=0
        elif [ "$sel" -lt "$col_h" ]; then
          sel=$(( sel + col_h ))
        else
          tab=$(( (tab % 3) + 1 )); sel=0
        fi
        continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
            item:*) sel="${_HIT_MATCH#item:}"; act="LAUNCH" ;;
          esac
        else
          continue
        fi ;;
      t|T)
        if [ "$tab" -eq 1 ] && [ "$sel" -lt 13 ] && [ ! -s "$ACTIVE_FX_FILE" ] && [ ! -s "$LAST_FX_FILE" ]; then
          toast=$(run_ff_fx toggle "${fx_names[$sel]}" 2>/dev/null | head -n 1 || echo "Toggled FX")
        elif [ "$tab" -eq 2 ] && [ "$sel" -lt 9 ] && [ ! -s "$ACTIVE_FX_FILE" ] && [ ! -s "$LAST_FX_FILE" ]; then
          toast=$(run_ff_fx toggle "${game_names[$sel]}" 2>/dev/null | head -n 1 || echo "Toggled Game")
        else
          toast=$(run_ff_fx toggle 2>/dev/null | head -n 1 || echo "Toggled FX")
        fi
        continue ;;
      s|S)
        if [ "$tab" -eq 1 ] && [ "$sel" -lt 13 ]; then
          run_ff_fx set "${fx_names[$sel]}" >/dev/null 2>&1 || true
          toast="Startup FX set to '${fx_names[$sel]}' (use [t] to toggle)"
        elif [ "$tab" -eq 2 ] && [ "$sel" -lt 9 ]; then
          run_ff_fx set "${game_names[$sel]}" >/dev/null 2>&1 || true
          toast="Startup game set to '${game_names[$sel]}' (use [t] to toggle)"
        else
          toast="Highlight an FX or game in Tab 1/2, then press [s]"
        fi
        continue ;;
      x|X)
        run_ff_fx off >/dev/null 2>&1 || true
        toast="Startup FX disabled (standard instant 'ff' restored)"
        continue ;;
      r|R)
        if [ "$tab" -eq 2 ]; then
          run_ff_game random; _alt_enter
        else
          run_ff_fx random; _alt_enter
        fi
        continue ;;
      ENTER) act="LAUNCH" ;;
      MOUSE_RIGHT|q|Q|ESC) break ;;
      *) act="$_KEY" ;;
    esac

    if [ "$tab" -eq 1 ]; then
      local idx=-1
      case "$act" in
        LAUNCH) idx="$sel" ;;
        1) idx=0 ;; 2) idx=1 ;; 3) idx=2 ;; 4) idx=3 ;; 5) idx=4 ;; 6) idx=5 ;; 7) idx=6 ;;
        8) idx=7 ;; 9) idx=8 ;; a|A) idx=9 ;; b|B) idx=10 ;; c|C) idx=11 ;; d|D) idx=12 ;;
        0) break ;;
      esac
      if [ "$idx" -eq 13 ]; then
        run_ff_fx random; _alt_enter
      elif [ "$idx" -ge 0 ] && [ "$idx" -lt 13 ]; then
        _ff_run_interactive_engine "fx" "${fx_names[$idx]}"
        _alt_enter
      fi
    elif [ "$tab" -eq 2 ]; then
      local idx=-1
      case "$act" in
        LAUNCH) idx="$sel" ;;
        1) idx=0 ;; 2) idx=1 ;; 3) idx=2 ;; 4) idx=3 ;; 5) idx=4 ;;
        6) idx=5 ;; 7) idx=6 ;; 8) idx=7 ;; 9) idx=8 ;; 0) break ;;
      esac
      [ "$idx" -eq 9 ] && break
      if [ "$idx" -ge 0 ] && [ "$idx" -lt 9 ]; then
        _ff_run_interactive_engine "game" "${game_names[$idx]}"
        _alt_enter
      fi
    else
      local idx=-1
      case "$act" in
        LAUNCH) idx="$sel" ;;
        1) idx=0 ;; 2) idx=1 ;; 3) idx=2 ;; 4) idx=3 ;; 5) idx=4 ;; 0) break ;;
      esac
      case "$idx" in
        0) _ff_run_interactive_engine "interact" "sandbox"; _alt_enter ;;
        1) run_ff_fx random; _alt_enter ;;
        2) run_ff_game random; _alt_enter ;;
        3) toast=$(run_ff_fx toggle 2>/dev/null | head -n 1 || echo "Toggled Startup FX") ;;
        4)
          _cursor_show
          local chosen_fx=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Startup FX or Game (hand/3d/pulse/matrix/rainbow/doom/snake/tetris/off): ")" chosen_fx </dev/tty
          [ -n "$chosen_fx" ] && { run_ff_fx set "$chosen_fx" >/dev/null 2>&1 || true; toast="Startup FX updated to '$chosen_fx'"; }
          printf '\033[2J\033[H' ;;
        5) break ;;
      esac
    fi
  done
  [ "$own_alt" -eq 1 ] && _alt_leave
  _cursor_show
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

_tui_command_palette() {
  local -a entries=(
    $'1\tModules & Presets | modules edit add remove toggle custom cmd\tModules & Presets\tmodules edit custom cmd presets'
    $'s\tModule Catalog | catalog browse all fastfetch modules\tModule Catalog\tcatalog browse all modules'
    $'p\tPreset Switcher | presets minimal dev laptop compact-nerd pfetch neofetch server full\tPreset Switcher\tdev laptop minimal server full'
    $'2\tLogo, ASCII & Remote Fetch | logo image gif video ascii blocks braille github url chafa kitty\tLogo, ASCII & Fetch\tgallery ascii gh:user video'
    $'l\tLogo Gallery | gallery browse built-in custom logos\tLogo Gallery\tgallery browse logos'
    $'3\tColors, Themes & Gradients | colors theme gradient rgb palette 18 nord catppuccin dracula\tColors & Gradients\t18 themes rgb gradients wcag'
    $'P_AUDIT\tWCAG Contrast Audit | audit contrast accessibility readability colors fix\tWCAG Contrast Audit\tcontrast ratio audit auto-fix'
    $'P_SYNC_THEME\tAuto-Sync Theme Palette | sync-theme wallpaper thumbnail contrast colors\tAuto-Sync Theme Palette\twallpaper thumbnail palette'
    $'4\tDisplay, Recipes & Header | display style recipe minimal-mac cyberpunk nordic retro-crt bars frame responsive\tDisplay & Recipes\t7 style recipes bars frames'
    $'P_RECIPES\tStyles | style recipe minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass\tStyles\ttheme modules frame together'
    $'5\tYouTube Media | youtube yt search video audio download stream\tYouTube Media\tyoutube search video audio'
    $'6\tEffects & Games | fx studio hand 3d laser chomp gravity pulse game doom snake\tEffects & Games\t3d fx shaders arcade games'
    $'P_ARCADE\tPlay Logo Arcade Games | game doom snake tetris breakout invaders pong 2048 flappy life\tPlay Logo Arcade Games\tdoom snake tetris pong 2048'
    $'P_PULSE\tPulse System Monitor FX | fx pulse sysmon monitor cpu ram load sparkline\tPulse System Monitor\tpulse telemetry sparkline'
    $'P_3D\t3D Extruded Spinning Logo | fx 3d spin holo shader depth zoom\t3D Extruded Spinning Logo\t3d extruded logo spin'
    $'i\tEdit on Screen | interact sandbox edit output\tEdit on Screen\tinteract sandbox'
    $'7\tSpec Card, Clock & Tools | card flex clock copy clipboard watch\tSpec Card & Clock\tinstant card big clock copy'
    $'P_CARD\tSpec Card | card flex cpu ram disk battery top procs palette\tSpec Card\trounded hardware card'
    $'P_CLOCK\tBig-Font Digital Clock | clock time date 12h 24h\tBig-Font Digital Clock\tcentered digital clock'
    $'P_COPY\tCopy Snapshot to Clipboard | copy clip clipboard txt md osc52\tCopy to Clipboard\twl-copy xclip pbcopy osc52'
    $'8\tWorkspace, Profiles & Export | workspace profile clone rename diff ffpack svg dotfiles\tWorkspace & Export\tprofiles ffpack svg autostart'
    $'P_PROFILES\tProfile Manager | profile save load clone rename diff export\tProfile Manager\tsave load clone rename diff'
    $'P_SNAP\tRender SVG Terminal Card | snapshot snap svg card screenshot markdown share\tRender SVG Terminal Card\tsvg screenshot ansi markdown'
    $'P_FFPACK\tExport Portable .ffpack Bundle | export ffpack bundle archive share\tExport .ffpack Bundle\tportable bundle archive'
    $'P_DOTFILES\tExport Clean Dotfiles Folder | dotfiles export stow git repo\tExport Clean Dotfiles\tclean git stow export'
    $'P_AUTOSTART\tShell Autostart Manager | autostart bashrc zshrc fish startup login\tShell Autostart Manager\tbashrc zshrc fish startup'
    $'P_WATCH\tWatch Mode Sidebar | watch monitor loop refresh interval\tWatch Mode Sidebar\trefresh every 2s'
    $'9\tSystem, Linter & History | system lint profiler bench cache backups undo redo history doctor\tSystem & History\tlint profiler history'
    $'P_HISTORY\tUndo History | history timeline undo snapshots restore diff\tUndo History\tbrowse diff restore history'
    $'P_LINT\tConfig Check | lint check validate score fix broken\tConfig Linter (0-100)\tcheck syntax paths caps fix'
    $'P_PROF\tModule Latency Profiler | bench benchmark modules speed slow ms profile\tModule Latency Profiler\tper-module ms benchmark'
    $'P_CACHE\tCache & Storage Manager | cache disk usage prune clean temp backups\tCache & Storage Manager\tdisk usage safe prune'
    $'P_CAPS\tTerminal Capabilities | caps kitty sixel iterm truecolor ssh fallback\tTerminal Capabilities\tkitty sixel truecolor ssh'
    $'b\tBackups & Cache | backup restore reset config cache\tBackups & Cache\tbackup restore cache prune'
    $'0\tFetch 3D & Neofetch | fetch neofetch gallery import\tFetch 3D & Neofetch\tfetch 3d neofetch import'
    $'M\tCreate & Automate | anim animation record card rules log alias selftest\tCreate & Automate\tanimations cards rules journal'
    $'c\tCycle TUI Accent Theme | accent tui-theme cyan lavender emerald amber rose mono\tCycle TUI Accent Theme\tcyan lavender emerald amber'
    $'v\tLive Fastfetch Preview | preview run fastfetch recipe theme svg\tLive Fastfetch Preview\tpreview live cycling'
    $'x\tShuffle Random Combo | random shuffle logo theme\tShuffle Random Combo\trandom logo theme'
    $'z\tUndo Last Change | undo history revert\tUndo Last Change\t20-step undo history'
    $'P_REDO\tRedo Undone Change | redo restore forward\tRedo Undone Change\tredo forward step'
    $'e\tEdit Raw Config File | edit jsonc editor validate\tEdit Raw Config File\tedit with validation'
    $'t\tToggle Startup FX on ff | toggle startup fx\tToggle Startup FX on ff\ttoggle startup fx'
    $'u\tCheck for Updates | update self-update testing\tCheck for Updates\tself-update script'
    $'a\tHelp & CLI Reference | help usage docs commands\tHelp & CLI Reference\tcli usage reference'
  )
  _cursor_show
  printf '\033[2J\033[H'
  echo ""
  echo -e "  ${C_ACC_B}${C_BOLD}Command Palette${C_RST}  ${C_DIM}(fuzzy jump - type partial words, empty to cancel)${C_RST}"
  echo -e "  ${C_DIM}──────────────────────────────────────────────────────────────────${C_RST}"
  echo ""
  local q=""
  read -r -p "$(echo -e "  ${C_ACC_B}▸${C_RST} Jump to: ")" q </dev/tty || return 1
  q="${q#"${q%%[![:space:]]*}"}"; q="${q%"${q##*[![:space:]]}"}"
  [ -z "$q" ] && return 1

  local -a ranked=()
  local row=""
  while IFS= read -r row; do
    [ -n "$row" ] && ranked+=("$row")
  done < <(printf '%s\n' "${entries[@]}" | _fuzzy_rank "$q" 9 2 2>/dev/null || true)

  if [ "${#ranked[@]}" -eq 0 ]; then
    echo -e "\n  ${C_YELLOW}No matching action for '$q'.${C_RST}"
    sleep 1 2>/dev/null || true
    return 1
  fi
  if [ "${#ranked[@]}" -eq 1 ]; then
    printf '%s' "${ranked[0]%%$'\t'*}"
    return 0
  fi

  local -a top_acts=()
  local idx=0 act="" title="" tags=""
  echo ""
  for row in "${ranked[@]}"; do
    IFS=$'\t' read -r act _ title tags <<< "$row"
    idx=$((idx + 1))
    top_acts+=("$act")
    printf "    ${C_GREEN_B}%d)${C_RST} ${C_WHITE}%-28s${C_RST} ${C_DIM}%s${C_RST}\n" "$idx" "$title" "$tags"
  done
  echo ""
  local pick=""
  read -r -p "$(echo -e "  ${C_ACC_B}▸${C_RST} Pick 1-${#top_acts[@]} (Enter=#1, q=cancel): ")" pick </dev/tty || return 1
  [ "$pick" = "q" ] || [ "$pick" = "Q" ] && return 1
  [ -z "$pick" ] && pick="1"
  if [[ "$pick" =~ ^[1-9]$ ]] && [ "$pick" -le "${#top_acts[@]}" ]; then
    printf '%s' "${top_acts[$((pick - 1))]}"
    return 0
  fi
  return 1
}

# Main menu, and the Create & Automate menu
_TUI_ANSWER=""
_tui_prompt() {
  _TUI_ANSWER=""
  _alt_leave
  _cursor_show
  printf '%b%s%b ' "$C_ACC_B" "${1:-Input:}" "$C_RST"
  IFS= read -r _TUI_ANSWER || _TUI_ANSWER=""
  _alt_enter
  _cursor_hide
}

tui_create_hub() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[12]$ ]] || tab=1
  local sel=0 dirty=1 toast=""
  local -a a_names=()
  local a_total=0
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      mkdir -p "$ANIMS_DIR"
      shopt -s nullglob
      local -a _ad=("$ANIMS_DIR"/*)
      shopt -u nullglob
      a_names=()
      local _d=""
      for _d in "${_ad[@]}"; do
        [ -d "$_d" ] || continue
        [ "$(_anim_frame_count "$_d")" -gt 0 ] && a_names+=("${_d##*/}")
      done
      a_total=${#a_names[@]}
      dirty=0
    fi

    local total=6
    [ "$tab" -eq 1 ] && total=$(( a_total > 0 ? a_total : 1 ))
    [ "$sel" -ge "$total" ] && sel=$(( total - 1 ))
    [ "$sel" -lt 0 ] && sel=0

    local t1="${C_DIM}   Animations & Cards   ${C_RST}"
    local t2="${C_DIM}   Automate   ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD}▸ Animations & Cards   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_GREEN_B}${C_BOLD}▸ Automate   ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_MAGENTA_B}${C_BOLD}Create & Automate${C_RST}"
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" 4 30 "tab:1"
    _hit_add "$tab_row" 31 56 "tab:2"
    _f_row "   ${t1}    ${t2}"
    _f_sep

    if [ "$tab" -eq 1 ]; then
      _f_section "YOUR ANIMATIONS (${a_total})"
      if [ "$a_total" -eq 0 ]; then
        _f_gpad "${C_DIM}No animations yet.${C_RST}"
        _f_gpad "${C_DIM}Press [n] to create one, then [a] to add a frame.${C_RST}"
        _f_blank
        _f_blank
      else
        local i=0 act="" nm="" fr=0 mark=""
        act=$(_anim_active_name)
        for ((i = 0; i < a_total; i++)); do
          nm="${a_names[$i]}"
          fr=$(_anim_frame_count "$ANIMS_DIR/$nm")
          mark=" "
          [ "$nm" = "$act" ] && mark="*"
          _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
          if [ "$i" -eq "$sel" ]; then
            _f_gpad "${C_SEL_BG}${C_ACC_B}▸${C_GREEN_B}${mark}${C_RST}${C_SEL_BG} ${C_WHITE}${C_BOLD}${nm}${C_RST}${C_SEL_BG}${C_DIM}  ${fr} frame(s)${C_RST}"
          else
            _f_gpad " ${C_GREEN_B}${mark}${C_RST} ${nm}${C_DIM}  ${fr} frame(s)${C_RST}"
          fi
        done
      fi
      _f_blank
      _f_sep
      _f_section "ACTIONS"
      _f_gpad "${C_GREEN_B}n${C_RST}) New animation      ${C_GREEN_B}a${C_RST}) Add a frame"
      _f_blank
      _f_gpad "${C_ACC_B}Enter${C_RST}) Play             ${C_GREEN_B}s${C_RST}) Set as logo"
      _f_blank
      _f_gpad "${C_YELLOW_B}o${C_RST}) Turn off          ${C_RED_B}x${C_RST}) Delete"
      _f_blank
      _f_gpad "${C_MAGENTA_B}r${C_RST}) Record card      ${C_CYAN_B}t${C_RST}) Selftest"
      _f_blank
      _f_gpad "${C_CYAN_B}g${C_RST}) Save animation as GIF"
    else
      _f_section "CONTEXT RULES"
      local r_state="off"
      [ -f "$RULES_FLAG" ] && r_state="on"
      _f_menu_item 0 "$sel" "1" "Rules: switch on/off" "currently ${r_state}" "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Add a rule"           "when -> action"     "$C_CYAN_B"
      _f_blank
      _f_menu_item 2 "$sel" "3" "Test rules now"       "show what matches here" "$C_ACC_B"
      _f_blank
      _f_sep
      _f_section "JOURNAL & SHORTCUTS"
      _f_menu_item 3 "$sel" "4" "Journal: last 15"     "what changed and when" "$C_YELLOW_B"
      _f_blank
      _f_menu_item 4 "$sel" "5" "Shortcuts: add"       "ff alias set <name>" "$C_MAGENTA_B"
      _f_blank
      _f_menu_item 5 "$sel" "6" "Shortcuts: list"      "your own commands"   "$C_CYAN_B"
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Tab] Section  [Enter] Select  [q/Esc] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local choice=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + total) % total )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % total )); continue ;;
      TAB|RIGHT) tab=$(( (tab % 2) + 1 )); sel=0; continue ;;
      SHIFT_TAB|LEFT) tab=$(( tab == 1 ? 2 : 1 )); sel=0; continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
            row:*) sel="${_HIT_MATCH#row:}"; choice="play" ;;
            item:*) sel="${_HIT_MATCH#item:}"; choice="pick" ;;
          esac
        else
          continue
        fi ;;
      ENTER) choice="pick" ;;
      *) choice="$_KEY" ;;
    esac

    if [ "$tab" -eq 1 ]; then
      local aname=""
      [ "$a_total" -gt 0 ] && aname="${a_names[$sel]}"
      case "$choice" in
        play|pick)
          if [ -n "$aname" ]; then
            anim_play "$aname"
            _alt_enter
            printf '\033[2J\033[H'
            dirty=1
            toast="Played '$aname'"
          else
            toast="No animation yet. Press [n] to create one."
          fi ;;
        n|N)
          _tui_prompt "Name for the new animation:"
          if [ -n "$_TUI_ANSWER" ]; then
            if anim_new "$_TUI_ANSWER" >/dev/null 2>&1; then
              toast="Created '$_TUI_ANSWER'"
              dirty=1
            else
              toast="Could not create '$_TUI_ANSWER'"
            fi
          fi ;;
        a|A)
          if [ -z "$aname" ]; then
            toast="Create an animation first with [n]"
          else
            _tui_prompt "Frame text for '$aname':"
            if [ -n "$_TUI_ANSWER" ]; then
              if anim_add "$aname" "$_TUI_ANSWER" >/dev/null 2>&1; then
                toast="Frame added to '$aname'"
                dirty=1
              else
                toast="Could not add the frame"
              fi
            fi
          fi ;;
        s|S)
          if [ -z "$aname" ]; then
            toast="No animation selected"
          elif anim_activate "$aname" >/dev/null 2>&1; then
            toast="'$aname' is now your logo"
          fi ;;
        o|O)
          anim_off >/dev/null 2>&1 || true
          toast="Animation turned off" ;;
        x|X)
          if [ -z "$aname" ]; then
            toast="No animation to delete"
          else
            _tui_prompt "Type yes to delete '$aname':"
            if [ "$_TUI_ANSWER" = "yes" ]; then
              anim_remove "$aname" >/dev/null 2>&1 || true
              toast="Deleted '$aname'"
              sel=0
              dirty=1
            else
              toast="Delete cancelled"
            fi
          fi ;;
        r|R)
          _cursor_show
          printf '\033[2J\033[H'
          record_card "" 2>&1 | tail -n 3 || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H'
          dirty=1 ;;
        g|G)
          if [ -z "$aname" ]; then
            toast="No animation selected"
          else
            _cursor_show
            printf '\033[2J\033[H'
            anim_render "$aname" "$HOME/${aname}.gif" 2>&1 | tail -n 3 || true
            _tui_pause
            _alt_enter
            printf '\033[2J\033[H'
            dirty=1
          fi ;;
        t|T)
          _cursor_show
          printf '\033[2J\033[H'
          selftest_run || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H'
          dirty=1 ;;
        q|Q|ESC) break ;;
      esac
    else
      if [ "$choice" = "pick" ]; then
        case "$sel" in
          0) choice="toggle" ;;
          1) choice="addrule" ;;
          2) choice="testrules" ;;
          3) choice="journal" ;;
          4) choice="addalias" ;;
          5) choice="listalias" ;;
        esac
      fi
      case "$choice" in
        toggle)
          if [ -f "$RULES_FLAG" ]; then
            rules_cmd off >/dev/null 2>&1 || true
            toast="Context rules are off"
          else
            rules_cmd on >/dev/null 2>&1 || true
            toast="Context rules are on (they run on plain ff)"
          fi ;;
        addrule)
          _tui_prompt "When (host:*, time:18:00-06:00, width:<80):"
          local when_ans="$_TUI_ANSWER"
          _tui_prompt "Action (preset:minimal, theme:nord, logo:arch, profile:x):"
          local then_ans="$_TUI_ANSWER"
          if [ -n "$when_ans" ] && [ -n "$then_ans" ]; then
            if rules_cmd add "$when_ans" "$then_ans" >/dev/null 2>&1; then
              toast="Rule added"
            else
              toast="Rule rejected, check the format"
            fi
          fi ;;
        testrules)
          _cursor_show
          printf '\033[2J\033[H'
          rules_cmd test || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H' ;;
        journal)
          _cursor_show
          printf '\033[2J\033[H'
          journal_cmd list 15 || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H' ;;
        addalias)
          _tui_prompt "Shortcut name:"
          local alias_ans="$_TUI_ANSWER"
          _tui_prompt "Command (e.g. color theme nord):"
          local alias_cmd_ans="$_TUI_ANSWER"
          if [ -n "$alias_ans" ] && [ -n "$alias_cmd_ans" ]; then
            if alias_cmd set "$alias_ans" "$alias_cmd_ans" >/dev/null 2>&1; then
              toast="Shortcut '$alias_ans' saved"
            else
              toast="Could not save the shortcut"
            fi
          fi ;;
        listalias)
          _cursor_show
          printf '\033[2J\033[H'
          alias_cmd list || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H' ;;
        t|T)
          _cursor_show
          printf '\033[2J\033[H'
          selftest_run || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H'
          dirty=1 ;;
        q|Q|ESC) break ;;
      esac
    fi
  done
  _alt_leave
  _cursor_show
}

tui_menu() {
  auto_logo_mode; check_update_quiet
  local ver="$VERSION"
  local sel=0 count=10 dirty=1 toast="" respects=0
  local cur_logo="auto" cur_ltype="auto" cur_mods="0" cur_ff_fx="off" u_dep=0 r_dep=0 pal_dots=""
  local -a actions=("1" "2" "3" "4" "5" "6" "7" "8" "9" "10")

  _alt_enter
  _term_dims
  _tui_update_margin
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\t' read -r cur_logo cur_ltype cur_mods < <(jq_read -r '[((.logo.source // "") | if . == "" then "auto" else . end), (.logo.type // "auto"), ((.modules // []) | length | tostring)] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\tauto\t0')
      cur_logo="${cur_logo##*/}"
      [ "${#cur_logo}" -gt 16 ] && cur_logo="${cur_logo:0:13}..."
      cur_ff_fx="off"
      [ -s "$ACTIVE_FX_FILE" ] && IFS= read -r cur_ff_fx < "$ACTIVE_FX_FILE" 2>/dev/null || cur_ff_fx="off"
      [ -z "$cur_ff_fx" ] && cur_ff_fx="off"
      u_dep=$(_undo_depth)
      r_dep=$(_redo_depth)
      pal_dots=$(_tui_palette_swatches)
      dirty=0
    fi
    local fx_hdr="${C_DIM}fx:off${C_RST}"
    if [ "$cur_ff_fx" != "off" ] && [ "$cur_ff_fx" != "none" ]; then
      fx_hdr="${C_GREEN_B}fx:${cur_ff_fx}${C_RST}"
    fi
    local hist_hdr="${C_DIM}undo:${u_dep}${C_RST}"
    [ "$r_dep" -gt 0 ] && hist_hdr="${C_DIM}undo:${u_dep}/redo:${r_dep}${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    if [ -n "$pal_dots" ]; then
      _f_center "${C_ACC_B}${C_BOLD}fastfetch-config${C_RST}  ${C_DIM}${ver}${C_RST}   ${pal_dots}"
    else
      _f_center "${C_ACC_B}${C_BOLD}fastfetch-config${C_RST}  ${C_DIM}${ver}${C_RST}"
    fi
    _f_center "${C_DIM}logo ${C_WHITE}${cur_logo}${C_DIM} (${cur_ltype})  ·  ${cur_mods} mods  ·  ${hist_hdr}  ·  ${fx_hdr}"
    _f_blank
    _f_sep

    _f_section "APPEARANCE"
    _f_menu_item 0 "$sel" "1" "Modules & Presets"   "Edit, custom/cmd, presets"    "$C_ACC_B"
    _f_menu_item 1 "$sel" "2" "Logo, ASCII & Fetch" "Gallery, ASCII, gh:user, vid" "$C_ACC_B"
    _f_menu_item 2 "$sel" "3" "Colors & Gradients"  "18 themes, gradients, audit"    "$C_ACC_B"
    _f_menu_item 3 "$sel" "4" "Display & Recipes"   "7 style recipes, bars, auto"  "$C_ACC_B"

    _f_section "MEDIA & TOOLS"
    _f_menu_item 4 "$sel" "5" "YouTube Media"       "Search, video loop & audio"   "$C_YELLOW_B"
    _f_menu_item 5 "$sel" "6" "Effects & Games"  "3D shaders, sandbox & games"  "$C_MAGENTA_B"
    _f_menu_item 6 "$sel" "7" "Spec Card & Clock"   "Card, clock & copy"   "$C_GREEN_B"

    _f_section "WORKSPACE & SYSTEM"
    _f_menu_item 7 "$sel" "8" "Workspace & Export"  "Profiles, .ffpack, SVG, clip" "$C_GREEN_B"
    _f_menu_item 8 "$sel" "9" "System & History"    "Lint, benchmark, undo history" "$C_GREEN_B"

    _f_section "CREATE & AUTOMATE"
    _f_menu_item 9 "$sel" "10" "Create & Automate"  "Anims, cards, rules, log"     "$C_MAGENTA_B"

    _f_blank
    _f_sep
    local qb_row="$_FRAME_ROW"
    _hit_add "$qb_row" $((3 + _TUI_LM_W))  $((14 + _TUI_LM_W)) "act:v"
    _hit_add "$qb_row" $((15 + _TUI_LM_W)) $((26 + _TUI_LM_W)) "act:x"
    _hit_add "$qb_row" $((27 + _TUI_LM_W)) $((35 + _TUI_LM_W)) "act:z"
    _hit_add "$qb_row" $((36 + _TUI_LM_W)) $((46 + _TUI_LM_W)) "act:c"
    _hit_add "$qb_row" $((47 + _TUI_LM_W)) $((58 + _TUI_LM_W)) "act:/"
    _hit_add "$qb_row" $((59 + _TUI_LM_W)) $((67 + _TUI_LM_W)) "act:q"
    _f_center "${C_ACC_B}[V]${C_RST}Preview  ${C_MAGENTA_B}[X]${C_RST}Shuffle  ${C_GREEN_B}[Z]${C_RST}Undo  ${C_ACC_B}[C]${C_RST}Accent  ${C_YELLOW_B}[/]${C_RST}Palette  ${C_RED_B}[Q]${C_RST}Exit"
    _f_bot

    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[R]Redo  [E]Edit  [T]FX  [0]Fetch/Neo  [M]Create  [A]Help${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local choice=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; choice="${actions[$sel]}" ;;
            act:/)
              choice=$(_tui_command_palette 2>/dev/tty || true)
              printf '\033[2J\033[H'
              [ -z "$choice" ] && continue ;;
            act:*)  choice="${_HIT_MATCH#act:}" ;;
          esac
        else
          continue
        fi ;;
      ENTER)
        choice="${actions[$sel]}" ;;
      "/")
        choice=$(_tui_command_palette 2>/dev/tty || true)
        printf '\033[2J\033[H'
        [ -z "$choice" ] && continue ;;
      *)
        choice="$_KEY" ;;
    esac

    case "$choice" in
      1) tui_module_studio 1; dirty=1; printf '\033[2J\033[H' ;;
      s|S) tui_module_studio 2; dirty=1; printf '\033[2J\033[H' ;;
      p|P) tui_module_studio 3; dirty=1; printf '\033[2J\033[H' ;;
      2) tui_logo; dirty=1; printf '\033[2J\033[H' ;;
      l|L) gallery; dirty=1; printf '\033[2J\033[H' ;;
      3) tui_colors; dirty=1; printf '\033[2J\033[H' ;;
      4|d|D) tui_display 1; dirty=1; printf '\033[2J\033[H' ;;
      P_RECIPES) tui_display 3; dirty=1; printf '\033[2J\033[H' ;;
      5|y|Y) tui_youtube_search; dirty=1; printf '\033[2J\033[H' ;;
      6) tui_fx_studio 1; dirty=1; printf '\033[2J\033[H' ;;
      7) tui_quick_tools; dirty=1; printf '\033[2J\033[H' ;;
      8|P_PROFILES) tui_workspace_hub 1; dirty=1; printf '\033[2J\033[H' ;;
      9) tui_system_hub 1; dirty=1; printf '\033[2J\033[H' ;;
      10|m|M) tui_create_hub 1; dirty=1; printf '\033[2J\033[H' ;;
      0|n|N) tui_other_fetchers; dirty=1; printf '\033[2J\033[H' ;;
      b|B) tui_system_hub 2; dirty=1; printf '\033[2J\033[H' ;;
      c|C)
        set_tui_accent cycle >/dev/null 2>&1 || true
        toast="TUI accent theme -> ${TUI_ACCENT_NAME}" ;;
      u|U) _cursor_show; printf '\033[2J\033[H'; self_update; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_CARD) _cursor_show; printf '\033[2J\033[H'; show_spec_card || true; _tui_pause; printf '\033[2J\033[H' ;;
      P_CLOCK) run_clock_mode; _alt_enter; printf '\033[2J\033[H' ;;
      P_COPY) toast=$(copy_snapshot txt 2>&1 | head -n 1 || echo "Copied snapshot") ;;
      P_HISTORY) tui_history_browser; dirty=1; printf '\033[2J\033[H' ;;
      P_SYNC_THEME) _cursor_show; printf '\033[2J\033[H'; sync_theme auto || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_AUDIT) _cursor_show; printf '\033[2J\033[H'; audit_colors || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_FFPACK) _cursor_show; printf '\033[2J\033[H'; export_config "fastfetch-bundle.ffpack" || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_SNAP) _cursor_show; printf '\033[2J\033[H'; export_snapshot svg || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_DOTFILES) _cursor_show; printf '\033[2J\033[H'; manage_dotfiles export || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_AUTOSTART) tui_workspace_hub 3; dirty=1; printf '\033[2J\033[H' ;;
      P_WATCH) run_watch_mode 2; _alt_enter; dirty=1; printf '\033[2J\033[H' ;;
      P_LINT) _cursor_show; printf '\033[2J\033[H'; lint_config || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_PROF) _cursor_show; printf '\033[2J\033[H'; bench_fastfetch --modules || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_CACHE) _cursor_show; printf '\033[2J\033[H'; manage_cache status || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_CAPS) _cursor_show; printf '\033[2J\033[H'; print_term_caps; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_ARCADE) tui_fx_studio 2; dirty=1; printf '\033[2J\033[H' ;;
      P_PULSE) _ff_run_interactive_engine "fx" "pulse"; _alt_enter; dirty=1; printf '\033[2J\033[H' ;;
      P_3D) _ff_run_interactive_engine "fx" "3d"; _alt_enter; dirty=1; printf '\033[2J\033[H' ;;
      i|I) _ff_run_interactive_engine "interact" "sandbox"; _alt_enter; dirty=1; printf '\033[2J\033[H' ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      e|E)
        _alt_leave; _cursor_show
        edit_config || true
        _alt_enter
        dirty=1 ;;
      x|X)
        shuffle_setup >/dev/null 2>&1 || true
        dirty=1
        toast="Shuffled logo + color theme. Press [V] to preview or [Z] to undo." ;;
      z|Z)
        if [ "$(_undo_depth)" -gt 0 ]; then
          undo_last >/dev/null 2>&1 || true
          dirty=1
          toast="Undid last change (depth: $(_undo_depth)). Press [R] to redo."
        else
          toast="Nothing to undo yet."
        fi ;;
      r|R|P_REDO)
        if [ "$(_redo_depth)" -gt 0 ]; then
          redo_last >/dev/null 2>&1 || true
          dirty=1
          toast="Redid change (redo left: $(_redo_depth))."
        else
          toast="Nothing to redo."
        fi ;;
      t|T)
        toast=$(run_ff_fx toggle 2>/dev/null | head -n 1 || echo "Toggled Interactive FX")
        dirty=1 ;;
      a|A|'?') _cursor_show; printf '\033[2J\033[H'; usage; echo; _tui_pause; printf '\033[2J\033[H' ;;
      f|F)
        respects=$(( respects + 1 ))
        case "$respects" in
          1)   toast="F's in the chat. Respects paid to fastfetch-config. [o7]" ;;
          2)   toast="Respects paid x2. Double salute! [o7]" ;;
          5)   toast="x5 Combo! Even fastfetch stopped fetching to watch." ;;
          10)  toast="x10 Respects! Terminal honor +100. [o7]" ;;
          25)  toast="x25 Respects! At this point you are paying rent." ;;
          50)  toast="x50 ULTRA RESPECT! You officially own the F key. o7" ;;
          100) toast="x100 RESPECTS! Hall of Fame unlocked." ;;
          *)   toast="x${respects} Respects paid. [o7]" ;;
        esac ;;
      q|Q|ESC)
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
      *) ;;
    esac
  done
  _alt_leave
  _cursor_show
}

# Built-in logos (Cached & Single-Pass)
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

# Logo gallery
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
    if [ ${#logos[@]} -eq 0 ] && [ ${#orig[@]} -gt 0 ]; then
      while IFS= read -r name; do
        [ -n "$name" ] && logos+=("$name")
      done < <(printf '%s\n' "${orig[@]}" | _fuzzy_rank "$filter" 60 1 2>/dev/null || true)
    fi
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
    _f_top
    _f_blank
    _f_gpad " ${C_CYAN_B}${C_BOLD}Fastfetch Logo Gallery${C_RST}                        ${C_DIM}Page ${page}/${total_pages}${C_RST}"
    _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "act:toggle_src"
    _f_gpad " ${C_DIM}${mode_lbl}   ${C_CYAN_B}[Tab/Click]${C_DIM} switch source${C_RST}"
    [ -n "$filter" ] && _f_gpad " ${C_YELLOW_B}Filter:${C_RST} ${filter}"
    _f_blank
    _f_sep

    if [ "$total" -eq 0 ]; then
      _f_gpad " ${C_DIM}No logos in this source (press Tab to switch)${C_RST}"
      rows=1
    else
      local r=0
      for ((i=start; i<=end; i++)); do
        local num=""
        printf -v num "%3d" $((i + 1))
        local lname="${logos[$i]}"
        local kind_tag=""
        if [ "$mode" = "custom" ]; then
          local k=""
          k=$(_logo_kind_tag "$LOGOS_DIR/$lname")
          case "$k" in
            vid) kind_tag="${C_MAGENTA_B}[vid]${C_RST} " ;;
            gif) kind_tag="${C_YELLOW_B}[gif]${C_RST} " ;;
            img) kind_tag="${C_CYAN_B}[img]${C_RST} " ;;
            *)   kind_tag="${C_DIM}[txt]${C_RST} " ;;
          esac
        fi
        local mark=""
        [ "$lname" = "$cur_active" ] && mark=" ${C_YELLOW_B}*${C_RST}"
        local max_l=50
        [ "$mode" = "custom" ] && max_l=44
        [ "${#lname}" -gt "$max_l" ] && lname="${lname:0:$((max_l - 3))}..."
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${r}"
        if [ "$r" -eq "$cursor" ]; then
          _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}${C_SEL_BG}) ${kind_tag}${C_SEL_BG}${C_WHITE}${C_BOLD}${lname}${C_RST}${C_SEL_BG}${mark}${C_RST}"
        else
          _f_gpad " ${C_GREEN_B}${num}${C_RST}) ${kind_tag}${C_WHITE}${lname}${C_RST}${mark}"
        fi
        r=$((r + 1))
      done
    fi

    local pad_rows=$(( per_page - rows ))
    for ((j=0; j<pad_rows; j++)); do
      _f_blank
    done

    _f_bot
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    elif [ "$mode" = "custom" ]; then
      _frame_add "  ${C_DIM}[Enter] preview  [↑↓/←→] move  [a]pply  [d]el  [Tab] built-in  [/]search  [q]uit${C_RST}"
    else
      _frame_add "  ${C_DIM}[Enter] preview  [↑↓/←→] page  [a]pply  [Tab] custom  [/]search  [x]rand  [q]uit${C_RST}"
    fi
    _frame_flush

    toast=""
    local num_buf=""
    choice=""
    while true; do
      _read_key
      case "$_KEY" in
        RESIZE) choice="REDRAW"; break ;;
        MOUSE_CLICK)
          if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
            case "$_HIT_MATCH" in
              row:*)
                cursor="${_HIT_MATCH#row:}"
                choice=$(( start + cursor + 1 ))
                break ;;
              act:toggle_src)
                choice="toggle_src"; break ;;
            esac
          fi ;;
        MOUSE_RIGHT) choice="q"; break ;;
        UP|k|K|WHEEL_UP)
          if [ "$cursor" -gt 0 ]; then
            cursor=$((cursor - 1))
          elif [ "$page" -gt 1 ]; then
            page=$((page - 1))
            cursor=$((per_page - 1))
          fi
          choice="REDRAW"; break ;;
        DOWN|j|J|WHEEL_DOWN)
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
        d|D|DELETE) choice="delete_sel"; break ;;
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
      delete_sel)
        idx=$(( start + cursor ))
        if [ "$mode" = "custom" ] && [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          local del_target="${logos[$idx]}"
          remove_custom_logo "$del_target" >/dev/null 2>&1 || rm -f "$LOGOS_DIR/$del_target" 2>/dev/null || true
          mapfile -t custom_orig < <(list_custom_logos)
          orig=("${custom_orig[@]}")
          logos=("${orig[@]}")
          total=${#logos[@]}
          [ "$cursor" -ge "$rows" ] && [ "$cursor" -gt 0 ] && cursor=$((cursor - 1))
          toast="Deleted custom logo: ${del_target}"
        elif [ "$mode" != "custom" ]; then
          toast="Built-in fastfetch logos cannot be deleted (switch to [Tab] custom)"
        fi ;;
      random)
        if [ "$total" -gt 0 ]; then
          idx=$(( total > 0 ? RANDOM % total : 0 ))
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
        if [ ${#logos[@]} -eq 0 ] && [ -n "$filter" ] && [ ${#orig[@]} -gt 0 ]; then
          while IFS= read -r name; do
            [ -n "$name" ] && logos+=("$name")
          done < <(printf '%s\n' "${orig[@]}" | _fuzzy_rank "$filter" 60 1 2>/dev/null || true)
          [ ${#logos[@]} -gt 0 ] && toast="Fuzzy matched '${filter}' (${#logos[@]} results)"
        fi
        total=${#logos[@]}; page=1; cursor=0
        if [ "$total" -eq 0 ]; then
          logos=("${orig[@]}"); total=${#logos[@]}; filter=""
          toast="No matches for '${choice:1}'"
        fi
        printf '\033[2J\033[H' ;;
      *)
        idx=$(( choice - 1 ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          # Interactive preview loop: full color, flip prev/next, jump random, play video/audio, or cycle color themes live
          local -a preview_themes=()
          while IFS=$'\t' read -r _tn _; do
            [ -n "$_tn" ] && preview_themes+=("$_tn")
          done < <(_theme_registry)
          [ "${#preview_themes[@]}" -eq 0 ] && preview_themes=(nord catppuccin dracula gruvbox tokyonight rosepine)
          local pt_idx=0
          while true; do
            _cursor_show
            printf '\033[2J\033[H'
            in_kitty && printf '\033_Ga=d,d=A\033\\' || true
            echo -e "\n  ${C_CYAN}╭${_TUI_BAR_S}╮${C_RST}"
            echo -e "  ${C_CYAN}│${C_RST} ${C_BOLD}Preview ($((idx + 1))/${total}):${C_RST} ${C_CYAN_B}${logos[$idx]}${C_RST}"
            echo -e "  ${C_CYAN}╰${_TUI_BAR_S}╯${C_RST}\n"
            local gp_file="$LOGOS_DIR/${logos[$idx]}"
            local gp_is_video=0
            if [ "$mode" = "custom" ]; then
              is_video_ext "$gp_file" && gp_is_video=1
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
            echo -e "\n  ${C_DIM}${_TUI_BAR_S}${C_RST}"
            if [ "$gp_is_video" -eq 1 ]; then
              echo -e "  ${C_DIM}[y/Enter] Apply  [v] Play Video  [a] Play + Audio  [←/→] Prev/Next  [d] Delete  [q/Esc] Back${C_RST}"
            elif [ "$mode" = "custom" ]; then
              echo -e "  ${C_DIM}[y/Enter] Apply  [←/→] Prev/Next  [d] Delete  [x] Random  [c] Cycle Theme  [q/Esc] Back${C_RST}"
            else
              echo -e "  ${C_DIM}[y/Enter] Apply  [←/→] Prev/Next  [x] Random  [c] Cycle Theme  [q/Esc] Back${C_RST}"
            fi
            echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} ")"
            _read_key
            case "$_KEY" in
              RESIZE) continue ;;
              y|Y|ENTER)
                set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
                cur_active="${logos[$idx]}"
                toast="Applied '${logos[$idx]}'!"
                break ;;
              v|V)
                if [ "$gp_is_video" -eq 1 ]; then
                  play_gif_fetch "$gp_file" 0 "${FF_FPS:-60}"
                fi ;;
              a|A)
                if [ "$gp_is_video" -eq 1 ]; then
                  play_gif_fetch "$gp_file" 1 "${FF_FPS:-60}"
                fi ;;
              d|D|DELETE)
                if [ "$mode" = "custom" ]; then
                  local del_target="${logos[$idx]}"
                  remove_custom_logo "$del_target" >/dev/null 2>&1 || rm -f "$gp_file" 2>/dev/null || true
                  mapfile -t custom_orig < <(list_custom_logos)
                  orig=("${custom_orig[@]}")
                  logos=("${orig[@]}")
                  total=${#logos[@]}
                  toast="Deleted custom logo: ${del_target}"
                  break
                fi ;;
              RIGHT|n|N)
                idx=$(( (idx + 1) % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              LEFT|p|P)
                idx=$(( (idx - 1 + total) % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              x|X)
                idx=$(( total > 0 ? RANDOM % total : 0 ))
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
  return 0
}

# ff log
# One small line per successful config write, so you can see what changed and why.
_journal_add() {
  local who="${1:-cli}" what="${2:-}" stamp=""
  [ "${FF_JOURNAL_OFF:-0}" -eq 1 ] && return 0
  mkdir -p "$CONFIG_DIR" 2>/dev/null || return 0
  what="${what//$'\n'/ }"
  [ "${#what}" -gt 70 ] && what="${what:0:67}..."
  printf -v stamp '%(%Y-%m-%d %H:%M)T' -1 2>/dev/null || stamp="-"
  printf '%s|%s|%s\n' "$stamp" "$who" "$what" >> "$JOURNAL_FILE" 2>/dev/null || true
  # Trim occasionally so the journal never grows without limit.
  if [ $((RANDOM % 25)) -eq 0 ] && [ -f "$JOURNAL_FILE" ]; then
    local lines=""
    lines=$(wc -l < "$JOURNAL_FILE" 2>/dev/null || echo 0)
    if [ "${lines:-0}" -gt 400 ]; then
      tail -n 400 "$JOURNAL_FILE" > "$JOURNAL_FILE.tmp" 2>/dev/null \
        && mv -f "$JOURNAL_FILE.tmp" "$JOURNAL_FILE" \
        || rm -f "$JOURNAL_FILE.tmp" 2>/dev/null || true
    fi
  fi
  return 0
}

journal_cmd() {
  local sub="${1:-list}" n=20
  case "$sub" in
    help|-h|--help)
      echo "Usage: ff log [list [N] | note <text> | clear]"
      echo "  list [N]     Show the last N config changes (default 20)"
      echo "  note <text>  Add your own line to the journal"
      echo "  clear        Delete the journal"
      return 0 ;;
    clear|reset)
      rm -f "$JOURNAL_FILE" 2>/dev/null || true
      ok "Change journal cleared"
      return 0 ;;
    note|add)
      shift || true
      if [ -z "${*:-}" ]; then
        echo "Usage: ff log note <text>"
        return 1
      fi
      _journal_add "note" "$*"
      ok "Journal note added"
      return 0 ;;
    list|tail|show|"")
      if [ ! -s "$JOURNAL_FILE" ]; then
        echo "No config changes recorded yet. Change something and it shows up here."
        return 0
      fi
      [ -n "${2:-}" ] && n="$2"
      is_numeric "$n" && [ "$n" -ge 1 ] || n=20
      echo "Change journal (last $n entries, newest last):"
      tail -n "$n" "$JOURNAL_FILE" | awk -F'|' '{ printf "  %s  %-16s %s\n", $1, $2, $3 }'
      return 0 ;;
    *)
      echo "Usage: ff log [list [N] | note <text> | clear]"
      return 1 ;;
  esac
}

# ff alias
_alias_lookup() {
  local want="${1:-}" line="" name=""
  [ -f "$ALIAS_FILE" ] || return 1
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    name="${line%%=*}"
    if [ "$name" = "$want" ]; then
      printf '%s' "${line#*=}"
      return 0
    fi
  done < "$ALIAS_FILE"
  return 1
}

alias_cmd() {
  local sub="${1:-list}"
  shift || true
  case "$sub" in
    help|-h|--help)
      echo "Usage: ff alias [list | set <name> <command...> | remove <name>]"
      echo "  Example: ff alias set night 'color theme nord'"
      echo "  Then:    ff night"
      return 0 ;;
    list|ls|"")
      if [ ! -s "$ALIAS_FILE" ]; then
        echo "No shortcuts yet."
        echo "Add one: ff alias set night 'color theme nord'"
        return 0
      fi
      echo "Your shortcuts ($ALIAS_FILE):"
      awk -F= 'NF && $0 !~ /^#/ { printf "  %-14s -> %s\n", $1, substr($0, index($0,"=")+1) }' "$ALIAS_FILE"
      return 0 ;;
    set|add|new)
      local name="${1:-}"
      shift || true
      if [ -z "$name" ] || [ -z "${*:-}" ]; then
        echo "Usage: ff alias set <name> <command...>"
        return 1
      fi
      _safe_slug "$name" >/dev/null 2>&1 || { err "Invalid shortcut name (letters, numbers, dot, dash, underscore)"; return 1; }
      _canonical_module "$name" >/dev/null 2>&1 && { err "'$name' is already a module name"; return 1; }
      _is_command "$name" && { err "'$name' is already a command, so the shortcut would never run"; return 1; }
      local cmdline="$*"
      local tmp="$ALIAS_FILE.tmp.$$"
      mkdir -p "$CONFIG_DIR"
      if [ -f "$ALIAS_FILE" ]; then
        awk -F= -v n="$name" 'NF == 0 || $0 ~ /^#/ { print; next } { split($0, a, "="); if (a[1] != n) print }' "$ALIAS_FILE" > "$tmp" 2>/dev/null || true
      fi
      printf '%s=%s\n' "$name" "$cmdline" >> "$tmp" 2>/dev/null || { err "Could not write $ALIAS_FILE"; rm -f "$tmp"; return 1; }
      mv -f "$tmp" "$ALIAS_FILE" || return 1
      ok "Shortcut saved: ff $name  ->  ff $cmdline"
      return 0 ;;
    remove|rm|delete|del)
      local name="${1:-}"
      [ -z "$name" ] && { echo "Usage: ff alias remove <name>"; return 1; }
      if ! _alias_lookup "$name" >/dev/null 2>&1; then
        err "No shortcut named '$name'"
        return 1
      fi
      local tmp="$ALIAS_FILE.tmp.$$"
      awk -F= -v n="$name" 'NF == 0 || $0 ~ /^#/ { print; next } { split($0, a, "="); if (a[1] != n) print }' "$ALIAS_FILE" > "$tmp" 2>/dev/null || true
      mv -f "$tmp" "$ALIAS_FILE" || return 1
      ok "Removed shortcut '$name'"
      return 0 ;;
    *)
      echo "Usage: ff alias [list | set <name> <command...> | remove <name>]"
      return 1 ;;
  esac
}

# ff rules
_trim_str() {
  local s="${1:-}"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

_rules_cond_match() {
  local cond="" pat="" val="" cols=0 now="" day=""
  cond=$(_trim_str "${1:-}")
  case "$cond" in
    ""|always|any|'*') return 0 ;;
    host:*)
      pat="${cond#host:}"; pat="${pat,,}"
      val="${HOSTNAME:-}"; [ -n "$val" ] || val=$(uname -n 2>/dev/null || echo "")
      val="${val,,}"
      [[ "$val" == $pat ]] && return 0
      return 1 ;;
    user:*)
      pat="${cond#user:}"; val="${USER:-}"
      [[ "${val,,}" == "${pat,,}" ]] && return 0
      return 1 ;;
    term:*)
      pat="${cond#term:}"; pat="${pat,,}"
      val="${TERM:-}:${TERM_PROGRAM:-}"; val="${val,,}"
      [[ "$val" == $pat ]] && return 0
      return 1 ;;
    width:*)
      pat="${cond#width:}"
      cols="${COLUMNS:-0}"
      if ! is_numeric "$cols" || [ "$cols" -le 0 ]; then
        cols=$(tput cols 2>/dev/null || echo 100)
      fi
      is_numeric "$cols" || cols=100
      case "$pat" in
        "<"*) is_numeric "${pat#<}" && [ "$cols" -lt "${pat#<}" ] && return 0 ;;
        ">"*) is_numeric "${pat#>}" && [ "$cols" -gt "${pat#>}" ] && return 0 ;;
        *)    is_numeric "$pat" && [ "$cols" -eq "$pat" ] && return 0 ;;
      esac
      return 1 ;;
    time:*)
      pat="${cond#time:}"
      printf -v now '%(%H:%M)T' -1 2>/dev/null || now="00:00"
      local from="${pat%-*}" to="${pat#*-}"
      if [[ "$from" < "$to" || "$from" = "$to" ]]; then
        [[ ("$now" > "$from" || "$now" = "$from") && ("$now" < "$to" || "$now" = "$to") ]] && return 0
      else
        [[ "$now" > "$from" || "$now" < "$to" ]] && return 0
      fi
      return 1 ;;
    day:*)
      pat="${cond#day:}"; pat="${pat,,}"
      printf -v day '%(%a)T' -1 2>/dev/null || day=""
      day="${day,,}"
      [[ ",$pat," == *",$day,"* ]] && return 0
      return 1 ;;
    env:*)
      pat="${cond#env:}"
      local var="${pat%%=*}" want="${pat#*=}"
      val="${!var:-}"
      [[ "${val,,}" == "${want,,}" ]] && return 0
      return 1 ;;
  esac
  return 1
}

_rules_apply_action() {
  local act="" kind="" arg=""
  act=$(_trim_str "${1:-}")
  kind="${act%%:*}"
  arg="${act#*:}"
  case "$kind" in
    profile) manage_profile load "$arg" >/dev/null 2>&1 || warn "rule: profile '$arg' not found" ;;
    preset)  apply_preset "$arg" >/dev/null 2>&1 || warn "rule: preset '$arg' failed" ;;
    theme)   apply_color_theme "$arg" >/dev/null 2>&1 || warn "rule: theme '$arg' failed" ;;
    logo)    set_logo "$arg" >/dev/null 2>&1 || warn "rule: logo '$arg' failed" ;;
    anim)    anim_activate "$arg" >/dev/null 2>&1 || warn "rule: animation '$arg' not found" ;;
    osname)  set_osname "$arg" >/dev/null 2>&1 || true ;;
    fx)      printf '%s\n' "$arg" > "$ACTIVE_FX_FILE" 2>/dev/null || true ;;
    *)       warn "rule: unknown action '$kind'" ;;
  esac
  return 0
}

_rules_each() {
  # Print "when<TAB>then" for every real rule line.
  local line="" when="" then=""
  [ -f "$RULES_FILE" ] || return 0
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in *'->'*) ;; *) continue ;; esac
    when=$(_trim_str "${line%%->*}")
    then=$(_trim_str "${line#*->}")
    [ -n "$when" ] && [ -n "$then" ] && printf '%s\t%s\n' "$when" "$then"
  done < "$RULES_FILE"
  return 0
}

rules_cmd() {
  local sub="${1:-list}"
  shift || true
  case "$sub" in
    help|-h|--help)
      echo "Usage: ff rules [list | add <when> <action> | remove <n> | test | apply | on | off]"
      echo ""
      echo "When:   host:<glob>  user:<name>  term:<glob>  width:<N|>N|<N>"
      echo "        time:<HH:MM-HH:MM>  day:<mon,tue,...>  env:<VAR=glob>  always"
      echo "Action: profile:<name> preset:<name> theme:<name> logo:<name> anim:<name> fx:<name> osname:<text>"
      echo ""
      echo "Example: ff rules add 'host:laptop*' 'preset:laptop'"
      echo "         ff rules add 'time:18:00-06:00' 'theme:nord'"
      echo "         ff rules on"
      return 0 ;;
    add|set)
      local when="" then=""
      when=$(_trim_str "${1:-}")
      then=$(_trim_str "${2:-}")
      if [ -z "$when" ] || [ -z "$then" ]; then
        echo "Usage: ff rules add '<when>' '<action>'"
        return 1
      fi
      case "$when" in
        host:*|user:*|term:*|width:*|time:*|day:*|env:*|always|any) ;;
        *) err "Unknown condition '$when' (host, user, term, width, time, day, env, always)"; return 1 ;;
      esac
      case "$then" in
        profile:*|preset:*|theme:*|logo:*|anim:*|fx:*|osname:*) ;;
        *) err "Unknown action '$then' (profile, preset, theme, logo, anim, fx, osname)"; return 1 ;;
      esac
      mkdir -p "$CONFIG_DIR"
      printf '%s -> %s\n' "$when" "$then" >> "$RULES_FILE" || { err "Could not write $RULES_FILE"; return 1; }
      ok "Rule added: $when -> $then"
      info "Turn on automatic switching with: ff rules on"
      return 0 ;;
    list|ls|"")
      local onoff="off" when="" then="" n=0 line="" mark=""
      [ -f "$RULES_FLAG" ] && onoff="on"
      echo "Context rules: $onoff   ($RULES_FILE)"
      echo ""
      if [ ! -s "$RULES_FILE" ]; then
        echo "  No rules yet."
        echo ""
        echo "  Add one: ff rules add 'host:laptop*' 'preset:laptop'"
        return 0
      fi
      while IFS=$'\t' read -r when then; do
        [ -z "$when" ] && continue
        n=$((n + 1))
        mark=" "
        _rules_cond_match "$when" && mark="*"
        printf '  %s %2d) %-28s -> %s\n' "$mark" "$n" "$when" "$then"
      done < <(_rules_each)
      echo ""
      echo "* = matches right now   (ff rules test shows details)"
      [ "$onoff" = "off" ] && echo "Automatic switching is off. Turn it on: ff rules on"
      return 0 ;;
    remove|rm|delete|del)
      local want="${1:-}" n=0 line="" tmp="$RULES_FILE.tmp.$$"
      is_numeric "$want" || { echo "Usage: ff rules remove <number>"; return 1; }
      [ -s "$RULES_FILE" ] || { err "No rules to remove"; return 1; }
      : > "$tmp" 2>/dev/null || { err "Could not write $RULES_FILE"; return 1; }
      while IFS= read -r line; do
        case "$line" in ''|'#'*) printf '%s\n' "$line" >> "$tmp" ; continue ;; esac
        case "$line" in *'->'*) ;; *) printf '%s\n' "$line" >> "$tmp" ; continue ;; esac
        n=$((n + 1))
        [ "$n" -eq "$want" ] && continue
        printf '%s\n' "$line" >> "$tmp"
      done < "$RULES_FILE"
      mv -f "$tmp" "$RULES_FILE" || return 1
      ok "Removed rule $want"
      return 0 ;;
    test)
      local when="" then="" any=0
      if [ ! -s "$RULES_FILE" ]; then
        echo "No rules to test."
        return 0
      fi
      echo "Rules against the current context:"
      echo "  host=${HOSTNAME:-?}  term=${TERM:-?}  cols=${COLUMNS:-?}  user=${USER:-?}"
      echo ""
      while IFS=$'\t' read -r when then; do
        [ -z "$when" ] && continue
        any=1
        if _rules_cond_match "$when"; then
          printf '  %bMATCH%b  %-28s -> %s\n' "$C_GREEN_B" "$C_RST" "$when" "$then"
        else
          printf '  %b  no %b  %-28s -> %s\n' "$C_DIM" "$C_RST" "$when" "$then"
        fi
      done < <(_rules_each)
      [ "$any" -eq 0 ] && echo "  (no valid rules)"
      return 0 ;;
    apply)
      local when="" then="" hits=0
      if [ ! -s "$RULES_FILE" ]; then
        echo "No rules to apply."
        return 0
      fi
      while IFS=$'\t' read -r when then; do
        [ -z "$when" ] && continue
        if _rules_cond_match "$when"; then
          info "Rule $when -> $then"
          _rules_apply_action "$then"
          hits=$((hits + 1))
        fi
      done < <(_rules_each)
      if [ "$hits" -eq 0 ]; then
        echo "No rule matched this machine right now."
      else
        ok "Applied $hits rule(s)"
      fi
      return 0 ;;
    on|enable)
      mkdir -p "$CONFIG_DIR"
      printf 'on\n' > "$RULES_FLAG" 2>/dev/null || { err "Could not enable rules"; return 1; }
      rm -f "$RULES_STATE" 2>/dev/null || true
      ok "Automatic context rules are on (they run on plain 'ff')"
      return 0 ;;
    off|disable)
      rm -f "$RULES_FLAG" "$RULES_STATE" 2>/dev/null || true
      ok "Automatic context rules are off"
      return 0 ;;
    *)
      echo "Usage: ff rules [list | add <when> <action> | remove <n> | test | apply | on | off]"
      return 1 ;;
  esac
}

# Runs matching rules on a plain `ff`, but only when the context really changed.
_rules_autorun() {
  [ -f "$RULES_FLAG" ] || return 0
  [ -s "$RULES_FILE" ] || return 0
  local cols="${COLUMNS:-0}" sig="" prev="" now=""
  if ! is_numeric "$cols" || [ "$cols" -le 0 ]; then
    cols=$(tput cols 2>/dev/null || echo 0)
  fi
  is_numeric "$cols" || cols=0
  printf -v now '%(%Y%m%d%H)T' -1 2>/dev/null || now="0"
  sig="${HOSTNAME:-}|${cols}|${now}|${USER:-}|${TERM:-}"
  if [ -f "$RULES_STATE" ]; then
    IFS= read -r prev < "$RULES_STATE" 2>/dev/null || prev=""
    [ "$prev" = "$sig" ] && return 0
  fi
  local when="" then="" hits=0
  while IFS=$'\t' read -r when then; do
    [ -z "$when" ] && continue
    if _rules_cond_match "$when"; then
      _rules_apply_action "$then"
      hits=$((hits + 1))
    fi
  done < <(_rules_each)
  printf '%s\n' "$sig" > "$RULES_STATE" 2>/dev/null || true
  [ "$hits" -gt 0 ] && info "Applied $hits context rule(s) for this machine" >&2
  return 0
}
# An animation is a folder of plain-text frames: $CONFIG_DIR/anims/<name>/
_anim_resolve() {
  local name="${1:-}"
  [ -z "$name" ] && return 1
  case "$name" in
    */*|*..*|.*) return 1 ;;
  esac
  [ -d "$ANIMS_DIR/$name" ] || return 1
  printf '%s' "$ANIMS_DIR/$name"
}

_anim_frames_of() {
  local dir="$1"
  shopt -s nullglob
  local -a fr=("$dir"/frame_*.txt)
  shopt -u nullglob
  [ "${#fr[@]}" -gt 0 ] && printf '%s\n' "${fr[@]}"
  return 0
}

_anim_frame_count() {
  local dir="$1" n=0
  shopt -s nullglob
  local -a fr=("$dir"/frame_*.txt)
  shopt -u nullglob
  n=${#fr[@]}
  printf '%s' "$n"
}

_anim_fps_of() {
  local dir="$1" fps=""
  if [ -f "$dir/meta" ]; then
    fps=$(sed -n 's/^fps=//p' "$dir/meta" 2>/dev/null | head -n 1)
  fi
  if is_numeric "$fps" && [ "$fps" -ge 1 ] && [ "$fps" -le 60 ]; then
    printf '%s' "$fps"
  else
    printf '8'
  fi
}

_anim_active_name() {
  local n=""
  [ -f "$ACTIVE_ANIM_FILE" ] || return 0
  IFS= read -r n < "$ACTIVE_ANIM_FILE" 2>/dev/null || n=""
  printf '%s' "$n"
}

anim_usage() {
  cat <<'ANIMHELP'
ff anim - animated ASCII logos

  ff anim list                 List your animations
  ff anim new <name> [--fps N] Create one (frame 1 is seeded from your current logo)
  ff anim add <name> "<text>"  Append a frame from text
  ff anim add <name> --file <path>   Append a frame from a text file
  ff anim add <name> -         Append a frame read from stdin
  ff anim import <name> <f...> Append several frame files at once
  ff anim show <name>          Show size, timing and the first frame
  ff anim play <name>          Play it next to your system info
  ff anim render <name> [out]  Save it as a GIF/MP4 (--effect, --fps)
  ff anim set <name>           Use it as your logo on plain `ff`
  ff anim off                  Stop using the animation
  ff anim remove <name>        Delete an animation
ANIMHELP
}

anim_list() {
  mkdir -p "$ANIMS_DIR"
  shopt -s nullglob
  local -a dirs=("$ANIMS_DIR"/*)
  shopt -u nullglob
  local d="" name="" n=0 fps="" active="" found=0 mark=""
  active=$(_anim_active_name)
  echo "Animations in $ANIMS_DIR:"
  for d in "${dirs[@]}"; do
    [ -d "$d" ] || continue
    name="${d##*/}"
    n=$(_anim_frame_count "$d")
    [ "$n" -eq 0 ] && continue
    found=1
    fps=$(_anim_fps_of "$d")
    mark=" "
    [ "$name" = "$active" ] && mark="*"
    printf ' %s %-20s %3s frame(s)  %2sfps\n' "$mark" "$name" "$n" "$fps"
  done
  if [ "$found" -eq 0 ]; then
    echo "  (none yet)"
    echo ""
    echo "Start one: ff anim new demo && ff anim add demo \"  ()  \" && ff anim play demo"
  else
    echo ""
    echo "* = active on plain 'ff'  (ff anim set <name> / ff anim off)"
  fi
  return 0
}

anim_new() {
  local name="${1:-}" fps=8 dir="" seed=""
  shift || true
  while [ $# -gt 0 ]; do
    case "$1" in
      --fps)   fps="${2:-8}"; shift 2 ;;
      --fps=*) fps="${1#--fps=}"; shift ;;
      *) shift ;;
    esac
  done
  if [ -z "$name" ]; then
    echo "Usage: ff anim new <name> [--fps N]"
    return 1
  fi
  case "$name" in
    */*|*..*|.*) err "Invalid animation name: $name"; return 1 ;;
  esac
  if ! is_numeric "$fps" || [ "$fps" -lt 1 ] || [ "$fps" -gt 60 ]; then
    fps=8
  fi
  dir="$ANIMS_DIR/$name"
  mkdir -p "$dir" || { err "Could not create $dir"; return 1; }
  printf 'fps=%s\ncreated=%s\n' "$fps" "${EPOCHSECONDS:-}" > "$dir/meta" 2>/dev/null || true
  if [ "$(_anim_frame_count "$dir")" -eq 0 ]; then
    seed=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
    if [ -n "$seed" ] && [ -f "$seed" ] && ! is_media_ext "$seed"; then
      cp -f "$seed" "$dir/frame_0001.txt" 2>/dev/null || true
    else
      printf '%s\n' '  .-.' ' (o o)' '  \|/' > "$dir/frame_0001.txt"
    fi
  fi
  ok "Animation '$name' ready in $dir"
  info "Add frames: ff anim add $name \"<ascii>\"   Play: ff anim play $name"
  return 0
}

anim_add() {
  local name="${1:-}" dir="" src="" text="" idx="" n=0 mode="text"
  shift || true
  if [ -z "$name" ]; then
    echo "Usage: ff anim add <name> \"<text>\" | --file <path> | -"
    return 1
  fi
  dir=$(_anim_resolve "$name")
  if [ -z "$dir" ]; then
    anim_new "$name" >/dev/null 2>&1 || { err "No such animation: $name"; return 1; }
    dir=$(_anim_resolve "$name")
  fi
  [ -n "$dir" ] || { err "No such animation: $name"; return 1; }
  case "${1:-}" in
    --file|-f) src="${2:-}"; mode="file" ;;
    -) mode="stdin" ;;
    *) text="$*" ;;
  esac
  if [ "$mode" = "file" ]; then
    [ -f "$src" ] || { err "File not found: $src"; return 1; }
  elif [ "$mode" = "text" ] && [ -z "$text" ]; then
    err "Nothing to add: pass text, --file <path>, or - for stdin"
    return 1
  fi
  n=$(_anim_frame_count "$dir")
  printf -v idx '%04d' $((n + 1))
  if [ "$mode" = "file" ]; then
    cp -f "$src" "$dir/frame_$idx.txt" || { err "Could not write frame"; return 1; }
  elif [ "$mode" = "stdin" ]; then
    if ! cat > "$dir/frame_$idx.txt"; then
      err "Could not write frame"
      return 1
    fi
  else
    printf '%s\n' "$text" > "$dir/frame_$idx.txt" || { err "Could not write frame"; return 1; }
  fi
  ok "Added frame $idx to '$name' ($((n + 1)) frame(s))"
  return 0
}

anim_import() {
  local name="${1:-}" f="" added=0
  shift || true
  if [ -z "$name" ] || [ $# -eq 0 ]; then
    echo "Usage: ff anim import <name> <frame1.txt> [frame2.txt ...]"
    return 1
  fi
  for f in "$@"; do
    if [ ! -f "$f" ]; then
      warn "Skipping missing file: $f"
      continue
    fi
    anim_add "$name" --file "$f" >/dev/null || return 1
    added=$((added + 1))
  done
  ok "Imported $added frame(s) into '$name'"
  return 0
}

anim_show() {
  local name="${1:-}" dir="" n=0 fps=0 first="" w=0 h=0 dur=0 l=""
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  n=$(_anim_frame_count "$dir")
  if [ "$n" -eq 0 ]; then
    err "'$name' has no frames yet"
    return 1
  fi
  fps=$(_anim_fps_of "$dir")
  first=$(printf '%s\n' "$(_anim_frames_of "$dir")" | head -n 1)
  local -a fl=()
  mapfile -t fl < "$first"
  h=${#fl[@]}
  for l in "${fl[@]}"; do
    [ "${#l}" -gt "$w" ] && w=${#l}
  done
  dur=$(( n * 100 / fps ))
  echo "Animation: $name"
  echo "  Frames: $n at ${fps}fps (~$((dur / 10)).$((dur % 10))s per loop)"
  echo "  Frame 1: ${w}x${h} cells"
  echo "  Folder: $dir"
  echo ""
  printf '%s\n' "${fl[@]}"
  return 0
}

_anim_render() {
  local w="$1" i=0 n=${#_AN_FL[@]} m=${#_AN_INFO[@]} max=0 left="" right=""
  max=$n
  [ "$m" -gt "$max" ] && max=$m
  for ((i = 0; i < max; i++)); do
    left="${_AN_FL[$i]:-}"
    right="${_AN_INFO[$i]:-}"
    printf '%-*s  %s\n' "$w" "$left" "$right"
  done
  return 0
}

anim_play() {
  local name="${1:-}" dir="" fps="" maxf=0 plain=0 dt="0.125" i=0 total=0 printed=0 w=0 l="" key=""
  shift || true
  while [ $# -gt 0 ]; do
    case "$1" in
      --fps)    fps="${2:-}"; shift 2 ;;
      --fps=*)  fps="${1#--fps=}"; shift ;;
      --frames) maxf="${2:-0}"; shift 2 ;;
      --frames=*) maxf="${1#--frames=}"; shift ;;
      --plain|-p|--no-alt) plain=1; shift ;;
      *) shift ;;
    esac
  done
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  local -a fr=()
  mapfile -t fr < <(_anim_frames_of "$dir")
  if [ "${#fr[@]}" -eq 0 ]; then
    err "'$name' has no frames yet"
    return 1
  fi
  if ! is_numeric "$fps" || [ "$fps" -lt 1 ] || [ "$fps" -gt 60 ]; then
    fps=$(_anim_fps_of "$dir")
  fi
  is_numeric "$maxf" || maxf=0
  # Never loop forever when output is piped or redirected.
  if [ ! -t 1 ] && [ "$maxf" -eq 0 ]; then
    maxf=1
  fi
  _AN_INFO=()
  if [ "${FF_ANIM_NO_INFO:-0}" -eq 0 ]; then
    mapfile -t _AN_INFO < <(fastfetch --config "$CONFIG_FILE" --logo none --pipe false 2>/dev/null || true)
  fi
  total=${#fr[@]}
  _AN_FL=()
  mapfile -t _AN_FL < "${fr[0]}"
  for l in "${_AN_FL[@]}"; do
    [ "${#l}" -gt "$w" ] && w=${#l}
  done
  [ "$w" -lt 1 ] && w=1
  printf -v dt '0.%03d' $((1000 / fps))
  if [ "$plain" -eq 0 ] && [ -t 1 ]; then
    _alt_enter
    _cursor_hide
    printf '\033[2J'
  fi
  while :; do
    for ((i = 0; i < total; i++)); do
      mapfile -t _AN_FL < "${fr[$i]}"
      if [ "$plain" -eq 1 ]; then
        _anim_render "$w"
        echo "--- frame $((i + 1))/$total ---"
      else
        printf '\033[H'
        _anim_render "$w"
        printf '\033[J'
      fi
      printed=$((printed + 1))
      if [ "$maxf" -gt 0 ] && [ "$printed" -ge "$maxf" ]; then
        break 2
      fi
      if [ "$plain" -eq 0 ] && [ -t 0 ]; then
        key=""
        if read -rsn1 -t "$dt" key 2>/dev/null < /dev/tty; then
          case "$key" in
            q|Q) break 2 ;;
            " ") read -rsn1 -t 1000000 key 2>/dev/null < /dev/tty || true ;;
          esac
        fi
      fi
    done
  done
  if [ "$plain" -eq 0 ] && [ -t 1 ]; then
    _alt_leave
    _cursor_show
  fi
  return 0
}

anim_render() {
  local name="" out="" effect="rainbow" fps="" dir="" total=0 i=0 card="" tmpd="" size=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --effect)   effect="${2:-rainbow}"; shift 2 ;;
      --effect=*) effect="${1#--effect=}"; shift ;;
      --fps)      fps="${2:-}"; shift 2 ;;
      --fps=*)    fps="${1#--fps=}"; shift ;;
      -h|--help)  anim_usage; return 0 ;;
      -*)         shift ;;
      *)
        if [ -z "$name" ]; then
          name="$1"
        elif [ -z "$out" ]; then
          out="$1"
        fi
        shift ;;
    esac
  done
  [ -n "$name" ] || { echo "Usage: ff anim render <name> [out.gif] [--effect rainbow|scan|fire|none] [--fps N]"; return 1; }
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  local -a fr=()
  mapfile -t fr < <(_anim_frames_of "$dir")
  total=${#fr[@]}
  [ "$total" -gt 0 ] || { err "'$name' has no frames yet"; return 1; }
  if ! is_numeric "$fps" || [ "$fps" -lt 2 ] || [ "$fps" -gt 60 ]; then
    fps=$(_anim_fps_of "$dir")
  fi
  case "$effect" in
    rainbow|scan|fire|none) ;;
    *) effect="rainbow" ;;
  esac
  [ -n "$out" ] || out="$HOME/${name}.gif"
  _record_im >/dev/null 2>&1 || { err "ff anim render needs ImageMagick"; return 1; }
  command -v ffmpeg >/dev/null 2>&1 || { err "ff anim render needs ffmpeg"; return 1; }
  tmpd=$(mktemp -d "${TMPDIR:-/tmp}/ffanim.XXXXXX") || { err "Could not create a temp folder"; return 1; }
  CLEANUP_FILES+=("$tmpd")
  for ((i = 0; i < total; i++)); do
    card=$(fastfetch --config "$CONFIG_FILE" --logo-type file --logo "${fr[$i]}" --pipe true 2>/dev/null || true)
    card=$(printf '%s\n' "$card" | sed -e $'s/\033\\[[0-9;]*[a-zA-Z]//g' -e 's/\\[[0-9;]*m//g')
    _card_raster "$card" "$tmpd/f_$(printf '%04d' "$i").png" "$effect" "$i" "$total" \
      || { err "ImageMagick could not render frame $i"; return 1; }
  done
  _card_encode "$tmpd" "$fps" "$out" || { err "ffmpeg could not write $out"; return 1; }
  [ -f "$out" ] || { err "No output file was written"; return 1; }
  size=$(du -h "$out" 2>/dev/null | cut -f1)
  ok "Saved $out (${size:-?}) - $total frames at ${fps}fps"
  return 0
}

anim_activate() {
  local name="${1:-}" dir=""
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  if [ "$(_anim_frame_count "$dir")" -eq 0 ]; then
    err "'$name' has no frames yet"
    return 1
  fi
  printf '%s\n' "$name" > "$ACTIVE_ANIM_FILE" 2>/dev/null || { err "Could not save the active animation"; return 1; }
  ok "Animation '$name' is now your logo (run 'ff')"
  info "Turn it off with: ff anim off"
  return 0
}

anim_off() {
  rm -f "$ACTIVE_ANIM_FILE" 2>/dev/null || true
  ok "Animation turned off (your normal logo is back)"
  return 0
}

anim_remove() {
  local name="${1:-}" dir="" active=""
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  active=$(_anim_active_name)
  rm -rf "$dir" || { err "Could not remove $dir"; return 1; }
  if [ "$active" = "$name" ]; then
    rm -f "$ACTIVE_ANIM_FILE" 2>/dev/null || true
  fi
  ok "Removed animation '$name'"
  return 0
}

anim_cmd() {
  local sub="${1:-list}"
  shift || true
  case "$sub" in
    list|ls)              anim_list ;;
    new|create)           anim_new "$@" ;;
    add|frame|append)     anim_add "$@" ;;
    import|load)          anim_import "$@" ;;
    show|info)            anim_show "$@" ;;
    play|preview|run)     anim_play "$@" ;;
    render|gif|export)    anim_render "$@" ;;
    set|use|on|apply)     anim_activate "$@" ;;
    off|clear|none|stop)  anim_off ;;
    remove|rm|delete|del) anim_remove "$@" ;;
    help|-h|--help)       anim_usage ;;
    *) err "Unknown anim subcommand: $sub"; anim_usage; return 1 ;;
  esac
}

# ff record
_record_im() {
  if command -v convert >/dev/null 2>&1; then
    printf 'convert'
  elif command -v magick >/dev/null 2>&1; then
    printf 'magick'
  else
    return 1
  fi
}

_record_font() {
  local im="$1" f=""
  f=$("$im" -list font 2>/dev/null | sed -n 's/^[[:space:]]*Font: \(.*[Mm]ono[A-Za-z0-9-]*\)$/\1/p' | head -n 1)
  if [ -z "$f" ]; then
    f=$("$im" -list font 2>/dev/null | sed -n 's/^[[:space:]]*Font: //p' | head -n 1)
  fi
  printf '%s' "$f"
}

_hue_hex() {
  local h="${1:-0}" seg=0 f=0 r=40 g=40 b=40
  h=$((h % 360))
  [ "$h" -lt 0 ] && h=$((h + 360))
  seg=$((h / 60))
  f=$(((h % 60) * 255 / 60))
  case "$seg" in
    0) r=255; g=$f;   b=40 ;;
    1) r=$((255 - f)); g=255; b=40 ;;
    2) r=40;  g=255;  b=$f ;;
    3) r=40;  g=$((255 - f)); b=255 ;;
    4) r=$f;   g=40;  b=255 ;;
    *) r=255; g=40;  b=$((255 - f)) ;;
  esac
  printf '#%02x%02x%02x' "$r" "$g" "$b"
}

record_usage() {
  cat <<'RECHELP'
ff record - save your fetch as a shareable image or animation

  ff record [out.gif] [--fps N] [--seconds N] [--frames N] [--effect rainbow|scan|fire|none]

  out.gif  animated GIF by default; use .mp4/.webm for video
  --fps N      frames per second (2-60, default 10)
  --seconds N  length of the loop (default 3)
  --effect X   colour animation (rainbow, scan, fire, none)

Needs ImageMagick and ffmpeg.
RECHELP
}

# Shared card renderer: text -> PNG frame -> GIF/MP4
_card_text() {
  local card=""
  card=$(fastfetch --config "$CONFIG_FILE" --pipe true 2>/dev/null || true)
  # Pipe mode drops the ESC byte of colour blocks but keeps "[40m", so strip that debris.
  card=$(printf '%s\n' "$card" | sed -e $'s/\033\\[[0-9;]*[a-zA-Z]//g' -e 's/\\[[0-9;]*m//g')
  [ -n "$card" ] || return 1
  printf '%s' "$card"
}

_card_raster() {
  local text="$1" png="$2" effect="${3:-rainbow}" fidx="${4:-0}" ftot="${5:-1}"
  local imname="" font="" maxlen=0 nlines=0 pad=26 cw=9 ch=18 W=0 H=0
  local accent="#89b4fa" cfgc="" row=0 l="" color=""
  imname=$(_record_im) || return 1
  font=$(_record_font "$imname")
  local -a lines=()
  mapfile -t lines <<< "$text"
  for l in "${lines[@]}"; do
    [ "${#l}" -gt "$maxlen" ] && maxlen=${#l}
  done
  [ "$maxlen" -gt 0 ] || return 1
  [ "$maxlen" -gt 200 ] && maxlen=200
  nlines=${#lines[@]}
  W=$((maxlen * cw + pad * 2))
  H=$((nlines * ch + pad * 2))
  cfgc=$(jq_read -r '.logo.color."1" // ""' "$CONFIG_FILE" 2>/dev/null || true)
  case "$cfgc" in
    \#[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]) accent="$cfgc" ;;
  esac
  local -a args=(-size "${W}x${H}" "xc:#0e1116" -pointsize 14)
  [ -n "$font" ] && args+=(-font "$font")
  for l in "${lines[@]}"; do
    if [ -n "$l" ]; then
      case "$effect" in
        none)  color="$accent" ;;
        fire)  color=$(_hue_hex $((20 + row * 4 - fidx * 6))) ;;
        scan)  color=$(_hue_hex $((row * 5 + fidx * 12))) ;;
        *)     color=$(_hue_hex $((row * 14 + fidx * 9))) ;;
      esac
      args+=(-fill "$color" -annotate "+${pad}+$((pad + row * ch + 12))" "$l")
    fi
    row=$((row + 1))
  done
  "$imname" "${args[@]}" "$png" 2>/dev/null || return 1
  return 0
}

_card_encode() {
  local dir="$1" fps="$2" out="$3"
  command -v ffmpeg >/dev/null 2>&1 || return 1
  case "$out" in
    *.mp4|*.mkv|*.webm)
      ffmpeg -y -loglevel error -framerate "$fps" -i "$dir/f_%04d.png" -pix_fmt yuv420p "$out" ;;
    *)
      ffmpeg -y -loglevel error -framerate "$fps" -i "$dir/f_%04d.png" \
        -vf "split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3" \
        -loop 0 "$out" ;;
  esac
}

record_card() {
  local out="" fps=10 secs=3 frames=0 effect="rainbow" imname=""
  local card="" tmpd="" f=0 size=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --fps)      fps="${2:-10}"; shift 2 ;;
      --fps=*)    fps="${1#--fps=}"; shift ;;
      --seconds|--secs)  secs="${2:-3}"; shift 2 ;;
      --seconds=*|--secs=*) secs="${1#*=}"; shift ;;
      --frames)   frames="${2:-0}"; shift 2 ;;
      --frames=*) frames="${1#--frames=}"; shift ;;
      --effect)   effect="${2:-rainbow}"; shift 2 ;;
      --effect=*) effect="${1#--effect=}"; shift ;;
      -h|--help|help) record_usage; return 0 ;;
      -*) err "Unknown option: $1"; record_usage; return 1 ;;
      *) [ -z "$out" ] && out="$1"; shift ;;
    esac
  done
  is_numeric "$fps" && [ "$fps" -ge 2 ] && [ "$fps" -le 60 ] || fps=10
  is_numeric "$secs" && [ "$secs" -ge 1 ] && [ "$secs" -le 60 ] || secs=3
  is_numeric "$frames" || frames=0
  [ "$frames" -lt 2 ] && frames=$((fps * secs))
  [ "$frames" -gt 600 ] && frames=600
  case "$effect" in
    rainbow|scan|fire|none) ;;
    *) effect="rainbow" ;;
  esac
  imname=$(_record_im) || { err "ff record needs ImageMagick (install 'imagemagick', then run 'ff doctor --fix')"; return 1; }
  if ! command -v ffmpeg >/dev/null 2>&1; then
    err "ff record needs ffmpeg (install 'ffmpeg', then run 'ff doctor --fix')"
    return 1
  fi
  [ -n "$out" ] || out="$HOME/fastfetch-card.gif"
  card=$(_card_text) || { err "fastfetch printed nothing to record"; return 1; }
  tmpd=$(mktemp -d "${TMPDIR:-/tmp}/ffrecord.XXXXXX") || { err "Could not create a temp folder"; return 1; }
  CLEANUP_FILES+=("$tmpd")
  for ((f = 0; f < frames; f++)); do
    _card_raster "$card" "$tmpd/f_$(printf '%04d' "$f").png" "$effect" "$f" "$frames" \
      || { err "ImageMagick could not render frame $f"; return 1; }
  done
  _card_encode "$tmpd" "$fps" "$out" || { err "ffmpeg could not write $out"; return 1; }
  if [ ! -f "$out" ]; then
    err "No output file was written"
    return 1
  fi
  size=$(du -h "$out" 2>/dev/null | cut -f1)
  ok "Saved $out (${size:-?}) - $frames frames at ${fps}fps"
  info "Effect '$effect'. Share the file, or embed it in a README."
  return 0
}

# ff selftest
selftest_usage() {
  cat <<'STHELP'
ff selftest - check the whole tool without touching your real config

  ff selftest                Run every check
  ff selftest --only <word>  Run only checks whose name contains <word>
  ff selftest -v             Show command output for failed checks
  ff selftest --media        Also test GIF export (needs ffmpeg + ImageMagick)
  ff selftest --keep         Keep the temp folder and print its path

Every check runs in a throwaway HOME, so your config is never touched.
Exit code is 0 when every check passes. No terminal is needed.
STHELP
}

selftest_run() {
  local only="" verbose=0 keep=0 media=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -h|--help|help) selftest_usage; return 0 ;;
      --only)     only="${2:-}"; shift 2 ;;
      --only=*)   only="${1#--only=}"; shift ;;
      -v|--verbose) verbose=1; shift ;;
      --keep)     keep=1; shift ;;
      --media)    media=1; shift ;;
      *) shift ;;
    esac
  done
  command -v jq >/dev/null 2>&1 || { err "jq is required for selftest"; return 1; }
  local self="" sb="" st_pass=0 st_fail=0 good=0
  self="${BASH_SOURCE[0]:-$0}"
  if [ ! -f "$self" ]; then
    self=$(command -v fastfetch-config 2>/dev/null || true)
  fi
  if [ -z "$self" ] || [ ! -f "$self" ]; then
    err "Cannot find the fastfetch-config script to test"
    return 1
  fi
  sb=$(mktemp -d "${TMPDIR:-/tmp}/ffselftest.XXXXXX") || { err "Could not create a temp folder"; return 1; }
  [ "$keep" -eq 1 ] || CLEANUP_FILES+=("$sb")
  mkdir -p "$sb/.config" "$sb/.local/bin"

  _st_run() {
    HOME="$sb" XDG_CONFIG_HOME="$sb/.config" bash "$self" "$@" 2>&1
  }

  _st_report() {
    local name="$1" good="$2" detail="${3:-}"
    if [ -n "$only" ]; then
      case "$name" in *"$only"*) ;; *) return 0 ;; esac
    fi
    if [ "$good" -eq 1 ]; then
      st_pass=$((st_pass + 1))
      printf '  %bok%b    %s\n' "$C_GREEN" "$C_RST" "$name"
    else
      st_fail=$((st_fail + 1))
      printf '  %bfail%b  %s%s\n' "$C_RED" "$C_RST" "$name" "${detail:+ ($detail)}"
    fi
    return 0
  }

  _st_check() {
    local name="$1" expect="$2" needle="$3"
    shift 3
    local out="" rc=0 good=1
    out=$(_st_run "$@") || rc=$?
    case "$expect" in
      fail) [ "$rc" -eq 0 ] && good=0 ;;
      any)  ;;
      *)    [ "$rc" -ne 0 ] && good=0 ;;
    esac
    if [ -n "$needle" ]; then
      case "$out" in *"$needle"*) ;; *) good=0 ;; esac
    fi
    if [ "$good" -eq 0 ] && [ "$verbose" -eq 1 ]; then
      printf '%s\n' "$out" | head -n 6 | sed 's/^/        /'
    fi
    _st_report "$name" "$good" "exit $rc"
    return 0
  }

  printf '\n%bfastfetch-config selftest%b  %s\n' "$C_BOLD" "$C_RST" "$VERSION"
  printf '  %bsandbox: %s%b\n\n' "$C_DIM" "$sb" "$C_RST"

  _st_check "version prints"              ok   "$VERSION"     version
  _st_check "help prints"                 ok   "Usage:"       help
  _st_check "default config is JSON"      ok   '"modules"'    --print-default-config
  _st_check "config bootstraps"           ok   "Version:"     status
  _st_check "get reads a dot path"        ok   ""             get logo.type
  _st_check "set writes numeric path"     ok   "Set .logo.color.1" set .logo.color.1 red
  _st_check "get reads numeric path"      ok   "red"          get .logo.color.1
  _st_check "set rejects bad JSON"        fail "Could not set" set .logo.bogus "[1,2"
  _st_check "logo rejects missing file"   fail "File not found" logo /nope-test.mp4
  _st_check "gif rejects missing file"    fail "File not found" gif play /nope-test.mp4
  _st_check "interact needs a TTY"        fail "interactive terminal" interact
  _st_check "preset applies"              ok   ""             preset minimal
  _st_check "undo works"                  ok   "Undid"        undo
  _st_check "redo works"                  ok   "Redid"        redo
  _st_check "module list works"           ok   "modules"      module list
  _st_check "anim creates"                ok   "ready"        anim new demo --fps 8
  _st_check "anim adds frames"            ok   "Added frame"  anim add demo "  (o o)"
  _st_check "anim lists"                  ok   "demo"         anim list
  _st_check "anim shows"                  ok   "Frames: 2"    anim show demo
  _st_check "anim plays without TTY"      ok   "frame 1/2"    anim play demo --plain --frames 1
  _st_check "anim activates"              ok   "now your logo" anim set demo
  _st_check "anim turns off"              ok   "turned off"   anim off
  _st_check "rules add"                   ok   "Rule added"   rules add "host:*" "preset:minimal"
  _st_check "rules test matches"          ok   "MATCH"        rules test
  _st_check "rules list"                  ok   "host:"        rules list
  _st_check "rules toggles off"           ok   "off"          rules off
  _st_check "journal lists"               ok   "journal"      log list
  _st_check "journal note"                ok   "note added"   log note selftest
  _st_check "alias saves"                 ok   "Shortcut saved" alias set quick "preset minimal"
  _st_check "alias runs"                  ok   ""             quick
  _st_check "alias removes"               ok   "Removed"      alias remove quick
  _st_check "cache shows animations"      ok   "Animations:"  cache status
  _st_check "doctor sees animations"      ok   "animation"    doctor
  _st_check "diag runs"                   ok   "Animations:"  diag
  _st_check "lint runs"                   any  ""             lint

  _st_check "unknown command is caught"   fail "Did you mean 'tetris'" tetriss
  _st_check "unknown module is refused"   fail "Unknown module" module add bogus
  _st_check "unknown color is refused"    fail "Unknown color" color 1 notacolor
  _st_check "bare hex color works"        ok   "#ff8800"      color 1 ff8800
  _st_check "help filters by word"        ok   "alias set"    help alias
  _st_check "alias can't shadow a command" fail "already a command" alias set logo "preset minimal"
  _st_check "diff rejects missing backup" fail "not found"    diff nope

  # Rules that must not match, next to ones that must.
  _st_rule() {
    local want="$1" cond="$2" got=0 out=""
    rm -f "$sb/.config/fastfetch/rules.conf"
    _st_run rules add "$cond" "preset:minimal" >/dev/null || true
    out=$(COLUMNS=100 USER=kid FF_ST_VAR=yes _st_run rules apply) || true
    case "$out" in *"Applied 1 rule"*) got=1 ;; esac
    good=0; [ "$got" -eq "$want" ] && good=1
    _st_report "rule $cond $([ "$want" -eq 1 ] && echo matches || echo "doesn't match")" "$good"
  }
  _st_rule 1 "always"
  _st_rule 1 "user:kid"
  _st_rule 0 "user:someone-else"
  _st_rule 0 "host:no-such-host"
  _st_rule 1 "width:>80"
  _st_rule 0 "width:<80"
  _st_rule 1 "time:00:00-23:59"
  _st_rule 0 "day:nope"
  _st_rule 1 "env:FF_ST_VAR=yes"
  _st_rule 0 "env:FF_ST_VAR=no"
  rm -f "$sb/.config/fastfetch/rules.conf"

  # These compare the config file itself, since the messages can lie.
  local cfg="$sb/.config/fastfetch/config.jsonc" before="" dry=""
  _st_run preset minimal >/dev/null || true
  _st_run color 1 blue >/dev/null || true
  before=$(cat "$cfg")
  for dry in "reset" "undo" "redo" "restore nope" "import /nope" "random" "profile load nope" "clean 0"; do
    # shellcheck disable=SC2086
    _st_run --dry-run $dry >/dev/null || true
    good=0; [ "$before" = "$(cat "$cfg")" ] && good=1
    _st_report "--dry-run $dry changes nothing" "$good"
  done
  _st_run reset >/dev/null || true
  _st_run undo >/dev/null || true
  good=0; [ "$before" = "$(cat "$cfg")" ] && good=1
  _st_report "undo reverts a reset" "$good"

  # A symlinked rc file (stow, chezmoi) has to stay a symlink.
  mkdir -p "$sb/dotrepo"
  printf '# mine\n' > "$sb/dotrepo/bashrc"
  ln -sf "$sb/dotrepo/bashrc" "$sb/.bashrc"
  SHELL=/bin/bash _st_run autostart on >/dev/null || true
  SHELL=/bin/bash _st_run autostart off >/dev/null || true
  good=0; [ -L "$sb/.bashrc" ] && [ "$(sed '/^$/d' "$sb/dotrepo/bashrc")" = "# mine" ] && good=1
  _st_report "autostart keeps a symlinked rc file" "$good"

  # Compose: dotfiles must carry animations
  local dotdir="$sb/dots" rc=0 out=""
  out=$(_st_run dotfiles export "$dotdir") || rc=$?
  if [ "$rc" -eq 0 ] && [ -f "$dotdir/anims/demo/frame_0001.txt" ]; then
    _st_report "dotfiles export includes animations" 1
  else
    _st_report "dotfiles export includes animations" 0 "exit $rc"
    [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
  fi

  if command -v python3 >/dev/null 2>&1; then
    local pack="$sb/test.ffpack"
    rc=0; out=$(_st_run export "$pack") || rc=$?
    if [ "$rc" -eq 0 ] && [ -f "$pack" ] && tar -tzf "$pack" 2>/dev/null | grep -q "assets/anims/demo/"; then
      _st_report "ffpack export includes animations" 1
    else
      _st_report "ffpack export includes animations" 0 "exit $rc"
      [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
    fi
    rm -rf "$sb/.config/fastfetch/anims" "$sb/.config/fastfetch/.active_anim"
    rc=0; out=$(_st_run import "$pack") || rc=$?
    if [ "$rc" -eq 0 ] && [ -f "$sb/.config/fastfetch/anims/demo/frame_0001.txt" ]; then
      _st_report "ffpack import restores animations" 1
    else
      _st_report "ffpack import restores animations" 0 "exit $rc"
      [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
    fi
  else
    printf '  %bskip%b  ffpack checks (python3 missing)\n' "$C_DIM" "$C_RST"
  fi

  if [ "$media" -eq 1 ]; then
    if command -v ffmpeg >/dev/null 2>&1 && { command -v convert >/dev/null 2>&1 || command -v magick >/dev/null 2>&1; }; then
      rc=0; out=$(_st_run record "$sb/card.gif" --frames 3 --fps 3) || rc=$?
      if [ "$rc" -eq 0 ] && [ -f "$sb/card.gif" ]; then
        _st_report "record writes a GIF" 1
      else
        _st_report "record writes a GIF" 0 "exit $rc"
        [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
      fi
      rc=0; out=$(_st_run anim render demo "$sb/anim.gif") || rc=$?
      if [ "$rc" -eq 0 ] && [ -f "$sb/anim.gif" ]; then
        _st_report "anim render writes a GIF" 1
      else
        _st_report "anim render writes a GIF" 0 "exit $rc"
        [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
      fi
    else
      printf '  %bskip%b  record check (needs ffmpeg + ImageMagick)\n' "$C_DIM" "$C_RST"
    fi
  fi

  # Uninstall a copy, never the script under test.
  cp "$self" "$sb/.local/bin/fastfetch-config"
  printf '#!/usr/bin/env bash\nexec "$(dirname "$0")/fastfetch-config" "$@"\n' > "$sb/.local/bin/ff"
  printf '#!/bin/sh\necho real neofetch\n' > "$sb/.local/bin/neofetch"
  chmod +x "$sb/.local/bin/"*
  HOME="$sb" XDG_CONFIG_HOME="$sb/.config" bash "$sb/.local/bin/ff" uninstall --yes >/dev/null 2>&1 || true
  good=0; [ ! -e "$sb/.local/bin/ff" ] && [ ! -e "$sb/.local/bin/fastfetch-config" ] && [ -f "$cfg" ] && good=1
  _st_report "uninstall removes commands, keeps config" "$good"
  good=0; [ -e "$sb/.local/bin/neofetch" ] && good=1
  _st_report "uninstall leaves other programs alone" "$good"

  local total=$((st_pass + st_fail))
  printf '\n'
  if [ "$st_fail" -eq 0 ]; then
    printf '  %b%d/%d checks passed%b\n' "$C_GREEN_B" "$st_pass" "$total" "$C_RST"
    [ "$keep" -eq 1 ] && info "Sandbox kept at $sb"
    return 0
  fi
  printf '  %b%d/%d checks passed, %d failed%b\n' "$C_RED_B" "$st_pass" "$total" "$st_fail" "$C_RST"
  [ "$keep" -eq 1 ] && info "Sandbox kept at $sb"
  return 1
}

# Main dispatch
# Only commands whose writes go through jq_apply, or that check FF_DRY_RUN
# themselves. Anything else is refused rather than run for real.
_dry_run_supported() {
  case "${1:-}" in
    logo)
      case "${2:-}" in
        remove|rm|delete|del|install|ascii|art|blocks|braille|fetch|dl|download|url) return 1 ;;
        */*) return 1 ;; # would copy the file or download it
      esac ;;
    color)
      [ "${2:-}" != "audit" ] ;;
    backup|--backup)
      case "${2:-}" in remove|rm) return 1 ;; esac ;;
    chafa|kitty|image)
      case "${3:-}" in */*) return 1 ;; esac ;;
    osname-logo|os|osname|display|preset|style|recipe|recipes|\
    set|get|undo|redo|reset|restore|--restore|--restore=*|--backup=*|\
    module|modules|var|variable|logo-only|status|diff|uninstall) ;;
    *) _canonical_module "${1:-}" >/dev/null ;;
  esac
}

main() {
  if [ "${1:-}" = "--dry-run" ]; then
    FF_DRY_RUN=1
    shift
    if ! _dry_run_supported "$@"; then
      err "--dry-run can't preview 'ff $*', so nothing was run"
      return 1
    fi
  fi
  case "${1:-}" in
    version|--version|-V) echo "fastfetch-config $VERSION"; return 0 ;;
    print-default-config|--print-default-config) gen_default_config; return 0 ;;
    help|--help|-h)       show_help "${2:-}"; return $? ;;
    completions|completion) print_completions "${2:-}" "${3:-}"; return 0 ;;
    uninstall)            shift; uninstall_ff "$@"; return $? ;;
    selftest|self-test|smoke)
      shift; selftest_run "$@"; return $? ;;
    config-path|configpath) echo "$CONFIG_FILE"; return 0 ;;
    caps|capabilities|term-caps) print_term_caps; return 0 ;;
    doctor|check)      doctor "${2:-}"; return 0 ;;
  esac
  need_jq
  [ -d "$LOGOS_DIR" ] && [ -d "$BACKUP_DIR" ] && [ -d "$PROFILES_DIR" ] || mkdir -p "$LOGOS_DIR" "$BACKUP_DIR" "$PROFILES_DIR"
  [ -f "$CONFIG_FILE" ] || {
    gen_default_config > "$CONFIG_FILE"
    echo "Created default config at $CONFIG_FILE"
  }

  case "${1:-}" in
    logo)
      case "${2:-}" in
        preset) set_logo_preset "${3:-}" ;;
        fit) set_logo_fit ;;
        preview|show|info) preview_logo ;;
        width)    logo_width "${3:-}" ;;
        height)   logo_height "${3:-}" ;;
        size)     set_logo_size "${3:-}" "${4:-}" ;;
        padding|pad) set_logo_padding "${3:-}" "${4:-}" "${5:-}" ;;
        position|pos) set_logo_position "${3:-}" ;;
        install) install_custom_logos ;;
        remove|rm|delete|del) remove_custom_logo "${3:-}" ;;
        random|rand) set_random_logo ;;
        ascii|art|blocks|braille) shift 2; convert_logo_ascii "$@" ;;
        fetch|dl|download|url) shift 2; fetch_remote_logo "$@" ;;
        "")  echo "Current logo: $(get_logo)" ;;
        *)   set_logo "$2" "${3:-}" ;;
      esac ;;
    os|osname)
      case "${2:-}" in
        random|rand) set_osname_random ;;
        "")  echo "Current OS name: $(get_osname)" ;;
        *)   shift; set_osname "$*" ;;
      esac ;;
    youtube|yt)
      shift; set_youtube_logo "$@" ;;
    fetch)
      shift; manage_fetch_cmd "$@" ;;
    neofetch)
      shift; run_neofetch_compat "$@" ;;
    osname-logo)
      [ -z "${2:-}" ] && { echo "Usage: ff osname-logo <name> [logoname]"; exit 1; }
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
        off|hide|disable|remove|rm|none)
          remove_module colors ;;
        on|show|enable|add)
          add_module colors ;;
        toggle)
          toggle_module colors ;;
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
          apply_color_theme "${3:-list}" ;;
        gradient|grad)
          apply_color_gradient "${3:-list}" "${4:-}" ;;
        audit)
          shift 2; audit_colors "$@" ;;
        search) [ -z "${3:-}" ] && { echo "Usage: ff color search <term>"; exit 1; }
                search_colors "$3" ;;
        reset) reset_colors ;;
        *)
          [ -z "${2:-}" ] || [ -z "${3:-}" ] && { echo "Usage: ff color <slot(1-9)> <color>"; echo "       ff color off|on|toggle  (hide/show color blocks)"; echo "       ff color theme <name|list|random>"; echo "       ff color gradient <preset|c1> [c2]"; echo "       ff color audit [--fix] [--light|--dark]"; echo "       ff color list | reset"; exit 1; }
          set_color "$2" "$3" ;;
      esac ;;
    display)
      case "${2:-}" in
        tui|menu) tui_display 1 ;;
        ""|show|status|separator|sep|color|keycolor|bars|bar|keywidth|kw|icons|icon|frame|compact|responsive|auto-layout|reset)
          manage_display "${2:-}" "${3:-}" "${4:-}" ;;
        *)
          shift; quick_module_cmd display "$@" ;;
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
          echo "Usage: ff chafa [on|off|raw|fit|size] [file]" ;;
        *)
          if _resolve_logo_file "$2" 1 >/dev/null 2>&1; then
            set_chafa on "$2"
          else
            echo "Unknown option: $2"; echo "Usage: ff chafa [on|off|raw|fit|size] [file]"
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
          echo "Usage: ff kitty [on|icat|direct|protocol|off|size] [file]" ;;
        *)
          if _resolve_logo_file "$2" 1 >/dev/null 2>&1; then
            set_kitty on "$2"
          else
            echo "Unknown option: $2"
            echo "Usage: ff kitty [on|icat|direct|protocol|off|size] [file]"
          fi ;;
      esac ;;
    gif|video)
      case "${2:-}" in
        play|preview|--audio|--once|--no-loop|--volume|--volume=*|--vol|--vol=*|--fps|--fps=*|--speed|--speed=*|--start|--start=*|--duration|--duration=*|"")
          shift
          local _gv_file="" _gv_audio=0 _gv_fps="" _gv_loop=1 _gv_vol="${FF_AUDIO_VOL:-100}" _gv_spd="${FF_VIDEO_SPEED:-1}" _gv_start="${FF_VIDEO_START:-0}" _gv_dur="${FF_VIDEO_DURATION:-0}" _ga=""
          while [ $# -gt 0 ]; do
            _ga="$1"; shift
            case "$_ga" in
              play|preview) ;;
              --audio|-a) _gv_audio=1 ;;
              --once|--no-loop|-1) _gv_loop=0 ;;
              --volume|--vol) [ $# -gt 0 ] && { _gv_vol="$1"; shift; } ;;
              --volume=*|--vol=*) _gv_vol="${_ga#*=}" ;;
              --fps) [ $# -gt 0 ] && { _gv_fps="$1"; shift; } ;;
              --fps=*) _gv_fps="${_ga#--fps=}" ;;
              --speed) [ $# -gt 0 ] && { _gv_spd="$1"; shift; } ;;
              --speed=*) _gv_spd="${_ga#--speed=}" ;;
              --start) [ $# -gt 0 ] && { _gv_start=$(_parse_time_sec "$1"); shift; } ;;
              --start=*) _gv_start=$(_parse_time_sec "${_ga#--start=}") ;;
              --duration) [ $# -gt 0 ] && { _gv_dur=$(_parse_time_sec "$1"); shift; } ;;
              --duration=*) _gv_dur=$(_parse_time_sec "${_ga#--duration=}") ;;
              *) [ -z "$_gv_file" ] && _gv_file="$_ga" ;;
            esac
          done
          FF_VIDEO_LOOP="$_gv_loop" FF_AUDIO_VOL="$_gv_vol" FF_VIDEO_SPEED="$_gv_spd" FF_VIDEO_START="$_gv_start" FF_VIDEO_DURATION="$_gv_dur" play_gif_fetch "$_gv_file" "$_gv_audio" "$_gv_fps" ;;
        *) set_gif "$2" ;;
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
            echo "Unknown option: $2"; echo "Usage: ff image [on|raw|off|<file>]"
          fi ;;
      esac ;;
    status)
      _print_config_summary
      echo "Custom logos dir: $LOGOS_DIR"
      cols=$(get_colors)
      if [ -n "$cols" ]; then
        echo "Logo colors:"
        while IFS= read -r line; do
          echo -e "  $(_hex_swatch "${line#*: }") $line"
        done <<< "$cols"
      fi
      echo "Modules: $(list_modules | tr '\n' ' ')" ;;
    stats) show_stats ;;
    info)
      case "${2:-}" in
        off|hide|disable|remove|rm|none|clear) clear_all_modules ;;
        on|show|enable|default|reset|restore)  apply_preset default ;;
        *) show_stats ;;
      esac ;;
    logo-only|logoonly|player|clear-info|noinfo|no-info)
      clear_all_modules ;;
    clean)
      days="${2:-30}"
      is_numeric "$days" || { echo "Error: days must be a positive integer"; exit 1; }
      clean_backups "$days" ;;
    diff)
      diff_config "${2:-}" ;;
    search)
      [ -z "${2:-}" ] && { echo "Usage: ff search <term>"; exit 1; }
      search_config "$2" ;;
    undo) undo_last "${2:-}" ;;
    redo) redo_last ;;
    history|timeline) tui_history_browser "${2:-}" ;;
    style|recipe|recipes) apply_style_recipe "${2:-list}" ;;
    card|flex) show_spec_card ;;
    clock) shift; run_clock_mode "$@" ;;
    copy|clip|clipboard) copy_snapshot "${2:-txt}" ;;
    tui-theme|accent) set_tui_accent "${2:-status}" ;;
    get)  get_config_path "${2:-.}" ;;
    set)
      [ -z "${2:-}" ] || [ $# -lt 3 ] && { echo "Usage: ff set <dot.path> <value>"; exit 1; }
      local _set_p="$2"; shift 2
      set_config_path "$_set_p" "$*" ;;
    snapshot|snap) export_snapshot "${2:-svg}" "${3:-}" ;;
    lint) lint_config "${2:-}" ;;
    cache) manage_cache "${2:-status}" ;;
    autostart) manage_autostart "${2:-status}" ;;
    watch|--watch) run_watch_mode "${2:-2}" ;;
    dotfiles) manage_dotfiles "${2:-export}" "${3:-}" ;;
    workspace|profiles) tui_workspace_hub 1 ;;
    edit) edit_config ;;
    preview) fastfetch --config "$CONFIG_FILE" ;;
    module|var|variable|modules)
      case "${2:-}" in
        list|"") echo "Current modules:"; list_modules ;;
        clear|none|empty|off)
          clear_all_modules ;;
        add)
          [ -z "${3:-}" ] && { echo "Usage: ff module add <name>"; exit 1; }
          shift 2; add_module "$*" ;;
        custom)
          [ -z "${3:-}" ] || [ $# -lt 4 ] && { echo "Usage: ff module custom <label> <text>"; exit 1; }
          local _mc_lbl="$3"; shift 3
          add_custom_module "$_mc_lbl" "$*" ;;
        cmd|command)
          [ -z "${3:-}" ] || [ $# -lt 4 ] && { echo "Usage: ff module cmd <label> \"<shell-command>\""; exit 1; }
          local _md_lbl="$3"; shift 3
          add_command_module "$_md_lbl" "$*" ;;
        remove|rm|hide)
          [ -z "${3:-}" ] && { echo "Usage: ff module remove <name|all>"; exit 1; }
          shift 2; remove_module "$*" ;;
        move|mv|reorder)
          [ -z "${3:-}" ] || [ -z "${4:-}" ] && { echo "Usage: ff module move <name> <position>"; exit 1; }
          is_numeric "$4" || { echo "Error: position must be a positive integer"; exit 1; }
          move_module "$3" "$4" ;;
        set)   [ -z "${3:-}" ] || [ -z "${4:-}" ] || [ -z "${5:-}" ] && { echo "Usage: ff module set <name> <key> <value>"; exit 1; }
               set_module "$3" "$4" "$5" ;;
        eset)  [ -z "${3:-}" ] || [ -z "${4:-}" ] && { echo "Usage: ff module eset <keyname> <formatname>"; exit 1; }
               local nlow; nlow=$(printf '%s' "$3" | tr '[:upper:]' '[:lower:]')
               [ "$(module_exists "$nlow")" -eq 0 ] && { echo "Module '$3' not found"; exit 1; }
               set_module "$nlow" "key" "$3"
               set_module "$nlow" "format" "$4"
               echo "Easy-set complete: $3 -> $4" ;;
        reset)
          if [ "${3:-}" = "all" ]; then
            apply_preset default
          elif [ -n "${3:-}" ]; then
            shift 2; reset_module "$*"
          else echo "Usage: ff module reset <all|module-name>"; fi ;;
        show|get) [ -z "${3:-}" ] && { echo "Usage: ff module show <name>"; exit 1; }
                  shift 2; show_module "$*" ;;
        toggle)  [ -z "${3:-}" ] && { echo "Usage: ff module toggle <name>"; exit 1; }
                 shift 2; toggle_module "$*" ;;
        *) echo "Unknown subcommand: ${2:-}"; echo "Usage: ff module [list|add|custom|cmd|remove|clear|toggle|move|set|eset|show|reset]"; exit 1 ;;
      esac ;;
    reset)
      if [ -n "${2:-}" ]; then
        if [ "$2" = "all" ]; then
          apply_preset default
        else
          shift; reset_module "$*"
        fi
      else reset_config; fi ;;
    backup|--backup)
      case "${2:-}" in
        list) list_backups ;;
        "")  backup_config ;;
        remove|rm) remove_backup "${3:-}" ;;
        *) backup_config "$2" ;;
      esac ;;
    --backup=*)
      backup_config "${1#--backup=}" ;;
    restore|--restore)
      [ -z "${2:-}" ] && { echo "Usage: ff restore <name>"; echo "       ff restore list"; exit 1; }
      case "${2:-}" in list) list_backups ;; *) restore_config "$2" ;; esac ;;
    --restore=*)
      case "${1#--restore=}" in list) list_backups ;; *) restore_config "${1#--restore=}" ;; esac ;;
    export|export-config) export_config "${2:-}" ;;
    import|import-config)
      [ -z "${2:-}" ] && { echo "Usage: ff import <file>"; exit 1; }
      import_config "$2" ;;
    diag|diagnostics) show_diag ;;
    update)
      case "${2:-}" in
        check|--check|-c) self_update check "${3:-}" ;;
        --force|-f|force) self_update force "${3:-}" ;;
        testing|test)
          case "${3:-}" in
            --force|-f|force) self_update force testing ;;
            check|--check|-c) self_update check testing ;;
            *)                self_update "${3:-}" testing ;;
          esac ;;
        --help|-h|help) echo "Usage: ff update [check] [testing] [--force]"; echo "  update              Download and install latest stable"; echo "  update --force      Force reinstall latest stable"; echo "  update testing      Download and install latest testing build"; echo "  update check        Check for updates without installing"; echo "On a testing build, 'ff update' switches back to the stable build." ;;
        "") self_update ;;
        *) echo "Unknown option: ${2:-}"; echo "Usage: ff update [check] [testing] [--force]" ;;
      esac ;;
    tui|interactive|menu) tui_menu ;;
    studio) tui_fx_studio 1 ;;
    arcade) tui_fx_studio 2 ;;
    toggle-fx|fx-toggle)
      run_ff_fx toggle "${2:-}" ;;
    fx|effect|effects)
      shift; run_ff_fx "$@" ;;
    grab|hand|snatch)
      run_ff_fx hand ;;
    3d|spin|holo)
      run_ff_fx 3d ;;
    chomp|eat|pacman)
      run_ff_fx chomp ;;
    laser|beam)
      run_ff_fx laser ;;
    gravity|physics|shatter)
      run_ff_fx gravity ;;
    vortex|blackhole|singularity)
      run_ff_fx vortex ;;
    fireworks|celebrate|sparks)
      run_ff_fx fireworks ;;
    pulse|sysmon|monitor)
      run_ff_fx pulse ;;
    matrix)
      run_ff_fx matrix ;;
    glitch|cyberpunk)
      run_ff_fx glitch ;;
    wave|ripple)
      run_ff_fx wave ;;
    rainbow|prism)
      run_ff_fx rainbow ;;
    fire|flame)
      run_ff_fx fire ;;
    game|games|play)
      shift; run_ff_game "$@" ;;
    doom|raycaster|3dmaze)
      run_ff_game doom ;;
    snake)
      run_ff_game snake ;;
    breakout|brick|bricks)
      run_ff_game breakout ;;
    pong|pingpong)
      run_ff_game pong ;;
    tetris)
      run_ff_game tetris ;;
    invaders|spaceinvaders)
      run_ff_game invaders ;;
    2048|tiles)
      run_ff_game 2048 ;;
    flappy)
      run_ff_game flappy ;;
    life|conway)
      run_ff_game life ;;
    sync-theme|--sync-theme)
      sync_theme "${2:-auto}" ;;
    --sync-theme=*)
      sync_theme "${1#--sync-theme=}" ;;
    interact|sandbox)
      shift
      run_ff_interact "$@" ;;
    _interact-dump)
      local _ic1="" _ikc="" _itc="" _ipt="" _ipl="" _ipr=""
      IFS=$'\x1f' read -r _ic1 _ikc _itc _ipt _ipl _ipr < <(jq_read -r '[(.logo.color."1" // ""), (.display.color.keys // ""), (.display.color.title // ""), ((.logo.padding.top // 0) | tostring), ((.logo.padding.left // 2) | tostring), ((.logo.padding.right // 4) | tostring)] | map(tostring) | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf '\x1f\x1f\x1f0\x1f2\x1f4')
      printf 'COLORS\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_ic1" "$_ikc" "$_itc" "$_ipt" "$_ipl" "$_ipr"
      _capture_ff_logo_ansi
      printf '__FF_MODS__\n'
      jq_read -r '.modules[]? | if type == "string" then . elif (.type == "custom" and .key == "OS") then "os" elif .type == "custom" then ("custom:" + (.key // "")) else (.type // "custom") end' "$CONFIG_FILE" 2>/dev/null || true ;;
    _interact-custom-set)
      local _cidx="${2:--1}" _ckey="${3:-Note}" _cval="${4:-}"
      if is_numeric "$_cidx" && [ "$_cidx" -ge 0 ]; then
        jq_apply --argjson i "$_cidx" --arg k "$_ckey" --arg v "$_cval" \
          'if (.modules[$i] | type) == "object" and .modules[$i].type == "custom" then .modules[$i].format = $v | (if ($k != "" and (.modules[$i].key // "") == "") then .modules[$i].key = $k else . end) else .modules[$i] = {type: "custom", key: $k, format: $v} end'
      else
        jq_apply --arg k "$_ckey" --arg v "$_cval" '.modules += [{type: "custom", key: $k, format: $v}]'
      fi ;;
    _interact-del-idx)
      local _didx="${2:-}"
      if is_numeric "$_didx"; then
        jq_apply --argjson i "$_didx" 'if $i >= 0 and $i < (.modules | length) then .modules = (.modules[:$i] + .modules[$i+1:]) else . end'
      fi ;;
    _interact-swap-idx)
      local _si="${2:-}" _sj="${3:-}"
      if is_numeric "$_si" && is_numeric "$_sj"; then
        swap_module_idx "$_si" "$_sj"
      fi ;;
    _interact-add)
      [ -n "${2:-}" ] && add_module "$2" >/dev/null 2>&1 || true ;;
    anim|animation|animations)
      shift; anim_cmd "$@" ;;
    record|card-record|rec)
      shift; record_card "$@" ;;
    rules|context|contexts)
      shift; rules_cmd "$@" ;;
    log|journal|changelog)
      shift; journal_cmd "$@" ;;
    alias|aliases|shortcut|shortcuts)
      shift; alias_cmd "$@" ;;
    create|automate)
      if [ ! -t 1 ] || [ ! -t 0 ]; then
        err "ff create needs an interactive terminal"
        return 1
      fi
      tui_create_hub 1 ;;
    gallery|browse|logos) gallery "${2:-}" ;;
    preset) apply_preset "${2:-}" ;;
    profile) manage_profile "${2:-}" "${3:-}" "${4:-}" ;;
    random|shuffle) shuffle_setup ;;
    bench|benchmark) bench_fastfetch "${2:-5}" ;;
    *)
      if [ -n "${1:-}" ] && [[ "$1" != -* ]]; then
        local _qmod=""
        if _qmod=$(_canonical_module "$1"); then
          shift
          quick_module_cmd "$_qmod" "$@"
          return $?
        elif [ -n "${2:-}" ] && _qmod=$(_canonical_module "$1 $2"); then
          shift 2
          quick_module_cmd "$_qmod" "$@"
          return $?
        fi
      fi
      # Personal shortcut? (`ff alias set night 'color theme nord'` then `ff night`)
      if [ -n "${1:-}" ] && [ "${FF_ALIAS_DEPTH:-0}" -lt 5 ]; then
        local _alias_line=""
        if _alias_line=$(_alias_lookup "$1"); then
          shift
          local -a _aw=()
          read -r -a _aw <<< "$_alias_line"
          FF_ALIAS_DEPTH=$(( ${FF_ALIAS_DEPTH:-0} + 1 )) main "${_aw[@]}" "$@"
          return $?
        fi
      fi
      # fastfetch only takes options, so any other word is a typo.
      if [ -n "${1:-}" ] && [[ "$1" != -* ]]; then
        local _guess=""
        _guess=$(_suggest_command "$1")
        err "Unknown command '$1'.${_guess:+ Did you mean '$_guess'?}"
        echo "Run 'ff help' to see what's available." >&2
        return 1
      fi
      # Context rules switch profile/theme/logo when the place or time changes.
      _rules_autorun
      # An active animation replaces the logo on a plain `ff` run.
      if [ $# -eq 0 ] && [ -t 1 ] && [ -s "$ACTIVE_ANIM_FILE" ]; then
        local _aname=""
        _aname=$(_anim_active_name)
        if [ -n "$_aname" ] && _anim_resolve "$_aname" >/dev/null 2>&1; then
          anim_play "$_aname"
          return $?
        fi
      fi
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
  if [ "${FF_CHANNEL:-}" = "testing" ]; then
    local vtmp="$BIN_DIR/.ffver.$$"
    sed 's/^VERSION="[^"]*"$/VERSION="git-testing"/' "$tmp_cfg" > "$vtmp" && mv -f "$vtmp" "$tmp_cfg"
  fi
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

  local tmp_fetch="$BIN_DIR/.fetch.tmp.$$"
  cat > "$tmp_fetch" << 'FETCHALIAS'
#!/usr/bin/env bash
_self_dir=$(cd "$(dirname "$0")" && pwd)
_find_real() {
  local p=""
  IFS=: read -r -a _dirs <<< "$PATH"
  for p in "${_dirs[@]}"; do
    [ -z "$p" ] && continue
    [ "$p" = "$_self_dir" ] && continue
    [ -x "$p/$1" ] && { printf '%s' "$p/$1"; return 0; }
  done
  return 1
}
case "${1:-}" in
  tui|menu|interactive|gallery|browse|logo|logos|list-logos|speed|spin|size|depth|light|shading|shading-mode|solid-edges|box|title|color|colors|separator|sep|field|fields|module|modules|custom|status|edit|backup|undo|reset|style|\
  os|osname|host|kernel|uptime|packages|pkgs|shell|cpu|gpu|memory|ram|mem|disk|battery|bat|de|wm|terminal|term|localip|ip|publicip|display|res|resolution)
    exec "$_self_dir/fastfetch-config" fetch "$@" ;;
  *)
    if _real=$(_find_real fetch); then
      exec "$_real" "$@"
    fi
    case "${1:-}" in
      default|minimal|dev|laptop|compact-nerd|pfetch|neofetch|hardware|server|full)
        exec "$_self_dir/fastfetch-config" fetch style "$@" ;;
      *)
        exec "$_self_dir/fastfetch-config" "$@" ;;
    esac ;;
esac
FETCHALIAS
  chmod +x "$tmp_fetch"
  mv -f "$tmp_fetch" "$BIN_DIR/fetch"
  ok "Installed fetch config wrapper -> $BIN_DIR/fetch"

  local tmp_nf="$BIN_DIR/.neofetch.tmp.$$"
  cat > "$tmp_nf" << 'NFALIAS'
#!/usr/bin/env bash
_self_dir=$(cd "$(dirname "$0")" && pwd)
_find_real() {
  local p=""
  IFS=: read -r -a _dirs <<< "$PATH"
  for p in "${_dirs[@]}"; do
    [ -z "$p" ] && continue
    [ "$p" = "$_self_dir" ] && continue
    [ -x "$p/$1" ] && { printf '%s' "$p/$1"; return 0; }
  done
  return 1
}
case "${1:-}" in
  tui|menu|interactive|gallery|browse|logo|logos|list-logos|color|colors|separator|sep|backend|image|module|modules|preset|apply|import|status|edit|backup|undo|reset|real|\
  os|osname|distro|host|model|kernel|uptime|packages|pkgs|pkg|shell|cpu|gpu|memory|ram|mem|disk|battery|bat|batt|de|wm|wmtheme|wm_theme|theme|icons|terminal|term|terminalfont|termfont|term_font|localip|ip|local_ip|publicip|pubip|public_ip|display|res|resolution|song|music|player|users|locale)
    exec "$_self_dir/fastfetch-config" neofetch "$@" ;;
  *)
    if _real=$(_find_real neofetch); then
      exec "$_real" "$@"
    fi
    exec "$_self_dir/fastfetch-config" neofetch --compat "$@" ;;
esac
NFALIAS
  chmod +x "$tmp_nf"
  mv -f "$tmp_nf" "$BIN_DIR/neofetch"
  trap - EXIT INT TERM
  ok "Installed neofetch config wrapper -> $BIN_DIR/neofetch"
}

# Config setup
setup_config() {
  mkdir -p "$CONFIG_DIR" "$LOGOS_DIR" "$CONFIG_DIR/backups"
  rm -f "$CONFIG_DIR/.scaled_logo_cache" "$CONFIG_DIR/.scaled_logo_meta" "$CONFIG_DIR/.fast_meta" 2>/dev/null || true

  if [ -f "$CONFIG_DIR/config.jsonc" ] && { [[ " $* " == *" -nodelete "* ]] || [[ " $* " == *" --nodelete "* ]]; }; then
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
  "$BIN_DIR/fastfetch-config" logo install >/dev/null 2>&1 || true
  ok "Logos directory ready -> $LOGOS_DIR"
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

# Main
for _arg in "$@"; do
  case "$_arg" in
    -h|--help)
      cat <<EOF
fastfetch-config installer ($VERSION)

Usage: install-ff.sh [options]

Options:
  -nodelete, --nodelete            Preserve existing config.jsonc instead of overwriting
  -nix-declarative, --nix-declarative  Skip imperative Nix package installs
  -V, --version                    Show installer version and exit
  -h, --help                       Show this help message and exit
EOF
      exit 0 ;;
    -V|--version)
      echo "fastfetch-config installer $VERSION"
      exit 0 ;;
  esac
done

echo ""
echo -e "  ${BOLD}fastfetch-config $VERSION${NC} by aaronYTDev & Madrinth"
echo ""

detect_distro
install_deps "$@"
install_scripts
setup_config "$@"

setup_path

echo ""
echo -e "${GREEN}Done.${NC} Open a new shell, or run: source ${RC_FILE:-~/.bashrc}"
echo ""
echo "  ff             run fastfetch"
echo "  ff tui         change things from a menu"
echo "  ff help        the main commands"
echo "  ff uninstall   if you hate it"
echo ""
