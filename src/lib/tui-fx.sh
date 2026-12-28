# ── TUI Tabbed Arcade, 3D & Interactive FX Studio (`G` in main TUI) ─
tui_fx_studio() {
  local tab="${1:-1}" sel=0 toast="" own_alt=0
  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi
  local -a fx_names=(hand 3d gravity vortex laser chomp fireworks pulse matrix rainbow glitch fire wave)
  local -a game_names=(doom snake breakout tetris invaders pong 2048 flappy life)

  while true; do
    _cursor_hide
    local cur_fx="off"
    [ -s "$ACTIVE_FX_FILE" ] && cur_fx=$(cat "$ACTIVE_FX_FILE" 2>/dev/null || echo "off")
    [ "${#cur_fx}" -gt 16 ] && cur_fx="${cur_fx:0:13}..."

    local t1="${C_DIM}   Interactive FX   ${C_RST}"
    local t2="${C_DIM}   Arcade Games     ${C_RST}"
    local t3="${C_DIM}   Sandbox & Init   ${C_RST}"
    [ "$tab" -eq 1 ] && t1="${C_SEL_BG}${C_CYAN_B}${C_BOLD} ▸ Interactive FX   ${C_RST}"
    [ "$tab" -eq 2 ] && t2="${C_SEL_BG}${C_YELLOW_B}${C_BOLD} ▸ Arcade Games     ${C_RST}"
    [ "$tab" -eq 3 ] && t3="${C_SEL_BG}${C_GREEN_B}${C_BOLD} ▸ Sandbox & Init   ${C_RST}"

    _frame_begin
    _f_top
    _f_blank
    _f_center "${C_MAGENTA_B}${C_BOLD}Interactive FX & Arcade Studio${C_RST}"
    if [ "$cur_fx" != "off" ] && [ "$cur_fx" != "none" ]; then
      _f_center "${C_DIM}FX on 'ff': ${C_GREEN_B}ON (${cur_fx})${C_DIM}   ·   [t] Toggle   [Tab] Switch Tab${C_RST}"
    else
      _f_center "${C_DIM}FX on 'ff': ${C_YELLOW_B}OFF${C_DIM}   ·   [t] Toggle   [Tab] Switch Tab${C_RST}"
    fi
    _f_blank
    _f_sep
    local tab_row="$_FRAME_ROW"
    _hit_add "$tab_row" 4  24 "tab:1"
    _hit_add "$tab_row" 25 45 "tab:2"
    _hit_add "$tab_row" 46 68 "tab:3"
    _f_row "  ${t1} ${t2} ${t3}"
    _f_sep
    _f_blank

    if [ "$tab" -eq 1 ]; then
      [ "$sel" -ge 14 ] && sel=0
      _f_2col_box "$sel" 0 "1" "Hand Grabber FX"   7  "8" "Pulse Telemetry"   "$C_GREEN_B" "$C_CYAN_B"
      _f_2col_box "$sel" 1 "2" "3D Extruded Spin"  8  "9" "Matrix Rain"       "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 2 "3" "Gravity Physics"   9  "A" "Rainbow Prism"     "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 3 "4" "Black Hole Vortex" 10 "B" "Cyber CRT Glitch"  "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 4 "5" "Logo Laser Beam"   11 "C" "Plasma Fire"       "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 5 "6" "Pac-Man Chomper"   12 "D" "Sine Wave Flag"    "$C_CYAN_B"  "$C_CYAN_B"
      _f_2col_box "$sel" 6 "7" "Logo Fireworks"    13 "R" "Random FX"         "$C_YELLOW_B" "$C_CYAN_B"
    elif [ "$tab" -eq 2 ]; then
      [ "$sel" -ge 10 ] && sel=0
      _f_2col_box "$sel" 0 "1" "DOOM 3D Engine"    5 "6" "Neon Arcade Pong"   "$C_YELLOW_B" "$C_YELLOW_B"
      _f_2col_box "$sel" 1 "2" "Arcade Snake"      6 "7" "2048 Tile Puzzle"   "$C_YELLOW_B" "$C_YELLOW_B"
      _f_2col_box "$sel" 2 "3" "Logo BrickBreaker" 7 "8" "Flappy Arcade"      "$C_YELLOW_B" "$C_YELLOW_B"
      _f_2col_box "$sel" 3 "4" "Bevel Tetris"      8 "9" "Conway's Life"      "$C_YELLOW_B" "$C_YELLOW_B"
      _f_2col_box "$sel" 4 "5" "Space Invaders"    9 "0" "Back to Main Menu"  "$C_RED_B"    "$C_YELLOW_B"
    else
      [ "$sel" -ge 6 ] && sel=0
      local -a s_keys=("1" "2" "3" "4" "5" "0")
      local -a s_lbls=(
        "Launch Live Output Sandbox (ff interact)"
        "Launch Random Interactive Effect"
        "Launch Random Logo Arcade Game"
        "Toggle Startup FX on 'ff' (now: ${cur_fx})"
        "Pick Startup FX Name / Clear Off"
        "Back to Main Menu"
      )
      local -a s_cols=("$C_CYAN_B" "$C_YELLOW_B" "$C_YELLOW_B" "$C_GREEN_B" "$C_GREEN_B" "$C_RED_B")
      local si=0
      for ((si=0; si<6; si++)); do
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "item:${si}"
        if [ "$si" -eq "$sel" ]; then
          _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${s_cols[$si]}${s_keys[$si]})${C_RST}${C_SEL_BG}  ${C_WHITE}${C_BOLD}${s_lbls[$si]}${C_RST}"
        else
          _f_gpad "  ${s_cols[$si]}${s_keys[$si]})${C_RST}  ${s_lbls[$si]}"
        fi
      done
    fi

    _f_blank
    _f_bot
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    elif [ "$tab" -eq 1 ]; then
      _frame_add "  ${C_DIM}[Enter] Launch   [t] Toggle ff   [s] Set on ff   [x] Off   [q] Back${C_RST}"
    elif [ "$tab" -eq 2 ]; then
      _frame_add "  ${C_DIM}[Enter] Play   [t] Toggle ff   [s] Set on ff   [x] Off   [r] Rand   [q] Back${C_RST}"
    else
      _frame_add "  ${C_DIM}[Enter/Click] Select   [t] Toggle ff FX   [Tab] FX   [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    local max_c=14 col_h=7
    [ "$tab" -eq 2 ] && { max_c=10; col_h=5; }
    [ "$tab" -eq 3 ] && { max_c=6; col_h=6; }

    case "$_KEY" in
      RESIZE) continue ;;
      TAB) tab=$(( (tab % 3) + 1 )); sel=0; continue ;;
      SHIFT_TAB) tab=$(( ((tab + 1) % 3) + 1 )); sel=0; continue ;;
      UP|k|K|WHEEL_UP)
        if [ "$tab" -eq 3 ]; then
          sel=$(( (sel - 1 + max_c) % max_c ))
        elif [ "$sel" -lt "$col_h" ]; then
          sel=$(( (sel - 1 + col_h) % col_h ))
        else
          sel=$(( col_h + (sel - col_h - 1 + col_h) % col_h ))
        fi
        continue ;;
      DOWN|j|J|WHEEL_DOWN)
        if [ "$tab" -eq 3 ]; then
          sel=$(( (sel + 1) % max_c ))
        elif [ "$sel" -lt "$col_h" ]; then
          sel=$(( (sel + 1) % col_h ))
        else
          sel=$(( col_h + (sel - col_h + 1) % col_h ))
        fi
        continue ;;
      LEFT|h)
        if [ "$tab" -eq 3 ]; then
          tab=2; sel=0
        elif [ "$sel" -ge "$col_h" ]; then
          sel=$(( sel - col_h ))
        else
          tab=$(( ((tab + 1) % 3) + 1 )); sel=0
        fi
        continue ;;
      RIGHT|l)
        if [ "$tab" -eq 3 ]; then
          tab=1; sel=0
        elif [ "$sel" -lt "$col_h" ]; then
          sel=$(( sel + col_h ))
        else
          tab=$(( (tab % 3) + 1 )); sel=0
        fi
        continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            tab:*) tab="${_HIT_MATCH#tab:}"; sel=0; continue ;;
            item:*) sel="${_HIT_MATCH#item:}"; act="LAUNCH" ;;
          esac
        else
          continue
        fi ;;
      t|T)
        if [ "$tab" -eq 1 ] && [ "$sel" -lt 13 ] && [ ! -s "$ACTIVE_FX_FILE" ] && [ ! -s "$LAST_FX_FILE" ]; then
          toast=$(run_ff_fx toggle "${fx_names[$sel]}" 2>/dev/null | head -n 1 || echo "Toggled FX")
        elif [ "$tab" -eq 2 ] && [ "$sel" -lt 9 ] && [ ! -s "$ACTIVE_FX_FILE" ] && [ ! -s "$LAST_FX_FILE" ]; then
          toast=$(run_ff_fx toggle "${game_names[$sel]}" 2>/dev/null | head -n 1 || echo "Toggled Game")
        else
          toast=$(run_ff_fx toggle 2>/dev/null | head -n 1 || echo "Toggled FX")
        fi
        continue ;;
      s|S)
        if [ "$tab" -eq 1 ] && [ "$sel" -lt 13 ]; then
          run_ff_fx set "${fx_names[$sel]}" >/dev/null 2>&1 || true
          toast="Startup FX set to '${fx_names[$sel]}' (use [t] to toggle)"
        elif [ "$tab" -eq 2 ] && [ "$sel" -lt 9 ]; then
          run_ff_fx set "${game_names[$sel]}" >/dev/null 2>&1 || true
          toast="Startup game set to '${game_names[$sel]}' (use [t] to toggle)"
        else
          toast="Highlight an FX or game in Tab 1/2, then press [s]"
        fi
        continue ;;
      x|X)
        run_ff_fx off >/dev/null 2>&1 || true
        toast="Startup FX disabled (standard instant 'ff' restored)"
        continue ;;
      r|R)
        if [ "$tab" -eq 2 ]; then
          run_ff_game random; _alt_enter
        else
          run_ff_fx random; _alt_enter
        fi
        continue ;;
      ENTER) act="LAUNCH" ;;
      MOUSE_RIGHT|q|Q|ESC) break ;;
      *) act="$_KEY" ;;
    esac

    if [ "$tab" -eq 1 ]; then
      local idx=-1
      case "$act" in
        LAUNCH) idx="$sel" ;;
        1) idx=0 ;; 2) idx=1 ;; 3) idx=2 ;; 4) idx=3 ;; 5) idx=4 ;; 6) idx=5 ;; 7) idx=6 ;;
        8) idx=7 ;; 9) idx=8 ;; a|A) idx=9 ;; b|B) idx=10 ;; c|C) idx=11 ;; d|D) idx=12 ;;
        0) break ;;
      esac
      if [ "$idx" -eq 13 ]; then
        run_ff_fx random; _alt_enter
      elif [ "$idx" -ge 0 ] && [ "$idx" -lt 13 ]; then
        _ff_run_interactive_engine "fx" "${fx_names[$idx]}"
        _alt_enter
      fi
    elif [ "$tab" -eq 2 ]; then
      local idx=-1
      case "$act" in
        LAUNCH) idx="$sel" ;;
        1) idx=0 ;; 2) idx=1 ;; 3) idx=2 ;; 4) idx=3 ;; 5) idx=4 ;;
        6) idx=5 ;; 7) idx=6 ;; 8) idx=7 ;; 9) idx=8 ;; 0) break ;;
      esac
      [ "$idx" -eq 9 ] && break
      if [ "$idx" -ge 0 ] && [ "$idx" -lt 9 ]; then
        _ff_run_interactive_engine "game" "${game_names[$idx]}"
        _alt_enter
      fi
    else
      local idx=-1
      case "$act" in
        LAUNCH) idx="$sel" ;;
        1) idx=0 ;; 2) idx=1 ;; 3) idx=2 ;; 4) idx=3 ;; 5) idx=4 ;; 0) break ;;
      esac
      case "$idx" in
        0) _ff_run_interactive_engine "interact" "sandbox"; _alt_enter ;;
        1) run_ff_fx random; _alt_enter ;;
        2) run_ff_game random; _alt_enter ;;
        3) toast=$(run_ff_fx toggle 2>/dev/null | head -n 1 || echo "Toggled Startup FX") ;;
        4)
          _cursor_show
          local chosen_fx=""
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Startup FX or Game (hand/3d/pulse/matrix/rainbow/doom/snake/tetris/off): ")" chosen_fx </dev/tty
          [ -n "$chosen_fx" ] && { run_ff_fx set "$chosen_fx" >/dev/null 2>&1 || true; toast="Startup FX updated to '$chosen_fx'"; }
          printf '\033[2J\033[H' ;;
        5) break ;;
      esac
    fi
  done
  [ "$own_alt" -eq 1 ] && _alt_leave
  _cursor_show
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

