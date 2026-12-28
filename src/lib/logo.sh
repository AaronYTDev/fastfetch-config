# Color resolution
resolve_color() {
  local key; key=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  local v; v=$(color_hex "$key" 2>/dev/null || true)
  v="${v:-$1}"
  [[ "$v" =~ ^[0-9A-Fa-f]{6}$ ]] && v="#$v"
  echo "$v"
}

# What fastfetch itself accepts: hex, its 16 color names (with prefixes such as
# bold_ or light_), or raw ANSI codes such as 38;5;208.
_valid_color() {
  local c="" p=""
  c=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  [[ "$c" =~ ^#([0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$ ]] && return 0
  [[ "$c" =~ ^[0-9]+(\;[0-9]+)*$ ]] && return 0
  for p in reset_ bright_ bold_ dim_ italic_ underline_ blink_ inverse_ hidden_ strike_ light_; do
    c="${c#"$p"}"
  done
  case "$c" in
    black|red|green|yellow|blue|magenta|cyan|white|default) return 0 ;;
  esac
  return 1
}

_check_color() {
  _valid_color "$1" && return 0
  err "Unknown color '$1' (try 'ff color search ${1:0:4}', or a hex code like #ff8800)"
  return 1
}

# Logo
get_logo() { jq_read -r 'if (.logo.source // "") == "" then "auto" else .logo.source end' "$CONFIG_FILE"; }

_set_logo_type() {
  local t="$1"
  if [ -n "${2:-}" ]; then
    jq_apply --arg t "$t" --arg s "$2" '.logo.type = $t | .logo.source = $s'
  else
    jq_apply --arg t "$t" '.logo.type = $t'
  fi
  set_logo_fit
}

# Resolve any logo file path, filename in ~/.config/fastfetch/logos/, or stem match
# (so any .txt, .png, .webp, .gif, .mp4, etc. in ~/.config/fastfetch/logos/ works)
_resolve_logo_file() {
  local raw="${1:-}" allow_stem="${2:-1}" p=""
  p=$(_expand_path "$raw")
  [ -z "$p" ] && return 1
  if [ -f "$p" ]; then
    printf '%s' "$p"
    return 0
  fi
  if [ -f "$LOGOS_DIR/$p" ]; then
    printf '%s' "$LOGOS_DIR/$p"
    return 0
  fi
  local base=""
  base=$(basename "$p")
  if [ -n "$base" ] && [ -f "$LOGOS_DIR/$base" ]; then
    printf '%s' "$LOGOS_DIR/$base"
    return 0
  fi
  # Optional stem lookup in $LOGOS_DIR (e.g. `ff logo clip` finds `$LOGOS_DIR/clip.mp4`)
  # Skip stem lookup if the exact name is a known built-in logo so `ff logo arch` stays built-in.
  if [ "$allow_stem" -eq 1 ] && [[ "$p" != */* ]] && [ -d "$LOGOS_DIR" ]; then
    local is_bi=0
    if [ -f "$LOGOS_CACHE" ] && grep -Fxq "$p" "$LOGOS_CACHE" 2>/dev/null; then
      is_bi=1
    fi
    if [ "$is_bi" -eq 0 ]; then
      local cand=""
      shopt -s nullglob
      for cand in "$LOGOS_DIR/${p}".*; do
        if [ -f "$cand" ]; then
          shopt -u nullglob
          printf '%s' "$cand"
          return 0
        fi
      done
      shopt -u nullglob
    fi
  fi
  return 1
}

# Short human tag for any custom logo file in ~/.config/fastfetch/logos/
_logo_kind_tag() {
  local f="$1"
  if is_video_ext "$f"; then
    echo "vid"
  elif is_gif_ext "$f"; then
    echo "gif"
  elif is_image_ext "$f"; then
    echo "img"
  else
    echo "txt"
  fi
}

copy_logo_into_dir() {
  mkdir -p "$LOGOS_DIR"
  local src=""
  src=$(_resolve_logo_file "$1" 1) || { echo "File not found: $1" >&2; return 1; }
  local dest="$LOGOS_DIR/$(basename "$src")"
  [ "$src" -ef "$dest" ] || cp -f "$src" "$dest" || { echo "Could not copy $src" >&2; return 1; }
  echo "$dest"
}

_set_image_type() {
  local t="$1" name="${2:-}"
  case "$t" in
    kitty|kitty-direct|kitty-icat)
      in_kitty || warn "Kitty graphics protocol works in Kitty, Ghostty, WezTerm, Konsole, or Warp (will fall back to chafa elsewhere)" ;;
  esac
  if [ -n "$name" ]; then
    local logo_path=""
    logo_path=$(copy_logo_into_dir "$name") || return 1
    if [ "$t" = "kitty-direct" ] && ! is_png_ext "$logo_path"; then
      t=$(_best_kitty_type "$logo_path")
      info "Non-PNG image detected - using '$t' instead of 'kitty-direct'"
    fi
    echo "$t image rendering enabled with: $name"
    _set_logo_type "$t" "$logo_path"
  else
    local cur_src=""
    cur_src=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
    if [ "$t" = "kitty-direct" ] && [ -n "$cur_src" ] && ! is_png_ext "$cur_src"; then
      t=$(_best_kitty_type "$cur_src")
    fi
    echo "$t image rendering enabled"
    _set_logo_type "$t"
    if [ -z "$cur_src" ] || ! is_media_ext "$cur_src"; then
      info "Tip: point it at an image, GIF, or video with: ff logo /path/to/file"
    fi
  fi
}

set_logo_type_by_ext() {
  local path="$1" label="$2" preferred="${3:-}"
  if is_media_ext "$path"; then
    if [ -z "$preferred" ]; then
      if in_kitty; then
        preferred=$(_best_kitty_type "$path")
      else
        preferred="chafa"
      fi
    elif [ "$preferred" = "kitty" ] || [ "$preferred" = "kitty-direct" ]; then
      if { is_gif_ext "$path" || is_video_ext "$path" || is_webp_ext "$path"; } && has_kitten; then
        preferred="kitty-icat"
      elif [ "$preferred" = "kitty-direct" ] && ! is_png_ext "$path"; then
        preferred=$(_best_kitty_type "$path")
      fi
    fi
    jq_apply --arg s "$path" --arg t "$preferred" '.logo.type = $t | .logo.source = $s | del(.logo.preserveAspectRatio)'
    if is_video_ext "$path"; then
      echo "Video logo set ($preferred): $label"
      if ! command -v ffmpeg &>/dev/null; then
        warn "ffmpeg is needed to play video logos (run 'ff doctor --fix' on NixOS or install ffmpeg)"
      else
        info "Run 'ff' to play the video right in the logo area ('ff --audio' for sound, 'ff --static' for a single frame)."
      fi
    elif _is_animated_media "$path"; then
      echo "Animated logo set ($preferred): $label"
      info "Run 'ff' to display the animation right in the logo area (or 'ff --static' for a single frame)."
    else
      echo "Logo set to image ($preferred): $label"
    fi
  else
    jq_apply --arg s "$path" '.logo.type = "file" | .logo.source = $s | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Logo set to custom file: $label"
  fi
}

_known_builtin_logo() {
  local list=""
  list=$(fastfetch --list-logos 2>/dev/null | grep -o '"[^"]*"' | tr -d '"')
  [ -z "$list" ] && return 0
  grep -qixF -- "$1" <<< "$list"
}

set_logo() {
  local name; name=$(_expand_path "${1:-}")
  local preferred="${2:-}"
  [ -z "$name" ] && { echo "Canceled (no logo specified)"; return 0; }

  local resolved=""
  if [ "$name" = "auto" ]; then
    jq_apply '.logo.type = "auto" | .logo.source = "" | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Logo set to auto-detection"
  elif [ "$name" = "none" ]; then
    jq_apply '.logo.type = "none" | .logo.source = ""'
    echo "Logo hidden (type: none)"
  elif [[ "$name" =~ ^https?://(www\.|m\.)?(youtube\.com|youtu\.be)/ ]] || [[ "$name" =~ ^(www\.|m\.)?(youtube\.com|youtu\.be)/ ]]; then
    set_youtube_logo "$name"
    return $?
  elif resolved=$(_resolve_logo_file "$name" 1); then
    local logo_path=""
    logo_path=$(copy_logo_into_dir "$resolved") || return 1
    set_logo_type_by_ext "$logo_path" "$name" "$preferred"
  else
    # A path or media filename that did not resolve is a typo, not a built-in logo.
    if is_media_ext "$name" || [[ "$name" == */* ]] || [[ "$name" == *.txt ]]; then
      err "File not found: $name"
      return 1
    fi
    # fastfetch quietly draws the distro logo when it doesn't know the name.
    if ! _known_builtin_logo "$name"; then
      err "No logo called '$name' (see 'ff list-logos' or 'ff gallery')"
      return 1
    fi
    jq_apply --arg s "$name" '.logo.type = "builtin" | .logo.source = $s | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Logo set to built-in: $name"
  fi
  # An explicit logo choice always wins over an active animation.
  [ "${FF_DRY_RUN:-0}" -eq 1 ] || rm -f "$ACTIVE_ANIM_FILE" 2>/dev/null || true
  set_logo_fit
}

remove_custom_logo() {
  local raw="${1:-}" target="" base=""
  [ -z "$raw" ] && { echo "Usage: ff logo remove <name>"; return 1; }
  if [ -f "$LOGOS_DIR/$raw" ]; then
    target="$LOGOS_DIR/$raw"
  elif target=$(_resolve_logo_file "$raw" 1) && [[ "$target" == "$LOGOS_DIR"/* ]]; then
    :
  else
    echo "Custom logo '$raw' not found in $LOGOS_DIR"
    return 1
  fi
  base=$(basename "$target")
  rm -f "$target" || { echo "Failed to remove $target"; return 1; }
  if [ -f "${YT_INDEX_FILE:-}" ]; then
    local tmp_idx="$CONFIG_DIR/.yt_index.rm.$$"
    awk -F'\t' -v f="$base" '$2 != f' "$YT_INDEX_FILE" > "$tmp_idx" 2>/dev/null && mv -f "$tmp_idx" "$YT_INDEX_FILE" || rm -f "$tmp_idx"
  fi
  local cur_src=""
  cur_src=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
  if [ "$cur_src" = "$target" ] || [ "${cur_src##*/}" = "$base" ]; then
    jq_apply '.logo.type = "auto" | .logo.source = "" | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
    echo "Removed custom logo: $base (active logo reset to auto)"
  else
    echo "Removed custom logo: $base"
  fi
}

set_logo_padding() {
  local top="${1:-}" right="${2:-}" left="${3:-}"
  if [ -z "$top" ]; then
    jq_read -r '.logo.padding // {top:0, right:4, left:0}' "$CONFIG_FILE"
    return 0
  fi
  if [ "$top" = "reset" ] || [ "$top" = "auto" ]; then
    jq_apply '.logo.padding = {"right": 4}'
    echo "Logo padding reset to default (right: 4)"
    return 0
  fi
  # Single number sets right padding; 2 numbers set top & right; 3 numbers set top, right, left
  if [ -z "$right" ]; then
    is_numeric "$top" || { echo "Error: padding must be numeric (e.g. ff logo padding 4 or ff logo padding 1 4 2)"; return 1; }
    jq_apply --argjson r "$top" '.logo.padding = ((.logo.padding // {}) + {right: $r})'
    echo "Logo right padding set to $top"
  elif [ -z "$left" ]; then
    is_numeric "$top" && is_numeric "$right" || { echo "Error: padding values must be integers"; return 1; }
    jq_apply --argjson t "$top" --argjson r "$right" '.logo.padding = ((.logo.padding // {}) + {top: $t, right: $r})'
    echo "Logo padding set to top=$top right=$right"
  else
    is_numeric "$top" && is_numeric "$right" && is_numeric "$left" || { echo "Error: padding values must be integers"; return 1; }
    jq_apply --argjson t "$top" --argjson r "$right" --argjson l "$left" \
      '.logo.padding = {top: $t, right: $r, left: $l}'
    echo "Logo padding set to top=$top right=$right left=$left"
  fi
}

set_logo_position() {
  local pos="${1:-}"
  case "$pos" in
    "")
      echo "Current logo position: $(jq_read -r '.logo.position // "left"' "$CONFIG_FILE")" ;;
    left|top|right)
      jq_apply --arg p "$pos" '.logo.position = $p'
      echo "Logo position set to: $pos" ;;
    *)
      echo "Usage: ff logo position <left|top|right>"
      return 1 ;;
  esac
}

