# ── YouTube Video Logo + OS Title + Interactive Search TUI ──
YT_INDEX_FILE="$CONFIG_DIR/.yt_index"
YT_HIST_FILE="$CONFIG_DIR/.yt_history"
YT_COOKIE_CFG="$CONFIG_DIR/.yt_cookies"
YT_COOKIE_AUTO="$CONFIG_DIR/.yt_cookies_auto"
YT_LOCAL_BIN="$CONFIG_DIR/.bin/yt-dlp"

_yt_find_bin() {
  if [ -x "$YT_LOCAL_BIN" ]; then
    echo "$YT_LOCAL_BIN"
    return 0
  elif command -v yt-dlp &>/dev/null; then
    echo "yt-dlp"
    return 0
  elif command -v youtube-dl &>/dev/null; then
    echo "youtube-dl"
    return 0
  fi
  return 1
}

_yt_is_ytdlp() {
  [[ "${1:-}" == *yt-dlp* ]]
}

# Auto-download latest official standalone yt-dlp into ~/.config/fastfetch/.bin/yt-dlp
# when distro yt-dlp is missing or outdated and blocked by YouTube player API changes.
_yt_bootstrap_latest_bin() {
  local channel="${1:-latest}"
  local repo="yt-dlp/yt-dlp"
  [ "$channel" = "nightly" ] && repo="yt-dlp/yt-dlp-nightly-builds"
  mkdir -p "$CONFIG_DIR/.bin"
  local arch="" url="https://github.com/${repo}/releases/latest/download/yt-dlp"
  arch=$(uname -m 2>/dev/null || echo "")
  local os_s=""
  os_s=$(uname -s 2>/dev/null || echo "Linux")
  if [ "$os_s" = "Darwin" ]; then
    url="https://github.com/${repo}/releases/latest/download/yt-dlp_macos"
  elif [ "$arch" = "x86_64" ] || [ "$arch" = "amd64" ]; then
    url="https://github.com/${repo}/releases/latest/download/yt-dlp_linux"
  elif [ "$arch" = "aarch64" ] || [ "$arch" = "arm64" ]; then
    url="https://github.com/${repo}/releases/latest/download/yt-dlp_linux_aarch64"
  fi
  echo "Updating local yt-dlp extractor ($channel)..."
  local tmp_bin="$YT_LOCAL_BIN.tmp.$$"
  if curl -fsSL --connect-timeout 8 --max-time 45 "$url" -o "$tmp_bin" 2>/dev/null && [ -s "$tmp_bin" ]; then
    chmod +x "$tmp_bin" 2>/dev/null || true
    mv -f "$tmp_bin" "$YT_LOCAL_BIN"
    "$YT_LOCAL_BIN" --rm-cache-dir >/dev/null 2>&1 || true
    return 0
  fi
  rm -f "$tmp_bin" 2>/dev/null || true
  return 1
}

_YT_RT_ARGS=()
_yt_populate_runtime_args() {
  local bin="${1:-yt-dlp}"
  _YT_RT_ARGS=()
  _yt_is_ytdlp "$bin" || return 0
  local help_txt=""
  help_txt=$("$bin" --help 2>/dev/null || true)
  if printf '%s' "$help_txt" | grep -q -- '--remote-components'; then
    _YT_RT_ARGS+=(--remote-components "ejs:github")
  fi
  if printf '%s' "$help_txt" | grep -q -- '--js-runtimes'; then
    local js_rt=""
    if command -v deno &>/dev/null; then
      js_rt="deno"
    elif command -v node &>/dev/null; then
      js_rt="node"
    elif command -v nodejs &>/dev/null; then
      js_rt="node:$(command -v nodejs)"
    elif command -v bun &>/dev/null; then
      js_rt="bun"
    elif command -v qjs &>/dev/null; then
      js_rt="quickjs"
    fi
    [ -n "$js_rt" ] && _YT_RT_ARGS+=(--js-runtimes "$js_rt")
  fi
}

# Detect installed browser cookie stores (supports native, Flatpak, Snap, Zen, LibreWolf, Floorp, Firefox, Brave, Chrome, Chromium, Vivaldi, Edge)
_yt_list_browser_cookie_specs() {
  local -a specs=()
  local seen="|"
  _add_spec() {
    local s="$1"
    [[ "$seen" == *"|$s|"* ]] && return 0
    seen+="${s}|"
    specs+=("$s")
  }

  # 1. User-configured or previously verified working browser spec first
  if [ -n "${FF_YT_BROWSER:-}" ]; then
    _add_spec "$FF_YT_BROWSER"
  fi
  if [ -f "$YT_COOKIE_CFG" ]; then
    local cfg_s=""
    IFS= read -r cfg_s < "$YT_COOKIE_CFG" 2>/dev/null || true
    [ -n "$cfg_s" ] && [[ "$cfg_s" != file:* ]] && _add_spec "$cfg_s"
  fi
  if [ -f "$YT_COOKIE_AUTO" ]; then
    local auto_s=""
    IFS= read -r auto_s < "$YT_COOKIE_AUTO" 2>/dev/null || true
    [ -n "$auto_s" ] && _add_spec "$auto_s"
  fi

  # 2. Scan existing browser profile directories on disk (Linux + macOS + Flatpak + Snap)
  [ -d "$HOME/.mozilla/firefox" ] && _add_spec "firefox"
  [ -d "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox" ] && _add_spec "firefox:$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox"
  [ -d "$HOME/snap/firefox/common/.mozilla/firefox" ] && _add_spec "firefox:$HOME/snap/firefox/common/.mozilla/firefox"
  [ -d "$HOME/.zen" ] && _add_spec "firefox:$HOME/.zen"
  [ -d "$HOME/.var/app/app.zen_browser.zen/.zen" ] && _add_spec "firefox:$HOME/.var/app/app.zen_browser.zen/.zen"
  [ -d "$HOME/.librewolf" ] && _add_spec "firefox:$HOME/.librewolf"
  [ -d "$HOME/.var/app/io.gitlab.librewolf-community/.librewolf" ] && _add_spec "firefox:$HOME/.var/app/io.gitlab.librewolf-community/.librewolf"
  [ -d "$HOME/.floorp" ] && _add_spec "firefox:$HOME/.floorp"
  [ -d "$HOME/.waterfox" ] && _add_spec "firefox:$HOME/.waterfox"
  [ -d "$HOME/.config/BraveSoftware/Brave-Browser" ] && _add_spec "brave"
  [ -d "$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser" ] && _add_spec "brave:$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser"
  [ -d "$HOME/.config/chromium" ] && _add_spec "chromium"
  [ -d "$HOME/.var/app/org.chromium.Chromium/config/chromium" ] && _add_spec "chromium:$HOME/.var/app/org.chromium.Chromium/config/chromium"
  [ -d "$HOME/snap/chromium/common/chromium" ] && _add_spec "chromium:$HOME/snap/chromium/common/chromium"
  [ -d "$HOME/.config/google-chrome" ] && _add_spec "chrome"
  [ -d "$HOME/.var/app/com.google.Chrome/config/google-chrome" ] && _add_spec "chrome:$HOME/.var/app/com.google.Chrome/config/google-chrome"
  [ -d "$HOME/.config/vivaldi" ] && _add_spec "vivaldi"
  [ -d "$HOME/.config/microsoft-edge" ] && _add_spec "edge"
  [ -d "$HOME/.config/opera" ] && _add_spec "opera"
  # macOS paths
  [ -d "$HOME/Library/Application Support/Firefox" ] && _add_spec "firefox"
  [ -d "$HOME/Library/Application Support/Zen" ] && _add_spec "firefox:$HOME/Library/Application Support/Zen"
  [ -d "$HOME/Library/Application Support/BraveSoftware/Brave-Browser" ] && _add_spec "brave"
  [ -d "$HOME/Library/Application Support/Google/Chrome" ] && _add_spec "chrome"
  [ -d "$HOME/Library/Application Support/Chromium" ] && _add_spec "chromium"

  local sp=""
  for sp in "${specs[@]}"; do
    printf '%s\n' "$sp"
  done
}

_yt_get_cookie_file() {
  if [ -n "${FF_YT_COOKIES:-}" ] && [ -s "$FF_YT_COOKIES" ]; then
    printf '%s' "$FF_YT_COOKIES"
    return 0
  fi
  if [ -f "$YT_COOKIE_CFG" ]; then
    local cfg_s=""
    IFS= read -r cfg_s < "$YT_COOKIE_CFG" 2>/dev/null || true
    if [[ "$cfg_s" == file:* ]]; then
      local cf="${cfg_s#file:}"
      [ -s "$cf" ] && { printf '%s' "$cf"; return 0; }
    elif [ -s "$cfg_s" ]; then
      printf '%s' "$cfg_s"
      return 0
    fi
  fi
  if [ -s "$CONFIG_DIR/cookies.txt" ]; then
    printf '%s' "$CONFIG_DIR/cookies.txt"
    return 0
  fi
  return 1
}

manage_youtube_cookies() {
  local sub="${1:-}"
  case "$sub" in
    ""|status|detect)
      echo "YouTube Authentication & Cookie Status:"
      local cf=""
      if cf=$(_yt_get_cookie_file); then
        echo "  Active cookie file: $cf"
      fi
      if [ -f "$YT_COOKIE_CFG" ]; then
        echo "  Configured source:  $(cat "$YT_COOKIE_CFG" 2>/dev/null)"
      elif [ -f "$YT_COOKIE_AUTO" ]; then
        echo "  Auto-detected:      $(cat "$YT_COOKIE_AUTO" 2>/dev/null)"
      fi
      local -a bspecs=()
      local bs=""
      while IFS= read -r bs; do
        [ -n "$bs" ] && bspecs+=("$bs")
      done < <(_yt_list_browser_cookie_specs)
      if [ "${#bspecs[@]}" -gt 0 ]; then
        echo "  Detected browsers:  ${bspecs[*]}"
      else
        echo "  Detected browsers:  (none in standard paths)"
      fi
      echo ""
      echo "Usage:"
      echo "  ff youtube cookies <firefox|brave|chrome|chromium|zen|librewolf|vivaldi|edge>"
      echo "  ff youtube cookies /path/to/cookies.txt"
      echo "  ff youtube cookies auto      (auto-detect browser cookies & player bypass)"
      return 0 ;;
    auto|reset|clear)
      rm -f "$YT_COOKIE_CFG" "$YT_COOKIE_AUTO" 2>/dev/null || true
      echo "Reset YouTube cookies to automatic detection."
      return 0 ;;
    *)
      mkdir -p "$CONFIG_DIR"
      if [ -f "$sub" ]; then
        local abs_c=""
        abs_c=$(cd "$(dirname "$sub")" 2>/dev/null && pwd)/$(basename "$sub")
        printf 'file:%s\n' "$abs_c" > "$YT_COOKIE_CFG"
        echo "Saved YouTube cookies.txt file -> $abs_c"
      else
        local norm_b="$sub"
        case "$sub" in
          firefox)
            if [ ! -d "$HOME/.mozilla/firefox" ] && [ ! -d "$HOME/Library/Application Support/Firefox" ]; then
              if [ -d "$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox" ]; then
                norm_b="firefox:$HOME/.var/app/org.mozilla.firefox/.mozilla/firefox"
              elif [ -d "$HOME/snap/firefox/common/.mozilla/firefox" ]; then
                norm_b="firefox:$HOME/snap/firefox/common/.mozilla/firefox"
              fi
            fi ;;
          zen)
            if [ -d "$HOME/.zen" ]; then norm_b="firefox:$HOME/.zen"
            elif [ -d "$HOME/.var/app/app.zen_browser.zen/.zen" ]; then norm_b="firefox:$HOME/.var/app/app.zen_browser.zen/.zen"
            elif [ -d "$HOME/Library/Application Support/Zen" ]; then norm_b="firefox:$HOME/Library/Application Support/Zen"
            fi ;;
          librewolf)
            if [ -d "$HOME/.librewolf" ]; then norm_b="firefox:$HOME/.librewolf"
            elif [ -d "$HOME/.var/app/io.gitlab.librewolf-community/.librewolf" ]; then norm_b="firefox:$HOME/.var/app/io.gitlab.librewolf-community/.librewolf"
            fi ;;
          floorp) [ -d "$HOME/.floorp" ] && norm_b="firefox:$HOME/.floorp" ;;
          waterfox) [ -d "$HOME/.waterfox" ] && norm_b="firefox:$HOME/.waterfox" ;;
          brave)
            if [ ! -d "$HOME/.config/BraveSoftware/Brave-Browser" ] && [ -d "$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser" ]; then
              norm_b="brave:$HOME/.var/app/com.brave.Browser/config/BraveSoftware/Brave-Browser"
            fi ;;
          chrome)
            if [ ! -d "$HOME/.config/google-chrome" ] && [ -d "$HOME/.var/app/com.google.Chrome/config/google-chrome" ]; then
              norm_b="chrome:$HOME/.var/app/com.google.Chrome/config/google-chrome"
            fi ;;
          chromium)
            if [ ! -d "$HOME/.config/chromium" ]; then
              if [ -d "$HOME/.var/app/org.chromium.Chromium/config/chromium" ]; then
                norm_b="chromium:$HOME/.var/app/org.chromium.Chromium/config/chromium"
              elif [ -d "$HOME/snap/chromium/common/chromium" ]; then
                norm_b="chromium:$HOME/snap/chromium/common/chromium"
              fi
            fi ;;
        esac
        printf '%s\n' "$norm_b" > "$YT_COOKIE_CFG"
        printf '%s\n' "$norm_b" > "$YT_COOKIE_AUTO"
        echo "Saved preferred YouTube cookie browser -> $norm_b"
      fi
      return 0 ;;
  esac
}

