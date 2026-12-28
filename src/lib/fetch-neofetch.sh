# ── Real Binary Lookup (skips ~/.local/bin wrapper) ─────────
_find_real_bin() {
  local target="$1" self_dir="$HOME/.local/bin" p=""
  local script_dir=""
  script_dir=$(cd "$(dirname "$0")" 2>/dev/null && pwd || echo "$self_dir")
  IFS=: read -r -a _pdirs <<< "$PATH"
  for p in "${_pdirs[@]}"; do
    [ -z "$p" ] && continue
    [ "$p" = "$self_dir" ] && continue
    [ "$p" = "$script_dir" ] && continue
    if [ -x "$p/$target" ]; then
      printf '%s' "$p/$target"
      return 0
    fi
  done
  return 1
}

# ── One-shot Fastfetch Preset Styles ─────────────────────────
run_fetch_style() {
  local style="${1:-}"
  case "$style" in
    default|minimal|pfetch|neofetch|dev|developer|laptop|mobile|compact-nerd|nerd|hardware|server|full|none|empty|logo|logo-only|logoonly|player|youtube|clean) shift ;;
    *)
      auto_logo_mode
      check_update_quiet
      [ "$FF_IS_IMAGE" -eq 1 ] && [ -t 1 ] && set -- "$@" --pipe false
      auto_fit_and_run "$@"
      return $? ;;
  esac

  local mods="" tmp_cfg=""
  mods=$(preset_modules "$style") || return 1
  tmp_cfg=$(mktemp "${TMPDIR:-/tmp}/ff-style-${style}.XXXXXX.jsonc") || return 1

  if [ "$style" = "pfetch" ]; then
    jq_read --argjson m "$mods" '.modules = $m | .display.separator = "  "' "$CONFIG_FILE" > "$tmp_cfg" 2>/dev/null \
      || { rm -f "$tmp_cfg"; return 1; }
  else
    jq_read --argjson m "$mods" '.modules = $m' "$CONFIG_FILE" > "$tmp_cfg" 2>/dev/null \
      || { rm -f "$tmp_cfg"; return 1; }
  fi

  local orig_cfg="$CONFIG_FILE" rc=0
  CONFIG_FILE="$tmp_cfg"
  FF_CFG_LOADED=""
  auto_logo_mode
  [ "$FF_IS_IMAGE" -eq 1 ] && [ -t 1 ] && set -- "$@" --pipe false
  auto_fit_and_run "$@" || rc=$?
  CONFIG_FILE="$orig_cfg"
  FF_CFG_LOADED=""
  rm -f "$tmp_cfg" 2>/dev/null || true
  return "$rc"
}

# ═════════════════════════════════════════════════════════════
# fetch (areofyl/fetch 3D Spinning Logo) Config Editor & TUI
# Edits ~/.config/fetch/config and ~/.config/fetch/logo.txt
# ═════════════════════════════════════════════════════════════
FETCH_CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fetch"
FETCH_CFG_FILE="$FETCH_CFG_DIR/config"
FETCH_LOGO_FILE="$FETCH_CFG_DIR/logo.txt"
FETCH_LOGO_META="$FETCH_CFG_DIR/.logo_name"
FETCH_UNDO_FILE="$FETCH_CFG_DIR/.undo_config"

_fetch_write_default_config() {
  mkdir -p "$FETCH_CFG_DIR"
  cat > "$FETCH_CFG_FILE" << 'EOF'
# fetch configuration (~/.config/fetch/config)
# Managed by fastfetch-config (run 'fetch tui' or 'fetch gallery')

# Appearance
label_color=cyan
separator=─
box=0
show_title=1

# 3D Logo & Shading
logo_outer=cyan
logo_inner=white
light=top-left
spin=xy
speed=1.0
size=1.0
depth=1.0
solid_edges=1
shading_mode=ascii

# Fields (comment out with # to hide, or add custom_Name=Value)
os
host
kernel
uptime
packages
shell
cpu
gpu
memory
disk
EOF
}

_fetch_ensure_config() {
  mkdir -p "$FETCH_CFG_DIR"
  if [ ! -f "$FETCH_CFG_FILE" ]; then
    _fetch_write_default_config
  fi
}

_fetch_save_undo() {
  [ -f "$FETCH_CFG_FILE" ] && cp -f "$FETCH_CFG_FILE" "$FETCH_UNDO_FILE" 2>/dev/null || true
}

