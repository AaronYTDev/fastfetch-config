#!/usr/bin/env bash
# Testing installer (newest code, might be broken).
#
# This file used to be a full copy of install-ff.sh with only VERSION changed,
# which meant every fix had to be made twice. It is now a thin wrapper: it runs
# install-ff.sh with FF_CHANNEL=testing, which installs the same code and stamps
# it as VERSION="git-testing" so `ff update` knows it is on the testing channel.
set -euo pipefail

RAW_URL="https://raw.githubusercontent.com/AaronYTDev/fastfetch-config/main/install-ff.sh"
SELF_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC="$SELF_DIR/install-ff.sh"
TMP=""

if [ ! -f "$SRC" ]; then
  TMP=$(mktemp "${TMPDIR:-/tmp}/install-ff.XXXXXX.sh")
  trap 'rm -f "$TMP" 2>/dev/null || true' EXIT INT TERM
  if ! curl -fsSL "$RAW_URL" -o "$TMP"; then
    echo ":: Could not download install-ff.sh" >&2
    exit 1
  fi
  SRC="$TMP"
fi

FF_CHANNEL=testing exec bash "$SRC" "$@"
