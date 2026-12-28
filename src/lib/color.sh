# ── Logo Colors & Themes ────────────────────────────────────
get_colors() {
  jq_read -r '(.logo.color // {}) | to_entries[] | select(.value != "") | "\(.key): \(.value)"' "$CONFIG_FILE" 2>/dev/null || true
}

set_color() {
  local slot="${1:-}" raw_c="${2:-}"
  [ -z "$slot" ] || [ -z "$raw_c" ] && { echo "Usage: fastfetch-config color <slot(1-9)> <color>" >&2; return 1; }
  local color_val; color_val=$(resolve_color "$raw_c")
  case "$slot" in
    ''|*[!0-9]*) echo "Warning: slot '$slot' is not a number" >&2; return 1 ;;
    *) if [ "$slot" -lt 1 ] || [ "$slot" -gt 9 ] 2>/dev/null; then
         echo "Warning: slot '$slot' is outside the typical 1-9 range" >&2
       fi ;;
  esac
  jq_apply --arg c "$color_val" --arg s "$slot" \
    '.logo.color = ((.logo.color // {}) + {($s): $c})'
  echo -e "Logo color $slot set to: $(_hex_swatch "$color_val") $color_val"
}

# Unified Color Theme Registry (single source of truth for CLI, TUI, and Live Preview)
# Format: name<TAB>c1 c2 c3 c4 c5 c6
_theme_registry() {
  cat <<'THEMES'
nord	#88C0D0 #81A1C1 #5E81AC #8FBCBB #A3BE8C #B48EAD
catppuccin	#CBA6F7 #89B4FA #94E2D5 #F5C2E7 #FAB387 #A6E3A1
dracula	#BD93F9 #FF79C6 #8BE9FD #50FA7B #FFB86C #FF5555
gruvbox	#FABD2F #FE8019 #FB4934 #B8BB26 #83A598 #D3869B
tokyonight	#7AA2F7 #7DCFFF #BB9AF7 #9ECE6A #E0AF68 #F7768E
rosepine	#EBBCBA #C4A7E7 #9CCFD8 #F6C177 #31748F #EB6F92
monokai	#A6E22E #F92672 #66D9EF #FD971F #AE81FF #E6DB74
everforest	#A7C080 #83C092 #7FBBB3 #DBBC7F #E69875 #D699B6
kanagawa	#7E9CD8 #7FB4CA #957FB8 #98BB6C #E6C384 #E46876
onedark	#61AFEF #C678DD #56B6C2 #98C379 #E5C07B #E06C75
solarized	#268BD2 #2AA198 #859900 #B58900 #CB4B16 #D33682
ayu	#FFB454 #59C2FF #AAD94C #F29668 #D2A6FF #F07178
material	#82AAFF #C792EA #89DDFF #C3E88D #FFCB6B #F07178
synthwave	#FF7EDB #36F9F6 #FEDE5D #72F1B8 #FE4450 #B893CE
gruvbox-light	#B57614 #AF3A03 #9D0006 #79740E #427B58 #8F3F71
matrix	#00FF7F #32CD32 #228B22 #006400 #7CFC00 #98FB98
sunset	#FF6347 #FF8C00 #FFD700 #DC143C #FF1493 #FF7F50
ocean	#00FFFF #00BFFF #1E90FF #40E0D0 #4169E1 #7FFFD4
THEMES
}