set_logo_preset() {
  local p="${1:-}"
  case "$p" in
    compact)
      jq_apply '.logo.position = "left" | .logo.padding = {top: 0, right: 2, left: 1}'
      ok "Applied logo layout preset: compact (left, tight padding)" ;;
    balanced)
      jq_apply '.logo.position = "left" | .logo.padding = {top: 1, right: 4, left: 2}'
      ok "Applied logo layout preset: balanced (left, airy padding)" ;;
    cinematic)
      jq_apply '.logo.position = "left" | .logo.padding = {top: 2, right: 6, left: 3}'
      ok "Applied logo layout preset: cinematic (left, wide margins)" ;;
    banner)
      jq_apply '.logo.position = "top" | .logo.padding = {top: 1, right: 0, left: 2}'
      ok "Applied logo layout preset: banner (top-aligned, ideal for narrow panes)" ;;
    *)
      echo "Usage: ff logo preset <compact|balanced|cinematic|banner>"
      return 1 ;;
  esac
}

# Cached measurement of fastfetch info text width (single awk pass, no extra sed fork)
_measure_info_width() {
  local cols="$1" mtime="" w="" cached_key="" cached_w=""
  mtime=$(stat_mtime "$CONFIG_FILE")
  if [ -f "$FIT_CACHE" ]; then
    IFS=' ' read -r cached_key cached_w < "$FIT_CACHE" 2>/dev/null || true
    if [ "$cached_key" = "${mtime}:${cols}" ] && is_numeric "${cached_w:-}"; then
      echo "$cached_w"
      return 0
    fi
  fi
  local mod_cnt=""
  mod_cnt=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 1)
  if [ "${mod_cnt:-0}" -eq 0 ]; then
    w=0
  else
    w=$(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe 2>/dev/null \
      | awk '{ gsub(/\033\[[0-9;]*[a-zA-Z]/, ""); if (length($0) > max) max = length($0) } END { print max+0 }')
    if [ -z "$w" ] || [ "$w" -lt 10 ]; then
      w=$(( cols > 80 ? cols * 45 / 100 : cols * 5 / 10 ))
    fi
  fi
  printf '%s %s\n' "${mtime}:${cols}" "$w" > "$FIT_CACHE" 2>/dev/null || true
  echo "$w"
}

