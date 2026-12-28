# ── Context Rules (ff rules): switch profile/theme/logo by place or time ──
_trim_str() {
  local s="${1:-}"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

_rules_cond_match() {
  local cond="" pat="" val="" cols=0 now="" day=""
  cond=$(_trim_str "${1:-}")
  case "$cond" in
    ""|always|any|*) return 0 ;;
    host:*)
      pat="${cond#host:}"; pat="${pat,,}"
      val="${HOSTNAME:-}"; [ -n "$val" ] || val=$(uname -n 2>/dev/null || echo "")
      val="${val,,}"
      [[ "$val" == $pat ]] && return 0
      return 1 ;;
    user:*)
      pat="${cond#user:}"; val="${USER:-}"
      [[ "${val,,}" == "${pat,,}" ]] && return 0
      return 1 ;;
    term:*)
      pat="${cond#term:}"; pat="${pat,,}"
      val="${TERM:-}:${TERM_PROGRAM:-}"; val="${val,,}"
      [[ "$val" == $pat ]] && return 0
      return 1 ;;
    width:*)
      pat="${cond#width:}"
      cols="${COLUMNS:-0}"
      if ! is_numeric "$cols" || [ "$cols" -le 0 ]; then
        cols=$(tput cols 2>/dev/null || echo 100)
      fi
      is_numeric "$cols" || cols=100
      case "$pat" in
        "<"*) is_numeric "${pat#<}" && [ "$cols" -lt "${pat#<}" ] && return 0 ;;
        ">"*) is_numeric "${pat#>}" && [ "$cols" -gt "${pat#>}" ] && return 0 ;;
        *)    is_numeric "$pat" && [ "$cols" -eq "$pat" ] && return 0 ;;
      esac
      return 1 ;;
    time:*)
      pat="${cond#time:}"
      printf -v now '%(%H:%M)T' -1 2>/dev/null || now="00:00"
      local from="${pat%-*}" to="${pat#*-}"
      if [[ "$from" < "$to" || "$from" = "$to" ]]; then
        [[ ("$now" > "$from" || "$now" = "$from") && ("$now" < "$to" || "$now" = "$to") ]] && return 0
      else
        [[ "$now" > "$from" || "$now" < "$to" ]] && return 0
      fi
      return 1 ;;
    day:*)
      pat="${cond#day:}"; pat="${pat,,}"
      printf -v day '%(%a)T' -1 2>/dev/null || day=""
      day="${day,,}"
      [[ ",$pat," == *",$day,"* ]] && return 0
      return 1 ;;
    env:*)
      pat="${cond#env:}"
      local var="${pat%%=*}" want="${pat#*=}"
      val="${!var:-}"
      [[ "${val,,}" == "${want,,}" ]] && return 0
      return 1 ;;
  esac
  return 1
}

_rules_apply_action() {
  local act="" kind="" arg=""
  act=$(_trim_str "${1:-}")
  kind="${act%%:*}"
  arg="${act#*:}"
  case "$kind" in
    profile) manage_profile load "$arg" >/dev/null 2>&1 || warn "rule: profile '$arg' not found" ;;
    preset)  apply_preset "$arg" >/dev/null 2>&1 || warn "rule: preset '$arg' failed" ;;
    theme)   apply_color_theme "$arg" >/dev/null 2>&1 || warn "rule: theme '$arg' failed" ;;
    logo)    set_logo "$arg" >/dev/null 2>&1 || warn "rule: logo '$arg' failed" ;;
    anim)    anim_activate "$arg" >/dev/null 2>&1 || warn "rule: animation '$arg' not found" ;;
    osname)  set_osname "$arg" >/dev/null 2>&1 || true ;;
    fx)      printf '%s\n' "$arg" > "$ACTIVE_FX_FILE" 2>/dev/null || true ;;
    *)       warn "rule: unknown action '$kind'" ;;
  esac
  return 0
}

