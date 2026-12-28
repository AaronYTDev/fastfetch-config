# Utility & Cleanup
CLEANUP_FILES=()
_CURSOR_HIDDEN=0
_ALT_ACTIVE=0
_MOUSE_ON=0
_TUI_MOUSE_WANT=0
_mouse_on() {
  if [ -t 1 ] && [ "$_MOUSE_ON" -eq 0 ]; then
    printf '\033[?1000h\033[?1006h'
    _MOUSE_ON=1
  fi
}
_mouse_off() {
  if [ "$_MOUSE_ON" -eq 1 ]; then
    printf '\033[?1000l\033[?1006l' >/dev/tty 2>/dev/null || printf '\033[?1000l\033[?1006l'
    _MOUSE_ON=0
  fi
}
_alt_enter() {
  if [ -t 1 ] && [ "$_ALT_ACTIVE" -eq 0 ]; then
    printf '\033[?1049h\033[2J\033[H'
    _ALT_ACTIVE=1
  fi
  _TUI_MOUSE_WANT=1
  _mouse_on
}
_alt_leave() {
  _TUI_MOUSE_WANT=0
  _mouse_off
  if [ "$_ALT_ACTIVE" -eq 1 ]; then
    printf '\033[?1049l' >/dev/tty 2>/dev/null || printf '\033[?1049l'
    _ALT_ACTIVE=0
  fi
}
_cleanup() {
  _TUI_MOUSE_WANT=0
  if [ "$_MOUSE_ON" -eq 1 ]; then
    printf '\033[?1000l\033[?1006l' >/dev/tty 2>/dev/null || true
    _MOUSE_ON=0
  fi
  if [ "$_ALT_ACTIVE" -eq 1 ]; then
    printf '\033[?1049l' >/dev/tty 2>/dev/null || true
    _ALT_ACTIVE=0
  fi
  if [ "$_CURSOR_HIDDEN" -eq 1 ]; then
    printf '\033[?25h' >/dev/tty 2>/dev/null || true
    _CURSOR_HIDDEN=0
  fi
  [ "${#CLEANUP_FILES[@]}" -eq 0 ] && return 0
  # -rf: the list can hold temp folders (ff record) as well as temp files.
  rm -rf "${CLEANUP_FILES[@]}"
  CLEANUP_FILES=()
}
trap _cleanup EXIT
trap 'exit 130' INT TERM
_WINCH=0
trap '_WINCH=1' WINCH

_cursor_hide() {
  if [ -t 1 ] && [ "$_CURSOR_HIDDEN" -eq 0 ]; then
    printf '\033[?25l'
    _CURSOR_HIDDEN=1
  fi
  [ "$_TUI_MOUSE_WANT" -eq 1 ] && _mouse_on
  return 0
}
_cursor_show() {
  _mouse_off
  if [ "$_CURSOR_HIDDEN" -eq 1 ]; then
    printf '\033[?25h'
    _CURSOR_HIDDEN=0
  fi
}

die() { _alt_leave; _cursor_show; echo -e "${C_RED}::${C_RST} $1" >&2; exit 1; }
# Swap in new contents without replacing the file itself, so symlinks (stow,
# chezmoi) and permissions survive.
_overwrite_file() {
  cat "$1" > "$2" && rm -f "$1"
}

need_jq() {
  if ! command -v jq &>/dev/null; then
    if [ -f /etc/NIXOS ]; then
      die "jq is required - run 'ff doctor --fix' or 'nix profile install nixpkgs#jq'"
    fi
    die "jq is required - install it with your package manager"
  fi
}

# Expand ~/ and strip surrounding quotes (for drag-and-drop paths)
_expand_path() {
  local p="${1:-}"
  p="${p#"${p%%[![:space:]]*}"}"
  p="${p%"${p##*[![:space:]]}"}"
  p="${p#\"}" ; p="${p%\"}"
  p="${p#\'}" ; p="${p%\'}"
  case "$p" in
    file://*) p="${p#file://}"; p="${p//%20/ }" ;;
  esac
  case "$p" in
    "~")   p="$HOME" ;;
    "~/"*) p="$HOME/${p#\~/}" ;;
  esac
  printf '%s' "$p"
}