_fetch_get_kv() {
  local key="$1" def="${2:-}" val=""
  [ -f "$FETCH_CFG_FILE" ] || { printf '%s' "$def"; return 0; }
  val=$(awk -v k="$key" '
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      line = $0
      sub(/^[[:space:]]+/, "", line)
      if (index(line, k "=") == 1) {
        v = substr(line, length(k) + 2)
        sub(/[[:space:]]+$/, "", v)
        if (k != "shading" && k != "separator" && k != "disk") {
          sub(/[[:space:]]*\(.*$/, "", v)
        }
        found = v
      }
    }
    END { if (found != "") print found }
  ' "$FETCH_CFG_FILE" 2>/dev/null || true)
  printf '%s' "${val:-$def}"
}

_fetch_set_kv() {
  local key="$1" val="$2"
  _fetch_ensure_config
  _fetch_save_undo
  local tmp_f=""
  tmp_f=$(mktemp "${FETCH_CFG_DIR}/.cfg.XXXXXX") || return 1
  awk -v k="$key" -v v="$val" '
    BEGIN { done = 0 }
    {
      raw = $0
      trimmed = raw
      sub(/^[[:space:]]*#?[[:space:]]*/, "", trimmed)
      if (!done && index(trimmed, k "=") == 1) {
        print k "=" v
        done = 1
      } else {
        print raw
      }
    }
    END { if (!done) print k "=" v }
  ' "$FETCH_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$FETCH_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_fetch_remove_kv() {
  local key="$1"
  [ -f "$FETCH_CFG_FILE" ] || return 0
  _fetch_save_undo
  local tmp_f=""
  tmp_f=$(mktemp "${FETCH_CFG_DIR}/.cfg.XXXXXX") || return 1
  awk -v k="$key" '
    {
      trimmed = $0
      sub(/^[[:space:]]*#?[[:space:]]*/, "", trimmed)
      if (index(trimmed, k "=") == 1) next
      print $0
    }
  ' "$FETCH_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$FETCH_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_fetch_toggle_field() {
  local field="$1" want="${2:-toggle}"
  _fetch_ensure_config
  _fetch_save_undo
  local tmp_f=""
  tmp_f=$(mktemp "${FETCH_CFG_DIR}/.cfg.XXXXXX") || return 1
  awk -v f="$field" -v want="$want" '
    BEGIN { done = 0 }
    {
      raw = $0
      if (!done && raw ~ "^[[:space:]]*" f "[[:space:]]*$") {
        if (want == "off" || want == "toggle") { print "# " f }
        else { print f }
        done = 1
      } else if (!done && raw ~ "^[[:space:]]*#[[:space:]]*" f "[[:space:]]*$") {
        if (want == "on" || want == "toggle") { print f }
        else { print raw }
        done = 1
      } else {
        print raw
      }
    }
    END {
      if (!done && (want == "on" || want == "toggle")) print f
    }
  ' "$FETCH_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$FETCH_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_fetch_field_active() {
  local field="$1"
  [ -f "$FETCH_CFG_FILE" ] && grep -Eq "^[[:space:]]*${field}[[:space:]]*$" "$FETCH_CFG_FILE" 2>/dev/null
}

_fetch_capture_logo_txt() {
  local name="$1" out="$2"
  mkdir -p "$CONFIG_DIR" "$(dirname "$out")"
  local logo_only_cfg="$CONFIG_DIR/.logo_only.jsonc"
  if [ ! -f "$logo_only_cfg" ]; then
    printf '{"logo":{"printRemaining":true},"modules":[]}\n' > "$logo_only_cfg" 2>/dev/null || return 1
  fi
  local raw=""
  raw=$(fastfetch --config "$logo_only_cfg" --logo-type builtin --logo "$name" --logo-padding 0 --pipe false 2>/dev/null \
    | awk '{
        gsub(/\033\[[0-9;?]*[A-LN-Za-ln-z]/, "");
        sub(/\r$/, "");
        lines[NR] = $0;
        tmp = $0; gsub(/\033\[[0-9;]*m/, "", tmp); gsub(/[ \t]+/, "", tmp);
        if (length(tmp) > 0) last = NR
      }
      END { for (i = 1; i <= last; i++) print lines[i] }' || true)
  [ -n "$raw" ] || return 1
  printf '%s\n' "$raw" > "$out"
}

_fetch_get_logo_name() {
  if [ ! -f "$FETCH_LOGO_FILE" ]; then
    echo "auto (distro default)"
  elif [ -f "$FETCH_LOGO_META" ]; then
    IFS= read -r _ln < "$FETCH_LOGO_META" 2>/dev/null || _ln="custom (logo.txt)"
    echo "${_ln:-custom (logo.txt)}"
  else
    echo "custom ($FETCH_LOGO_FILE)"
  fi
}

_fetch_set_logo() {
  local target="${1:-}"
  [ -z "$target" ] && { echo "Current fetch spinning logo: $(_fetch_get_logo_name)"; return 0; }
  _fetch_ensure_config
  case "$target" in
    auto|reset|default)
      rm -f "$FETCH_LOGO_FILE" "$FETCH_LOGO_META" 2>/dev/null || true
      echo "Fetch logo reset to auto-detect (removed $FETCH_LOGO_FILE)"
      return 0 ;;
  esac

  local resolved=""
  if resolved=$(_resolve_logo_file "$target" 1 2>/dev/null); then
    if is_image_ext "$resolved"; then
      if command -v chafa &>/dev/null; then
        chafa --format symbols --symbols ascii --size 34x18 "$resolved" > "$FETCH_LOGO_FILE" 2>/dev/null \
          || { echo "Failed to convert image to ASCII for fetch 3D logo."; return 1; }
        printf '%s\n' "$(basename "$resolved") (converted to 3D ASCII)" > "$FETCH_LOGO_META"
        echo "Converted image to 3D spinning ASCII logo -> $FETCH_LOGO_FILE"
        return 0
      else
        echo "chafa is required to convert images into ASCII for fetch's 3D logo."
        return 1
      fi
    elif is_video_ext "$resolved"; then
      echo "fetch renders 3D spinning ASCII logos from text art (pick an ASCII file or built-in distro logo)."
      return 1
    else
      cp -f "$resolved" "$FETCH_LOGO_FILE"
      printf '%s\n' "$(basename "$resolved")" > "$FETCH_LOGO_META"
      echo "Set fetch spinning logo -> $(basename "$resolved") ($FETCH_LOGO_FILE)"
      return 0
    fi
  fi

  # Built-in Fastfetch distro logo -> write ANSI-colored ASCII art to ~/.config/fetch/logo.txt
  if _fetch_capture_logo_txt "$target" "$FETCH_LOGO_FILE"; then
    printf '%s\n' "$target" > "$FETCH_LOGO_META"
    echo "Set fetch spinning logo -> $target ($FETCH_LOGO_FILE)"
    return 0
  fi
  echo "Could not find logo '$target' (tried files in $LOGOS_DIR and fastfetch built-in logos)."
  return 1
}

# Launch real `fetch` to spin a candidate logo live in 3D, safely restoring ~/.config/fetch/logo.txt after
_fetch_spin_preview_live() {
  local mode="$1" name="$2"
  local real_fetch=""
  real_fetch=$(_find_real_bin fetch 2>/dev/null || true)
  if [ -z "$real_fetch" ]; then
    echo -e "${C_YELLOW_B}Note:${C_RST} 'fetch' (areofyl/fetch) is not installed, showing static ASCII preview instead."
    echo -e "${C_DIM}Install areofyl/fetch from https://github.com/areofyl/fetch for live 3D spinning logos.${C_RST}"
    echo ""
    if [ "$mode" = "custom" ]; then
      cat "$LOGOS_DIR/$name" 2>/dev/null || true
    else
      local _ptmp=""
      _ptmp=$(mktemp "${TMPDIR:-/tmp}/ff-fprev.XXXXXX") || return 0
      _fetch_capture_logo_txt "$name" "$_ptmp" 2>/dev/null && cat "$_ptmp" || true
      rm -f "$_ptmp" 2>/dev/null || true
    fi
    return 0
  fi

  mkdir -p "$FETCH_CFG_DIR"
  local had_logo=0 bak_logo=""
  if [ -f "$FETCH_LOGO_FILE" ]; then
    had_logo=1
    bak_logo=$(mktemp "${FETCH_CFG_DIR}/.logo_bak.XXXXXX") || bak_logo=""
    [ -n "$bak_logo" ] && mv -f "$FETCH_LOGO_FILE" "$bak_logo" 2>/dev/null || true
  fi

  local ok_prep=1
  if [ "$mode" = "custom" ]; then
    local src="$LOGOS_DIR/$name"
    if is_image_ext "$src" && command -v chafa &>/dev/null; then
      chafa --format symbols --symbols ascii --size 34x18 "$src" > "$FETCH_LOGO_FILE" 2>/dev/null || ok_prep=0
    elif [ -f "$src" ] && ! is_video_ext "$src"; then
      cp -f "$src" "$FETCH_LOGO_FILE" 2>/dev/null || ok_prep=0
    else
      ok_prep=0
    fi
  else
    _fetch_capture_logo_txt "$name" "$FETCH_LOGO_FILE" 2>/dev/null || ok_prep=0
  fi

  printf '\033[2J\033[H'
  echo -e "${C_CYAN_B}${C_BOLD}Spinning 3D Preview: ${name}${C_RST}  ${C_DIM}(press Ctrl+C or q to stop spinning)${C_RST}"
  echo ""
  local prev_int=""
  prev_int=$(trap -p INT 2>/dev/null || true)
  trap ':' INT
  if [ "$ok_prep" -eq 1 ]; then
    "$real_fetch" </dev/tty || true
  else
    "$real_fetch" -l "$name" </dev/tty || true
  fi
  if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
  rm -f "$FETCH_LOGO_FILE" 2>/dev/null || true
  if [ "$had_logo" -eq 1 ] && [ -n "$bak_logo" ] && [ -f "$bak_logo" ]; then
    mv -f "$bak_logo" "$FETCH_LOGO_FILE" 2>/dev/null || true
  fi
}

# Spinning 3D Logo Gallery for `fetch` (`fetch gallery` / `fetch tui` -> option 1)
fetch_gallery() {
  local mode="builtin"
  local logos=() builtin_orig=() custom_orig=() orig=()
  local page=1 per_page=15 total=0 filter="${1:-}"
  local name="" start=0 end=0 choice="" idx=0 cursor=0
  local cur_active="" toast="" own_alt=0
  local real_fetch=""
  real_fetch=$(_find_real_bin fetch 2>/dev/null || true)

  while IFS= read -r name; do
    [ -n "$name" ] && builtin_orig+=("$name")
  done < <(list_builtin_logos)
  while IFS= read -r name; do
    if [ -n "$name" ] && ! is_video_ext "$LOGOS_DIR/$name"; then
      custom_orig+=("$name")
    fi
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
    [ ${#logos[@]} -eq 0 ] && { logos=("${orig[@]}"); filter=""; }
  fi
  total=${#logos[@]}

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  cur_active=$(_fetch_get_logo_name)

  while true; do
    _cursor_hide
    local total_pages=$(( (total + per_page - 1) / per_page ))
    [ "$total_pages" -lt 1 ] && total_pages=1
    [ "$page" -gt "$total_pages" ] && page="$total_pages"
    [ "$page" -lt 1 ] && page=1

    start=$(( (page - 1) * per_page ))
    end=$(( start + per_page - 1 ))
    [ "$end" -ge "$total" ] && end=$(( total - 1 ))
    local page_len=$(( end - start + 1 ))
    [ "$cursor" -ge "$page_len" ] && cursor=$(( page_len - 1 ))
    [ "$cursor" -lt 0 ] && cursor=0

    local src_lbl="Built-in 3D"
    [ "$mode" = "custom" ] && src_lbl="Custom"

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Fetch Spinning Logo Gallery ${C_DIM}[${src_lbl}] (${page}/${total_pages})${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    if [ -n "$real_fetch" ]; then
      _frame_add "  ${C_DIM}Active: ${C_GREEN_B}${cur_active}${C_RST}  ${C_DIM}(3D spin ready)${C_RST}"
    else
      _frame_add "  ${C_DIM}Active: ${cur_active}  (${C_YELLOW_B}areofyl/fetch not installed${C_DIM})${C_RST}"
    fi
    [ -n "$filter" ] && _frame_add "  ${C_DIM}Filter: ${C_YELLOW_B}${filter}${C_RST} ${C_DIM}(${total} matches)${C_RST}"
    local row=0
    for ((i=start; i<=end; i++)); do
      local mark=" "
      [ "${logos[$i]}" = "$cur_active" ] && mark="${C_GREEN_B}*${C_RST}"
      _hit_add "$_FRAME_ROW" 1 "$TUI_W" "row:${row}"
      if [ "$row" -eq "$cursor" ]; then
        _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG}${mark}${C_WHITE}${C_BOLD}${logos[$i]}${C_RST}"
      else
        _f_gpad " ${mark}${logos[$i]}"
      fi
      row=$((row + 1))
    done
    local pad_rows=$(( per_page - page_len ))
    for ((j=0; j<pad_rows; j++)); do
      _frame_add "${C_CYAN_B}║${C_RST}                                                         ${C_CYAN_B}║${C_RST}"
    done
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Spin 3D  [Wheel/↑↓] Move  [a] Apply  [Tab] Custom  [/] Search  [x] Rand  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    choice=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          row:*) cursor="${_HIT_MATCH#row:}"; _KEY="ENTER" ;;
        esac
      else
        continue
      fi
    fi
    case "$_KEY" in
      RESIZE)   continue ;;
      UP|k|K|WHEEL_UP)
        if [ "$cursor" -gt 0 ]; then
          cursor=$((cursor - 1))
        elif [ "$page" -gt 1 ]; then
          page=$((page - 1)); cursor=$((per_page - 1))
        fi
        continue ;;
      DOWN|j|J|WHEEL_DOWN)
        if [ "$cursor" -lt $((page_len - 1)) ]; then
          cursor=$((cursor + 1))
        elif [ "$page" -lt "$total_pages" ]; then
          page=$((page + 1)); cursor=0
        fi
        continue ;;
      RIGHT|n|N|PGDN)
        [ "$page" -lt "$total_pages" ] && { page=$((page + 1)); cursor=0; }
        continue ;;
      LEFT|p|P|PGUP)
        [ "$page" -gt 1 ] && { page=$((page - 1)); cursor=0; }
        continue ;;
      HOME|g)   page=1; cursor=0; continue ;;
      END|G)    page="$total_pages"; cursor=0; continue ;;
      MOUSE_RIGHT) break ;;
      TAB)
        if [ "$mode" = "builtin" ]; then
          if [ ${#custom_orig[@]} -gt 0 ]; then
            mode="custom"; orig=("${custom_orig[@]}")
          else
            toast="No custom ASCII logos in $LOGOS_DIR"
          fi
        else
          mode="builtin"; orig=("${builtin_orig[@]}")
        fi
        filter=""; logos=("${orig[@]}"); total=${#logos[@]}; page=1; cursor=0; continue ;;
      "/")
        _cursor_show
        local q=""
        read -r -p "$(echo -e "${C_CYAN_B}/${C_RST} Search logos (empty clears): ")" q </dev/tty
        filter="$q"
        if [ -z "$filter" ]; then
          logos=("${orig[@]}")
        else
          logos=()
          shopt -s nocasematch
          for name in "${orig[@]}"; do
            [[ "$name" == *"$filter"* ]] && logos+=("$name")
          done
          shopt -u nocasematch
          if [ ${#logos[@]} -eq 0 ]; then
            logos=("${orig[@]}"); filter=""; toast="No matches for '$q'"
          fi
        fi
        total=${#logos[@]}; page=1; cursor=0
        printf '\033[2J\033[H'; continue ;;
      a|A)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          _fetch_set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
          cur_active=$(_fetch_get_logo_name)
          toast="Applied spinning logo '${logos[$idx]}' to ~/.config/fetch/logo.txt!"
        fi
        continue ;;
      r|R)
        _fetch_set_logo "auto" >/dev/null 2>&1 || true
        cur_active=$(_fetch_get_logo_name)
        toast="Reset fetch logo to auto-detect"
        continue ;;
      x|X)
        if [ "$total" -gt 0 ]; then
          idx=$(( total > 0 ? RANDOM % total : 0 ))
          page=$(( (idx / per_page) + 1 ))
          cursor=$(( idx % per_page ))
        fi
        continue ;;
      ENTER|SPACE)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          while true; do
            _cursor_show
            _fetch_spin_preview_live "$mode" "${logos[$idx]}"
            echo ""
            echo -e "  ${C_CYAN_B}Logo ($((idx + 1))/${total}): ${C_BOLD}${logos[$idx]}${C_RST}"
            echo -e "  ${C_DIM}[y/Enter] Apply to fetch  [s] Spin again  [←/→] Prev/Next  [x] Random  [q/Esc] Gallery${C_RST}"
            echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} ")"
            _read_key
            case "$_KEY" in
              y|Y|ENTER)
                _fetch_set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
                cur_active=$(_fetch_get_logo_name)
                toast="Applied spinning logo '${logos[$idx]}'!"
                break ;;
              s|S|SPACE) continue ;;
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
              q|Q|ESC|*) break ;;
            esac
          done
          printf '\033[2J\033[H'
        fi ;;
      q|Q|ESC) break ;;
    esac
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