_yt_print_missing() {
  echo "Error: yt-dlp is required for 'ff youtube'."
  echo "Install it with one of:"
  echo "  Arch:   sudo pacman -S yt-dlp"
  echo "  Debian: sudo apt install yt-dlp"
  echo "  Fedora: sudo dnf install yt-dlp"
  echo "  macOS:  brew install yt-dlp"
  echo "  NixOS:  nix profile install nixpkgs#yt-dlp"
  echo "  pipx:   pipx install yt-dlp"
}

# Produce a clean, human-readable filename from a YouTube video title
_yt_safe_filename() {
  local raw="${1:-}" out=""
  out=$(printf '%s' "$raw" \
    | tr '\t\r\n' '   ' \
    | sed -e 's/[?*<>"]//g' \
          -e 's/[\/\\:|]/-/g' \
          -e 's/[[:cntrl:]]//g' \
          -e 's/  */ /g' \
          -e 's/^[. -]*//' \
          -e 's/[. -]*$//' \
    | cut -c1-72 \
    | sed -e 's/[. -]*$//')
  [ -z "$out" ] && out="YouTube Video"
  printf '%s' "$out"
}

_yt_index_lookup() {
  local want_id="${1:-}" iid="" ifile="" ititle="" ichan="" idur=""
  [ -n "$want_id" ] && [ -f "$YT_INDEX_FILE" ] || return 1
  while IFS=$'\t' read -r iid ifile ititle ichan idur; do
    if [ "$iid" = "$want_id" ] && [ -n "$ifile" ] && [ -s "$LOGOS_DIR/$ifile" ]; then
      printf '%s' "$LOGOS_DIR/$ifile"
      return 0
    fi
  done < "$YT_INDEX_FILE"
  return 1
}

_yt_index_save() {
  local vid_id="$1" fname="$2" title="$3" chan="${4:-}" dur="${5:-}"
  mkdir -p "$CONFIG_DIR"
  local clean_t="" clean_c="" clean_d=""
  clean_t=$(printf '%s' "$title" | tr '\t\r\n' '   ')
  clean_c=$(printf '%s' "$chan"  | tr '\t\r\n' '   ')
  clean_d=$(printf '%s' "$dur"   | tr '\t\r\n' '   ')
  local tmp="$CONFIG_DIR/.yt_index.tmp.$$"
  {
    printf '%s\t%s\t%s\t%s\t%s\n' "$vid_id" "$fname" "$clean_t" "$clean_c" "$clean_d"
    if [ -f "${YT_INDEX_FILE:-}" ]; then
      local iid="" rest=""
      while IFS=$'\t' read -r iid rest; do
        [ -n "$iid" ] && [ "$iid" != "$vid_id" ] && printf '%s\t%s\n' "$iid" "$rest"
      done < "$YT_INDEX_FILE"
    fi
  } > "$tmp" 2>/dev/null && mv -f "$tmp" "$YT_INDEX_FILE" || rm -f "$tmp"
}

_yt_hist_save() {
  local q="${1:-}"
  [ -z "$q" ] && return 0
  mkdir -p "$CONFIG_DIR"
  local tmp="$CONFIG_DIR/.yt_hist.tmp.$$"
  {
    printf '%s\n' "$q"
    if [ -f "$YT_HIST_FILE" ]; then
      grep -Fvx "$q" "$YT_HIST_FILE" 2>/dev/null | head -n 9 || true
    fi
  } > "$tmp" 2>/dev/null && mv -f "$tmp" "$YT_HIST_FILE" || rm -f "$tmp"
}

_yt_fmt_views() {
  local v="${1:-}"
  if ! is_numeric "$v"; then
    echo ""; return 0
  fi
  if [ "$v" -ge 1000000000 ]; then
    awk -v n="$v" 'BEGIN { printf "%.1fB", n/1000000000 }'
  elif [ "$v" -ge 1000000 ]; then
    awk -v n="$v" 'BEGIN { printf "%.1fM", n/1000000 }'
  elif [ "$v" -ge 1000 ]; then
    awk -v n="$v" 'BEGIN { printf "%.1fK", n/1000 }'
  else
    printf '%s' "$v"
  fi
}

_yt_fmt_dur() {
  local ds="${1:-}" sec="${2:-}"
  if [ -n "$ds" ] && [ "$ds" != "NA" ] && [ "$ds" != "None" ] && [ "$ds" != "null" ]; then
    printf '%s' "$ds"
    return 0
  fi
  sec="${sec%%.*}"
  if is_numeric "${sec:-}" && [ "$sec" -gt 0 ]; then
    local h=$(( sec / 3600 )) m=$(( (sec % 3600) / 60 )) s=$(( sec % 60 ))
    if [ "$h" -gt 0 ]; then
      printf '%d:%02d:%02d' "$h" "$m" "$s"
    else
      printf '%d:%02d' "$m" "$s"
    fi
    return 0
  fi
  echo "live"
}

_yt_preview_thumbnail() {
  local vid_id="$1" vid_title="$2"
  local tmp_jpg=""
  tmp_jpg=$(mktemp "${TMPDIR:-/tmp}/ff-yt-thumb.XXXXXX.jpg" 2>/dev/null || echo "${TMPDIR:-/tmp}/ff-yt-thumb-$$.jpg")
  CLEANUP_FILES+=("$tmp_jpg")
  _cursor_show
  printf '\033[2J\033[H'
  echo -e "${C_CYAN_B}${C_BOLD}Thumbnail Preview:${C_RST} ${C_WHITE}${vid_title}${C_RST}"
  echo -e "${C_DIM}Fetching thumbnail...${C_RST}"
  if curl -fsSL --connect-timeout 6 --max-time 12 "https://i.ytimg.com/vi/${vid_id}/hqdefault.jpg" -o "$tmp_jpg" 2>/dev/null && [ -s "$tmp_jpg" ]; then
    printf '\033[2J\033[H'
    echo -e "${C_CYAN_B}${C_BOLD}${vid_title}${C_RST}"
    echo ""
    if in_kitty && has_kitten; then
      kitten icat --align left --place "48x18@2x3" "$tmp_jpg" 2>/dev/null || true
      printf '\033[22;1H'
    elif command -v chafa &>/dev/null; then
      chafa --size=56x20 "$tmp_jpg" 2>/dev/null || true
      echo ""
    else
      echo -e "${C_YELLOW}Install chafa or use Kitty/Ghostty to preview thumbnails.${C_RST}"
    fi
  else
    echo -e "${C_RED}Could not download thumbnail.${C_RST}"
  fi
  rm -f "$tmp_jpg" 2>/dev/null || true
  echo -e "  ${C_DIM}Press any key to return...${C_RST}"
  _read_key
}

_yt_suggest_fetch() {
  local q="${1:-}"
  [ -z "$q" ] && return 0
  command -v curl &>/dev/null || return 0
  local enc="" raw=""
  enc=$(_url_encode "$q")
  raw=$(curl -fsSL --connect-timeout 2 --max-time 3 -A "Mozilla/5.0" \
    "https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&q=${enc}" 2>/dev/null || true)
  [ -n "$raw" ] || return 0
  if command -v python3 &>/dev/null; then
    python3 -c 'import json, sys
try:
    data = json.load(sys.stdin)
    if isinstance(data, list) and len(data) > 1 and isinstance(data[1], list):
        for s in data[1][:8]:
            if isinstance(s, str) and s.strip():
                print(s.strip())
except Exception:
    pass' <<< "$raw" 2>/dev/null || true
  elif command -v jq &>/dev/null; then
    printf '%s' "$raw" | jq -r '.[1][]? // empty' 2>/dev/null | head -n 8 || true
  fi
}