# Safe filename slug validator (strictly rejects path traversal and invalid filenames)
_safe_slug() {
  local raw="${1:-}"
  [ -z "$raw" ] && return 1
  case "$raw" in
    */*|*\\*|*..*|.*) return 1 ;;
  esac
  [[ "$raw" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || return 1
  printf '%s' "$raw"
}

# JSONC Comment & Trailing-Comma Stripper (preserves URLs/strings)
strip_jsonc() {
  awk '
    BEGIN { in_str=0; in_block=0; buf="" }
    {
      line = $0; out = ""; n = length(line); i = 1
      while (i <= n) {
        c = substr(line, i, 1)
        nx = (i < n) ? substr(line, i + 1, 1) : ""
        if (in_block) {
          if (c == "*" && nx == "/") { in_block = 0; i += 2; continue }
          i++; continue
        }
        if (in_str) {
          out = out c
          if (c == "\\" && i < n) { out = out nx; i += 2; continue }
          if (c == "\"") { in_str = 0 }
          i++; continue
        }
        if (c == "\"") { in_str = 1; out = out c; i++; continue }
        if (c == "/" && nx == "/") { break }
        if (c == "/" && nx == "*") { in_block = 1; i += 2; continue }
        out = out c; i++
      }
      buf = buf out "\n"
    }
    END {
      # Second pass: drop trailing commas before } or ] outside quoted strings
      res = ""; s = 0; len = length(buf); i = 1
      while (i <= len) {
        c = substr(buf, i, 1)
        if (s) {
          res = res c
          if (c == "\\" && i < len) { res = res substr(buf, i + 1, 1); i += 2; continue }
          if (c == "\"") { s = 0 }
          i++; continue
        }
        if (c == "\"") { s = 1; res = res c; i++; continue }
        if (c == ",") {
          j = i + 1
          while (j <= len) {
            nc = substr(buf, j, 1)
            if (nc != " " && nc != "\t" && nc != "\r" && nc != "\n") break
            j++
          }
          if (j <= len) {
            nc = substr(buf, j, 1)
            if (nc == "}" || nc == "]") { i++; continue }
          }
        }
        res = res c; i++
      }
      printf "%s", res
    }
  ' "$1"
}

# Safe JSON/JSONC reader for jq
jq_read() {
  local f="${!#}"
  if jq "$@" 2>/dev/null; then
    return 0
  fi
  # Fallback: strip JSONC comments & trailing commas and feed jq via stdin
  local args=("$@")
  unset "args[${#args[@]}-1]"
  strip_jsonc "$f" | jq "${args[@]}"
}

# Push a snapshot onto the 20-step undo history ring (and keep legacy UNDO_FILE synced)
_HISTORY_MAX=20
_push_undo_snapshot() {
  [ -f "$CONFIG_FILE" ] || return 0
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  local stamp=""
  stamp=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo "0")
  local seq=0
  shopt -s nullglob
  local existing=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  seq=$(( ${#existing[@]} + 1 ))
  local snap=""
  printf -v snap '%s/%s-%04d-%d.jsonc' "$HISTORY_DIR" "$stamp" "$seq" "$$"
  cp -f "$CONFIG_FILE" "$snap" 2>/dev/null || true
  rm -f "$REDO_DIR"/*.jsonc 2>/dev/null || true
  # Prune oldest beyond _HISTORY_MAX
  shopt -s nullglob
  local all=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  local total=${#all[@]}
  if [ "$total" -gt "$_HISTORY_MAX" ]; then
    local drop=$(( total - _HISTORY_MAX )) i=0
    for ((i=0; i<drop; i++)); do
      rm -f "${all[$i]}" 2>/dev/null || true
    done
  fi
  return 0
}

_undo_depth() {
  shopt -s nullglob
  local all=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  echo "${#all[@]}"
}

_redo_depth() {
  shopt -s nullglob
  local all=("$REDO_DIR"/*.jsonc)
  shopt -u nullglob
  echo "${#all[@]}"
}

# Atomic jq writer with automatic undo snapshot & empty-file guard
_SKIP_UNDO=0
FF_DRY_RUN=0
# Non-fatal writer: returns 1 on failure so callers can retry or report it.
_jq_apply_raw() {
  mkdir -p "$CONFIG_DIR"
  local tmp
  tmp=$(mktemp "$CONFIG_DIR/.config.XXXXXX")
  CLEANUP_FILES+=("$tmp")
  local ok_json=0
  if jq "$@" "$CONFIG_FILE" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    ok_json=1
  elif strip_jsonc "$CONFIG_FILE" | jq "$@" > "$tmp" 2>/dev/null && [ -s "$tmp" ]; then
    ok_json=1
  fi
  if [ "$ok_json" -eq 1 ]; then
    if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
      echo "[dry-run] Would update $CONFIG_FILE:"
      diff -u "$CONFIG_FILE" "$tmp" 2>/dev/null || true
      rm -f "$tmp"
      return 0
    fi
    if [ "$_SKIP_UNDO" -eq 0 ] && [ -f "$CONFIG_FILE" ]; then
      _push_undo_snapshot
    fi
    mv -f "$tmp" "$CONFIG_FILE"
    _FF_SIG_CACHE=""
    local _who="${FUNCNAME[1]:-cli}"
    [ "$_who" = "jq_apply" ] && _who="${FUNCNAME[2]:-cli}"
    _journal_add "$_who" "${@: -1}"
    rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
    return 0
  fi
  rm -f "$tmp"
  return 1
}
# Fatal writer: keeps the old behaviour for every existing call site.
jq_apply() {
  _jq_apply_raw "$@" && return 0
  die "Failed updating $CONFIG_FILE (invalid JSON/JSONC syntax - run 'ff doctor --fix')"
}
# Build a jq-safe path expression. Odd or numeric segments become ["n"], so
# `ff set .logo.color.1 red` works instead of dying on a jq syntax error.
_jq_path_expr() {
  local raw="${1:-}" seg="" out=""
  local -a parts=()
  [[ "$raw" != .* ]] && raw=".$raw"
  case "$raw" in
    *'['*|*']'*) printf '%s' "$raw"; return 0 ;;
  esac
  raw="${raw#.}"
  IFS='.' read -r -a parts <<< "$raw"
  for seg in "${parts[@]}"; do
    [ -z "$seg" ] && continue
    if [[ "$seg" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      out+=".$seg"
    else
      seg="${seg//\\/\\\\}"
      seg="${seg//\"/\\\"}"
      out+="[\"$seg\"]"
    fi
  done
  [ -z "$out" ] && out="."
  printf '%s' "$out"
}

list_undo_history() {
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  shopt -s nullglob
  local all=("$HISTORY_DIR"/*.jsonc)
  local rfiles=("$REDO_DIR"/*.jsonc)
  shopt -u nullglob
  if [ "${#all[@]}" -eq 0 ]; then
    echo "No undo history recorded yet."
  else
    echo "Undo history (most recent first, ${#all[@]}/${_HISTORY_MAX}):"
    local i=0 step=1
    for ((i=${#all[@]}-1; i>=0; i--)); do
      local f="${all[$i]}"
      local b="${f##*/}"; b="${b%.jsonc}"
      printf '  %2d) %-28s (%s)\n' "$step" "$b" "$(stat_mtime_str "$f")"
      step=$((step + 1))
    done
  fi
  if [ "${#rfiles[@]}" -gt 0 ]; then
    echo "Redo available: ${#rfiles[@]} step(s) (run 'ff redo')"
  fi
}

