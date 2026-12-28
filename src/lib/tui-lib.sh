# ── Output colors & TUI Accent Engine ─────────────────────────
C_RED='\033[0;31m'; C_GREEN='\033[0;32m'; C_YELLOW='\033[1;33m'
C_CYAN='\033[0;36m'; C_RST='\033[0m'
C_BOLD='\033[1m'
C_DIM='\033[2m'; C_UNDER='\033[4m'; C_REV='\033[7m'
C_CYAN_B='\033[1;36m'; C_GREEN_B='\033[1;32m'; C_MAGENTA='\033[0;35m'
C_MAGENTA_B='\033[1;35m'; C_BLUE='\033[0;34m'; C_WHITE='\033[1;37m'
C_BG_BLUE='\033[44m'; C_BG_CYAN='\033[46m'
C_RED_B='\033[1;31m'; C_YELLOW_B='\033[1;33m'
C_SEL_BG=""
_HAS_TC=0
case "${TERM:-}:${COLORTERM:-}" in
  *truecolor*|*24bit*|*kitty*|*ghostty*|*wezterm*|*alacritty*|*foot*)
    _HAS_TC=1
    C_SEL_BG='\033[48;2;36;43;58m' ;;
  *256color*|*tmux*)
    C_SEL_BG='\033[48;5;236m' ;;
esac

TUI_ACCENT_FILE="$CONFIG_DIR/.tui_accent"
TUI_ACCENT_NAME="cyan"
C_BORDER="$C_CYAN"
C_ACC="$C_CYAN"
C_ACC_B="$C_CYAN_B"

_tui_apply_accent_vars() {
  local name="${1:-cyan}"
  name="${name,,}"
  case "$name" in
    lavender|purple|violet)
      TUI_ACCENT_NAME="lavender"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;140;132;224m'
        C_ACC='\033[38;2;180;190;254m'
        C_ACC_B='\033[1;38;2;196;167;255m'
        C_SEL_BG='\033[48;2;44;41;68m'
      else
        C_BORDER="$C_MAGENTA"; C_ACC="$C_MAGENTA"; C_ACC_B="$C_MAGENTA_B"
      fi ;;
    emerald|green|mint)
      TUI_ACCENT_NAME="emerald"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;52;184;138m'
        C_ACC='\033[38;2;110;231;183m'
        C_ACC_B='\033[1;38;2;80;250;165m'
        C_SEL_BG='\033[48;2;28;52;46m'
      else
        C_BORDER="$C_GREEN"; C_ACC="$C_GREEN"; C_ACC_B="$C_GREEN_B"
      fi ;;
    amber|gold|orange)
      TUI_ACCENT_NAME="amber"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;226;158;64m'
        C_ACC='\033[38;2;251;191;96m'
        C_ACC_B='\033[1;38;2;255;208;112m'
        C_SEL_BG='\033[48;2;56;45;30m'
      else
        C_BORDER="$C_YELLOW"; C_ACC="$C_YELLOW"; C_ACC_B="$C_YELLOW_B"
      fi ;;
    rose|pink|crimson)
      TUI_ACCENT_NAME="rose"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;226;104;136m'
        C_ACC='\033[38;2;251;138;168m'
        C_ACC_B='\033[1;38;2;255;122;162m'
        C_SEL_BG='\033[48;2;58;34;46m'
      else
        C_BORDER="$C_RED"; C_ACC="$C_RED"; C_ACC_B="$C_RED_B"
      fi ;;
    mono|slate|minimal)
      TUI_ACCENT_NAME="mono"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;126;134;148m'
        C_ACC='\033[38;2;203;213;225m'
        C_ACC_B='\033[1;38;2;241;245;249m'
        C_SEL_BG='\033[48;2;45;49;58m'
      else
        C_BORDER="$C_DIM"; C_ACC="$C_WHITE"; C_ACC_B="$C_WHITE"
      fi ;;
    *)
      TUI_ACCENT_NAME="cyan"
      if [ "$_HAS_TC" -eq 1 ]; then
        C_BORDER='\033[38;2;56;189;248m'
        C_ACC='\033[38;2;103;232;249m'
        C_ACC_B='\033[1;38;2;125;242;255m'
        C_SEL_BG='\033[48;2;32;44;62m'
      else
        C_BORDER="$C_CYAN"; C_ACC="$C_CYAN"; C_ACC_B="$C_CYAN_B"
      fi ;;
  esac
}

_tui_load_accent() {
  local saved="cyan"
  [ -s "$TUI_ACCENT_FILE" ] && IFS= read -r saved < "$TUI_ACCENT_FILE" 2>/dev/null || saved="cyan"
  _tui_apply_accent_vars "$saved"
}

