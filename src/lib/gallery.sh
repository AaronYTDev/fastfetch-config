# ── Built-in logos (Cached & Single-Pass) ────────────────────
list_builtin_logos() {
  local ff_ver=""
  IFS= read -r ff_ver < <(fastfetch --version 2>/dev/null || true)
  if [ -n "$ff_ver" ] && [ -f "$LOGOS_CACHE" ]; then
    local header=""
    IFS= read -r header < "$LOGOS_CACHE" 2>/dev/null || header=""
    if [ "$header" = "# $ff_ver" ]; then
      tail -n +2 "$LOGOS_CACHE"
      return 0
    fi
  fi
  local parsed=""
  parsed=$(fastfetch --list-logos 2>/dev/null | sed -n 's/^[[:space:]]*[0-9]*)[[:space:]]*"\([^"]*\)".*/\1/p')
  if [ -n "$parsed" ]; then
    mkdir -p "$CONFIG_DIR"
    { printf '# %s\n' "$ff_ver"; printf '%s\n' "$parsed"; } > "$LOGOS_CACHE" 2>/dev/null || true
    printf '%s\n' "$parsed"
  fi
}

list_custom_logos() {
  mkdir -p "$LOGOS_DIR"
  shopt -s nullglob
  local f=""
  for f in "$LOGOS_DIR"/*; do
    [ -f "$f" ] && basename "$f"
  done
  shopt -u nullglob
}

set_random_logo() {
  local -a logos=()
  local name="" pick=0
  while IFS= read -r name; do
    [ -n "$name" ] && logos+=("$name")
  done < <(list_builtin_logos)
  [ "${#logos[@]}" -eq 0 ] && { echo "fastfetch wouldn't give me a logo list. Is it installed?"; return 1; }
  pick=$(( RANDOM % ${#logos[@]} ))
  name="${logos[$pick]}"
  echo "Picked: $name"
  set_logo "$name"
}

# ── Logos Gallery (Zero-Fork, Cached, Built-in + Custom, Flip Previews) ─
gallery() {
  local mode="builtin"
  local logos=() builtin_orig=() custom_orig=() orig=()
  local page=1 per_page=15 total=0 filter="${1:-}"
  local name="" start=0 end=0 choice="" idx=0 cursor=0
  local dirty=1 cur_active="" toast="" own_alt=0

  while IFS= read -r name; do
    [ -n "$name" ] && builtin_orig+=("$name")
  done < <(list_builtin_logos)
  while IFS= read -r name; do
    [ -n "$name" ] && custom_orig+=("$name")
  done < <(list_custom_logos)

  [ ${#builtin_orig[@]} -eq 0 ] && [ ${#custom_orig[@]} -eq 0 ] && { echo "No logos found."; return 0; }
  orig=("${builtin_orig[@]}")
  logos=("${orig[@]}")

  if [ -n "$filter" ]; then
    logos=()
    shopt -s nocasematch
    for name in "${orig[@]}"; do
      [[ "$name" == *"$filter"* ]] && logos+=("$name")
    done
    shopt -u nocasematch
    if [ ${#logos[@]} -eq 0 ] && [ ${#orig[@]} -gt 0 ]; then
      while IFS= read -r name; do
        [ -n "$name" ] && logos+=("$name")
      done < <(printf '%s\n' "${orig[@]}" | _fuzzy_rank "$filter" 60 1 2>/dev/null || true)
    fi
    [ ${#logos[@]} -eq 0 ] && { logos=("${orig[@]}"); filter=""; }
  fi
  total=${#logos[@]}

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  while true; do
    _cursor_hide
    local total_pages=$(( (total + per_page - 1) / per_page ))
    [ "$total_pages" -lt 1 ] && total_pages=1
    [ "$page" -gt "$total_pages" ] && page="$total_pages"
    [ "$page" -lt 1 ] && page=1

    start=$(( (page - 1) * per_page ))
    end=$(( start + per_page - 1 ))
    [ "$end" -ge "$(( total - 1 ))" ] && end=$(( total - 1 ))
    local rows=$(( total > 0 ? end - start + 1 : 0 ))
    [ "$cursor" -ge "$rows" ] && cursor=$(( rows > 0 ? rows - 1 : 0 ))
    [ "$cursor" -lt 0 ] && cursor=0

    if [ "$dirty" -eq 1 ]; then
      cur_active=$(get_logo 2>/dev/null || true)
      cur_active="${cur_active##*/}"
      dirty=0
    fi
    local mode_lbl="Built-in (${total}, cached)"
    [ "$mode" = "custom" ] && mode_lbl="Custom dir (${total} files)"

    _frame_begin
    _f_top
    _f_blank
    _f_gpad " ${C_CYAN_B}${C_BOLD}Fastfetch Logo Gallery${C_RST}                        ${C_DIM}Page ${page}/${total_pages}${C_RST}"
    _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "act:toggle_src"
    _f_gpad " ${C_DIM}${mode_lbl}   ${C_CYAN_B}[Tab/Click]${C_DIM} switch source${C_RST}"
    [ -n "$filter" ] && _f_gpad " ${C_YELLOW_B}Filter:${C_RST} ${filter}"
    _f_blank
    _f_sep

    if [ "$total" -eq 0 ]; then
      _f_gpad " ${C_DIM}No logos in this source (press Tab to switch)${C_RST}"
      rows=1
    else
      local r=0
      for ((i=start; i<=end; i++)); do
        local num=""
        printf -v num "%3d" $((i + 1))
        local lname="${logos[$i]}"
        local kind_tag=""
        if [ "$mode" = "custom" ]; then
          local k=""
          k=$(_logo_kind_tag "$LOGOS_DIR/$lname")
          case "$k" in
            vid) kind_tag="${C_MAGENTA_B}[vid]${C_RST} " ;;
            gif) kind_tag="${C_YELLOW_B}[gif]${C_RST} " ;;
            img) kind_tag="${C_CYAN_B}[img]${C_RST} " ;;
            *)   kind_tag="${C_DIM}[txt]${C_RST} " ;;
          esac
        fi
        local mark=""
        [ "$lname" = "$cur_active" ] && mark=" ${C_YELLOW_B}*${C_RST}"
        local max_l=50
        [ "$mode" = "custom" ] && max_l=44
        [ "${#lname}" -gt "$max_l" ] && lname="${lname:0:$((max_l - 3))}..."
        _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "row:${r}"
        if [ "$r" -eq "$cursor" ]; then
          _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_GREEN_B}${num}${C_RST}${C_SEL_BG}) ${kind_tag}${C_SEL_BG}${C_WHITE}${C_BOLD}${lname}${C_RST}${C_SEL_BG}${mark}${C_RST}"
        else
          _f_gpad " ${C_GREEN_B}${num}${C_RST}) ${kind_tag}${C_WHITE}${lname}${C_RST}${mark}"
        fi
        r=$((r + 1))
      done
    fi

    local pad_rows=$(( per_page - rows ))
    for ((j=0; j<pad_rows; j++)); do
      _f_blank
    done

    _f_bot
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    elif [ "$mode" = "custom" ]; then
      _frame_add "  ${C_DIM}[Enter] preview  [↑↓/←→] move  [a]pply  [d]el  [Tab] built-in  [/]search  [q]uit${C_RST}"
    else
      _frame_add "  ${C_DIM}[Enter] preview  [↑↓/←→] page  [a]pply  [Tab] custom  [/]search  [x]rand  [q]uit${C_RST}"
    fi
    _frame_flush

    toast=""
    local num_buf=""
    choice=""
    while true; do
      _read_key
      case "$_KEY" in
        RESIZE) choice="REDRAW"; break ;;
        MOUSE_CLICK)
          if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
            case "$_HIT_MATCH" in
              row:*)
                cursor="${_HIT_MATCH#row:}"
                choice=$(( start + cursor + 1 ))
                break ;;
              act:toggle_src)
                choice="toggle_src"; break ;;
            esac
          fi ;;
        MOUSE_RIGHT) choice="q"; break ;;
        UP|k|K|WHEEL_UP)
          if [ "$cursor" -gt 0 ]; then
            cursor=$((cursor - 1))
          elif [ "$page" -gt 1 ]; then
            page=$((page - 1))
            cursor=$((per_page - 1))
          fi
          choice="REDRAW"; break ;;
        DOWN|j|J|WHEEL_DOWN)
          if [ "$cursor" -lt $((rows - 1)) ]; then
            cursor=$((cursor + 1))
          elif [ "$page" -lt "$total_pages" ]; then
            page=$((page + 1))
            cursor=0
          fi
          choice="REDRAW"; break ;;
        RIGHT|PGDN|n|N) choice="n"; break ;;
        LEFT|PGUP|p|P|b|B) choice="p"; break ;;
        HOME|g) page=1; cursor=0; choice="REDRAW"; break ;;
        END|G) page="$total_pages"; cursor=0; choice="REDRAW"; break ;;
        TAB|SHIFT_TAB|t|T) choice="toggle_src"; break ;;
        q|Q|ESC) choice="q"; break ;;
        r|R) choice="r"; break ;;
        a|A) choice="apply_sel"; break ;;
        d|D|DELETE) choice="delete_sel"; break ;;
        x|X) choice="random"; break ;;
        '/')
          _cursor_show
          echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} Search logos: ")"
          read -r filter </dev/tty 2>/dev/null || filter=""
          choice="/$filter"
          break ;;
        ENTER)
          if [ -n "$num_buf" ]; then
            choice="$num_buf"
          else
            choice=$(( start + cursor + 1 ))
          fi
          break ;;
        BACKSPACE)
          if [ -n "$num_buf" ]; then
            num_buf="${num_buf%?}"
            printf '\b \b'
          fi ;;
        [0-9])
          [ -z "$num_buf" ] && printf '%b ' "${C_CYAN_B}▸${C_RST}"
          num_buf+="$_KEY"
          echo -n "$_KEY" ;;
        *) ;;
      esac
    done

    case "$choice" in
      REDRAW) continue ;;
      q) break ;;
      n)
        if [ "$page" -lt "$total_pages" ]; then
          page=$((page + 1))
          cursor=0
        fi ;;
      p)
        if [ "$page" -gt 1 ]; then
          page=$((page - 1))
          cursor=0
        fi ;;
      toggle_src)
        if [ "$mode" = "builtin" ]; then
          mode="custom"
          orig=("${custom_orig[@]}")
        else
          mode="builtin"
          orig=("${builtin_orig[@]}")
        fi
        filter=""
        logos=("${orig[@]}")
        total=${#logos[@]}; page=1; cursor=0 ;;
      r)
        filter=""; logos=("${orig[@]}"); total=${#logos[@]}; page=1; cursor=0 ;;
      apply_sel)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
          cur_active="${logos[$idx]}"
          toast="Applied '${logos[$idx]}'!"
        fi ;;
      delete_sel)
        idx=$(( start + cursor ))
        if [ "$mode" = "custom" ] && [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          local del_target="${logos[$idx]}"
          remove_custom_logo "$del_target" >/dev/null 2>&1 || rm -f "$LOGOS_DIR/$del_target" 2>/dev/null || true
          mapfile -t custom_orig < <(list_custom_logos)
          orig=("${custom_orig[@]}")
          logos=("${orig[@]}")
          total=${#logos[@]}
          [ "$cursor" -ge "$rows" ] && [ "$cursor" -gt 0 ] && cursor=$((cursor - 1))
          toast="Deleted custom logo: ${del_target}"
        elif [ "$mode" != "custom" ]; then
          toast="Built-in fastfetch logos cannot be deleted (switch to [Tab] custom)"
        fi ;;
      random)
        if [ "$total" -gt 0 ]; then
          idx=$(( total > 0 ? RANDOM % total : 0 ))
          page=$(( (idx / per_page) + 1 ))
          cursor=$(( idx % per_page ))
        fi ;;
      /*)
        filter="${choice:1}"
        logos=()
        shopt -s nocasematch
        for name in "${orig[@]}"; do
          [[ "$name" == *"$filter"* ]] && logos+=("$name")
        done
        shopt -u nocasematch
        if [ ${#logos[@]} -eq 0 ] && [ -n "$filter" ] && [ ${#orig[@]} -gt 0 ]; then
          while IFS= read -r name; do
            [ -n "$name" ] && logos+=("$name")
          done < <(printf '%s\n' "${orig[@]}" | _fuzzy_rank "$filter" 60 1 2>/dev/null || true)
          [ ${#logos[@]} -gt 0 ] && toast="Fuzzy matched '${filter}' (${#logos[@]} results)"
        fi
        total=${#logos[@]}; page=1; cursor=0
        if [ "$total" -eq 0 ]; then
          logos=("${orig[@]}"); total=${#logos[@]}; filter=""
          toast="No matches for '${choice:1}'"
        fi
        printf '\033[2J\033[H' ;;
      *)
        idx=$(( choice - 1 ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          # Interactive preview loop: full color, flip prev/next, jump random, play video/audio, or cycle color themes live
          local -a preview_themes=()
          while IFS=$'\t' read -r _tn _; do
            [ -n "$_tn" ] && preview_themes+=("$_tn")
          done < <(_theme_registry)
          [ "${#preview_themes[@]}" -eq 0 ] && preview_themes=(nord catppuccin dracula gruvbox tokyonight rosepine)
          local pt_idx=0
          while true; do
            _cursor_show
            printf '\033[2J\033[H'
            in_kitty && printf '\033_Ga=d,d=A\033\\' || true
            echo -e "\n  ${C_CYAN}╭${_TUI_BAR_S}╮${C_RST}"
            echo -e "  ${C_CYAN}│${C_RST} ${C_BOLD}Preview ($((idx + 1))/${total}):${C_RST} ${C_CYAN_B}${logos[$idx]}${C_RST}"
            echo -e "  ${C_CYAN}╰${_TUI_BAR_S}╯${C_RST}\n"
            local gp_file="$LOGOS_DIR/${logos[$idx]}"
            local gp_is_video=0
            if [ "$mode" = "custom" ]; then
              is_video_ext "$gp_file" && gp_is_video=1
              if is_media_ext "$gp_file"; then
                local gp_type="chafa" gp_play="" gp_dims="" gp_ax="" gp_v1="" gp_v2="" gp_mode="auto"
                in_kitty && gp_type=$(_best_kitty_type "$gp_file")
                # Keep gallery flipping snappy on long videos by showing an instant poster preview
                if is_video_ext "$gp_file" && [ "$(_video_duration_sec "$gp_file")" -gt 12 ]; then
                  gp_mode="static"
                fi
                gp_play=$(_prepare_media_for_fastfetch "$gp_file" "$gp_type" "$gp_mode" 2>/dev/null || echo "$gp_file")
                gp_dims=$(logo_fit_dims "$gp_type" "$gp_file" 2>/dev/null || true)
                local -a gp_args=(--logo-type "$gp_type" --logo "$gp_play")
                if [ -n "$gp_dims" ]; then
                  read -r gp_ax gp_v1 gp_v2 <<< "$gp_dims"
                  if [ "$gp_ax" = "both" ] && [ -n "$gp_v1" ] && [ -n "$gp_v2" ]; then
                    gp_args+=(--logo-width "$gp_v1" --logo-height "$gp_v2")
                  elif [ "$gp_ax" = "height" ] && [ -n "$gp_v1" ]; then
                    gp_args+=(--logo-height "$gp_v1")
                  elif [ -n "$gp_v1" ]; then
                    gp_args+=(--logo-width "$gp_v1")
                  fi
                fi
                fastfetch --config "$CONFIG_FILE" "${gp_args[@]}" --pipe false 2>&1 || true
              else
                fastfetch --config "$CONFIG_FILE" --logo-type file --logo "$gp_file" --pipe false 2>&1 || true
              fi
            else
              fastfetch --config "$CONFIG_FILE" --logo-type builtin --logo "${logos[$idx]}" --pipe false 2>&1 || true
            fi
            echo -e "\n  ${C_DIM}${_TUI_BAR_S}${C_RST}"
            if [ "$gp_is_video" -eq 1 ]; then
              echo -e "  ${C_DIM}[y/Enter] Apply  [v] Play Video  [a] Play + Audio  [←/→] Prev/Next  [d] Delete  [q/Esc] Back${C_RST}"
            elif [ "$mode" = "custom" ]; then
              echo -e "  ${C_DIM}[y/Enter] Apply  [←/→] Prev/Next  [d] Delete  [x] Random  [c] Cycle Theme  [q/Esc] Back${C_RST}"
            else
              echo -e "  ${C_DIM}[y/Enter] Apply  [←/→] Prev/Next  [x] Random  [c] Cycle Theme  [q/Esc] Back${C_RST}"
            fi
            echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} ")"
            _read_key
            case "$_KEY" in
              RESIZE) continue ;;
              y|Y|ENTER)
                set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
                cur_active="${logos[$idx]}"
                toast="Applied '${logos[$idx]}'!"
                break ;;
              v|V)
                if [ "$gp_is_video" -eq 1 ]; then
                  play_gif_fetch "$gp_file" 0 "${FF_FPS:-60}"
                fi ;;
              a|A)
                if [ "$gp_is_video" -eq 1 ]; then
                  play_gif_fetch "$gp_file" 1 "${FF_FPS:-60}"
                fi ;;
              d|D|DELETE)
                if [ "$mode" = "custom" ]; then
                  local del_target="${logos[$idx]}"
                  remove_custom_logo "$del_target" >/dev/null 2>&1 || rm -f "$gp_file" 2>/dev/null || true
                  mapfile -t custom_orig < <(list_custom_logos)
                  orig=("${custom_orig[@]}")
                  logos=("${orig[@]}")
                  total=${#logos[@]}
                  toast="Deleted custom logo: ${del_target}"
                  break
                fi ;;
              RIGHT|n|N)
                idx=$(( (idx + 1) % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              LEFT|p|P)
                idx=$(( (idx - 1 + total) % total ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              x|X)
                idx=$(( total > 0 ? RANDOM % total : 0 ))
                page=$(( (idx / per_page) + 1 ))
                cursor=$(( idx % per_page )) ;;
              c|C)
                apply_color_theme "${preview_themes[$pt_idx]}" >/dev/null 2>&1 || true
                pt_idx=$(( (pt_idx + 1) % ${#preview_themes[@]} )) ;;
              q|Q|ESC|*)
                break ;;
            esac
          done
          printf '\033[2J\033[H'
        else
          toast="Invalid number (1-$total)"
        fi ;;
    esac
  done
  [ "$own_alt" -eq 1 ] && _alt_leave
  _cursor_show
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

