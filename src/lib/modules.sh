# Modules
get_default_pos() {
  case "$1" in
    title) echo 0 ;; separator) echo 1 ;; os) echo 2 ;; host) echo 3 ;;
    kernel) echo 4 ;; uptime) echo 5 ;; packages) echo 6 ;; shell) echo 7 ;;
    de) echo 8 ;; wm) echo 9 ;; terminal) echo 10 ;; terminalfont) echo 11 ;;
    cpu) echo 12 ;; memory) echo 13 ;; swap) echo 14 ;; gpu) echo 15 ;;
    disk) echo 16 ;; locale) echo 17 ;; break) echo 18 ;; colors) echo 19 ;;
    *) echo -1 ;;
  esac
}

list_modules() {
  _heal_os_off
  jq_read -r '.modules[] | if type == "object" then (if .type == "custom" and .key == "OS" then "os" else .type end) else . end' "$CONFIG_FILE"
}
show_module() {
  local name="${1:-}" cmod=""
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  jq_read --arg n "$name" '.modules[] | select(if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)' "$CONFIG_FILE"
}
module_exists() {
  local name="${1:-}" cmod=""
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  jq_read -r --arg n "$name" '[.modules[] | select(if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)] | length' "$CONFIG_FILE"
}

# An unknown name in .modules makes every fastfetch run fail, so check first.
_known_module() {
  local list=""
  list=$(fastfetch --list-modules 2>/dev/null | sed -n 's/^[0-9]*) *\([A-Za-z]*\).*/\1/p' | tr '[:upper:]' '[:lower:]')
  [ -z "$list" ] && return 0
  grep -qxF -- "$1" <<< "$list"
}

add_module() {
  local name="${1:-}" cmod=""
  [ -z "$name" ] && return 0
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  [ "$(module_exists "$name")" -gt 0 ] && { echo "Module '$name' already exists"; return 0; }
  name=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
  if ! _known_module "$name"; then
    err "Unknown module '$name' ('fastfetch --list-modules' prints them all)"
    return 1
  fi
  local pos; pos=$(get_default_pos "$name")
  if [ "$name" = "title" ]; then
    if [ "$(module_exists separator)" -eq 0 ]; then
      jq_apply '.modules = (["title", "separator"] + .modules)'
    else
      jq_apply '.modules = (["title"] + .modules)'
    fi
  elif [ "$name" = "colors" ]; then
    if [ "$(module_exists break)" -eq 0 ] && [ "$(jq_read '(.modules // []) | length' "$CONFIG_FILE")" -gt 0 ]; then
      jq_apply '.modules += ["break", "colors"]'
    else
      jq_apply '.modules += ["colors"]'
    fi
  elif [ "$pos" -ge 0 ]; then
    if [ "$name" = "disk" ]; then
      jq_apply --arg n "$name" --argjson p "$pos" '.modules = (.modules[:$p] + [{type: $n, folders: "/"}] + .modules[$p:])'
    elif [ "$name" = "os" ]; then
      jq_apply --argjson p "$pos" '.modules = (.modules[:$p] + [{type: "os", keyIcon: "\uf17c"}] + .modules[$p:])'
    else
      jq_apply --arg n "$name" --argjson p "$pos" '.modules = (.modules[:$p] + [$n] + .modules[$p:])'
    fi
  else
    [ "$name" = "disk" ] && jq_apply --arg n "$name" '.modules += [{type: $n, folders: "/"}]' \
      || jq_apply --arg n "$name" '.modules += [$n]'
  fi
  echo "Added module: $name"
}

# Custom static label module (e.g. ff module custom "Quote" "Stay curious")
add_custom_module() {
  local key="${1:-}" fmt="${2:-}"
  if [ -z "$key" ] || [ -z "$fmt" ]; then
    echo "Usage: ff module custom <label> <text>"
    return 1
  fi
  jq_apply --arg k "$key" --arg f "$fmt" '.modules += [{type: "custom", key: $k, format: $f}]'
  ok "Added custom module '$key' -> '$fmt'"
}

