# ── Logo preview / export / import ──────────────────────────
preview_logo() {
  auto_logo_mode
  local t; t=$(jq_read -r '.logo.type // "auto"' "$CONFIG_FILE")
  echo "Logo type: $t${FF_RUNTIME_LOGO_TYPE:+ (runtime: $FF_RUNTIME_LOGO_TYPE)}"
  echo "Source: $(get_logo)"
  echo "Position: $(jq_read -r '.logo.position // "left"' "$CONFIG_FILE")"
  echo "Logo dir: $LOGOS_DIR"
  if is_image_type "$t"; then
    local w h
    w=$(jq_read -r '.logo.width // "auto"' "$CONFIG_FILE")
    h=$(jq_read -r '.logo.height // "auto"' "$CONFIG_FILE")
    echo "Dimensions: ${w}x${h}"
    case "$t" in
      kitty|kitty-direct|kitty-icat)
        if in_kitty; then
          echo "Terminal: Kitty graphics protocol supported$(has_kitten && echo ' (kitten available, animated GIFs supported)' || echo '')"
        else
          echo "Terminal: not Kitty-compatible (will fall back to chafa at runtime)"
        fi ;;
    esac
  fi
}

_ffpack_export() {
  local out_file="$1"
  command -v python3 &>/dev/null || { echo "Error: python3 is required for .ffpack export"; return 1; }
  _detect_term_caps 0 0
  local caps_tsv="${CAP_PROTO}"$'\t'"${CAP_COLOR}"$'\t'"${CAP_SSH}"$'\t'"${CAP_TIER}"
  python3 -c '
import datetime, hashlib, io, json, os, re, sys, tarfile

out_path, cfg_file, cfg_dir, logos_dir, version, caps_tsv, yt_idx_file, yt_hist_file, active_fx_file, anims_dir, active_anim_file = sys.argv[1:12]
c_proto, c_color, c_ssh, c_tier = (caps_tsv.split("\t") + ["ascii", "256", "0", "256-ascii"])[:4]

def strip_jsonc(text):
    out = []
    i, n = 0, len(text)
    in_str = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1]); i += 2; continue
            if ch == "\"":
                in_str = False
            i += 1
        else:
            if ch == "\"":
                in_str = True; out.append(ch); i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "/":
                while i < n and text[i] != "\n":
                    i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "*":
                i += 2
                while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                    i += 1
                i += 2
            else:
                out.append(ch); i += 1
    cleaned = "".join(out)
    cleaned = re.sub(r",(\s*[}\]])", r"\1", cleaned)
    return cleaned

if not os.path.isfile(cfg_file):
    sys.stderr.write(f"Error: config file not found: {cfg_file}\n")
    sys.exit(1)

raw_cfg = open(cfg_file, "r", encoding="utf-8").read()
cfg_obj = json.loads(strip_jsonc(raw_cfg))

bundled_files = []  # (arcname, src_path, kind)
seen_arc = set()
def add_asset(arcname, src_path, kind):
    if arcname in seen_arc or not os.path.isfile(src_path):
        return
    if os.path.islink(src_path):
        src_path = os.path.realpath(src_path)
        if not os.path.isfile(src_path):
            return
    seen_arc.add(arcname)
    bundled_files.append((arcname, src_path, kind))

# Rewrite active logo.source to portable placeholder if it points to a local file
logo_obj = cfg_obj.get("logo")
if isinstance(logo_obj, dict):
    lsrc = str(logo_obj.get("source") or "")
    if lsrc:
        exp = os.path.expanduser(lsrc)
        if os.path.isfile(exp):
            base = os.path.basename(exp)
            add_asset(f"assets/logos/{base}", exp, "logo")
            logo_obj["source"] = f"__FFPACK_LOGOS__/{base}"

