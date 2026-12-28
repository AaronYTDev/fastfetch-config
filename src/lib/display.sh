# ── Display settings ─────────────────────────────────────────
manage_display() {
  local sub="${1:-}" val="${2:-}" val2="${3:-}"
  case "$sub" in
    ""|show|status)
      local _resp="off"
      [ -f "$CONFIG_DIR/.responsive_mode" ] && _resp="on (<68 top, <46 hide logo)"
      echo "Display settings:"
      jq_read -r '.display // {} | "  separator: \(.separator // ": ")\n  key color: \(.color.keys // "default")\n  title color: \(.color.title // "default")\n  key width: \(.key.width // "auto")\n  key icons: \(.key.type // "string")\n  percent bars: \(if (.percent.type // 0) == 2 or (.percent.type // 0) == 3 then "on (width " + ((.bar.width // 10) | tostring) + ")" else "off" end)\n  compact: \(.disableLinewrap // false)"' "$CONFIG_FILE"
      echo "  responsive: $_resp" ;;
    responsive|auto-layout)
      case "${val,,}" in
        on|enable|true|1)
          mkdir -p "$CONFIG_DIR"
          printf '1\n' > "$CONFIG_DIR/.responsive_mode"
          ok "Responsive auto-layout ON (narrow panes <68 cols move logo to top, <46 hide logo)" ;;
        off|disable|false|0)
          rm -f "$CONFIG_DIR/.responsive_mode" 2>/dev/null || true
          ok "Responsive auto-layout OFF" ;;
        toggle)
          if [ -f "$CONFIG_DIR/.responsive_mode" ]; then
            rm -f "$CONFIG_DIR/.responsive_mode" 2>/dev/null || true
            ok "Responsive auto-layout OFF"
          else
            mkdir -p "$CONFIG_DIR"
            printf '1\n' > "$CONFIG_DIR/.responsive_mode"
            ok "Responsive auto-layout ON"
          fi ;;
        ""|status)
          if [ -f "$CONFIG_DIR/.responsive_mode" ]; then
            echo "Responsive auto-layout: ON (<68 cols -> top logo, <46 cols -> hide logo)"
          else
            echo "Responsive auto-layout: OFF"
          fi ;;
        *)
          echo "Usage: fastfetch-config display responsive <on|off|toggle|status>"
          return 1 ;;
      esac ;;
    separator|sep)
      [ -z "$val" ] && { echo "Usage: fastfetch-config display separator <str|reset>"; return 1; }
      if [ "$val" = "reset" ] || [ "$val" = "auto" ]; then
        jq_apply 'del(.display.separator)'
        echo "Display separator reset to default"
      else
        jq_apply --arg s "$val" '.display = ((.display // {}) + {separator: $s})'
        echo "Display separator set to: '$val'"
      fi ;;
    color|keycolor)
      [ -z "$val" ] && { echo "Usage: fastfetch-config display color <color|reset> [title-color]"; return 1; }
      if [ "$val" = "reset" ] || [ "$val" = "auto" ]; then
        jq_apply 'del(.display.color)'
        echo "Display colors reset to default"
      else
        local hex="" thex=""
        hex=$(resolve_color "$val")
        thex="$hex"
        [ -n "$val2" ] && thex=$(resolve_color "$val2")
        jq_apply --arg c "$hex" --arg t "$thex" '.display = ((.display // {}) + {color: ((.display.color // {}) + {keys: $c, title: $t})})'
        echo "Display colors set: keys=$hex title=$thex"
      fi ;;
    compact)
      case "$val" in
        on|true|1)
          jq_apply '.display = ((.display // {}) + {separator: " ", disableLinewrap: true}) | .logo.padding = {right: 2}'
          echo "Compact display mode enabled" ;;
        off|false|0)
          jq_apply 'del(.display.separator, .display.disableLinewrap) | .logo.padding = {right: 4}'
          echo "Compact display mode disabled" ;;
        *)
          echo "Usage: fastfetch-config display compact <on|off>" ;;
      esac ;;
    bars|bar)
      case "$val" in
        on|blocks|block)
          jq_apply '.display = ((.display // {}) + {percent: {type: 3}, bar: {char: {elapsed: "█", total: "░"}, width: 10}})'
          ok "Progress bars enabled (blocks: █░, width 10)" ;;
        line|slim)
          jq_apply '.display = ((.display // {}) + {percent: {type: 3}, bar: {char: {elapsed: "━", total: "─"}, width: 12}})'
          ok "Progress bars enabled (slim line: ━─, width 12)" ;;
        pill|segment)
          jq_apply '.display = ((.display // {}) + {percent: {type: 3}, bar: {char: {elapsed: "▰", total: "▱"}, width: 10}})'
          ok "Progress bars enabled (segments: ▰▱, width 10)" ;;
        dots|dot)
          jq_apply '.display = ((.display // {}) + {percent: {type: 3}, bar: {char: {elapsed: "●", total: "○"}, width: 10}})'
          ok "Progress bars enabled (dots: ●○, width 10)" ;;
        width)
          is_numeric "$val2" && [ "$val2" -ge 4 ] && [ "$val2" -le 30 ] || { echo "Usage: fastfetch-config display bars width <4-30>"; return 1; }
          jq_apply --argjson w "$val2" '.display = ((.display // {}) + {percent: {type: 3}, bar: ((.display.bar // {}) + {width: $w})})'
          ok "Progress bar width set to $val2" ;;
        off|none|reset)
          jq_apply 'del(.display.percent, .display.bar)'
          ok "Progress bars disabled" ;;
        *)
          echo "Usage: fastfetch-config display bars <on|blocks|line|pill|dots|width N|off>" ;;
      esac ;;
    keywidth|kw)
      if [ "$val" = "auto" ] || [ "$val" = "reset" ]; then
        jq_apply 'del(.display.key.width)'
        ok "Key column width reset to auto"
      elif is_numeric "$val" && [ "$val" -ge 4 ] && [ "$val" -le 40 ]; then
        jq_apply --argjson w "$val" '.display = ((.display // {}) + {key: ((.display.key // {}) + {width: $w})})'
        ok "Key column width aligned to $val cols"
      else
        echo "Usage: fastfetch-config display keywidth <4-40|auto>"
        return 1
      fi ;;
    icons|icon)
      case "$val" in
        nerd|both)
          jq_apply '.display = ((.display // {}) + {key: ((.display.key // {}) + {type: "both"})})'
          ok "Module key style: Nerd Font icon + label" ;;
        icon-only|only)
          jq_apply '.display = ((.display // {}) + {key: ((.display.key // {}) + {type: "icon"})})'
          ok "Module key style: icon only" ;;
        ascii|string|text)
          jq_apply '.display = ((.display // {}) + {key: ((.display.key // {}) + {type: "string"})})'
          ok "Module key style: clean text labels" ;;
        none|off)
          jq_apply '.display = ((.display // {}) + {key: ((.display.key // {}) + {type: "none"})})'
          ok "Module key labels hidden" ;;
        *)
          echo "Usage: fastfetch-config display icons <nerd|icon-only|ascii|none>"
          return 1 ;;
      esac ;;
    frame)
      case "$val" in
        rounded)
          jq_apply '.display = ((.display // {}) + {separator: " │ ", key: ((.display.key // {}) + {width: 14})})'
          set_module_text separator "─" >/dev/null 2>&1 || true
          ok "Applied display frame style: rounded" ;;
        sharp)
          jq_apply '.display = ((.display // {}) + {separator: " ┃ ", key: ((.display.key // {}) + {width: 14})})'
          set_module_text separator "━" >/dev/null 2>&1 || true
          ok "Applied display frame style: sharp" ;;
        double)
          jq_apply '.display = ((.display // {}) + {separator: " ║ ", key: ((.display.key // {}) + {width: 14})})'
          set_module_text separator "═" >/dev/null 2>&1 || true
          ok "Applied display frame style: double" ;;
        minimal)
          jq_apply '.display = ((.display // {}) + {separator: "  ", key: ((.display.key // {}) + {width: 12})})'
          set_module_text separator "·" >/dev/null 2>&1 || true
          ok "Applied display frame style: minimal" ;;
        none|reset)
          jq_apply 'del(.display.separator, .display.key.width)'
          set_module_text separator "auto" >/dev/null 2>&1 || true
          ok "Reset display frame style to default" ;;
        *)
          echo "Usage: fastfetch-config display frame <rounded|sharp|double|minimal|none>"
          return 1 ;;
      esac ;;
    reset)
      jq_apply 'del(.display)'
      rm -f "$CONFIG_DIR/.responsive_mode" 2>/dev/null || true
      echo "All display settings reset to default" ;;
    *)
      echo "Usage: fastfetch-config display <show|separator|color|compact|bars|keywidth|icons|frame|responsive|reset> [value]" ;;
  esac
}

