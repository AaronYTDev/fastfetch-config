#!/usr/bin/env bash
# Assembles install-ff.sh from src/.
#
#   ./build.sh           write install-ff.sh
#   ./build.sh --check   fail if install-ff.sh doesn't match src/
#
# A line that reads "#@include path" is replaced by that file, and @VERSION@ by
# the contents of autoupdate_latestversion.
set -euo pipefail
cd "$(dirname "$0")"

out=install-ff.sh
version=$(tr -d '[:space:]' < autoupdate_latestversion)
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

awk -v version="$version" '
  function emit(path,   line, rc, got) {
    while ((rc = (getline line < path)) > 0) {
      got = 1
      if (line ~ /^#@include /) { emit(substr(line, 11)); continue }
      gsub(/@VERSION@/, version, line)
      print line
    }
    if (rc < 0 || !got) {
      print "build.sh: cannot read " path > "/dev/stderr"
      failed = 1
      exit 1
    }
    close(path)
  }
  BEGIN { emit("src/install.sh"); exit failed }
' > "$tmp"
bash -n "$tmp"

if [ "${1:-}" = "--check" ]; then
  cmp -s "$tmp" "$out" || { echo "$out is out of date, run ./build.sh" >&2; exit 1; }
  echo "$out is up to date"
  exit 0
fi

cat "$tmp" > "$out"
chmod +x "$out"
echo "Built $out ($version, $(wc -l < "$out") lines)"