_fetch_quick_field_cmd() {
  local mod="$1"; shift
  local fkey="$mod" label=""
  case "$mod" in
    os|osname) fkey="os"; label="OS" ;;
    host) fkey="host"; label="Host" ;;
    kernel) fkey="kernel"; label="Kernel" ;;
    uptime) fkey="uptime"; label="Uptime" ;;
    packages|pkgs) fkey="packages"; label="Packages" ;;
    shell) fkey="shell"; label="Shell" ;;
    cpu) fkey="cpu"; label="CPU" ;;
    gpu) fkey="gpu"; label="GPU" ;;
    memory|ram|mem) fkey="memory"; label="Memory" ;;
    disk) fkey="disk"; label="Disk" ;;
    battery|bat) fkey="battery"; label="Battery" ;;
    de) fkey="de"; label="DE" ;;
    wm) fkey="wm"; label="WM" ;;
    terminal|term) fkey="terminal"; label="Terminal" ;;
    display|res|resolution) fkey="resolution"; label="Resolution" ;;
    localip|ip) fkey="local_ip"; label="Local IP" ;;
    publicip) fkey="public_ip"; label="Public IP" ;;
    *) fkey="$mod"; label="$mod" ;;
  esac
  _fetch_ensure_config
  if [ $# -eq 0 ]; then
    local cur_c=""
    cur_c=$(_fetch_get_kv "custom_${label}" "")
    if [ -n "$cur_c" ]; then
      echo "fetch custom_${label}=${cur_c}"
    elif _fetch_field_active "$fkey"; then
      echo "fetch field '${fkey}' is enabled (auto-detect)"
    else
      echo "fetch field '${fkey}' is disabled"
    fi
    echo "Tip: fetch $mod \"custom text\"  |  fetch $mod auto  |  fetch $mod off  |  fetch $mod on"
    return 0
  fi
  if [ $# -eq 1 ]; then
    case "$1" in
      auto|reset|default)
        _fetch_remove_kv "custom_${label}"
        _fetch_toggle_field "$fkey" on
        echo "Restored fetch field '$fkey' to auto-detect"
        return 0 ;;
      off|hide|disable|remove|rm|none)
        _fetch_remove_kv "custom_${label}"
        _fetch_toggle_field "$fkey" off
        echo "Disabled fetch field '$fkey'"
        return 0 ;;
      on|show|enable|add)
        _fetch_toggle_field "$fkey" on
        echo "Enabled fetch field '$fkey'"
        return 0 ;;
    esac
  fi
  _fetch_toggle_field "$fkey" off
  _fetch_set_kv "custom_${label}" "$*"
  echo "Set fetch custom_${label}=$*  (run 'fetch $mod auto' to restore real detection)"
}

tui_fetch() {
  _fetch_ensure_config
  local own_alt=0 sel=0 count=9 dirty=1 toast=""
  local real_fetch="" f_logo="" f_speed="" f_spin="" f_size="" f_shade="" f_col="" f_box=""
  real_fetch=$(_find_real_bin fetch 2>/dev/null || true)

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      f_logo=$(_fetch_get_logo_name)
      f_speed=$(_fetch_get_kv speed "1.0")
      f_spin=$(_fetch_get_kv spin "xy")
      f_size=$(_fetch_get_kv size "1.0")
      f_shade=$(_fetch_get_kv shading_mode "ascii")
      f_col=$(_fetch_get_kv label_color "cyan")
      f_box=$(_fetch_get_kv box "0")
      dirty=0
    fi

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Fetch 3D Config Manager  ${C_DIM}(~/.config/fetch)${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    if [ -n "$real_fetch" ]; then
      _frame_add "  ${C_DIM}Binary: ${C_GREEN_B}${real_fetch}${C_RST}"
    else
      _frame_add "  ${C_DIM}Binary: ${C_YELLOW_B}not installed${C_RST} ${C_DIM}(github.com/areofyl/fetch)${C_RST}"
    fi
    _frame_add "  ${C_DIM}Logo: ${C_WHITE}${f_logo}${C_RST}  ${C_DIM}spin:${f_spin} speed:${f_speed} size:${f_size} mode:${f_shade}${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Spinning 3D Logo Gallery (browse, live spin & apply)" 3
    _f_item 1 "$sel" "2" "Set Logo by name / file / auto"
    _f_item 2 "$sel" "3" "3D Spin & Geometry (speed, spin axis, size, depth, light)"
    _f_item 3 "$sel" "4" "Shading & Colors (${f_shade}, label:${f_col}, box:${f_box})"
    _f_item 4 "$sel" "5" "Fields & Custom Text (toggle fields or set custom values)"
    _f_item 5 "$sel" "6" "Preview live spinning fetch now" 2
    _f_item 6 "$sel" "7" "Edit ~/.config/fetch/config in \$EDITOR"
    _f_item 7 "$sel" "8" "Undo / Reset fetch config"
    _f_item 8 "$sel" "9" "Exit" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Select  [Wheel/↑↓] Move  [1-9/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G) sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; act=$((sel + 1)) ;;
          esac
        else
          continue
        fi ;;
      MOUSE_RIGHT|ESC) break ;;
      ENTER) act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|8|9|q|Q) act="$_KEY" ;;
      *) continue ;;
    esac

    case "$act" in
      1) fetch_gallery; dirty=1; printf '\033[2J\033[H' ;;
      2)
        _cursor_show
        local lname=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Distro logo name, ASCII file, or 'auto': ")" lname </dev/tty
        [ -n "$lname" ] && { _fetch_set_logo "$lname" || true; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      3)
        _cursor_show
        echo "Current 3D settings: speed=${f_speed}, spin=${f_spin}, size=${f_size}, depth=$(_fetch_get_kv depth 1.0), light=$(_fetch_get_kv light top-left), solid_edges=$(_fetch_get_kv solid_edges 1)"
        echo "  1) speed (e.g. 0.5, 1.0, 2.5)"
        echo "  2) spin axis (x, y, z, xy, xz, yz, xyz)"
        echo "  3) size (0.5 - 5.0)"
        echo "  4) depth (e.g. 0.5, 1.0, 2.0)"
        echo "  5) light (top-left, top-right, top, left, right, front, bottom-left, bottom-right)"
        echo "  6) solid_edges (0 or 1)"
        local gch="" gval=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-6 (empty to cancel): ")" gch </dev/tty
        case "$gch" in
          1) read -r -p "New speed: " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv speed "$gval"; toast="Set speed=$gval"; dirty=1; } ;;
          2) read -r -p "New spin (x/y/z/xy/xz/yz/xyz): " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv spin "$gval"; toast="Set spin=$gval"; dirty=1; } ;;
          3) read -r -p "New size (0.5-5.0): " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv size "$gval"; toast="Set size=$gval"; dirty=1; } ;;
          4) read -r -p "New depth: " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv depth "$gval"; toast="Set depth=$gval"; dirty=1; } ;;
          5) read -r -p "New light direction: " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv light "$gval"; toast="Set light=$gval"; dirty=1; } ;;
          6) read -r -p "solid_edges (1 or 0): " gval </dev/tty; [ -n "$gval" ] && { _fetch_set_kv solid_edges "$gval"; toast="Set solid_edges=$gval"; dirty=1; } ;;
        esac
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        echo "Current colors & shading: shading_mode=${f_shade}, label_color=${f_col}, logo_outer=$(_fetch_get_kv logo_outer cyan), logo_inner=$(_fetch_get_kv logo_inner white), box=${f_box}, show_title=$(_fetch_get_kv show_title 1)"
        echo "  1) shading_mode (ascii, blocks, sextants)"
        echo "  2) label_color (red, green, yellow, blue, magenta, cyan, white, or ANSI)"
        echo "  3) logo_outer (3D side walls color)"
        echo "  4) logo_inner (3D front/back face color)"
        echo "  5) separator (title separator char)"
        echo "  6) Toggle box border (currently ${f_box})"
        echo "  7) Toggle show_title (currently $(_fetch_get_kv show_title 1))"
        local cch="" cval=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-7 (empty to cancel): ")" cch </dev/tty
        case "$cch" in
          1) read -r -p "shading_mode (ascii/blocks/sextants): " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv shading_mode "$cval"; toast="Set shading_mode=$cval"; dirty=1; } ;;
          2) read -r -p "label_color: " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv label_color "$cval"; toast="Set label_color=$cval"; dirty=1; } ;;
          3) read -r -p "logo_outer: " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv logo_outer "$cval"; toast="Set logo_outer=$cval"; dirty=1; } ;;
          4) read -r -p "logo_inner: " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv logo_inner "$cval"; toast="Set logo_inner=$cval"; dirty=1; } ;;
          5) read -r -p "separator: " cval </dev/tty; [ -n "$cval" ] && { _fetch_set_kv separator "$cval"; toast="Set separator=$cval"; dirty=1; } ;;
          6) [ "$f_box" = "1" ] && { _fetch_set_kv box 0; toast="Box border OFF"; } || { _fetch_set_kv box 1; toast="Box border ON"; }; dirty=1 ;;
          7) [ "$(_fetch_get_kv show_title 1)" = "1" ] && { _fetch_set_kv show_title 0; toast="Title OFF"; } || { _fetch_set_kv show_title 1; toast="Title ON"; }; dirty=1 ;;
        esac
        printf '\033[2J\033[H' ;;
      5)
        _cursor_show
        echo "Fields in $FETCH_CFG_FILE:"
        local fld=""
        for fld in os host kernel uptime packages shell cpu gpu memory disk battery; do
          _fetch_field_active "$fld" && echo "  [x] $fld" || echo "  [ ] $fld"
        done
        echo ""
        echo "Enter a field name to toggle (e.g. 'battery'), or '<field> <text>' to set custom text (e.g. 'cpu butt' or 'cpu auto'):"
        local finp="" f1="" frest=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} ")" finp </dev/tty
        if [ -n "$finp" ]; then
          f1="${finp%% *}"
          if [[ "$finp" == *" "* ]]; then
            frest="${finp#* }"
            _fetch_quick_field_cmd "$f1" "$frest"
          else
            _fetch_toggle_field "$f1" toggle
            echo "Toggled field '$f1'"
          fi
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      6)
        _cursor_show
        printf '\033[2J\033[H'
        if [ -n "$real_fetch" ]; then
          echo -e "${C_DIM}Running live spinning fetch (press Ctrl+C or q to return)...${C_RST}"
          local prev_int=""
          prev_int=$(trap -p INT 2>/dev/null || true)
          trap ':' INT
          "$real_fetch" </dev/tty || true
          if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        else
          echo "areofyl/fetch is not installed yet. Install from: https://github.com/areofyl/fetch"
          _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      7)
        _cursor_show
        local ed="${VISUAL:-${EDITOR:-nano}}"
        _fetch_save_undo
        "$ed" "$FETCH_CFG_FILE" </dev/tty || true
        dirty=1; printf '\033[2J\033[H' ;;
      8)
        _cursor_show
        echo "  1) Undo last edit to $FETCH_CFG_FILE"
        echo "  2) Reset $FETCH_CFG_FILE to defaults (keeps backup)"
        local uch=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-2: ")" uch </dev/tty
        case "$uch" in
          1)
            if [ -f "$FETCH_UNDO_FILE" ]; then
              cp -f "$FETCH_UNDO_FILE" "$FETCH_CFG_FILE"
              toast="Undid last change to fetch config"
              dirty=1
            else
              toast="Nothing to undo"
            fi ;;
          2)
            cp -f "$FETCH_CFG_FILE" "$FETCH_CFG_DIR/config.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
            _fetch_write_default_config
            rm -f "$FETCH_LOGO_FILE" "$FETCH_LOGO_META" 2>/dev/null || true
            toast="Reset fetch config to defaults"
            dirty=1 ;;
        esac
        printf '\033[2J\033[H' ;;
      9|q|Q) break ;;
    esac
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