_image_pixel_dims() {
  local f="$1" dims="" pw="" ph=""
  [ -f "$f" ] || return 1
  if is_video_ext "$f"; then
    if command -v ffprobe &>/dev/null; then
      dims=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=' ' "$f" 2>/dev/null | head -n 1 || true)
    fi
  else
    if command -v magick &>/dev/null; then
      dims=$(magick identify -format '%w %h' "${f}[0]" 2>/dev/null || true)
    elif command -v identify &>/dev/null; then
      dims=$(identify -format '%w %h' "${f}[0]" 2>/dev/null || true)
    fi
    if [ -z "$dims" ] && command -v ffprobe &>/dev/null; then
      dims=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0:s=' ' "$f" 2>/dev/null | head -n 1 || true)
    fi
  fi
  if [ -n "$dims" ]; then
    read -r pw ph <<< "$dims"
    if is_numeric "${pw:-}" && is_numeric "${ph:-}" && [ "$pw" -gt 0 ] && [ "$ph" -gt 0 ]; then
      echo "$pw $ph"
      return 0
    fi
  fi
  return 1
}

# Compute proportional cell box "W H" fitting inside (max_w, max_h) while keeping exact aspect ratio.
# Terminal cells are roughly 1:2 (width:height).
_calc_image_box() {
  local src="${1:-}" max_w="${2:-36}" max_h="${3:-18}" px="" pw="" ph="" w="" h=""
  [ "$max_w" -lt 8 ] && max_w=8
  [ "$max_h" -lt 4 ] && max_h=4
  if [ -n "$src" ] && [ -f "$src" ]; then
    px=$(_image_pixel_dims "$src" 2>/dev/null || true)
  fi
  if [ -n "$px" ]; then
    read -r pw ph <<< "$px"
    if [ "${pw:-0}" -gt 0 ] && [ "${ph:-0}" -gt 0 ]; then
      if [ $(( max_w * ph )) -le $(( max_h * pw * 2 )) ]; then
        w="$max_w"
        h=$(( (max_w * ph + pw) / (pw * 2) ))
      else
        h="$max_h"
        w=$(( (max_h * pw * 2 + ph / 2) / ph ))
      fi
      [ "$w" -lt 4 ] && w=4; [ "$w" -gt "$max_w" ] && w="$max_w"
      [ "$h" -lt 2 ] && h=2; [ "$h" -gt "$max_h" ] && h="$max_h"
      echo "$w $h"
      return 0
    fi
  fi
  w=$(( max_h * 2 ))
  [ "$max_w" -lt "$w" ] && w="$max_w"
  h=$(( w / 2 ))
  [ "$w" -lt 4 ] && w=4
  [ "$h" -lt 2 ] && h=2
  echo "$w $h"
}