_sync_fx_theme_accents() {
  local hex1="$1" hex2="${2:-$1}" tname="${3:-}"
  command -v python3 &>/dev/null || return 0
  python3 - "$CONFIG_DIR/.fx_prefs.json" "$hex1" "$hex2" "$tname" << 'PYFXSYNC' 2>/dev/null || true
import json, os, sys
p, h1, h2 = sys.argv[1], sys.argv[2].lstrip("#"), sys.argv[3].lstrip("#")
tname = sys.argv[4] if len(sys.argv) > 4 else ""
if len(h1) != 6 or len(h2) != 6:
    sys.exit(0)
rgb1 = [int(h1[i:i+2], 16) for i in (0, 2, 4)]
rgb2 = [int(h2[i:i+2], 16) for i in (0, 2, 4)]
d = {}
if os.path.isfile(p):
    try:
        with open(p, "r", encoding="utf-8") as fh:
            d = json.load(fh)
    except Exception:
        d = {}
d["theme_accent_rgb"] = rgb1
d["theme_secondary_rgb"] = rgb2
if tname:
    d["theme_name"] = tname
os.makedirs(os.path.dirname(p), exist_ok=True)
with open(p, "w", encoding="utf-8") as fh:
    json.dump(d, fh, indent=2)
PYFXSYNC
}

apply_color_theme() {
  local theme="${1:-}"
  case "$theme" in
    list)
      echo "Available color themes:"
      local _tn="" _tc="" _c="" _sw=""
      while IFS=$'\t' read -r _tn _tc; do
        _sw=""
        for _c in $_tc; do _sw+="$(_hex_swatch "$_c") "; done
        printf "  %-15s %b\n" "$_tn" "$_sw"
      done < <(_theme_registry)
      return 0 ;;
    mocha) theme="catppuccin" ;;
    tokyo) theme="tokyonight" ;;
    rose) theme="rosepine" ;;
    hacker) theme="matrix" ;;
    fire) theme="sunset" ;;
    cyan) theme="ocean" ;;
    forest) theme="everforest" ;;
    wave) theme="kanagawa" ;;
    random|rand)
      local -a all_themes=()
      local _tn=""
      while IFS=$'\t' read -r _tn _; do
        [ -n "$_tn" ] && all_themes+=("$_tn")
      done < <(_theme_registry)
      theme="${all_themes[$(( RANDOM % ${#all_themes[@]} ))]}" ;;
  esac
  local cols=""
  cols=$(_theme_registry | awk -F'\t' -v t="$theme" '$1 == t { print $2; exit }')
  if [ -z "$cols" ]; then
    echo "Unknown color theme: $theme"
    echo "Available: $(_theme_registry | cut -f1 | tr '\n' ' ')random"
    return 1
  fi
  local c1="" c2="" c3="" c4="" c5="" c6=""
  read -r c1 c2 c3 c4 c5 c6 <<< "$cols"
  jq_apply --arg c1 "$c1" --arg c2 "$c2" --arg c3 "$c3" --arg c4 "$c4" --arg c5 "$c5" --arg c6 "$c6" \
    '.logo.color = {"1":$c1,"2":$c2,"3":$c3,"4":$c4,"5":$c5,"6":$c6}'
  _sync_fx_theme_accents "$c1" "$c2" "$theme"
  echo -e "Applied color theme: ${C_BOLD}${theme}${C_RST} $(_hex_swatch "$c1")$(_hex_swatch "$c2")$(_hex_swatch "$c3")$(_hex_swatch "$c4")"
}

# Smooth 6-stop RGB Gradient Colorizer (named presets or any two colors)
apply_color_gradient() {
  local arg1="${1:-list}" arg2="${2:-}"
  local c_start="" c_end="" gname=""
  case "${arg1,,}" in
    ""|list|ls)
      echo "Available gradient presets (or pass any two hex/named colors: ff color gradient #38bdf8 #f472b6):"
      local _g="" _a="" _b=""
      while IFS='|' read -r _g _a _b; do
        printf "  %-10s %b -> %b  (%s -> %s)\n" "$_g" "$(_hex_swatch "$_a")" "$(_hex_swatch "$_b")" "$_a" "$_b"
      done << 'GPRESETS'