# Bundle custom logos/videos/shaders/sounds from LOGOS_DIR (skip temp files & giant >40MB blobs unless active)
if os.path.isdir(logos_dir):
    for fn in sorted(os.listdir(logos_dir)):
        if fn.startswith("."):
            continue
        fp = os.path.join(logos_dir, fn)
        if not os.path.isfile(fp):
            continue
        sz = os.path.getsize(fp)
        if sz > 41943040 and f"assets/logos/{fn}" not in seen_arc:
            continue
        ext = os.path.splitext(fn)[1].lower()
        kind = "video" if ext in (".mp4", ".webm", ".mkv", ".mov", ".gif") else ("sound" if ext in (".mp3", ".wav", ".ogg", ".flac", ".m4a") else "logo")
        add_asset(f"assets/logos/{fn}", fp, kind)

# Bundle animations: each one is a folder of plain-text frames plus a meta file
anim_assets = 0
if os.path.isdir(anims_dir):
    for aname in sorted(os.listdir(anims_dir)):
        adir = os.path.join(anims_dir, aname)
        if aname.startswith(".") or not os.path.isdir(adir):
            continue
        for fn in sorted(os.listdir(adir)):
            fp = os.path.join(adir, fn)
            if fn.startswith(".") or not os.path.isfile(fp):
                continue
            if os.path.getsize(fp) > 2097152:
                continue
            add_asset(f"assets/anims/{aname}/{fn}", fp, "anim")
            anim_assets += 1

active_anim_val = ""
if os.path.isfile(active_anim_file):
    try:
        active_anim_val = open(active_anim_file, "r", encoding="utf-8").read().strip()
    except Exception:
        active_anim_val = ""

fx_prefs = os.path.join(cfg_dir, ".fx_prefs.json")
if os.path.isfile(fx_prefs):
    add_asset("assets/fx_prefs.json", fx_prefs, "shader")

active_fx_val = ""
if os.path.isfile(active_fx_file):
    try:
        active_fx_val = open(active_fx_file, "r", encoding="utf-8").read().strip()
    except Exception:
        active_fx_val = ""

yt_presets = []
if os.path.isfile(yt_idx_file):
    add_asset("assets/yt_index.tsv", yt_idx_file, "youtube")
    try:
        for line in open(yt_idx_file, "r", encoding="utf-8", errors="ignore"):
            parts = line.rstrip("\r\n").split("\t")
            if len(parts) >= 3 and parts[0] and not parts[0].startswith("file:"):
                yt_presets.append({
                    "id": parts[0],
                    "file": parts[1],
                    "title": parts[2],
                    "channel": parts[3] if len(parts) > 3 else "",
                    "duration": parts[4] if len(parts) > 4 else "",
                })
    except Exception:
        pass
if os.path.isfile(yt_hist_file):
    add_asset("assets/yt_history.txt", yt_hist_file, "youtube")

cfg_bytes = (json.dumps(cfg_obj, indent=2) + "\n").encode("utf-8")
checksums = {"config.jsonc": hashlib.sha256(cfg_bytes).hexdigest()}
assets_meta = []
for arc, src_p, kind in bundled_files:
    data = open(src_p, "rb").read()
    digest = hashlib.sha256(data).hexdigest()
    checksums[arc] = digest
    assets_meta.append({"path": arc, "kind": kind, "bytes": len(data), "sha256": digest})

manifest = {
    "format": "ffpack",
    "schema_version": 1,
    "app_version": version,
    "created_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "source_caps": {"protocol": c_proto, "color": c_color, "ssh": int(c_ssh), "tier": c_tier},
    "active_fx": active_fx_val,
    "active_anim": active_anim_val,
    "animation_count": anim_assets,
    "assets": assets_meta,
    "youtube_presets": yt_presets,
    "checksums": checksums,
}
manifest_bytes = (json.dumps(manifest, indent=2) + "\n").encode("utf-8")

os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
with tarfile.open(out_path, "w:gz") as tf:
    for name, payload in [("manifest.json", manifest_bytes), ("config.jsonc", cfg_bytes)]:
        ti = tarfile.TarInfo(name=name)
        ti.size = len(payload)
        ti.mode = 0o644
        tf.addfile(ti, io.BytesIO(payload))
    for arc, src_p, _ in bundled_files:
        tf.add(src_p, arcname=arc, recursive=False)

