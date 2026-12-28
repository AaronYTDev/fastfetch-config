# ── Quick Tools Submenu (Spec Card, Clock, Clipboard, Watch) ──
tui_quick_tools() {
  local sel=0 count=6 toast=""
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_ACC_B}${C_BOLD}Spec Card, Clock & Instant Tools${C_RST}"
    _f_center "${C_DIM}Zero-bloat native terminal utilities${C_RST}"
    _f_blank
    _f_sep
    _f_blank
    _f_menu_item 0 "$sel" "1" "Instant Spec Card"       "live CPU/RAM/Disk bars + palette" "$C_ACC_B"
    _f_menu_item 1 "$sel" "2" "Big-Font Digital Clock"  "clean centered clock + sys strip" "$C_MAGENTA_B"
    _f_menu_item 2 "$sel" "3" "Copy Snapshot (Plain)"   "clipboard via wl-copy/xclip/OSC52" "$C_GREEN_B"
    _f_menu_item 3 "$sel" "4" "Copy Snapshot (Markdown)" "fenced code block for GitHub/chat" "$C_GREEN_B"
    _f_menu_item 4 "$sel" "5" "Watch Mode (2s Sidebar)" "zero-flicker auto-refresh view"   "$C_YELLOW_B"
    _f_menu_item 5 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Enter/Click] Launch   [q/Esc] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; [ "$sel" -eq 5 ] && act="0" || act=$((sel + 1)) ;;
          esac
        else
          continue
        fi ;;
      ENTER) [ "$sel" -eq 5 ] && act="0" || act=$((sel + 1)) ;;
      1|2|3|4|5|0|q|Q) act="$_KEY" ;;
      MOUSE_RIGHT|ESC) _cursor_show; break ;;
      *) continue ;;
    esac

    case "$act" in
      1) _cursor_show; printf '\033[2J\033[H'; show_spec_card || true; _tui_pause; printf '\033[2J\033[H' ;;
      2) run_clock_mode; _alt_enter; printf '\033[2J\033[H' ;;
      3) toast=$(copy_snapshot txt 2>&1 | head -n 1 || echo "Copied plain snapshot") ;;
      4) toast=$(copy_snapshot md 2>&1 | head -n 1 || echo "Copied Markdown snapshot") ;;
      5) run_watch_mode 2; _alt_enter; printf '\033[2J\033[H' ;;
      0|q|Q) _cursor_show; break ;;
    esac
  done
}

