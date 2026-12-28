# Main dispatch
# Only commands whose writes go through jq_apply, or that check FF_DRY_RUN
# themselves. Anything else is refused rather than run for real.
_dry_run_supported() {
  case "${1:-}" in
    logo)
      case "${2:-}" in
        remove|rm|delete|del|install|ascii|art|blocks|braille|fetch|dl|download|url) return 1 ;;
        */*) return 1 ;; # would copy the file or download it
      esac ;;
    color)
      [ "${2:-}" != "audit" ] ;;
    backup|--backup)
      case "${2:-}" in remove|rm) return 1 ;; esac ;;
    chafa|kitty|image)
      case "${3:-}" in */*) return 1 ;; esac ;;
    osname-logo|os|osname|display|preset|style|recipe|recipes|\
    set|get|undo|redo|reset|restore|--restore|--restore=*|--backup=*|\
    module|modules|var|variable|logo-only|status|diff|uninstall) ;;
    *) _canonical_module "${1:-}" >/dev/null ;;
  esac
}

main() {
  if [ "${1:-}" = "--dry-run" ]; then
    FF_DRY_RUN=1
    shift
    if ! _dry_run_supported "$@"; then
      err "--dry-run can't preview 'ff $*', so nothing was run"
      return 1
    fi
  fi
  case "${1:-}" in
    version|--version|-V) echo "fastfetch-config $VERSION"; return 0 ;;
    print-default-config|--print-default-config) gen_default_config; return 0 ;;
    help|--help|-h)       show_help "${2:-}"; return $? ;;
    completions|completion) print_completions "${2:-}" "${3:-}"; return 0 ;;
    uninstall)            shift; uninstall_ff "$@"; return $? ;;
    selftest|self-test|smoke)
      shift; selftest_run "$@"; return $? ;;
    config-path|configpath) echo "$CONFIG_FILE"; return 0 ;;
    caps|capabilities|term-caps) print_term_caps; return 0 ;;
    doctor|check)      doctor "${2:-}"; return 0 ;;
  esac
  need_jq
  [ -d "$LOGOS_DIR" ] && [ -d "$BACKUP_DIR" ] && [ -d "$PROFILES_DIR" ] || mkdir -p "$LOGOS_DIR" "$BACKUP_DIR" "$PROFILES_DIR"
  [ -f "$CONFIG_FILE" ] || {
    gen_default_config > "$CONFIG_FILE"
    echo "Created default config at $CONFIG_FILE"
  }

  case "${1:-}" in
    logo)
      case "${2:-}" in
        preset) set_logo_preset "${3:-}" ;;
        fit) set_logo_fit ;;
        preview|show|info) preview_logo ;;
        width)    logo_width "${3:-}" ;;
        height)   logo_height "${3:-}" ;;
        size)     set_logo_size "${3:-}" "${4:-}" ;;
        padding|pad) set_logo_padding "${3:-}" "${4:-}" "${5:-}" ;;
        position|pos) set_logo_position "${3:-}" ;;
        install) install_custom_logos ;;
        remove|rm|delete|del) remove_custom_logo "${3:-}" ;;
        random|rand) set_random_logo ;;
        ascii|art|blocks|braille) shift 2; convert_logo_ascii "$@" ;;
        fetch|dl|download|url) shift 2; fetch_remote_logo "$@" ;;
        "")  echo "Current logo: $(get_logo)" ;;
        *)   set_logo "$2" "${3:-}" ;;
      esac ;;
    os|osname)
      case "${2:-}" in
        random|rand) set_osname_random ;;
        "")  echo "Current OS name: $(get_osname)" ;;
        *)   shift; set_osname "$*" ;;
      esac ;;
    youtube|yt)
      shift; set_youtube_logo "$@" ;;
    fetch)
      shift; manage_fetch_cmd "$@" ;;
    neofetch)
      shift; run_neofetch_compat "$@" ;;
    osname-logo)
      [ -z "${2:-}" ] && { echo "Usage: ff osname-logo <name> [logoname]"; exit 1; }
      [ -z "${3:-}" ] && { set_osname "$2"; set_logo "$2"; } || { set_osname "$2"; set_logo "$3"; } ;;
    list-logos|list|ls)
      fastfetch --print-logos 2>&1 | head -100 || true; echo
      if ls -A "$LOGOS_DIR" &>/dev/null; then
        echo "Custom logos in $LOGOS_DIR:"
        local _cf=""
        while IFS= read -r _cf; do
          [ -n "$_cf" ] && printf '  [%s] %s\n' "$(_logo_kind_tag "$LOGOS_DIR/$_cf")" "$_cf"
        done < <(list_custom_logos)
      fi ;;
    color)
      case "${2:-}" in
        off|hide|disable|remove|rm|none)
          remove_module colors ;;
        on|show|enable|add)
          add_module colors ;;
        toggle)
          toggle_module colors ;;
        list)
          cols=$(get_colors)
          echo "Current logo color overrides:"
          if [ -z "$cols" ]; then
            echo "  (none set)"
          else
            while IFS= read -r line; do
              echo -e "  $(_hex_swatch "${line#*: }") $line"
            done <<< "$cols"
          fi ;;
        names|list-names) list_color_names ;;
        theme)
          apply_color_theme "${3:-list}" ;;
        gradient|grad)
          apply_color_gradient "${3:-list}" "${4:-}" ;;
        audit)
          shift 2; audit_colors "$@" ;;
        search) [ -z "${3:-}" ] && { echo "Usage: ff color search <term>"; exit 1; }
                search_colors "$3" ;;
        reset) reset_colors ;;
        *)
          [ -z "${2:-}" ] || [ -z "${3:-}" ] && { echo "Usage: ff color <slot(1-9)> <color>"; echo "       ff color off|on|toggle  (hide/show color blocks)"; echo "       ff color theme <name|list|random>"; echo "       ff color gradient <preset|c1> [c2]"; echo "       ff color audit [--fix] [--light|--dark]"; echo "       ff color list | reset"; exit 1; }
          set_color "$2" "$3" ;;
      esac ;;
    display)
      case "${2:-}" in
        tui|menu) tui_display 1 ;;
        ""|show|status|separator|sep|color|keycolor|bars|bar|keywidth|kw|icons|icon|frame|compact|responsive|auto-layout|reset)
          manage_display "${2:-}" "${3:-}" "${4:-}" ;;
        *)
          shift; quick_module_cmd display "$@" ;;
      esac ;;
    chafa)
      case "${2:-}" in
        on|enable)        set_chafa on "${3:-}" ;;
        raw|chafaRaw)     set_chafa raw "${3:-}" ;;
        fit|refit)        set_logo_fit ;;
        size)             set_logo_size "${3:-}" "${4:-}" ;;
        off|disable|auto) set_chafa off ;;
        "")
          echo "Image: $(get_image)"
          echo "Usage: ff chafa [on|off|raw|fit|size] [file]" ;;
        *)
          if _resolve_logo_file "$2" 1 >/dev/null 2>&1; then
            set_chafa on "$2"
          else
            echo "Unknown option: $2"; echo "Usage: ff chafa [on|off|raw|fit|size] [file]"
          fi ;;
      esac ;;
    kitty)
      case "${2:-}" in
        on|enable)           set_kitty on "${3:-}" ;;
        icat|kitty-icat)     set_kitty icat "${3:-}" ;;
        direct|kitty-direct) set_kitty direct "${3:-}" ;;
        protocol)            set_kitty protocol "${3:-}" ;;
        size)                set_logo_size "${3:-}" "${4:-}" ;;
        off|disable|auto)    set_kitty off ;;
        "")
          echo "Kitty: $(get_kitty)"
          echo "Usage: ff kitty [on|icat|direct|protocol|off|size] [file]" ;;
        *)
          if _resolve_logo_file "$2" 1 >/dev/null 2>&1; then
            set_kitty on "$2"
          else
            echo "Unknown option: $2"
            echo "Usage: ff kitty [on|icat|direct|protocol|off|size] [file]"
          fi ;;
      esac ;;
    gif|video)
      case "${2:-}" in
        play|preview|--audio|--once|--no-loop|--volume|--volume=*|--vol|--vol=*|--fps|--fps=*|--speed|--speed=*|--start|--start=*|--duration|--duration=*|"")
          shift
          local _gv_file="" _gv_audio=0 _gv_fps="" _gv_loop=1 _gv_vol="${FF_AUDIO_VOL:-100}" _gv_spd="${FF_VIDEO_SPEED:-1}" _gv_start="${FF_VIDEO_START:-0}" _gv_dur="${FF_VIDEO_DURATION:-0}" _ga=""
          while [ $# -gt 0 ]; do
            _ga="$1"; shift
            case "$_ga" in
              play|preview) ;;
              --audio|-a) _gv_audio=1 ;;
              --once|--no-loop|-1) _gv_loop=0 ;;
              --volume|--vol) [ $# -gt 0 ] && { _gv_vol="$1"; shift; } ;;
              --volume=*|--vol=*) _gv_vol="${_ga#*=}" ;;
              --fps) [ $# -gt 0 ] && { _gv_fps="$1"; shift; } ;;
              --fps=*) _gv_fps="${_ga#--fps=}" ;;
              --speed) [ $# -gt 0 ] && { _gv_spd="$1"; shift; } ;;
              --speed=*) _gv_spd="${_ga#--speed=}" ;;
              --start) [ $# -gt 0 ] && { _gv_start=$(_parse_time_sec "$1"); shift; } ;;
              --start=*) _gv_start=$(_parse_time_sec "${_ga#--start=}") ;;
              --duration) [ $# -gt 0 ] && { _gv_dur=$(_parse_time_sec "$1"); shift; } ;;
              --duration=*) _gv_dur=$(_parse_time_sec "${_ga#--duration=}") ;;
              *) [ -z "$_gv_file" ] && _gv_file="$_ga" ;;
            esac
          done
          FF_VIDEO_LOOP="$_gv_loop" FF_AUDIO_VOL="$_gv_vol" FF_VIDEO_SPEED="$_gv_spd" FF_VIDEO_START="$_gv_start" FF_VIDEO_DURATION="$_gv_dur" play_gif_fetch "$_gv_file" "$_gv_audio" "$_gv_fps" ;;
        *) set_gif "$2" ;;
      esac ;;
    image)
      case "${2:-}" in
        on|enable)        set_chafa on "${3:-}" ;;
        raw)              set_chafa raw "${3:-}" ;;
        off|disable|auto) set_chafa off ;;
        status|"")        echo "Image rendering: $(get_image)" ;;
        *)
          if _resolve_logo_file "$2" 1 >/dev/null 2>&1; then
            set_logo "$2"
          else
            echo "Unknown option: $2"; echo "Usage: ff image [on|raw|off|<file>]"
          fi ;;
      esac ;;
    status)
      _print_config_summary
      echo "Custom logos dir: $LOGOS_DIR"
      cols=$(get_colors)
      if [ -n "$cols" ]; then
        echo "Logo colors:"
        while IFS= read -r line; do
          echo -e "  $(_hex_swatch "${line#*: }") $line"
        done <<< "$cols"
      fi
      echo "Modules: $(list_modules | tr '\n' ' ')" ;;
    stats) show_stats ;;
    info)
      case "${2:-}" in
        off|hide|disable|remove|rm|none|clear) clear_all_modules ;;
        on|show|enable|default|reset|restore)  apply_preset default ;;
        *) show_stats ;;
      esac ;;
    logo-only|logoonly|player|clear-info|noinfo|no-info)
      clear_all_modules ;;
    clean)
      days="${2:-30}"
      is_numeric "$days" || { echo "Error: days must be a positive integer"; exit 1; }
      clean_backups "$days" ;;
    diff)
      diff_config "${2:-}" ;;
    search)
      [ -z "${2:-}" ] && { echo "Usage: ff search <term>"; exit 1; }
      search_config "$2" ;;
    undo) undo_last "${2:-}" ;;
    redo) redo_last ;;
    history|timeline) tui_history_browser "${2:-}" ;;
    style|recipe|recipes) apply_style_recipe "${2:-list}" ;;
    card|flex) show_spec_card ;;
    clock) shift; run_clock_mode "$@" ;;
    copy|clip|clipboard) copy_snapshot "${2:-txt}" ;;
    tui-theme|accent) set_tui_accent "${2:-status}" ;;
    get)  get_config_path "${2:-.}" ;;
    set)
      [ -z "${2:-}" ] || [ $# -lt 3 ] && { echo "Usage: ff set <dot.path> <value>"; exit 1; }
      local _set_p="$2"; shift 2
      set_config_path "$_set_p" "$*" ;;
    snapshot|snap) export_snapshot "${2:-svg}" "${3:-}" ;;
    lint) lint_config "${2:-}" ;;
    cache) manage_cache "${2:-status}" ;;
    autostart) manage_autostart "${2:-status}" ;;
    watch|--watch) run_watch_mode "${2:-2}" ;;
    dotfiles) manage_dotfiles "${2:-export}" "${3:-}" ;;
    workspace|profiles) tui_workspace_hub 1 ;;
    edit) edit_config ;;
    preview) fastfetch --config "$CONFIG_FILE" ;;
    module|var|variable|modules)
      case "${2:-}" in
        list|"") echo "Current modules:"; list_modules ;;
        clear|none|empty|off)
          clear_all_modules ;;
        add)
          [ -z "${3:-}" ] && { echo "Usage: ff module add <name>"; exit 1; }
          shift 2; add_module "$*" ;;
        custom)
          [ -z "${3:-}" ] || [ $# -lt 4 ] && { echo "Usage: ff module custom <label> <text>"; exit 1; }
          local _mc_lbl="$3"; shift 3
          add_custom_module "$_mc_lbl" "$*" ;;
        cmd|command)
          [ -z "${3:-}" ] || [ $# -lt 4 ] && { echo "Usage: ff module cmd <label> \"<shell-command>\""; exit 1; }
          local _md_lbl="$3"; shift 3
          add_command_module "$_md_lbl" "$*" ;;
        remove|rm|hide)
          [ -z "${3:-}" ] && { echo "Usage: ff module remove <name|all>"; exit 1; }
          shift 2; remove_module "$*" ;;
        move|mv|reorder)
          [ -z "${3:-}" ] || [ -z "${4:-}" ] && { echo "Usage: ff module move <name> <position>"; exit 1; }
          is_numeric "$4" || { echo "Error: position must be a positive integer"; exit 1; }
          move_module "$3" "$4" ;;
        set)   [ -z "${3:-}" ] || [ -z "${4:-}" ] || [ -z "${5:-}" ] && { echo "Usage: ff module set <name> <key> <value>"; exit 1; }
               set_module "$3" "$4" "$5" ;;
        eset)  [ -z "${3:-}" ] || [ -z "${4:-}" ] && { echo "Usage: ff module eset <keyname> <formatname>"; exit 1; }
               local nlow; nlow=$(printf '%s' "$3" | tr '[:upper:]' '[:lower:]')
               [ "$(module_exists "$nlow")" -eq 0 ] && { echo "Module '$3' not found"; exit 1; }
               set_module "$nlow" "key" "$3"
               set_module "$nlow" "format" "$4"
               echo "Easy-set complete: $3 -> $4" ;;
        reset)
          if [ "${3:-}" = "all" ]; then
            apply_preset default
          elif [ -n "${3:-}" ]; then
            shift 2; reset_module "$*"
          else echo "Usage: ff module reset <all|module-name>"; fi ;;
        show|get) [ -z "${3:-}" ] && { echo "Usage: ff module show <name>"; exit 1; }
                  shift 2; show_module "$*" ;;
        toggle)  [ -z "${3:-}" ] && { echo "Usage: ff module toggle <name>"; exit 1; }
                 shift 2; toggle_module "$*" ;;
        *) echo "Unknown subcommand: ${2:-}"; echo "Usage: ff module [list|add|custom|cmd|remove|clear|toggle|move|set|eset|show|reset]"; exit 1 ;;
      esac ;;
    reset)
      if [ -n "${2:-}" ]; then
        if [ "$2" = "all" ]; then
          apply_preset default
        else
          shift; reset_module "$*"
        fi
      else reset_config; fi ;;
    backup|--backup)
      case "${2:-}" in
        list) list_backups ;;
        "")  backup_config ;;
        remove|rm) remove_backup "${3:-}" ;;
        *) backup_config "$2" ;;
      esac ;;
    --backup=*)
      backup_config "${1#--backup=}" ;;
    restore|--restore)
      [ -z "${2:-}" ] && { echo "Usage: ff restore <name>"; echo "       ff restore list"; exit 1; }
      case "${2:-}" in list) list_backups ;; *) restore_config "$2" ;; esac ;;
    --restore=*)
      case "${1#--restore=}" in list) list_backups ;; *) restore_config "${1#--restore=}" ;; esac ;;
    export|export-config) export_config "${2:-}" ;;
    import|import-config)
      [ -z "${2:-}" ] && { echo "Usage: ff import <file>"; exit 1; }
      import_config "$2" ;;
    diag|diagnostics) show_diag ;;
    update)
      case "${2:-}" in
        check|--check|-c) self_update check "${3:-}" ;;
        --force|-f|force) self_update force "${3:-}" ;;
        testing|test)
          case "${3:-}" in
            --force|-f|force) self_update force testing ;;
            check|--check|-c) self_update check testing ;;
            *)                self_update "${3:-}" testing ;;
          esac ;;
        --help|-h|help) echo "Usage: ff update [check] [testing] [--force]"; echo "  update              Download and install latest stable"; echo "  update --force      Force reinstall latest stable"; echo "  update testing      Download and install latest testing build"; echo "  update check        Check for updates without installing"; echo "On a testing build, 'ff update' switches back to the stable build." ;;
        "") self_update ;;
        *) echo "Unknown option: ${2:-}"; echo "Usage: ff update [check] [testing] [--force]" ;;
      esac ;;
    tui|interactive|menu) tui_menu ;;
    studio) tui_fx_studio 1 ;;
    arcade) tui_fx_studio 2 ;;
    toggle-fx|fx-toggle)
      run_ff_fx toggle "${2:-}" ;;
    fx|effect|effects)
      shift; run_ff_fx "$@" ;;
    grab|hand|snatch)
      run_ff_fx hand ;;
    3d|spin|holo)
      run_ff_fx 3d ;;
    chomp|eat|pacman)
      run_ff_fx chomp ;;
    laser|beam)
      run_ff_fx laser ;;
    gravity|physics|shatter)
      run_ff_fx gravity ;;
    vortex|blackhole|singularity)
      run_ff_fx vortex ;;
    fireworks|celebrate|sparks)
      run_ff_fx fireworks ;;
    pulse|sysmon|monitor)
      run_ff_fx pulse ;;
    matrix)
      run_ff_fx matrix ;;
    glitch|cyberpunk)
      run_ff_fx glitch ;;
    wave|ripple)
      run_ff_fx wave ;;
    rainbow|prism)
      run_ff_fx rainbow ;;
    fire|flame)
      run_ff_fx fire ;;
    game|games|play)
      shift; run_ff_game "$@" ;;
    doom|raycaster|3dmaze)
      run_ff_game doom ;;
    snake)
      run_ff_game snake ;;
    breakout|brick|bricks)
      run_ff_game breakout ;;
    pong|pingpong)
      run_ff_game pong ;;
    tetris)
      run_ff_game tetris ;;
    invaders|spaceinvaders)
      run_ff_game invaders ;;
    2048|tiles)
      run_ff_game 2048 ;;
    flappy)
      run_ff_game flappy ;;
    life|conway)
      run_ff_game life ;;
    sync-theme|--sync-theme)
      sync_theme "${2:-auto}" ;;
    --sync-theme=*)
      sync_theme "${1#--sync-theme=}" ;;
    interact|sandbox)
      shift
      run_ff_interact "$@" ;;
    _interact-dump)
      local _ic1="" _ikc="" _itc="" _ipt="" _ipl="" _ipr=""
      IFS=$'\x1f' read -r _ic1 _ikc _itc _ipt _ipl _ipr < <(jq_read -r '[(.logo.color."1" // ""), (.display.color.keys // ""), (.display.color.title // ""), ((.logo.padding.top // 0) | tostring), ((.logo.padding.left // 2) | tostring), ((.logo.padding.right // 4) | tostring)] | map(tostring) | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf '\x1f\x1f\x1f0\x1f2\x1f4')
      printf 'COLORS\t%s\t%s\t%s\t%s\t%s\t%s\n' "$_ic1" "$_ikc" "$_itc" "$_ipt" "$_ipl" "$_ipr"
      _capture_ff_logo_ansi
      printf '__FF_MODS__\n'
      jq_read -r '.modules[]? | if type == "string" then . elif (.type == "custom" and .key == "OS") then "os" elif .type == "custom" then ("custom:" + (.key // "")) else (.type // "custom") end' "$CONFIG_FILE" 2>/dev/null || true ;;
    _interact-custom-set)
      local _cidx="${2:--1}" _ckey="${3:-Note}" _cval="${4:-}"
      if is_numeric "$_cidx" && [ "$_cidx" -ge 0 ]; then
        jq_apply --argjson i "$_cidx" --arg k "$_ckey" --arg v "$_cval" \
          'if (.modules[$i] | type) == "object" and .modules[$i].type == "custom" then .modules[$i].format = $v | (if ($k != "" and (.modules[$i].key // "") == "") then .modules[$i].key = $k else . end) else .modules[$i] = {type: "custom", key: $k, format: $v} end'
      else
        jq_apply --arg k "$_ckey" --arg v "$_cval" '.modules += [{type: "custom", key: $k, format: $v}]'
      fi ;;
    _interact-del-idx)
      local _didx="${2:-}"
      if is_numeric "$_didx"; then
        jq_apply --argjson i "$_didx" 'if $i >= 0 and $i < (.modules | length) then .modules = (.modules[:$i] + .modules[$i+1:]) else . end'
      fi ;;
    _interact-swap-idx)
      local _si="${2:-}" _sj="${3:-}"
      if is_numeric "$_si" && is_numeric "$_sj"; then
        swap_module_idx "$_si" "$_sj"
      fi ;;
    _interact-add)
      [ -n "${2:-}" ] && add_module "$2" >/dev/null 2>&1 || true ;;
    anim|animation|animations)
      shift; anim_cmd "$@" ;;
    record|card-record|rec)
      shift; record_card "$@" ;;
    rules|context|contexts)
      shift; rules_cmd "$@" ;;
    log|journal|changelog)
      shift; journal_cmd "$@" ;;
    alias|aliases|shortcut|shortcuts)
      shift; alias_cmd "$@" ;;
    create|automate)
      if [ ! -t 1 ] || [ ! -t 0 ]; then
        err "ff create needs an interactive terminal"
        return 1
      fi
      tui_create_hub 1 ;;
    gallery|browse|logos) gallery "${2:-}" ;;
    preset) apply_preset "${2:-}" ;;
    profile) manage_profile "${2:-}" "${3:-}" "${4:-}" ;;
    random|shuffle) shuffle_setup ;;
    bench|benchmark) bench_fastfetch "${2:-5}" ;;
    *)
      if [ -n "${1:-}" ] && [[ "$1" != -* ]]; then
        local _qmod=""
        if _qmod=$(_canonical_module "$1"); then
          shift
          quick_module_cmd "$_qmod" "$@"
          return $?
        elif [ -n "${2:-}" ] && _qmod=$(_canonical_module "$1 $2"); then
          shift 2
          quick_module_cmd "$_qmod" "$@"
          return $?
        fi
      fi
      # Personal shortcut? (`ff alias set night 'color theme nord'` then `ff night`)
      if [ -n "${1:-}" ] && [ "${FF_ALIAS_DEPTH:-0}" -lt 5 ]; then
        local _alias_line=""
        if _alias_line=$(_alias_lookup "$1"); then
          shift
          local -a _aw=()
          read -r -a _aw <<< "$_alias_line"
          FF_ALIAS_DEPTH=$(( ${FF_ALIAS_DEPTH:-0} + 1 )) main "${_aw[@]}" "$@"
          return $?
        fi
      fi
      # fastfetch only takes options, so any other word is a typo.
      if [ -n "${1:-}" ] && [[ "$1" != -* ]]; then
        local _guess=""
        _guess=$(_suggest_command "$1")
        err "Unknown command '$1'.${_guess:+ Did you mean '$_guess'?}"
        echo "Run 'ff help' to see what's available." >&2
        return 1
      fi
      # Context rules switch profile/theme/logo when the place or time changes.
      _rules_autorun
      # An active animation replaces the logo on a plain `ff` run.
      if [ $# -eq 0 ] && [ -t 1 ] && [ -s "$ACTIVE_ANIM_FILE" ]; then
        local _aname=""
        _aname=$(_anim_active_name)
        if [ -n "$_aname" ] && _anim_resolve "$_aname" >/dev/null 2>&1; then
          anim_play "$_aname"
          return $?
        fi
      fi
      auto_logo_mode
      check_update_quiet
      [ "$FF_IS_IMAGE" -eq 1 ] && [ -t 1 ] && set -- "$@" --pipe false
      auto_fit_and_run "$@" ;;
  esac
}
{
  main "$@"
  exit $?
}