manage_fetch_cmd() {
  local sub="${1:-}"
  case "$sub" in
    "" )
      local real_fetch=""
      if real_fetch=$(_find_real_bin fetch 2>/dev/null); then
        exec "$real_fetch"
      else
        run_fetch_style
      fi ;;
    help|-h|--help)
      echo "Usage: fetch <command> [args]   (or: ff fetch <command> [args])"
      echo "Edits ~/.config/fetch/config and ~/.config/fetch/logo.txt for areofyl/fetch."
      echo ""
      echo "  tui|menu                Open the interactive Fetch 3D Config TUI"
      echo "  gallery|browse [term]   Open the Spinning 3D Logo Gallery (live 3D spin + apply)"
      echo "  logo <name|file|auto>   Set spinning 3D logo (~/.config/fetch/logo.txt)"
      echo "  speed <float>           Set 3D rotation speed (e.g. 1.5)"
      echo "  spin <axis>             Set rotation axes (x, y, z, xy, xz, yz, xyz)"
      echo "  size <float>            Set logo scale (0.5 - 5.0)"
      echo "  depth <float>           Set 3D extrusion depth"
      echo "  light <direction>       Set light direction (top-left, front, right, ...)"
      echo "  shading <mode>          Set shading_mode (ascii, blocks, sextants)"
      echo "  solid-edges <on|off>    Toggle solid extruded side walls"
      echo "  box <on|off>            Toggle Unicode info border box"
      echo "  title <on|off>          Toggle user@host title line"
      echo "  color <label|outer|inner> <c>  Set label_color, logo_outer, or logo_inner"
      echo "  separator <str>         Set title separator character"
      echo "  <field> \"<text>\"|auto|off|on   Quick-set or toggle a field (e.g. fetch cpu \"butt\")"
      echo "  custom <Name> <Value>   Add/update a custom_<Name>=<Value> line"
      echo "  status                  Show current ~/.config/fetch/config settings"
      echo "  edit                    Open ~/.config/fetch/config in \$EDITOR"
      echo "  undo / reset            Undo last edit or reset fetch config to defaults"
      echo "  style <preset>          One-shot fastfetch run (minimal/pfetch/neofetch/hardware/server/full)"
      return 0 ;;
    tui|menu|interactive) tui_fetch ;;
    gallery|browse|logos) shift; fetch_gallery "${1:-}" ;;
    list-logos) list_builtin_logos | head -n 100 ;;
    logo) shift; _fetch_set_logo "${1:-}" ;;
    speed) [ -n "${2:-}" ] && { _fetch_set_kv speed "$2"; echo "Set fetch speed=$2"; } || echo "speed=$(_fetch_get_kv speed 1.0)" ;;
    spin) [ -n "${2:-}" ] && { _fetch_set_kv spin "$2"; echo "Set fetch spin=$2"; } || echo "spin=$(_fetch_get_kv spin xy)" ;;
    size) [ -n "${2:-}" ] && { _fetch_set_kv size "$2"; echo "Set fetch size=$2"; } || echo "size=$(_fetch_get_kv size 1.0)" ;;
    depth) [ -n "${2:-}" ] && { _fetch_set_kv depth "$2"; echo "Set fetch depth=$2"; } || echo "depth=$(_fetch_get_kv depth 1.0)" ;;
    light) [ -n "${2:-}" ] && { _fetch_set_kv light "$2"; echo "Set fetch light=$2"; } || echo "light=$(_fetch_get_kv light top-left)" ;;
    shading|shading-mode) [ -n "${2:-}" ] && { _fetch_set_kv shading_mode "$2"; echo "Set fetch shading_mode=$2"; } || echo "shading_mode=$(_fetch_get_kv shading_mode ascii)" ;;
    solid-edges)
      case "${2:-}" in
        on|1|true) _fetch_set_kv solid_edges 1; echo "Set fetch solid_edges=1" ;;
        off|0|false) _fetch_set_kv solid_edges 0; echo "Set fetch solid_edges=0" ;;
        *) echo "solid_edges=$(_fetch_get_kv solid_edges 1)" ;;
      esac ;;
    box)
      case "${2:-}" in
        on|1|true) _fetch_set_kv box 1; echo "Set fetch box=1" ;;
        off|0|false) _fetch_set_kv box 0; echo "Set fetch box=0" ;;
        *) echo "box=$(_fetch_get_kv box 0)" ;;
      esac ;;
    title)
      case "${2:-}" in
        on|1|true) _fetch_set_kv show_title 1; echo "Set fetch show_title=1" ;;
        off|0|false) _fetch_set_kv show_title 0; echo "Set fetch show_title=0" ;;
        *) echo "show_title=$(_fetch_get_kv show_title 1)" ;;
      esac ;;
    color|colors)
      case "${2:-}" in
        label) [ -n "${3:-}" ] && { _fetch_set_kv label_color "$3"; echo "Set fetch label_color=$3"; } || echo "label_color=$(_fetch_get_kv label_color cyan)" ;;
        outer) [ -n "${3:-}" ] && { _fetch_set_kv logo_outer "$3"; echo "Set fetch logo_outer=$3"; } || echo "logo_outer=$(_fetch_get_kv logo_outer cyan)" ;;
        inner) [ -n "${3:-}" ] && { _fetch_set_kv logo_inner "$3"; echo "Set fetch logo_inner=$3"; } || echo "logo_inner=$(_fetch_get_kv logo_inner white)" ;;
        "") echo "label_color=$(_fetch_get_kv label_color cyan), logo_outer=$(_fetch_get_kv logo_outer cyan), logo_inner=$(_fetch_get_kv logo_inner white)" ;;
        *) _fetch_set_kv label_color "$2"; echo "Set fetch label_color=$2" ;;
      esac ;;
    separator|sep)
      [ -n "${2:-}" ] && { _fetch_set_kv separator "$2"; echo "Set fetch separator=$2"; } || echo "separator=$(_fetch_get_kv separator ─)" ;;
    custom)
      [ -z "${2:-}" ] || [ -z "${3:-}" ] && { echo "Usage: fetch custom <Name> <Value>"; return 1; }
      local cname="$2"; shift 2
      _fetch_set_kv "custom_${cname}" "$*"
      echo "Set fetch custom_${cname}=$*" ;;
    field|fields|module|modules)
      shift
      case "${1:-}" in
        ""|list)
          _fetch_ensure_config
          echo "Fields in $FETCH_CFG_FILE:"
          grep -Ev '^[[:space:]]*#|^[[:space:]]*$|=' "$FETCH_CFG_FILE" 2>/dev/null | sed 's/^/  /' || true ;;
        toggle) [ -n "${2:-}" ] && { _fetch_toggle_field "$2" toggle; echo "Toggled '$2'"; } ;;
        add|on) [ -n "${2:-}" ] && { _fetch_toggle_field "$2" on; echo "Enabled '$2'"; } ;;
        remove|rm|off) [ -n "${2:-}" ] && { _fetch_toggle_field "$2" off; echo "Disabled '$2'"; } ;;
        *) echo "Usage: fetch field <list|add|remove|toggle> [name]" ;;
      esac ;;
    status)
      _fetch_ensure_config
      local rf=""
      rf=$(_find_real_bin fetch 2>/dev/null || echo "not installed")
      echo "fetch binary:   $rf"
      echo "Config file:    $FETCH_CFG_FILE"
      echo "Spinning logo:  $(_fetch_get_logo_name)"
      echo "3D spin/speed:  spin=$(_fetch_get_kv spin xy), speed=$(_fetch_get_kv speed 1.0), size=$(_fetch_get_kv size 1.0), depth=$(_fetch_get_kv depth 1.0)"
      echo "Shading/light:  shading_mode=$(_fetch_get_kv shading_mode ascii), light=$(_fetch_get_kv light top-left), solid_edges=$(_fetch_get_kv solid_edges 1)"
      echo "Colors/UI:      label_color=$(_fetch_get_kv label_color cyan), logo_outer=$(_fetch_get_kv logo_outer cyan), logo_inner=$(_fetch_get_kv logo_inner white), box=$(_fetch_get_kv box 0)" ;;
    edit)
      _fetch_ensure_config; _fetch_save_undo
      "${VISUAL:-${EDITOR:-nano}}" "$FETCH_CFG_FILE" ;;
    backup)
      _fetch_ensure_config
      local bak="$FETCH_CFG_DIR/config.bak.$(date +%Y%m%d-%H%M%S)"
      cp -f "$FETCH_CFG_FILE" "$bak"
      echo "Backed up fetch config -> $bak" ;;
    undo)
      if [ -f "$FETCH_UNDO_FILE" ]; then
        cp -f "$FETCH_UNDO_FILE" "$FETCH_CFG_FILE"
        echo "Restored previous fetch config"
      else
        echo "Nothing to undo for fetch config"
      fi ;;
    reset)
      [ -f "$FETCH_CFG_FILE" ] && cp -f "$FETCH_CFG_FILE" "$FETCH_CFG_DIR/config.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
      _fetch_write_default_config
      rm -f "$FETCH_LOGO_FILE" "$FETCH_LOGO_META" 2>/dev/null || true
      echo "Reset ~/.config/fetch/config to defaults" ;;
    style)
      shift; run_fetch_style "$@" ;;
    default|minimal|pfetch|neofetch|hardware|server|full)
      run_fetch_style "$@" ;;
    os|osname|host|kernel|uptime|packages|pkgs|shell|cpu|gpu|memory|ram|mem|disk|battery|bat|de|wm|terminal|term|display|res|resolution|localip|ip|publicip)
      shift; _fetch_quick_field_cmd "$sub" "$@" ;;
    *)
      local real_fetch=""
      if real_fetch=$(_find_real_bin fetch 2>/dev/null); then
        exec "$real_fetch" "$@"
      else
        run_fetch_style "$@"
      fi ;;
  esac
}

