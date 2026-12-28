# ── TUI Interactive Display, Bars & OS Header Studio ─────────
tui_display() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[123]$ ]] || tab=1
  local sel=0 dirty=1 toast=""
  local cur_sep="(default)" cur_kcol="(default)" cur_tcol="(default)" cur_comp="off" cur_bars="off" cur_kw="auto" cur_icons="string" cur_os="auto" cur_fx_disp="off" cur_resp="off"
  local -a recipes=(minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass)
  local -a recipe_desc=(
    "macOS minimal, slate palette, clean spacing"
    "neon cyber gradient, sharp frame, pill bars"
    "Nord ice palette, rounded frame, slim bars"
    "phosphor Matrix green, double border, blocks"
    "Tokyo Night, 12-col aligned keys, slim bars"
    "6-line pfetch ultra-fast, Catppuccin palette"
    "Rose-Pine glass look, dots bars, icon-only"
  )
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\x1f' read -r cur_sep cur_kcol cur_tcol cur_comp cur_bars cur_kw cur_icons < <(jq_read -r '[
        (.display.separator // "(default)"),
        (.display.color.keys // "(default)"),
        (.display.color.title // "(default)"),
        (if .display.disableLinewrap == true then "on" else "off" end),
        (if (.display.percent.type // 0) >= 2 then (.display.bar.char.elapsed // "blocks") else "off" end),
        ((.display.key.width // "auto") | tostring),
        (.display.key.type // "string")
      ] | map(tostring) | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf '(default)\x1f(default)\x1f(default)\x1foff\x1foff\x1fauto\x1fstring')
      cur_os=$(get_osname 2>/dev/null || echo "auto")
      [ "${#cur_os}" -gt 38 ] && cur_os="${cur_os:0:35}..."
      cur_fx_disp="off"
      [ -s "$ACTIVE_FX_FILE" ] && IFS= read -r cur_fx_disp < "$ACTIVE_FX_FILE" 2>/dev/null || cur_fx_disp="off"
      [ -z "$cur_fx_disp" ] && cur_fx_disp="off"
      cur_resp="off"
      [ -f "$CONFIG_DIR/.responsive_mode" ] && cur_resp="on"
      dirty=0
    fi

    local count=10
    [ "$tab" -eq 2 ] && count=7
    [ "$tab" -eq 3 ] && count=8
    [ "$sel" -ge "$count" ] && sel=$((count - 1))

    local t1="${C_DIM}  Layout & Bars   ${C_RST}"
    local t2="${C_DIM}  OS & Header     ${C_RST}"
    local t3="${C_DIM}  Style Recipes   ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_ACC_B}${C_BOLD}▸ Layout & Bars   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_GREEN_B}${C_BOLD}▸ OS & Header     ${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_MAGENTA_B}${C_BOLD}▸ Style Recipes   ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_ACC_B}${C_BOLD}Display, Recipes & OS Header${C_RST}"
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" $((4 + _TUI_LM_W))  $((23 + _TUI_LM_W)) "tab:1"
    _hit_add "$tab_row" $((24 + _TUI_LM_W)) $((44 + _TUI_LM_W)) "tab:2"
    _hit_add "$tab_row" $((45 + _TUI_LM_W)) $((66 + _TUI_LM_W)) "tab:3"
    _f_row "   ${t1}  ${t2}  ${t3}"
    _f_sep
    _f_blank

    if [ "$tab" -eq 1 ]; then
      _f_gpad "${C_DIM}Sep:${C_RST} '${cur_sep}'  ${C_DIM}Bars:${C_RST} ${C_ACC}${cur_bars}${C_RST}  ${C_DIM}KeyW:${C_RST} ${cur_kw}  ${C_DIM}Resp:${C_RST} ${cur_resp}"
      _f_blank
      _f_menu_item 0 "$sel" "1" "Cycle Key Separator"     "currently: '${cur_sep}'"         "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Cycle Progress Bars"     "blocks / line / pill / dots / off" "$C_ACC_B"
      _f_menu_item 2 "$sel" "3" "Cycle Frame Style"       "rounded / sharp / double / min" "$C_ACC_B"
      _f_menu_item 3 "$sel" "4" "Align Key Column Width"  "currently: ${cur_kw}"            "$C_GREEN_B"
      _f_menu_item 4 "$sel" "5" "Cycle Key Icon Style"    "nerd / icon-only / ascii / none" "$C_MAGENTA_B"
      _f_menu_item 5 "$sel" "6" "Key & Title Color"       "keys:${cur_kcol}"                "$C_YELLOW_B"
      _f_menu_item 6 "$sel" "7" "Responsive Auto-Layout"  "narrow panes auto-fit: ${cur_resp}" "$C_GREEN_B"
      _f_menu_item 7 "$sel" "8" "Toggle Compact Mode"     "currently: ${cur_comp}"          "$C_GREEN_B"
      _f_menu_item 8 "$sel" "9" "Startup FX on 'ff'"      "currently: ${cur_fx_disp}"       "$C_ACC_B"
      _f_menu_item 9 "$sel" "0" "Back to Main Menu"       ""                                "$C_RED_B"
    elif [ "$tab" -eq 2 ]; then
      _f_gpad "${C_DIM}Current OS line:${C_RST} ${C_WHITE}${cur_os}${C_RST}"
      _f_blank
      _f_menu_item 0 "$sel" "1" "Set Custom OS Name"      "override OS label cleanly"       "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Roll Random OS Name"     "150+ distros & retro OSes"       "$C_ACC_B"
      _f_menu_item 2 "$sel" "3" "Restore Auto OS"         "detect real system OS"           "$C_GREEN_B"
      _f_menu_item 3 "$sel" "4" "Hide OS Line"            "remove OS row (ff os off)"       "$C_YELLOW_B"
      _f_menu_item 4 "$sel" "5" "Toggle User@Host Title"  "show/hide header & divider"      "$C_YELLOW_B"
      _f_menu_item 5 "$sel" "6" "Logo-Only Mode"          "hide all info rows"              "$C_MAGENTA_B"
      _f_menu_item 6 "$sel" "0" "Back to Main Menu"       ""                                "$C_RED_B"
    else
      _f_gpad "${C_DIM}One-click curated look (theme + preset + frame + bars, 1 undo step)${C_RST}"
      _f_blank
      local ri=0
      for ((ri=0; ri<${#recipes[@]}; ri++)); do
        _f_menu_item "$ri" "$sel" "$((ri + 1))" "${recipes[$ri]}" "${recipe_desc[$ri]}" "$C_ACC_B"
      done
      _f_menu_item 7 "$sel" "0" "Back to Main Menu" "" "$C_RED_B"
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Tab] Switch Tab  [Enter] Apply  [r] Reset Display  [v] Preview  [z] Undo  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
          item:*) sel="${_HIT_MATCH#item:}"; _KEY="ENTER" ;;
        esac
      else
        continue
      fi
    fi

    case "$_KEY" in
      RESIZE) continue ;;
      TAB|RIGHT|l) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB|LEFT|h) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H'; continue ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1; continue ;;
      r|R) manage_display reset >/dev/null 2>&1 || true; toast="Display overrides reset"; dirty=1; continue ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac

    local act=""
    if [ "$_KEY" = "ENTER" ]; then
      [ "$sel" -eq $((count - 1)) ] && act="0" || act=$((sel + 1))
    else
      act="$_KEY"
    fi

    if [ "$tab" -eq 1 ]; then
      case "$act" in
        1)
          local next_sep=" -> "
          case "$cur_sep" in
            "(default)"|": ") next_sep=" -> " ;;
            " -> ")           next_sep=" :: " ;;
            " :: ")           next_sep=" │ " ;;
            " │ "|" | ")      next_sep=" > " ;;
            *)                next_sep=": " ;;
          esac
          manage_display separator "$next_sep" >/dev/null 2>&1 || true
          toast="Separator -> '${next_sep}'"; dirty=1 ;;
        2)
          local nbar="blocks"
          case "$cur_bars" in
            off) nbar="blocks" ;;
            "█") nbar="line" ;;
            "━") nbar="pill" ;;
            "▰") nbar="dots" ;;
            *)   nbar="off" ;;
          esac
          manage_display bars "$nbar" >/dev/null 2>&1 || true
          toast="Progress bars: ${nbar}"; dirty=1 ;;
        3)
          local nfr="rounded"
          case "$cur_sep" in
            " │ ") nfr="sharp" ;;
            " ┃ ") nfr="double" ;;
            " ║ ") nfr="minimal" ;;
            "  ")  nfr="none" ;;
            *)     nfr="rounded" ;;
          esac
          manage_display frame "$nfr" >/dev/null 2>&1 || true
          toast="Frame style: ${nfr}"; dirty=1 ;;
        4)
          local nkw="12"
          case "$cur_kw" in
            auto) nkw="10" ;;
            10)   nkw="12" ;;
            12)   nkw="14" ;;
            14)   nkw="16" ;;
            *)    nkw="auto" ;;
          esac
          manage_display keywidth "$nkw" >/dev/null 2>&1 || true
          toast="Key column width: ${nkw}"; dirty=1 ;;
        5)
          local nic="nerd"
          case "$cur_icons" in
            string) nic="nerd" ;;
            both)   nic="icon-only" ;;
            icon)   nic="none" ;;
            *)      nic="ascii" ;;
          esac
          manage_display icons "$nic" >/dev/null 2>&1 || true
          toast="Key icons: ${nic}"; dirty=1 ;;
        6)
          _cursor_show
          local kcol="" tcol=""
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Key color (blue, cyan, #7AA2F7, or 'reset'): ")" kcol </dev/tty
          if [ -n "$kcol" ]; then
            [ "$kcol" != "reset" ] && [ "$kcol" != "auto" ] && read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} Title color (Enter for same): ")" tcol </dev/tty
            manage_display color "$kcol" "${tcol:-$kcol}" >/dev/null 2>&1 || true
            toast="Updated display colors"; dirty=1
          fi
          printf '\033[2J\033[H' ;;
        7)
          manage_display responsive toggle >/dev/null 2>&1 || true
          [ -f "$CONFIG_DIR/.responsive_mode" ] && toast="Responsive auto-layout: ON" || toast="Responsive auto-layout: OFF"
          dirty=1 ;;
        8)
          local ncomp="on"
          [ "$cur_comp" = "on" ] && ncomp="off"
          manage_display compact "$ncomp" >/dev/null 2>&1 || true
          toast="Compact mode: ${ncomp}"; dirty=1 ;;
        9)
          toast=$(run_ff_fx toggle 2>/dev/null | head -n 1 || echo "Toggled startup FX"); dirty=1 ;;
        0) _cursor_show; break ;;
      esac
    elif [ "$tab" -eq 2 ]; then
      case "$act" in
        1)
          _cursor_show
          local name=""
          read -r -p "$(echo -e "${C_ACC_B}▸${C_RST} OS name (or 'auto' / 'off'): ")" name </dev/tty
          [ -n "$name" ] && { set_osname "$name" >/dev/null 2>&1 || true; toast="OS updated"; dirty=1; }
          printf '\033[2J\033[H' ;;
        2) toast=$(set_osname_random 2>&1 | head -n 1 || echo "Rolled OS name"); dirty=1 ;;
        3) set_osname auto >/dev/null 2>&1 || true; toast="OS restored to auto"; dirty=1 ;;
        4) set_osname off >/dev/null 2>&1 || true; toast="OS line hidden"; dirty=1 ;;
        5)
          if [ "$(module_exists title)" -gt 0 ]; then
            remove_module title >/dev/null 2>&1 || true
            toast="Removed User@Host title"
          else
            add_module title >/dev/null 2>&1 || true
            toast="Restored User@Host title"
          fi
          dirty=1 ;;
        6) clear_all_modules >/dev/null 2>&1 || true; toast="Logo-Only mode active"; dirty=1 ;;
        0) _cursor_show; break ;;
      esac
    else
      case "$act" in
        1|2|3|4|5|6|7)
          local rname="${recipes[$((act - 1))]}"
          apply_style_recipe "$rname" >/dev/null 2>&1 || true
          toast="Applied style recipe: ${rname} (press [v] to preview)"; dirty=1 ;;
        0) _cursor_show; break ;;
      esac
    fi
  done
}

