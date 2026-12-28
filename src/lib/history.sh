# ── Interactive Undo Time-Machine Browser (`ff history`) ───────
tui_history_browser() {
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  shopt -s nullglob
  local -a snaps=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  local n=${#snaps[@]}

  if [ "${1:-}" = "list" ] || [ ! -t 0 ] || [ ! -t 1 ]; then
    list_undo_history
    return 0
  fi

  local own_alt=0
  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  fi
  local sel=0 toast="" win=10

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    shopt -s nullglob
    snaps=("$HISTORY_DIR"/*.jsonc)
    shopt -u nullglob
    n=${#snaps[@]}
    [ "$sel" -ge "$n" ] && [ "$n" -gt 0 ] && sel=$((n - 1))
    [ "$sel" -lt 0 ] && sel=0

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_ACC_B}${C_BOLD}Undo Time-Machine${C_RST}  ${C_DIM}(${n} snapshots)${C_RST}"
    _f_center "${C_DIM}Browse & restore any point in your config history${C_RST}"
    _f_blank
    _f_sep
    _f_blank

    if [ "$n" -eq 0 ]; then
      _f_center "${C_DIM}No undo snapshots yet.${C_RST}"
      _f_center "${C_DIM}Snapshots are saved automatically before every config edit.${C_RST}"
      local j=0
      for ((j=0; j<win-2; j++)); do _f_blank; done
    else
      local start=0
      [ "$sel" -ge "$win" ] && start=$((sel - win + 1))
      local end=$((start + win - 1))
      [ "$end" -ge "$n" ] && end=$((n - 1))
      local row_i=0
      for ((row_i=start; row_i<=end; row_i++)); do
        local rev_idx=$((n - 1 - row_i))
        local sf="${snaps[$rev_idx]}"
        local bn="${sf##*/}"
        local ts="${bn:0:15}"
        local s_logo="" s_mods=""
        IFS=$'\t' read -r s_logo s_mods < <(jq_read -r '[((.logo.source // "") | if . == "" then "auto" else . end), ((.modules // []) | length | tostring)] | @tsv' "$sf" 2>/dev/null || printf 'auto\t?')
        s_logo="${s_logo##*/}"
        [ "${#s_logo}" -gt 14 ] && s_logo="${s_logo:0:11}..."
        local rcol=$(( TUI_W + _TUI_LM_W ))
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) "$rcol" "row:${row_i}"
        local lbl=""
        printf -v lbl '#%-2d  %-15s  logo:%-14s  %s mods' "$((row_i + 1))" "$ts" "$s_logo" "$s_mods"
        if [ "$row_i" -eq "$sel" ]; then
          _f_gpad "${C_SEL_BG}${C_ACC_B}▸${C_RST}${C_SEL_BG} ${C_WHITE}${C_BOLD}${lbl}${C_RST}"
        else
          _f_gpad "  ${C_DIM}${lbl}${C_RST}"
        fi
      done
      local pad_r=$(( win - (end - start + 1) )) j=0
      for ((j=0; j<pad_r; j++)); do _f_blank; done
    fi

    _f_blank
    _f_sep
    _f_center "${C_GREEN_B}[Enter]${C_RST}Restore   ${C_ACC_B}[D]${C_RST}View Diff   ${C_YELLOW_B}[R]${C_RST}Redo   ${C_RED_B}[Q/Esc]${C_RST}Back"
    _f_bot
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[↑/↓] Browse timeline   [Enter] Restore selected snapshot${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     [ "$n" -gt 0 ] && sel=$(( (sel - 1 + n) % n )); continue ;;
      DOWN|j|J|WHEEL_DOWN) [ "$n" -gt 0 ] && sel=$(( (sel + 1) % n )); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            row:*)
              local crow="${_HIT_MATCH#row:}"
              if [ "$crow" -eq "$sel" ]; then _KEY="ENTER"; else sel="$crow"; continue; fi ;;
          esac
        else
          continue
        fi ;;
      MOUSE_RIGHT|q|Q|ESC) break ;;
      r|R)
        if [ "$(_redo_depth)" -gt 0 ]; then
          redo_last >/dev/null 2>&1 || true
          toast="Redid next snapshot"
        else
          toast="Nothing to redo"
        fi
        continue ;;
    esac

    if [ "$n" -gt 0 ]; then
      local pick_sf="${snaps[$((n - 1 - sel))]}"
      case "$_KEY" in
        ENTER)
          _push_undo_snapshot
          cp -f "$pick_sf" "$CONFIG_FILE" 2>/dev/null || true
          rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
          toast="Restored snapshot #$((sel + 1)) (current config saved to undo)" ;;
        d|D)
          _cursor_show; printf '\033[2J\033[H'
          echo -e "${C_ACC_B}${C_BOLD}Diff: snapshot #$((sel + 1)) -> current config${C_RST}\n"
          _safe_diff "$pick_sf" "$CONFIG_FILE" || true
          echo ""
          _tui_pause
          printf '\033[2J\033[H' ;;
      esac
    fi
  done
  [ "$own_alt" -eq 1 ] && _alt_leave
  _cursor_show
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
}

