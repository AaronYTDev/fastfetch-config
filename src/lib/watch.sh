# ── Lightweight Zero-Flicker Watch Mode (ideal for tmux sidebars) ──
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

