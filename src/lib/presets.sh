# ── Module presets ───────────────────────────────────────────
preset_modules() {
  case "$1" in
    default) gen_default_config | jq -c '.modules' ;;
    none|empty|logo|logo-only|logoonly|player|youtube|clean)
      printf '%s' '[]' ;;
    minimal)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","shell","cpu","memory","break","colors"]' ;;
    pfetch)
      printf '%s' '["title",{"type":"os","key":"os"},"host","kernel","uptime","packages","memory"]' ;;
    neofetch)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","packages","shell","display","de","wm","wmtheme","theme","icons","terminal","terminalfont","cpu","gpu","memory","break","colors"]' ;;
    dev|developer)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"kernel","uptime","packages","shell","editor","terminal","terminalfont","cpu","gpu","memory",{"type":"disk","folders":"/"},"localip","break","colors"]' ;;
    laptop|mobile)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","shell","display","cpu","gpu","memory","battery","poweradapter","brightness","wifi","bluetooth","break","colors"]' ;;
    compact-nerd|nerd)
      printf '%s' '["title","separator",{"type":"os","key":"󰣇 OS"},{"type":"kernel","key":" Ker"},{"type":"uptime","key":"󰅐 Up"},{"type":"packages","key":"󰏖 Pkg"},{"type":"shell","key":" Sh"},{"type":"cpu","key":" CPU"},{"type":"memory","key":"󰍛 RAM"},{"type":"disk","folders":"/","key":"󰋊 Dsk"},"break","colors"]' ;;
    hardware)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","board","bios","kernel","cpu","gpu","vulkan","memory","swap",{"type":"disk","folders":"/"},"battery","power","break","colors"]' ;;
    server)
      printf '%s' '["title","separator",{"type":"os","keyIcon":"\uf17c"},"host","kernel","uptime","packages","shell","cpu","memory","swap",{"type":"disk","folders":"/"},"localip","loadavg","processes","users","break","colors"]' ;;
    full)
      printf '%s' '[
        "title","separator",{"type":"os","keyIcon":"\uf17c"},
        "host","board","bios","chassis","kernel","bootmgr","version","uptime",
        "packages","shell","terminal","terminalfont","font","cursor",
        "de","wm","theme","icons",
        "cpu","gpu","vulkan","opengl","opencl","memory","swap",
        {"type":"disk","folders":"/"},"physicaldisk",
        "localip","wifi","bluetooth","battery","power","camera","sound","player",
        "loadavg","processes","users","datetime","locale","weather",
        "break","colors"
      ]' ;;
    *) return 1 ;;
  esac
}

apply_preset() {
  local name="${1:-}" mods count
  case "$name" in
    default|minimal|pfetch|neofetch|dev|developer|laptop|mobile|compact-nerd|nerd|hardware|server|full|none|empty|logo|logo-only|logoonly|player|youtube|clean) ;;
    "") echo "Usage: fastfetch-config preset <default|minimal|pfetch|neofetch|dev|laptop|compact-nerd|hardware|server|full|logo-only>"; return 1 ;;
    *) echo "Unknown preset: $name"; echo "Presets: default, minimal, pfetch, neofetch, dev, laptop, compact-nerd, hardware, server, full, logo-only"; return 1 ;;
  esac
  mods=$(preset_modules "$name")
  [ -n "$mods" ] || { echo "Couldn't build the '$name' preset"; return 1; }
  count=$(printf '%s' "$mods" | jq 'length')
  backup_config "pre-preset-$name-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  if [ "$count" -eq 0 ]; then
    jq_apply --argjson m "$mods" '.modules = $m | .logo.printRemaining = true'
    echo "Applied '$name' preset (0 modules - logo-only / YouTube player mode, backup saved)"
  else
    jq_apply --argjson m "$mods" '.modules = $m'
    echo "Applied '$name' preset ($count modules, backup saved)"
  fi
}