# Dynamic shell-command module (e.g. ff module cmd "Git" "git rev-parse --abbrev-ref HEAD 2>/dev/null || echo none")
add_command_module() {
  local key="${1:-}" cmd_text="${2:-}"
  if [ -z "$key" ] || [ -z "$cmd_text" ]; then
    echo "Usage: ff module cmd <label> \"<shell-command>\""
    return 1
  fi
  jq_apply --arg k "$key" --arg t "$cmd_text" '.modules += [{type: "command", key: $k, text: $t}]'
  ok "Added dynamic command module '$key'"
}

# Direct JSONC dot-path getter / setter with automatic undo snapshot
get_config_path() {
  local path="${1:-.}"
  jq_read -r "$(_jq_path_expr "$path")" "$CONFIG_FILE"
}

set_config_path() {
  local path="${1:-}" val="${2:-}" expr="" rc=1
  if [ -z "$path" ] || [ $# -lt 2 ]; then
    echo "Usage: ff set <dot.path> <value>"
    return 1
  fi
  expr=$(_jq_path_expr "$path")
  case "$val" in
    true|false|null)
      _jq_apply_raw --argjson v "$val" "$expr = \$v" && rc=0 ;;
    *)
      if [[ "$val" =~ ^-?[0-9]+$ ]]; then
        _jq_apply_raw --argjson v "$val" "$expr = \$v" && rc=0
        [ "$rc" -eq 0 ] || { _jq_apply_raw --arg v "$val" "$expr = \$v" && rc=0; }
      elif [[ "$val" =~ ^[\{\[] ]]; then
        # Object/array values must be valid JSON - report it instead of silently failing.
        _jq_apply_raw --argjson v "$val" "$expr = \$v" && rc=0
      else
        _jq_apply_raw --arg v "$val" "$expr = \$v" && rc=0
      fi ;;
  esac
  if [ "$rc" -ne 0 ]; then
    err "Could not set $path (value is not valid JSON for this path)"
    return 1
  fi
  ok "Set $path = $val"
}

remove_module() {
  local name="${1:-}" cmod=""
  [ -z "$name" ] && return 0
  case "$name" in
    all|none|clear|empty|'*')
      clear_all_modules
      return 0 ;;
  esac
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  _heal_os_off
  if [ "$(module_exists "$name")" -eq 0 ]; then
    echo "Module '$name' not found (already removed)"
    return 0
  fi
  jq_apply --arg n "$name" '
    .modules = [.modules[] | select(if type == "string" then . != $n elif ($n == "os" and .type == "custom" and .key == "OS") then false else .type != $n end)] |
    if $n == "title" and (.modules | length) > 0 and ((.modules[0] | if type == "string" then . else .type end) == "separator") then
      .modules = .modules[1:]
    elif $n == "colors" and (.modules | length) > 0 and ((.modules[(.modules | length) - 1] | if type == "string" then . else .type end) == "break") then
      .modules = .modules[:(.modules | length) - 1]
    else . end |
    if ([.modules[] | select(if type == "string" then (. != "separator" and . != "break") else (.type != "separator" and .type != "break") end)] | length) == 0 then
      .modules = [] | .logo.printRemaining = true
    else . end
  '
  echo "Removed module: $name"
}

# Set a property, keeping booleans, null and integers as they are
set_module() {
  local name="$1" key="$2" value="$3" cmod=""
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  local val_flag="--arg"
  case "$value" in
    true|false|null) val_flag="--argjson" ;;
    *) is_numeric "$value" && val_flag="--argjson" || true ;;
  esac
  local is_string
  is_string=$(jq_read -r --arg n "$name" '[.modules[] | select(type == "string" and . == $n)] | length' "$CONFIG_FILE")
  if [ "$is_string" -gt 0 ]; then
    jq_apply --arg n "$name" --arg k "$key" "$val_flag" v "$value" '
      (.modules | to_entries[] | select(.value == $n)) as $e |
      .modules[$e.key] = {type: $n, ($k): $v}
    '
  else
    local is_obj
    is_obj=$(jq_read -r --arg n "$name" '[.modules[] | select(type == "object") | select(.type == $n or ($n == "os" and .type == "custom" and .key == "OS"))] | length' "$CONFIG_FILE")
    [ "$is_obj" -eq 0 ] && { echo "Module '$name' not found"; return 0; }
    jq_apply --arg n "$name" --arg k "$key" "$val_flag" v "$value" \
      '(.modules[] | select(type == "object") | select(.type == $n or ($n == "os" and .type == "custom" and .key == "OS")))[$k] = $v'
  fi
  echo "Set $name.$key = $value"
}

