# Color menu
tui_colors() {
  local -a themes=() swatches=() pre_sw=() pre_pad=()
  local _tn="" _tc="" _c="" _sw="" _pad=""
  while IFS=$'\t' read -r _tn _tc; do
    [ -z "$_tn" ] && continue
    themes+=("$_tn")
    swatches+=("$_tc")
    _sw=""
    for _c in $_tc; do _sw+="$(_hex_swatch "$_c") "; done
    pre_sw+=("$_sw")
    local plen=$((16 - ${#_tn}))
    [ "$plen" -lt 1 ] && plen=1
    printf -v _pad '%*s' "$plen" ""
    pre_pad+=("$_pad")
  done < <(_theme_registry)

  local sel=0 count=${#themes[@]} win=10 dirty=1 toast=""
  local cur_slots="(default palette)" cur_dcol="auto"

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      local cols="" line="" sw_acc="" scnt=0
      cols=$(get_colors 2>/dev/null || true)
      if [ -n "$cols" ]; then
        while IFS= read -r line; do
          local snum="${line%%:*}" sval="${line#*: }"
          sw_acc+="${snum}:$(_hex_swatch "$sval") "
          scnt=$((scnt + 1))
          [ "$scnt" -ge 5 ] && break
        done <<< "$cols"
        cur_slots="$sw_acc"
      else
        cur_slots="${C_DIM}(default logo palette)${C_RST}"
      fi
      cur_dcol=$(jq_read -r '.display.color.keys // "auto"' "$CONFIG_FILE" 2>/dev/null || echo "auto")
      [ "${#cur_dcol}" -gt 14 ] && cur_dcol="${cur_dcol:0:11}..."
      dirty=0
    fi

    local start=0 end=0 i=0
    if [ "$count" -gt "$win" ]; then
      start=$(( sel - win / 2 ))
      [ "$start" -lt 0 ] && start=0
      [ $((start + win)) -gt "$count" ] && start=$((count - win))
    fi
    end=$(( start + win - 1 ))
    [ "$end" -ge "$count" ] && end=$((count - 1))

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}Colors & Themes${C_RST}   ${C_DIM}(${count} themes, $((sel + 1))/${count})${C_RST}"
    _f_center "${C_DIM}Slots:${C_RST} ${cur_slots}  ${C_DIM}Keys:${C_RST} ${C_CYAN}${cur_dcol}${C_RST}"
    _f_blank
    _f_sep
    _f_blank
    for ((i=start; i<=end; i++)); do
      _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
      if [ "$i" -eq "$sel" ]; then
        _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${C_WHITE}${C_BOLD}${themes[$i]}${C_RST}${C_SEL_BG}${pre_pad[$i]} ${pre_sw[$i]}${C_RST}"
      else
        _f_gpad "  ${themes[$i]}${pre_pad[$i]} ${pre_sw[$i]}"
      fi
    done
    _f_blank
    _f_sep
    local ar1="$_FRAME_ROW"
    _hit_add "$ar1" $((4 + _TUI_LM_W))  $((24 + _TUI_LM_W)) "act:g"
    _hit_add "$ar1" $((25 + _TUI_LM_W)) $((46 + _TUI_LM_W)) "act:w"
    _hit_add "$ar1" $((47 + _TUI_LM_W)) $((66 + _TUI_LM_W)) "act:a"
    _f_gpad "${C_MAGENTA_B}g${C_RST}) RGB Gradient     ${C_ACC_B}w${C_RST}) Sync Wallpaper     ${C_GREEN_B}a${C_RST}) WCAG Contrast Fix"
    local ar2="$_FRAME_ROW"
    _hit_add "$ar2" $((4 + _TUI_LM_W))  $((24 + _TUI_LM_W)) "act:s"
    _hit_add "$ar2" $((25 + _TUI_LM_W)) $((46 + _TUI_LM_W)) "act:c"
    _hit_add "$ar2" $((47 + _TUI_LM_W)) $((66 + _TUI_LM_W)) "act:0"
    _f_gpad "${C_GREEN_B}s${C_RST}) Edit Slot 1-9    ${C_YELLOW_B}c${C_RST}) Key Color          ${C_RED_B}0${C_RST}) Reset Palette"
    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Enter] Apply  [r] Random  [/] Search 175+  [v] Preview  [z] Undo  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          row:*) sel="${_HIT_MATCH#row:}"; _KEY="ENTER" ;;
          act:*) _KEY="${_HIT_MATCH#act:}" ;;
        esac
      else
        continue
      fi
    fi
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )) ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )) ;;
      HOME) sel=0 ;;
      END|G)  sel=$((count - 1)) ;;
      g)
        _cursor_show
        local gspec="" g1="" g2=""
        read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Gradient preset (cyber/aurora/ember/mint/vapor/gold/ocean/sunset) or 'hex1 hex2': ")" gspec </dev/tty
        if [ -n "$gspec" ]; then
          read -r g1 g2 <<< "$gspec"
          apply_color_gradient "$g1" "$g2" >/dev/null 2>&1 && toast="Applied RGB gradient: ${gspec}" || toast="Invalid gradient input"
          dirty=1
        fi
        printf '\033[2J\033[H' ;;
      ENTER)
        apply_color_theme "${themes[$sel]}" >/dev/null 2>&1 || true
        toast="Applied theme: ${themes[$sel]} (+ synced 3D FX accents)"
        dirty=1 ;;
      w|W)
        _cursor_show; printf '\033[2J\033[H'
        sync_theme auto || true
        echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      a|A)
        _cursor_show; printf '\033[2J\033[H'
        audit_colors --fix || true
        echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      c|C)
        _cursor_show
        local dc=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Display key/title color (name, hex, or 'reset'): ")" dc </dev/tty
        [ -n "$dc" ] && { manage_display color "$dc" >/dev/null 2>&1 && toast="Key/title color -> ${dc}" || toast="Unknown color: ${dc}"; dirty=1; }
        printf '\033[2J\033[H' ;;
      s|S|1|2|3|4|5|6|7|8|9)
        _cursor_show
        local slot="" color=""
        if [[ "$_KEY" =~ ^[1-9]$ ]]; then slot="$_KEY"
        else read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Color slot (1-9): ")" slot </dev/tty; fi
        if [ -n "$slot" ] && [ "$slot" != "q" ]; then
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Color for slot ${slot} (name, hex, or ANSI): ")" color </dev/tty
          [ -n "$color" ] && { set_color "$slot" "$color" >/dev/null 2>&1 && toast="Slot ${slot} -> ${color}" || toast="Can't use '${color}' for slot ${slot}"; dirty=1; }
        fi
        printf '\033[2J\033[H' ;;
      "/")
        _cursor_show
        local term=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Search 175+ color names: ")" term </dev/tty
        [ -n "$term" ] && { search_colors "$term"; _tui_pause; }
        printf '\033[2J\033[H' ;;
      r|R)
        sel=$(( RANDOM % count ))
        apply_color_theme "${themes[$sel]}" >/dev/null 2>&1 || true
        toast="Rolled theme: ${themes[$sel]}"; dirty=1 ;;
      0) reset_colors >/dev/null 2>&1 || true; toast="Cleared logo color overrides"; dirty=1 ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1 ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac
  done
}

