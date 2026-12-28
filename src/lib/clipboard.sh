# ── Instant Clipboard Copy (`ff copy [txt|md|ansi]`) ───────────
copy_snapshot() {
  local fmt="${1:-txt}"
  command -v fastfetch &>/dev/null || die "fastfetch is not installed"
  local raw="" payload=""
  raw=$(fastfetch --config "$CONFIG_FILE" --pipe false 2>&1 || true)
  case "${fmt,,}" in
    ansi|raw)
      payload="$raw" ;;
    md|markdown)
      local clean=""
      clean=$(printf '%s\n' "$raw" | sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g')
      payload=$'```text\n'"${clean}"$'\n```' ;;
    txt|text|plain|"")
      payload=$(printf '%s\n' "$raw" | sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g') ;;
    *)
      echo "Usage: fastfetch-config copy [txt|md|ansi]"
      return 1 ;;
  esac

  if command -v wl-copy &>/dev/null && [ -n "${WAYLAND_DISPLAY:-}" ]; then
    printf '%s' "$payload" | wl-copy && { ok "Copied fastfetch ($fmt) to Wayland clipboard via wl-copy"; return 0; }
  fi
  if command -v xclip &>/dev/null && [ -n "${DISPLAY:-}" ]; then
    printf '%s' "$payload" | xclip -selection clipboard && { ok "Copied fastfetch ($fmt) to clipboard via xclip"; return 0; }
  fi
  if command -v xsel &>/dev/null && [ -n "${DISPLAY:-}" ]; then
    printf '%s' "$payload" | xsel --clipboard --input && { ok "Copied fastfetch ($fmt) to clipboard via xsel"; return 0; }
  fi
  if command -v pbcopy &>/dev/null; then
    printf '%s' "$payload" | pbcopy && { ok "Copied fastfetch ($fmt) to macOS clipboard via pbcopy"; return 0; }
  fi
  if command -v clip.exe &>/dev/null; then
    printf '%s' "$payload" | clip.exe && { ok "Copied fastfetch ($fmt) to Windows clipboard via clip.exe"; return 0; }
  fi
  # OSC 52 terminal clipboard fallback (works over SSH in Kitty/WezTerm/Ghostty/iTerm2/Alacritty/tmux)
  if command -v base64 &>/dev/null; then
    local b64=""
    b64=$(printf '%s' "$payload" | base64 | tr -d '\n')
    if [ -t 1 ]; then
      printf '\033]52;c;%s\007' "$b64"
    fi
    ok "Sent fastfetch ($fmt, ${#payload} bytes) to terminal clipboard via OSC 52"
    return 0
  fi
  warn "No clipboard utility found (install wl-copy, xclip, xsel, or pbcopy)"
  return 1
}

