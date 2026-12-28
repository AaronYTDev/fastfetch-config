#!/usr/bin/env bash
# My god, what are you doing!?
# Stop messing with the code!
# ...or don't, I'm a script, not a cop.
set -euo pipefail

VERSION="@VERSION@"
# install-ff-testing.sh sets FF_CHANNEL=testing instead of duplicating this whole file.
if [ "${FF_CHANNEL:-}" = "testing" ]; then
  VERSION="git-testing"
fi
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

# ── Default config JSON ───────────────────────────────────
# The default config lives in one place only: the tool itself.
gen_default_config() {
  if [ -x "$BIN_DIR/fastfetch-config" ]; then
    "$BIN_DIR/fastfetch-config" --print-default-config
    return $?
  fi
  die "Cannot print the default config: $BIN_DIR/fastfetch-config is missing"
}

# ── Embed fastfetch-config script ────────────────────────────
install_scripts() {
  mkdir -p "$BIN_DIR"
  local tmp_cfg="$BIN_DIR/.fastfetch-config.tmp.$$"
  local tmp_ff="$BIN_DIR/.ff.tmp.$$"
  local tmp_fetch="$BIN_DIR/.fetch.tmp.$$"
  local tmp_nf="$BIN_DIR/.neofetch.tmp.$$"
  trap 'rm -f "$tmp_cfg" "$tmp_ff" "$tmp_fetch" "$tmp_nf" 2>/dev/null || true' EXIT INT TERM

  cat > "$tmp_cfg" << 'FFSCRIPT'
#@include src/ff.sh
FFSCRIPT
  if [ "${FF_CHANNEL:-}" = "testing" ]; then
    local vtmp="$BIN_DIR/.ffver.$$"
    sed 's/^VERSION="[^"]*"$/VERSION="git-testing"/' "$tmp_cfg" > "$vtmp" && mv -f "$vtmp" "$tmp_cfg"
  fi
  chmod +x "$tmp_cfg"
  mv -f "$tmp_cfg" "$BIN_DIR/fastfetch-config"
  ok "Installed fastfetch-config -> $BIN_DIR/fastfetch-config"

  cat > "$tmp_ff" << 'FFALIAS'
#@include src/wrappers/ff.sh
FFALIAS
  chmod +x "$tmp_ff"
  mv -f "$tmp_ff" "$BIN_DIR/ff"
  ok "Installed ff alias -> $BIN_DIR/ff"

  local tmp_fetch="$BIN_DIR/.fetch.tmp.$$"
  cat > "$tmp_fetch" << 'FETCHALIAS'
#@include src/wrappers/fetch.sh
FETCHALIAS
  chmod +x "$tmp_fetch"
  mv -f "$tmp_fetch" "$BIN_DIR/fetch"
  ok "Installed fetch config wrapper -> $BIN_DIR/fetch"

  local tmp_nf="$BIN_DIR/.neofetch.tmp.$$"
  cat > "$tmp_nf" << 'NFALIAS'
#@include src/wrappers/neofetch.sh
NFALIAS
  chmod +x "$tmp_nf"
  mv -f "$tmp_nf" "$BIN_DIR/neofetch"
  trap - EXIT INT TERM
  ok "Installed neofetch config wrapper -> $BIN_DIR/neofetch"
}

# ── Config setup ────────────────────────────────────────────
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

# ── Main ────────────────────────────────────────────────────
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
echo -e "    ff                      Run fastfetch with your config (zero-overhead responsive layout)"
echo -e "    ff tui                  Centered truecolor TUI menu (mouse + keyboard + [/] palette + [C] accent)"
echo -e "    ff style <recipe|list>  One-command curated styles (minimal-mac, cyberpunk, nordic, ...)"
echo -e "    ff card                 Instant truecolor hardware spec card (CPU/RAM/Disk/Battery/Top Procs)"
echo -e "    ff record out.gif       Save your fetch as an animated GIF/MP4 share card"
echo -e "    ff anim new <name>      Build and play your own animated ASCII logo"
echo -e "    ff clock [12h|24h]      Centered big-font digital clock with live system mini-strip"
echo -e "    ff copy [txt|md|ansi]   Copy fastfetch output directly to clipboard (native + OSC 52 SSH)"
echo -e "    ff color gradient <p>   Smooth 6-stop truecolor RGB gradient across logo, keys & 3D FX"
echo -e "    ff logo ascii|fetch     Convert images to terminal art or fetch GitHub/URL logos"
echo -e "    ff history              Interactive Undo Time-Machine browser (preview, diff & restore)"
echo -e "    ff tui-theme <accent>   Switch TUI accent theme (cyan/lavender/emerald/amber/rose/mono)"
echo -e "    ff lint [--fix]         Config health score (0-100) with auto-repair"
echo -e "    ff bench --modules      Per-module millisecond latency profiler"
echo -e "    ff snapshot svg         Render a shareable truecolor SVG terminal card"
echo -e "    ff display bars|frame|icons|responsive  Customize bars, frames, icons & auto-layout"
echo -e "    ff color theme <name>   Apply 1 of 18 themes (+ WCAG 'color audit --fix')"
echo -e "    ff --sync-theme         Auto-sync contrast-checked theme from wallpaper/thumbnail"
echo -e "    ff export/import .ffpack Portable config + asset + FX + YouTube bundle"
echo -e "    ff profile <save|load|clone|rename|diff|export>  Full profile workflow"
echo -e "    ff undo [list|N] / redo 20-step config undo & redo history"
echo -e "    ff get/set <path> [val] Read or edit any JSONC dot-path directly"
echo -e "    ff autostart on|off     Guarded interactive shell startup hook"
echo -e "    ff watch [sec]          Zero-flicker auto-refreshing monitor"
echo -e "    ff cache [status|prune] Inspect disk usage & safely prune stale caches"
echo -e "    ff dotfiles export      Export clean git/stow-ready config + lightweight logos"
echo -e "    ff caps                 Inspect Terminal Capability & Auto-Fallback Matrix"
echo -e "    ff preset <name>        default/minimal/dev/laptop/compact-nerd/hardware/server/full"
echo -e "    ff module custom|cmd    Add custom text or dynamic shell command modules"
echo -e "    ff cpu \"custom text\"    Quick-set any module (gpu, ram, kernel, host, ...)"
echo -e "    ff gallery              Browse built-in & custom logos (mouse + arrow keys)"
echo -e "    ff youtube search [q]   Interactive YouTube Search TUI"
echo -e "    ff completions install  Install bash, zsh, or fish tab completions"
echo -e "    ff update [check|testing]  Update stable or testing builds"
echo ""
echo -e "  ${YELLOW}To get started:${NC}"
echo -e "    source ${RC_FILE:-~/.bashrc}     # reload PATH"
echo -e "    ff tui               # open the interactive TUI"
echo -e "    ff lint              # check config health"
echo -e "    ff logo arch         # set a built-in logo"
echo ""
if [ -t 0 ]; then
  echo "Press enter to exit..."
  read -r _ </dev/tty 2>/dev/null || true
fi
echo ""
