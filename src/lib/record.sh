# ── Share Card Recorder (ff record) ──────────────────────────
_record_im() {
  if command -v convert >/dev/null 2>&1; then
    printf 'convert'
  elif command -v magick >/dev/null 2>&1; then
    printf 'magick'
  else
    return 1
  fi
}

_record_font() {
  local im="$1" f=""
  f=$("$im" -list font 2>/dev/null | sed -n 's/^[[:space:]]*Font: \(.*[Mm]ono[A-Za-z0-9-]*\)$/\1/p' | head -n 1)
  if [ -z "$f" ]; then
    f=$("$im" -list font 2>/dev/null | sed -n 's/^[[:space:]]*Font: //p' | head -n 1)
  fi
  printf '%s' "$f"
}

_hue_hex() {
  local h="${1:-0}" seg=0 f=0 r=40 g=40 b=40
  h=$((h % 360))
  [ "$h" -lt 0 ] && h=$((h + 360))
  seg=$((h / 60))
  f=$(((h % 60) * 255 / 60))
  case "$seg" in
    0) r=255; g=$f;   b=40 ;;
    1) r=$((255 - f)); g=255; b=40 ;;
    2) r=40;  g=255;  b=$f ;;
    3) r=40;  g=$((255 - f)); b=255 ;;
    4) r=$f;   g=40;  b=255 ;;
    *) r=255; g=40;  b=$((255 - f)) ;;
  esac
  printf '#%02x%02x%02x' "$r" "$g" "$b"
}

record_usage() {
  cat <<'RECHELP'
ff record - save your fetch as a shareable image or animation

  ff record [out.gif] [--fps N] [--seconds N] [--frames N] [--effect rainbow|scan|fire|none]

  out.gif  animated GIF by default; use .mp4/.webm for video
  --fps N      frames per second (2-60, default 10)
  --seconds N  length of the loop (default 3)
  --effect X   colour animation (rainbow, scan, fire, none)

Needs ImageMagick and ffmpeg.
RECHELP
}

# Shared card renderer: text -> PNG frame -> GIF/MP4
_card_text() {
  local card=""
  card=$(fastfetch --config "$CONFIG_FILE" --pipe true 2>/dev/null || true)
  # Pipe mode drops the ESC byte of colour blocks but keeps "[40m", so strip that debris.
  card=$(printf '%s\n' "$card" | sed -e $'s/\033\\[[0-9;]*[a-zA-Z]//g' -e 's/\\[[0-9;]*m//g')
  [ -n "$card" ] || return 1
  printf '%s' "$card"
}

_card_raster() {
  local text="$1" png="$2" effect="${3:-rainbow}" fidx="${4:-0}" ftot="${5:-1}"
  local imname="" font="" maxlen=0 nlines=0 pad=26 cw=9 ch=18 W=0 H=0
  local accent="#89b4fa" cfgc="" row=0 l="" color=""
  imname=$(_record_im) || return 1
  font=$(_record_font "$imname")
  local -a lines=()
  mapfile -t lines <<< "$text"
  for l in "${lines[@]}"; do
    [ "${#l}" -gt "$maxlen" ] && maxlen=${#l}
  done
  [ "$maxlen" -gt 0 ] || return 1
  [ "$maxlen" -gt 200 ] && maxlen=200
  nlines=${#lines[@]}
  W=$((maxlen * cw + pad * 2))
  H=$((nlines * ch + pad * 2))
  cfgc=$(jq_read -r '.logo.color."1" // ""' "$CONFIG_FILE" 2>/dev/null || true)
  case "$cfgc" in
    \#[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]) accent="$cfgc" ;;
  esac
  local -a args=(-size "${W}x${H}" "xc:#0e1116" -pointsize 14)
  [ -n "$font" ] && args+=(-font "$font")
  for l in "${lines[@]}"; do
    if [ -n "$l" ]; then
      case "$effect" in
        none)  color="$accent" ;;
        fire)  color=$(_hue_hex $((20 + row * 4 - fidx * 6))) ;;
        scan)  color=$(_hue_hex $((row * 5 + fidx * 12))) ;;
        *)     color=$(_hue_hex $((row * 14 + fidx * 9))) ;;
      esac
      args+=(-fill "$color" -annotate "+${pad}+$((pad + row * ch + 12))" "$l")
    fi
    row=$((row + 1))
  done
  "$imname" "${args[@]}" "$png" 2>/dev/null || return 1
  return 0
}