print(f"Exported portable .ffpack -> {out_path} ({len(assets_meta)} assets, {anim_assets} animation frames, {len(yt_presets)} YouTube presets)")
' "$out_file" "$CONFIG_FILE" "$CONFIG_DIR" "$LOGOS_DIR" "$VERSION" "$caps_tsv" "$YT_INDEX_FILE" "$YT_HIST_FILE" "$ACTIVE_FX_FILE" "$ANIMS_DIR" "$ACTIVE_ANIM_FILE"
}

_ffpack_import() {
  local src_spec="$1"
  command -v python3 &>/dev/null || { echo "Error: python3 is required for .ffpack import"; return 1; }
  local work_file="$src_spec" tmp_dl=""
  if [[ "$src_spec" == http://* || "$src_spec" == https://* ]]; then
    command -v curl &>/dev/null || { echo "Error: curl is required to import from URL"; return 1; }
    tmp_dl=$(mktemp "${TMPDIR:-/tmp}/ffpack_dl.XXXXXX.ffpack")
    CLEANUP_FILES+=("$tmp_dl")
    echo "Downloading .ffpack from $src_spec ..."
    if ! curl -fsSL --proto '=http,https' --max-filesize 104857600 --max-time 30 "$src_spec" -o "$tmp_dl"; then
      echo "Error: failed to download '$src_spec'"
      return 1
    fi
    work_file="$tmp_dl"
  else
    work_file=$(_expand_path "$src_spec")
  fi
  [ -f "$work_file" ] || { echo "File not found: $work_file"; return 1; }

  # Automatic full backup of ~/.config/fastfetch before applying bundle
  local ts=""
  ts=$(date +%Y%m%d-%H%M%S)
  backup_config "pre-import-${ts}" >/dev/null 2>&1 || true
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true

  _detect_term_caps 0 0
  local has_chafa=0
  command -v chafa &>/dev/null && has_chafa=1
  local target_caps="${CAP_PROTO}"$'\t'"${CAP_COLOR}"$'\t'"${CAP_SSH}"$'\t'"${CAP_KITTY}"$'\t'"${CAP_ITERM}"$'\t'"${CAP_SIXEL}"$'\t'"${CAP_FF_TYPE}"$'\t'"${has_chafa}"

  python3 -c '
import hashlib, json, os, posixpath, re, shutil, sys, tarfile

pack_path, cfg_file, cfg_dir, logos_dir, backup_dir, active_fx_file, yt_idx_file, yt_hist_file, target_caps, ts, anims_dir, active_anim_file = sys.argv[1:13]
t_proto, t_color, t_ssh, t_kitty, t_iterm, t_sixel, t_ff_type, t_chafa = target_caps.split("\t")

def strip_jsonc(text):
    out = []
    i, n = 0, len(text)
    in_str = False
    while i < n:
        ch = text[i]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1]); i += 2; continue
            if ch == "\"":
                in_str = False
            i += 1
        else:
            if ch == "\"":
                in_str = True; out.append(ch); i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "/":
                while i < n and text[i] != "\n":
                    i += 1
            elif ch == "/" and i + 1 < n and text[i + 1] == "*":
                i += 2
                while i + 1 < n and not (text[i] == "*" and text[i + 1] == "/"):
                    i += 1
                i += 2
            else:
                out.append(ch); i += 1
    return re.sub(r",(\s*[}\]])", r"\1", "".join(out))

def fail(msg):
    sys.stderr.write(f"Error: .ffpack validation failed: {msg}\n")
    sys.exit(1)

if not tarfile.is_tarfile(pack_path):
    fail("archive is not a valid tar/gzip .ffpack bundle")

payloads = {}
with tarfile.open(pack_path, "r:*") as tf:
    members = tf.getmembers()
    if len(members) > 512:
        fail("too many archive members")
    total_sz = 0
    for m in members:
        if m.issym() or m.islnk() or m.isdev() or m.isfifo():
            fail(f"unsafe link/device entry: {m.name}")
        norm = posixpath.normpath(m.name)
        if m.name.startswith("/") or "\\" in m.name or norm.startswith("..") or "/../" in f"/{norm}/":
            fail(f"unsafe path traversal entry: {m.name}")
        if not (norm in ("manifest.json", "config.jsonc") or norm.startswith("assets/")):
            fail(f"unexpected archive path: {m.name}")
        if m.isfile():
            total_sz += m.size
            if total_sz > 157286400:
                fail("archive exceeds 150MB safety limit")
            fobj = tf.extractfile(m)
            if fobj is None:
                fail(f"unreadable member: {norm}")
            payloads[norm] = fobj.read()

if "manifest.json" not in payloads or "config.jsonc" not in payloads:
    fail("missing required manifest.json or config.jsonc")

try:
    manifest = json.loads(payloads["manifest.json"].decode("utf-8"))
except Exception as e:
    fail(f"corrupt manifest.json ({e})")

if not isinstance(manifest, dict) or manifest.get("format") != "ffpack":
    fail("manifest.format must be \"ffpack\"")
if manifest.get("schema_version") != 1:
    sv = manifest.get("schema_version")
    fail(f"unsupported schema_version: {sv}")
checksums = manifest.get("checksums")
if not isinstance(checksums, dict) or "config.jsonc" not in checksums:
    fail("manifest.checksums missing config.jsonc digest")

for rel_path, expected_sha in checksums.items():
    if rel_path not in payloads:
        fail(f"missing checksummed file: {rel_path}")
    got_sha = hashlib.sha256(payloads[rel_path]).hexdigest()
    if got_sha != expected_sha:
        fail(f"SHA-256 mismatch on {rel_path}")

try:
    cfg_obj = json.loads(strip_jsonc(payloads["config.jsonc"].decode("utf-8")))
except Exception as e:
    fail(f"invalid config.jsonc ({e})")
if not isinstance(cfg_obj, dict):
    fail("config.jsonc root must be a JSON object")

# Snapshot existing ~/.config/fastfetch before mutating
os.makedirs(backup_dir, exist_ok=True)
snap_tar = os.path.join(backup_dir, f"pre-ffpack-import-{ts}.tar.gz")
if os.path.isdir(cfg_dir):
    try:
        with tarfile.open(snap_tar, "w:gz") as btf:
            for item in os.listdir(cfg_dir):
                if item == "backups":
                    continue
                fp = os.path.join(cfg_dir, item)
                if os.path.exists(fp):
                    btf.add(fp, arcname=item)
    except Exception:
        pass

os.makedirs(cfg_dir, exist_ok=True)
os.makedirs(logos_dir, exist_ok=True)

restored_assets = 0
restored_anims = 0
for norm, data in payloads.items():
    if norm.startswith("assets/anims/"):
        parts = norm.split("/")
        if len(parts) == 4 and parts[2] and parts[3]:
            aname, fname = parts[2], parts[3]
            if ".." not in aname and "/" not in fname and not fname.startswith("."):
                adir = os.path.join(anims_dir, aname)
                os.makedirs(adir, exist_ok=True)
                with open(os.path.join(adir, fname), "wb") as an_f:
                    an_f.write(data)
                restored_anims += 1
    elif norm.startswith("assets/logos/"):
        base = os.path.basename(norm)
        if base and not base.startswith("."):
            with open(os.path.join(logos_dir, base), "wb") as out_f:
                out_f.write(data)
            restored_assets += 1
    elif norm == "assets/fx_prefs.json":
        with open(os.path.join(cfg_dir, ".fx_prefs.json"), "wb") as out_f:
            out_f.write(data)
    elif norm == "assets/yt_index.tsv":
        with open(yt_idx_file, "wb") as out_f:
            out_f.write(data)
    elif norm == "assets/yt_history.txt":
        with open(yt_hist_file, "wb") as out_f:
            out_f.write(data)

# Rewrite portable placeholders & apply target-machine terminal capability fallback
fallback_note = ""
logo_obj = cfg_obj.get("logo")
if isinstance(logo_obj, dict):
    lsrc = str(logo_obj.get("source") or "")
    if lsrc.startswith("__FFPACK_LOGOS__/"):
        logo_obj["source"] = os.path.join(logos_dir, lsrc[len("__FFPACK_LOGOS__/"):])
    ltype = str(logo_obj.get("type") or "auto")
    if ltype in ("kitty", "kitty-direct", "kitty-icat") and t_kitty != "1":
        logo_obj["type"] = t_ff_type
        fallback_note = f"{ltype} -> {t_ff_type} (target terminal lacks Kitty protocol)"
    elif ltype == "iterm" and t_iterm != "1":
        logo_obj["type"] = t_ff_type
        fallback_note = f"iterm -> {t_ff_type} (target terminal lacks iTerm2 protocol)"
    elif ltype == "sixel" and t_sixel != "1":
        logo_obj["type"] = t_ff_type
        fallback_note = f"sixel -> {t_ff_type} (target terminal lacks Sixel)"
    elif ltype in ("chafa", "chafa-raw") and t_chafa != "1":
        logo_obj["type"] = "auto"
        fallback_note = f"{ltype} -> auto (chafa not installed)"

with open(cfg_file, "w", encoding="utf-8") as cf:
    cf.write(json.dumps(cfg_obj, indent=2) + "\n")

active_fx = str(manifest.get("active_fx") or "").strip()
if active_fx and active_fx not in ("off", "none"):
    with open(active_fx_file, "w", encoding="utf-8") as af:
        af.write(active_fx + "\n")

active_anim = str(manifest.get("active_anim") or "").strip()
if active_anim and active_anim not in ("off", "none"):
    if os.path.isdir(os.path.join(anims_dir, active_anim)):
        os.makedirs(os.path.dirname(os.path.abspath(active_anim_file)) or ".", exist_ok=True)
        with open(active_anim_file, "w", encoding="utf-8") as anaf:
            anaf.write(active_anim + "\n")

yt_count = len(manifest.get("youtube_presets") or [])
print(f"Imported .ffpack bundle ({restored_assets} assets, {restored_anims} animation frames, {yt_count} YouTube presets; backup -> {os.path.basename(snap_tar)})")
if fallback_note:
    print(f"  Capability fallback applied: {fallback_note}")
' "$work_file" "$CONFIG_FILE" "$CONFIG_DIR" "$LOGOS_DIR" "$BACKUP_DIR" "$ACTIVE_FX_FILE" "$YT_INDEX_FILE" "$YT_HIST_FILE" "$target_caps" "$ts" "$ANIMS_DIR" "$ACTIVE_ANIM_FILE" || return 1

  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  return 0
}

