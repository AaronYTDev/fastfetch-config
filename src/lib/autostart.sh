# ── Shell Startup Integration Manager (Interactive-Safe, NixOS-Safe) ──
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
        ' "$rc_file" > "$tmp_rc" && mv -f "$tmp_rc" "$rc_file"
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
      ok "Enabled guarded interactive autostart ('$ff_cmd') in $rc_file" ;;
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
      ' "$rc_file" > "$tmp_rc" && mv -f "$tmp_rc" "$rc_file"
      ok "Removed autostart block from $rc_file" ;;
    *)
      echo "Usage: fastfetch-config autostart <status|on|off>"
      return 1 ;;
  esac
}

