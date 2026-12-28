# ── Change Journal (ff log) ───────────────────────────────────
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

