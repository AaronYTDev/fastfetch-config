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
#@include src/py/module_profile.py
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