# ── Curated Cohesive Style Recipes (`ff style <name|list>`) ──
apply_style_recipe() {
  local name="${1:-list}"
  case "${name,,}" in
    ""|list|ls)
      echo -e "${C_ACC_B}${C_BOLD}Curated Style Recipes${C_RST} (one-command theme + layout + frame + bars):"
      echo "  minimal-mac    Sleek macOS minimal layout, soft slate palette, clean spacing"
      echo "  cyberpunk      Synthwave neon gradient, sharp frame, pill bars, dev modules"
      echo "  nordic         Nord ice palette, rounded frame, slim line bars, laptop modules"
      echo "  retro-crt      Phosphor Matrix green, double border, block bars, neofetch layout"
      echo "  clean-dev      Tokyo Night palette, aligned 12-col keys, slim bars, dev modules"
      echo "  ultra-minimal  Pfetch 6-line ultra-fast layout, Catppuccin palette, minimal frame"
      echo "  tokyo-glass    Rose-Pine pastel glass look, dots bars, icon-only keys, compact-nerd"
      return 0 ;;
    minimal-mac|cyberpunk|nordic|retro-crt|clean-dev|ultra-minimal|tokyo-glass) ;;
    *)
      warn "Unknown style recipe: '$name'"
      echo "Available: minimal-mac, cyberpunk, nordic, retro-crt, clean-dev, ultra-minimal, tokyo-glass"
      return 1 ;;
  esac

  _push_undo_snapshot
  _SKIP_UNDO=1
  case "${name,,}" in
    minimal-mac)
      apply_preset minimal >/dev/null 2>&1 || true
      apply_color_gradient "#94a3b8" "#e2e8f0" >/dev/null 2>&1 || true
      manage_display frame minimal >/dev/null 2>&1 || true
      manage_display bars off >/dev/null 2>&1 || true
      manage_display icons ascii >/dev/null 2>&1 || true
      manage_display separator " · " >/dev/null 2>&1 || true ;;
    cyberpunk)
      apply_preset dev >/dev/null 2>&1 || true
      apply_color_gradient cyber >/dev/null 2>&1 || true
      manage_display frame sharp >/dev/null 2>&1 || true
      manage_display bars pill >/dev/null 2>&1 || true
      manage_display icons nerd >/dev/null 2>&1 || true ;;
    nordic)
      apply_preset laptop >/dev/null 2>&1 || true
      apply_color_theme nord >/dev/null 2>&1 || true
      manage_display color "#88c0d0" "#81a1c1" >/dev/null 2>&1 || true
      manage_display frame rounded >/dev/null 2>&1 || true
      manage_display bars line >/dev/null 2>&1 || true
      manage_display icons nerd >/dev/null 2>&1 || true ;;
    retro-crt)
      apply_preset neofetch >/dev/null 2>&1 || true
      apply_color_theme matrix >/dev/null 2>&1 || true
      manage_display color "#00ff41" "#00ff9c" >/dev/null 2>&1 || true
      manage_display frame double >/dev/null 2>&1 || true
      manage_display bars blocks >/dev/null 2>&1 || true
      manage_display icons ascii >/dev/null 2>&1 || true ;;
    clean-dev)
      apply_preset dev >/dev/null 2>&1 || true
      apply_color_theme tokyonight >/dev/null 2>&1 || true
      manage_display color "#7aa2f7" "#bb9af7" >/dev/null 2>&1 || true
      manage_display frame rounded >/dev/null 2>&1 || true
      manage_display keywidth 12 >/dev/null 2>&1 || true
      manage_display bars line >/dev/null 2>&1 || true
      manage_display icons ascii >/dev/null 2>&1 || true ;;
    ultra-minimal)
      apply_preset pfetch >/dev/null 2>&1 || true
      apply_color_theme catppuccin >/dev/null 2>&1 || true
      manage_display color "#b4befe" "#cba6f7" >/dev/null 2>&1 || true
      manage_display frame minimal >/dev/null 2>&1 || true
      manage_display bars off >/dev/null 2>&1 || true
      manage_display icons ascii >/dev/null 2>&1 || true ;;
    tokyo-glass)
      apply_preset compact-nerd >/dev/null 2>&1 || true
      apply_color_theme rosepine >/dev/null 2>&1 || true
      manage_display color "#ebbcba" "#c4a7e7" >/dev/null 2>&1 || true
      manage_display frame rounded >/dev/null 2>&1 || true
      manage_display bars dots >/dev/null 2>&1 || true
      manage_display icons icon-only >/dev/null 2>&1 || true ;;
  esac
  _SKIP_UNDO=0
  ok "Applied curated style recipe: ${C_BOLD}${name,,}${C_RST} (single undo step saved - run 'ff' to see it)"
}