logo_fit_dims() {
  local lines="" cols="" t="${1:-}" src="${2:-}" info_width="" cw="" ch=""
  _term_dims
  lines="$TERM_LINES"
  cols="$TERM_COLS"
  if [ -z "$t" ] || [ -z "$src" ]; then
    local ct="" cs=""
    IFS=$'\t' read -r ct cs < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
    [ -z "$t" ] && t="$ct"
    [ -z "$src" ] && src="$cs"
  fi
  if [ -n "$src" ]; then
    local _rsrc=""
    _rsrc=$(_resolve_logo_file "$src" 1 2>/dev/null || true)
    [ -n "$_rsrc" ] && src="$_rsrc"
  fi
  is_image_type "$t" || return 1

  info_width=$(_measure_info_width "$cols")

  if [ "${info_width:-0}" -eq 0 ]; then
    # Logo-Only / Player mode (0 info modules): allow larger theater box
    cw=$(( cols - 4 ))
    [ "$cw" -lt 16 ] && cw=16; [ "$cw" -gt 78 ] && cw=78
    ch=$(( lines - 4 ))
    [ "$ch" -lt 8 ] && ch=8;   [ "$ch" -gt 38 ] && ch=38
    if [ "$t" = "chafa" ] || [ "$t" = "chafaRaw" ]; then
      cw=$(( cw * 88 / 100 ))
      ch=$(( ch * 88 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 64 ] && cw=64
      [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 30 ] && ch=30
    fi
  else
    cw=$(( cols - info_width - 4 ))
    [ "$cw" -lt 16 ] && cw=16
    if [ "$info_width" -lt $(( cols * 36 / 100 )) ]; then
      local cap=$(( cols * 6 / 10 ))
      [ "$cw" -gt "$cap" ] && cw=$cap
    fi
    [ "$cw" -gt 64 ] && cw=64
    ch=$(( lines - 5 ))
    [ "$ch" -lt 8 ] && ch=8; [ "$ch" -gt 36 ] && ch=36

    # Keep chafa slightly more compact (~82%) so block-art sits neatly next to system info
    if [ "$t" = "chafa" ] || [ "$t" = "chafaRaw" ]; then
      cw=$(( cw * 82 / 100 ))
      ch=$(( ch * 82 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 46 ] && cw=46
      [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 26 ] && ch=26
    fi
  fi

  # Fastfetch's kitty-icat passes --place WxH@XxY to kitten icat and requires BOTH
  # width and height. Compute an exact aspect-matched box so it never stretches or hangs.
  if [ "$t" = "kitty-icat" ]; then
    local bw="" bh=""
    read -r bw bh < <(_calc_image_box "$src" "$cw" "$ch")
    echo "both $bw $bh"
    return 0
  fi

  # For kitty, kitty-direct, chafa, etc. pick ONE constraining axis (width OR height)
  # so Fastfetch computes the other dimension natively with exact pixel aspect ratio.
  local px="" pw="" ph=""
  if [ -n "$src" ] && [ -f "$src" ]; then
    px=$(_image_pixel_dims "$src" 2>/dev/null || true)
  fi
  if [ -n "$px" ]; then
    read -r pw ph <<< "$px"
    if [ $(( cw * ph )) -le $(( ch * pw * 2 )) ]; then
      echo "width $cw"
    else
      echo "height $ch"
    fi
  else
    local safe_w=$(( ch * 2 ))
    [ "$cw" -lt "$safe_w" ] && safe_w="$cw"
    echo "width $safe_w"
  fi
}

apply_fit_dims() {
  local axis="$1" val="$2" val2="${3:-}" cur_dims=""
  if [ "$axis" = "both" ] && [ -n "$val2" ]; then
    cur_dims=$(jq_read -r '"\(.logo.width // "")|\(.logo.height // "")|\(.logo.preserveAspectRatio // "")"' "$CONFIG_FILE")
    [ "$cur_dims" = "${val}|${val2}|" ] && return 0
    _SKIP_UNDO=1
    jq_apply --argjson w "$val" --argjson h "$val2" '.logo.width = $w | .logo.height = $h | del(.logo.preserveAspectRatio)'
    _SKIP_UNDO=0
  elif [ "$axis" = "height" ]; then
    cur_dims=$(jq_read -r '"\(.logo.width // "")|\(.logo.height // "")|\(.logo.preserveAspectRatio // "")"' "$CONFIG_FILE")
    [ "$cur_dims" = "|${val}|" ] && return 0
    _SKIP_UNDO=1
    jq_apply --argjson h "$val" '.logo.height = $h | del(.logo.width, .logo.preserveAspectRatio)'
    _SKIP_UNDO=0
  else
    cur_dims=$(jq_read -r '"\(.logo.width // "")|\(.logo.height // "")|\(.logo.preserveAspectRatio // "")"' "$CONFIG_FILE")
    [ "$cur_dims" = "${val}||" ] && return 0
    _SKIP_UNDO=1
    jq_apply --argjson w "$val" '.logo.width = $w | del(.logo.height, .logo.preserveAspectRatio)'
    _SKIP_UNDO=0
  fi
}

logo_art_text() {
  local t="${1:-}" src="${2:-}"
  if [ -z "$t" ]; then
    IFS=$'\t' read -r t src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  fi
  case "$t" in
    file|builtin) ;;
    *) return 1 ;;
  esac
  if [ -n "$src" ] && [ -f "$src" ]; then
    awk '{ sub(/\r$/, ""); lines[NR] = $0; if ($0 ~ /[^ \t]/) last = NR } END { for (i = 1; i <= last; i++) print lines[i] }' "$src" || return 1
    return 0
  fi
  # Print ONLY the builtin logo using a dedicated empty-modules config so
  # system info text can never bleed into the captured logo art.
  mkdir -p "$CONFIG_DIR"
  local logo_only_cfg="$CONFIG_DIR/.logo_only.jsonc"
  if [ ! -f "$logo_only_cfg" ]; then
    printf '{"logo":{"printRemaining":true},"modules":[]}\n' > "$logo_only_cfg" 2>/dev/null || return 1
  fi
  local -a cmd=(fastfetch --config "$logo_only_cfg" --logo-type builtin --logo-padding 0 --pipe)
  [ -n "$src" ] && cmd+=(--logo "$src")
  local direct=""
  direct=$("${cmd[@]}" 2>/dev/null \
    | awk '{ gsub(/\033\[[0-9;]*[a-zA-Z]/, ""); sub(/[ \t\r]+$/, ""); lines[NR] = $0; if (length($0) > 0) last = NR } END { for (i = 1; i <= last; i++) print lines[i] }') || return 1
  [ -n "$direct" ] || return 1
  printf '%s\n' "$direct"
}