set_tui_accent() {
  local req="${1:-status}"
  local -a pool=(cyan lavender emerald amber rose mono)
  case "${req,,}" in
    ""|status|list)
      _tui_load_accent
      echo "Active TUI accent: $TUI_ACCENT_NAME"
      echo "Available accents: ${pool[*]}"
      return 0 ;;
    cycle|next)
      _tui_load_accent
      local i=0 next="cyan"
      for ((i=0; i<${#pool[@]}; i++)); do
        if [ "${pool[$i]}" = "$TUI_ACCENT_NAME" ]; then
          next="${pool[$(( (i + 1) % ${#pool[@]} ))]}"
          break
        fi
      done
      req="$next" ;;
  esac
  case "${req,,}" in
    cyan|lavender|purple|violet|emerald|green|mint|amber|gold|orange|rose|pink|crimson|mono|slate|minimal)
      _tui_apply_accent_vars "$req"
      mkdir -p "$CONFIG_DIR"
      printf '%s\n' "$TUI_ACCENT_NAME" > "$TUI_ACCENT_FILE"
      ok "TUI accent theme set to: $TUI_ACCENT_NAME" ;;
    *)
      warn "Unknown TUI accent '$req' (use: ${pool[*]})"
      return 1 ;;
  esac
}
_tui_load_accent

info()  { echo -e "${C_ACC}::${C_RST} $1"; }
warn()  { echo -e "${C_YELLOW}::${C_RST} $1"; }
err()   { echo -e "${C_RED}::${C_RST} $1" >&2; }
ok()    { echo -e "${C_GREEN}::${C_RST} $1"; }

# ── Fast Pure-Bash Zero-Fork TUI Helpers (Centered + Breathable + Mouse) ─
TUI_W=68
_TUI_LM="  "
_TUI_LM_W=2
_TUI_LM_READY=0
_TUI_BAR_D="══════════════════════════════════════════════════════════════════"
_TUI_BAR_S="──────────────────────────────────────────────────────────────────"
_VLEN=0
_FRAME=""
_FRAME_ROW=1
_HIT_R=()
_HIT_X1=()
_HIT_X2=()
_HIT_VAL=()
_HIT_MATCH=""

_tui_update_margin() {
  local cols="${TERM_COLS:-100}"
  is_numeric "$cols" || cols=100
  local lm=$(( (cols - TUI_W) / 2 ))
  [ "$lm" -lt 2 ] && lm=2
  [ "$lm" -gt 36 ] && lm=36
  _TUI_LM_W="$lm"
  printf -v _TUI_LM '%*s' "$lm" ""
  _TUI_LM_READY=1
}

_tui_palette_swatches() {
  # Render compact colored dots reflecting active logo.color slots 1..5
  local out="" c="" slot=0
  while IFS= read -r c; do
    [ -z "$c" ] && continue
    slot=$((slot + 1))
    [ "$slot" -gt 5 ] && break
    if [[ "$c" =~ ^#?[0-9A-Fa-f]{6}$ ]]; then
      local h="${c#\#}"
      local r=$((16#${h:0:2})) g=$((16#${h:2:2})) b=$((16#${h:4:2}))
      out+="\033[38;2;${r};${g};${b}m●\033[0m "
    else
      case "${c,,}" in
        *red*)     out+="\033[1;31m●\033[0m " ;;
        *green*)   out+="\033[1;32m●\033[0m " ;;
        *yellow*)  out+="\033[1;33m●\033[0m " ;;
        *blue*)    out+="\033[1;34m●\033[0m " ;;
        *magenta*|*purple*) out+="\033[1;35m●\033[0m " ;;
        *cyan*)    out+="\033[1;36m●\033[0m " ;;
        *white*)   out+="\033[1;37m●\033[0m " ;;
      esac
    fi
  done < <(jq_read -r '.logo.color // {} | to_entries | sort_by(.key) | .[].value' "$CONFIG_FILE" 2>/dev/null || true)
  printf '%s' "${out% }"
}

