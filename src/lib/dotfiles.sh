# ── Clean Dotfiles Export Helper ───────────────────────────────
manage_dotfiles() {
  local sub="${1:-export}" dest="${2:-$HOME/dotfiles/fastfetch}"
  case "$sub" in
    export|sync)
      dest=$(_expand_path "$dest")
      mkdir -p "$dest/logos"
      if strip_jsonc "$CONFIG_FILE" | jq '.' > "$dest/config.jsonc" 2>/dev/null; then
        :
      else
        cp -f "$CONFIG_FILE" "$dest/config.jsonc"
      fi
      local copied=0
      shopt -s nullglob
      for f in "$LOGOS_DIR"/*; do
        [ -f "$f" ] || continue
        local sz=""
        sz=$(stat -c %s "$f" 2>/dev/null || stat -f %z "$f" 2>/dev/null || echo 0)
        # Keep dotfiles lean: skip huge >5MB video files automatically
        if [ "$sz" -le 5242880 ]; then
          cp -f "$f" "$dest/logos/" 2>/dev/null && copied=$((copied + 1))
        fi
      done
      shopt -u nullglob
      # Animations are plain text, so they always travel with dotfiles.
      local acopied=0 afile="" aname=""
      if [ -d "$ANIMS_DIR" ]; then
        shopt -s nullglob
        for afile in "$ANIMS_DIR"/*/*; do
          [ -f "$afile" ] || continue
          aname="${afile#"$ANIMS_DIR"/}"
          aname="${aname%%/*}"
          mkdir -p "$dest/anims/$aname" 2>/dev/null || continue
          cp -f "$afile" "$dest/anims/$aname/" 2>/dev/null && acopied=$((acopied + 1))
        done
        shopt -u nullglob
      fi
      [ -s "$ACTIVE_ANIM_FILE" ] && cp -f "$ACTIVE_ANIM_FILE" "$dest/.active_anim" 2>/dev/null || true
      ok "Exported clean config.jsonc + ${copied} logo asset(s) + ${acopied} animation frame(s) -> $dest"
      echo "  Restore on any machine: cp -r \"$dest\"/* ~/.config/fastfetch/" ;;
    *)
      echo "Usage: fastfetch-config dotfiles export [dir]"
      return 1 ;;
  esac
}

