# ── TUI Workspace, Profiles, .ffpack, Snapshot & Shell Hub ───
tui_workspace_hub() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[123]$ ]] || tab=1
  local sel=0 dirty=1 toast=""
  local -a p_files=()
  local p_total=0

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      mkdir -p "$PROFILES_DIR"
      shopt -s nullglob; p_files=("$PROFILES_DIR"/*.jsonc); shopt -u nullglob
      p_total=${#p_files[@]}
      dirty=0
    fi

    local total=6
    [ "$tab" -eq 1 ] && total="$p_total"
    [ "$tab" -eq 3 ] && total=6
    if [ "$total" -gt 0 ]; then
      [ "$sel" -ge "$total" ] && sel=$((total - 1))
      [ "$sel" -lt 0 ] && sel=0
    else
      sel=0
    fi

    local t1="${C_DIM}  Profiles (${p_total})   ${C_RST}"
    local t2="${C_DIM}  Export & Card  ${C_RST}"
    local t3="${C_DIM}  Shell & Tools  ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD}▸ Profiles (${p_total})   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_GREEN_B}${C_BOLD}▸ Export & Card  ${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_YELLOW_B}${C_BOLD}▸ Shell & Tools  ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}Workspace, Profiles & Portable Export${C_RST}"
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" 4  23 "tab:1"
    _hit_add "$tab_row" 24 44 "tab:2"
    _hit_add "$tab_row" 45 68 "tab:3"
    _f_row "   ${t1}  ${t2}  ${t3}"
    _f_sep
    _f_blank

    if [ "$tab" -eq 1 ]; then
      local win=9
      if [ "$p_total" -eq 0 ]; then
        _f_gpad "${C_DIM}No saved profiles yet.${C_RST}"
        _f_gpad "${C_DIM}Press [s] to save your current config as a named profile.${C_RST}"
        local j=0
        for ((j=2; j<win; j++)); do _f_blank; done
      else
        local start=0 end=0 i=0
        if [ "$p_total" -gt "$win" ]; then
          start=$(( sel - win / 2 ))
          [ "$start" -lt 0 ] && start=0
          [ $((start + win)) -gt "$p_total" ] && start=$((p_total - win))
        fi
        end=$(( start + win - 1 ))
        [ "$end" -ge "$p_total" ] && end=$((p_total - 1))
        for ((i=start; i<=end; i++)); do
          local pn="${p_files[$i]##*/}"; pn="${pn%.jsonc}"
          [ "${#pn}" -gt 48 ] && pn="${pn:0:45}..."
          local num=""
          printf -v num "%2d" $((i + 1))
          _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
          if [ "$i" -eq "$sel" ]; then
            _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}${C_SEL_BG}) ${C_WHITE}${C_BOLD}${pn}${C_RST}"
          else
            _f_gpad " ${C_GREEN_B}${num}${C_RST}) ${pn}"
          fi
        done
        local pad_r=$(( win - (end - start + 1) )) j=0
        for ((j=0; j<pad_r; j++)); do _f_blank; done
      fi
      _f_blank
      _f_sep
      _f_gpad "${C_GREEN_B}s${C_RST}) Save  ${C_CYAN_B}Enter${C_RST}) Load  ${C_YELLOW_B}c${C_RST}) Clone  ${C_YELLOW_B}n${C_RST}) Rename  ${C_CYAN_B}d${C_RST}) Diff  ${C_MAGENTA_B}e${C_RST}) .ffpack  ${C_RED_B}x${C_RST}) Del"
    elif [ "$tab" -eq 2 ]; then
      _f_menu_item 0 "$sel" "1" "Export .ffpack Bundle"   "config + logos + FX + YT presets" "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Import .ffpack / .jsonc" "validated with auto-backup"       "$C_CYAN_B"
      _f_blank
      _f_menu_item 2 "$sel" "3" "Render SVG Card"         "standalone README terminal card"  "$C_MAGENTA_B"
      _f_menu_item 3 "$sel" "4" "Export Markdown / Text"  "clean .md or .txt snapshot"       "$C_CYAN_B"
      _f_blank
      _f_menu_item 4 "$sel" "5" "Export Clean Dotfiles"   "strip local caches to a dir"      "$C_YELLOW_B"
      _f_menu_item 5 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    else
      _f_menu_item 0 "$sel" "1" "Shell Autostart: On"     "guarded interactive ff on login"  "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Shell Autostart: Off"    "remove startup block cleanly"     "$C_YELLOW_B"
      _f_menu_item 2 "$sel" "3" "Copy Output (Clipboard)" "plain/md via wl-copy/xclip/OSC52" "$C_CYAN_B"
      _f_blank
      _f_menu_item 3 "$sel" "4" "Watch Mode (Sidebar)"    "lightweight auto-refresh loop"    "$C_MAGENTA_B"
      _f_menu_item 4 "$sel" "5" "Direct JSONC Get / Set"  "inspect or patch any dot.path"    "$C_CYAN_B"
      _f_menu_item 5 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Tab] Switch Section  [Enter] Select  [v] Preview  [q/Esc] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
          item:*|row:*)
            local crow="${_HIT_MATCH#*:}"
            if [ "$tab" -eq 1 ]; then
              if [ "$crow" -eq "$sel" ]; then _KEY="ENTER"; else sel="$crow"; continue; fi
            else
              sel="$crow"; _KEY="ENTER"
            fi ;;
        esac
      else
        continue
      fi
    fi

    case "$_KEY" in
      RESIZE) continue ;;
      TAB|RIGHT|l) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB|LEFT|h) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)     [ "$total" -gt 0 ] && sel=$(( (sel - 1 + total) % total )); continue ;;
      DOWN|j|J|WHEEL_DOWN) [ "$total" -gt 0 ] && sel=$(( (sel + 1) % total )); continue ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H'; continue ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac

    if [ "$tab" -eq 1 ]; then
      local cur_pn=""
      if [ "$p_total" -gt 0 ]; then
        cur_pn="${p_files[$sel]##*/}"; cur_pn="${cur_pn%.jsonc}"
      fi
      case "$_KEY" in
        s|S)
          _cursor_show
          local np=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Save current config as profile name: ")" np </dev/tty
          [ -n "$np" ] && { manage_profile save "$np" >/dev/null 2>&1 && toast="Saved profile: $np" || toast="Invalid profile name"; dirty=1; }
          printf '\033[2J\033[H' ;;
        ENTER)
          [ -n "$cur_pn" ] && { manage_profile load "$cur_pn" >/dev/null 2>&1 || true; toast="Loaded profile: ${cur_pn}"; dirty=1; } ;;
        c|C)
          if [ -n "$cur_pn" ]; then
            _cursor_show
            local destp=""
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Clone '${cur_pn}' to new name: ")" destp </dev/tty
            [ -n "$destp" ] && { manage_profile clone "$cur_pn" "$destp" >/dev/null 2>&1 && toast="Cloned ${cur_pn} -> ${destp}" || toast="Clone failed"; dirty=1; }
            printf '\033[2J\033[H'
          fi ;;
        n|N)
          if [ -n "$cur_pn" ]; then
            _cursor_show
            local newp=""
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Rename '${cur_pn}' to: ")" newp </dev/tty
            [ -n "$newp" ] && { manage_profile rename "$cur_pn" "$newp" >/dev/null 2>&1 && toast="Renamed ${cur_pn} -> ${newp}" || toast="Rename failed"; dirty=1; }
            printf '\033[2J\033[H'
          fi ;;
        d|D)
          if [ -n "$cur_pn" ]; then
            _cursor_show; printf '\033[2J\033[H'
            manage_profile diff "$cur_pn" || true
            echo ""; _tui_pause; printf '\033[2J\033[H'
          fi ;;
        e|E)
          if [ -n "$cur_pn" ]; then
            _cursor_show; printf '\033[2J\033[H'
            manage_profile export "$cur_pn" "${cur_pn}.ffpack" || true
            echo ""; _tui_pause; printf '\033[2J\033[H'
          fi ;;
        x|X|DELETE|BACKSPACE)
          if [ -n "$cur_pn" ]; then
            manage_profile delete "$cur_pn" >/dev/null 2>&1 || true
            toast="Deleted profile: ${cur_pn}"; dirty=1
          fi ;;
      esac
    elif [ "$tab" -eq 2 ]; then
      local act=""
      [ "$_KEY" = "ENTER" ] && { [ "$sel" -eq 5 ] && act="0" || act=$((sel + 1)); }
      case "$_KEY" in 1|2|3|4|5|0) act="$_KEY" ;; esac
      case "$act" in
        1)
          _cursor_show; printf '\033[2J\033[H'
          local eout=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Output path (Enter for fastfetch-bundle.ffpack): ")" eout </dev/tty
          export_config "${eout:-fastfetch-bundle.ffpack}" || true
          echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        2)
          _cursor_show; printf '\033[2J\033[H'
          local isrc=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Path or URL to .ffpack or .jsonc: ")" isrc </dev/tty
          [ -n "$isrc" ] && { import_config "$isrc" || true; echo ""; _tui_pause; dirty=1; }
          printf '\033[2J\033[H' ;;
        3)
          _cursor_show; printf '\033[2J\033[H'
          local sout=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} SVG output path (Enter for timestamped .svg): ")" sout </dev/tty
          export_snapshot svg "$sout" || true
          echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        4)
          _cursor_show; printf '\033[2J\033[H'
          local sfmt=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Format (md / txt / ansi): ")" sfmt </dev/tty
          [ -n "$sfmt" ] && { export_snapshot "$sfmt" || true; echo ""; _tui_pause; }
          printf '\033[2J\033[H' ;;
        5)
          _cursor_show; printf '\033[2J\033[H'
          local ddir=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Target dotfiles dir (Enter for ~/dotfiles/fastfetch): ")" ddir </dev/tty
          manage_dotfiles export "${ddir:-$HOME/dotfiles/fastfetch}" || true
          echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        0) _cursor_show; break ;;
      esac
    else
      local act=""
      [ "$_KEY" = "ENTER" ] && { [ "$sel" -eq 5 ] && act="0" || act=$((sel + 1)); }
      case "$_KEY" in 1|2|3|4|5|0) act="$_KEY" ;; esac
      case "$act" in
        1) toast=$(manage_autostart on 2>&1 | head -n 1 || echo "Autostart updated") ;;
        2) toast=$(manage_autostart off 2>&1 | head -n 1 || echo "Autostart removed") ;;
        3) toast=$(copy_snapshot txt 2>&1 | head -n 1 || echo "Copied snapshot to clipboard") ;;
        4)
          _cursor_show
          local wsec=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Refresh interval in seconds (Enter for 2s): ")" wsec </dev/tty
          run_watch_mode "${wsec:-2}"
          _alt_enter; printf '\033[2J\033[H' ;;
        5)
          _cursor_show; printf '\033[2J\033[H'
          local jpath="" jval=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} JSON dot path (e.g. .logo.type or .display.separator): ")" jpath </dev/tty
          if [ -n "$jpath" ]; then
            echo "Current value:"
            get_config_path "$jpath" 2>&1 || true
            echo ""
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} New value (Enter to keep read-only): ")" jval </dev/tty
            [ -n "$jval" ] && set_config_path "$jpath" "$jval" || true
            echo ""; _tui_pause
          fi
          printf '\033[2J\033[H' ;;
        0) _cursor_show; break ;;
      esac
    fi
  done
}