# ═════════════════════════════════════════════════════════════
# Neofetch Config Editor, Logo Gallery, TUI & Fastfetch Import
# Directly edits ~/.config/neofetch/config.conf when installed
# ═════════════════════════════════════════════════════════════
NF_CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/neofetch"
NF_CFG_FILE="$NF_CFG_DIR/config.conf"
NF_UNDO_FILE="$NF_CFG_DIR/.undo_config.conf"

_nf_write_default_config() {
  mkdir -p "$NF_CFG_DIR"
  local real_nf=""
  if real_nf=$(_find_real_bin neofetch 2>/dev/null); then
    if "$real_nf" --print_config > "$NF_CFG_FILE" 2>/dev/null && [ -s "$NF_CFG_FILE" ]; then
      return 0
    fi
  fi
  cat > "$NF_CFG_FILE" << 'EOF'
# Neofetch config (~/.config/neofetch/config.conf)
# Managed by fastfetch-config (run 'neofetch tui' or 'neofetch gallery')

print_info() {
    info title
    info underline

    info "OS" distro
    info "Host" model
    info "Kernel" kernel
    info "Uptime" uptime
    info "Packages" packages
    info "Shell" shell
    info "Resolution" resolution
    info "DE" de
    info "WM" wm
    info "WM Theme" wm_theme
    info "Theme" theme
    info "Icons" icons
    info "Terminal" term
    info "Terminal Font" term_font
    info "CPU" cpu
    info "GPU" gpu
    info "Memory" memory

    # info "Disk" disk
    # info "Battery" battery
    # info "Song" song
    # info "Local IP" local_ip
    # info "Public IP" public_ip
    # info "Users" users
    # info "Locale" locale

    info cols
}

title_fqdn="off"
kernel_shorthand="on"
distro_shorthand="off"
os_arch="on"
uptime_shorthand="on"
memory_percent="off"
package_managers="on"
shell_path="off"
shell_version="on"
speed_type="bios_limit"
cpu_brand="on"
cpu_speed="on"
cpu_cores="logical"
cpu_temp="off"
gpu_brand="on"
gpu_type="all"
refresh_rate="off"
separator=":"
underline_enabled="on"
underline_char="-"
color_blocks="on"
block_width=3
block_height=1
colors=(distro)
bold="on"
image_backend="ascii"
image_source="auto"
ascii_distro="auto"
ascii_colors=(distro)
ascii_bold="on"
EOF
}

_nf_ensure_config() {
  mkdir -p "$NF_CFG_DIR"
  [ -f "$NF_CFG_FILE" ] || _nf_write_default_config
}

_nf_save_undo() {
  [ -f "$NF_CFG_FILE" ] && cp -f "$NF_CFG_FILE" "$NF_UNDO_FILE" 2>/dev/null || true
}

_nf_get_var() {
  local key="$1" def="${2:-}" val=""
  [ -f "$NF_CFG_FILE" ] || { printf '%s' "$def"; return 0; }
  val=$(awk -v k="$key" '
    /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
    {
      line = $0
      sub(/^[[:space:]]+/, "", line)
      if (index(line, k "=") == 1) {
        v = substr(line, length(k) + 2)
        sub(/[[:space:]]*#.*$/, "", v)
        sub(/[[:space:]]+$/, "", v)
        gsub(/^["'\'']|["'\'']$/, "", v)
        found = v
      }
    }
    END { if (found != "") print found }
  ' "$NF_CFG_FILE" 2>/dev/null || true)
  printf '%s' "${val:-$def}"
}

_nf_set_var() {
  local key="$1" val="$2" raw_mode="${3:-quoted}"
  _nf_ensure_config
  _nf_save_undo
  local rhs=""
  if [ "$raw_mode" = "raw" ]; then
    rhs="$val"
  else
    # Escape double quotes inside value
    local esc="${val//\"/\\\"}"
    rhs="\"${esc}\""
  fi
  local tmp_f=""
  tmp_f=$(mktemp "${NF_CFG_DIR}/.nf.XXXXXX") || return 1
  awk -v k="$key" -v rhs="$rhs" '
    BEGIN { done = 0 }
    {
      raw = $0
      trimmed = raw
      sub(/^[[:space:]]*#?[[:space:]]*/, "", trimmed)
      if (!done && index(trimmed, k "=") == 1) {
        print k "=" rhs
        done = 1
      } else {
        print raw
      }
    }
    END { if (!done) print k "=" rhs }
  ' "$NF_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$NF_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_nf_set_logo() {
  local target="${1:-}"
  if [ -z "$target" ]; then
    echo "Neofetch logo: ascii_distro=$(_nf_get_var ascii_distro auto), image_backend=$(_nf_get_var image_backend ascii), image_source=$(_nf_get_var image_source auto)"
    return 0
  fi
  _nf_ensure_config
  case "$target" in
    auto|reset|default)
      _nf_set_var image_backend "ascii"
      _nf_set_var image_source "auto"
      _nf_set_var ascii_distro "auto"
      echo "Reset Neofetch logo to auto-detect ($NF_CFG_FILE)"
      return 0 ;;
    off|none)
      _nf_set_var image_backend "off"
      echo "Disabled Neofetch logo (image_backend=\"off\" in $NF_CFG_FILE)"
      return 0 ;;
  esac

  local resolved=""
  if resolved=$(_resolve_logo_file "$target" 1 2>/dev/null); then
    if is_image_ext "$resolved"; then
      local be="chafa"
      in_kitty && be="kitty"
      _nf_set_var image_backend "$be"
      _nf_set_var image_source "$resolved"
      echo "Set Neofetch image logo -> $resolved (image_backend=\"$be\" in $NF_CFG_FILE)"
      return 0
    elif is_video_ext "$resolved"; then
      echo "Neofetch does not support video logos natively (use 'ff logo $target' for video logos)."
      return 1
    else
      _nf_set_var image_backend "ascii"
      _nf_set_var image_source "$resolved"
      echo "Set Neofetch custom ASCII logo -> $resolved ($NF_CFG_FILE)"
      return 0
    fi
  fi

  _nf_set_var image_backend "ascii"
  _nf_set_var image_source "auto"
  _nf_set_var ascii_distro "$target"
  echo "Set Neofetch ascii_distro=\"$target\" in $NF_CFG_FILE"
}

_nf_map_module() {
  local raw="$1"
  if [[ "$raw" =~ [A-Z] ]]; then
    raw=$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')
  fi
  case "$raw" in
    os|osname|distro) printf 'distro\tOS' ;;
    host|model) printf 'model\tHost' ;;
    kernel) printf 'kernel\tKernel' ;;
    uptime) printf 'uptime\tUptime' ;;
    packages|pkgs|pkg) printf 'packages\tPackages' ;;
    shell) printf 'shell\tShell' ;;
    display|res|resolution) printf 'resolution\tResolution' ;;
    de) printf 'de\tDE' ;;
    wm) printf 'wm\tWM' ;;
    wmtheme|wm_theme) printf 'wm_theme\tWM Theme' ;;
    theme) printf 'theme\tTheme' ;;
    icons) printf 'icons\tIcons' ;;
    terminal|term) printf 'term\tTerminal' ;;
    terminalfont|termfont|term_font) printf 'term_font\tTerminal Font' ;;
    cpu) printf 'cpu\tCPU' ;;
    gpu) printf 'gpu\tGPU' ;;
    memory|ram|mem) printf 'memory\tMemory' ;;
    disk) printf 'disk\tDisk' ;;
    battery|bat|batt) printf 'battery\tBattery' ;;
    song|music|player) printf 'song\tSong' ;;
    localip|ip|local_ip) printf 'local_ip\tLocal IP' ;;
    publicip|pubip|public_ip) printf 'public_ip\tPublic IP' ;;
    users) printf 'users\tUsers' ;;
    locale) printf 'locale\tLocale' ;;
    *) return 1 ;;
  esac
}