_tui_command_palette() {
  local -a entries=(
    $'1\tModules & Presets | modules edit add remove toggle custom cmd\tModules & Presets\tmodules edit custom cmd presets'
    $'s\tModule Catalog | catalog browse all fastfetch modules\tModule Catalog\tcatalog browse all modules'
    $'p\tPreset Switcher | presets minimal dev laptop compact-nerd pfetch neofetch server full\tPreset Switcher\tdev laptop minimal server full'
    $'2\tLogo, ASCII & Remote Fetch | logo image gif video ascii blocks braille github url chafa kitty\tLogo, ASCII & Fetch\tgallery ascii gh:user video'
    $'l\tLogo Gallery | gallery browse built-in custom logos\tLogo Gallery\tgallery browse logos'
    $'3\tColors, Themes & Gradients | colors theme gradient rgb palette 18 nord catppuccin dracula\tColors & Gradients\t18 themes rgb gradients wcag'
    $'P_AUDIT\tWCAG Contrast Audit | audit contrast accessibility readability colors fix\tWCAG Contrast Audit\tcontrast ratio audit auto-fix'
    $'P_SYNC_THEME\tAuto-Sync Theme Palette | sync-theme wallpaper thumbnail contrast colors\tAuto-Sync Theme Palette\twallpaper thumbnail palette'
    $'4\tDisplay, Recipes & Header | display style recipe minimal-mac cyberpunk nordic retro-crt bars frame responsive\tDisplay & Recipes\t7 style recipes bars frames'
    $'P_RECIPES\tCurated Style Recipes | style recipe minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass\tCurated Style Recipes\tone-click cohesive looks'
    $'5\tYouTube Media | youtube yt search video audio download stream\tYouTube Media\tyoutube search video audio'
    $'6\tFX & Arcade Studio | fx studio hand 3d laser chomp gravity pulse game doom snake\tFX & Arcade Studio\t3d fx shaders arcade games'
    $'P_ARCADE\tPlay Logo Arcade Games | game doom snake tetris breakout invaders pong 2048 flappy life\tPlay Logo Arcade Games\tdoom snake tetris pong 2048'
    $'P_PULSE\tPulse System Monitor FX | fx pulse sysmon monitor cpu ram load sparkline\tPulse System Monitor\tpulse telemetry sparkline'
    $'P_3D\t3D Extruded Spinning Logo | fx 3d spin holo shader depth zoom\t3D Extruded Spinning Logo\t3d extruded logo spin'
    $'i\tUnified Interactive Canvas | interact sandbox edit output\tUnified Interactive Canvas\tinteract sandbox'
    $'7\tSpec Card, Clock & Tools | card flex clock copy clipboard watch\tSpec Card & Clock\tinstant card big clock copy'
    $'P_CARD\tInstant Spec Card | card flex cpu ram disk battery top procs palette\tInstant Spec Card\trounded hardware card'
    $'P_CLOCK\tBig-Font Digital Clock | clock time date 12h 24h\tBig-Font Digital Clock\tcentered digital clock'
    $'P_COPY\tCopy Snapshot to Clipboard | copy clip clipboard txt md osc52\tCopy to Clipboard\twl-copy xclip pbcopy osc52'
    $'8\tWorkspace, Profiles & Export | workspace profile clone rename diff ffpack svg dotfiles\tWorkspace & Export\tprofiles ffpack svg autostart'
    $'P_PROFILES\tProfile Manager | profile save load clone rename diff export\tProfile Manager\tsave load clone rename diff'
    $'P_SNAP\tRender SVG Terminal Card | snapshot snap svg card screenshot markdown share\tRender SVG Terminal Card\tsvg screenshot ansi markdown'
    $'P_FFPACK\tExport Portable .ffpack Bundle | export ffpack bundle archive share\tExport .ffpack Bundle\tportable bundle archive'
    $'P_DOTFILES\tExport Clean Dotfiles Folder | dotfiles export stow git repo\tExport Clean Dotfiles\tclean git stow export'
    $'P_AUTOSTART\tShell Autostart Manager | autostart bashrc zshrc fish startup login\tShell Autostart Manager\tbashrc zshrc fish startup'
    $'P_WATCH\tWatch Mode Sidebar | watch monitor loop refresh interval\tWatch Mode Sidebar\tzero-flicker watch loop'
    $'9\tSystem, Linter & History | system lint profiler bench cache backups undo redo history doctor\tSystem & History\tlint profiler time-machine'
    $'P_HISTORY\tUndo Time-Machine | history timeline undo snapshots restore diff\tUndo Time-Machine\tbrowse diff restore history'
    $'P_LINT\tConfig Linter & Health Score | lint check validate score fix broken\tConfig Linter (0-100)\tcheck syntax paths caps fix'
    $'P_PROF\tModule Latency Profiler | bench benchmark modules speed slow ms profile\tModule Latency Profiler\tper-module ms benchmark'
    $'P_CACHE\tCache & Storage Manager | cache disk usage prune clean temp backups\tCache & Storage Manager\tdisk usage safe prune'
    $'P_CAPS\tTerminal Capability Matrix | caps kitty sixel iterm truecolor ssh fallback\tTerminal Capabilities\tkitty sixel truecolor ssh'
    $'b\tBackups & Cache | backup restore reset config cache\tBackups & Cache\tbackup restore cache prune'
    $'0\tFetch 3D & Neofetch | fetch neofetch gallery import\tFetch 3D & Neofetch\tfetch 3d neofetch import'
    $'M\tCreate & Automate | anim animation record card rules log alias selftest\tCreate & Automate\tanimations cards rules journal'
    $'c\tCycle TUI Accent Theme | accent tui-theme cyan lavender emerald amber rose mono\tCycle TUI Accent Theme\tcyan lavender emerald amber'
    $'v\tLive Fastfetch Preview | preview run fastfetch recipe theme svg\tLive Fastfetch Preview\tpreview live cycling'
    $'x\tShuffle Random Combo | random shuffle logo theme\tShuffle Random Combo\trandom logo theme'
    $'z\tUndo Last Change | undo history revert\tUndo Last Change\t20-step undo history'
    $'P_REDO\tRedo Undone Change | redo restore forward\tRedo Undone Change\tredo forward step'
    $'e\tEdit Raw Config File | edit jsonc editor validate\tEdit Raw Config File\tedit with validation'
    $'t\tToggle Startup FX on ff | toggle startup fx\tToggle Startup FX on ff\ttoggle startup fx'
    $'u\tCheck for Updates | update self-update testing\tCheck for Updates\tself-update script'
    $'a\tHelp & CLI Reference | help usage docs commands\tHelp & CLI Reference\tcli usage reference'
  )
  _cursor_show
  printf '\033[2J\033[H'
  echo ""
  echo -e "  ${C_ACC_B}${C_BOLD}Command Palette${C_RST}  ${C_DIM}(fuzzy jump - type partial words, empty to cancel)${C_RST}"
  echo -e "  ${C_DIM}──────────────────────────────────────────────────────────────────${C_RST}"
  echo ""
  local q=""
  read -r -p "$(echo -e "  ${C_ACC_B}▸${C_RST} Jump to: ")" q </dev/tty || return 1
  q="${q#"${q%%[![:space:]]*}"}"; q="${q%"${q##*[![:space:]]}"}"
  [ -z "$q" ] && return 1

  local -a ranked=()
  local row=""
  while IFS= read -r row; do
    [ -n "$row" ] && ranked+=("$row")
  done < <(printf '%s\n' "${entries[@]}" | _fuzzy_rank "$q" 9 2 2>/dev/null || true)

  if [ "${#ranked[@]}" -eq 0 ]; then
    echo -e "\n  ${C_YELLOW}No matching action for '$q'.${C_RST}"
    sleep 1 2>/dev/null || true
    return 1
  fi
  if [ "${#ranked[@]}" -eq 1 ]; then
    printf '%s' "${ranked[0]%%$'\t'*}"
    return 0
  fi

  local -a top_acts=()
  local idx=0 act="" title="" tags=""
  echo ""
  for row in "${ranked[@]}"; do
    IFS=$'\t' read -r act _ title tags <<< "$row"
    idx=$((idx + 1))
    top_acts+=("$act")
    printf "    ${C_GREEN_B}%d)${C_RST} ${C_WHITE}%-28s${C_RST} ${C_DIM}%s${C_RST}\n" "$idx" "$title" "$tags"
  done
  echo ""
  local pick=""
  read -r -p "$(echo -e "  ${C_ACC_B}▸${C_RST} Pick 1-${#top_acts[@]} (Enter=#1, q=cancel): ")" pick </dev/tty || return 1
  [ "$pick" = "q" ] || [ "$pick" = "Q" ] && return 1
  [ -z "$pick" ] && pick="1"
  if [[ "$pick" =~ ^[1-9]$ ]] && [ "$pick" -le "${#top_acts[@]}" ]; then
    printf '%s' "${top_acts[$((pick - 1))]}"
    return 0
  fi
  return 1
}