_rules_each() {
  # Print "when<TAB>then" for every real rule line.
  local line="" when="" then=""
  [ -f "$RULES_FILE" ] || return 0
  while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in *'->'*) ;; *) continue ;; esac
    when=$(_trim_str "${line%%->*}")
    then=$(_trim_str "${line#*->}")
    [ -n "$when" ] && [ -n "$then" ] && printf '%s\t%s\n' "$when" "$then"
  done < "$RULES_FILE"
  return 0
}

rules_cmd() {
  local sub="${1:-list}"
  shift || true
  case "$sub" in
    help|-h|--help)
      echo "Usage: ff rules [list | add <when> <action> | remove <n> | test | apply | on | off]"
      echo ""
      echo "When:   host:<glob>  user:<name>  term:<glob>  width:<N|>N|<N>"
      echo "        time:<HH:MM-HH:MM>  day:<mon,tue,...>  env:<VAR=glob>  always"
      echo "Action: profile:<name> preset:<name> theme:<name> logo:<name> anim:<name> fx:<name> osname:<text>"
      echo ""
      echo "Example: ff rules add 'host:laptop*' 'preset:laptop'"
      echo "         ff rules add 'time:18:00-06:00' 'theme:nord'"
      echo "         ff rules on"
      return 0 ;;
    add|set)
      local when="" then=""
      when=$(_trim_str "${1:-}")
      then=$(_trim_str "${2:-}")
      if [ -z "$when" ] || [ -z "$then" ]; then
        echo "Usage: ff rules add '<when>' '<action>'"
        return 1
      fi
      case "$when" in
        host:*|user:*|term:*|width:*|time:*|day:*|env:*|always|any) ;;
        *) err "Unknown condition '$when' (host, user, term, width, time, day, env, always)"; return 1 ;;
      esac
      case "$then" in
        profile:*|preset:*|theme:*|logo:*|anim:*|fx:*|osname:*) ;;
        *) err "Unknown action '$then' (profile, preset, theme, logo, anim, fx, osname)"; return 1 ;;
      esac
      mkdir -p "$CONFIG_DIR"
      printf '%s -> %s\n' "$when" "$then" >> "$RULES_FILE" || { err "Could not write $RULES_FILE"; return 1; }
      ok "Rule added: $when -> $then"
      info "Turn on automatic switching with: ff rules on"
      return 0 ;;
    list|ls|"")
      local onoff="off" when="" then="" n=0 line="" mark=""
      [ -f "$RULES_FLAG" ] && onoff="on"
      echo "Context rules: $onoff   ($RULES_FILE)"
      echo ""
      if [ ! -s "$RULES_FILE" ]; then
        echo "  No rules yet."
        echo ""
        echo "  Add one: ff rules add 'host:laptop*' 'preset:laptop'"
        return 0
      fi
      while IFS=$'\t' read -r when then; do
        [ -z "$when" ] && continue
        n=$((n + 1))
        mark=" "
        _rules_cond_match "$when" && mark="*"
        printf '  %s %2d) %-28s -> %s\n' "$mark" "$n" "$when" "$then"
      done < <(_rules_each)
      echo ""
      echo "* = matches right now   (ff rules test shows details)"
      [ "$onoff" = "off" ] && echo "Automatic switching is off. Turn it on: ff rules on"
      return 0 ;;
    remove|rm|delete|del)
      local want="${1:-}" n=0 line="" tmp="$RULES_FILE.tmp.$$"
      is_numeric "$want" || { echo "Usage: ff rules remove <number>"; return 1; }
      [ -s "$RULES_FILE" ] || { err "No rules to remove"; return 1; }
      : > "$tmp" 2>/dev/null || { err "Could not write $RULES_FILE"; return 1; }
      while IFS= read -r line; do
        case "$line" in ''|'#'*) printf '%s\n' "$line" >> "$tmp" ; continue ;; esac
        case "$line" in *'->'*) ;; *) printf '%s\n' "$line" >> "$tmp" ; continue ;; esac
        n=$((n + 1))
        [ "$n" -eq "$want" ] && continue
        printf '%s\n' "$line" >> "$tmp"
      done < "$RULES_FILE"
      mv -f "$tmp" "$RULES_FILE" || return 1
      ok "Removed rule $want"
      return 0 ;;
    test)
      local when="" then="" any=0
      if [ ! -s "$RULES_FILE" ]; then
        echo "No rules to test."
        return 0
      fi
      echo "Rules against the current context:"
      echo "  host=${HOSTNAME:-?}  term=${TERM:-?}  cols=${COLUMNS:-?}  user=${USER:-?}"
      echo ""
      while IFS=$'\t' read -r when then; do
        [ -z "$when" ] && continue
        any=1
        if _rules_cond_match "$when"; then
          printf '  %sMATCH%s  %-28s -> %s\n' "$C_GREEN_B" "$C_RST" "$when" "$then"
        else
          printf '  %s  no %s  %-28s -> %s\n' "$C_DIM" "$C_RST" "$when" "$then"
        fi
      done < <(_rules_each)
      [ "$any" -eq 0 ] && echo "  (no valid rules)"
      return 0 ;;
    apply)
      local when="" then="" hits=0
      if [ ! -s "$RULES_FILE" ]; then
        echo "No rules to apply."
        return 0
      fi
      while IFS=$'\t' read -r when then; do
        [ -z "$when" ] && continue
        if _rules_cond_match "$when"; then
          info "Rule $when -> $then"
          _rules_apply_action "$then"
          hits=$((hits + 1))
        fi
      done < <(_rules_each)
      if [ "$hits" -eq 0 ]; then
        echo "No rule matched this machine right now."
      else
        ok "Applied $hits rule(s)"
      fi
      return 0 ;;
    on|enable)
      mkdir -p "$CONFIG_DIR"
      printf 'on\n' > "$RULES_FLAG" 2>/dev/null || { err "Could not enable rules"; return 1; }
      rm -f "$RULES_STATE" 2>/dev/null || true
      ok "Automatic context rules are on (they run on plain 'ff')"
      return 0 ;;
    off|disable)
      rm -f "$RULES_FLAG" "$RULES_STATE" 2>/dev/null || true
      ok "Automatic context rules are off"
      return 0 ;;
    *)
      echo "Usage: ff rules [list | add <when> <action> | remove <n> | test | apply | on | off]"
      return 1 ;;
  esac
}

