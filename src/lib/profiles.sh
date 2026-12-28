# ── Named Profiles (save, load, clone, rename, diff, export, delete) ────
manage_profile() {
  local sub="${1:-}" name="${2:-}" arg3="${3:-}"
  mkdir -p "$PROFILES_DIR"
  case "$sub" in
    list|"")
      shopt -s nullglob; local files=("$PROFILES_DIR"/*.jsonc); shopt -u nullglob
      if [ ${#files[@]} -eq 0 ]; then
        echo "No saved profiles in $PROFILES_DIR"
        echo "Save one with: ff profile save <name>"
        return 0
      fi
      echo "Saved profiles (${#files[@]}):"
      for f in "${files[@]}"; do
        local pmods=""
        pmods=$(jq_read -r '(.modules // []) | length' "$f" 2>/dev/null || echo "?")
        printf '  %-24s  (%2s mods, %s)\n' "$(basename "$f" .jsonc)" "$pmods" "$(stat_mtime_str "$f")"
      done ;;
    save|create)
      [ -z "$name" ] && { echo "Usage: fastfetch-config profile save <name>"; return 1; }
      local slug=""
      slug=$(_safe_slug "$name") || { err "Invalid profile name: '$name'"; return 1; }
      cp -f "$CONFIG_FILE" "$PROFILES_DIR/$slug.jsonc"
      ok "Saved profile '$slug'" ;;
    load|use|apply)
      [ -z "$name" ] && { echo "Usage: fastfetch-config profile load <name>"; return 1; }
      local slug=""
      slug=$(_safe_slug "$name") || { err "Invalid profile name: '$name'"; return 1; }
      local src="$PROFILES_DIR/$slug.jsonc"
      [ ! -f "$src" ] && { echo "Profile '$slug' not found"; return 1; }
      _push_undo_snapshot
      cp -f "$src" "$CONFIG_FILE"
      rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
      ok "Loaded profile '$slug'" ;;
    clone|cp|copy)
      [ -z "$name" ] || [ -z "$arg3" ] && { echo "Usage: fastfetch-config profile clone <src> <dest>"; return 1; }
      local s1="" s2=""
      s1=$(_safe_slug "$name") || { err "Invalid source profile name"; return 1; }
      s2=$(_safe_slug "$arg3") || { err "Invalid destination profile name"; return 1; }
      [ ! -f "$PROFILES_DIR/$s1.jsonc" ] && { echo "Profile '$s1' not found"; return 1; }
      cp -f "$PROFILES_DIR/$s1.jsonc" "$PROFILES_DIR/$s2.jsonc"
      ok "Cloned profile '$s1' -> '$s2'" ;;
    rename|mv)
      [ -z "$name" ] || [ -z "$arg3" ] && { echo "Usage: fastfetch-config profile rename <old> <new>"; return 1; }
      local s1="" s2=""
      s1=$(_safe_slug "$name") || { err "Invalid source profile name"; return 1; }
      s2=$(_safe_slug "$arg3") || { err "Invalid new profile name"; return 1; }
      [ ! -f "$PROFILES_DIR/$s1.jsonc" ] && { echo "Profile '$s1' not found"; return 1; }
      mv -f "$PROFILES_DIR/$s1.jsonc" "$PROFILES_DIR/$s2.jsonc"
      ok "Renamed profile '$s1' -> '$s2'" ;;
    diff)
      [ -z "$name" ] && { echo "Usage: fastfetch-config profile diff <name> [other]"; return 1; }
      local s1="" s2="" f1="" f2="$CONFIG_FILE"
      s1=$(_safe_slug "$name") || { err "Invalid profile name"; return 1; }
      f1="$PROFILES_DIR/$s1.jsonc"
      [ ! -f "$f1" ] && { echo "Profile '$s1' not found"; return 1; }
      if [ -n "$arg3" ]; then
        s2=$(_safe_slug "$arg3") || { err "Invalid second profile name"; return 1; }
        f2="$PROFILES_DIR/$s2.jsonc"
        [ ! -f "$f2" ] && { echo "Profile '$s2' not found"; return 1; }
      fi
      _safe_diff "$f1" "$f2" ;;
    export)
      [ -z "$name" ] && { echo "Usage: fastfetch-config profile export <name> [out.ffpack]"; return 1; }
      local s1=""
      s1=$(_safe_slug "$name") || { err "Invalid profile name"; return 1; }
      local src="$PROFILES_DIR/$s1.jsonc"
      [ ! -f "$src" ] && { echo "Profile '$s1' not found"; return 1; }
      local out="${arg3:-${s1}.ffpack}"
      local saved_cfg="$CONFIG_FILE"
      CONFIG_FILE="$src"
      export_config "$out"
      local rc=$?
      CONFIG_FILE="$saved_cfg"
      return "$rc" ;;
    delete|remove|rm)
      [ -z "$name" ] && { echo "Usage: fastfetch-config profile delete <name>"; return 1; }
      local slug=""
      slug=$(_safe_slug "$name") || { err "Invalid profile name: '$name'"; return 1; }
      local src="$PROFILES_DIR/$slug.jsonc"
      [ ! -f "$src" ] && { echo "Profile '$slug' not found"; return 1; }
      rm -f "$src"
      echo "Deleted profile '$slug'" ;;
    *)
      echo "Usage: fastfetch-config profile <list|save|load|clone|rename|diff|export|delete> [name] [arg]" ;;
  esac
}

# Shared concise config summary helper (used by status, stats, and diag)
_print_config_summary() {
  local logo_type="" logo_src="" mod_count="0" os_name=""
  IFS=$'\x1f' read -r logo_type logo_src mod_count os_name < <(jq_read -r '[.logo.type // "auto", (.logo.source // ""), ((.modules // []) | length | tostring), ([.modules[]? | select(type == "object" and (.type == "custom") and ((.key // "" | ascii_downcase) == "os")) | (.format // "")] | first // "")] | map(tostring) | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf 'auto\x1f\x1f0\x1f')
  local img_mode="disabled"
  is_image_type "$logo_type" && img_mode="enabled ($logo_type)"
  echo "  Version:    $VERSION"
  echo "  Config:     $CONFIG_FILE"
  echo "  Logo:       ${logo_src:-auto} ($logo_type)"
  echo "  Image:      $img_mode"
  [ -n "$os_name" ] || os_name=$(get_osname)
  echo "  OS name:    $os_name"
  echo "  Modules:    $mod_count"
  mkdir -p "$BACKUP_DIR" "$PROFILES_DIR"
  shopt -s nullglob
  local baks=("$BACKUP_DIR"/*.jsonc)
  local profs=("$PROFILES_DIR"/*.jsonc)
  shopt -u nullglob
  echo "  Backups:    ${#baks[@]}  |  Profiles: ${#profs[@]}  |  Undo depth: $(_undo_depth)"
}

show_diag() {
  local r=""
  r="$r$(command -v jq &>/dev/null && echo "jq: $(jq --version 2>/dev/null || echo '?')" || echo "jq: NOT FOUND")"
  r="$r\nfastfetch: $(fastfetch --version 2>/dev/null | head -n 1 || echo 'NOT FOUND')"
  r="$r\nBash: ${BASH_VERSION:-?}"
  r="$r\nShell: ${SHELL:-?} / Terminal: ${TERM:-?} (COLORTERM=${COLORTERM:-none})"
  r="$r\nLogos: $LOGOS_DIR ($([ -d "$LOGOS_DIR" ] && echo "$(ls "$LOGOS_DIR" 2>/dev/null | wc -l | tr -d ' ') files" || echo 'MISSING'))"
  local _and=0 _andc=0
  if [ -d "$ANIMS_DIR" ]; then
    shopt -s nullglob
    local -a _adirs=("$ANIMS_DIR"/*)
    shopt -u nullglob
    _andc=${#_adirs[@]}
    _and=0
    local _ad=""
    for _ad in "${_adirs[@]}"; do [ -d "$_ad" ] && _and=$((_and + 1)); done
  fi
  r="$r\nAnimations: $ANIMS_DIR ($_and folder(s))"
  r="$r\nJournal: $([ -s "$JOURNAL_FILE" ] && echo "$(wc -l < "$JOURNAL_FILE" | tr -d ' ') entries" || echo 'empty')"
  r="$r\nLogo cache: $([ -f "$LOGOS_CACHE" ] && echo "warm ($(($(wc -l < "$LOGOS_CACHE" | tr -d ' ') - 1)) logos)" || echo "cold")"
  echo -e "$r"
  if command -v jq &>/dev/null && [ -f "$CONFIG_FILE" ]; then
    echo "Config summary:"
    _print_config_summary
    echo "  Active mods: $(list_modules | tr '\n' ' ')"
  fi
}

