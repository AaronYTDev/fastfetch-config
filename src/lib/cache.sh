# ── Media & Cache Disk Usage Manager ───────────────────────────
manage_cache() {
  local sub="${1:-status}"
  local yt_cache="$CONFIG_DIR/.yt_cache"
  _dir_kb() {
    [ -e "$1" ] || { echo 0; return 0; }
    du -sk "$1" 2>/dev/null | awk '{print $1}' || echo 0
  }
  _fmt_kb() {
    local kb="${1:-0}"
    if [ "$kb" -ge 1024 ]; then
      awk -v k="$kb" 'BEGIN{printf "%.1f MB", k/1024}'
    else
      printf "%d KB" "$kb"
    fi
  }
  case "$sub" in
    status|""|info)
      local k_logos=0 k_yt=0 k_bak=0 k_hist=0 k_tmp=0 k_anims=0
      k_logos=$(_dir_kb "$LOGOS_DIR")
      k_anims=$(_dir_kb "$ANIMS_DIR")
      k_yt=$(_dir_kb "$yt_cache")
      k_bak=$(_dir_kb "$BACKUP_DIR")
      k_hist=$(( $(_dir_kb "$HISTORY_DIR") + $(_dir_kb "$REDO_DIR") ))
      for f in "$LOGOS_CACHE" "$FIT_CACHE" "$SCALED_CACHE" "$SCALED_META" "$FAST_META"; do
        [ -f "$f" ] && k_tmp=$(( k_tmp + $(_dir_kb "$f") ))
      done
      local total=$(( k_logos + k_anims + k_yt + k_bak + k_hist + k_tmp ))
      echo -e "${C_CYAN_B}${C_BOLD}Fastfetch Cache & Storage Overview${C_RST}"
      printf "  %-22s %s\n" "Custom Logos & Media:" "$(_fmt_kb "$k_logos")"
      printf "  %-22s %s\n" "Animations:" "$(_fmt_kb "$k_anims")"
      printf "  %-22s %s\n" "YouTube/Media Cache:" "$(_fmt_kb "$k_yt")"
      printf "  %-22s %s\n" "Config Backups:" "$(_fmt_kb "$k_bak")"
      printf "  %-22s %s\n" "Undo/Redo History:" "$(_fmt_kb "$k_hist")"
      printf "  %-22s %s\n" "Runtime Fit Caches:" "$(_fmt_kb "$k_tmp")"
      printf "  %-22s %s\n" "Total:" "$(_fmt_kb "$total")"
      echo ""
      echo "Run 'ff cache prune' to safely clear temporary caches, thumbnails & old backups." ;;
    prune|clean|clear)
      rm -f "$LOGOS_CACHE" "$FIT_CACHE" "$SCALED_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
      rm -rf "$yt_cache" 2>/dev/null || true
      clean_backups 30 >/dev/null 2>&1 || true
      ok "Pruned runtime caches, YouTube temp cache, and backups older than 30 days (logos, animations & config preserved)" ;;
    *)
      echo "Usage: fastfetch-config cache <status|prune>"
      return 1 ;;
  esac
}