scaled_logo_for_terminal() {
  local t="${1:-}" src="${2:-}" pos="${3:-}" lines="" cols="" art="" info_width="" nw="" nh="" tw="" th="" mtime="" src_mtime="0" cache_key="" cached_key="" cached_status=""
  _term_dims
  lines="$TERM_LINES"
  cols="$TERM_COLS"
  if [ -z "$t" ]; then
    IFS=$'\x1f' read -r t src pos < <(jq_read -r '[.logo.type // "auto", .logo.source // "", .logo.position // "left"] | map(tostring) | join("\u001f")' "$CONFIG_FILE")
  fi
  [ "$t" = file ] || [ "$t" = builtin ] || return 1
  [ -z "$pos" ] && pos="left"

  mtime=$(stat_mtime "$CONFIG_FILE")
  [ -n "$src" ] && [ -f "$src" ] && src_mtime=$(stat_mtime "$src")
  info_width=$(_measure_info_width "$cols")
  cache_key="v3|${t}|${src}|${pos}|${mtime}|${src_mtime}|${cols}x${lines}|${info_width}"

  if [ -f "$SCALED_META" ]; then
    IFS=$'\t' read -r cached_key cached_status < "$SCALED_META" 2>/dev/null || true
    if [ "$cached_key" = "$cache_key" ]; then
      if [ "$cached_status" = "fits" ]; then
        return 1
      elif [ "$cached_status" = "scaled" ] && [ -s "$SCALED_CACHE" ]; then
        echo "$SCALED_CACHE"
        return 0
      fi
    fi
  fi

  art=$(logo_art_text "$t" "$src" "$info_width" 2>/dev/null) || return 1
  [ -n "$art" ] || return 1
  read -r nw nh < <(printf '%s\n' "$art" | awk '{ if (length($0) > m) m = length($0) } END { print m+0, NR }')
  [ "${nh:-0}" -eq 0 ] || [ "${nw:-0}" -eq 0 ] && return 1

  if [ "$pos" = "top" ]; then
    tw=$(( cols - 2 ))
  else
    tw=$(( cols - info_width - 4 ))
  fi
  [ "$tw" -lt 4 ] && tw=4
  th=$(( lines - 4 ))
  [ "$th" -lt 6 ] && th=6

  # Only downscale when the logo truly overflows the terminal (never upscale, always keep aspect ratio).
  if [ "$tw" -ge "$nw" ] && [ "$th" -ge "$nh" ]; then
    printf '%s\tfits\n' "$cache_key" > "$SCALED_META" 2>/dev/null || true
    return 1
  fi
  mkdir -p "$CONFIG_DIR"
  printf '%s\n' "$art" | awk -v tw="$tw" -v th="$th" '
    {
      lines[NR] = $0
      if (length($0) > nw) nw = length($0)
    }
    END {
      n = NR; if (n < 1 || nw < 1) exit 0
      scale_x = tw / nw
      scale_y = th / n
      scale = (scale_x < scale_y ? scale_x : scale_y)
      if (scale > 1.0) scale = 1.0
      out_w = int(nw * scale + 0.5); if (out_w < 2) out_w = 2
      out_h = int(n * scale + 0.5);  if (out_h < 2) out_h = 2
      sx = nw / out_w
      sy = n / out_h
      for (r = 0; r < out_h; r++) {
        src = int(r * sy); if (src >= n) src = n - 1
        L = lines[src + 1]; out = ""
        for (c = 0; c < out_w; c++) {
          sc = int(c * sx)
          out = out (sc < length(L) ? substr(L, sc + 1, 1) : " ")
        }
        sub(/[ \t]+$/, "", out)
        print out
      }
    }' > "$SCALED_CACHE"
  printf '%s\tscaled\n' "$cache_key" > "$SCALED_META" 2>/dev/null || true
  echo "$SCALED_CACHE"
}

