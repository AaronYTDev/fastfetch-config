# ── TUI Helpers (Flicker-Free Buffered Frames + Arrow Keys) ─
_tui_pause() {
  _cursor_show
  echo -n "Press enter..."
  read -r _ </dev/tty 2>/dev/null || true
}

# ── TUI Unified 3-Tab Module, Catalog & Preset Studio ─────────
tui_module_studio() {
  local tab="${1:-1}"
  [[ "$tab" =~ ^[123]$ ]] || tab=1
  local sel=0 dirty=1 toast="" win=13

  local -a cat_names=(
    title separator os host kernel uptime packages shell
    display de wm theme icons font terminal terminalfont
    cpu gpu memory swap disk battery poweradapter
    localip publicip wifi bluetooth media sound
    vulkan opengl loadavg processes users weather datetime
    bios board locale break colors
  )
  local -a cat_desc=(
    "User & hostname header" "Horizontal rule line" "Operating system" "Machine model"
    "Kernel version" "System uptime" "Installed packages" "Current shell"
    "Monitors & resolution" "Desktop environment" "Window manager" "GTK/Qt theme"
    "Icon theme" "System font" "Terminal emulator" "Terminal font"
    "CPU model & cores" "GPU model" "RAM usage" "Swap usage"
    "Disk space" "Battery level" "AC power adapter" "Local IP address"
    "Public IP address" "Wi-Fi SSID & link" "Bluetooth devices" "Now playing media"
    "Audio output & volume" "Vulkan driver" "OpenGL renderer" "System load average"
    "Running processes" "Logged-in users" "Local weather" "Current date & time"
    "BIOS / UEFI info" "Motherboard model" "System locale" "Blank spacer line"
    "Terminal color blocks"
  )

  local -a mods=() mod_fmts=()
  local -a c_names=() c_state=() c_val=() c_desc=()
  local active_total=0 cat_total=0

  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      _heal_os_off
      mods=(); mod_fmts=()
      local raw_map="" mt="" mf="" mi=0 exists_in_c=0 qm="" found=0 val=""
      raw_map=$(jq_read -r '.modules[]? | if type == "string" then [., ""] elif (.type == "custom" and .key == "OS") then ["os", (.format // "")] else [(.type // ""), (.format // .string // .symbol // "")] end | @tsv' "$CONFIG_FILE" 2>/dev/null || true)
      while IFS=$'\t' read -r mt mf; do
        [ -n "$mt" ] && { mods+=("$mt"); mod_fmts+=("$mf"); }
      done <<< "$raw_map"
      active_total=${#mods[@]}

      c_names=("${cat_names[@]}")
      c_desc=("${cat_desc[@]}")
      c_state=(); c_val=()
      for ((mi=0; mi<active_total; mi++)); do
        mt="${mods[$mi]}"
        exists_in_c=0
        for qm in "${c_names[@]}"; do
          [ "$qm" = "$mt" ] && { exists_in_c=1; break; }
        done
        if [ "$exists_in_c" -eq 0 ]; then
          c_names+=("$mt")
          c_desc+=("Custom config module")
        fi
      done
      cat_total=${#c_names[@]}

      for qm in "${c_names[@]}"; do
        found=0; val=""
        for ((mi=0; mi<active_total; mi++)); do
          if [ "${mods[$mi]}" = "$qm" ]; then
            found=1; val="${mod_fmts[$mi]}"; break
          fi
        done
        c_state+=("$found")
        c_val+=("$val")
      done
      dirty=0
    fi

    local total=0
    if [ "$tab" -eq 1 ]; then
      total="$active_total"
    elif [ "$tab" -eq 2 ]; then
      total="$cat_total"
    else
      total=12
    fi
    if [ "$total" -gt 0 ]; then
      [ "$sel" -ge "$total" ] && sel=$((total - 1))
      [ "$sel" -lt 0 ] && sel=0
    else
      sel=0
    fi

    local t1="${C_DIM}  Active Order   ${C_RST}"
    local t2="${C_DIM}  40+ Catalog    ${C_RST}"
    local t3="${C_DIM}  Presets & UI   ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD}▸ Active Order   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_YELLOW_B}${C_BOLD}▸ 40+ Catalog    ${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_GREEN_B}${C_BOLD}▸ Presets & UI   ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_CYAN_B}${C_BOLD}Module, Catalog & Layout Studio${C_RST}   ${C_DIM}(${active_total} active)${C_RST}"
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
      if [ "$active_total" -eq 0 ]; then
        _f_gpad "${C_YELLOW_B}0 active modules - Logo-Only / Media Player mode${C_RST}"
        _f_gpad "${C_DIM}Press [Tab] for 40+ Catalog, [a] Add, [+] Custom, or [0] Defaults${C_RST}"
        local j=0
        for ((j=2; j<win; j++)); do
          _f_gpad ""
        done
      else
        local start=0 end=0 i=0
        if [ "$active_total" -gt "$win" ]; then
          start=$(( sel - win / 2 ))
          [ "$start" -lt 0 ] && start=0
          [ $((start + win)) -gt "$active_total" ] && start=$((active_total - win))
        fi
        end=$(( start + win - 1 ))
        [ "$end" -ge "$active_total" ] && end=$((active_total - 1))
        for ((i=start; i<=end; i++)); do
          local num="" fdisp="" mtxt="${mods[$i]}"
          printf -v num "%2d" $((i + 1))
          [ "${#mtxt}" -gt 18 ] && mtxt="${mtxt:0:15}..."
          local pad_m=$(( 18 - ${#mtxt} ))
          local spm=""
          printf -v spm '%*s' "$pad_m" ""
          if [ -n "${mod_fmts[$i]}" ]; then
            fdisp="${mod_fmts[$i]}"
            [ "${#fdisp}" -gt 30 ] && fdisp="${fdisp:0:27}..."
            fdisp=" -> \"${fdisp}\""
          fi
          _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
          if [ "$i" -eq "$sel" ]; then
            _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}${C_SEL_BG}. ${C_WHITE}${C_BOLD}${mtxt}${C_RST}${C_SEL_BG}${spm}${C_YELLOW_B}${fdisp}${C_RST}"
          else
            _f_gpad " ${C_DIM}${num}.${C_RST} ${mtxt}${spm}${C_YELLOW_B}${fdisp}${C_RST}"
          fi
        done
        local pad_rows=$(( win - (end - start + 1) ))
        local j=0
        for ((j=0; j<pad_rows; j++)); do
          _f_gpad ""
        done
      fi
    elif [ "$tab" -eq 2 ]; then
      local start=0 end=0 i=0
      if [ "$cat_total" -gt "$win" ]; then
        start=$(( sel - win / 2 ))
        [ "$start" -lt 0 ] && start=0
        [ $((start + win)) -gt "$cat_total" ] && start=$((cat_total - win))
      fi
      end=$(( start + win - 1 ))
      [ "$end" -ge "$cat_total" ] && end=$((cat_total - 1))
      for ((i=start; i<=end; i++)); do
        local nm="${c_names[$i]}"
        local st="${c_state[$i]}"
        local vl="${c_val[$i]}"
        local ds="${c_desc[$i]}"
        local mark="${C_DIM}[ ]${C_RST}"
        [ "$st" -eq 1 ] && mark="${C_GREEN_B}[✓]${C_RST}"
        local nmd="$nm"
        [ "${#nmd}" -gt 14 ] && nmd="${nmd:0:11}..."
        local pad_n=$(( 15 - ${#nmd} ))
        [ "$pad_n" -lt 1 ] && pad_n=1
        local sp=""
        printf -v sp '%*s' "$pad_n" ""
        local vdisp=""
        if [ -n "$vl" ] && [ "$st" -eq 1 ]; then
          local vcut="$vl"
          [ "${#vcut}" -gt 38 ] && vcut="${vcut:0:35}..."
          vdisp="${C_YELLOW_B}\"${vcut}\"${C_RST}"
        else
          local dcut="$ds"
          [ "${#dcut}" -gt 40 ] && dcut="${dcut:0:37}..."
          vdisp="${C_DIM}${dcut}${C_RST}"
        fi
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${i}"
        if [ "$i" -eq "$sel" ]; then
          _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${mark}${C_SEL_BG} ${C_WHITE}${C_BOLD}${nmd}${C_RST}${C_SEL_BG}${sp}${vdisp}${C_RST}"
        else
          _f_gpad "  ${mark} ${nmd}${sp}${vdisp}"
        fi
      done
    else
      local -a p_keys=("1" "2" "3" "4" "5" "6" "7" "8" "9" "a" "b" "0")
      local -a p_lbls=(
        "Default       (18 balanced modules)"
        "Minimal       (11 core essentials)"
        "Dev           (editor, shell, terminal, CPU/GPU/RAM)"
        "Laptop        (battery, power, brightness, Wi-Fi/BT)"
        "Compact Nerd  (crisp Nerd Font icons & tight alignment)"
        "Pfetch        (ultra-compact 6 lines)"
        "Neofetch      (classic neofetch layout)"
        "Hardware      (CPU, GPU, Vulkan, disks, power)"
        "Server        (IP, loadavg, procs, users)"
        "Full          (45+ comprehensive modules)"
        "Logo-Only     (0 modules - media player mode)"
        "Back to Main Menu"
      )
      local -a p_cols=("$C_GREEN_B" "$C_GREEN_B" "$C_CYAN_B" "$C_CYAN_B" "$C_CYAN_B" "$C_GREEN_B" "$C_GREEN_B" "$C_GREEN_B" "$C_GREEN_B" "$C_YELLOW_B" "$C_MAGENTA_B" "$C_RED_B")
      local pi=0
      for ((pi=0; pi<12; pi++)); do
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${pi}"
        if [ "$pi" -eq "$sel" ]; then
          _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${p_cols[$pi]}${p_keys[$pi]})${C_RST}${C_SEL_BG}  ${C_WHITE}${C_BOLD}${p_lbls[$pi]}${C_RST}"
        else
          _f_gpad "  ${p_cols[$pi]}${p_keys[$pi]})${C_RST}  ${p_lbls[$pi]}"
        fi
      done
      _f_blank
    fi

    _f_blank
    _f_bot
    _frame_add ""
    if [ -n "$toast" ]; then
      _frame_add " ${C_GREEN_B}${toast}${C_RST}"
    elif [ "$tab" -eq 1 ]; then
      _frame_add " ${C_DIM}[Enter] Edit  [[/]] Move  [a] Add  [+] Custom  [!] Shell Cmd  [x] Rm  [q] Back${C_RST}"
    elif [ "$tab" -eq 2 ]; then
      _frame_add " ${C_DIM}[Space] Toggle  [Enter] Custom Text  [r] Auto  [c] Clear  [Tab] Presets  [q] Back${C_RST}"
    else
      _frame_add " ${C_DIM}[Enter] Apply Preset  [y] Display & Bars  [v] Preview  [z] Undo  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
          row:*)
            local crow="${_HIT_MATCH#row:}"
            if [ "$tab" -eq 1 ]; then
              if [ "$crow" -eq "$sel" ]; then _KEY="e"; else sel="$crow"; continue; fi
            elif [ "$tab" -eq 2 ]; then
              sel="$crow"; _KEY="SPACE"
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
      TAB) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      LEFT|h) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      RIGHT|l) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)     [ "$total" -gt 0 ] && sel=$(( (sel - 1 + total) % total )); continue ;;
      DOWN|j|J|WHEEL_DOWN) [ "$total" -gt 0 ] && sel=$(( (sel + 1) % total )); continue ;;
      PGUP) [ "$total" -gt 0 ] && { sel=$(( sel - win )); [ "$sel" -lt 0 ] && sel=0; }; continue ;;
      PGDN) [ "$total" -gt 0 ] && { sel=$(( sel + win )); [ "$sel" -ge "$total" ] && sel=$((total - 1)); }; continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  [ "$total" -gt 0 ] && sel=$((total - 1)); continue ;;
      v|V) tui_live_preview; dirty=1; printf '\033[2J\033[H'; continue ;;
      z|Z) undo_last >/dev/null 2>&1 || true; toast="Undid last change"; dirty=1; continue ;;
      y|Y) tui_display; dirty=1; printf '\033[2J\033[H'; continue ;;
      MOUSE_RIGHT|q|Q|ESC) _cursor_show; break ;;
    esac

    if [ "$tab" -eq 1 ]; then
      case "$_KEY" in
        "["|u|U|SHIFT_UP)
          if [ "$active_total" -gt 0 ] && [ "$sel" -gt 0 ]; then
            swap_module_idx "$sel" $((sel - 1))
            sel=$((sel - 1))
            dirty=1
          fi ;;
        "]"|d|D|SHIFT_DOWN)
          if [ "$active_total" -gt 0 ] && [ "$sel" -lt $((active_total - 1)) ]; then
            swap_module_idx "$sel" $((sel + 1))
            sel=$((sel + 1))
            dirty=1
          fi ;;
        e|E|ENTER)
          if [ "$active_total" -gt 0 ]; then
            _cursor_show
            local emod="${mods[$sel]}" etxt=""
            if [ "$emod" = "separator" ]; then
              read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Divider string for 'separator' (e.g. '═', '─', '=', 'auto', 'off'): ")" etxt </dev/tty
            elif [ "$emod" = "colors" ]; then
              read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Symbol for 'colors' (block, circle, diamond, triangle, star, auto, off): ")" etxt </dev/tty
            else
              read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Custom text for '${emod}' (or 'auto' to reset, 'off' to remove): ")" etxt </dev/tty
            fi
            if [ -n "$etxt" ]; then
              quick_module_cmd "$emod" "$etxt" >/dev/null 2>&1 || true
              toast="Updated ${emod} -> ${etxt}"
              dirty=1
            fi
            printf '\033[2J\033[H'
          fi ;;
        m|M)
          if [ "$active_total" -gt 0 ]; then
            _cursor_show
            local pmod="${mods[$sel]}" pkey="" pval=""
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} JSON property key for '${pmod}' (e.g. key, format, keyColor): ")" pkey </dev/tty
            if [ -n "$pkey" ]; then
              read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Value for '${pmod}.${pkey}': ")" pval </dev/tty
              if [ -n "$pval" ]; then
                set_module "$pmod" "$pkey" "$pval" >/dev/null 2>&1 || true
                toast="Set ${pmod}.${pkey} = ${pval}"
                dirty=1
              fi
            fi
            printf '\033[2J\033[H'
          fi ;;
        r|R)
          if [ "$active_total" -gt 0 ]; then
            local rmod="${mods[$sel]}"
            reset_module "$rmod" >/dev/null 2>&1 || true
            toast="Reset ${rmod} to auto"
            dirty=1
          fi ;;
        c|C)
          clear_all_modules >/dev/null 2>&1 || true
          toast="Cleared all modules (Logo-Only / YouTube Player mode!)"
          dirty=1 ;;
        0)
          apply_preset default >/dev/null 2>&1 || true
          toast="Restored default modules"
          dirty=1 ;;
        a|A)
          _cursor_show
          local new_m=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Module name to add (e.g. os, title, cpu, colors, battery): ")" new_m </dev/tty
          if [ -n "$new_m" ]; then
            add_module "$new_m" >/dev/null 2>&1 || true
            toast="Added: ${new_m}"
            dirty=1
          fi
          printf '\033[2J\033[H' ;;
        "+")
          _cursor_show
          local ck="" cf=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Custom module label (e.g. Quote, Role, Location): ")" ck </dev/tty
          if [ -n "$ck" ]; then
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Display text for '${ck}': ")" cf </dev/tty
            [ -n "$cf" ] && { add_custom_module "$ck" "$cf" >/dev/null 2>&1 || true; toast="Added custom module: ${ck}"; dirty=1; }
          fi
          printf '\033[2J\033[H' ;;
        "!")
          _cursor_show
          local dk="" dcmd=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Dynamic command label (e.g. Git, Docker, Weather): ")" dk </dev/tty
          if [ -n "$dk" ]; then
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Shell command for '${dk}': ")" dcmd </dev/tty
            [ -n "$dcmd" ] && { add_command_module "$dk" "$dcmd" >/dev/null 2>&1 || true; toast="Added dynamic command module: ${dk}"; dirty=1; }
          fi
          printf '\033[2J\033[H' ;;
        x|X|SPACE|BACKSPACE|DELETE)
          if [ "$active_total" -gt 0 ]; then
            local rem="${mods[$sel]}"
            remove_module "$rem" >/dev/null 2>&1 || true
            toast="Removed: ${rem}"
            dirty=1
          fi ;;
      esac
    elif [ "$tab" -eq 2 ]; then
      case "$_KEY" in
        ENTER|e|E)
          _cursor_show
          local em="${c_names[$sel]}" et=""
          if [ "$em" = "break" ]; then
            if [ "${c_state[$sel]}" -eq 1 ]; then
              quick_module_cmd "$em" off >/dev/null 2>&1 || true
              toast="Removed module: ${em}"
            else
              quick_module_cmd "$em" on >/dev/null 2>&1 || true
              toast="Added module: ${em}"
            fi
            dirty=1
          elif [ "$em" = "separator" ]; then
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Divider string for 'separator' (e.g. '═', '─', '=', 'auto', 'off'): ")" et </dev/tty
            [ -n "$et" ] && { quick_module_cmd "$em" "$et" >/dev/null 2>&1 || true; toast="Updated separator -> ${et}"; dirty=1; }
          elif [ "$em" = "colors" ]; then
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Symbol for 'colors' (block, circle, diamond, triangle, star, auto, off): ")" et </dev/tty
            [ -n "$et" ] && { quick_module_cmd "$em" "$et" >/dev/null 2>&1 || true; toast="Updated colors -> ${et}"; dirty=1; }
          else
            read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Custom text for '${em}' (or 'auto' to reset, 'off' to remove): ")" et </dev/tty
            [ -n "$et" ] && { quick_module_cmd "$em" "$et" >/dev/null 2>&1 || true; toast="Updated ${em} -> ${et}"; dirty=1; }
          fi
          printf '\033[2J\033[H' ;;
        t|T|SPACE)
          local tm="${c_names[$sel]}"
          if [ "${c_state[$sel]}" -eq 1 ]; then
            quick_module_cmd "$tm" off >/dev/null 2>&1 || true
            toast="Removed module: ${tm}"
          else
            quick_module_cmd "$tm" on >/dev/null 2>&1 || true
            toast="Enabled module: ${tm}"
          fi
          dirty=1 ;;
        r|R)
          local rm="${c_names[$sel]}"
          quick_module_cmd "$rm" auto >/dev/null 2>&1 || true
          toast="Reset ${rm} to auto-detect"
          dirty=1 ;;
        x|X|DELETE|BACKSPACE)
          local xm="${c_names[$sel]}"
          quick_module_cmd "$xm" off >/dev/null 2>&1 || true
          toast="Removed module: ${xm}"
          dirty=1 ;;
        c|C)
          clear_all_modules >/dev/null 2>&1 || true
          toast="Cleared all modules (Logo-Only mode)"
          dirty=1 ;;
        d|D|0)
          apply_preset default >/dev/null 2>&1 || true
          toast="Restored default modules"
          dirty=1 ;;
      esac
    else
      case "$_KEY" in
        ENTER)
          case "$sel" in
            0) act="1" ;; 1) act="2" ;; 2) act="3" ;; 3) act="4" ;; 4) act="5" ;;
            5) act="6" ;; 6) act="7" ;; 7) act="8" ;; 8) act="9" ;; 9) act="a" ;;
            10) act="b" ;; 11) act="0" ;;
          esac ;;
        1|2|3|4|5|6|7|8|9|a|A|b|B|0) act="$_KEY" ;;
      esac
      case "$act" in
        1) apply_preset default >/dev/null 2>&1 || true; toast="Applied preset: default"; dirty=1 ;;
        2) apply_preset minimal >/dev/null 2>&1 || true; toast="Applied preset: minimal"; dirty=1 ;;
        3) apply_preset dev >/dev/null 2>&1 || true; toast="Applied preset: dev"; dirty=1 ;;
        4) apply_preset laptop >/dev/null 2>&1 || true; toast="Applied preset: laptop"; dirty=1 ;;
        5) apply_preset compact-nerd >/dev/null 2>&1 || true; toast="Applied preset: compact-nerd"; dirty=1 ;;
        6) apply_preset pfetch >/dev/null 2>&1 || true; toast="Applied preset: pfetch"; dirty=1 ;;
        7) apply_preset neofetch >/dev/null 2>&1 || true; toast="Applied preset: neofetch"; dirty=1 ;;
        8) apply_preset hardware >/dev/null 2>&1 || true; toast="Applied preset: hardware"; dirty=1 ;;
        9) apply_preset server >/dev/null 2>&1 || true; toast="Applied preset: server"; dirty=1 ;;
        a|A) apply_preset full >/dev/null 2>&1 || true; toast="Applied preset: full"; dirty=1 ;;
        b|B) apply_preset logo-only >/dev/null 2>&1 || true; toast="Logo-Only / Media Player mode active"; dirty=1 ;;
        0) _cursor_show; break ;;
      esac
    fi
  done
}

