#!/usr/bin/env bash
set -euo pipefail

VERSION="@VERSION@"
# This whole script is held together by hopes, dreams, and chewed up string.
# Idiot tax: paid in full, non-refundable.
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch"
CONFIG_FILE="$CONFIG_DIR/config.jsonc"
LOGOS_DIR="$CONFIG_DIR/logos"
BACKUP_DIR="$CONFIG_DIR/backups"
PROFILES_DIR="$CONFIG_DIR/profiles"
LOGOS_CACHE="$CONFIG_DIR/.logos_cache"
FIT_CACHE="$CONFIG_DIR/.fit_cache"
SCALED_CACHE="$CONFIG_DIR/.scaled_logo_cache"
SCALED_META="$CONFIG_DIR/.scaled_logo_meta"
FAST_META="$CONFIG_DIR/.fast_meta"
UNDO_FILE="$CONFIG_DIR/.undo_snapshot.jsonc"
HISTORY_DIR="$CONFIG_DIR/.history"
REDO_DIR="$CONFIG_DIR/.redo"
ACTIVE_FX_FILE="$CONFIG_DIR/.active_effect"
LAST_FX_FILE="$CONFIG_DIR/.last_effect"
ANIMS_DIR="$CONFIG_DIR/anims"
ACTIVE_ANIM_FILE="$CONFIG_DIR/.active_anim"
OS_HEAL_SIG="$CONFIG_DIR/.os_heal_sig"
RULES_FILE="$CONFIG_DIR/rules.conf"
RULES_FLAG="$CONFIG_DIR/.rules_on"
RULES_STATE="$CONFIG_DIR/.rules_state"
ALIAS_FILE="$CONFIG_DIR/aliases.conf"
JOURNAL_FILE="$CONFIG_DIR/.journal"

#@include src/lib/colornames.sh
#@include src/lib/util.sh
#@include src/lib/tui-lib.sh
#@include src/lib/term.sh
#@include src/lib/logo.sh
#@include src/lib/display.sh
#@include src/lib/media.sh
#@include src/lib/osname.sh
#@include src/lib/color.sh
#@include src/lib/modules.sh
#@include src/lib/youtube.sh
#@include src/lib/presets.sh
#@include src/lib/logo-convert.sh
#@include src/lib/fetch-neofetch.sh
#@include src/lib/profiles.sh
#@include src/lib/backup.sh
#@include src/lib/config.sh
#@include src/lib/update.sh
#@include src/lib/export.sh
#@include src/lib/bench.sh
#@include src/lib/snapshot.sh
#@include src/lib/lint.sh
#@include src/lib/cache.sh
#@include src/lib/autostart.sh
#@include src/lib/watch.sh
#@include src/lib/card.sh
#@include src/lib/clock.sh
#@include src/lib/clipboard.sh
#@include src/lib/history.sh
#@include src/lib/dotfiles.sh
#@include src/lib/fx.sh
#@include src/lib/doctor.sh
#@include src/lib/bundled-logos.sh
#@include src/lib/completions.sh
#@include src/lib/help.sh
#@include src/lib/uninstall.sh
#@include src/lib/tui-modules.sh
#@include src/lib/tui-workspace.sh
#@include src/lib/tui-system.sh
#@include src/lib/tui-display.sh
#@include src/lib/tui-logo.sh
#@include src/lib/tui-color.sh
#@include src/lib/tui-preview.sh
#@include src/lib/tui-tools.sh
#@include src/lib/tui-fetch.sh
#@include src/lib/tui-fx.sh
#@include src/lib/tui-main.sh
#@include src/lib/gallery.sh
#@include src/lib/journal.sh
#@include src/lib/alias.sh
#@include src/lib/rules.sh
#@include src/lib/anim.sh
#@include src/lib/record.sh
#@include src/lib/selftest.sh
#@include src/lib/main.sh
