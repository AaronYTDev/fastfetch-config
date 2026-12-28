# ── TUI Unified Logo, Media & Renderer Hub ──────────────────
tui_logo() {
  local sel=0 count=11 dirty=1 toast=""
  local ltype="auto" lsrc="auto" lpos="left" cur_img="disabled" cap_proto="ansi"
  _detect_term_caps 0 0 2>/dev/null || true
  cap_proto="${CAP_PROTO:-ansi}"

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\t' read -r ltype lsrc lpos < <(jq_read -r '[.logo.type // "auto", (if (.logo.source // "") == "" then "auto" else .logo.source end), .logo.position // "left"] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\tauto\tleft')
      cur_img=$(get_image 2>/dev/null || echo "disabled")
      dirty=0
    fi
    local ldisp="${lsrc##*/}"
    [ "${#ldisp}" -gt 24 ] && ldisp="${ldisp:0:21}..."

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_ACC_B}${C_BOLD}Logo, ASCII & Remote Fetch Hub${C_RST}"
    _f_center "${C_DIM}logo: ${C_WHITE}${ldisp}${C_DIM} (${ltype}, ${lpos})  ·  caps: ${C_ACC}${cap_proto}${C_RST}"
    _f_blank
    _f_sep
    _f_blank
    _f_menu_item 0  "$sel" "1" "Logo Gallery"            "browse built-in & custom art"     "$C_ACC_B"
    _f_menu_item 1  "$sel" "2" "Set Logo / Image / URL"  "name, file, GIF, video, or YT"    "$C_GREEN_B"
    _f_menu_item 2  "$sel" "3" "Image -> ASCII / Blocks" "convert PNG/JPG to portable .txt" "$C_MAGENTA_B"
    _f_menu_item 3  "$sel" "4" "Fetch URL / GitHub"      "gh:username or direct image URL"  "$C_ACC_B"
    _f_blank
    _f_menu_item 4  "$sel" "5" "Play Animated Preview"   "GIF/video in logo viewport"       "$C_MAGENTA_B"
    _f_menu_item 5  "$sel" "6" "Cycle Image Renderer"    "Auto / Kitty / Chafa / Raw"       "$C_YELLOW_B"
    _f_menu_item 6  "$sel" "7" "Resize, Fit & Presets"   "width, WxH, compact/banner/pad"   "$C_GREEN_B"
    _f_menu_item 7  "$sel" "8" "Position & Padding"      "left / top / right + margins"     "$C_GREEN_B"
    _f_blank
    _f_menu_item 8  "$sel" "9" "Roll Random Logo"        "instant random built-in logo"     "$C_ACC_B"
    _f_menu_item 9  "$sel" "r" "Reset to Auto OS Logo"   "clear custom overrides"           "$C_YELLOW_B"
    _f_menu_item 10 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Enter] Select  [v] Preview  [z] Undo  [0/q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    local -a logo_keys=("1" "2" "3" "4" "5" "6" "7" "8" "9" "r" "0")
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g)   sel=0; continue ;;
      END|G)    sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; act="${logo_keys[$sel]}" ;;
          esac
        else
          continue
        fi ;;
      ENTER) act="${logo_keys[$sel]}" ;;
      v|V|z|Z|r|R|1|2|3|4|5|6|7|8|9|0|q|Q) act="$_KEY" ;;
      MOUSE_RIGHT|ESC) _cursor_show; break ;;
      *) continue ;;
    esac

    case "$act" in
      1) gallery; dirty=1; printf '\033[2J\033[H' ;;
      2)
        _cursor_show
        local name="" resolved=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Logo name, file/GIF/video path, YouTube URL, or 'none': ")" name </dev/tty
        if [ -n "$name" ]; then
          if [[ "$name" =~ ^https?:// ]] && [[ "$name" == *"youtu"* ]]; then
            set_youtube_logo "$name" || true
          elif resolved=$(_resolve_logo_file "$name" 1 2>/dev/null); then
            set_logo "$resolved"
          else
            set_logo "$name"
          fi
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      3)
        _cursor_show
        local img_p="" img_w="" img_st=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Image path (PNG/JPG/WebP): ")" img_p </dev/tty
        if [ -n "$img_p" ]; then
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Width in cols (Enter for 34): ")" img_w </dev/tty
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Style (blocks / braille / ascii, Enter for blocks): ")" img_st </dev/tty
          convert_logo_ascii "$img_p" "${img_w:-34}" "${img_st:-blocks}" || true
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        local fspec="" fasc=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} GitHub (gh:username) or https:// image URL: ")" fspec </dev/tty
        if [ -n "$fspec" ]; then
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Convert to portable ANSI blocks? (y/N): ")" fasc </dev/tty
          if [[ "${fasc,,}" == y* ]]; then
            fetch_remote_logo "$fspec" --ascii || true
          else
            fetch_remote_logo "$fspec" || true
          fi
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      5)
        _cursor_show; printf '\033[2J\033[H'
        play_gif_fetch || true
        echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      6)
        case "$ltype" in
          auto|builtin|file|none)
            if in_kitty; then set_kitty on >/dev/null 2>&1 || true; toast="Renderer: Kitty native"
            else set_chafa on >/dev/null 2>&1 || true; toast="Renderer: Chafa"; fi ;;
          kitty|kitty-direct|kitty-icat)
            set_chafa on >/dev/null 2>&1 || true; toast="Renderer: Chafa" ;;
          chafa)
            set_chafa raw >/dev/null 2>&1 || true; toast="Renderer: Chafa Raw" ;;
          *)
            set_chafa off >/dev/null 2>&1 || true; toast="Renderer: Auto / ASCII" ;;
        esac
        dirty=1 ;;
      7)
        _cursor_show
        local sz=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Width (32), WxH (36x18), preset (compact/balanced/cinematic/banner), or Enter=fit: ")" sz </dev/tty
        case "$sz" in
          "") set_logo_fit ;;
          compact|balanced|cinematic|banner) set_logo_preset "$sz" ;;
          *)
            if is_numeric "$sz"; then logo_width "$sz"; else set_logo_size "$sz"; fi ;;
        esac
        dirty=1; _tui_pause; printf '\033[2J\033[H' ;;
      8)
        _cursor_show
        local pos="" p1="" p2="" p3=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Position (left / top / right, Enter to keep '${lpos}'): ")" pos </dev/tty
        [ -n "$pos" ] && { set_logo_position "$pos" || true; dirty=1; }
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Padding (e.g. '4', '1 4 2', 'reset', or Enter to skip): ")" p1 p2 p3 </dev/tty
        [ -n "$p1" ] && { set_logo_padding "$p1" "$p2" "$p3" || true; dirty=1; }
        toast="Updated position/padding"; printf '\033[2J\033[H' ;;
      9)
        local picked=""
        picked=$(set_random_logo 2>&1 | head -n 1 || true)
        toast="${picked:-Rolled random logo}"; dirty=1 ;;
      r|R)
        set_logo "auto" >/dev/null 2>&1 || true
        toast="Logo reset to auto-detect"; dirty=1 ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1 ;;
      0|q|Q) _cursor_show; break ;;
    esac
  done
}

