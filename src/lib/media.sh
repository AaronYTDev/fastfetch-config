# ── Image & Animated GIF rendering (Kitty / Chafa) ───────────
get_kitty() {
  local t; t=$(jq_read -r '.logo.type // "auto"' "$CONFIG_FILE")
  case "$t" in
    kitty|kitty-direct|kitty-icat) echo "enabled ($t)";;
    *) echo "disabled";;
  esac
}

get_image() {
  local t; t=$(jq_read -r '.logo.type // "auto"' "$CONFIG_FILE")
  if is_image_type "$t"; then echo "enabled ($t)"; else echo "disabled"; fi
}

set_chafa() {
  local mode="$1" name="${2:-}"
  case "$mode" in
    on|enable|chafa)    _set_image_type chafa "$name" ;;
    raw|chafaRaw)       _set_image_type chafaRaw "$name" ;;
    off|disable|auto)
      jq_apply '.logo.type = "auto" | .logo.source = "" | del(.logo.width, .logo.height, .logo.preserveAspectRatio, .logo.chafa)'
      echo "Image rendering disabled (logo type set to auto)" ;;
    *)
      echo "Unknown mode: $mode" ;;
  esac
}

set_kitty() {
  local mode="$1" name="${2:-}"
  local src_hint="$name"
  if [ -z "$src_hint" ]; then
    src_hint=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
  fi
  case "$mode" in
    on|enable|auto-kitty)
      local best; best=$(_best_kitty_type "$src_hint")
      _set_image_type "$best" "$name" ;;
    icat|kitty-icat)
      _set_image_type kitty-icat "$name" ;;
    direct|kitty-direct)
      _set_image_type kitty-direct "$name" ;;
    protocol|kitty)
      _set_image_type kitty "$name" ;;
    off|disable|auto)
      set_chafa off ;;
    *)
      echo "Unknown mode: $mode" ;;
  esac
}

set_gif() {
  local raw="${1:-}" path=""
  [ -z "$raw" ] && { echo "Usage: fastfetch-config gif <file|play [--audio] [file]>"; return 1; }
  if ! path=$(_resolve_logo_file "$raw" 1); then
    echo "File not found: $raw"
    return 1
  fi
  local preferred=""
  if in_kitty; then
    preferred=$(_best_kitty_type "$path")
  else
    preferred="chafa"
  fi
  set_logo "$path" "$preferred"
}