cyber|#00f5ff|#ff2a9d
aurora|#34d399|#818cf8
ember|#fb923c|#ef4444
mint|#2dd4bf|#a7f3d0
vapor|#c084fc|#38bdf8
gold|#fde047|#f97316
ocean|#0284c7|#22d3ee
sunset|#f472b6|#fbbf24
GPRESETS
      return 0 ;;
    cyber)  gname="cyber";  c_start="#00f5ff"; c_end="#ff2a9d" ;;
    aurora) gname="aurora"; c_start="#34d399"; c_end="#818cf8" ;;
    ember)  gname="ember";  c_start="#fb923c"; c_end="#ef4444" ;;
    mint)   gname="mint";   c_start="#2dd4bf"; c_end="#a7f3d0" ;;
    vapor)  gname="vapor";  c_start="#c084fc"; c_end="#38bdf8" ;;
    gold)   gname="gold";   c_start="#fde047"; c_end="#f97316" ;;
    ocean)  gname="ocean";  c_start="#0284c7"; c_end="#22d3ee" ;;
    sunset) gname="sunset"; c_start="#f472b6"; c_end="#fbbf24" ;;
    *)
      if [ -z "$arg2" ]; then
        warn "Provide a preset (cyber/aurora/ember/mint/vapor/gold/ocean/sunset) or two colors: ff color gradient <c1> <c2>"
        return 1
      fi
      c_start=$(resolve_color "$arg1")
      c_end=$(resolve_color "$arg2")
      gname="${c_start}->${c_end}" ;;
  esac
  command -v python3 &>/dev/null || { warn "python3 is required for RGB gradient interpolation"; return 1; }
  local stops=""
  stops=$(python3 - "$c_start" "$c_end" << 'PYGRAD'
import sys
def parse_hex(s):
    s = s.strip().lstrip("#")
    if len(s) == 6 and all(c in "0123456789abcdefABCDEF" for c in s):
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
    return None
a = parse_hex(sys.argv[1])
b = parse_hex(sys.argv[2])
if not a or not b:
    sys.exit(1)
out = []
for i in range(6):
    t = i / 5.0
    r = int(round(a[0] + (b[0] - a[0]) * t))
    g = int(round(a[1] + (b[1] - a[1]) * t))
    bl = int(round(a[2] + (b[2] - a[2]) * t))
    out.append(f"#{r:02x}{g:02x}{bl:02x}")
print(" ".join(out))
PYGRAD
  ) || { warn "Invalid gradient colors (use #RRGGBB or named palette colors)"; return 1; }
  local s1="" s2="" s3="" s4="" s5="" s6=""
  read -r s1 s2 s3 s4 s5 s6 <<< "$stops"
  jq_apply --arg c1 "$s1" --arg c2 "$s2" --arg c3 "$s3" --arg c4 "$s4" --arg c5 "$s5" --arg c6 "$s6" \
    '.logo.color = {"1":$c1,"2":$c2,"3":$c3,"4":$c4,"5":$c5,"6":$c6} | .display = ((.display // {}) + {color: ((.display.color // {}) + {keys: $c2, title: $c1, separator: $c4})})'
  _sync_fx_theme_accents "$s1" "$s6" "gradient:${gname}"
  echo -e "Applied smooth gradient ${C_BOLD}${gname}${C_RST}: $(_hex_swatch "$s1")$(_hex_swatch "$s2")$(_hex_swatch "$s3")$(_hex_swatch "$s4")$(_hex_swatch "$s5")$(_hex_swatch "$s6")"
}

# WCAG 2.1 Terminal Contrast Auditor & Auto-Fixer
audit_colors() {
  local fix=0 bg_mode="auto" arg=""
  for arg in "$@"; do
    case "$arg" in
      --fix|-f) fix=1 ;;
      --light)  bg_mode="light" ;;
      --dark)   bg_mode="dark" ;;
    esac
  done
  command -v python3 &>/dev/null || { warn "python3 is required for color contrast audit"; return 1; }
  local raw=""
  raw=$(strip_jsonc "$CONFIG_FILE" 2>/dev/null || cat "$CONFIG_FILE")
  local fixed_json=""
  fixed_json=$(FF_AUDIT_RAW="$raw" COLORFGBG="${COLORFGBG:-}" python3 - "$bg_mode" "$fix" << 'PYAUDIT'
#@include src/py/color_audit.py
PYAUDIT
  )
  if [ "$fix" -eq 1 ] && [ -n "$fixed_json" ]; then
    _push_undo_snapshot
    printf '%s\n' "$fixed_json" > "$CONFIG_FILE"
    rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
    ok "Harmonized low-contrast colors (run 'ff undo' to revert)"
  fi
}

