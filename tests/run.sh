#!/usr/bin/env bash
# Everything CI runs. Needs jq and fastfetch; uses shellcheck if it's there.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
step() { printf '\n== %s\n' "$1"; }

step "install-ff.sh matches src/"
./build.sh --check || fail=1

step "every command in main() is listed in help.sh"
# Otherwise `ff alias` would accept a name that can never run.
known=$(sed -n '/^FF_COMMANDS=/,/^}/p' src/lib/help.sh | tr '" ' '\n\n')
labels=$(sed -n '/^main() {/,$p' src/lib/main.sh | sed -nE 's/^    ([a-z0-9][a-z0-9|_-]*)(\|--[^)]*)?\).*/\1/p' | tr '|' '\n')
for name in $labels; do
  case "$name" in -*) continue ;; esac
  grep -qxF -- "$name" <<< "$known" || { echo "missing: $name"; fail=1; }
done

tool=$(mktemp)
trap 'rm -f "$tool"' EXIT
awk '/<< .FFSCRIPT.$/ { on = 1; next } /^FFSCRIPT$/ { on = 0 } on' install-ff.sh > "$tool"

step "completions parse"
for sh in bash zsh fish; do
  bash "$tool" completions "$sh" > "$tool.$sh"
  grep -q '@COMMANDS@' "$tool.$sh" && { echo "$sh: @COMMANDS@ was not filled in"; fail=1; }
  if command -v "$sh" >/dev/null; then "$sh" -n "$tool.$sh" || fail=1; fi
  rm -f "$tool.$sh"
done

step "python compiles"
for f in src/py/*.py; do
  python3 -c 'import ast, sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$f" || fail=1
done

if command -v shellcheck >/dev/null; then
  step "shellcheck (errors only)"
  # File by file: the assembled script needs more memory than most machines have.
  printf '%s\n' src/*.sh src/lib/*.sh src/wrappers/*.sh build.sh tests/run.sh install-ff-testing.sh \
    | xargs -P 4 -n 6 shellcheck -s bash -S error || fail=1
fi

step "ff selftest"
bash "$tool" selftest -v "$@" || fail=1

echo
[ "$fail" -eq 0 ] && echo "All good." || echo "Something failed, see above."
exit "$fail"