# Fast YouTube search via curl + ytInitialData JSON (~250ms, 5-10x faster than yt-dlp cold start)
_yt_fast_search() {
  local q="$1" lim="${2:-15}"
  command -v curl &>/dev/null && command -v python3 &>/dev/null || return 1
  local enc="" html=""
  enc=$(_url_encode "$q")
  html=$(curl -fsSL --connect-timeout 4 --max-time 8 -H "Accept-Language: en-US,en;q=0.9" \
    -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36" \
    "https://www.youtube.com/results?search_query=${enc}&sp=EgIQAQ%253D%253D" 2>/dev/null || true)
  [ -n "$html" ] || return 1
  python3 -c '
import json, re, sys

lim = max(1, int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 15)
html = sys.stdin.read()

m = re.search(r"(?:var\s+ytInitialData|window\[\x22ytInitialData\x22\])\s*=\s*(\{.*?\});\s*(?:</script>|var\s+)", html, re.S)
if not m:
    idx = html.find("ytInitialData")
    if idx < 0:
        sys.exit(1)
    brace = html.find("{", idx)
    if brace < 0:
        sys.exit(1)
    dec = json.JSONDecoder()
    data, _ = dec.raw_decode(html[brace:])
else:
    data = json.loads(m.group(1))

def text_of(obj):
    if not isinstance(obj, dict):
        return ""
    if "simpleText" in obj:
        return str(obj["simpleText"])
    if "runs" in obj and isinstance(obj["runs"], list):
        return "".join(str(r.get("text", "")) for r in obj["runs"] if isinstance(r, dict))
    return ""

seen = set()
results = []
stack = [data]
while stack and len(results) < lim:
    cur = stack.pop()
    if isinstance(cur, dict):
        vr = cur.get("videoRenderer")
        if isinstance(vr, dict):
            vid = str(vr.get("videoId") or "").strip()
            title = text_of(vr.get("title")).replace("\t", " ").replace("\n", " ").strip()
            chan = (text_of(vr.get("ownerText")) or text_of(vr.get("longBylineText")) or "YouTube").replace("\t", " ").strip()
            dur = (text_of(vr.get("lengthText")) or "").replace("\t", " ").strip()
            vw = (text_of(vr.get("shortViewCountText")) or text_of(vr.get("viewCountText")) or "").replace("\t", " ").replace(" views", "").replace(" view", "").strip()
            if vid and title and vid not in seen:
                seen.add(vid)
                results.append(f"{vid}\t{title}\t{chan}\t\t{dur}\t0\t{vw}")
            continue
        for v in reversed(list(cur.values())):
            if isinstance(v, (dict, list)):
                stack.append(v)
    elif isinstance(cur, list):
        for v in reversed(cur):
            if isinstance(v, (dict, list)):
                stack.append(v)

if not results:
    sys.exit(1)
for r in results:
    print(r)
' "$lim" <<< "$html"
}

# Fast single-video metadata extractor via curl (oEmbed + watch HTML videoDetails ~250ms)
_yt_fast_meta() {
  local url="$1"
  command -v curl &>/dev/null || return 1
  local vid_id="" title="" chan="" dur=""
  vid_id=$(printf '%s' "$url" | sed -nE 's/.*(v=|youtu\.be\/|shorts\/|live\/)([A-Za-z0-9_-]{11}).*/\2/p' | head -n 1)
  if command -v python3 &>/dev/null && [ -n "$vid_id" ]; then
    local html=""
    html=$(curl -fsSL --connect-timeout 3 --max-time 6 -H "Accept-Language: en-US,en;q=0.9" \
      -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36" \
      "https://www.youtube.com/watch?v=${vid_id}" 2>/dev/null || true)
    if [ -n "$html" ]; then
      IFS=$'\t' read -r title chan dur < <(python3 -c '
import json, re, sys
html = sys.stdin.read()
m = re.search(r"ytInitialPlayerResponse\s*=\s*(\{.*?\});", html, re.S)
if not m:
    idx = html.find("ytInitialPlayerResponse")
    if idx < 0: sys.exit(1)
    b = html.find("{", idx)
    if b < 0: sys.exit(1)
    data, _ = json.JSONDecoder().raw_decode(html[b:])
else:
    data = json.loads(m.group(1))
vd = data.get("videoDetails") or {}
t = str(vd.get("title") or "").replace("\t", " ").replace("\n", " ").strip()
c = str(vd.get("author") or "").replace("\t", " ").replace("\n", " ").strip()
sec_raw = str(vd.get("lengthSeconds") or "").strip()
dur = ""
if sec_raw.isdigit() and int(sec_raw) > 0:
    s = int(sec_raw)
    h, m2, s2 = s // 3600, (s % 3600) // 60, s % 60
    dur = f"{h}:{m2:02d}:{s2:02d}" if h > 0 else f"{m2}:{s2:02d}"
elif vd.get("isLiveContent"):
    dur = "live"
if not t:
    sys.exit(1)
print(f"{t}\t{c}\t{dur}")
' <<< "$html" 2>/dev/null || true)
    fi
  fi
  if [ -z "$title" ]; then
    local oembed=""
    oembed=$(curl -fsSL --connect-timeout 3 --max-time 5 "https://www.youtube.com/oembed?url=${url}&format=json" 2>/dev/null || true)
    if [ -n "$oembed" ]; then
      title=$(printf '%s' "$oembed" | jq -r '.title // ""' 2>/dev/null || true)
      chan=$(printf '%s' "$oembed" | jq -r '.author_name // ""' 2>/dev/null || true)
    fi
  fi
  [ -n "$title" ] || return 1
  printf '%s\t%s\t%s\t%s\n' "${vid_id:-yt}" "$title" "$chan" "$dur"
}

# Interactive Audio Choice Modal when a user clicks or selects a YouTube video
# Sets _YT_MODAL_CHOICE to: "audio" | "muted" | "player" | "apply" | "cancel"
_YT_MODAL_CHOICE="cancel"
_tui_yt_audio_modal() {
  local vid_id="$1" vid_title="$2" vid_chan="$3" vid_dur="$4" vid_views="$5" is_cached="$6"
  local sel=0 count=6
  _YT_MODAL_CHOICE="cancel"
  printf '\033[2J\033[H'
  while true; do
    _cursor_hide
    _term_dims
    local cols="$TERM_COLS"
    local mw=$(( cols - 4 ))
    [ "$mw" -gt 72 ] && mw=72
    [ "$mw" -lt 54 ] && mw=54
    local inner=$(( mw - 2 ))
    local bar_d="" bar_s=""
    bar_d=$(_dyn_bar "─" "$inner")
    bar_s=$(_dyn_bar "─" "$inner")

    local t1="$vid_title" t2=""
    local max_t=$(( inner - 4 ))
    if [ "${#t1}" -gt "$max_t" ]; then
      t2="${t1:$max_t:$max_t}"
      t1="${t1:0:$max_t}"
      [ "${#vid_title}" -gt $((max_t * 2)) ] && t2="${t2:0:$((max_t - 3))}..."
    fi
    local meta_str="${vid_chan:-YouTube}"
    [ -n "$vid_dur" ] && meta_str+="  |  ${vid_dur}"
    [ -n "$vid_views" ] && meta_str+="  |  ${vid_views} views"
    [ "${#meta_str}" -gt "$max_t" ] && meta_str="${meta_str:0:$((max_t - 3))}..."
    local cache_lbl="${C_YELLOW_B}Download <=480p MP4${C_RST}"
    [ "$is_cached" = "1" ] && cache_lbl="${C_GREEN_B}Already cached in logos folder (instant)${C_RST}"

    _frame_begin
    _frame_add ""
    _frame_add "${C_CYAN_B}╭${bar_d}╮${C_RST}"
    _f_dyn_center "$mw" "${C_CYAN_B}${C_BOLD}YouTube Video Logo & Playback${C_RST}"
    _frame_add "${C_CYAN_B}├${bar_s}┤${C_RST}"
    _f_dyn_row "$mw" "  ${C_WHITE}${C_BOLD}${t1}${C_RST}"
    [ -n "$t2" ] && _f_dyn_row "$mw" "  ${C_WHITE}${C_BOLD}${t2}${C_RST}"
    _f_dyn_row "$mw" "  ${C_DIM}${meta_str}${C_RST}"
    _f_dyn_row "$mw" "  ${C_DIM}Status:${C_RST} ${cache_lbl}"
    _frame_add "${C_CYAN_B}├${bar_s}┤${C_RST}"
    _f_dyn_row "$mw" "  ${C_YELLOW_B}${C_BOLD}Choose launch mode:${C_RST}"
    _f_dyn_row "$mw" ""

    local -a opts=(
      "Y|Video + Audio Loop (logo viewport + synced sound)|$C_GREEN_B"
      "N|Video Only / Muted (logo + OS title)|$C_CYAN_B"
      "P|Player Mode (hide all info + play video w/ Audio)|$C_GREEN_B"
      "S|Apply Only (set logo & OS title, run 'ff' later)|$C_YELLOW_B"
      "T|Preview Thumbnail & Sync Theme Palette|$C_MAGENTA_B"
      "0|Cancel (back to YouTube results)|$C_RED_B"
    )
    local oi=0 okey="" olbl="" ocol=""
    for ((oi=0; oi<count; oi++)); do
      IFS='|' read -r okey olbl ocol <<< "${opts[$oi]}"
      [ "${#olbl}" -gt $((inner - 9)) ] && olbl="${olbl:0:$((inner - 12))}..."
      _hit_add "$_FRAME_ROW" 1 "$mw" "opt:${oi}"
      if [ "$oi" -eq "$sel" ]; then
        _f_dyn_row "$mw" "${C_SEL_BG} ${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${ocol}${okey})${C_RST}${C_SEL_BG} ${C_WHITE}${C_BOLD}${olbl}${C_RST}"
      else
        _f_dyn_row "$mw" "   ${ocol}${okey})${C_RST} ${olbl}"
      fi
    done
    _f_dyn_row "$mw" ""
    _frame_add "${C_CYAN_B}╰${bar_d}╯${C_RST}"
    _frame_add "  ${C_DIM}[Y] Video+Audio  [N] Muted  [P] Player  [S] Apply  [T] Thumb+Theme  [Esc] Back${C_RST}"
    _frame_flush

    _read_key
    local pick=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)     sel=$(( (sel - 1 + count) % count )); continue ;;
      DOWN|j|J|WHEEL_DOWN) sel=$(( (sel + 1) % count )); continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  sel=$((count - 1)); continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            opt:*) sel="${_HIT_MATCH#opt:}"; pick="$sel" ;;
          esac
        fi ;;
      MOUSE_RIGHT|ESC|q|Q|0) _YT_MODAL_CHOICE="cancel"; return 0 ;;
      ENTER|SPACE) pick="$sel" ;;
      y|Y|1) pick="0" ;;
      n|N|2) pick="1" ;;
      p|P|3) pick="2" ;;
      s|S|4) pick="3" ;;
      t|T|5) pick="4" ;;
      *) continue ;;
    esac

    case "$pick" in
      0) _YT_MODAL_CHOICE="audio";     return 0 ;;
      1) _YT_MODAL_CHOICE="muted";     return 0 ;;
      2) _YT_MODAL_CHOICE="player";    return 0 ;;
      3) _YT_MODAL_CHOICE="apply";     return 0 ;;
      4) _yt_preview_thumbnail "$vid_id" "$vid_title"; [[ "$vid_id" != file:* ]] && sync_theme "yt:${vid_id}" >/dev/null 2>&1 || true; printf '\033[2J\033[H' ;;
      5) _YT_MODAL_CHOICE="cancel";    return 0 ;;
    esac
  done
}