reset_colors() { jq_apply '.logo.color = {}'; echo "All logo color overrides cleared"; }

_detect_active_wallpaper() {
  local wp=""
  # 1. GNOME / Cinnamon / MATE
  if command -v gsettings &>/dev/null; then
    local scheme=""
    scheme=$(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null || true)
    if [[ "$scheme" == *dark* ]]; then
      wp=$(gsettings get org.gnome.desktop.background picture-uri-dark 2>/dev/null | tr -d "'" || true)
    fi
    [ -z "$wp" ] && wp=$(gsettings get org.gnome.desktop.background picture-uri 2>/dev/null | tr -d "'" || true)
    wp="${wp#file://}"
    wp="${wp//%20/ }"
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  # 2. KDE Plasma
  local kde_rc="$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc"
  if [ -f "$kde_rc" ]; then
    wp=$(awk -F= '/^Image=/{gsub(/^file:\/\//, "", $2); p=$2} END{print p}' "$kde_rc" 2>/dev/null || true)
    wp="${wp//%20/ }"
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  # 3. Hyprpaper / swww / feh / nitrogen
  if command -v swww &>/dev/null; then
    wp=$(swww query 2>/dev/null | sed -nE 's/.*image: (.*)$/\1/p' | head -n 1 || true)
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  if command -v hyprctl &>/dev/null; then
    wp=$(hyprctl hyprpaper listactive 2>/dev/null | awk -F= '{gsub(/^[[:space:]]+/, "", $2); print $2}' | head -n 1 || true)
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  if [ -f "$HOME/.fehbg" ]; then
    wp=$(sed -nE "s/.*'([^']+)'.*/\1/p" "$HOME/.fehbg" | head -n 1 || true)
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  if [ -f "$HOME/.config/nitrogen/bg-saved.cfg" ]; then
    wp=$(awk -F= '/^file=/{print $2; exit}' "$HOME/.config/nitrogen/bg-saved.cfg" 2>/dev/null || true)
    [ -n "$wp" ] && [ -f "$wp" ] && { echo "$wp"; return 0; }
  fi
  return 1
}