_nf_edit_print_info() {
  local nf_key="$1" label="$2" action="$3" custom_val="${4:-}"
  _nf_ensure_config
  _nf_save_undo
  local esc_val="${custom_val//\"/\\\"}"
  local tmp_f=""
  tmp_f=$(mktemp "${NF_CFG_DIR}/.nf.XXXXXX") || return 1
  awk -v k="$nf_key" -v lbl="$label" -v act="$action" -v val="$esc_val" '
    BEGIN { in_fn = 0; done = 0 }
    /^[[:space:]]*print_info\(\)/ { in_fn = 1; print; next }
    in_fn && /^[[:space:]]*}/ {
      if (!done) {
        if (act == "set") {
          printf "    prin \"%s\" \"%s\"\n", lbl, val
        } else if (act == "on" || act == "auto") {
          printf "    info \"%s\" %s\n", lbl, k
        }
        done = 1
      }
      in_fn = 0
      print
      next
    }
    in_fn {
      # Match either info "<lbl>" <k> (commented or not) or prin "<lbl>" ...
      if (!done && ($0 ~ "^[[:space:]]*#?[[:space:]]*info[[:space:]]+.*([[:space:]]|\")" k "([[:space:]]|$)" || $0 ~ "^[[:space:]]*#?[[:space:]]*prin[[:space:]]+\"" lbl "\"")) {
        if (act == "set") {
          printf "    prin \"%s\" \"%s\"\n", lbl, val
        } else if (act == "auto" || act == "on") {
          printf "    info \"%s\" %s\n", lbl, k
        } else if (act == "off") {
          printf "    # info \"%s\" %s\n", lbl, k
        }
        done = 1
        next
      }
      if (!done && $0 ~ /^[[:space:]]*info[[:space:]]+cols/) {
        if (act == "set") {
          printf "    prin \"%s\" \"%s\"\n", lbl, val
          done = 1
        } else if (act == "on" || act == "auto") {
          printf "    info \"%s\" %s\n", lbl, k
          done = 1
        }
      }
      print
      next
    }
    { print }
  ' "$NF_CFG_FILE" > "$tmp_f" && mv -f "$tmp_f" "$NF_CFG_FILE" || { rm -f "$tmp_f"; return 1; }
}

_nf_quick_module() {
  local mod="$1"; shift
  local mapped="" nf_key="" nf_lbl=""
  mapped=$(_nf_map_module "$mod") || { echo "Unknown Neofetch module: $mod"; return 1; }
  IFS=$'\t' read -r nf_key nf_lbl <<< "$mapped"
  _nf_ensure_config
  if [ $# -eq 0 ]; then
    echo "Current Neofetch '$nf_lbl' line in $NF_CFG_FILE:"
    grep -E "info[[:space:]].*${nf_key}([[:space:]]|$)|prin[[:space:]]+\"${nf_lbl}\"" "$NF_CFG_FILE" 2>/dev/null | head -n 3 || echo "  (not listed)"
    echo "Tip: neofetch $mod \"custom text\"  |  neofetch $mod auto  |  neofetch $mod off  |  neofetch $mod on"
    return 0
  fi
  if [ $# -eq 1 ]; then
    case "$1" in
      auto|reset|default)
        _nf_edit_print_info "$nf_key" "$nf_lbl" auto
        echo "Restored Neofetch '$nf_lbl' ($nf_key) to auto-detect in $NF_CFG_FILE"
        return 0 ;;
      off|hide|disable|remove|rm|none)
        _nf_edit_print_info "$nf_key" "$nf_lbl" off
        echo "Disabled Neofetch '$nf_lbl' in $NF_CFG_FILE"
        return 0 ;;
      on|show|enable|add)
        _nf_edit_print_info "$nf_key" "$nf_lbl" on
        echo "Enabled Neofetch '$nf_lbl' in $NF_CFG_FILE"
        return 0 ;;
    esac
  fi
  _nf_edit_print_info "$nf_key" "$nf_lbl" set "$*"
  echo "Set Neofetch $nf_lbl -> $* in $NF_CFG_FILE (run 'neofetch $mod auto' to restore)"
}

nf_gallery() {
  _nf_ensure_config
  local mode="builtin"
  local logos=() builtin_orig=() custom_orig=() orig=()
  local page=1 per_page=15 total=0 filter="${1:-}"
  local name="" start=0 end=0 idx=0 cursor=0
  local cur_active="" toast="" own_alt=0
  local real_nf=""
  real_nf=$(_find_real_bin neofetch 2>/dev/null || true)

  while IFS= read -r name; do
    [ -n "$name" ] && builtin_orig+=("$name")
  done < <(list_builtin_logos)
  while IFS= read -r name; do
    if [ -n "$name" ] && ! is_video_ext "$LOGOS_DIR/$name"; then
      custom_orig+=("$name")
    fi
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
    [ ${#logos[@]} -eq 0 ] && { logos=("${orig[@]}"); filter=""; }
  fi
  total=${#logos[@]}

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  cur_active=$(_nf_get_var ascii_distro "auto")

  while true; do
    _cursor_hide
    local total_pages=$(( (total + per_page - 1) / per_page ))
    [ "$total_pages" -lt 1 ] && total_pages=1
    [ "$page" -gt "$total_pages" ] && page="$total_pages"
    [ "$page" -lt 1 ] && page=1
    start=$(( (page - 1) * per_page ))
    end=$(( start + per_page - 1 ))
    [ "$end" -ge "$total" ] && end=$(( total - 1 ))
    local page_len=$(( end - start + 1 ))
    [ "$cursor" -ge "$page_len" ] && cursor=$(( page_len - 1 ))
    [ "$cursor" -lt 0 ] && cursor=0

    local src_lbl="Distro"
    [ "$mode" = "custom" ] && src_lbl="Custom"

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Neofetch Logo Gallery ${C_DIM}[${src_lbl}] (${page}/${total_pages})${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _frame_add "  ${C_DIM}Active ascii_distro: ${C_GREEN_B}${cur_active}${C_RST}"
    [ -n "$filter" ] && _frame_add "  ${C_DIM}Filter: ${C_YELLOW_B}${filter}${C_RST} ${C_DIM}(${total} matches)${C_RST}"
    local row=0
    for ((i=start; i<=end; i++)); do
      local mark=" "
      [ "${logos[$i]}" = "$cur_active" ] && mark="${C_GREEN_B}*${C_RST}"
      _hit_add "$_FRAME_ROW" 1 "$TUI_W" "row:${row}"
      if [ "$row" -eq "$cursor" ]; then
        _f_gpad "${C_SEL_BG}${C_CYAN_B}▸${C_RST}${C_SEL_BG}${mark}${C_WHITE}${C_BOLD}${logos[$i]}${C_RST}"
      else
        _f_gpad " ${mark}${logos[$i]}"
      fi
      row=$((row + 1))
    done
    local pad_rows=$(( per_page - page_len ))
    for ((j=0; j<pad_rows; j++)); do
      _frame_add "${C_CYAN_B}║${C_RST}                                                         ${C_CYAN_B}║${C_RST}"
    done
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Preview  [Wheel/↑↓] Move  [a] Apply  [Tab] Custom  [/] Search  [x] Rand  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    if [ "$_KEY" = "MOUSE_CLICK" ]; then
      if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
        case "$_HIT_MATCH" in
          row:*) cursor="${_HIT_MATCH#row:}"; _KEY="ENTER" ;;
        esac
      else
        continue
      fi
    fi
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)
        if [ "$cursor" -gt 0 ]; then
          cursor=$((cursor - 1))
        elif [ "$page" -gt 1 ]; then
          page=$((page - 1)); cursor=$((per_page - 1))
        fi
        continue ;;
      DOWN|j|J|WHEEL_DOWN)
        if [ "$cursor" -lt $((page_len - 1)) ]; then
          cursor=$((cursor + 1))
        elif [ "$page" -lt "$total_pages" ]; then
          page=$((page + 1)); cursor=0
        fi
        continue ;;
      RIGHT|n|N|PGDN) [ "$page" -lt "$total_pages" ] && { page=$((page + 1)); cursor=0; }; continue ;;
      LEFT|p|P|PGUP) [ "$page" -gt 1 ] && { page=$((page - 1)); cursor=0; }; continue ;;
      MOUSE_RIGHT) break ;;
      TAB)
        if [ "$mode" = "builtin" ]; then
          [ ${#custom_orig[@]} -gt 0 ] && { mode="custom"; orig=("${custom_orig[@]}"); } || toast="No custom files in $LOGOS_DIR"
        else
          mode="builtin"; orig=("${builtin_orig[@]}")
        fi
        filter=""; logos=("${orig[@]}"); total=${#logos[@]}; page=1; cursor=0; continue ;;
      "/")
        _cursor_show
        local q=""
        read -r -p "$(echo -e "${C_CYAN_B}/${C_RST} Search logos (empty clears): ")" q </dev/tty
        filter="$q"
        if [ -z "$filter" ]; then
          logos=("${orig[@]}")
        else
          logos=()
          shopt -s nocasematch
          for name in "${orig[@]}"; do
            [[ "$name" == *"$filter"* ]] && logos+=("$name")
          done
          shopt -u nocasematch
          [ ${#logos[@]} -eq 0 ] && { logos=("${orig[@]}"); filter=""; toast="No matches for '$q'"; }
        fi
        total=${#logos[@]}; page=1; cursor=0; printf '\033[2J\033[H'; continue ;;
      a|A)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          _nf_set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
          cur_active="${logos[$idx]}"
          toast="Applied '${logos[$idx]}' to ~/.config/neofetch/config.conf!"
        fi
        continue ;;
      x|X)
        if [ "$total" -gt 0 ]; then
          idx=$(( total > 0 ? RANDOM % total : 0 ))
          page=$(( (idx / per_page) + 1 ))
          cursor=$(( idx % per_page ))
        fi
        continue ;;
      ENTER|SPACE)
        idx=$(( start + cursor ))
        if [ "$idx" -ge 0 ] && [ "$idx" -lt "$total" ]; then
          while true; do
            _cursor_show
            printf '\033[2J\033[H'
            in_kitty && printf '\033_Ga=d,d=A\033\\' || true
            echo -e "\n  ${C_CYAN}╭${_TUI_BAR_S}╮${C_RST}"
            echo -e "  ${C_CYAN}│${C_RST} ${C_BOLD}Neofetch Preview ($((idx + 1))/${total}):${C_RST} ${C_CYAN_B}${logos[$idx]}${C_RST}"
            echo -e "  ${C_CYAN}╰${_TUI_BAR_S}╯${C_RST}\n"
            if [ -n "$real_nf" ]; then
              if [ "$mode" = "custom" ]; then
                "$real_nf" --source "$LOGOS_DIR/${logos[$idx]}" 2>&1 || true
              else
                "$real_nf" --ascii_distro "${logos[$idx]}" 2>&1 || true
              fi
            else
              if [ "$mode" = "custom" ]; then
                fastfetch --config "$CONFIG_FILE" --logo-type file --logo "$LOGOS_DIR/${logos[$idx]}" --pipe false 2>&1 || true
              else
                fastfetch --config "$CONFIG_FILE" --logo-type builtin --logo "${logos[$idx]}" --pipe false 2>&1 || true
              fi
            fi
            echo -e "\n  ${C_DIM}${_TUI_BAR_S}${C_RST}"
            echo -e "  ${C_DIM}[y/Enter] Apply to neofetch  [←/→] Prev/Next  [x] Random  [q/Esc] Gallery${C_RST}"
            echo -n "$(echo -e "${C_CYAN_B}▸${C_RST} ")"
            _read_key
            case "$_KEY" in
              y|Y|ENTER)
                _nf_set_logo "${logos[$idx]}" >/dev/null 2>&1 || true
                cur_active="${logos[$idx]}"
                toast="Applied '${logos[$idx]}' to ~/.config/neofetch/config.conf!"
                break ;;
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
              q|Q|ESC|*) break ;;
            esac
          done
          printf '\033[2J\033[H'
        fi ;;
      q|Q|ESC) break ;;
    esac
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

