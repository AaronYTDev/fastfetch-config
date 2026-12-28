# ── Main Breathable Centered TUI Menu ────────────────────────
# ── Create & Automate Hub (animations, share cards, rules, journal, shortcuts) ──
_TUI_ANSWER=""
_tui_prompt() {
  _TUI_ANSWER=""
  _alt_leave
  _cursor_show
  printf '%s%s%s ' "$C_ACC_B" "${1:-Input:}" "$C_RST"
  IFS= read -r _TUI_ANSWER || _TUI_ANSWER=""
  _alt_enter
  _cursor_hide
}

tui_create_hub() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[12]$ ]] || tab=1
  local sel=0 dirty=1 toast=""
  local -a a_names=()
  local a_total=0
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      mkdir -p "$ANIMS_DIR"
      shopt -s nullglob
      local -a _ad=("$ANIMS_DIR"/*)
      shopt -u nullglob
      a_names=()
      local _d=""
      for _d in "${_ad[@]}"; do
        [ -d "$_d" ] || continue
        [ "$(_anim_frame_count "$_d")" -gt 0 ] && a_names+=("${_d##*/}")
      done
      a_total=${#a_names[@]}
      dirty=0
    fi

    local total=6
    [ "$tab" -eq 1 ] && total=$(( a_total > 0 ? a_total : 1 ))
    [ "$sel" -ge "$total" ] && sel=$(( total - 1 ))
    [ "$sel" -lt 0 ] && sel=0

    local t1="${C_DIM}   Animations & Cards   ${C_RST}"
    local t2="${C_DIM}   Automate   ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD}▸ Animations & Cards   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_GREEN_B}${C_BOLD}▸ Automate   ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_MAGENTA_B}${C_BOLD}Create & Automate${C_RST}"
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" 4 30 "tab:1"
    _hit_add "$tab_row" 31 56 "tab:2"
    _f_row "   ${t1}    ${t2}"
    _f_sep

    if [ "$tab" -eq 1 ]; then
      _f_section "YOUR ANIMATIONS (${a_total})"
      if [ "$a_total" -eq 0 ]; then
        _f_gpad "${C_DIM}No animations yet.${C_RST}"
        _f_gpad "${C_DIM}Press [n] to create one, then [a] to add a frame.${C_RST}"
        _f_blank
        _f_blank
      else
        local i=0 act="" nm="" fr=0 mark=""
        act=$(_anim_active_name)
        for ((i = 0; i < a_total; i++)); do
          nm="${a_names[$i]}"
          fr=$(_anim_frame_count "$ANIMS_DIR/$nm")
          mark=" "
          [ "$nm" = "$act" ] && mark="*"
          _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
          if [ "$i" -eq "$sel" ]; then
            _f_gpad "${C_SEL_BG}${C_ACC_B}▸${C_GREEN_B}${mark}${C_RST}${C_SEL_BG} ${C_WHITE}${C_BOLD}${nm}${C_RST}${C_SEL_BG}${C_DIM}  ${fr} frame(s)${C_RST}"
          else
            _f_gpad " ${C_GREEN_B}${mark}${C_RST} ${nm}${C_DIM}  ${fr} frame(s)${C_RST}"
          fi
        done
      fi
      _f_blank
      _f_sep
      _f_section "ACTIONS"
      _f_gpad "${C_GREEN_B}n${C_RST}) New animation      ${C_GREEN_B}a${C_RST}) Add a frame"
      _f_blank
      _f_gpad "${C_ACC_B}Enter${C_RST}) Play             ${C_GREEN_B}s${C_RST}) Set as logo"
      _f_blank
      _f_gpad "${C_YELLOW_B}o${C_RST}) Turn off          ${C_RED_B}x${C_RST}) Delete"
      _f_blank
      _f_gpad "${C_MAGENTA_B}r${C_RST}) Record card      ${C_CYAN_B}t${C_RST}) Selftest"
      _f_blank
      _f_gpad "${C_CYAN_B}g${C_RST}) Save animation as GIF"
    else
      _f_section "CONTEXT RULES"
      local r_state="off"
      [ -f "$RULES_FLAG" ] && r_state="on"
      _f_menu_item 0 "$sel" "1" "Rules: switch on/off" "currently ${r_state}" "$C_GREEN_B"
      _f_menu_item 1 "$sel" "2" "Add a rule"           "when -> action"     "$C_CYAN_B"
      _f_blank
      _f_menu_item 2 "$sel" "3" "Test rules now"       "show what matches here" "$C_ACC_B"
      _f_blank
      _f_sep
      _f_section "JOURNAL & SHORTCUTS"
      _f_menu_item 3 "$sel" "4" "Journal: last 15"     "what changed and when" "$C_YELLOW_B"
      _f_blank
      _f_menu_item 4 "$sel" "5" "Shortcuts: add"       "ff alias set <name>" "$C_MAGENTA_B"
      _f_blank
      _f_menu_item 5 "$sel" "6" "Shortcuts: list"      "your own commands"   "$C_CYAN_B"
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add " ${C_DIM}[Tab] Section  [Enter] Select  [q/Esc] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local choice=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + total) % total )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % total )); continue ;;
      TAB|RIGHT) tab=$(( (tab % 2) + 1 )); sel=0; continue ;;
      SHIFT_TAB|LEFT) tab=$(( tab == 1 ? 2 : 1 )); sel=0; continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
            row:*) sel="${_HIT_MATCH#row:}"; choice="play" ;;
            item:*) sel="${_HIT_MATCH#item:}"; choice="pick" ;;
          esac
        else
          continue
        fi ;;
      ENTER) choice="pick" ;;
      *) choice="$_KEY" ;;
    esac

    if [ "$tab" -eq 1 ]; then
      local aname=""
      [ "$a_total" -gt 0 ] && aname="${a_names[$sel]}"
      case "$choice" in
        play|pick)
          if [ -n "$aname" ]; then
            anim_play "$aname"
            _alt_enter
            printf '\033[2J\033[H'
            dirty=1
            toast="Played '$aname'"
          else
            toast="No animation yet. Press [n] to create one."
          fi ;;
        n|N)
          _tui_prompt "Name for the new animation:"
          if [ -n "$_TUI_ANSWER" ]; then
            if anim_new "$_TUI_ANSWER" >/dev/null 2>&1; then
              toast="Created '$_TUI_ANSWER'"
              dirty=1
            else
              toast="Could not create '$_TUI_ANSWER'"
            fi
          fi ;;
        a|A)
          if [ -z "$aname" ]; then
            toast="Create an animation first with [n]"
          else
            _tui_prompt "Frame text for '$aname':"
            if [ -n "$_TUI_ANSWER" ]; then
              if anim_add "$aname" "$_TUI_ANSWER" >/dev/null 2>&1; then
                toast="Frame added to '$aname'"
                dirty=1
              else
                toast="Could not add the frame"
              fi
            fi
          fi ;;
        s|S)
          if [ -z "$aname" ]; then
            toast="No animation selected"
          elif anim_activate "$aname" >/dev/null 2>&1; then
            toast="'$aname' is now your logo"
          fi ;;
        o|O)
          anim_off >/dev/null 2>&1 || true
          toast="Animation turned off" ;;
        x|X)
          if [ -z "$aname" ]; then
            toast="No animation to delete"
          else
            _tui_prompt "Type yes to delete '$aname':"
            if [ "$_TUI_ANSWER" = "yes" ]; then
              anim_remove "$aname" >/dev/null 2>&1 || true
              toast="Deleted '$aname'"
              sel=0
              dirty=1
            else
              toast="Delete cancelled"
            fi
          fi ;;
        r|R)
          _cursor_show
          printf '\033[2J\033[H'
          record_card "" 2>&1 | tail -n 3 || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H'
          dirty=1 ;;
        g|G)
          if [ -z "$aname" ]; then
            toast="No animation selected"
          else
            _cursor_show
            printf '\033[2J\033[H'
            anim_render "$aname" "$HOME/${aname}.gif" 2>&1 | tail -n 3 || true
            _tui_pause
            _alt_enter
            printf '\033[2J\033[H'
            dirty=1
          fi ;;
        t|T)
          _cursor_show
          printf '\033[2J\033[H'
          selftest_run || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H'
          dirty=1 ;;
        q|Q|ESC) break ;;
      esac
    else
      if [ "$choice" = "pick" ]; then
        case "$sel" in
          0) choice="toggle" ;;
          1) choice="addrule" ;;
          2) choice="testrules" ;;
          3) choice="journal" ;;
          4) choice="addalias" ;;
          5) choice="listalias" ;;
        esac
      fi
      case "$choice" in
        toggle)
          if [ -f "$RULES_FLAG" ]; then
            rules_cmd off >/dev/null 2>&1 || true
            toast="Context rules are off"
          else
            rules_cmd on >/dev/null 2>&1 || true
            toast="Context rules are on (they run on plain ff)"
          fi ;;
        addrule)
          _tui_prompt "When (host:*, time:18:00-06:00, width:<80):"
          local when_ans="$_TUI_ANSWER"
          _tui_prompt "Action (preset:minimal, theme:nord, logo:arch, profile:x):"
          local then_ans="$_TUI_ANSWER"
          if [ -n "$when_ans" ] && [ -n "$then_ans" ]; then
            if rules_cmd add "$when_ans" "$then_ans" >/dev/null 2>&1; then
              toast="Rule added"
            else
              toast="Rule rejected, check the format"
            fi
          fi ;;
        testrules)
          _cursor_show
          printf '\033[2J\033[H'
          rules_cmd test || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H' ;;
        journal)
          _cursor_show
          printf '\033[2J\033[H'
          journal_cmd list 15 || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H' ;;
        addalias)
          _tui_prompt "Shortcut name:"
          local alias_ans="$_TUI_ANSWER"
          _tui_prompt "Command (e.g. color theme nord):"
          local alias_cmd_ans="$_TUI_ANSWER"
          if [ -n "$alias_ans" ] && [ -n "$alias_cmd_ans" ]; then
            if alias_cmd set "$alias_ans" "$alias_cmd_ans" >/dev/null 2>&1; then
              toast="Shortcut '$alias_ans' saved"
            else
              toast="Could not save the shortcut"
            fi
          fi ;;
        listalias)
          _cursor_show
          printf '\033[2J\033[H'
          alias_cmd list || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H' ;;
        t|T)
          _cursor_show
          printf '\033[2J\033[H'
          selftest_run || true
          _tui_pause
          _alt_enter
          printf '\033[2J\033[H'
          dirty=1 ;;
        q|Q|ESC) break ;;
      esac
    fi
  done
  _alt_leave
  _cursor_show
}

