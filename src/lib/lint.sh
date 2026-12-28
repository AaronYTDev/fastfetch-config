# ── Config Linter & 0-100 Health Score ─────────────────────────
lint_config() {
  local fix=0
  [ "${1:-}" = "--fix" ] || [ "${1:-}" = "-f" ] && fix=1
  local score=100 issues=0 fixed=0
  echo -e "${C_CYAN_B}${C_BOLD}Fastfetch Config Linter${C_RST}  ${C_DIM}(${CONFIG_FILE})${C_RST}"
  echo ""

  # 1. File existence & JSONC validity
  if [ ! -f "$CONFIG_FILE" ]; then
    err "Config file missing: $CONFIG_FILE"
    if [ "$fix" -eq 1 ]; then
      gen_default_config > "$CONFIG_FILE"
      ok "Created default config.jsonc"
      fixed=$((fixed + 1))
    else
      echo "Health Score: 0/100"
      return 1
    fi
  fi

  if jq empty "$CONFIG_FILE" 2>/dev/null; then
    ok "[PASS] Strict JSON syntax valid"
  elif strip_jsonc "$CONFIG_FILE" | jq empty 2>/dev/null; then
    warn "[INFO] JSONC comments/trailing commas present (valid via stripper)"
    if [ "$fix" -eq 1 ]; then
      _push_undo_snapshot
      local clean_tmp=""
      clean_tmp=$(mktemp "$CONFIG_DIR/.lint.XXXXXX")
      CLEANUP_FILES+=("$clean_tmp")
      strip_jsonc "$CONFIG_FILE" | jq '.' > "$clean_tmp" && mv -f "$clean_tmp" "$CONFIG_FILE"
      ok "  Normalized JSONC to strict JSON"
      fixed=$((fixed + 1))
    fi
  else
    err "[FAIL] Invalid JSON/JSONC syntax (-40 pts)"
    score=$((score - 40))
    issues=$((issues + 1))
    echo "Health Score: ${score}/100"
    return 1
  fi

  # 2. Custom logo file existence
  local ltype="" lsrc=""
  IFS=$'\t' read -r ltype lsrc < <(jq_read -r '[.logo.type // "auto", .logo.source // ""] | @tsv' "$CONFIG_FILE")
  if is_image_type "$ltype" || [ "$ltype" = "file" ]; then
    if [ -n "$lsrc" ] && [ ! -f "$lsrc" ] && [ ! -f "$LOGOS_DIR/$lsrc" ]; then
      warn "[WARN] Logo file not found: $lsrc (-20 pts)"
      score=$((score - 20))
      issues=$((issues + 1))
      if [ "$fix" -eq 1 ]; then
        jq_apply '.logo.type = "auto" | .logo.source = ""'
        ok "  Reset missing logo source back to auto"
        fixed=$((fixed + 1))
      fi
    else
      ok "[PASS] Logo source resolves cleanly (${lsrc:-auto})"
    fi
  else
    ok "[PASS] Logo mode: ${ltype} (${lsrc:-auto})"
  fi

  # 3. Terminal compatibility check for logo.type
  local cap_proto="ansi"
  _detect_term_caps 0 0 2>/dev/null || true
  cap_proto="${CAP_PROTO:-ansi}"
  if [[ "$ltype" == kitty* ]] && [ "$cap_proto" != "kitty" ]; then
    warn "[WARN] logo.type='$ltype' but terminal protocol is '${cap_proto:-ansi}' (-15 pts)"
    score=$((score - 15))
    issues=$((issues + 1))
    if [ "$fix" -eq 1 ]; then
      local fallback_type="chafa"
      command -v chafa &>/dev/null || fallback_type="auto"
      jq_apply --arg t "$fallback_type" '.logo.type = $t'
      ok "  Switched logo.type -> $fallback_type for terminal compatibility"
      fixed=$((fixed + 1))
    fi
  else
    ok "[PASS] Renderer '$ltype' compatible with terminal (${cap_proto:-ansi})"
  fi

  # 4. Duplicate modules check
  local dup_list=""
  dup_list=$(list_modules | grep -vE '^(break|separator|custom|command)$' | sort | uniq -d || true)
  if [ -n "$dup_list" ]; then
    local dup_inline=""
    dup_inline=$(printf '%s' "$dup_list" | tr '\n' ' ')
    warn "[WARN] Duplicate modules detected: ${dup_inline} (-10 pts)"
    score=$((score - 10))
    issues=$((issues + 1))
    if [ "$fix" -eq 1 ] && command -v python3 &>/dev/null; then
      local deduped=""
      deduped=$(strip_jsonc "$CONFIG_FILE" | python3 -c '
import json, sys
cfg = json.load(sys.stdin)
seen = set()
out = []
for m in cfg.get("modules", []):
    t = m if isinstance(m, str) else (m.get("type", "") if isinstance(m, dict) else "")
    if t in ("break", "separator", "custom", "command") or t not in seen:
        if t:
            seen.add(t)
        out.append(m)
cfg["modules"] = out
print(json.dumps(cfg, indent=2))
' 2>/dev/null || true)
      if [ -n "$deduped" ]; then
        _push_undo_snapshot
        printf '%s\n' "$deduped" > "$CONFIG_FILE"
        ok "  Removed duplicate module entries"
        fixed=$((fixed + 1))
      fi
    fi
  else
    ok "[PASS] No duplicate module entries"
  fi

  # 5. Slow network/external modules hint
  if list_modules | grep -qE '^(publicip|weather)$'; then
    warn "[HINT] Network module (publicip/weather) active - may add 150-500ms latency (-5 pts)"
    score=$((score - 5))
  fi

  [ "$score" -lt 0 ] && score=0
  echo ""
  local scol="$C_GREEN_B"
  [ "$score" -lt 85 ] && scol="$C_YELLOW_B"
  [ "$score" -lt 60 ] && scol="$C_RED_B"
  echo -e "Health Score: ${scol}${score}/100${C_RST}  (issues: ${issues}, auto-fixed: ${fixed})"
  [ "$issues" -gt 0 ] && [ "$fix" -eq 0 ] && echo "Run 'ff lint --fix' to repair automatically."
  return 0
}