reset_module() {
  local name="${1:-}" cmod=""
  [ -z "$name" ] && return 0
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  [ "$(module_exists "$name")" -eq 0 ] && { echo "Module '$name' not found"; return 0; }
  jq_apply --arg n "$name" '
    (.modules | to_entries[] | select(.value | if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)) as $e |
    .modules[$e.key] = (
      if $n == "os" then {type: "os", keyIcon: "\uf17c"}
      elif $n == "disk" then {type: "disk", folders: "/"}
      else $n
      end
    )
  '
  echo "Reset '$name' to default"
}

move_module() {
  local name="${1:-}" new_pos="${2:-}" cmod=""
  [ -z "$name" ] || [ -z "$new_pos" ] && return 0
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  is_numeric "$new_pos" || { echo "Position must be a positive integer"; return 0; }
  [ "$(module_exists "$name")" -eq 0 ] && { echo "Module '$name' not found"; return 0; }
  local total; total=$(jq_read '.modules | length' "$CONFIG_FILE")
  [ "$new_pos" -lt 1 ] || [ "$new_pos" -gt "$total" ] && { echo "Position must be between 1 and $total"; return 0; }
  local idx=$((new_pos - 1))
  jq_apply --arg n "$name" --argjson p "$idx" '
    (.modules | to_entries[] | select(.value | if type == "string" then . == $n elif ($n == "os" and .type == "custom" and .key == "OS") then true else .type == $n end)) as $e |
    .modules = (.modules[:$e.key] + .modules[$e.key+1:]) |
    .modules = (.modules[:$p] + [$e.value] + .modules[$p:])
  '
  echo "Moved '$name' to position $new_pos"
}

swap_module_idx() {
  local i="$1" j="$2"
  jq_apply --argjson i "$i" --argjson j "$j" '
    .modules[$i] as $a | .modules[$j] as $b |
    .modules[$i] = $b | .modules[$j] = $a
  '
}

toggle_module() {
  local name="$1" cmod=""
  if cmod=$(_canonical_module "$name"); then name="$cmod"; fi
  if [ "$(module_exists "$name")" -gt 0 ]; then
    remove_module "$name"
  else
    add_module "$name"
  fi
}

# Shorthand Module Setters (e.g. `ff cpu "butt"`, `ff os off`, `ff colors off`)
_canonical_module() {
  local raw="${1:-}"
  [ -z "$raw" ] && return 1
  if [[ "$raw" =~ [A-Z] ]]; then
    raw=$(printf '%s' "$raw" | tr '[:upper:]' '[:lower:]')
  fi
  local norm="${raw//[ _-]/}"
  case "$norm" in
    os|osname|distro)              printf 'os'; return 0 ;;
    title|header|user|username|hostname|userhost) printf 'title'; return 0 ;;
    separator|sep|line|underline|rule|hr) printf 'separator'; return 0 ;;
    ram|mem|memory)                printf 'memory'; return 0 ;;
    pkgs|pkg|packages)             printf 'packages'; return 0 ;;
    term|terminal)                 printf 'terminal'; return 0 ;;
    termfont|terminalfont)         printf 'terminalfont'; return 0 ;;
    termsize|terminalsize)         printf 'terminalsize'; return 0 ;;
    termtheme|terminaltheme)       printf 'terminaltheme'; return 0 ;;
    ip|lan|localip)                printf 'localip'; return 0 ;;
    pubip|wan|publicip)            printf 'publicip'; return 0 ;;
    bat|batt|battery)              printf 'battery'; return 0 ;;
    power|ac|poweradapter)         printf 'poweradapter'; return 0 ;;
    res|resolution|monitor|monitors|display) printf 'display'; return 0 ;;
    proc|procs|processes)          printf 'processes'; return 0 ;;
    load|loadavg)                  printf 'loadavg'; return 0 ;;
    audio|vol|volume|sound)        printf 'sound'; return 0 ;;
    bt|bluetooth)                  printf 'bluetooth'; return 0 ;;
    net|netio)                     printf 'netio'; return 0 ;;
    init|initsystem)               printf 'initsystem'; return 0 ;;
    mobo|motherboard|board)        printf 'board'; return 0 ;;
    music|song|player)             printf 'player'; return 0 ;;
    colors|colorblocks|palette|blocks) printf 'colors'; return 0 ;;
    break|spacer|blank|newline)    printf 'break'; return 0 ;;
    all|every|everything|logoonly) printf 'all'; return 0 ;;
    host|bios|bootmgr|chassis|kernel|uptime|shell|brightness|lm|de|wm|wmtheme|theme|icons|font|cursor|cpu|cpuusage|gpu|swap|disk|diskio|physicaldisk|physicalmemory|btrfs|zpool|media|dns|wifi|datetime|locale|vulkan|opengl|opencl|users|bluetoothradio|camera|gamepad|weather|wallpaper)
      printf '%s' "$norm"; return 0 ;;
    *) return 1 ;;
  esac
}

