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