set_logo_fit() {
  local t="" src="" dims="" axis="" val="" val2=""
  IFS=$'\t' read -r t src < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  if is_image_type "$t"; then
    dims=$(logo_fit_dims "$t" "$src" 2>/dev/null || true)
    [ -z "$dims" ] && return 0
    read -r axis val val2 <<< "$dims"
    apply_fit_dims "$axis" "$val" "$val2"
    _term_dims
    if [ "$axis" = "both" ]; then
      echo "  Fit: ${t} ${val}x${val2} (aspect ratio kept) @ ${TERM_COLS}x${TERM_LINES} term"
    else
      echo "  Fit: ${t} ${axis}=${val} (aspect ratio kept) @ ${TERM_COLS}x${TERM_LINES} term"
    fi
  else
    echo "  Text logos auto-resize (keeping aspect ratio) only if the terminal is too small."
  fi
}

# Launcher for plain `ff`. Avoids jq because this runs every time.
FF_VIDEO_LOOP=1
FF_AUDIO_VOL=100

auto_fit_and_run() {
  local t="" src="" pos="" eff_t="" dims="" axis="" val="" val2="" scaled="" play_src="" resolved=""
  local force_static=0 force_chafa=0 play_audio=0 req_fps=0 has_logo_override=0 skip_next=""
  local run_fx="" run_game="" run_interact=0
  local clean_display="${FF_CLEAN_DISPLAY:-0}"
  local -a pass_args=()
  local arg=""
  for arg in "$@"; do
    if [ "$skip_next" = "fps" ]; then
      is_numeric "$arg" && req_fps="$arg"
      skip_next=""
      continue
    elif [ "$skip_next" = "vol" ]; then
      if is_numeric "$arg"; then
        FF_AUDIO_VOL="$arg"
        [ "$FF_AUDIO_VOL" -gt 100 ] && FF_AUDIO_VOL=100
      fi
      skip_next=""
      continue
    elif [ "$skip_next" = "speed" ]; then
      FF_VIDEO_SPEED="$arg"
      skip_next=""
      continue
    elif [ "$skip_next" = "start" ]; then
      FF_VIDEO_START=$(_parse_time_sec "$arg")
      skip_next=""
      continue
    elif [ "$skip_next" = "duration" ]; then
      FF_VIDEO_DURATION=$(_parse_time_sec "$arg")
      skip_next=""
      continue
    elif [ "$skip_next" = "fx" ]; then
      run_fx="$arg"
      skip_next=""
      continue
    elif [ "$skip_next" = "game" ]; then
      run_game="$arg"
      skip_next=""
      continue
    fi
    case "$arg" in
      --static|--no-fx|--fx-off) force_static=1 ;;
      --fx-toggle|--toggle-fx) run_ff_fx toggle; return $? ;;
      --sync-theme) sync_theme auto; return $? ;;
      --sync-theme=*) sync_theme "${arg#--sync-theme=}"; return $? ;;
      --chafa)  force_chafa=1 ;;
      --audio)  play_audio=1 ;;
      --once|--no-loop) FF_VIDEO_LOOP=0 ;;
      --loop)   FF_VIDEO_LOOP=1 ;;
      --clean|--no-controls) clean_display=1 ;;
      --fps)    skip_next="fps" ;;
      --fps=*)  is_numeric "${arg#--fps=}" && req_fps="${arg#--fps=}" ;;
      --speed)  skip_next="speed" ;;
      --speed=*) FF_VIDEO_SPEED="${arg#--speed=}" ;;
      --start)  skip_next="start" ;;
      --start=*) FF_VIDEO_START=$(_parse_time_sec "${arg#--start=}") ;;
      --duration) skip_next="duration" ;;
      --duration=*) FF_VIDEO_DURATION=$(_parse_time_sec "${arg#--duration=}") ;;
      --volume|--vol) skip_next="vol" ;;
      --volume=*|--vol=*)
        local _v="${arg#*=}"
        if is_numeric "$_v"; then
          FF_AUDIO_VOL="$_v"
          [ "$FF_AUDIO_VOL" -gt 100 ] && FF_AUDIO_VOL=100
        fi ;;
      --fx|--effect) skip_next="fx" ;;
      --fx=*|--effect=*) run_fx="${arg#*=}" ;;
      --3d|--spin) run_fx="3d" ;;
      --hand|--grab) run_fx="hand" ;;
      --chomp|--pacman) run_fx="chomp" ;;
      --laser|--beam) run_fx="laser" ;;
      --gravity|--physics) run_fx="gravity" ;;
      --vortex|--blackhole) run_fx="vortex" ;;
      --fireworks) run_fx="fireworks" ;;
      --pulse|--sysmon|--monitor) run_fx="pulse" ;;
      --matrix) run_fx="matrix" ;;
      --rainbow) run_fx="rainbow" ;;
      --glitch) run_fx="glitch" ;;
      --fire) run_fx="fire" ;;
      --wave) run_fx="wave" ;;
      --canvas) run_fx="canvas" ;;
      --game|--play) skip_next="game" ;;
      --game=*|--play=*) run_game="${arg#*=}" ;;
      --doom|--raycaster) run_game="doom" ;;
      --snake) run_game="snake" ;;
      --breakout) run_game="breakout" ;;
      --tetris) run_game="tetris" ;;
      --invaders) run_game="invaders" ;;
      --pong) run_game="pong" ;;
      --2048) run_game="2048" ;;
      --flappy) run_game="flappy" ;;
      --life) run_game="life" ;;
      --interact|--sandbox) run_interact=1 ;;
      --logo|--logo-type|--logo-type=*|--logo=*|-l)
        has_logo_override=1
        pass_args+=("$arg") ;;
      *) pass_args+=("$arg") ;;
    esac
  done
  if [ "$req_fps" -gt 120 ]; then req_fps=120; fi

  if [ -t 1 ] && [ -t 0 ]; then
    if [ "$run_interact" -eq 1 ]; then
      FF_CLEAN_DISPLAY="$clean_display" run_ff_interact
      return $?
    elif [ -n "$run_game" ]; then
      run_ff_game "$run_game"
      return $?
    elif [ -n "$run_fx" ]; then
      FF_CLEAN_DISPLAY="$clean_display" run_ff_fx "$run_fx"
      return $?
    elif [ "$force_static" -eq 0 ] && [ -s "$ACTIVE_FX_FILE" ]; then
      local saved_fx=""
      IFS= read -r saved_fx < "$ACTIVE_FX_FILE" 2>/dev/null || saved_fx=""
      if [ -n "$saved_fx" ] && [ "$saved_fx" != "off" ] && [ "$saved_fx" != "none" ]; then
        FF_FROM_ACTIVE_FX=1 FF_CLEAN_DISPLAY=1 run_ff_fx "$saved_fx"
        return $?
      fi
    fi
  fi

  if [ -n "${FF_CFG_LOADED:-}" ]; then
    t="$FF_CFG_TYPE"; src="$FF_CFG_SRC"; pos="$FF_CFG_POS"
  else
    _read_logo_cfg_fast
    t="$FF_CFG_TYPE"; src="$FF_CFG_SRC"; pos="$FF_CFG_POS"
  fi
  eff_t="${FF_RUNTIME_LOGO_TYPE:-$t}"
  [ "$force_chafa" -eq 1 ] && is_image_type "$eff_t" && eff_t="chafa"
  if [ -n "$src" ] && resolved=$(_resolve_logo_file "$src" 1); then
    src="$resolved"
  fi

  local -a extra=()
  if [ -t 1 ] && [ "$has_logo_override" -eq 0 ]; then
    # Responsive Auto-Layout: adapt logo placement automatically on narrow panes without editing config.jsonc
    if [ -f "$CONFIG_DIR/.responsive_mode" ]; then
      local _rcols="${COLUMNS:-}"
      is_numeric "$_rcols" || _rcols=$(tput cols 2>/dev/null || echo 100)
      if is_numeric "$_rcols"; then
        if [ "$_rcols" -lt 46 ]; then
          extra+=(--logo none)
          has_logo_override=1
        elif [ "$_rcols" -lt 68 ] && [ "$pos" != "top" ]; then
          extra+=(--logo-position top)
          pos="top"
        fi
      fi
    fi
  fi
  if [ -t 1 ] && [ "$has_logo_override" -eq 0 ]; then
    if is_image_type "$eff_t" && [ -n "$src" ] && [ -f "$src" ]; then
      # Stream videos of ANY length live at up to 60fps right in the logo area
      # (true 24-bit RGB24 Kitty protocol or compact chafa, optional synced --audio).
      if [ "$force_static" -eq 0 ] && [ -t 0 ] && is_video_ext "$src"; then
        local v_mode="chafa"
        case "$eff_t" in
          kitty|kitty-direct|kitty-icat) v_mode="kitty" ;;
        esac
        if _stream_video_in_logo_area "$src" "$v_mode" "$play_audio" "$req_fps" "${pass_args[@]}"; then
          return 0
        fi
      fi
      # Animated GIF, animated WebP, or APNG in non-Kitty terminals:
      # render cached chafa frames side-by-side right inside Fastfetch's logo area!
      if [ "$eff_t" != "kitty-icat" ] && [ "$force_static" -eq 0 ] && [ -t 0 ] && _is_animated_media "$src"; then
        if _render_gif_in_logo_area "$src" "${pass_args[@]}"; then
          return 0
        fi
      fi
      local prep_mode="auto"
      [ "$force_static" -eq 1 ] && prep_mode="static"
      play_src=$(_prepare_media_for_fastfetch "$src" "$eff_t" "$prep_mode" 2>/dev/null || echo "$src")

      dims=$(logo_fit_dims "$eff_t" "$src" 2>/dev/null || true)
      if [ -n "$dims" ]; then
        read -r axis val val2 <<< "$dims"
        apply_fit_dims "$axis" "$val" "$val2"
      fi
      if [ -n "${FF_RUNTIME_LOGO_TYPE:-}" ] || [ "$force_chafa" -eq 1 ] || [ "$play_src" != "$src" ] || [ "$eff_t" = "kitty-icat" ]; then
        extra+=(--logo-type "$eff_t" --logo "$play_src")
        if [ "$axis" = "both" ] && [ -n "$val" ] && [ -n "$val2" ]; then
          extra+=(--logo-width "$val" --logo-height "$val2")
        fi
      fi
    elif [ "$eff_t" = "auto" ] && [ -n "${FF_RUNTIME_LOGO_TYPE:-}" ]; then
      extra+=(--logo-type auto)
    elif [ "$eff_t" = file ] || [ "$eff_t" = builtin ]; then
      scaled=$(scaled_logo_for_terminal "$eff_t" "$src" "$pos" 2>/dev/null || true)
    fi
  fi

  if [ -n "$scaled" ] && [ -f "$scaled" ]; then
    exec fastfetch --logo-type file --logo "$scaled" "${extra[@]}" "${pass_args[@]}"
  fi
  if [ "${#extra[@]}" -gt 0 ]; then
    exec fastfetch "${extra[@]}" "${pass_args[@]}"
  fi
  exec fastfetch "${pass_args[@]}"
}

