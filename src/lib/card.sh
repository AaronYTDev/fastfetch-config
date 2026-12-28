# ── Instant Spec Card (`ff card` / `ff flex`) ──────────────────
show_spec_card() {
  command -v python3 &>/dev/null || { show_stats; return 0; }
  local cfg_raw=""
  cfg_raw=$(strip_jsonc "$CONFIG_FILE" 2>/dev/null || cat "$CONFIG_FILE" 2>/dev/null || echo "{}")
  FF_CARD_CFG="$cfg_raw" FF_CARD_ACC="$TUI_ACCENT_NAME" FF_CARD_VER="$VERSION" python3 - << 'PYCARD'
#@include src/py/spec_card.py
PYCARD
}