set_module_text() {
  local name="$1" val="$2"
  if [ "$name" = "os" ]; then
    set_osname "$val"
    return $?
  fi
  if [ "$(module_exists "$name")" -eq 0 ]; then
    add_module "$name" >/dev/null 2>&1 || true
  fi
  local prop="format"
  if [ "$name" = "separator" ]; then
    prop="string"
  elif [ "$name" = "colors" ]; then
    prop="symbol"
    local vlow
    vlow=$(printf '%s' "$val" | tr '[:upper:]' '[:lower:]')
    case "$vlow" in
      block|background|circle|diamond|triangle|star) val="$vlow" ;;
      *) echo "Tip: valid color block symbols are: block, circle, diamond, triangle, star, background"; val="block" ;;
    esac
  fi
  local is_string=""
  is_string=$(jq_read -r --arg n "$name" '[.modules[] | select(type == "string" and . == $n)] | length' "$CONFIG_FILE")
  if [ "$is_string" -gt 0 ]; then
    jq_apply --arg n "$name" --arg k "$prop" --arg v "$val" '
      (.modules | to_entries[] | select(.value == $n)) as $e |
      .modules[$e.key] = {type: $n, ($k): $v}
    '
  else
    jq_apply --arg n "$name" --arg k "$prop" --arg v "$val" \
      '(.modules[] | select(type == "object" and .type == $n))[$k] = $v'
  fi
  echo "Set $name -> $val  (run 'ff $name auto' to restore default)"
}

quick_module_cmd() {
  local mod="$1"; shift
  # Support unquoted two-word module names like `ff terminal font off` or `ff os name off`
  if [ "$mod" = "terminal" ] && [ $# -ge 1 ]; then
    case "${1:-}" in
      font)  mod="terminalfont"; shift ;;
      size)  mod="terminalsize"; shift ;;
      theme) mod="terminaltheme"; shift ;;
    esac
  elif [ "$mod" = "os" ] && [ "${1:-}" = "name" ] && [ $# -ge 2 ]; then
    shift
  fi

  if [ $# -eq 0 ]; then
    if [ "$mod" = "os" ]; then
      echo "Current OS name: $(get_osname)"
      echo "Tip: ff os \"custom text\"  |  ff os auto  |  ff os off"
      return 0
    fi
    if [ "$(module_exists "$mod")" -gt 0 ]; then
      echo "Current '$mod' module:"
      show_module "$mod"
      echo "Tip: ff $mod \"custom text\"  |  ff $mod auto  |  ff $mod off"
    else
      echo "Module '$mod' is currently disabled."
      echo "Tip: ff $mod on  |  ff $mod \"custom text\""
    fi
    return 0
  fi

  if [ $# -eq 1 ]; then
    local act_low
    act_low=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    case "$act_low" in
      auto|reset|default)
        if [ "$mod" = "os" ]; then
          set_osname auto
        elif [ "$(module_exists "$mod")" -gt 0 ]; then
          reset_module "$mod"
        else
          add_module "$mod"
        fi
        return 0 ;;
      off|hide|disable|remove|rm|none)
        remove_module "$mod"
        return 0 ;;
      on|show|enable|add)
        if [ "$mod" = "os" ]; then
          set_osname on
        else
          add_module "$mod"
        fi
        return 0 ;;
      toggle)
        toggle_module "$mod"
        return 0 ;;
    esac
  fi

  if [ "$mod" = "os" ]; then
    set_osname "$*"
    return $?
  fi
  set_module_text "$mod" "$*"
}