# Render an animated GIF, animated WebP, APNG, or video right inside Fastfetch's logo area
# (side-by-side with system info) for non-Kitty terminals using cached chafa frames + DEC sync.
# Returns 0 if rendered animated, or 1 to let caller fall back to static fastfetch.
_render_gif_in_logo_area() {
  local src="$1"
  shift
  command -v chafa &>/dev/null || return 1
  local im_cmd="" id_cmd="" has_ffmpeg=0
  command -v ffmpeg &>/dev/null && has_ffmpeg=1
  if command -v magick &>/dev/null; then
    im_cmd="magick"
    id_cmd="magick identify"
  elif command -v convert &>/dev/null; then
    im_cmd="convert"
    command -v identify &>/dev/null && id_cmd="identify"
  fi
  if is_video_ext "$src"; then
    [ "$has_ffmpeg" -eq 1 ] || return 1
  else
    [ -n "$im_cmd" ] || [ "$has_ffmpeg" -eq 1 ] || return 1
  fi

  local cols="" lines="" info_w="" cw="" ch="" bw="" bh=""
  _term_dims
  cols="$TERM_COLS"
  lines="$TERM_LINES"

  # Capture colored Fastfetch system info lines (without logo)
  local mod_cnt=""
  mod_cnt=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 1)
  local -a info_lines=()
  local line=""
  if [ "${mod_cnt:-0}" -gt 0 ]; then
    while IFS= read -r line; do
      info_lines+=("$line")
    done < <(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe false "$@" 2>/dev/null)
  fi
  local n_info=${#info_lines[@]}

  # Measure actual visible width of info lines (0 when all info modules are removed)
  if [ "$n_info" -eq 0 ]; then
    info_w=0
  else
    info_w=$(printf '%s\n' "${info_lines[@]}" \
      | awk '{ gsub(/\033\[[0-9;?]*[a-zA-Z]/, ""); if (length($0) > m) m = length($0) } END { print m+0 }')
    [ "${info_w:-0}" -lt 20 ] && info_w=40
  fi

  local pos="" pad_top="0" pad_left="0" pad_right="4" cfg_w="" cfg_h=""
  IFS=$'\x1f' read -r pos pad_top pad_left pad_right cfg_w cfg_h < <(
    jq_read -r '[.logo.position // "left", (.logo.padding.top // 0 | tostring), (.logo.padding.left // 0 | tostring), (.logo.padding.right // 4 | tostring), (.logo.width // "" | tostring), (.logo.height // "" | tostring)] | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf 'left\x1f0\x1f0\x1f4\x1f\x1f'
  )
  [ -z "$pos" ] && pos="left"
  is_numeric "$pad_top" || pad_top=0
  is_numeric "$pad_left" || pad_left=0
  is_numeric "$pad_right" || pad_right=4

  # Keep chafa animated box slightly compact (~82%) next to info, or wider in logo-only mode
  if [ "$n_info" -eq 0 ]; then
    cw=$(( (cols - pad_left - 2) * 88 / 100 ))
    [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 64 ] && cw=64
    ch=$(( (lines - pad_top - 3) * 88 / 100 ))
    [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 28 ] && ch=28
  elif [ "$pos" = "top" ]; then
    cw=$(( (cols - pad_left - 2) * 82 / 100 ))
    [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 48 ] && cw=48
    ch=$(( (lines - n_info - 5) * 82 / 100 ))
    [ "$ch" -lt 6 ] && ch=6;   [ "$ch" -gt 20 ] && ch=20
  else
    cw=$(( (cols - info_w - pad_left - pad_right - 2) * 82 / 100 ))
    [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 44 ] && cw=44
    ch=$(( (lines - pad_top - 4) * 82 / 100 ))
    [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 24 ] && ch=24
  fi
  if is_numeric "$cfg_w" && [ "$cfg_w" -lt "$cw" ]; then cw="$cfg_w"; fi
  if is_numeric "$cfg_h" && [ "$cfg_h" -lt "$ch" ]; then ch="$cfg_h"; fi
  read -r bw bh < <(_calc_image_box "$src" "$cw" "$ch")

  # Cache coalesced chafa frames on disk so repeat `ff` runs start instantaneously
  local gif_cache_root="$CONFIG_DIR/.gif_cache"
  local mtime="" fsize="" safe_base="" cache_dir=""
  mtime=$(stat_mtime "$src")
  fsize=$(wc -c < "$src" 2>/dev/null | tr -d '[:space:]' || echo 0)
  safe_base=$(basename "$src" | tr -cd 'a-zA-Z0-9._-')
  cache_dir="$gif_cache_root/${safe_base}_${mtime}_${fsize}_${bw}x${bh}_v2"

  if [ ! -f "$cache_dir/.ready" ]; then
    mkdir -p "$gif_cache_root"
    local old_dirs=""
    old_dirs=$(ls -1dt "$gif_cache_root"/*/ 2>/dev/null | tail -n +7 || true)
    if [ -n "$old_dirs" ]; then
      while IFS= read -r od; do [ -n "$od" ] && rm -rf "$od" 2>/dev/null || true; done <<< "$old_dirs"
    fi
    rm -rf "$cache_dir"
    mkdir -p "$cache_dir"

    if is_video_ext "$src"; then
      # Extract full short video @ 12fps (>8s videos use live streaming instead)
      if ! ffmpeg -v error -y -i "$src" -vf "fps=12,scale='min(320,iw)':-1:flags=lanczos" "$cache_dir/raw_%04d.png" 2>/dev/null; then
        rm -rf "$cache_dir"
        return 1
      fi
      # 12fps ~= 8 centiseconds per frame
      : > "$cache_dir/delays.txt"
      local vf=""
      for vf in "$cache_dir"/raw_*.png; do
        [ -f "$vf" ] && echo "8" >> "$cache_dir/delays.txt"
      done
    else
      local extracted=0
      if [ -n "$im_cmd" ]; then
        if "$im_cmd" "${src}[0-299]" -coalesce "$cache_dir/raw_%04d.png" 2>/dev/null; then
          extracted=1
          if [ -n "$id_cmd" ]; then
            $id_cmd -format '%T\n' "${src}[0-299]" 2>/dev/null > "$cache_dir/delays.txt" || true
          fi
        fi
      fi
      if [ "$extracted" -eq 0 ] && [ "$has_ffmpeg" -eq 1 ]; then
        if ffmpeg -v error -y -i "$src" -vf "fps=12" "$cache_dir/raw_%04d.png" 2>/dev/null; then
          extracted=1
        fi
      fi
      if [ "$extracted" -eq 0 ]; then
        rm -rf "$cache_dir"
        return 1
      fi
    fi

    local -a raw_frames=()
    local rf=""
    for rf in "$cache_dir"/raw_*.png; do
      [ -f "$rf" ] && raw_frames+=("$rf")
    done
    # Single-frame file: no animation needed, fall back to normal fastfetch
    if [ "${#raw_frames[@]}" -le 1 ]; then
      rm -rf "$cache_dir"
      return 1
    fi

    local idx=0 fnum=""
    for rf in "${raw_frames[@]}"; do
      printf -v fnum '%04d' "$idx"
      chafa --animate=off -f symbols --size="${bw}x${bh}" "$rf" 2>/dev/null \
        | sed $'s/\033\\[K//g; s/\r//g' > "$cache_dir/frame_${fnum}.txt" || true
      rm -f "$rf"
      idx=$((idx + 1))
    done
    : > "$cache_dir/.ready"
  fi

  local -a frame_files=() frame_delays=()
  local ff_f=""
  for ff_f in "$cache_dir"/frame_*.txt; do
    [ -f "$ff_f" ] && frame_files+=("$ff_f")
  done
  local n_frames=${#frame_files[@]}
  [ "$n_frames" -le 1 ] && return 1

  if [ -f "$cache_dir/delays.txt" ]; then
    local dl=""
    while IFS= read -r dl; do
      dl="${dl//[^0-9]/}"
      [ -z "$dl" ] || [ "$dl" -lt 3 ] && dl=8
      frame_delays+=("$dl")
    done < "$cache_dir/delays.txt"
  fi

  local actual_h=""
  actual_h=$(wc -l < "${frame_files[0]}" 2>/dev/null | tr -d '[:space:]' || echo "$bh")
  [ "${actual_h:-0}" -lt 1 ] && actual_h="$bh"

  local total_h=0 info_col=$(( pad_left + bw + pad_right + 1 ))
  local left_pad_str=""
  [ "$pad_left" -gt 0 ] && printf -v left_pad_str '%*s' "$pad_left" ""

  if [ "$pos" = "top" ]; then
    total_h=$(( pad_top + actual_h + 1 + n_info ))
  else
    local logo_h=$(( pad_top + actual_h ))
    total_h=$(( logo_h > n_info ? logo_h : n_info ))
  fi

  local i=0
  for ((i = 0; i <= total_h; i++)); do printf '\n'; done
  printf '\033[%dA\r' $(( total_h + 1 ))

  local gif_stop=0
  trap 'gif_stop=1' INT TERM
  printf '\033[?25l'

  local fidx=0 r=0 fline="" delay_cs=8 delay_sec="0.08" buf=""
  local -a flines=()
  while [ "$gif_stop" -eq 0 ]; do
    flines=()
    while IFS= read -r fline; do
      flines+=("$fline")
    done < "${frame_files[$fidx]}"

    buf=$'\033[?2026h'
    if [ "$pos" = "top" ]; then
      for ((r = 0; r < pad_top; r++)); do buf+=$'\033[K\n'; done
      for ((r = 0; r < actual_h; r++)); do
        buf+="${left_pad_str}${flines[$r]:-}"$'\033[0m\033[K\n'
      done
      buf+=$'\033[K\n'
      for ((r = 0; r < n_info; r++)); do
        buf+="${info_lines[$r]:-}"$'\033[0m\033[K\n'
      done
    else
      for ((r = 0; r < total_h; r++)); do
        local gr=$(( r - pad_top ))
        if [ "$gr" -ge 0 ] && [ "$gr" -lt "${#flines[@]}" ]; then
          buf+="${left_pad_str}${flines[$gr]}"$'\033[0m'
        fi
        if [ "$r" -lt "$n_info" ]; then
          buf+=$'\033['"${info_col}G${info_lines[$r]}"$'\033[0m'
        fi
        buf+=$'\033[K\n'
      done
    fi
    buf+=$'\033[2m  (playing in logo area - press any key to stop)\033[0m\033[K'
    buf+=$'\033[?2026l'
    printf '%s' "$buf"

    delay_cs="${frame_delays[$fidx]:-8}"
    delay_sec=$(awk -v cs="$delay_cs" 'BEGIN { d = cs / 100.0; if (d < 0.03) d = 0.08; printf "%.2f", d }')

    local rrc=0
    read -rsn1 -t "$delay_sec" _ </dev/tty 2>/dev/null || rrc=$?
    if [ "$rrc" -eq 0 ]; then
      break
    elif [ "$rrc" -eq 2 ]; then
      sleep "$delay_sec" 2>/dev/null || sleep 1
    fi

    [ "$gif_stop" -ne 0 ] && break
    printf '\033[%dA\r' "$total_h"
    fidx=$(( (fidx + 1) % n_frames ))
  done

  printf '\r\033[K\033[?25h'
  trap - INT TERM
  return 0
}

# Audio playback helpers for `ff --audio` (supports ffplay, mpv, cvlc, paplay, pw-play, aplay, afplay)
FF_AUDIO_PIDS=()

_video_has_audio() {
  local src="$1"
  command -v ffprobe &>/dev/null || return 0
  local has=""
  has=$(ffprobe -v error -select_streams a -show_entries stream=index -of csv=p=0 "$src" 2>/dev/null | head -n 1 || true)
  [ -n "$has" ]
}

_detect_audio_player() {
  if command -v ffplay &>/dev/null; then echo "ffplay"; return 0; fi
  if command -v mpv &>/dev/null; then echo "mpv"; return 0; fi
  if command -v cvlc &>/dev/null; then echo "cvlc"; return 0; fi
  if command -v ffmpeg &>/dev/null; then
    if command -v paplay &>/dev/null; then echo "paplay"; return 0; fi
    if command -v pw-play &>/dev/null; then echo "pw-play"; return 0; fi
    if command -v aplay &>/dev/null; then echo "aplay"; return 0; fi
  fi
  if command -v afplay &>/dev/null; then echo "afplay"; return 0; fi
  return 1
}

_now_ms() {
  if [ -n "${EPOCHREALTIME:-}" ]; then
    local t="$EPOCHREALTIME"
    local s="${t%%.*}" us="${t#*.}"
    us="${us}000"
    printf '%s%s' "$s" "${us:0:3}"
  else
    echo 0
  fi
}

_parse_time_sec() {
  local raw="${1:-}"
  [ -z "$raw" ] && { echo ""; return 0; }
  awk -v s="$raw" 'BEGIN {
    n = split(s, a, ":")
    if (n == 3) val = a[1]*3600 + a[2]*60 + a[3]
    else if (n == 2) val = a[1]*60 + a[2]
    else val = a[1] + 0
    if (val < 0) val = 0
    if (val == int(val)) printf "%d", val
    else printf "%.2f", val
  }' 2>/dev/null || echo ""
}

_start_video_audio() {
  local src="$1" sdir="$2" player="" vol="${FF_AUDIO_VOL:-100}" lmode="${FF_VIDEO_LOOP:-1}" spd="${FF_VIDEO_SPEED:-1}"
  local st_s="" dur_s=""
  st_s=$(_parse_time_sec "${FF_VIDEO_START:-}")
  dur_s=$(_parse_time_sec "${FF_VIDEO_DURATION:-}")
  case "$spd" in 0.5|0.75|1|1.0|1.25|1.5|2|2.0) ;; *) spd="1" ;; esac
  FF_AUDIO_PIDS=()
  _video_has_audio "$src" || return 1
  player=$(_detect_audio_player 2>/dev/null || true)
  [ -z "$player" ] && return 2
  case "$player" in
    ffplay)
      local ff_loop=0
      [ "$lmode" -eq 0 ] && ff_loop=1
      local -a fargs=(-nodisp -vn -loglevel quiet -volume "$vol" -loop "$ff_loop")
      [ -n "$st_s" ] && fargs+=(-ss "$st_s")
      [ -n "$dur_s" ] && fargs+=(-t "$dur_s")
      [ "$spd" != "1" ] && [ "$spd" != "1.0" ] && fargs+=(-af "atempo=${spd}")
      ffplay "${fargs[@]}" "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    mpv)
      local mpv_loop="--loop-file=inf"
      [ "$lmode" -eq 0 ] && mpv_loop="--loop-file=no"
      local -a margs=(--no-video "$mpv_loop" "--volume=$vol" "--speed=$spd" --really-quiet --no-terminal)
      [ -n "$st_s" ] && margs+=("--start=$st_s")
      [ -n "$dur_s" ] && margs+=("--length=$dur_s")
      mpv "${margs[@]}" "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    cvlc)
      local -a vargs=(--no-video "--rate=$spd" --quiet)
      [ "$lmode" -eq 1 ] && vargs+=(--loop) || vargs+=(--play-and-exit)
      [ -n "$st_s" ] && vargs+=("--start-time=$st_s")
      [ -n "$dur_s" ] && vargs+=("--run-time=$dur_s")
      cvlc "${vargs[@]}" "$src" </dev/null >/dev/null 2>&1 &
      FF_AUDIO_PIDS+=($!) ;;
    paplay|pw-play|aplay)
      local fifo="$sdir/audio.pcm"
      rm -f "$fifo" 2>/dev/null || true
      mkfifo "$fifo" 2>/dev/null || return 2
      local sloop="-1" af_flt="volume=${vol}/100"
      [ "$lmode" -eq 0 ] && sloop="0"
      [ "$spd" != "1" ] && [ "$spd" != "1.0" ] && af_flt="atempo=${spd},${af_flt}"
      local -a ffa=(-v error -nostdin -stream_loop "$sloop")
      [ -n "$st_s" ] && ffa+=(-ss "$st_s")
      [ -n "$dur_s" ] && ffa+=(-t "$dur_s")
      ffmpeg "${ffa[@]}" -i "$src" -vn -af "$af_flt" -f s16le -acodec pcm_s16le -ar 44100 -ac 2 - >"$fifo" 2>/dev/null &
      FF_AUDIO_PIDS+=($!)
      case "$player" in
        paplay)  paplay --raw --format=s16le --rate=44100 --channels=2 "$fifo" </dev/null >/dev/null 2>&1 & ;;
        pw-play) pw-play --raw --format=s16 --rate=44100 --channels=2 "$fifo" </dev/null >/dev/null 2>&1 & ;;
        aplay)   aplay -q -f S16_LE -r 44100 -c 2 -t raw "$fifo" </dev/null >/dev/null 2>&1 & ;;
      esac
      FF_AUDIO_PIDS+=($!) ;;
    afplay)
      (
        _ap=0
        trap 'kill "$_ap" 2>/dev/null || true; exit 0' TERM INT
        while true; do
          afplay "$src" </dev/null >/dev/null 2>&1 &
          _ap=$!
          wait "$_ap" 2>/dev/null || break
          [ "$lmode" -eq 0 ] && break
        done
      ) &
      FF_AUDIO_PIDS+=($!) ;;
  esac
  return 0
}

_stop_video_audio() {
  local pid=""
  for pid in ${FF_AUDIO_PIDS[@]+"${FF_AUDIO_PIDS[@]}"}; do
    [ -n "$pid" ] && kill -CONT "$pid" 2>/dev/null || true
    [ -n "$pid" ] && kill -TERM "$pid" 2>/dev/null || true
  done
  for pid in ${FF_AUDIO_PIDS[@]+"${FF_AUDIO_PIDS[@]}"}; do
    [ -n "$pid" ] && wait "$pid" 2>/dev/null || true
  done
  FF_AUDIO_PIDS=()
}

# Detect native source video FPS (capped to 60 for smooth zero-waste 60fps streaming)
_video_fps() {
  local src="$1" rate=""
  if command -v ffprobe &>/dev/null; then
    rate=$(ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of default=nw=1:nk=1 "$src" 2>/dev/null | head -n 1 || true)
    if [ -n "$rate" ]; then
      local val=""
      val=$(awk -v r="$rate" 'BEGIN {
        n = split(r, a, "/")
        fps = (n == 2 && a[2]+0 > 0) ? (a[1]+0)/(a[2]+0) : (a[1]+0)
        if (fps < 1 || fps > 240) exit
        if (fps > 60) fps = 60
        printf "%d", int(fps + 0.5)
      }' 2>/dev/null || true)
      if is_numeric "${val:-}" && [ "$val" -ge 1 ]; then
        echo "$val"
        return 0
      fi
    fi
  fi
  echo 60
}

# Ultra-smooth 60fps direct Kitty Graphics Protocol RGB24 streamer (Python 3 + /dev/shm RAM double-buffer).
# Works in Kitty, Ghostty, WezTerm, Konsole, and Warp with ZERO kitten forks and locked monotonic A/V sync.
_stream_video_kitty_60fps() {
  local src="$1" bw="$2" bh="$3" logo_row="$4" logo_col="$5" fps="$6" play_audio="$7" stream_dir="$8" hint_row="${9:-0}"
  command -v python3 &>/dev/null || return 1
  local px="" pw=16 ph=9 out_w=384 out_h=216
  px=$(_image_pixel_dims "$src" 2>/dev/null || true)
  if [ -n "$px" ]; then
    read -r pw ph <<< "$px"
  fi
  if is_numeric "${pw:-}" && is_numeric "${ph:-}" && [ "$pw" -gt 0 ] && [ "$ph" -gt 0 ]; then
    local max_w=420 max_h=300
    if [ "${bw:-0}" -gt 54 ] || [ "${bh:-0}" -gt 26 ]; then
      max_w=560; max_h=360
    fi
    if [ $(( max_w * ph )) -le $(( max_h * pw )) ]; then
      out_w="$max_w"
      out_h=$(( max_w * ph / pw ))
    else
      out_h="$max_h"
      out_w=$(( max_h * pw / ph ))
    fi
    out_w=$(( (out_w / 2) * 2 ))
    out_h=$(( (out_h / 2) * 2 ))
    [ "$out_w" -lt 16 ] && out_w=16
    [ "$out_h" -lt 16 ] && out_h=16
  fi

  local aplayer=""
  if [ "$play_audio" -eq 1 ] && _video_has_audio "$src"; then
    aplayer=$(_detect_audio_player 2>/dev/null || true)
  fi
  local shm_base="$stream_dir"
  [ -d /dev/shm ] && [ -w /dev/shm ] && shm_base="/dev/shm"

  local st_s="" dur_s=""
  st_s=$(_parse_time_sec "${FF_VIDEO_START:-}")
  dur_s=$(_parse_time_sec "${FF_VIDEO_DURATION:-}")
  python3 - "$src" "$out_w" "$out_h" "$bw" "$bh" "$logo_row" "$logo_col" "$fps" "$aplayer" "$shm_base" "${FF_VIDEO_LOOP:-1}" "${FF_AUDIO_VOL:-100}" "$LOGOS_DIR" "${FF_VIDEO_SPEED:-1}" "$hint_row" "$st_s" "$dur_s" << 'PYSTREAM'
#@include src/py/video_stream.py
PYSTREAM
}

# Stream a video of ANY length (seconds to hours!) live right inside Fastfetch's logo area.
# In Kitty-protocol terminals: true 60fps RGB24 RAM double-buffered streaming (zero kitten forks!).
# In other terminals: compact sliding-window chafa streaming (<300KB temp usage).
# Args: src render_mode(kitty|chafa) play_audio(0|1) req_fps(0=auto) [fastfetch_args...]
_stream_video_in_logo_area() {
  local src="$1" render_mode="${2:-chafa}" play_audio="${3:-0}" req_fps="${4:-0}"
  shift 4 2>/dev/null || shift $#
  command -v ffmpeg &>/dev/null || return 1
  if [ "$render_mode" = "kitty" ]; then
    in_kitty || render_mode="chafa"
  fi
  if [ "$render_mode" = "chafa" ]; then
    command -v chafa &>/dev/null || return 1
  fi

  local cols="" lines="" info_w="" cw="" ch="" bw="" bh=""
  _term_dims
  cols="$TERM_COLS"
  lines="$TERM_LINES"

  local mod_cnt=""
  mod_cnt=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 1)
  local -a info_lines=()
  local line=""
  if [ "${mod_cnt:-0}" -gt 0 ]; then
    while IFS= read -r line; do
      info_lines+=("$line")
    done < <(fastfetch --config "$CONFIG_FILE" --logo-type none --pipe false "$@" 2>/dev/null)
  fi
  local n_info=${#info_lines[@]}

  if [ "$n_info" -eq 0 ]; then
    info_w=0
  else
    info_w=$(printf '%s\n' "${info_lines[@]}" \
      | awk '{ gsub(/\033\[[0-9;?]*[a-zA-Z]/, ""); if (length($0) > m) m = length($0) } END { print m+0 }')
    [ "${info_w:-0}" -lt 20 ] && info_w=40
  fi

  local pos="" pad_top="0" pad_left="0" pad_right="4" cfg_w="" cfg_h=""
  IFS=$'\x1f' read -r pos pad_top pad_left pad_right cfg_w cfg_h < <(
    jq_read -r '[.logo.position // "left", (.logo.padding.top // 0 | tostring), (.logo.padding.left // 0 | tostring), (.logo.padding.right // 4 | tostring), (.logo.width // "" | tostring), (.logo.height // "" | tostring)] | join("\u001f")' "$CONFIG_FILE" 2>/dev/null || printf 'left\x1f0\x1f0\x1f4\x1f\x1f'
  )
  [ -z "$pos" ] && pos="left"
  is_numeric "$pad_top" || pad_top=0
  is_numeric "$pad_left" || pad_left=0
  is_numeric "$pad_right" || pad_right=4

  if [ "$render_mode" = "kitty" ]; then
    if [ "$n_info" -eq 0 ]; then
      cw=$(( cols - pad_left - 2 ))
      [ "$cw" -lt 16 ] && cw=16; [ "$cw" -gt 84 ] && cw=84
      ch=$(( lines - pad_top - 3 ))
      [ "$ch" -lt 8 ] && ch=8;   [ "$ch" -gt 38 ] && ch=38
    elif [ "$pos" = "top" ]; then
      cw=$(( cols - pad_left - 2 ))
      [ "$cw" -lt 16 ] && cw=16; [ "$cw" -gt 64 ] && cw=64
      ch=$(( lines - n_info - 5 ))
      [ "$ch" -lt 8 ] && ch=8;   [ "$ch" -gt 28 ] && ch=28
    else
      cw=$(( cols - info_w - pad_left - pad_right - 2 ))
      [ "$cw" -lt 16 ] && cw=16; [ "$cw" -gt 64 ] && cw=64
      ch=$(( lines - pad_top - 4 ))
      [ "$ch" -lt 8 ] && ch=8;   [ "$ch" -gt 34 ] && ch=34
    fi
  else
    # Compact ~82% box for chafa (or larger theater player box when n_info == 0)
    if [ "$n_info" -eq 0 ]; then
      cw=$(( (cols - pad_left - 2) * 88 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 68 ] && cw=68
      ch=$(( (lines - pad_top - 3) * 88 / 100 ))
      [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 30 ] && ch=30
    elif [ "$pos" = "top" ]; then
      cw=$(( (cols - pad_left - 2) * 82 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 48 ] && cw=48
      ch=$(( (lines - n_info - 5) * 82 / 100 ))
      [ "$ch" -lt 6 ] && ch=6;   [ "$ch" -gt 20 ] && ch=20
    else
      cw=$(( (cols - info_w - pad_left - pad_right - 2) * 82 / 100 ))
      [ "$cw" -lt 14 ] && cw=14; [ "$cw" -gt 44 ] && cw=44
      ch=$(( (lines - pad_top - 4) * 82 / 100 ))
      [ "$ch" -lt 7 ] && ch=7;   [ "$ch" -gt 24 ] && ch=24
    fi
  fi
  if is_numeric "$cfg_w" && [ "$cfg_w" -lt "$cw" ]; then cw="$cfg_w"; fi
  if is_numeric "$cfg_h" && [ "$cfg_h" -lt "$ch" ]; then ch="$cfg_h"; fi
  read -r bw bh < <(_calc_image_box "$src" "$cw" "$ch")

  local total_h=0 info_col=$(( pad_left + bw + pad_right + 1 ))
  local left_pad_str=""
  [ "$pad_left" -gt 0 ] && printf -v left_pad_str '%*s' "$pad_left" ""
  if [ "$pos" = "top" ]; then
    total_h=$(( pad_top + bh + 1 + n_info ))
  else
    local logo_h=$(( pad_top + bh ))
    total_h=$(( logo_h > n_info ? logo_h : n_info ))
  fi

  local stream_dir=""
  stream_dir=$(mktemp -d "${TMPDIR:-/tmp}/ff-vid.XXXXXX") || return 1

  # Reserve output block once so terminal scrolls before we anchor cursor coordinates
  local i=0
  for ((i = 0; i <= total_h; i++)); do printf '\n'; done
  printf '\033[%dA\r' $(( total_h + 1 ))

  # For Kitty mode, query anchor cursor row via DSR (\033[6n)
  local logo_x="$pad_left" logo_y=0 logo_row=1 logo_col=$(( pad_left + 1 )) icat_bin="" has_img_id=0 hint_row=0
  if [ "$render_mode" = "kitty" ]; then
    local old_stty="" dsr="" row_str=""
    old_stty=$(stty -g </dev/tty 2>/dev/null || true)
    [ -n "$old_stty" ] && stty -echo -icanon min 0 time 3 </dev/tty 2>/dev/null || true
    printf '\033[6n' >/dev/tty 2>/dev/null || true
    IFS= read -r -d R -t 1 dsr </dev/tty 2>/dev/null || true
    [ -n "$old_stty" ] && stty "$old_stty" </dev/tty 2>/dev/null || true
    row_str="${dsr##*\[}"
    row_str="${row_str%%;*}"
    if is_numeric "${row_str:-}" && [ "$row_str" -ge 1 ]; then
      logo_y=$(( row_str - 1 + pad_top ))
      logo_row=$(( row_str + pad_top ))
      hint_row=$(( row_str + total_h ))
      if command -v kitten &>/dev/null; then
        icat_bin="kitten icat"
      elif command -v kitty &>/dev/null; then
        icat_bin="kitty +kitten icat"
      fi
      [ -n "$icat_bin" ] && { $icat_bin --help 2>&1 | grep -q -- '--image-id' && has_img_id=1 || true; }
    else
      render_mode="chafa"
      command -v chafa &>/dev/null || { rm -rf "$stream_dir"; return 1; }
    fi
  fi

  # Pick target FPS: up to 60fps in Kitty protocol (auto-matched to source FPS), 24fps in chafa
  local fps=24
  if [ "$req_fps" -gt 0 ]; then
    fps="$req_fps"
  elif [ "$render_mode" = "kitty" ]; then
    if command -v python3 &>/dev/null; then
      fps=$(_video_fps "$src")
    else
      fps=20
    fi
  else
    fps=24
  fi

  local -a speed_opts=(0.5 0.75 1 1.25 1.5 2)
  local spd_idx=2 cur_spd="${FF_VIDEO_SPEED:-1}" si_k=0
  for si_k in 0 1 2 3 4 5; do
    [ "${speed_opts[$si_k]}" = "$cur_spd" ] && { spd_idx="$si_k"; break; }
  done
  [ "$cur_spd" = "1.0" ] && { spd_idx=2; cur_spd="1"; }
  [ "$cur_spd" = "2.0" ] && { spd_idx=5; cur_spd="2"; }
  FF_VIDEO_SPEED="${speed_opts[$spd_idx]}"
  cur_spd="$FF_VIDEO_SPEED"

  local status_hint="  (playing @ ${fps}fps ${cur_spd}x - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
  if [ "$play_audio" -eq 1 ]; then
    if ! _video_has_audio "$src"; then
      status_hint="  (playing @ ${fps}fps ${cur_spd}x no audio - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
    elif _detect_audio_player >/dev/null 2>&1; then
      status_hint="  (playing @ ${fps}fps ${cur_spd}x + audio - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
    else
      status_hint="  (playing @ ${fps}fps ${cur_spd}x install ffplay/mpv - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
    fi
  fi

  # In Kitty mode, print Fastfetch text layout ONCE; graphics layer paints independently!
  if [ "$render_mode" = "kitty" ]; then
    printf '\033[?25l'
    local r=0 buf=$'\033[?2026h'
    if [ "$pos" = "top" ]; then
      for ((r = 0; r < pad_top + bh + 1; r++)); do buf+=$'\033[K\n'; done
      for ((r = 0; r < n_info; r++)); do buf+="${info_lines[$r]:-}"$'\033[0m\033[K\n'; done
    else
      for ((r = 0; r < total_h; r++)); do
        if [ "$r" -lt "$n_info" ]; then
          buf+=$'\033['"${info_col}G${info_lines[$r]}"$'\033[0m'
        fi
        buf+=$'\033[K\n'
      done
    fi
    buf+=$'\033[2m'"${status_hint}"$'\033[0m\033[K'
    buf+=$'\033[?2026l'
    printf '%s' "$buf"

    # Fast path: direct 60fps Kitty Graphics Protocol RGB24 streamer (zero kitten forks!)
    if command -v python3 &>/dev/null; then
      _stream_video_kitty_60fps "$src" "$bw" "$bh" "$logo_row" "$logo_col" "$fps" "$play_audio" "$stream_dir" "$hint_row" || true
      rm -rf "$stream_dir" 2>/dev/null || true
      printf '\r\033[K\033[?25h'
      return 0
    fi
    if [ -z "$icat_bin" ]; then
      render_mode="chafa"
      command -v chafa &>/dev/null || { rm -rf "$stream_dir"; printf '\r\033[K\033[?25h'; return 1; }
    fi
  fi

  local scale_w=320
  [ "$render_mode" = "kitty" ] && scale_w=480
  local frame_ms=$(( 1000 / fps ))

  local sloop="-1" ff_pid=0
  [ "${FF_VIDEO_LOOP:-1}" -eq 0 ] && sloop="0"
  _launch_chafa_ff() {
    local spd_val="$1" vf_str="" st_s="" dur_s=""
    st_s=$(_parse_time_sec "${FF_VIDEO_START:-}")
    dur_s=$(_parse_time_sec "${FF_VIDEO_DURATION:-}")
    rm -f "$stream_dir"/f_*.jpg 2>/dev/null || true
    vf_str="fps=${fps},scale='min(${scale_w},iw)':-1:flags=lanczos"
    [ "$spd_val" != "1" ] && vf_str="setpts=PTS/${spd_val},${vf_str}"
    local -a ffc=(-v error -nostdin -stream_loop "$sloop")
    [ -n "$st_s" ] && ffc+=(-ss "$st_s")
    [ -n "$dur_s" ] && ffc+=(-t "$dur_s")
    ffmpeg "${ffc[@]}" -i "$src" \
      -vf "$vf_str" -q:v 4 "$stream_dir/f_%06d.jpg" >/dev/null 2>&1 &
    ff_pid=$!
  }
  _launch_chafa_ff "$cur_spd"

  local vid_stop=0 ff_paused=0 audio_started=0 audio_active=0 start_ms=0
  _stream_cleanup() {
    _stop_video_audio
    if [ "${ff_pid:-0}" -gt 0 ]; then
      kill -CONT "$ff_pid" 2>/dev/null || true
      kill -TERM "$ff_pid" 2>/dev/null || true
      wait "$ff_pid" 2>/dev/null || true
    fi
    rm -rf "$stream_dir" 2>/dev/null || true
  }
  trap 'vid_stop=1' INT TERM HUP
  printf '\033[?25l'

  local cur_idx=1 fcur="" fnext="" fhi="" flo="" wait_t=0 rrc=0 kch="" need_rewind=0
  while [ "$vid_stop" -eq 0 ]; do
    printf -v fcur  '%s/f_%06d.jpg' "$stream_dir" "$cur_idx"
    printf -v fnext '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 1 ))
    printf -v fhi   '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 14 ))
    printf -v flo   '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 6 ))

    if [ -f "$fhi" ] && [ "$ff_paused" -eq 0 ]; then
      kill -STOP "$ff_pid" 2>/dev/null || true
      ff_paused=1
    elif [ ! -f "$flo" ] && [ "$ff_paused" -eq 1 ]; then
      kill -CONT "$ff_pid" 2>/dev/null || true
      ff_paused=0
    fi

    wait_t=0
    while [ "$vid_stop" -eq 0 ] && [ ! -f "$fnext" ]; do
      if [ "$ff_paused" -eq 1 ]; then
        kill -CONT "$ff_pid" 2>/dev/null || true
        ff_paused=0
      fi
      if ! kill -0 "$ff_pid" 2>/dev/null; then
        [ -f "$fcur" ] && break
        vid_stop=1
        break
      fi
      rrc=0
      IFS= read -rsn1 -t 0.02 kch </dev/tty 2>/dev/null || rrc=$?
      [ "$rrc" -eq 0 ] && { vid_stop=1; break; }
      [ "$rrc" -eq 2 ] && sleep 0.02 2>/dev/null || true
      wait_t=$((wait_t + 1))
      [ "$wait_t" -gt 200 ] && { vid_stop=1; break; }
    done
    [ "$vid_stop" -ne 0 ] && break
    [ -f "$fcur" ] || { cur_idx=$((cur_idx + 1)); continue; }

    if [ "$audio_started" -eq 0 ]; then
      audio_started=1
      start_ms=$(_now_ms)
      if [ "$play_audio" -eq 1 ]; then
        _start_video_audio "$src" "$stream_dir" && audio_active=1 || audio_active=0
      fi
    fi

    if [ "$render_mode" = "kitty" ]; then
      printf '\033[?2026h' >/dev/tty 2>/dev/null || true
      if [ "$has_img_id" -eq 1 ]; then
        $icat_bin --stdin=no --transfer-mode=file --image-id=42069 --place="${bw}x${bh}@${logo_x}x${logo_y}" "$fcur" >/dev/tty 2>/dev/null || true
      else
        $icat_bin --stdin=no --transfer-mode=file --place="${bw}x${bh}@${logo_x}x${logo_y}" "$fcur" >/dev/tty 2>/dev/null || true
      fi
      printf '\033[?2026l' >/dev/tty 2>/dev/null || true
    else
      local -a flines=()
      local fline="" r=0 buf=$'\033[?2026h'
      while IFS= read -r fline; do
        flines+=("$fline")
      done < <(chafa --animate=off -f symbols --size="${bw}x${bh}" "$fcur" 2>/dev/null | sed $'s/\033\\[K//g; s/\r//g')
      if [ "$pos" = "top" ]; then
        for ((r = 0; r < pad_top; r++)); do buf+=$'\033[K\n'; done
        for ((r = 0; r < bh; r++)); do buf+="${left_pad_str}${flines[$r]:-}"$'\033[0m\033[K\n'; done
        buf+=$'\033[K\n'
        for ((r = 0; r < n_info; r++)); do buf+="${info_lines[$r]:-}"$'\033[0m\033[K\n'; done
      else
        for ((r = 0; r < total_h; r++)); do
          local gr=$(( r - pad_top ))
          if [ "$gr" -ge 0 ] && [ "$gr" -lt "${#flines[@]}" ]; then
            buf+="${left_pad_str}${flines[$gr]}"$'\033[0m'
          fi
          if [ "$r" -lt "$n_info" ]; then
            buf+=$'\033['"${info_col}G${info_lines[$r]}"$'\033[0m'
          fi
          buf+=$'\033[K\n'
        done
      fi
      buf+=$'\033[2m'"${status_hint}"$'\033[0m\033[K'
      buf+=$'\033[?2026l'
      printf '%s' "$buf"
    fi

    local sleep_t="0.04"
    if [ "$start_ms" -gt 0 ]; then
      local now_ms=0 target_ms=0 rem_ms=0
      now_ms=$(_now_ms)
      target_ms=$(( start_ms + cur_idx * frame_ms ))
      rem_ms=$(( target_ms - now_ms ))
      if [ "$rem_ms" -gt 5 ]; then
        [ "$rem_ms" -gt 200 ] && rem_ms=200
        printf -v sleep_t '0.%03d' "$rem_ms"
      else
        sleep_t="0.005"
        if [ "$audio_active" -eq 1 ] && [ "$rem_ms" -lt -120 ]; then
          local fskip=""
          printf -v fskip '%s/f_%06d.jpg' "$stream_dir" $(( cur_idx + 2 ))
          if [ -f "$fnext" ] && [ -f "$fskip" ]; then
            rm -f "$fnext" 2>/dev/null || true
            cur_idx=$((cur_idx + 1))
          fi
        fi
      fi
    fi

    rrc=0
    kch=""
    need_rewind=0
    IFS= read -rsn1 -t "$sleep_t" kch </dev/tty 2>/dev/null || rrc=$?
    if [ "$rrc" -eq 0 ]; then
      if [ "$kch" = " " ] || [ "$kch" = "p" ] || [ "$kch" = "P" ]; then
        local p_ms=$(_now_ms) apid=""
        for apid in ${FF_AUDIO_PIDS[@]+"${FF_AUDIO_PIDS[@]}"}; do [ -n "$apid" ] && kill -STOP "$apid" 2>/dev/null || true; done
        while [ "$vid_stop" -eq 0 ]; do
          kch=""
          if IFS= read -rsn1 kch </dev/tty 2>/dev/null; then
            if [ "$kch" = " " ] || [ "$kch" = "p" ] || [ "$kch" = "P" ]; then
              for apid in ${FF_AUDIO_PIDS[@]+"${FF_AUDIO_PIDS[@]}"}; do [ -n "$apid" ] && kill -CONT "$apid" 2>/dev/null || true; done
              [ "$start_ms" -gt 0 ] && [ "$p_ms" -gt 0 ] && start_ms=$(( start_ms + $(_now_ms) - p_ms ))
              break
            else
              vid_stop=1
              break
            fi
          fi
        done
        [ "$vid_stop" -ne 0 ] && break
      elif [ "$kch" = "[" ] || [ "$kch" = "-" ] || [ "$kch" = "]" ] || [ "$kch" = "+" ] || [ "$kch" = "=" ] || [ "$kch" = "r" ] || [ "$kch" = "R" ]; then
        if [ "$kch" = "[" ] || [ "$kch" = "-" ]; then
          [ "$spd_idx" -gt 0 ] && spd_idx=$((spd_idx - 1))
        elif [ "$kch" = "]" ] || [ "$kch" = "+" ] || [ "$kch" = "=" ]; then
          [ "$spd_idx" -lt 5 ] && spd_idx=$((spd_idx + 1))
        fi
        FF_VIDEO_SPEED="${speed_opts[$spd_idx]}"
        cur_spd="$FF_VIDEO_SPEED"
        _stop_video_audio
        if [ "${ff_pid:-0}" -gt 0 ]; then
          kill -CONT "$ff_pid" 2>/dev/null || true
          kill -TERM "$ff_pid" 2>/dev/null || true
          wait "$ff_pid" 2>/dev/null || true
        fi
        ff_paused=0
        _launch_chafa_ff "$cur_spd"
        audio_started=0
        audio_active=0
        start_ms=0
        cur_idx=1
        need_rewind=1
        status_hint="  (speed ${cur_spd}x @ ${fps}fps - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)"
      elif [ "$kch" = "c" ] || [ "$kch" = "C" ]; then
        if [ -f "$fcur" ]; then
          mkdir -p "$LOGOS_DIR"
          local _sbase="${src##*/}"; _sbase="${_sbase%.*}"; _sbase=$(printf '%s' "$_sbase" | tr -cd 'A-Za-z0-9._-')
          local _sfile="snap_${_sbase:-video}_$(date +%s 2>/dev/null || echo $$).png"
          if ffmpeg -v error -y -i "$fcur" "$LOGOS_DIR/$_sfile" >/dev/null 2>&1; then
            status_hint="  (saved snapshot: logos/${_sfile})"
          else
            _sfile="${_sfile%.png}.jpg"
            cp -f "$fcur" "$LOGOS_DIR/$_sfile" 2>/dev/null && status_hint="  (saved snapshot: logos/${_sfile})"
          fi
        fi
      else
        break
      fi
    elif [ "$rrc" -eq 2 ]; then
      sleep "$sleep_t" 2>/dev/null || sleep 1
    fi

    [ "$need_rewind" -eq 0 ] && rm -f "$fcur" 2>/dev/null || true
    [ "$vid_stop" -ne 0 ] && break
    [ "$render_mode" = "chafa" ] && printf '\033[%dA\r' "$total_h"
    [ "$need_rewind" -eq 0 ] && cur_idx=$((cur_idx + 1))
  done

  _stream_cleanup
  printf '\r\033[K\033[?25h'
  trap - INT TERM HUP
  return 0
}