_vis_len() {
  local str=""
  printf -v str '%b' "$1"
  local esc=$'\033'
  while [[ "$str" =~ ${esc}\[[0-9\;\?]*[a-zA-Z] ]]; do
    str="${str//${BASH_REMATCH[0]}/}"
  done
  _VLEN=${#str}
}

_hit_add() {
  _HIT_R+=("$1")
  _HIT_X1+=("$2")
  _HIT_X2+=("$3")
  _HIT_VAL+=("$4")
}

_hit_test() {
  local col="${1:-0}" row="${2:-0}" i=0 n=${#_HIT_R[@]}
  _HIT_MATCH=""
  for ((i=0; i<n; i++)); do
    if [ "${_HIT_R[$i]}" -eq "$row" ] && [ "$col" -ge "${_HIT_X1[$i]}" ] && [ "$col" -le "${_HIT_X2[$i]}" ]; then
      _HIT_MATCH="${_HIT_VAL[$i]}"
      return 0
    fi
  done
  return 1
}

_frame_begin() {
  if [ "$_TUI_LM_READY" -eq 0 ]; then
    _term_dims
    _tui_update_margin
  fi
  _FRAME=$'\033[H\033[K\n'
  _FRAME_ROW=2
  _HIT_R=()
  _HIT_X1=()
  _HIT_X2=()
  _HIT_VAL=()
}
_frame_add()   { _FRAME+="${_TUI_LM}$1"$'\033[K\n'; _FRAME_ROW=$((_FRAME_ROW + 1)); }
_frame_flush() { printf '\033[?2026h%b\033[J\033[?2026l' "$_FRAME"; _FRAME=""; }

# Breathable rounded frame borders & section dividers
_f_top()     { _frame_add "${C_BORDER}╭${_TUI_BAR_S}╮${C_RST}"; }
_f_bot()     { _frame_add "${C_BORDER}╰${_TUI_BAR_S}╯${C_RST}"; }
_f_sep()     { _frame_add "${C_DIM}├${_TUI_BAR_S}┤${C_RST}"; }
_f_blank()   { _f_gpad ""; }
_f_section() {
  local title="$1"
  _f_gpad ""
  _f_gpad " ${C_ACC_B}${C_BOLD}${title}${C_RST}"
}

# Dynamic-width box helpers (used by YouTube Search & wide TUI views)
_dyn_bar() {
  local ch="$1" n="$2" out=""
  [ "$n" -lt 1 ] && n=1
  printf -v out '%*s' "$n" ""
  printf '%s' "${out// /$ch}"
}
_f_dyn_row() {
  local w="$1" text="$2" line=""
  _vis_len "$text"
  local pad=$(( w - 2 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST}%b%*s${C_BORDER}│${C_RST}" "$text" "$pad" ""
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_dyn_center() {
  local w="$1" text="$2" line=""
  _vis_len "$text"
  local inner=$(( w - 2 ))
  local lp=$(( (inner - _VLEN) / 2 ))
  [ "$lp" -lt 0 ] && lp=0
  local rp=$(( inner - _VLEN - lp ))
  [ "$rp" -lt 0 ] && rp=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST}%*s%b%*s${C_BORDER}│${C_RST}" "$lp" "" "$text" "$rp" ""
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}

# True zero-fork direct-append helpers (auto-track _FRAME_ROW & dynamic hitboxes)
_f_row() {
  local text="$1" line=""
  local rcol=$(( TUI_W + _TUI_LM_W ))
  _vis_len "$text"
  local pad=$(( TUI_W - 2 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST}%b%*s\033[%dG${C_BORDER}│${C_RST}" "$text" "$pad" "" "$rcol"
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_center() {
  local text="$1" line=""
  local rcol=$(( TUI_W + _TUI_LM_W ))
  _vis_len "$text"
  local inner=$(( TUI_W - 2 ))
  local lp=$(( (inner - _VLEN) / 2 ))
  [ "$lp" -lt 0 ] && lp=0
  local rp=$(( inner - _VLEN - lp ))
  [ "$rp" -lt 0 ] && rp=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST}%*s%b%*s\033[%dG${C_BORDER}│${C_RST}" "$lp" "" "$text" "$rp" "" "$rcol"
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_gpad() {
  local vis="$1" line=""
  local rcol=$(( TUI_W + _TUI_LM_W ))
  _vis_len "$vis"
  local pad=$(( TUI_W - 4 - _VLEN ))
  [ "$pad" -lt 0 ] && pad=0
  printf -v line "${_TUI_LM}${C_BORDER}│${C_RST} %b%*s\033[%dG${C_BORDER}│${C_RST}" "$vis" "$pad" "" "$rcol"
  _FRAME+="${line}"$'\033[K\n'
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_item() {
  local idx="$1" sel="$2" key_lbl="$3" text="$4" is_danger="${5:-0}"
  local kcol="$C_GREEN_B"
  [ "$is_danger" -eq 1 ] && kcol="$C_RED_B"
  [ "$is_danger" -eq 2 ] && kcol="$C_YELLOW_B"
  [ "$is_danger" -eq 3 ] && kcol="$C_ACC_B"
  local rcol=$(( TUI_W + _TUI_LM_W ))
  local max_t=$(( TUI_W - 10 - ${#key_lbl} ))
  [ "${#text}" -gt "$max_t" ] && text="${text:0:$((max_t - 3))}..."
  local pad=$(( TUI_W - 8 - ${#key_lbl} - ${#text} ))
  [ "$pad" -lt 0 ] && pad=0
  local sp=""
  printf -v sp '%*s' "$pad" ""
  _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) "$rcol" "item:${idx}"
  if [ "$idx" -eq "$sel" ]; then
    _FRAME+="${_TUI_LM}${C_BORDER}│${C_RST}${C_SEL_BG} ${C_ACC_B}▸${C_RST}${C_SEL_BG} ${kcol}${key_lbl})${C_RST}${C_SEL_BG}  ${C_WHITE}${C_BOLD}${text}${sp}${C_RST}\033[${rcol}G${C_BORDER}│${C_RST}"$'\033[K\n'
  else
    _FRAME+="${_TUI_LM}${C_BORDER}│${C_RST}   ${kcol}${key_lbl})${C_RST}  ${text}${sp}\033[${rcol}G${C_BORDER}│${C_RST}"$'\033[K\n'
  fi
  _FRAME_ROW=$((_FRAME_ROW + 1))
}
_f_menu_item() {
  local idx="$1" sel="$2" key_lbl="$3" title="$4" desc="${5:-}" kcol="${6:-$C_GREEN_B}"
  local rcol=$(( TUI_W + _TUI_LM_W ))
  local title_w=24
  local tcut="$title"
  [ "${#tcut}" -gt "$title_w" ] && tcut="${tcut:0:$((title_w - 3))}..."
  local tpad=$(( title_w - ${#tcut} ))
  [ "$tpad" -lt 1 ] && tpad=1
  local tsp=""
  printf -v tsp '%*s' "$tpad" ""
  local max_d=$(( TUI_W - 12 - ${#key_lbl} - title_w ))
  local dcut="$desc"
  [ "${#dcut}" -gt "$max_d" ] && dcut="${dcut:0:$((max_d - 3))}..."
  _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) "$rcol" "item:${idx}"
  if [ "$idx" -eq "$sel" ]; then
    _f_gpad "${C_SEL_BG}${C_ACC_B}▸${C_RST}${C_SEL_BG} ${kcol}${key_lbl})${C_RST}${C_SEL_BG}  ${C_WHITE}${C_BOLD}${tcut}${C_RST}${C_SEL_BG}${tsp}${C_ACC}${dcut}${C_RST}"
  else
    _f_gpad "  ${kcol}${key_lbl})${C_RST}  ${C_WHITE}${tcut}${C_RST}${tsp}${C_DIM}${dcut}${C_RST}"
  fi
}
_f_2col_box() {
  local sel="$1" l_idx="$2" l_key="$3" l_txt="$4" r_idx="$5" r_key="$6" r_txt="$7" r_color="${8:-$C_GREEN_B}" l_color="${9:-$C_GREEN_B}"
  local l_ptr=" " r_ptr=" " l_fmt="$l_txt" r_fmt="$r_txt"
  local half=$(( TUI_W / 2 ))
  _hit_add "$_FRAME_ROW" $((1 + _TUI_LM_W)) $((half + _TUI_LM_W)) "item:${l_idx}"
  _hit_add "$_FRAME_ROW" $((half + 1 + _TUI_LM_W)) $((TUI_W + _TUI_LM_W)) "item:${r_idx}"
  if [ "$sel" -eq "$l_idx" ]; then
    l_ptr="${C_ACC_B}▸${C_RST}"
    l_fmt="${C_SEL_BG}${C_WHITE}${C_BOLD} ${l_txt} ${C_RST}"
  fi
  if [ "$sel" -eq "$r_idx" ]; then
    r_ptr="${C_ACC_B}▸${C_RST}"
    r_fmt="${C_SEL_BG}${C_WHITE}${C_BOLD} ${r_txt} ${C_RST}"
  fi
  local pad_len=$(( half - 9 - ${#l_txt} ))
  [ "$sel" -eq "$l_idx" ] && pad_len=$(( pad_len - 2 ))
  [ "$pad_len" -lt 1 ] && pad_len=1
  local spaces=""
  printf -v spaces '%*s' "$pad_len" ""
  _f_row "  ${l_ptr}${l_color}${l_key})${C_RST}  ${l_fmt}${spaces}${r_ptr}${r_color}${r_key})${C_RST}  ${r_fmt}"
}

# ── Keyboard + SGR Mouse Input Helper ────────────────────────
_KEY=""
_MOUSE_COL=0
_MOUSE_ROW=0
if [ "${BASH_VERSINFO[0]:-3}" -ge 4 ]; then
  _ESC_TIMEOUT="0.015"
else
  _ESC_TIMEOUT="1"
fi

_read_key() {
  local k1="" k2="" k3="" k4=""
  while true; do
    k1="" k2="" k3="" k4=""
    if [ "$_WINCH" -eq 1 ]; then
      _WINCH=0
      _term_dims
      _tui_update_margin
      printf '\033[2J\033[H'
      _KEY="RESIZE"
      return 0
    fi
    if ! IFS= read -rsn1 k1 </dev/tty 2>/dev/null; then
      if [ "$_WINCH" -eq 1 ]; then
        _WINCH=0
        _term_dims
        _tui_update_margin
        printf '\033[2J\033[H'
        _KEY="RESIZE"
        return 0
      fi
      _KEY="q"
      return 0
    fi
    if [ "$k1" = $'\x1b' ]; then
      IFS= read -rsn1 -t "$_ESC_TIMEOUT" k2 </dev/tty 2>/dev/null || { _KEY="ESC"; return 0; }
      if [ "$k2" = "[" ] || [ "$k2" = "O" ]; then
        IFS= read -rsn1 -t "$_ESC_TIMEOUT" k3 </dev/tty 2>/dev/null || true
        case "$k3" in
          "<")
            # SGR 1006 mouse sequence: \033[<Pb;Px;PyM (press) or ...m (release)
            local mseq="" mc="" mterm="" mcnt=0
            while [ "$mcnt" -lt 24 ]; do
              IFS= read -rsn1 -t "$_ESC_TIMEOUT" mc </dev/tty 2>/dev/null || break
              mcnt=$((mcnt + 1))
              if [ "$mc" = "M" ] || [ "$mc" = "m" ]; then
                mterm="$mc"
                break
              fi
              mseq+="$mc"
            done
            # Ignore mouse releases cleanly (loop to wait for real input)
            [ "$mterm" != "M" ] && continue
            local mb="" mx="" my=""
            IFS=';' read -r mb mx my <<< "$mseq"
            is_numeric "${mb:-}" && is_numeric "${mx:-}" && is_numeric "${my:-}" || continue
            _MOUSE_COL="$mx"
            _MOUSE_ROW="$my"
            if [ "$mb" -eq 64 ] || [ "$mb" -eq 68 ] || [ "$mb" -eq 72 ] || [ "$mb" -eq 80 ]; then
              _KEY="WHEEL_UP"; return 0
            elif [ "$mb" -eq 65 ] || [ "$mb" -eq 69 ] || [ "$mb" -eq 73 ] || [ "$mb" -eq 81 ]; then
              _KEY="WHEEL_DOWN"; return 0
            elif [ "$mb" -lt 64 ] && [ $((mb & 3)) -eq 0 ]; then
              _KEY="MOUSE_CLICK"; return 0
            elif [ "$mb" -lt 64 ] && [ $((mb & 3)) -eq 2 ]; then
              _KEY="MOUSE_RIGHT"; return 0
            fi
            continue ;;
          A) _KEY="UP"; return 0 ;;
          B) _KEY="DOWN"; return 0 ;;
          C) _KEY="RIGHT"; return 0 ;;
          D) _KEY="LEFT"; return 0 ;;
          H) _KEY="HOME"; return 0 ;;
          F) _KEY="END"; return 0 ;;
          Z) _KEY="SHIFT_TAB"; return 0 ;;
          3)
            IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
            _KEY="DELETE"; return 0 ;;
          5|6)
            IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
            [ "$k3" = "5" ] && _KEY="PGUP" || _KEY="PGDN"
            return 0 ;;
          1)
            # Handle Shift+Arrow (\033[1;2A / \033[1;2B)
            IFS= read -rsn3 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
            case "$k4" in
              ";2A") _KEY="SHIFT_UP"; return 0 ;;
              ";2B") _KEY="SHIFT_DOWN"; return 0 ;;
              "~")   _KEY="HOME"; return 0 ;;
            esac ;;
          4|8)
            IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
            _KEY="END"; return 0 ;;
          7)
            IFS= read -rsn1 -t "$_ESC_TIMEOUT" k4 </dev/tty 2>/dev/null || true
            _KEY="HOME"; return 0 ;;
        esac
      fi
      _KEY="ESC"
      return 0
    fi
    case "$k1" in
      ""|$'\n'|$'\r') _KEY="ENTER" ;;
      $'\t')          _KEY="TAB" ;;
      " ")            _KEY="SPACE" ;;
      $'\x7f'|$'\x08') _KEY="BACKSPACE" ;;
      *) _KEY="$k1" ;;
    esac
    return 0
  done
}

is_numeric() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

TERM_COLS=100
TERM_LINES=30
_term_dims() {
  local r="" c="" st=""
  if [ -r /dev/tty ] && st=$({ stty size </dev/tty; } 2>/dev/null) && [ -n "$st" ]; then
    read -r r c <<< "$st"
  fi
  if ! is_numeric "${c:-}" || ! is_numeric "${r:-}"; then
    c="${COLUMNS:-}"
    r="${LINES:-}"
  fi
  if ! is_numeric "${c:-}" || ! is_numeric "${r:-}"; then
    c=$(tput cols 2>/dev/null || echo 100)
    r=$(tput lines 2>/dev/null || echo 30)
  fi
  is_numeric "$c" && [ "$c" -gt 0 ] || c=100
  is_numeric "$r" && [ "$r" -gt 0 ] || r=30
  TERM_COLS="$c"
  TERM_LINES="$r"
}

_url_encode() {
  local s="${1:-}"
  if command -v python3 &>/dev/null; then
    python3 -c 'import urllib.parse, sys; sys.stdout.write(urllib.parse.quote_plus(sys.argv[1]))' "$s" 2>/dev/null && return 0
  fi
  printf '%s' "$s" | sed -e 's/%/%25/g' -e 's/ /+/g' -e 's/&/%26/g' -e 's/?/%3F/g' -e 's/=/%3D/g' -e 's/#/%23/g' -e 's/+/%2B/g'
}

# Fast ranked fuzzy filter reading lines (or TSV lines where keycol is matched) on stdin
_fuzzy_rank() {
  local query="${1:-}" limit="${2:-0}" keycol="${3:-1}"
  if [ -z "$query" ]; then
    if [ "$limit" -gt 0 ] 2>/dev/null; then
      head -n "$limit"
    else
      cat
    fi
    return 0
  fi
  if command -v python3 &>/dev/null; then
    python3 -c '
import sys
q = sys.argv[1].strip().lower()
lim = int(sys.argv[2]) if len(sys.argv) > 2 and sys.argv[2].isdigit() else 0
kcol = max(1, int(sys.argv[3]) if len(sys.argv) > 3 and sys.argv[3].isdigit() else 1) - 1
q_terms = [t for t in q.split() if t]
scored = []
for idx, raw in enumerate(sys.stdin):
    line = raw.rstrip("\r\n")
    if not line:
        continue
    parts = line.split("\t")
    cand = (parts[kcol] if kcol < len(parts) else line).lower()
    if q in cand:
        pos = cand.find(q)
        score = 1000 - pos * 2 - abs(len(cand) - len(q))
        if pos == 0:
            score += 300
    elif len(q_terms) > 1 and all(t in cand for t in q_terms):
        score = 700 - sum(cand.find(t) for t in q_terms) - len(cand)
    else:
        qi = 0
        streak = 0
        score = 0
        prev_m = -2
        for ci, ch in enumerate(cand):
            if qi < len(q) and ch == q[qi]:
                score += 12
                if ci == prev_m + 1:
                    streak += 1
                    score += streak * 10
                else:
                    streak = 0
                if ci == 0 or cand[ci - 1] in " _-/:.":
                    score += 18
                prev_m = ci
                qi += 1
        if qi < len(q):
            continue
        score -= len(cand)
    scored.append((score, -idx, line))
scored.sort(reverse=True)
if lim > 0:
    scored = scored[:lim]
for _, _, line in scored:
    sys.stdout.write(line + "\n")
' "$query" "$limit" "$keycol"
    return 0
  fi
  awk -v q="$(printf '%s' "$query" | tr '[:upper:]' '[:lower:]')" -v lim="$limit" '
    BEGIN { nq = length(q) }
    {
      lc = tolower($0)
      if (index(lc, q) > 0) {
        out[++cnt] = $0
      } else {
        qi = 1
        for (i = 1; i <= length(lc) && qi <= nq; i++) {
          if (substr(lc, i, 1) == substr(q, qi, 1)) qi++
        }
        if (qi > nq) out[++cnt] = $0
      }
    }
    END {
      m = (lim > 0 && cnt > lim) ? lim : cnt
      for (i = 1; i <= m; i++) print out[i]
    }'
}

IMAGE_TYPES=(chafa chafaRaw kitty kitty-direct kitty-icat iterm sixel)
is_image_type() {
  local t="$1" i=""
  for i in "${IMAGE_TYPES[@]}"; do
    [ "$i" = "$t" ] && return 0
  done
  return 1
}

# Zero-fork case-insensitive extension checks (bash 3.2+ safe)
is_image_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" =~ ^(png|jpg|jpeg|jpe|jfif|gif|apng|webp|bmp|dib|tiff|tif|svg|svgz|ico|avif|heic|heif|jxl|tga|ppm|pgm|pbm|pam|qoi|psd|dds|pcx|xbm|xpm)$ ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_video_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" =~ ^(mp4|webm|mkv|mov|avi|m4v|flv|wmv|ogv|ogg|ts|mts|m2ts|3gp|mpg|mpeg|vob|gifv)$ ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_media_ext() {
  is_image_ext "$1" || is_video_ext "$1"
}

is_gif_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" =~ ^(gif|apng)$ ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_webp_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" == "webp" ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_png_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" == "png" ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

is_exotic_image_ext() {
  case "${1:-}" in *.*) ;; *) return 1 ;; esac
  local ext="${1##*.}" rc=1
  shopt -s nocasematch
  [[ "$ext" =~ ^(avif|heic|heif|jxl|tga|ppm|pgm|pbm|pam|qoi|psd|dds|pcx|xbm|xpm|ico|svg|svgz)$ ]] && rc=0
  shopt -u nocasematch
  return "$rc"
}