tui_neofetch() {
  _nf_ensure_config
  local own_alt=0 sel=0 count=9 dirty=1 toast=""
  local real_nf="" nf_distro="" nf_be="" nf_src="" nf_sep="" nf_blk=""
  real_nf=$(_find_real_bin neofetch 2>/dev/null || true)

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  while true; do
    _cursor_hide
    if [ "$dirty" -eq 1 ]; then
      nf_distro=$(_nf_get_var ascii_distro "auto")
      nf_be=$(_nf_get_var image_backend "ascii")
      nf_src=$(_nf_get_var image_source "auto")
      nf_sep=$(_nf_get_var separator ":")
      nf_blk=$(_nf_get_var color_blocks "on")
      dirty=0
    fi

    _frame_begin
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}Neofetch Config Manager  ${C_DIM}(~/.config/neofetch)${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    if [ -n "$real_nf" ]; then
      _frame_add "  ${C_DIM}Binary: ${C_GREEN_B}${real_nf}${C_RST}"
    else
      _frame_add "  ${C_DIM}Binary: ${C_YELLOW_B}not installed${C_RST} ${C_DIM}('neofetch' falls back to fastfetch)${C_RST}"
    fi
    _frame_add "  ${C_DIM}Distro: ${C_WHITE}${nf_distro}${C_RST}  ${C_DIM}backend:${nf_be} sep:'${nf_sep}' blocks:${nf_blk}${C_RST}"
    _frame_add ""
    _f_item 0 "$sel" "1" "Neofetch Logo Gallery (browse, preview & apply)" 3
    _f_item 1 "$sel" "2" "Set Logo / Distro / Image / auto / off"
    _f_item 2 "$sel" "3" "Quick-edit module text (e.g. cpu \"butt\", os \"MyOS\")"
    _f_item 3 "$sel" "4" "Toggle modules in print_info()"
    _f_item 4 "$sel" "5" "Display & Backend (backend, separator, bold, blocks)"
    _f_item 5 "$sel" "6" "Preview neofetch now" 2
    _f_item 6 "$sel" "7" "Import ~/.config/neofetch/config.conf into Fastfetch (ff)"
    _f_item 7 "$sel" "8" "Edit config.conf in \$EDITOR / Undo / Reset"
    _f_item 8 "$sel" "9" "Exit" 1
    _frame_add ""
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Select  [Wheel/↑↓] Move  [1-9/q] Shortcut${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local act=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G) sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            item:*) sel="${_HIT_MATCH#item:}"; act=$((sel + 1)) ;;
          esac
        else
          continue
        fi ;;
      MOUSE_RIGHT|ESC) break ;;
      ENTER) act=$((sel + 1)) ;;
      1|2|3|4|5|6|7|8|9|q|Q) act="$_KEY" ;;
      *) continue ;;
    esac

    case "$act" in
      1) nf_gallery; dirty=1; printf '\033[2J\033[H' ;;
      2)
        _cursor_show
        local nlogo=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Distro name, file path, 'auto', or 'off': ")" nlogo </dev/tty
        [ -n "$nlogo" ] && { _nf_set_logo "$nlogo" || true; dirty=1; _tui_pause; }
        printf '\033[2J\033[H' ;;
      3)
        _cursor_show
        echo "Examples: 'cpu butt', 'os MyOS 95', 'gpu RTX 9090', 'cpu auto', 'gpu off'"
        local qin="" qm="" qv=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Module and value: ")" qin </dev/tty
        if [ -n "$qin" ]; then
          qm="${qin%% *}"
          if [[ "$qin" == *" "* ]]; then
            qv="${qin#* }"
            _nf_quick_module "$qm" "$qv" || true
          else
            _nf_quick_module "$qm" || true
          fi
          dirty=1; _tui_pause
        fi
        printf '\033[2J\033[H' ;;
      4)
        _cursor_show
        echo "Toggle a module on or off in print_info():"
        echo "  Modules: os, host, kernel, uptime, packages, shell, display, de, wm, theme, icons, terminal, cpu, gpu, memory, disk, battery, song, localip, publicip, users, locale"
        local tm="" tact=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Module name (e.g. battery): ")" tm </dev/tty
        if [ -n "$tm" ]; then
          read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Action (on / off / auto): ")" tact </dev/tty
          [ -n "$tact" ] && { _nf_quick_module "$tm" "$tact" || true; dirty=1; _tui_pause; }
        fi
        printf '\033[2J\033[H' ;;
      5)
        _cursor_show
        echo "  1) image_backend (ascii, kitty, chafa, off) [current: ${nf_be}]"
        echo "  2) separator [current: '${nf_sep}']"
        echo "  3) Toggle color_blocks [current: ${nf_blk}]"
        echo "  4) Toggle ascii_bold [current: $(_nf_get_var ascii_bold on)]"
        echo "  5) Toggle underline_enabled [current: $(_nf_get_var underline_enabled on)]"
        local dch="" dval=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-5: ")" dch </dev/tty
        case "$dch" in
          1) read -r -p "image_backend (ascii/kitty/chafa/off): " dval </dev/tty; [ -n "$dval" ] && { _nf_set_var image_backend "$dval"; toast="Set image_backend=$dval"; dirty=1; } ;;
          2) read -r -p "separator (e.g. '->' or ':'): " dval </dev/tty; [ -n "$dval" ] && { _nf_set_var separator "$dval"; toast="Set separator=$dval"; dirty=1; } ;;
          3) [ "$nf_blk" = "on" ] && { _nf_set_var color_blocks off; toast="color_blocks=off"; } || { _nf_set_var color_blocks on; toast="color_blocks=on"; }; dirty=1 ;;
          4) [ "$(_nf_get_var ascii_bold on)" = "on" ] && { _nf_set_var ascii_bold off; toast="ascii_bold=off"; } || { _nf_set_var ascii_bold on; toast="ascii_bold=on"; }; dirty=1 ;;
          5) [ "$(_nf_get_var underline_enabled on)" = "on" ] && { _nf_set_var underline_enabled off; toast="underline_enabled=off"; } || { _nf_set_var underline_enabled on; toast="underline_enabled=on"; }; dirty=1 ;;
        esac
        printf '\033[2J\033[H' ;;
      6)
        _cursor_show
        printf '\033[2J\033[H'
        if [ -n "$real_nf" ]; then
          "$real_nf" || true
        else
          run_fetch_style neofetch || true
        fi
        echo ""; _tui_pause; printf '\033[2J\033[H' ;;
      7)
        _cursor_show
        import_neofetch_config "$NF_CFG_FILE" || true
        _tui_pause; printf '\033[2J\033[H' ;;
      8)
        _cursor_show
        echo "  1) Edit $NF_CFG_FILE in \$EDITOR"
        echo "  2) Undo last edit to $NF_CFG_FILE"
        echo "  3) Reset $NF_CFG_FILE to defaults (keeps backup)"
        local ech=""
        read -r -p "$(echo -e "${C_CYAN_B}▸${C_RST} Pick 1-3: ")" ech </dev/tty
        case "$ech" in
          1) _nf_save_undo; "${VISUAL:-${EDITOR:-nano}}" "$NF_CFG_FILE" </dev/tty || true; dirty=1 ;;
          2) [ -f "$NF_UNDO_FILE" ] && { cp -f "$NF_UNDO_FILE" "$NF_CFG_FILE"; toast="Undid last neofetch config change"; dirty=1; } || toast="Nothing to undo" ;;
          3) cp -f "$NF_CFG_FILE" "$NF_CFG_DIR/config.conf.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true; _nf_write_default_config; toast="Reset neofetch config.conf"; dirty=1 ;;
        esac
        printf '\033[2J\033[H' ;;
      9|q|Q) break ;;
    esac
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