# Interactive YouTube Search & Browse TUI (`ff youtube search [query]`)
tui_youtube_search() {
  local yt_bin=""
  yt_bin=$(_yt_find_bin 2>/dev/null || true)

  local query="$*"
  local mode="search" limit=15 own_alt=0 sel=0 scroll=0 toast="" filter_txt=""
  local -a yt_ids=() yt_titles=() yt_chans=() yt_durs=() yt_views=() yt_cached=()
  local -a all_ids=() all_titles=() all_chans=() all_durs=() all_views=() all_cached=()

  _yt_sync_all_snapshot() {
    all_ids=("${yt_ids[@]+"${yt_ids[@]}"}")
    all_titles=("${yt_titles[@]+"${yt_titles[@]}"}")
    all_chans=("${yt_chans[@]+"${yt_chans[@]}"}")
    all_durs=("${yt_durs[@]+"${yt_durs[@]}"}")
    all_views=("${yt_views[@]+"${yt_views[@]}"}")
    all_cached=("${yt_cached[@]+"${yt_cached[@]}"}")
  }

  _yt_apply_list_filter() {
    local fq="${1:-}"
    filter_txt="$fq"
    if [ -z "$fq" ]; then
      yt_ids=("${all_ids[@]+"${all_ids[@]}"}")
      yt_titles=("${all_titles[@]+"${all_titles[@]}"}")
      yt_chans=("${all_chans[@]+"${all_chans[@]}"}")
      yt_durs=("${all_durs[@]+"${all_durs[@]}"}")
      yt_views=("${all_views[@]+"${all_views[@]}"}")
      yt_cached=("${all_cached[@]+"${all_cached[@]}"}")
      sel=0; scroll=0
      return 0
    fi
    local -a ranked_idx=()
    local line="" ri=""
    while IFS=$'\t' read -r ri _; do
      is_numeric "$ri" && ranked_idx+=("$ri")
    done < <(
      local idx=0
      for ((idx=0; idx<${#all_ids[@]}; idx++)); do
        printf '%d\t%s %s\n' "$idx" "${all_titles[$idx]}" "${all_chans[$idx]}"
      done | _fuzzy_rank "$fq" 0 2
    )
    if [ "${#ranked_idx[@]}" -eq 0 ]; then
      filter_txt=""
      toast="No fuzzy matches for '${fq}'"
      return 1
    fi
    yt_ids=(); yt_titles=(); yt_chans=(); yt_durs=(); yt_views=(); yt_cached=()
    for ri in "${ranked_idx[@]}"; do
      yt_ids+=("${all_ids[$ri]}")
      yt_titles+=("${all_titles[$ri]}")
      yt_chans+=("${all_chans[$ri]}")
      yt_durs+=("${all_durs[$ri]}")
      yt_views+=("${all_views[$ri]}")
      yt_cached+=("${all_cached[$ri]}")
    done
    sel=0; scroll=0
    return 0
  }

  _yt_load_cached_list() {
    yt_ids=(); yt_titles=(); yt_chans=(); yt_durs=(); yt_views=(); yt_cached=()
    filter_txt=""
    local iid="" ifile="" ititle="" ichan="" idur=""
    if [ -f "${YT_INDEX_FILE:-}" ]; then
      while IFS=$'\t' read -r iid ifile ititle ichan idur; do
        if [ -n "$ifile" ] && [ -s "$LOGOS_DIR/$ifile" ]; then
          yt_ids+=("${iid:-local}")
          yt_titles+=("${ititle:-${ifile%.*}}")
          yt_chans+=("${ichan:-Downloaded}")
          yt_durs+=("${idur:-}")
          yt_views+=("")
          yt_cached+=("1")
        fi
      done < "$YT_INDEX_FILE"
    fi
    shopt -s nullglob
    local vf="" vb="" found=0
    for vf in "$LOGOS_DIR"/*; do
      [ -f "$vf" ] && is_video_ext "$vf" || continue
      vb=$(basename "$vf")
      found=0
      if [ -f "$YT_INDEX_FILE" ] && grep -Fq $'\t'"$vb"$'\t' "$YT_INDEX_FILE" 2>/dev/null; then
        found=1
      fi
      if [ "$found" -eq 0 ]; then
        yt_ids+=("file:$vb")
        yt_titles+=("${vb%.*}")
        yt_chans+=("Local video")
        yt_durs+=("")
        yt_views+=("")
        yt_cached+=("1")
      fi
    done
    shopt -u nullglob
    _yt_sync_all_snapshot
    sel=0; scroll=0
  }

  _yt_delete_selected() {
    local idx="${1:-0}"
    [ "${#yt_ids[@]}" -gt 0 ] || return 0
    local del_vid="${yt_ids[$idx]}" del_title="${yt_titles[$idx]}" del_file=""
    if [[ "$del_vid" == file:* ]]; then
      del_file="$LOGOS_DIR/${del_vid#file:}"
    else
      del_file=$(_yt_index_lookup "$del_vid" 2>/dev/null | head -n1 || true)
      if [ -z "$del_file" ] || [ ! -f "$del_file" ]; then
        local safe_n=""
        safe_n=$(_yt_safe_filename "$del_title")
        [ -f "$LOGOS_DIR/${safe_n}.mp4" ] && del_file="$LOGOS_DIR/${safe_n}.mp4"
      fi
    fi
    if [ -n "$del_file" ] && [ -f "$del_file" ]; then
      remove_custom_logo "${del_file##*/}" >/dev/null 2>&1 || rm -f "$del_file" 2>/dev/null || true
      yt_cached[$idx]="0"
      toast="Deleted cached video: ${del_file##*/}"
      [ "$mode" = "cached" ] && { _yt_load_cached_list; printf '\033[2J\033[H'; }
    else
      toast="Video is not downloaded locally yet"
    fi
  }

  _yt_do_search() {
    local q="$1" lim="${2:-15}"
    [ -z "$q" ] && return 1
    filter_txt=""
    _yt_hist_save "$q"
    _cursor_hide
    _frame_begin
    _frame_add ""
    _frame_add "${C_CYAN_B}╔${_TUI_BAR_D}╗${C_RST}"
    _f_center "${C_CYAN_B}${C_BOLD}YouTube Search${C_RST}"
    _frame_add "${C_CYAN_B}╠${_TUI_BAR_S}╣${C_RST}"
    _f_center "${C_YELLOW_B}Searching YouTube for:${C_RST}"
    local qdisp="$q"
    [ "${#qdisp}" -gt 48 ] && qdisp="${qdisp:0:45}..."
    _f_center "${C_WHITE}${C_BOLD}${qdisp}${C_RST}"
    _f_center "${C_DIM}(fast search for top ${lim} videos...)${C_RST}"
    _frame_add "${C_CYAN_B}╚${_TUI_BAR_D}╝${C_RST}"
    _frame_flush

    yt_ids=(); yt_titles=(); yt_chans=(); yt_durs=(); yt_views=(); yt_cached=()
    local is_url=0 search_target="ytsearch${lim}:${q}"
    if [[ "$q" =~ ^https?://(www\.|m\.)?(youtube\.com|youtu\.be)/ ]] || [[ "$q" =~ ^(www\.|m\.)?(youtube\.com|youtu\.be)/ ]]; then
      search_target="$q"
      is_url=1
    fi
    local raw=""
    if [ "$is_url" -eq 0 ]; then
      raw=$(_yt_fast_search "$q" "$lim" 2>/dev/null || true)
    fi
    if [ -z "$raw" ]; then
      if [ -z "$yt_bin" ]; then
        yt_bin=$(_yt_find_bin 2>/dev/null || true)
        if [ -z "$yt_bin" ]; then
          _yt_bootstrap_latest_bin >/dev/null 2>&1 || true
          yt_bin=$(_yt_find_bin 2>/dev/null || true)
        fi
      fi
      if [ -n "$yt_bin" ]; then
        if _yt_is_ytdlp "$yt_bin"; then
          raw=$("$yt_bin" --flat-playlist --no-warnings --skip-download \
            --print $'%(id)s\t%(title)s\t%(channel)s\t%(uploader)s\t%(duration_string)s\t%(duration)s\t%(view_count)s' \
            "$search_target" 2>/dev/null || true)
        else
          raw=$("$yt_bin" --flat-playlist --no-warnings --dump-json "$search_target" 2>/dev/null \
            | jq -r '[.id // "", .title // "", .channel // "", .uploader // "", .duration_string // "", (.duration // "" | tostring), (.view_count // "" | tostring)] | @tsv' 2>/dev/null || true)
        fi
      fi
    fi

    local rid="" rtitle="" rchan="" rupl="" rds="" rsec="" rvc="" ch="" dur="" vw="" cflag="" safe_n=""
    while IFS=$'\t' read -r rid rtitle rchan rupl rds rsec rvc; do
      [ -n "$rid" ] && [ -n "$rtitle" ] || continue
      ch="$rchan"
      { [ -z "$ch" ] || [ "$ch" = "NA" ] || [ "$ch" = "None" ]; } && ch="$rupl"
      { [ -z "$ch" ] || [ "$ch" = "NA" ] || [ "$ch" = "None" ]; } && ch="YouTube"
      dur=$(_yt_fmt_dur "$rds" "$rsec")
      vw="$rvc"
      is_numeric "${rvc:-}" && vw=$(_yt_fmt_views "$rvc")
      cflag="0"
      if _yt_index_lookup "$rid" >/dev/null 2>&1; then
        cflag="1"
      else
        safe_n=$(_yt_safe_filename "$rtitle")
        [ -s "$LOGOS_DIR/${safe_n}.mp4" ] && cflag="1"
      fi
      yt_ids+=("$rid")
      yt_titles+=("$rtitle")
      yt_chans+=("$ch")
      yt_durs+=("$dur")
      yt_views+=("$vw")
      yt_cached+=("$cflag")
    done <<< "$raw"

    _yt_sync_all_snapshot
    sel=0; scroll=0
    if [ "${#yt_ids[@]}" -eq 0 ]; then
      toast="No results found for '${q}' (check internet or yt-dlp)"
      return 1
    fi
    return 0
  }

  _yt_prompt_query() {
    local inp="" sug_sel=0 last_fetch_q="" last_edit_ms=0 dirty_sug=1
    local -a hist_pool=() cached_pool=() sug_labels=() sug_values=() sug_kinds=()
    local hline=""
    if [ -f "$YT_HIST_FILE" ]; then
      while IFS= read -r hline; do
        [ -n "$hline" ] && hist_pool+=("$hline")
      done < "$YT_HIST_FILE"
    fi
    if [ -f "${YT_INDEX_FILE:-}" ]; then
      local iid="" ifile="" ititle="" _rest=""
      while IFS=$'\t' read -r iid ifile ititle _rest; do
        if [ -n "$ititle" ] && [ -n "$ifile" ] && [ -s "$LOGOS_DIR/$ifile" ]; then
          cached_pool+=("${ititle}"$'\t'"https://www.youtube.com/watch?v=${iid}")
        fi
      done < "$YT_INDEX_FILE"
    fi

    _build_suggestions() {
      local qnow="$1" fetch_remote="${2:-0}"
      sug_labels=(); sug_values=(); sug_kinds=()
      local seen="|"
      # 1. Fuzzy matches from cached downloaded videos
      if [ "${#cached_pool[@]}" -gt 0 ]; then
        local ctitle="" curl_v=""
        while IFS=$'\t' read -r ctitle curl_v; do
          [ -n "$ctitle" ] || continue
          [[ "$seen" == *"|${ctitle}|"* ]] && continue
          seen+="${ctitle}|"
          sug_labels+=("$ctitle")
          sug_values+=("$curl_v")
          sug_kinds+=("cached")
        done < <(printf '%s\n' "${cached_pool[@]}" | _fuzzy_rank "$qnow" 4 1)
      fi
      # 2. Fuzzy matches from recent search history
      if [ "${#hist_pool[@]}" -gt 0 ]; then
        local hcand=""
        while IFS= read -r hcand; do
          [ -n "$hcand" ] || continue
          [[ "$seen" == *"|${hcand}|"* ]] && continue
          seen+="${hcand}|"
          sug_labels+=("$hcand")
          sug_values+=("$hcand")
          sug_kinds+=("history")
        done < <(printf '%s\n' "${hist_pool[@]}" | _fuzzy_rank "$qnow" 4 1)
      fi
      # 3. Live YouTube autocomplete suggestions (debounced)
      if [ "$fetch_remote" -eq 1 ] && [ "${#qnow}" -ge 2 ] && [[ "$qnow" != http* ]]; then
        last_fetch_q="$qnow"
        local rline=""
        while IFS= read -r rline; do
          [ -n "$rline" ] || continue
          [[ "$seen" == *"|${rline}|"* ]] && continue
          seen+="${rline}|"
          sug_labels+=("$rline")
          sug_values+=("$rline")
          sug_kinds+=("youtube")
        done < <(_yt_suggest_fetch "$qnow")
      fi
      [ "$sug_sel" -ge "${#sug_labels[@]}" ] && sug_sel=0
      [ "$sug_sel" -lt 0 ] && sug_sel=0
      return 0
    }

    _build_suggestions "" 0
    printf '\033[2J\033[H'
    while true; do
      _cursor_hide
      _term_dims
      local bw=$(( TERM_COLS - 4 ))
      [ "$bw" -gt 78 ] && bw=78
      [ "$bw" -lt 54 ] && bw=54
      local inner=$(( bw - 2 ))
      local bar_d="" bar_s=""
      bar_d=$(_dyn_bar "═" "$inner")
      bar_s=$(_dyn_bar "─" "$inner")

      if [ "$dirty_sug" -eq 1 ]; then
        local now_ms=0
        now_ms=$(_now_ms)
        if [ -z "$inp" ] || [ "$now_ms" -eq 0 ] || [ $((now_ms - last_edit_ms)) -ge 240 ]; then
          local do_rem=0
          [ -n "$inp" ] && [ "$inp" != "$last_fetch_q" ] && do_rem=1
          _build_suggestions "$inp" "$do_rem"
          dirty_sug=0
        fi
      fi

      _frame_begin
      _frame_add ""
      _frame_add "${C_CYAN_B}╔${bar_d}╗${C_RST}"
      _f_dyn_center "$bw" "${C_RED_B}${C_BOLD}▶${C_RST} ${C_CYAN_B}${C_BOLD}YouTube Search & Live Suggestions${C_RST}"
      _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"
      local inp_disp="$inp"
      local max_inp=$(( inner - 14 ))
      [ "${#inp_disp}" -gt "$max_inp" ] && inp_disp="...${inp_disp:$((${#inp_disp}-max_inp+3))}"
      _f_dyn_row "$bw" "  ${C_CYAN_B}▸ Query:${C_RST} ${C_WHITE}${C_BOLD}${inp_disp}${C_CYAN_B}█${C_RST}"
      _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"
      if [ "${#sug_labels[@]}" -eq 0 ]; then
        _f_dyn_row "$bw" "  ${C_DIM}Type to get live YouTube autocomplete + fuzzy library matches${C_RST}"
      else
        local si=0 max_s=8
        [ "${#sug_labels[@]}" -lt "$max_s" ] && max_s=${#sug_labels[@]}
        for ((si=0; si<max_s; si++)); do
          local s_k="${sug_kinds[$si]}" s_tag="" s_lbl="${sug_labels[$si]}"
          case "$s_k" in
            cached)  s_tag="${C_GREEN_B}[cached]${C_RST}" ;;
            history) s_tag="${C_YELLOW_B}[recent]${C_RST}" ;;
            *)       s_tag="${C_CYAN_B}[yt sug]${C_RST}" ;;
          esac
          local lmax=$(( inner - 16 ))
          [ "${#s_lbl}" -gt "$lmax" ] && s_lbl="${s_lbl:0:$((lmax - 3))}..."
          if [ "$si" -eq "$sug_sel" ] && [ -n "$inp" ]; then
            _f_dyn_row "$bw" "${C_SEL_BG} ${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${s_tag} ${C_WHITE}${C_BOLD}${s_lbl}${C_RST}"
          elif [ "$si" -eq "$sug_sel" ] && [ -z "$inp" ]; then
            _f_dyn_row "$bw" "${C_SEL_BG} ${C_CYAN_B}▸${C_RST}${C_SEL_BG} ${s_tag} ${C_WHITE}${C_BOLD}${s_lbl}${C_RST}"
          else
            _f_dyn_row "$bw" "   ${s_tag} ${s_lbl}"
          fi
        done
      fi
      _frame_add "${C_CYAN_B}╚${bar_d}╝${C_RST}"
      _frame_add "  ${C_DIM}[Type] Live Suggest  [↑/↓] Pick  [Tab] Fill  [Enter] Search  [Esc] Cached/Back${C_RST}"
      _frame_flush

      local rk="" rk_rc=0
      IFS= read -rsn1 -t 0.14 rk </dev/tty 2>/dev/null || rk_rc=$?
      if [ "$rk_rc" -ne 0 ]; then
        if [ "$dirty_sug" -eq 1 ]; then
          continue
        fi
        continue
      fi
      case "$rk" in
        $'\033')
          local sq=""
          IFS= read -rsn2 -t 0.03 sq </dev/tty 2>/dev/null || sq=""
          case "$sq" in
            "[A") [ "${#sug_labels[@]}" -gt 0 ] && sug_sel=$(( (sug_sel - 1 + ${#sug_labels[@]}) % ${#sug_labels[@]} )) ;;
            "[B") [ "${#sug_labels[@]}" -gt 0 ] && sug_sel=$(( (sug_sel + 1) % ${#sug_labels[@]} )) ;;
            "")
              inp=""
              break ;;
          esac ;;
        ""|$'\n'|$'\r')
          if [ -z "$inp" ] && [ "${#sug_values[@]}" -gt 0 ]; then
            inp="${sug_values[$sug_sel]}"
          fi
          break ;;
        $'\t')
          if [ "${#sug_labels[@]}" -gt 0 ]; then
            if [ "${sug_kinds[$sug_sel]}" = "cached" ]; then
              inp="${sug_values[$sug_sel]}"
            else
              inp="${sug_labels[$sug_sel]}"
            fi
            last_edit_ms=$(_now_ms)
            dirty_sug=1
          fi ;;
        $'\x7f'|$'\x08')
          if [ -n "$inp" ]; then
            inp="${inp%?}"
            last_edit_ms=$(_now_ms)
            dirty_sug=1
          fi ;;
        *)
          if [[ "$rk" != [[:cntrl:]] ]]; then
            inp+="$rk"
            last_edit_ms=$(_now_ms)
            dirty_sug=1
          fi ;;
      esac
    done

    inp="${inp#"${inp%%[![:space:]]*}"}"
    inp="${inp%"${inp##*[![:space:]]}"}"
    if [ -n "$inp" ]; then
      query="$inp"
      mode="search"
      limit=15
      if [[ "$query" =~ ^https?://(www\.|m\.)?(youtube\.com|youtu\.be)/ ]] || [[ "$query" =~ ^(www\.|m\.)?(youtube\.com|youtu\.be)/ ]]; then
        _yt_do_search "$query" 1 || true
      else
        _yt_do_search "$query" "$limit" || true
      fi
    elif [ "${#yt_ids[@]}" -eq 0 ]; then
      mode="cached"
      _yt_load_cached_list
    fi
    printf '\033[2J\033[H'
  }

  if [ "$_ALT_ACTIVE" -eq 0 ]; then
    _alt_enter
    own_alt=1
  else
    printf '\033[2J\033[H'
  fi

  if [ -n "$query" ]; then
    _yt_do_search "$query" "$limit" || true
  else
    _yt_prompt_query
  fi

  while true; do
    _cursor_hide
    _term_dims
    local cols="$TERM_COLS" rows="$TERM_LINES"
    local bw=$(( cols - 2 ))
    [ "$bw" -gt 96 ] && bw=96
    [ "$bw" -lt 58 ] && bw=58
    local inner=$(( bw - 2 ))
    local bar_d="" bar_s=""
    bar_d=$(_dyn_bar "═" "$inner")
    bar_s=$(_dyn_bar "─" "$inner")

    local total=${#yt_ids[@]}
    local win=$(( rows - 12 ))
    [ "$win" -lt 6 ] && win=6
    [ "$win" -gt 16 ] && win=16
    [ "$total" -gt 0 ] && [ "$sel" -ge "$total" ] && sel=$((total - 1))
    [ "$sel" -lt 0 ] && sel=0
    if [ "$sel" -lt "$scroll" ]; then
      scroll="$sel"
    elif [ "$sel" -ge $((scroll + win)) ]; then
      scroll=$((sel - win + 1))
    fi
    [ "$scroll" -lt 0 ] && scroll=0

    local hdr_sub=""
    if [ "$mode" = "cached" ]; then
      hdr_sub="Downloaded & Local Videos (${total})"
    else
      local qshow="$query"
      [ "${#qshow}" -gt $((inner - 34)) ] && qshow="${qshow:0:$((inner - 37))}..."
      hdr_sub="Search: \"${qshow}\" (${total} results)"
    fi
    [ -n "$filter_txt" ] && hdr_sub+=" | Filter: ${filter_txt}"

    _frame_begin
    _frame_add "${C_CYAN_B}╔${bar_d}╗${C_RST}"
    _f_dyn_center "$bw" "${C_RED_B}${C_BOLD}▶${C_RST} ${C_CYAN_B}${C_BOLD}YouTube Video Browser${C_RST}  ${C_DIM}${hdr_sub}${C_RST}"
    _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"

    # Clickable toolbar row
    local tb_row="$_FRAME_ROW"
    _hit_add "$tb_row" 2 11  "act:search"
    _hit_add "$tb_row" 12 21 "act:filter"
    _hit_add "$tb_row" 22 30 "act:more"
    _hit_add "$tb_row" 31 41 "act:cached"
    _hit_add "$tb_row" 42 51 "act:thumb"
    _hit_add "$tb_row" 52 62 "act:player"
    _hit_add "$tb_row" 63 71 "act:delete"
    _hit_add "$tb_row" 72 "$bw" "act:quit"
    _f_dyn_row "$bw" "  ${C_GREEN_B}[S]${C_RST}Search ${C_CYAN_B}[F]${C_RST}Filter ${C_CYAN_B}[M]${C_RST}More ${C_YELLOW_B}[C]${C_RST}Cached ${C_MAGENTA_B}[T]${C_RST}Thumb ${C_GREEN_B}[P]${C_RST}Player ${C_RED_B}[D]${C_RST}Del ${C_RED_B}[Q]${C_RST}Back"
    _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"

    if [ "$total" -eq 0 ]; then
      _f_dyn_row "$bw" "  ${C_DIM}No videos listed yet. Press [S] or click Search to find YouTube videos!${C_RST}"
      local j=0
      for ((j=1; j<win; j++)); do
        _f_dyn_row "$bw" ""
      done
    else
      local end=$(( scroll + win - 1 ))
      [ "$end" -ge "$total" ] && end=$((total - 1))
      local i=0
      for ((i=scroll; i<=end; i++)); do
        local num=""
        printf -v num "%2d" $((i + 1))
        local dur_s="${yt_durs[$i]}"
        local vw_s="${yt_views[$i]}"
        local ctag=""
        [ "${yt_cached[$i]}" = "1" ] && ctag=" *"
        local right_meta=""
        [ -n "$dur_s" ] && right_meta="[${dur_s}]"
        [ -n "$vw_s" ] && right_meta="${right_meta:+$right_meta }${vw_s}"
        local rm_len=$(( ${#right_meta} + ${#ctag} ))
        local title_max=$(( inner - 10 - rm_len ))
        [ "$title_max" -lt 16 ] && title_max=16
        local tdisp="${yt_titles[$i]}"
        [ "${#tdisp}" -gt "$title_max" ] && tdisp="${tdisp:0:$((title_max - 3))}..."
        local tpad=$(( title_max - ${#tdisp} ))
        [ "$tpad" -lt 0 ] && tpad=0
        local sp=""
        printf -v sp '%*s' "$tpad" ""

        local ctag_col=""
        [ -n "$ctag" ] && ctag_col="${C_GREEN_B}★${C_RST}"

        _hit_add "$_FRAME_ROW" 1 "$bw" "vid:${i}"
        if [ "$i" -eq "$sel" ]; then
          _f_dyn_row "$bw" "${C_SEL_BG} ${C_CYAN_B}▸${C_RST}${C_SEL_BG}${C_GREEN_B}${num}${C_RST}${C_SEL_BG}) ${C_WHITE}${C_BOLD}${tdisp}${C_RST}${C_SEL_BG}${sp} ${C_YELLOW_B}${right_meta}${C_RST}${C_SEL_BG}${ctag_col}${C_RST}"
        else
          _f_dyn_row "$bw" "  ${C_GREEN_B}${num}${C_RST}) ${tdisp}${sp} ${C_DIM}${right_meta}${C_RST}${ctag_col}"
        fi
      done
      local shown=$(( end - scroll + 1 ))
      local j=0
      for ((j=shown; j<win; j++)); do
        _f_dyn_row "$bw" ""
      done
    fi

    _frame_add "${C_CYAN_B}╠${bar_s}╣${C_RST}"
    if [ "$total" -gt 0 ]; then
      local ft="${yt_titles[$sel]}"
      [ "${#ft}" -gt $((inner - 4)) ] && ft="${ft:0:$((inner - 7))}..."
      local fm="${yt_chans[$sel]}"
      [ -n "${yt_durs[$sel]}" ] && fm+="  |  ${yt_durs[$sel]}"
      [ -n "${yt_views[$sel]}" ] && fm+="  |  ${yt_views[$sel]} views"
      [ "${yt_cached[$sel]}" = "1" ] && fm+="  |  cached"
      [ "${#fm}" -gt $((inner - 4)) ] && fm="${fm:0:$((inner - 7))}..."
      _f_dyn_row "$bw" "  ${C_WHITE}${C_BOLD}${ft}${C_RST}"
      _f_dyn_row "$bw" "  ${C_DIM}${fm}${C_RST}"
    else
      _f_dyn_row "$bw" "  ${C_DIM}Tip: click any video or press Enter to choose audio and apply it as your logo.${C_RST}"
      _f_dyn_row "$bw" ""
    fi
    _frame_add "${C_CYAN_B}╚${bar_d}╝${C_RST}"
    if [ -n "$toast" ]; then
      _frame_add "  ${C_GREEN_B}${toast}${C_RST}"
    else
      _frame_add "  ${C_DIM}[Click/Enter] Pick  [/ or s] Search  [f] Fuzzy Filter  [r] Reset  [c] Cached  [d] Del  [p] Player  [q] Back${C_RST}"
    fi
    _frame_flush

    _read_key
    toast=""
    local pick_idx=""
    case "$_KEY" in
      RESIZE) continue ;;
      UP|k|K|WHEEL_UP)
        [ "$total" -gt 0 ] && sel=$(( (sel - 1 + total) % total ))
        continue ;;
      DOWN|j|J|WHEEL_DOWN)
        [ "$total" -gt 0 ] && sel=$(( (sel + 1) % total ))
        continue ;;
      PGUP)
        [ "$total" -gt 0 ] && { sel=$((sel - win)); [ "$sel" -lt 0 ] && sel=0; }
        continue ;;
      PGDN)
        [ "$total" -gt 0 ] && { sel=$((sel + win)); [ "$sel" -ge "$total" ] && sel=$((total - 1)); }
        continue ;;
      HOME|g) sel=0; continue ;;
      END|G)  [ "$total" -gt 0 ] && sel=$((total - 1)); continue ;;
      "/"|s|S)
        _yt_prompt_query
        continue ;;
      f|F)
        if [ "${#all_ids[@]}" -gt 0 ]; then
          _cursor_show
          local f_inp=""
          read -r -p "$(echo -e " ${C_CYAN_B}▸ Fuzzy filter results (empty to clear):${C_RST} ")" f_inp </dev/tty 2>/dev/null || f_inp=""
          _yt_apply_list_filter "$f_inp" || true
          printf '\033[2J\033[H'
        fi
        continue ;;
      r|R)
        if [ -n "$filter_txt" ]; then
          _yt_apply_list_filter "" || true
          toast="Cleared filter"
        fi
        continue ;;
      m|M)
        if [ "$mode" = "search" ] && [ -n "$query" ]; then
          limit=$((limit + 15))
          [ "$limit" -gt 60 ] && limit=60
          _yt_do_search "$query" "$limit" || true
          printf '\033[2J\033[H'
        else
          toast="Search for something first with [S]"
        fi
        continue ;;
      c|C|TAB)
        if [ "$mode" = "cached" ] && [ -n "$query" ]; then
          mode="search"
          _yt_do_search "$query" "$limit" || true
        else
          mode="cached"
          _yt_load_cached_list
          [ "${#yt_ids[@]}" -eq 0 ] && toast="No downloaded videos yet - press [S] to search!"
        fi
        printf '\033[2J\033[H'
        continue ;;
      p|P)
        local cur_mcount=0
        cur_mcount=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 0)
        if [ "$cur_mcount" -gt 0 ]; then
          clear_all_modules >/dev/null 2>&1 || true
          toast="Player Mode ON (all info hidden - pure video player!)"
        else
          apply_preset default >/dev/null 2>&1 || true
          toast="Player Mode OFF (restored default info modules)"
        fi
        continue ;;
      t|T)
        if [ "$total" -gt 0 ] && [[ "${yt_ids[$sel]}" != file:* ]]; then
          _yt_preview_thumbnail "${yt_ids[$sel]}" "${yt_titles[$sel]}"
          printf '\033[2J\033[H'
        else
          toast="No thumbnail available for this item"
        fi
        continue ;;
      d|D|DELETE)
        _yt_delete_selected "$sel"
        continue ;;
      MOUSE_CLICK)
        if _hit_test "$_MOUSE_COL" "$_MOUSE_ROW"; then
          case "$_HIT_MATCH" in
            vid:*)
              sel="${_HIT_MATCH#vid:}"
              pick_idx="$sel" ;;
            act:search) _yt_prompt_query; continue ;;
            act:filter)
              if [ "${#all_ids[@]}" -gt 0 ]; then
                _cursor_show
                local f_inp=""
                read -r -p "$(echo -e " ${C_CYAN_B}▸ Fuzzy filter results (empty to clear):${C_RST} ")" f_inp </dev/tty 2>/dev/null || f_inp=""
                _yt_apply_list_filter "$f_inp" || true
                printf '\033[2J\033[H'
              fi
              continue ;;
            act:more)
              if [ "$mode" = "search" ] && [ -n "$query" ]; then
                limit=$((limit + 15)); [ "$limit" -gt 60 ] && limit=60
                _yt_do_search "$query" "$limit" || true
                printf '\033[2J\033[H'
              fi
              continue ;;
            act:cached)
              mode="cached"; _yt_load_cached_list; printf '\033[2J\033[H'; continue ;;
            act:thumb)
              if [ "$total" -gt 0 ] && [[ "${yt_ids[$sel]}" != file:* ]]; then
                _yt_preview_thumbnail "${yt_ids[$sel]}" "${yt_titles[$sel]}"
                printf '\033[2J\033[H'
              fi
              continue ;;
            act:delete)
              _yt_delete_selected "$sel"
              continue ;;
            act:player)
              local cur_mcount=0
              cur_mcount=$(jq_read -r '(.modules // []) | length' "$CONFIG_FILE" 2>/dev/null || echo 0)
              if [ "$cur_mcount" -gt 0 ]; then
                clear_all_modules >/dev/null 2>&1 || true
                toast="Player Mode ON (all info hidden - pure video player!)"
              else
                apply_preset default >/dev/null 2>&1 || true
                toast="Player Mode OFF (restored default info modules)"
              fi
              continue ;;
            act:quit) break ;;
          esac
        fi ;;
      MOUSE_RIGHT|q|Q|ESC) break ;;
      ENTER|SPACE)
        [ "$total" -gt 0 ] && pick_idx="$sel" ;;
      *) continue ;;
    esac

    if [ -n "$pick_idx" ] && [ "$pick_idx" -ge 0 ] && [ "$pick_idx" -lt "$total" ]; then
      local pid="${yt_ids[$pick_idx]}"
      local ptitle="${yt_titles[$pick_idx]}"
      local pchan="${yt_chans[$pick_idx]}"
      local pdur="${yt_durs[$pick_idx]}"
      local pviews="${yt_views[$pick_idx]}"
      local pcached="${yt_cached[$pick_idx]}"

      _tui_yt_audio_modal "$pid" "$ptitle" "$pchan" "$pdur" "$pviews" "$pcached"
      if [ "$_YT_MODAL_CHOICE" = "cancel" ]; then
        printf '\033[2J\033[H'
        continue
      fi
      if [ "$_YT_MODAL_CHOICE" = "player" ]; then
        clear_all_modules >/dev/null 2>&1 || true
        _YT_MODAL_CHOICE="audio"
      fi

      local -a yt_args=()
      if [[ "$pid" == file:* ]]; then
        local local_f="$LOGOS_DIR/${pid#file:}"
        if [ "$_YT_MODAL_CHOICE" = "apply" ]; then
          [ "$(module_exists os)" -gt 0 ] && { set_osname "$ptitle" >/dev/null 2>&1 || true; }
          set_logo "$local_f" >/dev/null 2>&1 || true
          toast="Applied '${ptitle}'! Run 'ff' or 'ff --audio' anytime."
          printf '\033[2J\033[H'
          continue
        fi
        _alt_leave; _cursor_show
        [ "$(module_exists os)" -gt 0 ] && set_osname "$ptitle"
        set_logo "$local_f"
        auto_logo_mode
        local prev_int=""
        prev_int=$(trap -p INT 2>/dev/null || true)
        trap ':' INT
        if [ "$_YT_MODAL_CHOICE" = "audio" ]; then
          auto_fit_and_run --audio || true
        else
          auto_fit_and_run || true
        fi
        if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        if [ "$own_alt" -eq 1 ]; then
          return 0
        else
          echo ""; _tui_pause; _alt_enter; printf '\033[2J\033[H'
        fi
        continue
      fi

      yt_args=("https://www.youtube.com/watch?v=${pid}" "--id" "$pid" "--title" "$ptitle" "--channel" "$pchan" "--duration" "$pdur")
      if [ "$_YT_MODAL_CHOICE" = "audio" ]; then
        yt_args+=(--audio)
      elif [ "$_YT_MODAL_CHOICE" = "muted" ]; then
        yt_args+=(--play)
      fi

      if [ "$_YT_MODAL_CHOICE" = "apply" ]; then
        _cursor_show
        printf '\033[2J\033[H'
        if set_youtube_logo "${yt_args[@]}"; then
          yt_cached[$pick_idx]="1"
          toast="Applied '${ptitle}'! Run 'ff' or 'ff --audio' to play."
        else
          toast="Failed to download video"
          _tui_pause
        fi
        printf '\033[2J\033[H'
      else
        _alt_leave; _cursor_show
        local prev_int=""
        prev_int=$(trap -p INT 2>/dev/null || true)
        trap ':' INT
        set_youtube_logo "${yt_args[@]}" || true
        if [ -n "$prev_int" ]; then eval "$prev_int"; else trap - INT; fi
        if [ "$own_alt" -eq 1 ]; then
          return 0
        else
          yt_cached[$pick_idx]="1"
          echo ""; _tui_pause; _alt_enter; printf '\033[2J\033[H'
        fi
      fi
    fi
  done

  _cursor_show
  [ "$own_alt" -eq 1 ] && _alt_leave
  [ "$own_alt" -eq 0 ] && printf '\033[2J\033[H'
  return 0
}

