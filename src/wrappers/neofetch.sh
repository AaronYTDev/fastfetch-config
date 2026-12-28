#!/usr/bin/env bash
_self_dir=$(cd "$(dirname "$0")" && pwd)
_find_real() {
  local p=""
  IFS=: read -r -a _dirs <<< "$PATH"
  for p in "${_dirs[@]}"; do
    [ -z "$p" ] && continue
    [ "$p" = "$_self_dir" ] && continue
    [ -x "$p/$1" ] && { printf '%s' "$p/$1"; return 0; }
  done
  return 1
}
case "${1:-}" in
  tui|menu|interactive|gallery|browse|logo|logos|list-logos|color|colors|separator|sep|backend|image|module|modules|preset|apply|import|status|edit|backup|undo|reset|real|\
  os|osname|distro|host|model|kernel|uptime|packages|pkgs|pkg|shell|cpu|gpu|memory|ram|mem|disk|battery|bat|batt|de|wm|wmtheme|wm_theme|theme|icons|terminal|term|terminalfont|termfont|term_font|localip|ip|local_ip|publicip|pubip|public_ip|display|res|resolution|song|music|player|users|locale)
    exec "$_self_dir/fastfetch-config" neofetch "$@" ;;
  *)
    if _real=$(_find_real neofetch); then
      exec "$_real" "$@"
    fi
    exec "$_self_dir/fastfetch-config" neofetch --compat "$@" ;;
esac
