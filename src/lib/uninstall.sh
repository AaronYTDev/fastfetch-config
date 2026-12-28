uninstall_ff() {
  local purge=0 yes=0 arg="" f="" ans="" bin_dir=""
  for arg in "$@"; do
    case "$arg" in
      --purge) purge=1 ;;
      -y|--yes) yes=1 ;;
      *)
        echo "Usage: ff uninstall [--purge] [--yes]"
        echo "  --purge  Also delete $CONFIG_DIR (config, logos, backups, profiles)"
        echo "  --yes    Don't ask first"
        case "$arg" in -h|--help|help) return 0 ;; esac
        return 1 ;;
    esac
  done

  bin_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  local -a files=()
  # The wrappers are only ours if they mention us: fetch and neofetch could be
  # the real programs.
  for f in ff fetch neofetch; do
    if [ -f "$bin_dir/$f" ] && grep -q 'fastfetch-config' "$bin_dir/$f" 2>/dev/null; then
      files+=("$bin_dir/$f")
    fi
  done
  local data="${XDG_DATA_HOME:-$HOME/.local/share}"
  for f in "$data"/bash-completion/completions/{ff,fetch,neofetch,fastfetch-config} \
           "$data/zsh/site-functions/_ff" \
           "${XDG_CONFIG_HOME:-$HOME/.config}/fish/completions/ff.fish"; do
    if [ -f "$f" ] && grep -q '^# ff completions for' "$f" 2>/dev/null; then
      files+=("$f")
    fi
  done
  files+=("$bin_dir/fastfetch-config")

  echo "This removes:"
  printf '  %s\n' "${files[@]}"
  if [ "$purge" -eq 1 ]; then
    echo "  $CONFIG_DIR (config, logos, backups, profiles)"
  else
    echo "Your config stays in $CONFIG_DIR."
  fi
  if [ "${FF_DRY_RUN:-0}" -eq 1 ]; then
    echo "[dry-run] Nothing was removed."
    return 0
  fi
  if [ "$yes" -eq 0 ]; then
    printf 'Go ahead? (y/N): '
    { read -r ans </dev/tty; } 2>/dev/null || { echo; err "No terminal to ask on. Use --yes."; return 1; }
    case "$ans" in y|Y|yes) ;; *) echo "Canceled"; return 0 ;; esac
  fi

  manage_autostart off >/dev/null 2>&1 || true
  rm -f "${files[@]}"
  [ "$purge" -eq 1 ] && rm -rf "$CONFIG_DIR"
  ok "Uninstalled."
  echo "~/.local/bin is still on your PATH, since other programs use it too."
  echo "To undo that, delete the line under '# Added by fastfetch-config installer' in your shell rc."
}