# Resilient multi-stage YouTube downloader that automatically bypasses
# "Sign in to confirm you're not a bot" using:
#  1) Explicit cookie file / browser if configured
#  2) android_vr / tv_embedded / ios / mweb player clients (bypasses tv samsung / visionos bot gate)
#  3) Auto-detected installed browser cookies (Firefox, Zen, LibreWolf, Brave, Chrome, Chromium, Vivaldi, Edge across native/Flatpak/Snap)
#  4) Auto-bootstrapped latest standalone yt-dlp binary if the distro package is outdated
_yt_download_with_fallbacks() {
  local yt_bin="$1" fmt="$2" out_tpl="$3" url="$4" opt_browser="${5:-}" opt_cookie_file="${6:-}"
  local prog_fmt="best[height<=480][ext=mp4]/18/best[ext=mp4]/best"
  local err_log=""
  err_log=$(mktemp "${TMPDIR:-/tmp}/ff-yt-err.XXXXXX" 2>/dev/null || echo "${TMPDIR:-/tmp}/ff-yt-err-$$.log")
  CLEANUP_FILES+=("$err_log")
  local cache_cleared=0
  local -a speed_opts=()
  if _yt_is_ytdlp "$yt_bin"; then
    speed_opts+=(--concurrent-fragments 8 --no-mtime)
    if command -v aria2c &>/dev/null; then
      speed_opts+=(--downloader aria2c --downloader-args "aria2c:-x 8 -k 1M -q")
    fi
  fi

  _try_yt_dl_fmt() {
    local bin="$1" dl_fmt="$2"; shift 2
    rm -f "$out_tpl" "$out_tpl".* 2>/dev/null || true
    "$bin" --no-playlist --no-warnings "${speed_opts[@]+"${speed_opts[@]}"}" -f "$dl_fmt" --merge-output-format mp4 -o "$out_tpl" "$@" "$url" 2>"$err_log"
  }

  _try_auth_combos() {
    local bin="$1" a_flag="$2" a_val="$3"
    # 1. Standard invocation with auth
    if _try_yt_dl_fmt "$bin" "$fmt" "$a_flag" "$a_val"; then
      return 0
    fi
    # 2. On failure (e.g. HTTP 403 / SABR / stale cipher), clear cache & add EJS + JS runtime + IPv4
    if [ "$cache_cleared" -eq 0 ] && _yt_is_ytdlp "$bin"; then
      "$bin" --rm-cache-dir >/dev/null 2>&1 || true
      cache_cleared=1
    fi
    _yt_populate_runtime_args "$bin"
    local -a rt_opts=("${_YT_RT_ARGS[@]+"${_YT_RT_ARGS[@]}"}")
    if _yt_is_ytdlp "$bin"; then
      if _try_yt_dl_fmt "$bin" "$fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" "$a_flag" "$a_val" --extractor-args "youtube:player_client=web_embedded,web,tv"; then
        return 0
      fi
      if _try_yt_dl_fmt "$bin" "$fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" "$a_flag" "$a_val" --extractor-args "youtube:player_client=tv,mweb"; then
        return 0
      fi
      if _try_yt_dl_fmt "$bin" "$fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" "$a_flag" "$a_val"; then
        return 0
      fi
      # Progressive MP4 fallback (format 18 / progressive mp4 bypasses DASH/SABR 403)
      if _try_yt_dl_fmt "$bin" "$prog_fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" "$a_flag" "$a_val" --extractor-args "youtube:player_client=android_vr,tv_embedded,web_embedded,tv"; then
        return 0
      fi
    else
      if _try_yt_dl_fmt "$bin" "$prog_fmt" -4 "$a_flag" "$a_val"; then
        return 0
      fi
    fi
    return 1
  }

  _try_cookieless_combos() {
    local bin="$1"
    _yt_is_ytdlp "$bin" || return 1
    _yt_populate_runtime_args "$bin"
    local -a rt_opts=("${_YT_RT_ARGS[@]+"${_YT_RT_ARGS[@]}"}")
    if _try_yt_dl_fmt "$bin" "$fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" --extractor-args "youtube:player_client=android_vr,tv_embedded,ios,mweb"; then
      return 0
    fi
    if _try_yt_dl_fmt "$bin" "$prog_fmt" -4 "${rt_opts[@]+"${rt_opts[@]}"}" --extractor-args "youtube:player_client=android_vr,tv_embedded,web_embedded,tv"; then
      return 0
    fi
    return 1
  }

  local cfile="${opt_cookie_file:-}"
  [ -z "$cfile" ] && cfile=$(_yt_get_cookie_file 2>/dev/null || true)

  local pref_b="${opt_browser:-}"
  if [ -z "$pref_b" ] && [ -n "${FF_YT_BROWSER:-}" ]; then
    pref_b="$FF_YT_BROWSER"
  fi
  if [ -z "$pref_b" ] && [ -f "$YT_COOKIE_CFG" ]; then
    local cfg_s=""
    IFS= read -r cfg_s < "$YT_COOKIE_CFG" 2>/dev/null || true
    [ -n "$cfg_s" ] && [[ "$cfg_s" != file:* ]] && pref_b="$cfg_s"
  fi
  if [ -z "$pref_b" ] && [ -f "$YT_COOKIE_AUTO" ]; then
    IFS= read -r pref_b < "$YT_COOKIE_AUTO" 2>/dev/null || true
  fi

  local ok=1
  # Stage 1: Explicit cookie file
  if [ -n "$cfile" ] && [ -s "$cfile" ]; then
    if _try_auth_combos "$yt_bin" --cookies "$cfile"; then ok=0; fi
  fi

  # Stage 2: Explicit / configured browser cookies
  if [ "$ok" -ne 0 ] && [ -n "$pref_b" ]; then
    if _try_auth_combos "$yt_bin" --cookies-from-browser "$pref_b"; then
      mkdir -p "$CONFIG_DIR"
      printf '%s\n' "$pref_b" > "$YT_COOKIE_AUTO" 2>/dev/null || true
      ok=0
    fi
  fi

  # Stage 3: Fast cookieless bypass (android_vr / tv_embedded / ios + IPv4 + EJS)
  if [ "$ok" -ne 0 ]; then
    if _try_cookieless_combos "$yt_bin"; then ok=0; fi
  fi

  # Stage 4: Scan remaining detected browsers (native, Flatpak, Snap, Zen, LibreWolf)
  if [ "$ok" -ne 0 ] && _yt_is_ytdlp "$yt_bin"; then
    local bspec=""
    while IFS= read -r bspec; do
      [ -n "$bspec" ] || continue
      [ "$bspec" = "$pref_b" ] && continue
      echo "Trying browser cookies (${bspec%%:*})..."
      if _try_auth_combos "$yt_bin" --cookies-from-browser "$bspec"; then
        mkdir -p "$CONFIG_DIR"
        printf '%s\n' "$bspec" > "$YT_COOKIE_AUTO" 2>/dev/null || true
        ok=0
        break
      fi
    done < <(_yt_list_browser_cookie_specs)
  fi

  # Stage 5: Update local yt-dlp (even if already present; tries latest then nightly) and retry!
  if [ "$ok" -ne 0 ]; then
    local old_bin="$yt_bin"
    local refreshed=0
    if [ "$old_bin" != "$YT_LOCAL_BIN" ]; then
      _yt_bootstrap_latest_bin latest && refreshed=1
    else
      "$YT_LOCAL_BIN" --update-to nightly >/dev/null 2>&1 && refreshed=1 || { _yt_bootstrap_latest_bin nightly && refreshed=1; }
    fi
    if [ "$refreshed" -eq 1 ]; then
      yt_bin="$YT_LOCAL_BIN"
      cache_cleared=0
      [ -n "$cfile" ] && [ -s "$cfile" ] && _try_auth_combos "$yt_bin" --cookies "$cfile" && ok=0
      [ "$ok" -ne 0 ] && [ -n "$pref_b" ] && _try_auth_combos "$yt_bin" --cookies-from-browser "$pref_b" && ok=0
      [ "$ok" -ne 0 ] && _try_cookieless_combos "$yt_bin" && ok=0
      if [ "$ok" -ne 0 ]; then
        local bspec2=""
        while IFS= read -r bspec2; do
          [ -n "$bspec2" ] || continue
          [ "$bspec2" = "$pref_b" ] && continue
          if _try_auth_combos "$yt_bin" --cookies-from-browser "$bspec2"; then
            mkdir -p "$CONFIG_DIR"
            printf '%s\n' "$bspec2" > "$YT_COOKIE_AUTO" 2>/dev/null || true
            ok=0
            break
          fi
        done < <(_yt_list_browser_cookie_specs)
      fi
      if [ "$ok" -ne 0 ] && [ "$old_bin" != "$YT_LOCAL_BIN" ]; then
        if "$YT_LOCAL_BIN" --update-to nightly >/dev/null 2>&1 || _yt_bootstrap_latest_bin nightly; then
          cache_cleared=0
          [ -n "$cfile" ] && [ -s "$cfile" ] && _try_auth_combos "$yt_bin" --cookies "$cfile" && ok=0
          [ "$ok" -ne 0 ] && [ -n "$pref_b" ] && _try_auth_combos "$yt_bin" --cookies-from-browser "$pref_b" && ok=0
          [ "$ok" -ne 0 ] && _try_cookieless_combos "$yt_bin" && ok=0
        fi
      fi
    fi
  fi

  if [ "$ok" -eq 0 ]; then
    rm -f "$err_log" 2>/dev/null || true
    return 0
  fi

  local err_txt=""
  [ -s "$err_log" ] && err_txt=$(cat "$err_log" 2>/dev/null || true)
  rm -f "$err_log" 2>/dev/null || true
  if [ -n "$err_txt" ]; then
    printf '%s\n' "$err_txt" >&2
  fi
  echo ""
  if printf '%s' "$err_txt" | grep -qiE "403|Forbidden"; then
    echo "Tip: YouTube returned HTTP 403 Forbidden from googlevideo.com:"
    if [ -n "$pref_b" ] && [[ "$pref_b" == firefox* ]]; then
      echo "  - If Firefox is running, close Firefox completely or export cookies.txt ('ff youtube cookies /path/to/cookies.txt')"
    elif [ -z "$cfile" ] && [ -z "$pref_b" ]; then
      echo "  - Pass logged-in browser cookies: ff youtube cookies firefox  (or chrome/brave)"
    fi
    if ! command -v deno &>/dev/null && ! command -v node &>/dev/null && ! command -v nodejs &>/dev/null && ! command -v bun &>/dev/null; then
      echo "  - Install a JS runtime ('deno' or 'nodejs') so yt-dlp can solve YouTube n-challenges"
    fi
    echo "  - Or force nightly extractor update: ff youtube update-ytdlp nightly"
  else
    echo "Tip: YouTube requested bot verification. If you are logged into YouTube in a browser, run:"
    echo "  ff youtube cookies firefox    (or: brave, chrome, chromium, zen, librewolf, vivaldi, edge)"
    echo "  ff youtube cookies /path/to/cookies.txt"
  fi
  return 1
}

