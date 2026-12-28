# ── Quick stats ────────────────────────────────────────────────
show_stats() {
  echo -e "${C_BORDER}╭────────────────────────────────────────────────────────╮${C_RST}"
  echo -e "${C_BORDER}│${C_RST}  ${C_ACC_B}${C_BOLD}System & Config Overview${C_RST}                              ${C_BORDER}│${C_RST}"
  echo -e "${C_BORDER}╰────────────────────────────────────────────────────────╯${C_RST}"
  if command -v fastfetch &>/dev/null; then
    fastfetch --logo-type none --pipe 2>/dev/null | head -12 || echo "  (fastfetch unavailable)"
  fi
  echo
  echo -e "${C_ACC_B}${C_BOLD}Config Summary:${C_RST}"
  _print_config_summary
}

# ── Search config ──────────────────────────────────────────────
search_config() {
  local term="${1:-}"
  [ -z "$term" ] && { echo "Usage: fastfetch-config search <term>"; return 0; }
  local found=0 exact_m="" fuzzy_m=""
  local -a mods_all=()
  while IFS= read -r mod; do
    [ -n "$mod" ] && mods_all+=("$mod")
  done < <(list_modules)

  shopt -s nocasematch
  if [ "${#mods_all[@]}" -gt 0 ]; then
    for mod in "${mods_all[@]}"; do
      [[ "$mod" == *"$term"* ]] && exact_m+="${mod}"$'\n'
    done
  fi
  shopt -u nocasematch

  if [ -n "$exact_m" ]; then
    echo -e "${C_BOLD}Matching active modules:${C_RST}"
    while IFS= read -r mod; do
      [ -n "$mod" ] && echo "  $mod"
    done <<< "$exact_m"
    found=1
  elif [ "${#mods_all[@]}" -gt 0 ]; then
    fuzzy_m=$(printf '%s\n' "${mods_all[@]}" | _fuzzy_rank "$term" 12 1 2>/dev/null || true)
    if [ -n "$fuzzy_m" ]; then
      echo -e "${C_BOLD}Fuzzy-matching active modules:${C_RST}"
      while IFS= read -r mod; do
        [ -n "$mod" ] && echo "  $mod"
      done <<< "$fuzzy_m"
      found=1
    fi
  fi

  local cols exact_c="" fuzzy_c=""
  cols=$(get_colors 2>/dev/null || true)
  if [ -n "$cols" ]; then
    shopt -s nocasematch
    while IFS= read -r c; do
      [[ "$c" == *"$term"* ]] && exact_c+="${c}"$'\n'
    done <<< "$cols"
    shopt -u nocasematch
    if [ -n "$exact_c" ]; then
      echo -e "${C_BOLD}Matching logo colors:${C_RST}"
      while IFS= read -r c; do
        [ -n "$c" ] && echo "  $c"
      done <<< "$exact_c"
      found=1
    else
      fuzzy_c=$(printf '%s\n' "$cols" | _fuzzy_rank "$term" 8 1 2>/dev/null || true)
      if [ -n "$fuzzy_c" ]; then
        echo -e "${C_BOLD}Fuzzy-matching logo colors:${C_RST}"
        while IFS= read -r c; do
          [ -n "$c" ] && echo "  $c"
        done <<< "$fuzzy_c"
        found=1
      fi
    fi
  fi

  local known_c=""
  known_c=$(printf '%s\n' "${COLOR_NAMES[@]+"${COLOR_NAMES[@]}"}" | _fuzzy_rank "$term" 10 1 2>/dev/null || true)
  if [ -n "$known_c" ]; then
    echo -e "${C_BOLD}Matching color palette names:${C_RST}"
    while IFS= read -r c; do
      [ -n "$c" ] && echo -e "  $(_hex_swatch "$c") $c"
    done <<< "$known_c"
    found=1
  fi

  if [ "$found" -eq 0 ]; then
    echo "  No matches found"
  fi
}

# ── Open config in $EDITOR with post-edit validation & auto-revert ─────────
edit_config() {
  local ed="${VISUAL:-${EDITOR:-}}"
  if [ -z "$ed" ]; then
    for cand in nano vim nvim vi; do
      command -v "$cand" &>/dev/null && { ed="$cand"; break; }
    done
  fi
  [ -z "$ed" ] && die "No editor found - set \$EDITOR"
  _push_undo_snapshot
  while true; do
    "$ed" "$CONFIG_FILE"
    if jq_read . "$CONFIG_FILE" >/dev/null 2>&1; then
      rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
      ok "Config saved and validated"
      return 0
    fi
    warn "Invalid JSON/JSONC syntax detected in $CONFIG_FILE!"
    if [ -t 0 ]; then
      local ans=""
      read -r -p "[r] Re-edit, [u] Auto-revert to previous, or [k] Keep anyway? [r/U/k]: " ans </dev/tty 2>/dev/null || ans="u"
      case "$ans" in
        r|R) continue ;;
        k|K) warn "Kept broken config (run 'ff undo' to revert)"; return 1 ;;
        *)   undo_last >/dev/null 2>&1 || true; ok "Auto-reverted to previous valid config"; return 1 ;;
      esac
    else
      undo_last >/dev/null 2>&1 || true
      warn "Non-interactive shell - auto-reverted broken config"
      return 1
    fi
  done
}