export_config() {
  local raw="${1:-fastfetch-config-export-$(date +%Y%m%d).jsonc}"
  local file=""
  file=$(_expand_path "$raw")
  case "$file" in
    *.ffpack|*.ffpack.tar.gz|*.tar.gz)
      _ffpack_export "$file"
      return $? ;;
  esac
  cp "$CONFIG_FILE" "$file"
  echo "Config exported to $file"
}

import_config() {
  local raw="${1:-}"
  [ -z "$raw" ] && { echo "Usage: fastfetch-config import <file.jsonc|file.ffpack|url>"; return 1; }
  if [[ "$raw" == http://* || "$raw" == https://* || "$raw" == *.ffpack || "$raw" == *.ffpack.tar.gz || "$raw" == *.tar.gz ]]; then
    _ffpack_import "$raw"
    return $?
  fi
  local file=""
  file=$(_expand_path "$raw")
  [ ! -f "$file" ] && { echo "File not found: $file"; return 1; }
  # Auto-detect gzip/tar .ffpack even if renamed
  if head -c 2 "$file" 2>/dev/null | od -An -tx1 2>/dev/null | grep -q '1f 8b'; then
    _ffpack_import "$file"
    return $?
  fi
  if ! jq_read . "$file" >/dev/null 2>&1; then
    echo "Error: '$file' is not valid JSON/JSONC - import aborted"
    return 1
  fi
  backup_config "pre-import-$(date +%Y%m%d-%H%M%S)" 2>/dev/null || true
  cp -f "$CONFIG_FILE" "$UNDO_FILE" 2>/dev/null || true
  cp -f "$file" "$CONFIG_FILE"
  rm -f "$FIT_CACHE" "$SCALED_META" "$FAST_META" 2>/dev/null || true
  echo "Config imported from $file (backup saved)"
}

