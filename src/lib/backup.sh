# ── Backup / Restore ─────────────────────────────────────────
backup_config() {
  local name="${1:-}"
  [ -f "$CONFIG_FILE" ] || { err "No config file found at $CONFIG_FILE"; return 1; }
  mkdir -p "$BACKUP_DIR"
  if [ -z "$name" ]; then
    name="backup-$(date +%Y%m%d-%H%M%S)"
  else
    name=$(_safe_slug "$name") || { err "Invalid backup name"; return 1; }
  fi
  local dest="$BACKUP_DIR/$name.jsonc"
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Would save backup: $dest"
    return 0
  fi
  if [ -f "$dest" ]; then
    echo -n "Backup '$name' already exists. Overwrite? (y/N): "
    local ans=""
    read -r ans </dev/tty 2>/dev/null || { echo "Non-interactive shell - aborting"; return 0; }
    [ "$ans" != "y" ] && [ "$ans" != "Y" ] && { echo "Canceled"; return 0; }
  fi
  cp "$CONFIG_FILE" "$dest"
  echo "Backup saved: $dest"
}

# Memoised so one run pays for at most one `stat` per file.
_FF_SIG_CACHE=""
_FF_SIG_CACHE_FILE=""
_file_sig() {
  local f="${1:-}" out=""
  if [ -n "$_FF_SIG_CACHE" ] && [ "$_FF_SIG_CACHE_FILE" = "$f" ]; then
    printf '%s' "$_FF_SIG_CACHE"
    return 0
  fi
  if [ ! -e "$f" ]; then
    out="0:0"
  else
    out=$(stat -c '%Y:%s' "$f" 2>/dev/null || stat -f '%m:%z' "$f" 2>/dev/null || echo "0:0")
  fi
  _FF_SIG_CACHE="$out"
  _FF_SIG_CACHE_FILE="$f"
  printf '%s' "$out"
}
stat_mtime() {
  stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0
}
stat_mtime_str() {
  local s=""
  s=$(stat -c "%y" "$1" 2>/dev/null) && { echo "${s%%.*}"; return 0; }
  stat -f "%Sm" "$1" 2>/dev/null || echo "unknown"
}

list_backups() {
  mkdir -p "$BACKUP_DIR"
  shopt -s nullglob; local files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
  [ ${#files[@]} -eq 0 ] && { echo "No backups found in $BACKUP_DIR"; return 0; }
  echo "Available backups:"
  local idx=1
  for f in "${files[@]}"; do
    local bname; bname=$(basename "$f" .jsonc)
    local bdate; bdate=$(stat_mtime_str "$f")
    printf "  %2d) %-32s (%s)\n" "$idx" "$bname" "$bdate"
    idx=$((idx + 1))
  done
}

restore_config() {
  local name="${1:-}"
  [ -z "$name" ] && { err "No backup name specified"; return 1; }
  name=$(_safe_slug "$name") || { err "Invalid backup name"; return 1; }
  local src="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$src" ] && { err "Backup '$name' not found (use 'ff backup list' to see available backups)"; return 1; }
  if ! jq_read empty "$src" >/dev/null 2>&1; then
    err "Backup '$name' contains invalid JSON/JSONC - aborting restore"
    return 1
  fi
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Would restore backup '$name' -> $CONFIG_FILE:"
    diff -u "$CONFIG_FILE" "$src" 2>/dev/null || true
    return 0
  fi
  _push_undo_snapshot
  cp -f "$src" "$CONFIG_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  echo "Restored backup: $name"
}

remove_backup() {
  local name="${1:-}"
  [ -z "$name" ] && { echo "Usage: fastfetch-config backup remove <name>"; return 0; }
  name=$(_safe_slug "$name") || { err "Invalid backup name"; return 1; }
  local file="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$file" ] && { echo "Backup '$name' not found"; return 0; }
  rm "$file"
  echo "Removed backup: $name"
}

clean_backups() {
  local days="${1:-30}"
  mkdir -p "$BACKUP_DIR"
  shopt -s nullglob; local files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
  [ ${#files[@]} -eq 0 ] && { echo "No backups to clean"; return 0; }
  local now; now=$(date +%s)
  local cutoff=$(( now - days * 86400 ))
  local removed=0
  for f in "${files[@]}"; do
    local mtime; mtime=$(stat_mtime "$f")
    if [ "$mtime" -gt 0 ] && [ "$mtime" -lt "$cutoff" ]; then
      rm "$f"
      removed=$((removed + 1))
    fi
  done
  [ "$removed" -gt 0 ] && echo "Cleaned $removed backup(s) older than $days days" || echo "No backups older than $days days"
}

diff_config() {
  local name="${1:-}"
  if [ -z "$name" ]; then
    local last
    mkdir -p "$BACKUP_DIR"
    shopt -s nullglob; local files=("$BACKUP_DIR"/*.jsonc); shopt -u nullglob
    [ ${#files[@]} -eq 0 ] && { echo "No backups available for diff"; return 0; }
    last="${files[${#files[@]}-1]}"
    name=$(basename "$last" .jsonc)
  else
    name=$(_safe_slug "$name") || { err "Invalid backup name"; return 1; }
  fi
  local src="$BACKUP_DIR/$name.jsonc"
  [ ! -f "$src" ] && { echo "Backup '$name' not found"; return 0; }
  _safe_diff "$src" "$CONFIG_FILE"
}