_card_encode() {
  local dir="$1" fps="$2" out="$3"
  command -v ffmpeg >/dev/null 2>&1 || return 1
  case "$out" in
    *.mp4|*.mkv|*.webm)
      ffmpeg -y -loglevel error -framerate "$fps" -i "$dir/f_%04d.png" -pix_fmt yuv420p "$out" ;;
    *)
      ffmpeg -y -loglevel error -framerate "$fps" -i "$dir/f_%04d.png" \
        -vf "split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3" \
        -loop 0 "$out" ;;
  esac
}

record_card() {
  local out="" fps=10 secs=3 frames=0 effect="rainbow" imname=""
  local card="" tmpd="" f=0 size=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --fps)      fps="${2:-10}"; shift 2 ;;
      --fps=*)    fps="${1#--fps=}"; shift ;;
      --seconds|--secs)  secs="${2:-3}"; shift 2 ;;
      --seconds=*|--secs=*) secs="${1#*=}"; shift ;;
      --frames)   frames="${2:-0}"; shift 2 ;;
      --frames=*) frames="${1#--frames=}"; shift ;;
      --effect)   effect="${2:-rainbow}"; shift 2 ;;
      --effect=*) effect="${1#--effect=}"; shift ;;
      -h|--help|help) record_usage; return 0 ;;
      -*) err "Unknown option: $1"; record_usage; return 1 ;;
      *) [ -z "$out" ] && out="$1"; shift ;;
    esac
  done
  is_numeric "$fps" && [ "$fps" -ge 2 ] && [ "$fps" -le 60 ] || fps=10
  is_numeric "$secs" && [ "$secs" -ge 1 ] && [ "$secs" -le 60 ] || secs=3
  is_numeric "$frames" || frames=0
  [ "$frames" -lt 2 ] && frames=$((fps * secs))
  [ "$frames" -gt 600 ] && frames=600
  case "$effect" in
    rainbow|scan|fire|none) ;;
    *) effect="rainbow" ;;
  esac
  imname=$(_record_im) || { err "ff record needs ImageMagick (install 'imagemagick', then run 'ff doctor --fix')"; return 1; }
  if ! command -v ffmpeg >/dev/null 2>&1; then
    err "ff record needs ffmpeg (install 'ffmpeg', then run 'ff doctor --fix')"
    return 1
  fi
  [ -n "$out" ] || out="$HOME/fastfetch-card.gif"
  card=$(_card_text) || { err "fastfetch printed nothing to record"; return 1; }
  tmpd=$(mktemp -d "${TMPDIR:-/tmp}/ffrecord.XXXXXX") || { err "Could not create a temp folder"; return 1; }
  CLEANUP_FILES+=("$tmpd")
  for ((f = 0; f < frames; f++)); do
    _card_raster "$card" "$tmpd/f_$(printf '%04d' "$f").png" "$effect" "$f" "$frames" \
      || { err "ImageMagick could not render frame $f"; return 1; }
  done
  _card_encode "$tmpd" "$fps" "$out" || { err "ffmpeg could not write $out"; return 1; }
  if [ ! -f "$out" ]; then
    err "No output file was written"
    return 1
  fi
  size=$(du -h "$out" 2>/dev/null | cut -f1)
  ok "Saved $out (${size:-?}) - $frames frames at ${fps}fps"
  info "Effect '$effect'. Share the file, or embed it in a README."
  return 0
}