# Auto-Theme & Contrast Synchronizer (--sync-theme [wallpaper|terminal|yt:<id>|<file>])
sync_theme() {
  local req="${1:-auto}"
  command -v python3 &>/dev/null || { echo "Error: python3 is required for --sync-theme"; return 1; }

  local src_path="" src_label="terminal-palette" tmp_thumb=""
  if [ "$req" = "wallpaper" ]; then
    src_path=$(_detect_active_wallpaper 2>/dev/null || true)
    [ -n "$src_path" ] && src_label="wallpaper:${src_path##*/}"
  elif [ "$req" = "terminal" ]; then
    src_path=""
    src_label="terminal-palette"
  elif [[ "$req" == yt:* ]]; then
    local yid="${req#yt:}"
    tmp_thumb=$(mktemp "${TMPDIR:-/tmp}/ff_sync_yt.XXXXXX.jpg")
    CLEANUP_FILES+=("$tmp_thumb")
    if command -v curl &>/dev/null && curl -fsSL --max-time 6 "https://i.ytimg.com/vi/${yid}/hqdefault.jpg" -o "$tmp_thumb" 2>/dev/null && [ -s "$tmp_thumb" ]; then
      src_path="$tmp_thumb"
      src_label="youtube-thumb:${yid}"
    fi
  elif [ "$req" != "auto" ] && [ -f "$(_expand_path "$req")" ]; then
    src_path=$(_expand_path "$req")
    src_label="media:${src_path##*/}"
  else
    # Auto order: active image/video logo -> active wallpaper -> last YouTube thumbnail -> terminal palette
    local cur_src=""
    cur_src=$(jq_read -r '.logo.source // ""' "$CONFIG_FILE" 2>/dev/null || true)
    if [ -n "$cur_src" ] && [ -f "$cur_src" ] && { is_image_ext "$cur_src" || is_video_ext "$cur_src"; }; then
      src_path="$cur_src"
      src_label="logo:${cur_src##*/}"
    elif src_path=$(_detect_active_wallpaper 2>/dev/null) && [ -n "$src_path" ]; then
      src_label="wallpaper:${src_path##*/}"
    elif [ -f "$YT_INDEX_FILE" ] && command -v curl &>/dev/null; then
      local last_yid=""
      IFS=$'\t' read -r last_yid _ < "$YT_INDEX_FILE" 2>/dev/null || true
      if [ -n "$last_yid" ] && [[ "$last_yid" != file:* ]]; then
        tmp_thumb=$(mktemp "${TMPDIR:-/tmp}/ff_sync_yt.XXXXXX.jpg")
        CLEANUP_FILES+=("$tmp_thumb")
        if curl -fsSL --max-time 5 "https://i.ytimg.com/vi/${last_yid}/hqdefault.jpg" -o "$tmp_thumb" 2>/dev/null && [ -s "$tmp_thumb" ]; then
          src_path="$tmp_thumb"
          src_label="youtube-thumb:${last_yid}"
        fi
      fi
    fi
  fi

  local bg_mode="dark"
  if [ -n "${COLORFGBG:-}" ]; then
    local bg_idx="${COLORFGBG##*;}"
    if is_numeric "$bg_idx" && [ "$bg_idx" -ge 7 ] && [ "$bg_idx" -ne 8 ]; then
      bg_mode="light"
    fi
  fi

  local res=""
  res=$(python3 -c '
import colorsys, json, math, os, shutil, struct, subprocess, sys, zlib

src_path = sys.argv[1]
bg_mode = sys.argv[2]
fx_prefs_path = sys.argv[3]
src_label = sys.argv[4]

bg_rgb = (244, 246, 250) if bg_mode == "light" else (18, 21, 30)

def rel_lum(r, g, b):
    def ch(v):
        v /= 255.0
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)

def contrast_ratio(c1, c2):
    l1, l2 = rel_lum(*c1), rel_lum(*c2)
    hi, lo = max(l1, l2), min(l1, l2)
    return (hi + 0.05) / (lo + 0.05)

def ensure_contrast(rgb, bg, target=4.5):
    if contrast_ratio(rgb, bg) >= target:
        return rgb
    r, g, b = rgb[0] / 255.0, rgb[1] / 255.0, rgb[2] / 255.0
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    s = max(0.35, min(0.95, s))
    step = 0.03 if bg_mode == "dark" else -0.03
    for _ in range(34):
        l = max(0.08, min(0.92, l + step))
        nr, ng, nb = colorsys.hls_to_rgb(h, l, s)
        cand = (int(round(nr * 255)), int(round(ng * 255)), int(round(nb * 255)))
        if contrast_ratio(cand, bg) >= target:
            return cand
    return (210, 232, 255) if bg_mode == "dark" else (24, 48, 86)

def hex_of(rgb):
    return "#{:02X}{:02X}{:02X}".format(*rgb)

def decode_ppm_or_png(path):
    # Pure-stdlib fallback for PPM (P6) and non-interlaced 8-bit RGB/RGBA PNG
    try:
        data = open(path, "rb").read()
    except Exception:
        return []
    if data[:2] == b"P6":
        i = 2
        toks = []
        while len(toks) < 3 and i < len(data):
            while i < len(data) and data[i:i+1] in b" \t\r\n":
                i += 1
            if i < len(data) and data[i:i+1] == b"#":
                while i < len(data) and data[i:i+1] != b"\n":
                    i += 1
                continue
            j = i
            while j < len(data) and data[j:j+1] not in b" \t\r\n":
                j += 1
            toks.append(data[i:j])
            i = j
        i += 1
        raw = data[i:]
        return [(raw[k], raw[k+1], raw[k+2]) for k in range(0, len(raw) - 2, 3)]
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        pos = 8
        w = h = bitd = ctype = 0
        idat = bytearray()
        while pos + 8 <= len(data):
            ln = struct.unpack(">I", data[pos:pos+4])[0]
            tag = data[pos+4:pos+8]
            chunk = data[pos+8:pos+8+ln]
            pos += 12 + ln
            if tag == b"IHDR" and len(chunk) >= 10:
                w, h, bitd, ctype = struct.unpack(">IIBB", chunk[:10])
            elif tag == b"IDAT":
                idat.extend(chunk)
            elif tag == b"IEND":
                break
        if bitd == 8 and ctype in (2, 6) and w > 0 and h > 0:
            bpp = 3 if ctype == 2 else 4
            raw = zlib.decompress(bytes(idat))
            stride = w * bpp
            out = []
            prev = bytearray(stride)
            idx = 0
            for _ in range(h):
                if idx >= len(raw):
                    break
                flt = raw[idx]; idx += 1
                row = bytearray(raw[idx:idx+stride]); idx += stride
                if len(row) < stride:
                    break
                if flt == 1:
                    for x in range(bpp, stride):
                        row[x] = (row[x] + row[x - bpp]) & 0xFF
                elif flt == 2:
                    for x in range(stride):
                        row[x] = (row[x] + prev[x]) & 0xFF
                elif flt == 3:
                    for x in range(stride):
                        a = row[x - bpp] if x >= bpp else 0
                        row[x] = (row[x] + ((a + prev[x]) >> 1)) & 0xFF
                elif flt == 4:
                    for x in range(stride):
                        a = row[x - bpp] if x >= bpp else 0
                        b = prev[x]
                        c = prev[x - bpp] if x >= bpp else 0
                        p = a + b - c
                        pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                        pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                        row[x] = (row[x] + pr) & 0xFF
                prev = row
                step = max(1, (w // 32)) * bpp
                for x in range(0, stride - 2, step):
                    out.append((row[x], row[x+1], row[x+2]))
            return out
    return []

pixels = []
if src_path and os.path.isfile(src_path):
    if shutil.which("ffmpeg"):
        try:
            proc = subprocess.run(
                ["ffmpeg", "-v", "error", "-i", src_path, "-vframes", "1", "-vf", "scale=48:48:flags=area", "-f", "rawvideo", "-pix_fmt", "rgb24", "-"],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=5
            )
            raw = proc.stdout
            if len(raw) >= 3:
                pixels = [(raw[k], raw[k+1], raw[k+2]) for k in range(0, len(raw) - 2, 3)]
        except Exception:
            pixels = []
    if not pixels:
        pixels = decode_ppm_or_png(src_path)

if pixels:
    buckets = {}
    for r, g, b in pixels:
        h, l, s = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0)
        if l < 0.08 or l > 0.94:
            continue
        key = (r >> 4, g >> 4, b >> 4)
        wgt = 1.0 + s * 3.2 + (0.6 if 0.25 <= l <= 0.75 else 0.0)
        cur = buckets.get(key)
        if cur is None:
            buckets[key] = [wgt, r * wgt, g * wgt, b * wgt]
        else:
            cur[0] += wgt; cur[1] += r * wgt; cur[2] += g * wgt; cur[3] += b * wgt
    ranked = sorted(buckets.values(), key=lambda x: x[0], reverse=True)
    chosen = []
    for wgt, sr, sg, sb in ranked:
        cand = (int(sr / wgt), int(sg / wgt), int(sb / wgt))
        if all(math.dist(cand, ex) >= 48.0 for ex in chosen):
            chosen.append(cand)
        if len(chosen) >= 4:
            break
    if not chosen:
        chosen = [(110, 200, 245)]
    while len(chosen) < 4:
        base = chosen[0]
        h, l, s = colorsys.rgb_to_hls(base[0]/255.0, base[1]/255.0, base[2]/255.0)
        nh = (h + 0.14 * len(chosen)) % 1.0
        nr, ng, nb = colorsys.hls_to_rgb(nh, max(0.45, min(0.75, l)), max(0.55, s))
        chosen.append((int(nr * 255), int(ng * 255), int(nb * 255)))
else:
    # Deterministic terminal palette fallback (high-contrast Tokyo/Cyan harmony)
    chosen = [(122, 162, 247), (125, 207, 255), (187, 154, 247), (158, 206, 106)]

palette = [ensure_contrast(c, bg_rgb, 4.6) for c in chosen[:4]]
ratios = [round(contrast_ratio(c, bg_rgb), 2) for c in palette]

# Persist 3D FX shader accents into .fx_prefs.json
prefs = {}
try:
    if os.path.isfile(fx_prefs_path):
        prefs = json.load(open(fx_prefs_path, "r", encoding="utf-8"))
except Exception:
    prefs = {}
prefs["theme_accent_rgb"] = list(palette[0])
prefs["theme_secondary_rgb"] = list(palette[1])
prefs["theme_tertiary_rgb"] = list(palette[2])
prefs["theme_border_rgb"] = list(palette[3])
prefs["theme_source"] = src_label
prefs["theme_contrast"] = ratios
try:
    os.makedirs(os.path.dirname(fx_prefs_path), exist_ok=True)
    with open(fx_prefs_path, "w", encoding="utf-8") as f:
        json.dump(prefs, f, indent=2)
except Exception:
    pass

print("\t".join([hex_of(c) for c in palette] + [str(min(ratios)), src_label]))
' "$src_path" "$bg_mode" "$CONFIG_DIR/.fx_prefs.json" "$src_label" 2>/dev/null || true)

  if [ -z "$res" ]; then
    echo "Error: failed to extract palette for --sync-theme"
    return 1
  fi
  local c1="" c2="" c3="" c4="" min_cr="" used_src=""
  IFS=$'\t' read -r c1 c2 c3 c4 min_cr used_src <<< "$res"
  jq_apply --arg c1 "$c1" --arg c2 "$c2" --arg c3 "$c3" --arg c4 "$c4" \
    '.logo.color = {"1":$c1,"2":$c2,"3":$c3,"4":$c4} | .display.color.keys = $c1 | .display.color.title = $c2 | .display.color.separator = $c3'
  echo -e "Synced harmonized theme from ${C_CYAN_B}${used_src}${C_RST} (min contrast ${min_cr}:1 vs ${bg_mode} bg):"
  echo -e "  Primary: $(_hex_swatch "$c1") $c1  Secondary: $(_hex_swatch "$c2") $c2  Accent: $(_hex_swatch "$c3") $c3  Border: $(_hex_swatch "$c4") $c4"
  return 0
}

list_color_names() {
  color_map | awk '{print $1}' | sort
}

search_colors() {
  local term="$1" n="" h="" found=0
  shopt -s nocasematch
  while read -r n h; do
    [ -z "$n" ] && continue
    if [[ "$n" == *"$term"* ]]; then
      printf '  %b %-22s %s\n' "$(_hex_swatch "$h")" "$n" "$h"
      found=1
    fi
  done < <(color_map)
  shopt -u nocasematch
  [ "$found" -eq 0 ] && echo "No colors matching '$term'"
  return 0
}