# True if file is a video, GIF, APNG, or multi-frame animated WebP
_is_animated_media() {
  local f="$1"
  [ -f "$f" ] || return 1
  is_video_ext "$f" && return 0
  is_gif_ext "$f" && return 0
  if is_webp_ext "$f"; then
    local frames=""
    if command -v webpinfo &>/dev/null; then
      webpinfo "$f" 2>/dev/null | grep -qi "Animation" && return 0
    elif command -v magick &>/dev/null; then
      frames=$(magick identify -format '%n\n' "$f" 2>/dev/null | head -n 1 || true)
      is_numeric "${frames:-}" && [ "$frames" -gt 1 ] && return 0
    elif command -v identify &>/dev/null; then
      frames=$(identify -format '%n\n' "$f" 2>/dev/null | head -n 1 || true)
      is_numeric "${frames:-}" && [ "$frames" -gt 1 ] && return 0
    elif command -v ffprobe &>/dev/null; then
      frames=$(ffprobe -v error -count_frames -select_streams v:0 -show_entries stream=nb_read_frames -of default=nw=1:nk=1 "$f" 2>/dev/null | head -n 1 || true)
      is_numeric "${frames:-}" && [ "$frames" -gt 1 ] && return 0
    fi
  fi
  return 1
}

# Return integer duration in seconds for a video file (999 if unknown, so long streaming is used safely)
_video_duration_sec() {
  local f="$1" dur=""
  [ -f "$f" ] || { echo 0; return 1; }
  if command -v ffprobe &>/dev/null; then
    dur=$(ffprobe -v error -show_entries format=duration -of default=nw=1:nk=1 "$f" 2>/dev/null \
      | awk '{ if ($1 + 0 > 0) printf "%d", int($1 + 0.5) }' || true)
  fi
  if is_numeric "${dur:-}" && [ "$dur" -gt 0 ]; then
    echo "$dur"
  else
    echo 999
  fi
}