logo_width() {
  case "${1:-}" in
    "")
      echo "Current logo width: $(jq_read -r '.logo.width // "auto"' "$CONFIG_FILE")"
      return 0 ;;
    auto|reset|clear)
      jq_apply 'del(.logo.width, .logo.preserveAspectRatio)'
      echo "Logo width set to auto" ;;
    *)
      is_numeric "$1" || { echo "Error: width must be a positive integer or 'auto'"; return 1; }
      local ct="" cs=""
      IFS=$'\t' read -r ct cs < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
      if [ "$ct" = "kitty-icat" ]; then
        local bw="" bh=""
        read -r bw bh < <(_calc_image_box "$cs" "$1" 60)
        jq_apply --argjson w "$1" --argjson h "$bh" '.logo.width = $w | .logo.height = $h | del(.logo.preserveAspectRatio)'
        echo "Logo size set to ${1}x${bh} (aspect ratio kept for kitty-icat)"
      elif is_image_type "$ct"; then
        jq_apply --argjson w "$1" '.logo.width = $w | del(.logo.height, .logo.preserveAspectRatio)'
        echo "Logo width set to ${1}"
      else
        jq_apply --argjson w "$1" '.logo.width = $w'
        echo "Logo width set to ${1}"
      fi ;;
  esac
}