play_gif_fetch() {
  local src="" raw="${1:-}" play_audio="${2:-0}" req_fps="${3:-0}"
  if [ -n "$raw" ]; then
    raw=$(_expand_path "$raw")
    src=$(_resolve_logo_file "$raw" 1 || true)
    if [ -z "$src" ] || [ ! -f "$src" ]; then
      echo "File not found: $raw" >&2
      return 1
    fi
  else
    raw=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
    [ -n "$raw" ] && src=$(_resolve_logo_file "$raw" 1 || true)
  fi
  if [ -z "$src" ] || [ ! -f "$src" ]; then
    echo "No GIF or video logo set yet. Set one first with: ff logo /path/to/file.gif (or .mp4/.webp)"
    return 1
  fi
  if is_video_ext "$src"; then
    local v_mode="chafa"
    in_kitty && v_mode="kitty"
    _stream_video_in_logo_area "$src" "$v_mode" "$play_audio" "$req_fps" && return 0
  fi
  if in_kitty_native && has_kitten; then
    local play_src="" dims="" axis="" bw="" bh=""
    play_src=$(_prepare_media_for_fastfetch "$src" "kitty-icat" "auto" 2>/dev/null || echo "$src")
    dims=$(logo_fit_dims kitty-icat "$src" 2>/dev/null || true)
    if [ -n "$dims" ]; then
      read -r axis bw bh <<< "$dims"
    fi
    [ -z "$bw" ] && bw=36
    [ -z "$bh" ] && bh=18
    fastfetch --config "$CONFIG_FILE" --logo-type kitty-icat --logo "$play_src" --logo-width "$bw" --logo-height "$bh" --pipe false 2>&1 || true
    return 0
  fi
  if _render_gif_in_logo_area "$src"; then
    return 0
  fi
  if command -v chafa &>/dev/null; then
    local cols="" lines="" bw="" bh="" play_src=""
    play_src=$(_prepare_media_for_fastfetch "$src" "chafa" "static" 2>/dev/null || echo "$src")
    _term_dims
    cols="$TERM_COLS"
    lines="$TERM_LINES"
    read -r bw bh < <(_calc_image_box "$src" $(( cols * 4 / 10 )) $(( lines * 6 / 10 )))
    echo -e "${C_DIM}Playing animated media via chafa (press Ctrl+C to stop)...${C_RST}"
    chafa --animate=on --size="${bw}x${bh}" "$play_src" || true
    return 0
  fi
  warn "Animated media playback requires Kitty (kitten icat) or chafa + imagemagick/ffmpeg."
  return 1
}