# Convert short videos (<=25s -> full cached palette-optimized GIF) or exotic images/WebP (-> cached PNG)
# so every format works cleanly with Fastfetch & Kitty icat / chafa.
_prepare_media_for_fastfetch() {
  local src="$1" target="${2:-chafa}" mode="${3:-auto}"
  [ -f "$src" ] || { echo "$src"; return 0; }

  local cache_root="$CONFIG_DIR/.media_cache"
  local mtime="" fsize="" safe_base="" out=""
  mtime=$(stat_mtime "$src")
  fsize=$(wc -c < "$src" 2>/dev/null | tr -d '[:space:]' || echo 0)
  safe_base=$(basename "$src" | tr -cd 'a-zA-Z0-9._-')

  # Prune oldest cached media if > 12 files
  _prune_media_cache() {
    local old_f=""
    old_f=$(ls -1t "$cache_root"/* 2>/dev/null | tail -n +13 || true)
    if [ -n "$old_f" ]; then
      while IFS= read -r of; do [ -n "$of" ] && rm -f "$of" 2>/dev/null || true; done <<< "$old_f"
    fi
  }

  # 1. Video files -> full animated GIF (for short <=8s Kitty icat clips) or static PNG poster
  if is_video_ext "$src"; then
    command -v ffmpeg &>/dev/null || { echo "$src"; return 1; }
    mkdir -p "$cache_root"
    if [ "$mode" = "static" ] || [ "$target" != "kitty-icat" ]; then
      out="$cache_root/${safe_base}_${mtime}_${fsize}_poster.png"
      if [ ! -s "$out" ]; then
        _prune_media_cache
        ffmpeg -v error -y -i "$src" -vframes 1 -vf "scale='min(640,iw)':-1:flags=lanczos" "$out" 2>/dev/null || { rm -f "$out"; echo "$src"; return 1; }
      fi
      echo "$out"
      return 0
    else
      out="$cache_root/${safe_base}_${mtime}_${fsize}_full.gif"
      if [ ! -s "$out" ]; then
        _prune_media_cache
        echo -e "${C_DIM}Preparing video logo for Kitty (cached after first run)...${C_RST}" >&2
        ffmpeg -v error -y -i "$src" \
          -vf "fps=15,scale='min(420,iw)':-1:flags=lanczos,split[s0][s1];[s0]palettegen=max_colors=256:stats_mode=diff[p];[s1][p]paletteuse=dither=bayer:bayer_scale=3" \
          -loop 0 "$out" 2>/dev/null || { rm -f "$out"; echo "$src"; return 1; }
      fi
      echo "$out"
      return 0
    fi
  fi

  # 2. Exotic image formats (AVIF, HEIC, JXL, SVG, ICO, TGA, PSD, QOI, etc.) or WebP when not using kitty-icat
  local need_convert=0
  if is_exotic_image_ext "$src"; then
    need_convert=1
  elif is_webp_ext "$src" && [ "$target" != "kitty-icat" ]; then
    need_convert=1
  fi

  if [ "$need_convert" -eq 1 ]; then
    mkdir -p "$cache_root"
    out="$cache_root/${safe_base}_${mtime}_${fsize}.png"
    if [ ! -s "$out" ]; then
      _prune_media_cache
      if command -v magick &>/dev/null; then
        magick "${src}[0]" "$out" 2>/dev/null || rm -f "$out"
      elif command -v convert &>/dev/null; then
        convert "${src}[0]" "$out" 2>/dev/null || rm -f "$out"
      fi
      if [ ! -s "$out" ] && command -v ffmpeg &>/dev/null; then
        ffmpeg -v error -y -i "$src" -vframes 1 "$out" 2>/dev/null || rm -f "$out"
      fi
    fi
    if [ -s "$out" ]; then
      echo "$out"
      return 0
    fi
  fi

  echo "$src"
}

in_kitty_native() {
  [ "${TERM_PROGRAM:-}" = "kitty" ] && return 0
  case "${TERM:-}" in *kitty*) return 0 ;; esac
  [ -n "${KITTY_WINDOW_ID:-${KITTY_PID:-}}" ] && return 0
  return 1
}

# True for any terminal implementing the Kitty graphics protocol (Kitty, Ghostty, WezTerm, Konsole, Warp)
in_kitty() {
  in_kitty_native && return 0
  case "${TERM_PROGRAM:-}" in
    ghostty|Ghostty|WezTerm|WarpTerminal) return 0 ;;
  esac
  case "${TERM:-}" in
    *ghostty*|*wezterm*) return 0 ;;
  esac
  [ -n "${GHOSTTY_RESOURCES_DIR:-${WEZTERM_EXECUTABLE:-${KONSOLE_VERSION:-}}}" ] && return 0
  return 1
}

has_kitten() {
  command -v kitten &>/dev/null || command -v kitty &>/dev/null
}

# Pick the most reliable Kitty protocol for this terminal & media file
_best_kitty_type() {
  local src="${1:-}"
  if in_kitty_native && has_kitten; then
    # kitty-icat delegates to kitten icat: handles PNG/JPG/WEBP/SVG + animated GIFs/WebPs/videos natively
    echo "kitty-icat"
  elif [ -n "$src" ] && { is_gif_ext "$src" || is_video_ext "$src" || is_webp_ext "$src"; } && has_kitten; then
    echo "kitty-icat"
  elif [ -n "$src" ] && is_png_ext "$src"; then
    # kitty-direct needs zero ImageMagick linking for PNGs (works in Ghostty/WezTerm/Konsole too)
    echo "kitty-direct"
  else
    echo "kitty"
  fi
}

