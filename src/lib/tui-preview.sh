# ── TUI Interactive Live Preview Sandbox ────────────────────
tui_live_preview() {
  local -a preview_themes=()
  local _tn=""
  while IFS=$'\t' read -r _tn _; do
    [ -n "$_tn" ] && preview_themes+=("$_tn")
  done < <(_theme_registry)
  [ "${#preview_themes[@]}" -eq 0 ] && preview_themes=(nord catppuccin dracula gruvbox tokyonight rosepine)
  local -a pv_recipes=(minimal-mac cyberpunk nordic retro-crt clean-dev ultra-minimal tokyo-glass)
  local -a pv_frames=(rounded sharp double minimal none)
  local -a pv_bars=(blocks line pill dots off)
  local pt_idx=0 pr_idx=0 pf_idx=0 pb_idx=0 status_msg=""
  while true; do
    _cursor_hide
    printf '\033[2J\033[H'
    in_kitty && printf '\033_Ga=d,d=A\033\\' || true
    _frame_begin
    _f_top
    if [ -n "$status_msg" ]; then
      _f_center "${C_ACC_B}${C_BOLD}Live Fastfetch Preview${C_RST}   ${C_GREEN_B}${status_msg}${C_RST}"
    else
      _f_center "${C_ACC_B}${C_BOLD}Live Fastfetch Preview${C_RST}"
    fi
    _f_bot
    _frame_flush
    echo ""
    local pv_is_anim=0
    if command -v fastfetch &>/dev/null; then
      auto_logo_mode
      local pv_t="" pv_src="" pv_rsrc="" pv_eff="" pv_play="" pv_mode="auto" pv_dims="" pv_ax="" pv_v1="" pv_v2=""
      IFS=$'\t' read -r pv_t pv_src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE" 2>/dev/null || printf 'auto\t')
      [ -n "$pv_src" ] && pv_rsrc=$(_resolve_logo_file "$pv_src" 1 2>/dev/null || true)
      [ -n "$pv_rsrc" ] && pv_src="$pv_rsrc"
      pv_eff="${FF_RUNTIME_LOGO_TYPE:-$pv_t}"
      local -a pv_extra=()
      if is_image_type "$pv_eff" && [ -n "$pv_src" ] && [ -f "$pv_src" ]; then
        if is_video_ext "$pv_src" || _is_animated_media "$pv_src"; then
          pv_is_anim=1
        fi
        if is_video_ext "$pv_src" && [ "$(_video_duration_sec "$pv_src")" -gt 12 ]; then
          pv_mode="static"
        fi
        pv_play=$(_prepare_media_for_fastfetch "$pv_src" "$pv_eff" "$pv_mode" 2>/dev/null || echo "$pv_src")
        pv_dims=$(logo_fit_dims "$pv_eff" "$pv_src" 2>/dev/null || true)
        if [ -n "$pv_dims" ]; then
          read -r pv_ax pv_v1 pv_v2 <<< "$pv_dims"
          apply_fit_dims "$pv_ax" "$pv_v1" "$pv_v2"
        fi
        if [ -n "${FF_RUNTIME_LOGO_TYPE:-}" ] || [ "$pv_play" != "$pv_src" ] || [ "$pv_eff" = "kitty-icat" ]; then
          pv_extra+=(--logo-type "$pv_eff" --logo "$pv_play")
          [ "$pv_ax" = "both" ] && [ -n "$pv_v1" ] && [ -n "$pv_v2" ] && pv_extra+=(--logo-width "$pv_v1" --logo-height "$pv_v2")
        fi
      elif [ -n "${FF_RUNTIME_LOGO_TYPE:-}" ]; then
        pv_extra+=(--logo-type "$FF_RUNTIME_LOGO_TYPE")
      fi
      fastfetch --config "$CONFIG_FILE" "${pv_extra[@]}" --pipe false 2>&1 || true
    else
      warn "fastfetch is not installed"
    fi
    echo ""
    if [ "$pv_is_anim" -eq 1 ]; then
      echo -e "  ${C_GREEN_B}[a] Audio  [p] Animate${C_RST}  ${C_DIM}[e] Recipe  [c] Theme  [f] Frame  [d] Bars  [y] Copy  [s] SVG  [z] Undo  [q] Back${C_RST}"
    else
      echo -e "  ${C_DIM}[e] Recipe  [c] Theme  [f] Frame  [d] Bars  [x] Shuffle  [l] Logo  [y] Copy  [s] SVG  [z] Undo  [q] Back${C_RST}"
    fi

    _read_key
    status_msg=""
    case "$_KEY" in
      RESIZE|r|R) continue ;;
      a|A)
        _cursor_show; printf '\033[2J\033[H'
        local prev_int=""
        prev_int=$(trap -p INT 2>/dev/null || true)
        trap ':' INT
        auto_logo_mode
        auto_fit_and_run --audio || true
        if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        echo ""; _tui_pause ;;
      p|P)
        _cursor_show; printf '\033[2J\033[H'
        local prev_int=""
        prev_int=$(trap -p INT 2>/dev/null || true)
        trap ':' INT
        auto_logo_mode
        auto_fit_and_run || true
        if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        echo ""; _tui_pause ;;
      e|E)
        local rcp="${pv_recipes[$pr_idx]}"
        apply_style_recipe "$rcp" >/dev/null 2>&1 || true
        pr_idx=$(( (pr_idx + 1) % ${#pv_recipes[@]} ))
        status_msg="(recipe: ${rcp})" ;;
      f|F)
        local frm="${pv_frames[$pf_idx]}"
        manage_display frame "$frm" >/dev/null 2>&1 || true
        pf_idx=$(( (pf_idx + 1) % ${#pv_frames[@]} ))
        status_msg="(frame: ${frm})" ;;
      d|D)
        local br="${pv_bars[$pb_idx]}"
        manage_display bars "$br" >/dev/null 2>&1 || true
        pb_idx=$(( (pb_idx + 1) % ${#pv_bars[@]} ))
        status_msg="(bars: ${br})" ;;
      y|Y)
        copy_snapshot txt >/dev/null 2>&1 && status_msg="(copied to clipboard)" || status_msg="(clipboard unavailable)" ;;
      s|S)
        local svg_out="fastfetch-card-$(date +%Y%m%d-%H%M%S).svg"
        export_snapshot svg "$svg_out" >/dev/null 2>&1 && status_msg="(saved ${svg_out})" || status_msg="(svg failed)" ;;
      x|X)
        shuffle_setup >/dev/null 2>&1 || true
        status_msg="(shuffled!)" ;;
      l|L)
        local picked=""
        picked=$(set_random_logo 2>&1 | head -n 1 || true)
        status_msg="(${picked#Picked: })" ;;
      c|C)
        local th="${preview_themes[$pt_idx]}"
        apply_color_theme "$th" >/dev/null 2>&1 || true
        pt_idx=$(( (pt_idx + 1) % ${#preview_themes[@]} ))
        status_msg="(theme: ${th})" ;;
      z|Z)
        undo_last >/dev/null 2>&1 || true
        status_msg="(undid)" ;;
      b|B)
        _cursor_show; printf '\033[2J\033[H'
        bench_fastfetch 5 || true; echo ""; _tui_pause ;;
      MOUSE_RIGHT|q|Q|ESC|ENTER)
        in_kitty && printf '\033_Ga=d,d=A\033\\' || true
        _cursor_show; break ;;
    esac
  done
}

