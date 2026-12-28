# An animation is a folder of plain-text frames: $CONFIG_DIR/anims/<name>/
_anim_resolve() {
  local name="${1:-}"
  [ -z "$name" ] && return 1
  case "$name" in
    */*|*..*|.*) return 1 ;;
  esac
  [ -d "$ANIMS_DIR/$name" ] || return 1
  printf '%s' "$ANIMS_DIR/$name"
}

_anim_frames_of() {
  local dir="$1"
  shopt -s nullglob
  local -a fr=("$dir"/frame_*.txt)
  shopt -u nullglob
  [ "${#fr[@]}" -gt 0 ] && printf '%s\n' "${fr[@]}"
  return 0
}

_anim_frame_count() {
  local dir="$1" n=0
  shopt -s nullglob
  local -a fr=("$dir"/frame_*.txt)
  shopt -u nullglob
  n=${#fr[@]}
  printf '%s' "$n"
}

_anim_fps_of() {
  local dir="$1" fps=""
  if [ -f "$dir/meta" ]; then
    fps=$(sed -n 's/^fps=//p' "$dir/meta" 2>/dev/null | head -n 1)
  fi
  if is_numeric "$fps" && [ "$fps" -ge 1 ] && [ "$fps" -le 60 ]; then
    printf '%s' "$fps"
  else
    printf '8'
  fi
}

_anim_active_name() {
  local n=""
  [ -f "$ACTIVE_ANIM_FILE" ] || return 0
  IFS= read -r n < "$ACTIVE_ANIM_FILE" 2>/dev/null || n=""
  printf '%s' "$n"
}

anim_usage() {
  cat <<'ANIMHELP'
ff anim - animated ASCII logos

  ff anim list                 List your animations
  ff anim new <name> [--fps N] Create one (frame 1 is seeded from your current logo)
  ff anim add <name> "<text>"  Append a frame from text
  ff anim add <name> --file <path>   Append a frame from a text file
  ff anim add <name> -         Append a frame read from stdin
  ff anim import <name> <f...> Append several frame files at once
  ff anim show <name>          Show size, timing and the first frame
  ff anim play <name>          Play it next to your system info
  ff anim render <name> [out]  Save it as a GIF/MP4 (--effect, --fps)
  ff anim set <name>           Use it as your logo on plain `ff`
  ff anim off                  Stop using the animation
  ff anim remove <name>        Delete an animation
ANIMHELP
}

anim_list() {
  mkdir -p "$ANIMS_DIR"
  shopt -s nullglob
  local -a dirs=("$ANIMS_DIR"/*)
  shopt -u nullglob
  local d="" name="" n=0 fps="" active="" found=0 mark=""
  active=$(_anim_active_name)
  echo "Animations in $ANIMS_DIR:"
  for d in "${dirs[@]}"; do
    [ -d "$d" ] || continue
    name="${d##*/}"
    n=$(_anim_frame_count "$d")
    [ "$n" -eq 0 ] && continue
    found=1
    fps=$(_anim_fps_of "$d")
    mark=" "
    [ "$name" = "$active" ] && mark="*"
    printf ' %s %-20s %3s frame(s)  %2sfps\n' "$mark" "$name" "$n" "$fps"
  done
  if [ "$found" -eq 0 ]; then
    echo "  (none yet)"
    echo ""
    echo "Start one: ff anim new demo && ff anim add demo \"  ()  \" && ff anim play demo"
  else
    echo ""
    echo "* = active on plain 'ff'  (ff anim set <name> / ff anim off)"
  fi
  return 0
}