FF_IS_IMAGE=0
FF_RUNTIME_LOGO_TYPE=""
FF_CFG_LOADED=""
FF_CFG_TYPE="auto"
FF_CFG_SRC=""
FF_CFG_POS="left"

FF_CFG_SIG=""
_read_logo_cfg_fast() {
  local sig="" csig="" ct="" cs="" cp=""
  # Reuse the memoised signature so a warm run does not fork a subshell here.
  if [ -n "$_FF_SIG_CACHE" ] && [ "$_FF_SIG_CACHE_FILE" = "$CONFIG_FILE" ]; then
    sig="$_FF_SIG_CACHE"
  else
    sig=$(_file_sig "$CONFIG_FILE")
  fi
  FF_CFG_SIG="$sig"
  if [ -f "$FAST_META" ]; then
    IFS=$'\x1f' read -r csig ct cs cp < "$FAST_META" 2>/dev/null || true
    if [ "$csig" = "$sig" ] && [ -n "$ct" ]; then
      FF_CFG_TYPE="$ct"
      FF_CFG_SRC="$cs"
      FF_CFG_POS="${cp:-left}"
      FF_CFG_LOADED=1
      return 0
    fi
  fi
  IFS=$'\x1f' read -r FF_CFG_TYPE FF_CFG_SRC FF_CFG_POS < <(
    jq_read -r '[.logo.type // "auto", .logo.source // "", .logo.position // "left"] | map(tostring) | join("\u001f")' "$CONFIG_FILE"
  )
  [ -z "$FF_CFG_TYPE" ] && FF_CFG_TYPE="auto"
  [ -z "$FF_CFG_POS" ] && FF_CFG_POS="left"
  FF_CFG_LOADED=1
  printf '%s\x1f%s\x1f%s\x1f%s\n' "$sig" "$FF_CFG_TYPE" "$FF_CFG_SRC" "$FF_CFG_POS" > "$FAST_META" 2>/dev/null || true
}

