# ff selftest
selftest_usage() {
  cat <<'STHELP'
ff selftest - check the whole tool without touching your real config

  ff selftest                Run every check
  ff selftest --only <word>  Run only checks whose name contains <word>
  ff selftest -v             Show command output for failed checks
  ff selftest --media        Also test GIF export (needs ffmpeg + ImageMagick)
  ff selftest --keep         Keep the temp folder and print its path

Every check runs in a throwaway HOME, so your config is never touched.
Exit code is 0 when every check passes. No terminal is needed.
STHELP
}

selftest_run() {
  local only="" verbose=0 keep=0 media=0
  while [ $# -gt 0 ]; do
    case "$1" in
      -h|--help|help) selftest_usage; return 0 ;;
      --only)     only="${2:-}"; shift 2 ;;
      --only=*)   only="${1#--only=}"; shift ;;
      -v|--verbose) verbose=1; shift ;;
      --keep)     keep=1; shift ;;
      --media)    media=1; shift ;;
      *) shift ;;
    esac
  done
  command -v jq >/dev/null 2>&1 || { err "jq is required for selftest"; return 1; }
  local self="" sb="" st_pass=0 st_fail=0 good=0
  self="${BASH_SOURCE[0]:-$0}"
  if [ ! -f "$self" ]; then
    self=$(command -v fastfetch-config 2>/dev/null || true)
  fi
  if [ -z "$self" ] || [ ! -f "$self" ]; then
    err "Cannot find the fastfetch-config script to test"
    return 1
  fi
  sb=$(mktemp -d "${TMPDIR:-/tmp}/ffselftest.XXXXXX") || { err "Could not create a temp folder"; return 1; }
  [ "$keep" -eq 1 ] || CLEANUP_FILES+=("$sb")
  mkdir -p "$sb/.config" "$sb/.local/bin"

  _st_run() {
    HOME="$sb" XDG_CONFIG_HOME="$sb/.config" bash "$self" "$@" 2>&1
  }

  _st_report() {
    local name="$1" good="$2" detail="${3:-}"
    if [ -n "$only" ]; then
      case "$name" in *"$only"*) ;; *) return 0 ;; esac
    fi
    if [ "$good" -eq 1 ]; then
      st_pass=$((st_pass + 1))
      printf '  %bok%b    %s\n' "$C_GREEN" "$C_RST" "$name"
    else
      st_fail=$((st_fail + 1))
      printf '  %bfail%b  %s%s\n' "$C_RED" "$C_RST" "$name" "${detail:+ ($detail)}"
    fi
    return 0
  }

  _st_check() {
    local name="$1" expect="$2" needle="$3"
    shift 3
    local out="" rc=0 good=1
    out=$(_st_run "$@") || rc=$?
    case "$expect" in
      fail) [ "$rc" -eq 0 ] && good=0 ;;
      any)  ;;
      *)    [ "$rc" -ne 0 ] && good=0 ;;
    esac
    if [ -n "$needle" ]; then
      case "$out" in *"$needle"*) ;; *) good=0 ;; esac
    fi
    if [ "$good" -eq 0 ] && [ "$verbose" -eq 1 ]; then
      printf '%s\n' "$out" | head -n 6 | sed 's/^/        /'
    fi
    _st_report "$name" "$good" "exit $rc"
    return 0
  }

  printf '\n%bfastfetch-config selftest%b  %s\n' "$C_BOLD" "$C_RST" "$VERSION"
  printf '  %bsandbox: %s%b\n\n' "$C_DIM" "$sb" "$C_RST"

  _st_check "version prints"              ok   "$VERSION"     version
  _st_check "help prints"                 ok   "Usage:"       help
  _st_check "default config is JSON"      ok   '"modules"'    --print-default-config
  _st_check "config bootstraps"           ok   "Version:"     status
  _st_check "get reads a dot path"        ok   ""             get logo.type
  _st_check "set writes numeric path"     ok   "Set .logo.color.1" set .logo.color.1 red
  _st_check "get reads numeric path"      ok   "red"          get .logo.color.1
  _st_check "set rejects bad JSON"        fail "Could not set" set .logo.bogus "[1,2"
  _st_check "logo rejects missing file"   fail "File not found" logo /nope-test.mp4
  _st_check "gif rejects missing file"    fail "File not found" gif play /nope-test.mp4
  _st_check "interact needs a TTY"        fail "interactive terminal" interact
  _st_check "preset applies"              ok   ""             preset minimal
  _st_check "undo works"                  ok   "Undid"        undo
  _st_check "redo works"                  ok   "Redid"        redo
  _st_check "module list works"           ok   "modules"      module list
  _st_check "anim creates"                ok   "ready"        anim new demo --fps 8
  _st_check "anim adds frames"            ok   "Added frame"  anim add demo "  (o o)"
  _st_check "anim lists"                  ok   "demo"         anim list
  _st_check "anim shows"                  ok   "Frames: 2"    anim show demo
  _st_check "anim plays without TTY"      ok   "frame 1/2"    anim play demo --plain --frames 1
  _st_check "anim activates"              ok   "now your logo" anim set demo
  _st_check "anim turns off"              ok   "turned off"   anim off
  _st_check "rules add"                   ok   "Rule added"   rules add "host:*" "preset:minimal"
  _st_check "rules test matches"          ok   "MATCH"        rules test
  _st_check "rules list"                  ok   "host:"        rules list
  _st_check "rules toggles off"           ok   "off"          rules off
  _st_check "journal lists"               ok   "journal"      log list
  _st_check "journal note"                ok   "note added"   log note selftest
  _st_check "alias saves"                 ok   "Shortcut saved" alias set quick "preset minimal"
  _st_check "alias runs"                  ok   ""             quick
  _st_check "alias removes"               ok   "Removed"      alias remove quick
  _st_check "cache shows animations"      ok   "Animations:"  cache status
  _st_check "doctor sees animations"      ok   "animation"    doctor
  _st_check "diag runs"                   ok   "Animations:"  diag
  _st_check "lint runs"                   any  ""             lint

  _st_check "unknown command is caught"   fail "Did you mean 'tetris'" tetriss
  _st_check "unknown module is refused"   fail "Unknown module" module add bogus
  _st_check "unknown color is refused"    fail "Unknown color" color 1 notacolor
  _st_check "bare hex color works"        ok   "#ff8800"      color 1 ff8800
  _st_check "help filters by word"        ok   "alias set"    help alias
  _st_check "alias can't shadow a command" fail "already a command" alias set logo "preset minimal"
  _st_check "diff rejects missing backup" fail "not found"    diff nope

  # Rules that must not match, next to ones that must.
  _st_rule() {
    local want="$1" cond="$2" got=0 out=""
    rm -f "$sb/.config/fastfetch/rules.conf"
    _st_run rules add "$cond" "preset:minimal" >/dev/null || true
    out=$(COLUMNS=100 USER=kid FF_ST_VAR=yes _st_run rules apply) || true
    case "$out" in *"Applied 1 rule"*) got=1 ;; esac
    good=0; [ "$got" -eq "$want" ] && good=1
    _st_report "rule $cond $([ "$want" -eq 1 ] && echo matches || echo "doesn't match")" "$good"
  }
  _st_rule 1 "always"
  _st_rule 1 "user:kid"
  _st_rule 0 "user:someone-else"
  _st_rule 0 "host:no-such-host"
  _st_rule 1 "width:>80"
  _st_rule 0 "width:<80"
  _st_rule 1 "time:00:00-23:59"
  _st_rule 0 "day:nope"
  _st_rule 1 "env:FF_ST_VAR=yes"
  _st_rule 0 "env:FF_ST_VAR=no"
  rm -f "$sb/.config/fastfetch/rules.conf"

  # These compare the config file itself, since the messages can lie.
  local cfg="$sb/.config/fastfetch/config.jsonc" before="" dry=""
  _st_run preset minimal >/dev/null || true
  _st_run color 1 blue >/dev/null || true
  before=$(cat "$cfg")
  for dry in "reset" "undo" "redo" "restore nope" "import /nope" "random" "profile load nope" "clean 0"; do
    # shellcheck disable=SC2086
    _st_run --dry-run $dry >/dev/null || true
    good=0; [ "$before" = "$(cat "$cfg")" ] && good=1
    _st_report "--dry-run $dry changes nothing" "$good"
  done
  _st_run reset >/dev/null || true
  _st_run undo >/dev/null || true
  good=0; [ "$before" = "$(cat "$cfg")" ] && good=1
  _st_report "undo reverts a reset" "$good"

  # A symlinked rc file (stow, chezmoi) has to stay a symlink.
  mkdir -p "$sb/dotrepo"
  printf '# mine\n' > "$sb/dotrepo/bashrc"
  ln -sf "$sb/dotrepo/bashrc" "$sb/.bashrc"
  SHELL=/bin/bash _st_run autostart on >/dev/null || true
  SHELL=/bin/bash _st_run autostart off >/dev/null || true
  good=0; [ -L "$sb/.bashrc" ] && [ "$(sed '/^$/d' "$sb/dotrepo/bashrc")" = "# mine" ] && good=1
  _st_report "autostart keeps a symlinked rc file" "$good"

  # Compose: dotfiles must carry animations
  local dotdir="$sb/dots" rc=0 out=""
  out=$(_st_run dotfiles export "$dotdir") || rc=$?
  if [ "$rc" -eq 0 ] && [ -f "$dotdir/anims/demo/frame_0001.txt" ]; then
    _st_report "dotfiles export includes animations" 1
  else
    _st_report "dotfiles export includes animations" 0 "exit $rc"
    [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
  fi

  if command -v python3 >/dev/null 2>&1; then
    local pack="$sb/test.ffpack"
    rc=0; out=$(_st_run export "$pack") || rc=$?
    if [ "$rc" -eq 0 ] && [ -f "$pack" ] && tar -tzf "$pack" 2>/dev/null | grep -q "assets/anims/demo/"; then
      _st_report "ffpack export includes animations" 1
    else
      _st_report "ffpack export includes animations" 0 "exit $rc"
      [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
    fi
    rm -rf "$sb/.config/fastfetch/anims" "$sb/.config/fastfetch/.active_anim"
    rc=0; out=$(_st_run import "$pack") || rc=$?
    if [ "$rc" -eq 0 ] && [ -f "$sb/.config/fastfetch/anims/demo/frame_0001.txt" ]; then
      _st_report "ffpack import restores animations" 1
    else
      _st_report "ffpack import restores animations" 0 "exit $rc"
      [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
    fi
  else
    printf '  %bskip%b  ffpack checks (python3 missing)\n' "$C_DIM" "$C_RST"
  fi

  if [ "$media" -eq 1 ]; then
    if command -v ffmpeg >/dev/null 2>&1 && { command -v convert >/dev/null 2>&1 || command -v magick >/dev/null 2>&1; }; then
      rc=0; out=$(_st_run record "$sb/card.gif" --frames 3 --fps 3) || rc=$?
      if [ "$rc" -eq 0 ] && [ -f "$sb/card.gif" ]; then
        _st_report "record writes a GIF" 1
      else
        _st_report "record writes a GIF" 0 "exit $rc"
        [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
      fi
      rc=0; out=$(_st_run anim render demo "$sb/anim.gif") || rc=$?
      if [ "$rc" -eq 0 ] && [ -f "$sb/anim.gif" ]; then
        _st_report "anim render writes a GIF" 1
      else
        _st_report "anim render writes a GIF" 0 "exit $rc"
        [ "$verbose" -eq 1 ] && printf '%s\n' "$out" | head -n 4 | sed 's/^/        /'
      fi
    else
      printf '  %bskip%b  record check (needs ffmpeg + ImageMagick)\n' "$C_DIM" "$C_RST"
    fi
  fi

  # Uninstall a copy, never the script under test.
  cp "$self" "$sb/.local/bin/fastfetch-config"
  printf '#!/usr/bin/env bash\nexec "$(dirname "$0")/fastfetch-config" "$@"\n' > "$sb/.local/bin/ff"
  printf '#!/bin/sh\necho real neofetch\n' > "$sb/.local/bin/neofetch"
  chmod +x "$sb/.local/bin/"*
  HOME="$sb" XDG_CONFIG_HOME="$sb/.config" bash "$sb/.local/bin/ff" uninstall --yes >/dev/null 2>&1 || true
  good=0; [ ! -e "$sb/.local/bin/ff" ] && [ ! -e "$sb/.local/bin/fastfetch-config" ] && [ -f "$cfg" ] && good=1
  _st_report "uninstall removes commands, keeps config" "$good"
  good=0; [ -e "$sb/.local/bin/neofetch" ] && good=1
  _st_report "uninstall leaves other programs alone" "$good"

  local total=$((st_pass + st_fail))
  printf '\n'
  if [ "$st_fail" -eq 0 ]; then
    printf '  %b%d/%d checks passed%b\n' "$C_GREEN_B" "$st_pass" "$total" "$C_RST"
    [ "$keep" -eq 1 ] && info "Sandbox kept at $sb"
    return 0
  fi
  printf '  %b%d/%d checks passed, %d failed%b\n' "$C_RED_B" "$st_pass" "$total" "$st_fail" "$C_RST"
  [ "$keep" -eq 1 ] && info "Sandbox kept at $sb"
  return 1
}

