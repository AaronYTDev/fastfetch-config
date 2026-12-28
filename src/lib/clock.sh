# ── Crisp Big-Font Digital Clock (`ff clock [12h|24h] [--once]`) ──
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
#@include src/py/clock.py
PYCLOCK
}

