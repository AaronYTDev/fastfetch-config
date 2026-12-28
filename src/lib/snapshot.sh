# ── Export Fetch Snapshot (SVG Terminal Card / ANSI / Markdown / Plain Text) ──
export_snapshot() {
  local fmt="${1:-svg}" out="${2:-}"
  case "$fmt" in
    svg|ansi|md|markdown|txt|text) ;;
    *)
      echo "Usage: fastfetch-config snapshot <svg|ansi|md|txt> [output-file]"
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
#@include src/py/snapshot_svg.py
PYSVG
      ok "Rendered SVG terminal card -> $out" ;;
  esac
}