auto_logo_mode() {
  local src="" t="" resolved=""
  # Read first so _heal_os_off can reuse the config signature without a second stat.
  _read_logo_cfg_fast
  _heal_os_off
  t="$FF_CFG_TYPE"; src="$FF_CFG_SRC"
  FF_IS_IMAGE=0
  FF_RUNTIME_LOGO_TYPE=""
  if [ -n "$src" ] && resolved=$(_resolve_logo_file "$src" 1); then
    src="$resolved"
  fi
  if [ -n "$src" ] && [ -f "$src" ] && is_media_ext "$src"; then
    FF_IS_IMAGE=1
    if in_kitty; then
      case "$t" in
        chafaRaw|iterm|sixel)
          return 0 ;;
        kitty-icat)
          has_kitten || FF_RUNTIME_LOGO_TYPE=$(_best_kitty_type "$src")
          return 0 ;;
        kitty-direct)
          if { is_gif_ext "$src" || is_video_ext "$src" || is_webp_ext "$src"; } && has_kitten; then
            FF_RUNTIME_LOGO_TYPE="kitty-icat"
          elif ! is_png_ext "$src"; then
            FF_RUNTIME_LOGO_TYPE=$(_best_kitty_type "$src")
          fi
          return 0 ;;
        kitty)
          if { is_gif_ext "$src" || is_video_ext "$src" || is_webp_ext "$src"; } && has_kitten; then
            FF_RUNTIME_LOGO_TYPE="kitty-icat"
          elif in_kitty_native && has_kitten; then
            FF_RUNTIME_LOGO_TYPE="kitty-icat"
          fi
          return 0 ;;
        *)
          FF_RUNTIME_LOGO_TYPE=$(_best_kitty_type "$src")
          return 0 ;;
      esac
    else
      case "$t" in
        chafa|chafaRaw|iterm|sixel) return 0 ;;
        *) FF_RUNTIME_LOGO_TYPE="chafa"; return 0 ;;
      esac
    fi
  else
    if is_image_type "$t"; then
      FF_RUNTIME_LOGO_TYPE="auto"
    fi
  fi
}

