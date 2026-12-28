# Self-update
self_update() {
  local mode="${1:-}" target="${2:-}"
  local URL_BASE="https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main"
  local STABLE_SCRIPT="$URL_BASE/install-ff.sh"
  local TESTING_SCRIPT="$URL_BASE/install-ff-testing.sh"
  local VERSION_FILE="$URL_BASE/autoupdate_latestversion"

  do_install() {
    local url="$1" tmp_inst="" rc=0
    tmp_inst=$(mktemp "${TMPDIR:-/tmp}/ff-update.XXXXXX") || return 1
    if ! curl -fsSL --connect-timeout 10 --max-time 60 "$url" -o "$tmp_inst"; then
      rm -f "$tmp_inst"
      err "Failed to download installer from $url"
      return 1
    fi
    if ! head -n 1 "$tmp_inst" | grep -q '^#!'; then
      rm -f "$tmp_inst"
      err "Downloaded file does not look like a valid installer script."
      return 1
    fi
    # A cut-off download would otherwise run up to wherever it stopped.
    if ! bash -n "$tmp_inst" 2>/dev/null; then
      rm -f "$tmp_inst"
      err "The download is incomplete. Try again."
      return 1
    fi
    bash "$tmp_inst" -nodelete || rc=$?
    rm -f "$tmp_inst"
    return "$rc"
  }

  if [ "$target" = "testing" ]; then
    if [ "$mode" = "check" ]; then
      echo "The testing build is always the newest and is installed with:"
      echo "  bash <(curl -sL $TESTING_SCRIPT)"
      return 0
    fi
    echo "Installing the latest testing build..."
    do_install "$TESTING_SCRIPT"
    exit $?
  fi

  if [ "$mode" = "force" ] || [ "$mode" = "--force" ] || [ "$mode" = "-f" ] || [ "$target" = "force" ] || [ "$target" = "--force" ] || [ "$target" = "-f" ]; then
    echo "Force-reinstalling the latest stable build..."
    do_install "$STABLE_SCRIPT"
    exit $?
  fi

  if [ "$VERSION" = "git-testing" ]; then
    if [ "$mode" = "check" ]; then
      echo "You're on the testing build, which is always the newest."
      echo "Run 'ff update' to install the latest stable build."
      return 0
    fi
    echo "Installing the latest stable build..."
    do_install "$STABLE_SCRIPT"
    exit $?
  fi

  echo "Checking for updates..."
  local remote_version
  remote_version=$(curl -fsSL --connect-timeout 5 --max-time 10 "$VERSION_FILE" 2>/dev/null | tr -d '[:space:]' || true)
  [ -z "$remote_version" ] && { echo "Failed to reach GitHub. Check your internet connection."; return 0; }
  echo "Current: $VERSION"
  echo "Remote:  $remote_version"

  if ! version_lt "$VERSION" "$remote_version"; then
    if version_lt "$remote_version" "$VERSION"; then
      echo "You're up to date! In fact, you're so up to date that you're either aaronYTDev or some other developer (Most likely Madrinth)! Hip, Hip, Hooray!"
    else
      echo "You're up to date! Hip, Hip, Hooray!"
    fi
    return 0
  fi

  [ "$mode" = "check" ] && { echo "Update available ($remote_version)! Run 'ff update' to install."; return 0; }

  local ans="y"
  read -r -p "Continue with update? (Y/n): " ans </dev/tty 2>/dev/null || ans="y"
  case "$ans" in n|N|no) echo "Update canceled."; return 0 ;; esac
  echo; echo "Downloading update..."
  if do_install "$STABLE_SCRIPT"; then
    ok "fastfetch-config updated to $remote_version"
    exit 0
  fi
  exit 1
}

check_update_quiet() {
  [ "$VERSION" = "git-testing" ] && return 0
  [ -d "$BACKUP_DIR" ] || mkdir -p "$BACKUP_DIR"
  local cache_file="$BACKUP_DIR/.update_check" remote_version=""
  if [ -f "$cache_file" ]; then
    local now="${EPOCHSECONDS:-}"
    [ -z "$now" ] && now=$(date +%s)
    local age=$(( now - $(stat_mtime "$cache_file") ))
    if [ "$age" -lt 86400 ]; then
      IFS= read -r remote_version < "$cache_file" 2>/dev/null || true
      remote_version="${remote_version//[[:space:]]/}"
      if [ -n "$remote_version" ] && version_lt "$VERSION" "$remote_version"; then
        echo "[update] Version $remote_version available! Run 'ff update' to install the latest build."
      fi
      return 0
    fi
  fi
  # Refresh update cache asynchronously so `ff` never blocks on network latency
  (
    rv=$(curl -fsSL --connect-timeout 2 --max-time 3 \
      "https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/autoupdate_latestversion" 2>/dev/null \
      | tr -d '[:space:]' || true)
    [ -n "$rv" ] && printf '%s\n' "$rv" > "$cache_file"
  ) >/dev/null 2>&1 &
}