logo_height() {
  case "${1:-}" in
    "")
      echo "Current logo height: $(jq_read -r '.logo.height // "auto"' "$CONFIG_FILE")"
      return 0 ;;
    auto|reset|clear)
      jq_apply 'del(.logo.height, .logo.preserveAspectRatio)'
      echo "Logo height set to auto" ;;
    *)
      is_numeric "$1" || { echo "Error: height must be a positive integer or 'auto'"; return 1; }
      local ct="" cs=""
      IFS=$'\t' read -r ct cs < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
      if [ "$ct" = "kitty-icat" ]; then
        local bw="" bh=""
        read -r bw bh < <(_calc_image_box "$cs" 120 "$1")
        jq_apply --argjson w "$bw" --argjson h "$1" '.logo.width = $w | .logo.height = $h | del(.logo.preserveAspectRatio)'
        echo "Logo size set to ${bw}x${1} (aspect ratio kept for kitty-icat)"
      elif is_image_type "$ct"; then
        jq_apply --argjson h "$1" '.logo.height = $h | del(.logo.width, .logo.preserveAspectRatio)'
        echo "Logo height set to ${1}"
      else
        jq_apply --argjson h "$1" '.logo.height = $h'
        echo "Logo height set to ${1}"
      fi ;;
  esac
}

set_logo_size() {
  local w h
  case "${1:-}" in
    auto|reset|clear|"")
      jq_apply 'del(.logo.width, .logo.height, .logo.preserveAspectRatio)'
      echo "Logo size set to auto"
      return 0 ;;
  esac
  case "$1" in
    *[xX×]*)
      w="${1%%[xX×]*}"; h="${1#*[xX×]}" ;;
    *)
      w="$1"; h="${2:-}" ;;
  esac
  if is_numeric "$w" && is_numeric "$h"; then
    jq_apply --argjson w "$w" --argjson h "$h" '.logo.width = $w | .logo.height = $h | del(.logo.preserveAspectRatio)'
    echo "Logo size set to ${w}x${h} cells (tip: use 'ff logo width <n>' to keep aspect ratio)"
  else
    echo "Error: expected <width>x<height> (e.g. 40x16) or 'auto'"
    return 1
  fi
}