# Auto-heal configs where an earlier version saved "OS: off" ({type:"custom", key:"OS", format:"off"})
_heal_os_off() {
  [ -f "$CONFIG_FILE" ] || return 0
  # Skip the two greps on every run when this exact config file was already healed.
  local sig="" prev=""
  sig="${FF_CFG_SIG:-}"
  [ -n "$sig" ] || sig=$(_file_sig "$CONFIG_FILE")
  if [ -f "$OS_HEAL_SIG" ]; then
    IFS= read -r prev < "$OS_HEAL_SIG" 2>/dev/null || prev=""
    [ "$prev" = "$sig" ] && return 0
  fi
  if grep -Fq '"OS"' "$CONFIG_FILE" 2>/dev/null && grep -Eiq '"format"[[:space:]]*:[[:space:]]*"(off|hide|none|disable)"' "$CONFIG_FILE" 2>/dev/null; then
    _SKIP_UNDO=1
    jq_apply '
      .modules = [.modules[] | select(if (type == "object" and .type == "custom" and .key == "OS" and ((.format // "" | ascii_downcase) | IN("off","hide","none","disable"))) then false else true end)] |
      if ([.modules[] | select(if type == "string" then (. != "separator" and . != "break") else (.type != "separator" and .type != "break") end)] | length) == 0 then
        .modules = [] | .logo.printRemaining = true
      else . end
    ' 2>/dev/null || true
    _SKIP_UNDO=0
    sig=$(_file_sig "$CONFIG_FILE")
  fi
  printf '%s\n' "$sig" > "$OS_HEAL_SIG" 2>/dev/null || true
}

clear_all_modules() {
  jq_apply '.modules = [] | .logo.printRemaining = true'
  echo "All info modules removed (Logo-Only / YouTube Player mode). Run 'ff preset default' to restore."
}