undo_last() {
  local arg="${1:-}"
  if [ "$arg" = "list" ] || [ "$arg" = "history" ]; then
    list_undo_history
    return 0
  fi
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  shopt -s nullglob
  local all=("$HISTORY_DIR"/*.jsonc)
  shopt -u nullglob
  local steps=1
  if [ -n "$arg" ]; then
    if is_numeric "$arg" && [ "$arg" -ge 1 ]; then
      steps="$arg"
    else
      echo "Usage: ff undo [list|N]"
      return 1
    fi
  fi
  if [ "${#all[@]}" -gt 0 ]; then
    [ "$steps" -gt "${#all[@]}" ] && steps="${#all[@]}"
    local target_idx=$(( ${#all[@]} - steps ))
    local target="${all[$target_idx]}"
    if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
      echo "[dry-run] Would undo $steps step(s):"
      diff -u "$CONFIG_FILE" "$target" || true
      return 0
    fi
    local stamp=""
    stamp=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo "0")
    local rsnap=""
    printf -v rsnap '%s/%s-%04d-%d.jsonc' "$REDO_DIR" "$stamp" "$(( $(_redo_depth) + 1 ))" "$$"
    [ -f "$CONFIG_FILE" ] && cp -f "$CONFIG_FILE" "$rsnap" 2>/dev/null || true
    cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
    cp -f "$target" "$CONFIG_FILE"
    local k=0
    for ((k=target_idx; k<${#all[@]}; k++)); do
      rm -f "${all[$k]}" 2>/dev/null || true
    done
    rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
    local rem; rem=$(_undo_depth)
    ok "Undid ${steps} step(s) (${rem} remaining; run 'ff redo' to restore)"
    return 0
  fi
  if [ ! -f "$UNDO_FILE" ] || [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "Nothing to undo yet."
    return 0
  fi
  local tmp
  tmp=$(mktemp "$CONFIG_DIR/.undo-swap.XXXXXX")
  CLEANUP_FILES+=("$tmp")
  cp -f "$CONFIG_FILE" "$tmp"
  cp -f "$UNDO_FILE" "$CONFIG_FILE"
  mv -f "$tmp" "$UNDO_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  ok "Undid last config change"
}

redo_last() {
  mkdir -p "$HISTORY_DIR" "$REDO_DIR"
  shopt -s nullglob
  local rfiles=("$REDO_DIR"/*.jsonc)
  shopt -u nullglob
  if [ "${#rfiles[@]}" -eq 0 ]; then
    echo "Nothing to redo."
    return 0
  fi
  local target="${rfiles[${#rfiles[@]}-1]}"
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Would redo:"
    diff -u "$CONFIG_FILE" "$target" || true
    return 0
  fi
  local stamp=""
  stamp=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo "0")
  local hsnap=""
  printf -v hsnap '%s/%s-%04d-%d.jsonc' "$HISTORY_DIR" "$stamp" "$(( $(_undo_depth) + 1 ))" "$$"
  [ -f "$CONFIG_FILE" ] && cp -f "$CONFIG_FILE" "$hsnap" 2>/dev/null || true
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  cp -f "$target" "$CONFIG_FILE"
  rm -f "$target" 2>/dev/null || true
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  ok "Redid config change ($(_redo_depth) redo remaining)"
}

