# ── TUI Fetch (3D Spinning) & Neofetch Hub (`N` in main TUI) ─
tui_other_fetchers() {
  local sel=0 count=6 toast=""
  local has_fetch="" has_nf=""
  has_fetch=$(_find_real_bin fetch 2>/dev/null || true)
  has_nf=$(_find_real_bin neofetch 2>/dev/null || true)
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    local f_st="${C_YELLOW_B}not installed${C_RST}"
    [ -n "$has_fetch" ] && f_st="${C_GREEN_B}installed${C_RST}"
    local n_st="${C_YELLOW_B}fallback mode${C_RST}"
    [ -n "$has_nf" ] && n_st="${C_GREEN_B}installed${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}Fetch (3D) & Neofetch Managers${C_RST}"
    _f_center "${C_DIM}fetch (areofyl): ${f_st}${C_RST}  ${C_DIM}·  neofetch: ${n_st}${C_RST}"
    _f_blank
    _f_sep
    _f_blank
    _f_item 0 "$sel" "1" "Fetch 3D Spinning Logo Gallery" 3
    _f_item 1 "$sel" "2" "Fetch 3D Config Manager (~/.config/fetch/config)" 3
    _f_item 2 "$sel" "3" "Neofetch Logo Gallery (~/.config/neofetch)" 2
    _f_item 3 "$sel" "4" "Neofetch Config Manager (~/.config/neofetch/config.conf)" 2
    _f_item 4 "$sel" "5" "Import Neofetch config.conf into Fastfetch (ff)"
    _f_blank
    _f_item 5 "$sel" "6" "Back" 1
    _f_blank
    _f_bot
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Enter/Click] Select   [↑/↓] Move   [1-6] Jump   [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; act=$((sel + 1)) ;;
          esac
        else
          continue
        fi ;;
      ENTER) act=$((sel + 1)) ;;
      1|2|3|4|5|6|q|Q) act="$_KEY" ;;
      MOUSE_RIGHT|ESC) _cursor_show; break ;;
      *) continue ;;
    esac
    case "$act" in
      1) fetch_gallery; printf '\033[2J\033[H' ;;
      2) tui_fetch; printf '\033[2J\033[H' ;;
      3) nf_gallery; printf '\033[2J\033[H' ;;
      4) tui_neofetch; printf '\033[2J\033[H' ;;
      5) _cursor_show; printf '\033[2J\033[H'; import_neofetch_config "$NF_CFG_FILE" || true; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
      6|q|Q) _cursor_show; break ;;
    esac
  done
}

