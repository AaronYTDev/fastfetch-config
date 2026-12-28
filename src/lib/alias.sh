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