tui_menu() {
  auto_logo_mode; check_update_quiet
  local ver="$VERSION"
  local sel=0 count=10 dirty=1 toast="" respects=0
  local cur_logo="auto" cur_ltype="auto" cur_mods="0" cur_ff_fx="off" u_dep=0 r_dep=0 pal_dots=""
  local -a actions=("1" "2" "3" "4" "5" "6" "7" "8" "9" "10")

  _alt_enter
  _term_dims
  _tui_update_margin
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      IFS=$'\t' read -r cur_logo cur_ltype cur_mods < <(jq_read -r '[((.logo.source // "") | if . == "" then "auto" else . end), (.logo.type // "auto"), ((.modules // []) | length | tostring)] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\tauto\t0')
      cur_logo="${cur_logo##*/}"
      [ "${#cur_logo}" -gt 16 ] && cur_logo="${cur_logo:0:13}..."
      cur_ff_fx="off"
      [ -s "$ACTIVE_FX_FILE" ] && IFS= read -r cur_ff_fx < "$ACTIVE_FX_FILE" 2>/dev/null || cur_ff_fx="off"
      [ -z "$cur_ff_fx" ] && cur_ff_fx="off"
      u_dep=$(_undo_depth)
      r_dep=$(_redo_depth)
      pal_dots=$(_tui_palette_swatches)
      dirty=0
    fi
    local fx_hdr="${C_DIM}fx:off${C_RST}"
    if [ "$cur_ff_fx" != "off" ] && [ "$cur_ff_fx" != "none" ]; then
      fx_hdr="${C_GREEN_B}fx:${cur_ff_fx}${C_RST}"
    fi
    local hist_hdr="${C_DIM}undo:${u_dep}${C_RST}"
    [ "$r_dep" -gt 0 ] && hist_hdr="${C_DIM}undo:${u_dep}/redo:${r_dep}${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    if [ -n "$pal_dots" ]; then
      _f_center "${C_ACC_B}${C_BOLD}fastfetch-config${C_RST}  ${C_DIM}${ver}${C_RST}   ${pal_dots}"
    else
      _f_center "${C_ACC_B}${C_BOLD}fastfetch-config${C_RST}  ${C_DIM}${ver}${C_RST}"
    fi
    _f_center "${C_DIM}logo ${C_WHITE}${cur_logo}${C_DIM} (${cur_ltype})  ·  ${cur_mods} mods  ·  ${hist_hdr}  ·  ${fx_hdr}"
    _f_blank
    _f_sep

    _f_section "APPEARANCE"
    _f_menu_item 0 "$sel" "1" "Modules & Presets"   "Edit, custom/cmd, presets"    "$C_ACC_B"
    _f_menu_item 1 "$sel" "2" "Logo, ASCII & Fetch" "Gallery, ASCII, gh:user, vid" "$C_ACC_B"
    _f_menu_item 2 "$sel" "3" "Colors & Gradients"  "18 themes, RGB grad, WCAG"    "$C_ACC_B"
    _f_menu_item 3 "$sel" "4" "Display & Recipes"   "7 style recipes, bars, auto"  "$C_ACC_B"

    _f_section "MEDIA & TOOLS"
    _f_menu_item 4 "$sel" "5" "YouTube Media"       "Search, video loop & audio"   "$C_YELLOW_B"
    _f_menu_item 5 "$sel" "6" "FX & Arcade Studio"  "3D shaders, sandbox & games"  "$C_MAGENTA_B"
    _f_menu_item 6 "$sel" "7" "Spec Card & Clock"   "Instant card, clock & copy"   "$C_GREEN_B"

    _f_section "WORKSPACE & SYSTEM"
    _f_menu_item 7 "$sel" "8" "Workspace & Export"  "Profiles, .ffpack, SVG, clip" "$C_GREEN_B"
    _f_menu_item 8 "$sel" "9" "System & History"    "Linter, profiler, Time-Machine" "$C_GREEN_B"

    _f_section "CREATE & AUTOMATE"
    _f_menu_item 9 "$sel" "10" "Create & Automate"  "Anims, cards, rules, log"     "$C_MAGENTA_B"

    _f_blank
    _f_sep
    local qb_row="$_FRAME_ROW"
    _hit_add "$qb_row" $((3 + _TUI_LM_W))  $((14 + _TUI_LM_W)) "act:v"
    _hit_add "$qb_row" $((15 + _TUI_LM_W)) $((26 + _TUI_LM_W)) "act:x"
    _hit_add "$qb_row" $((27 + _TUI_LM_W)) $((35 + _TUI_LM_W)) "act:z"
    _hit_add "$qb_row" $((36 + _TUI_LM_W)) $((46 + _TUI_LM_W)) "act:c"
    _hit_add "$qb_row" $((47 + _TUI_LM_W)) $((58 + _TUI_LM_W)) "act:/"
    _hit_add "$qb_row" $((59 + _TUI_LM_W)) $((67 + _TUI_LM_W)) "act:q"
    _f_center "${C_ACC_B}[V]${C_RST}Preview  ${C_MAGENTA_B}[X]${C_RST}Shuffle  ${C_GREEN_B}[Z]${C_RST}Undo  ${C_ACC_B}[C]${C_RST}Accent  ${C_YELLOW_B}[/]${C_RST}Palette  ${C_RED_B}[Q]${C_RST}Exit"
    _f_bot

    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Enter/Click] Open  [R] Redo  [E] Edit  [T] FX  [0] Fetch/Neo  [M] Create  [A] Help${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local choice=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; choice="${actions[$sel]}" ;;
            act:/)
              choice=$(_tui_command_palette 2>/dev/tty || true)
              printf '\033[2J\033[H'
              [ -z "$choice" ] && continue ;;
            act:*)  choice="${_HIT_MATCH#act:}" ;;
          esac
        else
          continue
        fi ;;
      ENTER)
        choice="${actions[$sel]}" ;;
      "/")
        choice=$(_tui_command_palette 2>/dev/tty || true)
        printf '\033[2J\033[H'
        [ -z "$choice" ] && continue ;;
      *)
        choice="$_KEY" ;;
    esac

    case "$choice" in
      1) tui_module_studio 1; dirty=1; printf '\033[2J\033[H' ;;
      s|S) tui_module_studio 2; dirty=1; printf '\033[2J\033[H' ;;
      p|P) tui_module_studio 3; dirty=1; printf '\033[2J\033[H' ;;
      2) tui_logo; dirty=1; printf '\033[2J\033[H' ;;
      l|L) gallery; dirty=1; printf '\033[2J\033[H' ;;
      3) tui_colors; dirty=1; printf '\033[2J\033[H' ;;
      4|d|D) tui_display 1; dirty=1; printf '\033[2J\033[H' ;;
      P_RECIPES) tui_display 3; dirty=1; printf '\033[2J\033[H' ;;
      5|y|Y) tui_youtube_search; dirty=1; printf '\033[2J\033[H' ;;
      6) tui_fx_studio 1; dirty=1; printf '\033[2J\033[H' ;;
      7) tui_quick_tools; dirty=1; printf '\033[2J\033[H' ;;
      8|P_PROFILES) tui_workspace_hub 1; dirty=1; printf '\033[2J\033[H' ;;
      9) tui_system_hub 1; dirty=1; printf '\033[2J\033[H' ;;
      10|m|M) tui_create_hub 1; dirty=1; printf '\033[2J\033[H' ;;
      0|n|N) tui_other_fetchers; dirty=1; printf '\033[2J\033[H' ;;
      b|B) tui_system_hub 2; dirty=1; printf '\033[2J\033[H' ;;
      c|C)
        set_tui_accent cycle >/dev/null 2>&1 || true
        toast="TUI accent theme -> ${TUI_ACCENT_NAME}" ;;
      u|U) _cursor_show; printf '\033[2J\033[H'; self_update; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_CARD) _cursor_show; printf '\033[2J\033[H'; show_spec_card || true; _tui_pause; printf '\033[2J\033[H' ;;
      P_CLOCK) run_clock_mode; _alt_enter; printf '\033[2J\033[H' ;;
      P_COPY) toast=$(copy_snapshot txt 2>&1 | head -n 1 || echo "Copied snapshot") ;;
      P_HISTORY) tui_history_browser; dirty=1; printf '\033[2J\033[H' ;;
      P_SYNC_THEME) _cursor_show; printf '\033[2J\033[H'; sync_theme auto || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_AUDIT) _cursor_show; printf '\033[2J\033[H'; audit_colors || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_FFPACK) _cursor_show; printf '\033[2J\033[H'; export_config "fastfetch-bundle.ffpack" || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_SNAP) _cursor_show; printf '\033[2J\033[H'; export_snapshot svg || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_DOTFILES) _cursor_show; printf '\033[2J\033[H'; manage_dotfiles export || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_AUTOSTART) tui_workspace_hub 3; dirty=1; printf '\033[2J\033[H' ;;
      P_WATCH) run_watch_mode 2; _alt_enter; dirty=1; printf '\033[2J\033[H' ;;
      P_LINT) _cursor_show; printf '\033[2J\033[H'; lint_config || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_PROF) _cursor_show; printf '\033[2J\033[H'; bench_fastfetch --modules || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_CACHE) _cursor_show; printf '\033[2J\033[H'; manage_cache status || true; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_CAPS) _cursor_show; printf '\033[2J\033[H'; print_term_caps; echo; _tui_pause; dirty=1; printf '\033[2J\033[H' ;;
      P_ARCADE) tui_fx_studio 2; dirty=1; printf '\033[2J\033[H' ;;
      P_PULSE) _ff_run_interactive_engine "fx" "pulse"; _alt_enter; dirty=1; printf '\033[2J\033[H' ;;
      P_3D) _ff_run_interactive_engine "fx" "3d"; _alt_enter; dirty=1; printf '\033[2J\033[H' ;;
      i|I) _ff_run_interactive_engine "interact" "sandbox"; _alt_enter; dirty=1; printf '\033[2J\033[H' ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H' ;;
      e|E)
        _alt_leave; _cursor_show
        edit_config || true
        _alt_enter
        dirty=1 ;;
      x|X)
        shuffle_setup >/dev/null 2>&1 || true
        dirty=1
        toast="Shuffled logo + color theme. Press [V] to preview or [Z] to undo." ;;
      z|Z)
        if [ "$(_undo_depth)" -gt 0 ]; then
          undo_last >/dev/null 2>&1 || true
          dirty=1
          toast="Undid last change (depth: $(_undo_depth)). Press [R] to redo."
        else
          toast="Nothing to undo yet."
        fi ;;
      r|R|P_REDO)
        if [ "$(_redo_depth)" -gt 0 ]; then
          redo_last >/dev/null 2>&1 || true
          dirty=1
          toast="Redid change (redo left: $(_redo_depth))."
        else
          toast="Nothing to redo."
        fi ;;
      t|T)
        toast=$(run_ff_fx toggle 2>/dev/null | head -n 1 || echo "Toggled Interactive FX")
        dirty=1 ;;
      a|A|'?') _cursor_show; printf '\033[2J\033[H'; usage; echo; _tui_pause; printf '\033[2J\033[H' ;;
      f|F)
        respects=$(( respects + 1 ))
        case "$respects" in
          1)   toast="F's in the chat. Respects paid to fastfetch-config. [o7]" ;;
          2)   toast="Respects paid x2. Double salute! [o7]" ;;
          5)   toast="x5 Combo! Even fastfetch stopped fetching to watch." ;;
          10)  toast="x10 Respects! Terminal honor +100. [o7]" ;;
          25)  toast="x25 Respects! At this point you are paying rent." ;;
          50)  toast="x50 ULTRA RESPECT! You officially own the F key. o7" ;;
          100) toast="x100 RESPECTS! Hall of Fame unlocked." ;;
          *)   toast="x${respects} Respects paid. [o7]" ;;
        esac ;;
      q|Q|ESC)
        _alt_leave; _cursor_show
        echo -e "${C_GREEN}Goodbye!${C_RST}"; echo
        if command -v fastfetch &>/dev/null; then
          auto_logo_mode
          _cleanup
          if [ "${FF_IS_IMAGE:-0}" -eq 1 ]; then
            auto_fit_and_run --pipe false
          else
            auto_fit_and_run
          fi
        fi
        break ;;
      *) ;;
    esac
  done
  _alt_leave
  _cursor_show
}