import_neofetch_config() {
  local src=""
  src=$(_expand_path "${1:-$NF_CFG_FILE}")
  if [ ! -f "$src" ]; then
    echo "Neofetch config not found at: $src"
    echo "Pass a custom path with: ff neofetch import /path/to/config.conf"
    return 1
  fi

  backup_config "pre-neofetch-import-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true

  local mods_json="" sep="" ascii_d="" img_src="" img_be=""
  local line="" in_print=0 key="" mapped="" mod_list=()
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    [ -z "$line" ] && continue
    case "$line" in \#*) continue ;; esac

    case "$line" in
      print_info\(\)*) in_print=1; continue ;;
      "}") [ "$in_print" -eq 1 ] && in_print=0; continue ;;
    esac

    if [ "$in_print" -eq 1 ]; then
      case "$line" in
        info\ *)
          key=$(printf '%s' "$line" | awk '{print $NF}' | tr -d "\"'")
          mapped=""
          case "$key" in
            title) mapped="title" ;;
            underline) mapped="separator" ;;
            os|distro) mapped="os" ;;
            model|host) mapped="host" ;;
            kernel) mapped="kernel" ;;
            uptime) mapped="uptime" ;;
            packages) mapped="packages" ;;
            shell) mapped="shell" ;;
            resolution) mapped="display" ;;
            de) mapped="de" ;;
            wm) mapped="wm" ;;
            wm_theme) mapped="wmtheme" ;;
            theme) mapped="theme" ;;
            icons) mapped="icons" ;;
            term) mapped="terminal" ;;
            term_font) mapped="terminalfont" ;;
            cpu) mapped="cpu" ;;
            gpu) mapped="gpu" ;;
            memory) mapped="memory" ;;
            disk) mapped="disk" ;;
            battery) mapped="battery" ;;
            song) mapped="player" ;;
            local_ip) mapped="localip" ;;
            public_ip) mapped="publicip" ;;
            users) mapped="users" ;;
            locale) mapped="locale" ;;
            cols) mapped="colors" ;;
          esac
          [ -n "$mapped" ] && mod_list+=("$mapped") ;;
        cols*) mod_list+=("break" "colors") ;;
      esac
    else
      case "$line" in
        separator=*)
          sep="${line#separator=}"; sep="${sep%%#*}"
          sep="${sep#\"}"; sep="${sep%\"}"; sep="${sep#\'}"; sep="${sep%\'}" ;;
        ascii_distro=*)
          ascii_d="${line#ascii_distro=}"; ascii_d="${ascii_d%%#*}"
          ascii_d=$(printf '%s' "$ascii_d" | tr -d "\"' ") ;;
        image_source=*)
          img_src="${line#image_source=}"; img_src="${img_src%%#*}"
          img_src="${img_src#\"}"; img_src="${img_src%\"}"; img_src="${img_src#\'}"; img_src="${img_src%\'}" ;;
        image_backend=*)
          img_be="${line#image_backend=}"; img_be="${img_be%%#*}"
          img_be=$(printf '%s' "$img_be" | tr -d "\"' ") ;;
      esac
    fi
  done < "$src"

  local imported=0
  if [ ${#mod_list[@]} -gt 0 ]; then
    mods_json=$(printf '%s\n' "${mod_list[@]}" | jq -R . | jq -s '
      map(
        if . == "os" then {type: "os", keyIcon: "\uf17c"}
        elif . == "disk" then {type: "disk", folders: "/"}
        else .
        end
      )
    ')
    if [ -n "$mods_json" ]; then
      _SKIP_UNDO=1
      jq_apply --argjson m "$mods_json" '.modules = $m'
      _SKIP_UNDO=0
      echo "Imported ${#mod_list[@]} modules from $src"
      imported=1
    fi
  fi

  if [ -n "$sep" ]; then
    _SKIP_UNDO=1
    jq_apply --arg s " $sep " '.display.separator = $s'
    _SKIP_UNDO=0
    echo "Imported separator: '$sep'"
    imported=1
  fi

  if [ -n "$img_src" ] && [ "$img_src" != "auto" ] && [ "$img_src" != "ascii" ] && [ "$img_src" != "wallpaper" ]; then
    local exp_img=""
    exp_img=$(_expand_path "$img_src")
    if [ -f "$exp_img" ]; then
      _SKIP_UNDO=1
      set_logo "$exp_img"
      [ "$img_be" = "kitty" ] && set_kitty on "$exp_img"
      _SKIP_UNDO=0
      imported=1
    fi
  elif [ -n "$ascii_d" ] && [ "$ascii_d" != "auto" ]; then
    _SKIP_UNDO=1
    set_logo "$ascii_d"
    _SKIP_UNDO=0
    imported=1
  fi

  if [ "$imported" -eq 0 ]; then
    echo "No custom modules or logo overrides found in $src (applied neofetch preset instead)."
    apply_preset neofetch
  else
    ok "Neofetch config imported into Fastfetch! Run 'ff' to preview or 'ff undo' to revert."
  fi
}

run_neofetch_compat() {
  local sub="${1:-}"
  case "$sub" in
    help|-h|--help)
      echo "Usage: neofetch <command> [args]   (or: ff neofetch <command> [args])"
      echo "Edits ~/.config/neofetch/config.conf directly (runs real neofetch when installed)."
      echo ""
      echo "  tui|menu                Open the interactive Neofetch Config TUI"
      echo "  gallery|browse [term]   Open the Neofetch Logo Gallery (preview & apply)"
      echo "  logo <name|file|auto|off> Set ascii_distro or image_source in config.conf"
      echo "  <module> \"<text>\"|auto|off|on  Quick-edit print_info() (e.g. neofetch cpu \"butt\")"
      echo "  backend <ascii|kitty|chafa|off> Set image_backend in config.conf"
      echo "  separator <str>         Set separator in config.conf"
      echo "  status                  Show current ~/.config/neofetch/config.conf settings"
      echo "  edit                    Open ~/.config/neofetch/config.conf in \$EDITOR"
      echo "  undo / reset            Undo last edit or reset config.conf to defaults"
      echo "  import [path]           Import ~/.config/neofetch/config.conf into Fastfetch (ff)"
      echo "  apply                   Switch Fastfetch (ff) preset to Neofetch layout"
      echo "  real [args...]          Force-run the system neofetch binary"
      return 0 ;;
    tui|menu|interactive) tui_neofetch; return $? ;;
    gallery|browse|logos) shift; nf_gallery "${1:-}"; return $? ;;
    list-logos) list_builtin_logos | head -n 100; return 0 ;;
    logo) shift; _nf_set_logo "${1:-}"; return $? ;;
    backend|image)
      if [ -n "${2:-}" ]; then
        _nf_set_var image_backend "$2"
        echo "Set Neofetch image_backend=\"$2\" in $NF_CFG_FILE"
      else
        echo "image_backend=$(_nf_get_var image_backend ascii)"
      fi
      return 0 ;;
    separator|sep)
      if [ -n "${2:-}" ]; then
        _nf_set_var separator "$2"
        echo "Set Neofetch separator=\"$2\" in $NF_CFG_FILE"
      else
        echo "separator=$(_nf_get_var separator :)"
      fi
      return 0 ;;
    color|colors)
      if [ -n "${2:-}" ]; then
        shift
        _nf_set_var colors "($*)" raw
        echo "Set Neofetch colors=($*) in $NF_CFG_FILE"
      else
        echo "colors=$(_nf_get_var colors "(distro)")"
      fi
      return 0 ;;
    status)
      _nf_ensure_config
      local rnf=""
      rnf=$(_find_real_bin neofetch 2>/dev/null || echo "not installed")
      echo "neofetch binary: $rnf"
      echo "Config file:     $NF_CFG_FILE"
      echo "ascii_distro:    $(_nf_get_var ascii_distro auto)"
      echo "image_backend:   $(_nf_get_var image_backend ascii)"
      echo "image_source:    $(_nf_get_var image_source auto)"
      echo "separator:       $(_nf_get_var separator :)"
      echo "color_blocks:    $(_nf_get_var color_blocks on)"
      return 0 ;;
    edit)
      _nf_ensure_config; _nf_save_undo
      "${VISUAL:-${EDITOR:-nano}}" "$NF_CFG_FILE"
      return $? ;;
    backup)
      _nf_ensure_config
      local bak="$NF_CFG_DIR/config.conf.bak.$(date +%Y%m%d-%H%M%S)"
      cp -f "$NF_CFG_FILE" "$bak"
      echo "Backed up neofetch config -> $bak"
      return 0 ;;
    undo)
      if [ -f "$NF_UNDO_FILE" ]; then
        cp -f "$NF_UNDO_FILE" "$NF_CFG_FILE"
        echo "Restored previous neofetch config.conf"
      else
        echo "Nothing to undo for neofetch config.conf"
      fi
      return 0 ;;
    reset)
      [ -f "$NF_CFG_FILE" ] && cp -f "$NF_CFG_FILE" "$NF_CFG_DIR/config.conf.bak.$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
      _nf_write_default_config
      echo "Reset ~/.config/neofetch/config.conf to defaults"
      return 0 ;;
    apply|preset)
      apply_preset neofetch
      return $? ;;
    import)
      import_neofetch_config "${2:-}"
      return $? ;;
    real)
      shift
      local real_nf=""
      if real_nf=$(_find_real_bin neofetch 2>/dev/null); then
        exec "$real_nf" "$@"
      else
        echo "No system 'neofetch' binary found."
        return 1
      fi ;;
    os|osname|distro|host|model|kernel|uptime|packages|pkgs|pkg|shell|display|res|resolution|de|wm|wmtheme|wm_theme|theme|icons|terminal|term|terminalfont|termfont|term_font|cpu|gpu|memory|ram|mem|disk|battery|bat|batt|song|music|player|localip|ip|local_ip|publicip|pubip|public_ip|users|locale)
      shift; _nf_quick_module "$sub" "$@"
      return $? ;;
    --compat)
      shift ;;
    *)
      # If real neofetch is installed and caller ran `ff neofetch [flags]`, run real neofetch
      local real_nf=""
      if real_nf=$(_find_real_bin neofetch 2>/dev/null); then
        exec "$real_nf" "$@"
      fi ;;
  esac

  # Fallback when real neofetch isn't installed: translate flags & run fastfetch in Neofetch layout
  local ff_args=() arg=""
  while [ $# -gt 0 ]; do
    arg="$1"; shift
    case "$arg" in
      --off) ff_args+=(--logo none) ;;
      --ascii_distro|--ascii-distro)
        [ $# -gt 0 ] && { ff_args+=(--logo "$1"); shift; } ;;
      --ascii_distro=*|--ascii-distro=*)
        ff_args+=(--logo "${arg#*=}") ;;
      --source)
        [ $# -gt 0 ] && { ff_args+=(--logo "$1"); shift; } ;;
      --source=*)
        ff_args+=(--logo "${arg#*=}") ;;
      --stdout)
        ff_args+=(--logo none --pipe true) ;;
      --kitty)
        ff_args+=(--logo-type kitty-icat) ;;
      --chafa)
        ff_args+=(--chafa) ;;
      --config)
        if [ $# -gt 0 ]; then
          local cpath="$1"; shift
          case "$cpath" in
            *.json|*.jsonc) ff_args+=(--config "$cpath") ;;
            *) echo "Tip: import a Neofetch config.conf permanently with: ff neofetch import \"$cpath\"" >&2 ;;
          esac
        fi ;;
      *)
        ff_args+=("$arg") ;;
    esac
  done

  run_fetch_style neofetch "${ff_args[@]}"
}

# Portable unified diff helper (safe on GNU diff, BSD/macOS diff, and busybox)
_safe_diff() {
  local f1="$1" f2="$2"
  if command -v diff &>/dev/null; then
    if diff --color=auto -u /dev/null /dev/null >/dev/null 2>&1; then
      diff --color=auto -u "$f1" "$f2" || true
    else
      diff -u "$f1" "$f2" || true
    fi
  else
    echo "diff not found - install diffutils to see a proper diff"
    echo "--- $f1"
    cat "$f1"
    echo ""
    echo "+++ $f2"
    cat "$f2"
  fi
}