set_youtube_logo() {
  case "${1:-}" in
    search|s|browse|tui|find)
      shift
      tui_youtube_search "$@"
      return $? ;;
    cookies|cookie|auth)
      shift
      manage_youtube_cookies "$@"
      return $? ;;
    update-ytdlp|upgrade-ytdlp)
      _yt_bootstrap_latest_bin "${2:-latest}" && echo "Updated local yt-dlp -> $YT_LOCAL_BIN"
      return $? ;;
    -h|--help|help)
      echo "Usage: ff youtube <url> [--audio] [--play] [--player] [--fps N] [--cookies-from-browser BROWSER] [-f]"
      echo "       ff youtube search [query]         Open interactive YouTube Search TUI"
      echo "       ff youtube cookies [browser|file] Configure or auto-detect browser cookies"
      echo "  Downloads the YouTube video (<=480p mp4) into ~/.config/fastfetch/logos/"
      echo "  named after the video title, sets your OS name to the title, and sets your logo."
      echo "  Pass --player (or run 'ff logo-only') to hide all info and use it as a pure video player."
      return 0 ;;
  esac

  if [ $# -eq 0 ]; then
    if [ -t 0 ] && [ -t 1 ]; then
      tui_youtube_search
      return $?
    fi
    echo "Usage: ff youtube <url> [--audio] [--play] [--player] [--fps N] [-f]"
    echo "       ff youtube search [query]"
    return 1
  fi

  local url="" play_audio=0 auto_play=0 force_dl=0 req_fps="" player_mode=0
  local pre_id="" pre_title="" pre_chan="" pre_dur="" opt_browser="" opt_cookie_file=""
  local trim_start="" trim_dur=""
  local arg=""
  while [ $# -gt 0 ]; do
    arg="$1"; shift
    case "$arg" in
      --audio) play_audio=1; auto_play=1 ;;
      --play)  auto_play=1 ;;
      --start)   [ $# -gt 0 ] && { trim_start=$(_parse_time_sec "$1"); shift; } ;;
      --start=*) trim_start=$(_parse_time_sec "${arg#--start=}") ;;
      --trim)    [ $# -gt 0 ] && { trim_dur=$(_parse_time_sec "$1"); shift; } ;;
      --trim=*)  trim_dur=$(_parse_time_sec "${arg#--trim=}") ;;
      --player|--logo-only|--no-info) player_mode=1 ;;
      -f|--force) force_dl=1 ;;
      --fps)      [ $# -gt 0 ] && { req_fps="$1"; shift; } ;;
      --fps=*)    req_fps="${arg#--fps=}" ;;
      --id)       [ $# -gt 0 ] && { pre_id="$1"; shift; } ;;
      --title)    [ $# -gt 0 ] && { pre_title="$1"; shift; } ;;
      --channel)  [ $# -gt 0 ] && { pre_chan="$1"; shift; } ;;
      --duration)
        if [ $# -gt 0 ]; then
          pre_dur="$1"
          shift
        fi ;;
      --duration=*) trim_dur=$(_parse_time_sec "${arg#--duration=}") ;;
      --cookies-from-browser) [ $# -gt 0 ] && { opt_browser="$1"; shift; } ;;
      --cookies-from-browser=*) opt_browser="${arg#--cookies-from-browser=}" ;;
      --cookies)  [ $# -gt 0 ] && { opt_cookie_file="$1"; shift; } ;;
      --cookies=*) opt_cookie_file="${arg#--cookies=}" ;;
      -*) ;;
      *) [ -z "$url" ] && url="$arg" ;;
    esac
  done

  if [ -n "$trim_start" ]; then FF_VIDEO_START="$trim_start"; fi
  if [ -n "$trim_dur" ]; then FF_VIDEO_DURATION="$trim_dur"; fi

  if [ -z "$url" ]; then
    echo "Usage: ff youtube <url> [--audio] [--play] [--start SEC] [--duration SEC] [--player] [--fps N] [-f]"
    echo "       ff youtube search [query]"
    return 1
  fi

  local yt_bin=""
  if ! yt_bin=$(_yt_find_bin); then
    if ! _yt_bootstrap_latest_bin || ! yt_bin=$(_yt_find_bin); then
      _yt_print_missing
      return 1
    fi
  fi

  # Accept bare 11-char YouTube video IDs or partial URLs too
  case "$url" in
    http://*|https://*) ;;
    www.youtube.com/*|youtube.com/*|youtu.be/*|m.youtube.com/*) url="https://$url" ;;
    *)
      if [[ "$url" =~ ^[A-Za-z0-9_-]{11}$ ]]; then
        url="https://www.youtube.com/watch?v=$url"
      fi ;;
  esac

  local vid_id="$pre_id" vid_title="$pre_title" vid_chan="$pre_chan" vid_dur="$pre_dur"
  if [ -z "$vid_title" ] || [ -z "$vid_id" ]; then
    echo "Fetching YouTube video info..."
    local fast_meta=""
    if fast_meta=$(_yt_fast_meta "$url" 2>/dev/null); then
      local fm_id="" fm_t="" fm_c="" fm_d=""
      IFS=$'\t' read -r fm_id fm_t fm_c fm_d <<< "$fast_meta"
      [ -z "$vid_id" ]    && vid_id="$fm_id"
      [ -z "$vid_title" ] && vid_title="$fm_t"
      [ -z "$vid_chan" ]  && vid_chan="$fm_c"
      [ -z "$vid_dur" ]   && vid_dur="$fm_d"
    fi
  fi
  if [ -z "$vid_title" ] || [ -z "$vid_id" ]; then
    if _yt_is_ytdlp "$yt_bin"; then
      local -a mlines=()
      local ml="" meta_cfile=""
      meta_cfile="${opt_cookie_file:-}"
      [ -z "$meta_cfile" ] && meta_cfile=$(_yt_get_cookie_file 2>/dev/null || true)
      if [ -n "$meta_cfile" ] && [ -s "$meta_cfile" ]; then
        while IFS= read -r ml; do
          mlines+=("$ml")
        done < <("$yt_bin" --no-playlist --no-warnings --cookies "$meta_cfile" --print id --print title --print channel --print duration_string "$url" 2>/dev/null | head -n 4 || true)
      fi
      if [ "${#mlines[@]}" -lt 2 ]; then
        while IFS= read -r ml; do
          mlines+=("$ml")
        done < <("$yt_bin" --no-playlist --no-warnings --extractor-args "youtube:player_client=android_vr,tv_embedded,ios,mweb" --print id --print title --print channel --print duration_string "$url" 2>/dev/null | head -n 4 || true)
      fi
      if [ "${#mlines[@]}" -lt 2 ]; then
        local bsp=""
        while IFS= read -r bsp; do
          [ -n "$bsp" ] || continue
          mlines=()
          while IFS= read -r ml; do
            mlines+=("$ml")
          done < <("$yt_bin" --no-playlist --no-warnings --cookies-from-browser "$bsp" --print id --print title --print channel --print duration_string "$url" 2>/dev/null | head -n 4 || true)
          if [ "${#mlines[@]}" -ge 2 ]; then
            mkdir -p "$CONFIG_DIR"
            printf '%s\n' "$bsp" > "$YT_COOKIE_AUTO" 2>/dev/null || true
            break
          fi
        done < <(_yt_list_browser_cookie_specs)
      fi
      [ -z "$vid_id" ]    && vid_id="${mlines[0]:-}"
      [ -z "$vid_title" ] && vid_title="${mlines[1]:-}"
      [ -z "$vid_chan" ]  && vid_chan="${mlines[2]:-}"
      [ -z "$vid_dur" ]   && vid_dur="${mlines[3]:-}"
      [ "$vid_chan" = "NA" ] && vid_chan=""
      [ "$vid_dur" = "NA" ]  && vid_dur=""
    fi
    if [ -z "$vid_title" ]; then
      [ -z "$vid_id" ] && vid_id=$("$yt_bin" --no-playlist --get-id "$url" 2>/dev/null | head -n 1 || true)
      vid_title=$("$yt_bin" --no-playlist --get-title "$url" 2>/dev/null | head -n 1 || true)
    fi
  fi
  if [ -z "$vid_title" ]; then
    echo "Error: could not read video info from '$url'. Check the URL or run 'ff youtube cookies firefox'."
    return 1
  fi

  vid_id=$(printf '%s' "${vid_id:-yt}" | tr -cd 'a-zA-Z0-9_-')
  local clean_name=""
  clean_name=$(_yt_safe_filename "$vid_title")
  mkdir -p "$LOGOS_DIR"
  local dest="$LOGOS_DIR/${clean_name}.mp4"

  # Reuse previously cached file by ID (and migrate legacy yt_<id>_* filenames to clean video titles)
  local cached_path=""
  if [ "$force_dl" -eq 0 ]; then
    if cached_path=$(_yt_index_lookup "$vid_id"); then
      dest="$cached_path"
    elif [ ! -s "$dest" ] && [ -n "$vid_id" ] && [ "$vid_id" != "yt" ]; then
      shopt -s nullglob
      local legacy=""
      for legacy in "$LOGOS_DIR"/yt_"${vid_id}"_*.mp4; do
        if [ -s "$legacy" ]; then
          mv -f "$legacy" "$dest" 2>/dev/null || dest="$legacy"
          break
        fi
      done
      shopt -u nullglob
    fi
  fi

  if [ -s "$dest" ] && [ "$force_dl" -eq 0 ]; then
    echo "Using cached YouTube video: $(basename "$dest")"
  else
    echo "Downloading: $vid_title"
    local tmp_dl="$LOGOS_DIR/.yt_${vid_id}_$$.mp4"
    rm -f "$tmp_dl" 2>/dev/null || true
    local fmt="best[height<=480][ext=mp4]/best[height<=480]/best"
    if command -v ffmpeg &>/dev/null; then
      fmt="bestvideo[height<=480][ext=mp4]+bestaudio[ext=m4a]/best[height<=480][ext=mp4]/best[height<=480]/best"
    fi
    if ! _yt_download_with_fallbacks "$yt_bin" "$fmt" "$tmp_dl" "$url" "$opt_browser" "$opt_cookie_file"; then
      rm -f "$tmp_dl" "$tmp_dl".* 2>/dev/null || true
      echo "Error: failed to download YouTube video."
      return 1
    fi
    # yt-dlp occasionally appends .mp4/.mkv/.webm when merging
    if [ ! -s "$tmp_dl" ]; then
      local cand=""
      for cand in "${tmp_dl}".*; do
        [ -s "$cand" ] && { mv -f "$cand" "$dest"; break; }
      done
    else
      mv -f "$tmp_dl" "$dest"
    fi
    if [ ! -s "$dest" ]; then
      echo "Error: downloaded file not found."
      return 1
    fi
  fi

  _yt_index_save "$vid_id" "$(basename "$dest")" "$vid_title" "$vid_chan" "$vid_dur"
  if [ "$player_mode" -eq 1 ]; then
    clear_all_modules >/dev/null 2>&1 || true
  fi
  # Only set OS name if the os module is active (preserve logo-only / removed-os setups)
  if [ "$(module_exists os)" -gt 0 ]; then
    set_osname "$vid_title"
  fi
  set_logo "$dest"
  echo ""
  echo "YouTube logo applied!"
  if [ "$(module_exists os)" -gt 0 ]; then
    echo "  OS name: $vid_title"
  else
    echo "  Mode:    Logo-only / YouTube player (OS line hidden)"
  fi
  echo "  Logo:    $(basename "$dest")"
  echo "Run 'ff' to play (or 'ff --audio' for sound)."

  if [ "$auto_play" -eq 1 ]; then
    local run_args=()
    [ "$play_audio" -eq 1 ] && run_args+=(--audio)
    [ -n "$req_fps" ] && run_args+=(--fps "$req_fps")
    auto_logo_mode
    auto_fit_and_run "${run_args[@]}"
  fi
}

