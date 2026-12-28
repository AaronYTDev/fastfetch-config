# ── OS Name ──────────────────────────────────────────────────
get_osname() {
  _heal_os_off
  if [ "$(module_exists os)" -eq 0 ]; then
    echo "hidden"
    return 0
  fi
  local val
  val=$(jq_read -r '.modules[] | select(type == "object") | select((.type == "custom" and .key == "OS") or .type == "os") | .format // ""' "$CONFIG_FILE" | head -n 1)
  [ -z "$val" ] && echo "auto" || echo "$val"
}

set_osname_random() {
  local distros=(
    "Arch Linux" "Debian" "Fedora" "Ubuntu" "Gentoo" "openSUSE"
    "Manjaro" "Pop!_OS" "NixOS" "Guix System" "Void Linux" "Slackware" "Alpine"
    "Artix" "Garuda" "EndeavourOS" "Solus" "Mint" "Zorin"
    "Kali Linux" "Parrot OS" "Deepin" "Elementary" "Red Hat"
    "CentOS" "Rocky Linux" "AlmaLinux" "Mageia" "Oracle Linux"
    "Amazon Linux" "Clear Linux" "openEuler" "Fedora Silverblue"
    "KDE neon" "Tails" "Qubes OS" "ArchBang" "LFS" "Linux From Scratch" "TempleOS"
    "Bedrock" "ChromeOS" "Android" "SteamOS" "Proxmox"
    "MX Linux" "antiX" "Puppy Linux" "Tiny Core" "Knoppix"
    "Nobara" "Bazzite" "ChimeraOS" "Vanilla OS" "Rhino Linux"
    "Ultramarine" "Crystal Linux" "PCLinuxOS" "Q4OS" "Bodhi Linux"
    "OpenMandriva" "ALT Linux" "ROSA" "Simply Linux" "Tuxedo OS"
    "LMDE" "Whonix" "Endless OS" "postmarketOS" "Mobian"
    "macOS" "macOS Sequoia" "macOS Sonoma" "macOS Ventura"
    "Windows 11" "Windows 10" "Windows 7" "Windows XP"
    "Windows 98" "Windows 95" "Windows 3.1"
    "FreeBSD" "OpenBSD" "NetBSD" "DragonFly BSD" "TrueNAS"
    "GhostBSD" "MidnightBSD" "NomadBSD"
    "HolyOS" "SerenityOS" "Haiku" "ReactOS" "SkyOS"
    "Solaris" "OpenIndiana" "illumos" "AIX" "HP-UX"
    "Plan 9" "9front" "Inferno" "Redox OS" "TOPS-20"
    "Red Star OS" "Collapse OS" "MenuetOS" "KolibriOS" "Visopsys"
    "RISC OS" "AmigaOS" "AROS" "MorphOS" "OS/2"
    "eComStation" "BeOS" "Zeta" "Palm OS" "Symbian"
    "Fuchsia" "PureOS" "Raspberry Pi OS" "DietPi" "Ubuntu Core"
    "OpenWrt" "DD-WRT" "pfSense" "OPNsense" "Smoothwall"
    "Devuan" "SparkyLinux" "Peppermint" "Lubuntu"
    "Xubuntu" "Kubuntu" "Ubuntu MATE" "Ubuntu Budgie" "Ubuntu Studio"
    "KaOS" "Feren OS" "Netrunner" "Nitrux" "Mabox"
    "ArcoLinux" "CachyOS" "RebornOS" "ArchLabs" "Antergos"
    "Funtoo" "Calculate" "Sabayon" "Pentoo" "Gentoox"
  )
  local count=${#distros[@]}
  local pick=$(( RANDOM % count ))
  local name="${distros[$pick]}"
  echo "Picked: $name"
  set_osname "$name"
}

set_osname() {
  local name="${1:-}"
  [ -z "$name" ] && { echo "Canceled (no OS name specified)"; return 0; }
  local nlow
  nlow=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
  case "$nlow" in
    off|hide|disable|remove|rm|none)
      remove_module os
      return 0 ;;
    on|show|enable|add)
      if [ "$(module_exists os)" -eq 0 ]; then
        add_module os
      else
        reset_module os
      fi
      return 0 ;;
    auto|reset|default)
      if [ "$(module_exists os)" -gt 0 ]; then
        jq_apply '
          ([.modules | to_entries[] | select(.value | if type == "string" then . == "os" elif (.type == "custom" and .key == "OS") then true else .type == "os" end) | .key] | first) as $idx |
          if $idx != null then .modules[$idx] = {type: "os", keyIcon: "\uf17c"} else . end
        '
      else
        add_module os >/dev/null 2>&1 || true
      fi
      echo "OS name set to auto-detection"
      return 0 ;;
    toggle)
      toggle_module os
      return 0 ;;
    random|rand)
      set_osname_random
      return 0 ;;
  esac
  local has_custom
  has_custom=$(jq_read '[.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS")] | length' "$CONFIG_FILE")
  if [ "$has_custom" -gt 0 ]; then
    jq_apply --arg n "$name" '(.modules[] | select(type == "object") | select(.type == "custom" and .key == "OS") | .format) = $n'
  else
    jq_apply --arg n "$name" '
      ([.modules | to_entries[] | select(.value | if type == "string" then . == "os" else .type == "os" end) | .key] | first) as $idx |
      if $idx != null then .modules[$idx] = {type: "custom", key: "OS", format: $n}
      else .modules += [{type: "custom", key: "OS", format: $n}] end
    '
  fi
  echo "OS name set to: $name"
}