# Runs matching rules on a plain `ff`, but only when the context really changed.
_rules_autorun() {
  [ -f "$RULES_FLAG" ] || return 0
  [ -s "$RULES_FILE" ] || return 0
  local cols="${COLUMNS:-0}" sig="" prev="" now=""
  if ! is_numeric "$cols" || [ "$cols" -le 0 ]; then
    cols=$(tput cols 2>/dev/null || echo 0)
  fi
  is_numeric "$cols" || cols=0
  printf -v now '%(%Y%m%d%H)T' -1 2>/dev/null || now="0"
  sig="${HOSTNAME:-}|${cols}|${now}|${USER:-}|${TERM:-}"
  if [ -f "$RULES_STATE" ]; then
    IFS= read -r prev < "$RULES_STATE" 2>/dev/null || prev=""
    [ "$prev" = "$sig" ] && return 0
  fi
  local when="" then="" hits=0
  while IFS=$'\t' read -r when then; do
    [ -z "$when" ] && continue
    if _rules_cond_match "$when"; then
      _rules_apply_action "$then"
      hits=$((hits + 1))
    fi
  done < <(_rules_each)
  printf '%s\n' "$sig" > "$RULES_STATE" 2>/dev/null || true
  [ "$hits" -gt 0 ] && info "Applied $hits context rule(s) for this machine" >&2
  return 0
}