anim_new() {
  local name="${1:-}" fps=8 dir="" seed=""
  shift || true
  while [ $# -gt 0 ]; do
    case "$1" in
      --fps)   fps="${2:-8}"; shift 2 ;;
      --fps=*) fps="${1#--fps=}"; shift ;;
      *) shift ;;
    esac
  done
  if [ -z "$name" ]; then
    echo "Usage: ff anim new <name> [--fps N]"
    return 1
  fi
  case "$name" in
    */*|*..*|.*) err "Invalid animation name: $name"; return 1 ;;
  esac
  if ! is_numeric "$fps" || [ "$fps" -lt 1 ] || [ "$fps" -gt 60 ]; then
    fps=8
  fi
  dir="$ANIMS_DIR/$name"
  mkdir -p "$dir" || { err "Could not create $dir"; return 1; }
  printf 'fps=%s\ncreated=%s\n' "$fps" "${EPOCHSECONDS:-}" > "$dir/meta" 2>/dev/null || true
  if [ "$(_anim_frame_count "$dir")" -eq 0 ]; then
    seed=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
    if [ -n "$seed" ] && [ -f "$seed" ] && ! is_media_ext "$seed"; then
      cp -f "$seed" "$dir/frame_0001.txt" 2>/dev/null || true
    else
      printf '%s\n' '  .-.' ' (o o)' '  \|/' > "$dir/frame_0001.txt"
    fi
  fi
  ok "Animation '$name' ready in $dir"
  info "Add frames: ff anim add $name \"<ascii>\"   Play: ff anim play $name"
  return 0
}

anim_add() {
  local name="${1:-}" dir="" src="" text="" idx="" n=0 mode="text"
  shift || true
  if [ -z "$name" ]; then
    echo "Usage: ff anim add <name> \"<text>\" | --file <path> | -"
    return 1
  fi
  dir=$(_anim_resolve "$name")
  if [ -z "$dir" ]; then
    anim_new "$name" >/dev/null 2>&1 || { err "No such animation: $name"; return 1; }
    dir=$(_anim_resolve "$name")
  fi
  [ -n "$dir" ] || { err "No such animation: $name"; return 1; }
  case "${1:-}" in
    --file|-f) src="${2:-}"; mode="file" ;;
    -) mode="stdin" ;;
    *) text="$*" ;;
  esac
  if [ "$mode" = "file" ]; then
    [ -f "$src" ] || { err "File not found: $src"; return 1; }
  elif [ "$mode" = "text" ] && [ -z "$text" ]; then
    err "Nothing to add: pass text, --file <path>, or - for stdin"
    return 1
  fi
  n=$(_anim_frame_count "$dir")
  printf -v idx '%04d' $((n + 1))
  if [ "$mode" = "file" ]; then
    cp -f "$src" "$dir/frame_$idx.txt" || { err "Could not write frame"; return 1; }
  elif [ "$mode" = "stdin" ]; then
    if ! cat > "$dir/frame_$idx.txt"; then
      err "Could not write frame"
      return 1
    fi
  else
    printf '%s\n' "$text" > "$dir/frame_$idx.txt" || { err "Could not write frame"; return 1; }
  fi
  ok "Added frame $idx to '$name' ($((n + 1)) frame(s))"
  return 0
}

anim_import() {
  local name="${1:-}" f="" added=0
  shift || true
  if [ -z "$name" ] || [ $# -eq 0 ]; then
    echo "Usage: ff anim import <name> <frame1.txt> [frame2.txt ...]"
    return 1
  fi
  for f in "$@"; do
    if [ ! -f "$f" ]; then
      warn "Skipping missing file: $f"
      continue
    fi
    anim_add "$name" --file "$f" >/dev/null || return 1
    added=$((added + 1))
  done
  ok "Imported $added frame(s) into '$name'"
  return 0
}

anim_show() {
  local name="${1:-}" dir="" n=0 fps=0 first="" w=0 h=0 dur=0 l=""
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  n=$(_anim_frame_count "$dir")
  if [ "$n" -eq 0 ]; then
    err "'$name' has no frames yet"
    return 1
  fi
  fps=$(_anim_fps_of "$dir")
  first=$(printf '%s\n' "$(_anim_frames_of "$dir")" | head -n 1)
  local -a fl=()
  mapfile -t fl < "$first"
  h=${#fl[@]}
  for l in "${fl[@]}"; do
    [ "${#l}" -gt "$w" ] && w=${#l}
  done
  dur=$(( n * 100 / fps ))
  echo "Animation: $name"
  echo "  Frames: $n at ${fps}fps (~$((dur / 10)).$((dur % 10))s per loop)"
  echo "  Frame 1: ${w}x${h} cells"
  echo "  Folder: $dir"
  echo ""
  printf '%s\n' "${fl[@]}"
  return 0
}

_anim_render() {
  local w="$1" i=0 n=${#_AN_FL[@]} m=${#_AN_INFO[@]} max=0 left="" right=""
  max=$n
  [ "$m" -gt "$max" ] && max=$m
  for ((i = 0; i < max; i++)); do
    left="${_AN_FL[$i]:-}"
    right="${_AN_INFO[$i]:-}"
    printf '%-*s  %s\n' "$w" "$left" "$right"
  done
  return 0
}

anim_play() {
  local name="${1:-}" dir="" fps="" maxf=0 plain=0 dt="0.125" i=0 total=0 printed=0 w=0 l="" key=""
  shift || true
  while [ $# -gt 0 ]; do
    case "$1" in
      --fps)    fps="${2:-}"; shift 2 ;;
      --fps=*)  fps="${1#--fps=}"; shift ;;
      --frames) maxf="${2:-0}"; shift 2 ;;
      --frames=*) maxf="${1#--frames=}"; shift ;;
      --plain|-p|--no-alt) plain=1; shift ;;
      *) shift ;;
    esac
  done
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  local -a fr=()
  mapfile -t fr < <(_anim_frames_of "$dir")
  if [ "${#fr[@]}" -eq 0 ]; then
    err "'$name' has no frames yet"
    return 1
  fi
  if ! is_numeric "$fps" || [ "$fps" -lt 1 ] || [ "$fps" -gt 60 ]; then
    fps=$(_anim_fps_of "$dir")
  fi
  is_numeric "$maxf" || maxf=0
  # Never loop forever when output is piped or redirected.
  if [ ! -t 1 ] && [ "$maxf" -eq 0 ]; then
    maxf=1
  fi
  _AN_INFO=()
  if [ "${FF_ANIM_NO_INFO:-0}" -eq 0 ]; then
    mapfile -t _AN_INFO < <(fastfetch --config "$CONFIG_FILE" --logo none --pipe false 2>/dev/null || true)
  fi
  total=${#fr[@]}
  _AN_FL=()
  mapfile -t _AN_FL < "${fr[0]}"
  for l in "${_AN_FL[@]}"; do
    [ "${#l}" -gt "$w" ] && w=${#l}
  done
  [ "$w" -lt 1 ] && w=1
  printf -v dt '0.%03d' $((1000 / fps))
  if [ "$plain" -eq 0 ] && [ -t 1 ]; then
    _alt_enter
    _cursor_hide
    printf '\033[2J'
  fi
  while :; do
    for ((i = 0; i < total; i++)); do
      mapfile -t _AN_FL < "${fr[$i]}"
      if [ "$plain" -eq 1 ]; then
        _anim_render "$w"
        echo "--- frame $((i + 1))/$total ---"
      else
        printf '\033[H'
        _anim_render "$w"
        printf '\033[J'
      fi
      printed=$((printed + 1))
      if [ "$maxf" -gt 0 ] && [ "$printed" -ge "$maxf" ]; then
        break 2
      fi
      if [ "$plain" -eq 0 ] && [ -t 0 ]; then
        key=""
        if read -rsn1 -t "$dt" key 2>/dev/null < /dev/tty; then
          case "$key" in
            q|Q) break 2 ;;
            " ") read -rsn1 -t 1000000 key 2>/dev/null < /dev/tty || true ;;
          esac
        fi
      fi
    done
  done
  if [ "$plain" -eq 0 ] && [ -t 1 ]; then
    _alt_leave
    _cursor_show
  fi
  return 0
}

anim_render() {
  local name="" out="" effect="rainbow" fps="" dir="" total=0 i=0 card="" tmpd="" size=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --effect)   effect="${2:-rainbow}"; shift 2 ;;
      --effect=*) effect="${1#--effect=}"; shift ;;
      --fps)      fps="${2:-}"; shift 2 ;;
      --fps=*)    fps="${1#--fps=}"; shift ;;
      -h|--help)  anim_usage; return 0 ;;
      -*)         shift ;;
      *)
        if [ -z "$name" ]; then
          name="$1"
        elif [ -z "$out" ]; then
          out="$1"
        fi
        shift ;;
    esac
  done
  [ -n "$name" ] || { echo "Usage: ff anim render <name> [out.gif] [--effect rainbow|scan|fire|none] [--fps N]"; return 1; }
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  local -a fr=()
  mapfile -t fr < <(_anim_frames_of "$dir")
  total=${#fr[@]}
  [ "$total" -gt 0 ] || { err "'$name' has no frames yet"; return 1; }
  if ! is_numeric "$fps" || [ "$fps" -lt 2 ] || [ "$fps" -gt 60 ]; then
    fps=$(_anim_fps_of "$dir")
  fi
  case "$effect" in
    rainbow|scan|fire|none) ;;
    *) effect="rainbow" ;;
  esac
  [ -n "$out" ] || out="$HOME/${name}.gif"
  _record_im >/dev/null 2>&1 || { err "ff anim render needs ImageMagick"; return 1; }
  command -v ffmpeg >/dev/null 2>&1 || { err "ff anim render needs ffmpeg"; return 1; }
  tmpd=$(mktemp -d "${TMPDIR:-/tmp}/ffanim.XXXXXX") || { err "Could not create a temp folder"; return 1; }
  CLEANUP_FILES+=("$tmpd")
  for ((i = 0; i < total; i++)); do
    card=$(fastfetch --config "$CONFIG_FILE" --logo-type file --logo "${fr[$i]}" --pipe true 2>/dev/null || true)
    card=$(printf '%s\n' "$card" | sed -e $'s/\033\\[[0-9;]*[a-zA-Z]//g' -e 's/\\[[0-9;]*m//g')
    _card_raster "$card" "$tmpd/f_$(printf '%04d' "$i").png" "$effect" "$i" "$total" \
      || { err "ImageMagick could not render frame $i"; return 1; }
  done
  _card_encode "$tmpd" "$fps" "$out" || { err "ffmpeg could not write $out"; return 1; }
  [ -f "$out" ] || { err "No output file was written"; return 1; }
  size=$(du -h "$out" 2>/dev/null | cut -f1)
  ok "Saved $out (${size:-?}) - $total frames at ${fps}fps"
  return 0
}

anim_activate() {
  local name="${1:-}" dir=""
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  if [ "$(_anim_frame_count "$dir")" -eq 0 ]; then
    err "'$name' has no frames yet"
    return 1
  fi
  printf '%s\n' "$name" > "$ACTIVE_ANIM_FILE" 2>/dev/null || { err "Could not save the active animation"; return 1; }
  ok "Animation '$name' is now your logo (run 'ff')"
  info "Turn it off with: ff anim off"
  return 0
}

anim_off() {
  rm -f "$ACTIVE_ANIM_FILE" 2>/dev/null || true
  ok "Animation turned off (your normal logo is back)"
  return 0
}

anim_remove() {
  local name="${1:-}" dir="" active=""
  dir=$(_anim_resolve "$name") || { err "No such animation: $name"; return 1; }
  active=$(_anim_active_name)
  rm -rf "$dir" || { err "Could not remove $dir"; return 1; }
  if [ "$active" = "$name" ]; then
    rm -f "$ACTIVE_ANIM_FILE" 2>/dev/null || true
  fi
  ok "Removed animation '$name'"
  return 0
}

anim_cmd() {
  local sub="${1:-list}"
  shift || true
  case "$sub" in
    list|ls)              anim_list ;;
    new|create)           anim_new "$@" ;;
    add|frame|append)     anim_add "$@" ;;
    import|load)          anim_import "$@" ;;
    show|info)            anim_show "$@" ;;
    play|preview|run)     anim_play "$@" ;;
    render|gif|export)    anim_render "$@" ;;
    set|use|on|apply)     anim_activate "$@" ;;
    off|clear|none|stop)  anim_off ;;
    remove|rm|delete|del) anim_remove "$@" ;;
    help|-h|--help)       anim_usage ;;
    *) err "Unknown anim subcommand: $sub"; anim_usage; return 1 ;;
  esac
}

