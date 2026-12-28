# ── TUI Unified System, Health, Profiler & Recovery Hub ───────
tui_system_hub() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[123]$ ]] || tab=1
  local sel=0 dirty=1 toast=""
  local st_logo="" st_img="" st_mcnt="0" st_undo="0" st_redo="0"
  local -a b_files=()
  local b_total=0

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\t' read -r st_logo st_img st_mcnt < <(
        jq_read -r '[
          (if (.logo.source // "") == "" then "auto" else .logo.source end),
          (.logo.type // "auto"),
          ((.modules // []) | length | tostring)
        ] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\tauto\t0'
      )
      st_logo="${st_logo##*/}"
      [ "${#st_logo}" -gt 20 ] && st_logo="${st_logo:0:17}..."
      st_undo=$(_undo_depth)
      st_redo=$(_redo_depth)
      mkdir -p "$BACKUP_DIR"
      shopt -s nullglob; b_files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
      b_total=${#b_files[@]}
      dirty=0
    fi

    local total=7
    [ "$tab" -eq 2 ] && total="$b_total"
    [ "$tab" -eq 3 ] && total=7
    if [ "$total" -gt 0 ]; then
      [ "$sel" -ge "$total" ] && sel=$((total - 1))
      [ "$sel" -lt 0 ] && sel=0
    else
      sel=0
    fi

    local t1="${C_DIM}  Health & Speed ${C_RST}"
    local t2="${C_DIM}  Backups & Cache${C_RST}"
    local t3="${C_DIM}  History & Reset${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD}▸ Health & Speed ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_YELLOW_B}${C_BOLD}▸ Backups & Cache${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_RED_B}${C_BOLD}▸ History & Reset${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}System, Health & Recovery Hub${C_RST}   ${C_DIM}${VERSION}${C_RST}"
    _f_center "${C_DIM}logo: ${C_WHITE}${st_logo}${C_DIM} (${st_img})  |  mods: ${st_mcnt}  |  undo: ${st_undo}  redo: ${st_redo}${C_RST}"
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
      _f_menu_item 0 "$sel" "1" "Config Linter & Score"   "0-100 audit (syntax/caps/dups)" "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Auto-Fix Lint Issues"    "clean JSONC, dups & fallback"   "$C_CYAN_B"
      _f_menu_item 2 "$sel" "3" "Module Latency Profiler" "rank slowest modules in ms"     "$C_MAGENTA_B"
      _f_blank
      _f_menu_item 3 "$sel" "4" "Doctor Diagnostics"      "check dependencies & repair"    "$C_YELLOW_B"
      _f_menu_item 4 "$sel" "5" "Terminal Capabilities"   "Kitty/Sixel/Truecolor matrix"   "$C_CYAN_B"
      _f_menu_item 5 "$sel" "6" "Edit Raw config.jsonc"   "validated with auto-revert"     "$C_GREEN_B"
      _f_menu_item 6 "$sel" "0" "Back to Main Menu"       ""                               "$C_RED_B"
    elif [ "$tab" -eq 2 ]; then
      local win=9
      if [ "$b_total" -eq 0 ]; then
        _f_gpad "${C_DIM}No backups yet - press [c] to create one, or [s] for Cache Overview.${C_RST}"
        local j=0
        for ((j=1; j<win; j++)); do _f_blank; done
      else
        local start=0 end=0 i=0
        if [ "$b_total" -gt "$win" ]; then
          start=$(( sel - win / 2 ))
          [ "$start" -lt 0 ] && start=0
          [ $((start + win)) -gt "$b_total" ] && start=$((b_total - win))
        fi
        end=$(( start + win - 1 ))
        [ "$end" -ge "$b_total" ] && end=$((b_total - 1))
        for ((i=start; i<=end; i++)); do
          local bn="${b_files[$i]##*/}"; bn="${bn%.jsonc}"
          [ "${#bn}" -gt 52 ] && bn="${bn:0:49}..."
          local num=""
          printf -v num "%2d" $((i + 1))
          _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
          if [ "$i" -eq "$sel" ]; then
            _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}${C_SEL_BG}) ${C_WHITE}${C_BOLD}${bn}${C_RST}"
          else
            _f_gpad " ${C_GREEN_B}${num}${C_RST}) ${bn}"
          fi
        done
        local pad_rows=$(( win - (end - start + 1) )) j=0
        for ((j=0; j<pad_rows; j++)); do _f_blank; done
      fi
      _f_blank
      _f_sep
      _f_gpad "${C_GREEN_B}c${C_RST}) Backup  ${C_CYAN_B}Enter${C_RST}) Restore  ${C_CYAN_B}d${C_RST}) Diff  ${C_RED_B}x${C_RST}) Del  ${C_YELLOW_B}s${C_RST}) Cache Info  ${C_MAGENTA_B}p${C_RST}) Prune"
    else
      _f_menu_item 0 "$sel" "1" "Undo Previous Step"      "${st_undo} step(s) in history"    "$C_CYAN_B"
      _f_menu_item 1 "$sel" "2" "Redo Next Step"          "${st_redo} step(s) available"     "$C_GREEN_B"
      _f_menu_item 2 "$sel" "3" "Undo Time-Machine"       "browse, diff & restore snapshots" "$C_YELLOW_B"
      _f_blank
      _f_menu_item 3 "$sel" "4" "Reset Single Module"     "restore one module to auto"       "$C_YELLOW_B"
      _f_menu_item 4 "$sel" "5" "Reset Default Modules"   "restore 18 default modules"       "$C_YELLOW_B"
      _f_menu_item 5 "$sel" "6" "Factory Reset Config"    "fresh default config.jsonc"       "$C_RED_B"
      _f_menu_item 6 "$sel" "0" "Back to Main Menu"       ""                                 "$C_RED_B"
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Tab] Switch Section  [Enter] Run  [z] Undo  [r] Redo  [v] Preview  [q] Back${C_RST}"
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
            if [ "$tab" -eq 2 ]; then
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
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid previous step"; dirty=1; continue ;;
      r|R) [ "$tab" -ne 2 ] && { redo_last >/dev/null 2>&1 || true; toast="Redid next step"; dirty=1; continue; } ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H'; continue ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac

    if [ "$tab" -eq 1 ]; then
      local act=""
      [ "$_KEY" = "ENTER" ] && { [ "$sel" -eq 6 ] && act="0" || act=$((sel + 1)); }
      case "$_KEY" in 1|2|3|4|5|6|0) act="$_KEY" ;; esac
      case "$act" in
        1) _cursor_show; printf '\033[2J\033[H'; lint_config || true; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        2) _cursor_show; printf '\033[2J\033[H'; lint_config --fix || true; echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
        3) _cursor_show; printf '\033[2J\033[H'; bench_fastfetch --modules || true; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        4) _cursor_show; printf '\033[2J\033[H'; doctor || true; echo ""; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
        5) _cursor_show; printf '\033[2J\033[H'; print_term_caps; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        6)
          local was_alt="$_ALT_ACTIVE"
          _alt_leave; _cursor_show
          edit_config || true
          [ "$was_alt" -eq 1 ] && _alt_enter
          dirty=1; printf '\033[2J\033[H' ;;
        0) _cursor_show; break ;;
      esac
    elif [ "$tab" -eq 2 ]; then
      case "$_KEY" in
        c|C)
          _cursor_show
          local bname=""
          read -r -p "Backup name (Enter for timestamp): " bname </dev/tty
          backup_config "$bname" >/dev/null 2>&1 || true
          toast="Backup saved${bname:+: $bname}"; dirty=1
          printf '\033[2J\033[H' ;;
        r|R|ENTER)
          if [ "$b_total" -gt 0 ]; then
            local bn="${b_files[$sel]##*/}"; bn="${bn%.jsonc}"
            restore_config "$bn" >/dev/null 2>&1 || true
            toast="Restored backup: ${bn}"; dirty=1
          fi ;;
        d|D)
          if [ "$b_total" -gt 0 ]; then
            _cursor_show; printf '\033[2J\033[H'
            local bn="${b_files[$sel]##*/}"; bn="${bn%.jsonc}"
            diff_config "$bn"; echo ""; _tui_pause; printf '\033[2J\033[H'
          fi ;;
        x|X|DELETE|BACKSPACE)
          if [ "$b_total" -gt 0 ]; then
            local bn="${b_files[$sel]##*/}"; bn="${bn%.jsonc}"
            remove_backup "$bn" >/dev/null 2>&1 || true
            toast="Deleted backup: ${bn}"; dirty=1
          fi ;;
        s|S)
          _cursor_show; printf '\033[2J\033[H'
          manage_cache status || true; echo ""; _tui_pause; printf '\033[2J\033[H' ;;
        p|P)
          manage_cache prune >/dev/null 2>&1 || true
          toast="Pruned temporary caches & old backups"; dirty=1 ;;
      esac
    else
      local act=""
      [ "$_KEY" = "ENTER" ] && { [ "$sel" -eq 6 ] && act="0" || act=$((sel + 1)); }
      case "$_KEY" in 1|2|3|4|5|6|0) act="$_KEY" ;; esac
      case "$act" in
        1) undo_last >/dev/null 2>&1 || true; toast="Undid previous step"; dirty=1 ;;
        2) redo_last >/dev/null 2>&1 || true; toast="Redid next step"; dirty=1 ;;
        3) tui_history_browser; dirty=1; printf '\033[2J\033[H' ;;
        4)
          _cursor_show
          local rname=""
          read -r -p "Module name to reset: " rname </dev/tty
          [ -n "$rname" ] && { reset_module "$rname"; dirty=1; _tui_pause; }
          printf '\033[2J\033[H' ;;
        5) apply_preset default >/dev/null 2>&1 || true; toast="Default modules restored"; dirty=1 ;;
        6) _cursor_show; reset_config; dirty=1; _tui_pause; printf '\033[2J\033[H' ;;
        0) _cursor_show; break ;;
      esac
    fi
  done
}

