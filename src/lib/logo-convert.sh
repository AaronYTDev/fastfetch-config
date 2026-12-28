# ── Image-to-ASCII / Unicode Portable Logo Converter ─────────
convert_logo_ascii() {
  local src="${1:-}" width="${2:-34}" style="${3:-blocks}"
  [ -n "$src" ] || { echo "Usage: fastfetch-config logo ascii <image-path> [width=34] [blocks|braille|ascii]"; return 1; }
  src=$(_expand_path "$src")
  if [ ! -f "$src" ]; then
    local resolved=""
    if resolved=$(_resolve_logo_file "$src" 1 2>/dev/null); then
      src="$resolved"
    else
      warn "Image file not found: $src"
      return 1
    fi
  fi
  is_numeric "$width" || width=34
  [ "$width" -lt 10 ] && width=10
  [ "$width" -gt 72 ] && width=72
  style="${style,,}"
  case "$style" in
    blocks|half|block) style="blocks" ;;
    braille|dots)      style="braille" ;;
    ascii|text)        style="ascii" ;;
    *) style="blocks" ;;
  esac

  mkdir -p "$LOGOS_DIR"
  local base="${src##*/}"
  base="${base%.*}"
  local slug=""
  slug=$(_safe_slug "$base" 2>/dev/null || echo "custom")
  local out_file="$LOGOS_DIR/${slug}-${style}.txt"

  if command -v chafa &>/dev/null; then
    local sym="half"
    [ "$style" = "braille" ] && sym="braille"
    [ "$style" = "ascii" ] && sym="ascii"
    local height=$(( width / 2 ))
    [ "$height" -lt 8 ] && height=8
    if chafa --format=symbols --symbols="$sym" --size="${width}x${height}" "$src" > "$out_file" 2>/dev/null && [ -s "$out_file" ]; then
      jq_apply --arg p "$out_file" '.logo.type = "file" | .logo.source = $p | del(.logo.width, .logo.height, .logo.preserveAspectRatio)'
      ok "Converted image -> $out_file (${width}w, $style via chafa) and activated"
      return 0
    fi
  fi

  command -v python3 &>/dev/null || { warn "Install 'chafa' or 'python3' to convert images to ASCII/Unicode logos"; return 1; }
  if python3 - "$src" "$out_file" "$width" "$style" << 'PYASCII'
#@include src/py/image_to_ascii.py
PYASCII
  then
    jq_apply --arg p "$out_file" '.logo.type = "file" | .logo.source = $p | del(.logo.width, .logo.height, .logo.preserveAspectRatio)'
    ok "Converted image -> $out_file (${width}w, $style) and activated"
    return 0
  fi
  return 1
}

# ── Smart Remote Logo Fetcher (`ff logo fetch <url|gh:user> [--ascii]`) ──
fetch_remote_logo() {
  local spec="${1:-}" opt="${2:-}"
  [ -n "$spec" ] || { echo "Usage: fastfetch-config logo fetch <url|gh:username> [--ascii]"; return 1; }
  local url="" slug="remote" ext="png"
  if [[ "$spec" == gh:* ]] || [[ "$spec" == github:* ]]; then
    local user="${spec#*:}"
    user=$(_safe_slug "$user" 2>/dev/null || true)
    [ -n "$user" ] || { warn "Invalid GitHub username"; return 1; }
    url="https://github.com/${user}.png?size=256"
    slug="gh-${user}"
    ext="png"
  elif [[ "$spec" =~ ^https?:// ]]; then
    url="$spec"
    local bn="${spec%%\?*}"
    bn="${bn##*/}"
    local cand_ext="${bn##*.}"
    case "${cand_ext,,}" in
      png|jpg|jpeg|webp|gif|txt) ext="${cand_ext,,}" ;;
    esac
    slug=$(_safe_slug "${bn%.*}" 2>/dev/null || echo "remote-logo")
  else
    warn "Provide an http(s):// image URL or gh:<username>"
    return 1
  fi

  mkdir -p "$LOGOS_DIR"
  local dest="$LOGOS_DIR/${slug}.${ext}"
  info "Fetching logo from $url ..."
  if command -v curl &>/dev/null; then
    curl -fsSL --max-time 20 -o "$dest" "$url" || { rm -f "$dest"; warn "Download failed: $url"; return 1; }
  elif command -v wget &>/dev/null; then
    wget -qO "$dest" "$url" || { rm -f "$dest"; warn "Download failed: $url"; return 1; }
  else
    warn "curl or wget is required to fetch remote logos"
    return 1
  fi
  [ -s "$dest" ] || { rm -f "$dest"; warn "Downloaded file was empty"; return 1; }
  if [ "$opt" = "--ascii" ] || [ "$opt" = "ascii" ]; then
    convert_logo_ascii "$dest" 34 blocks
  else
    set_logo "$dest"
  fi
}

