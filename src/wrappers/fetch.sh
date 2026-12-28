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
  tui|menu|interactive|gallery|browse|logo|logos|list-logos|speed|spin|size|depth|light|shading|shading-mode|solid-edges|box|title|color|colors|separator|sep|field|fields|module|modules|custom|status|edit|backup|undo|reset|style|\
  os|osname|host|kernel|uptime|packages|pkgs|shell|cpu|gpu|memory|ram|mem|disk|battery|bat|de|wm|terminal|term|localip|ip|publicip|display|res|resolution)
    exec "$_self_dir/fastfetch-config" fetch "$@" ;;
  *)
    if _real=$(_find_real fetch); then
      exec "$_real" "$@"
    fi
    case "${1:-}" in
      default|minimal|dev|laptop|compact-nerd|pfetch|neofetch|hardware|server|full)
        exec "$_self_dir/fastfetch-config" fetch style "$@" ;;
      *)
        exec "$_self_dir/fastfetch-config" "$@" ;;
    esac ;;
esac
