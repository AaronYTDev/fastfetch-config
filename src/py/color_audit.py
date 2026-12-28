import json, os, sys

bg_mode = sys.argv[1]
do_fix = sys.argv[2] == "1"
try:
    cfg = json.loads(os.environ.get("FF_AUDIT_RAW", "{}"))
except Exception as e:
    sys.stderr.write(f"Invalid JSON in config: {e}\n")
    sys.exit(2)

if bg_mode == "auto":
    fgbg = os.environ.get("COLORFGBG", "")
    bg_is_light = False
    if ";" in fgbg:
        try:
            bg_idx = int(fgbg.split(";")[-1])
            if bg_idx in (7, 15):
                bg_is_light = True
        except Exception:
            pass
    bg_rgb = (246, 246, 248) if bg_is_light else (18, 20, 26)
    bg_label = "light" if bg_is_light else "dark"
else:
    bg_is_light = (bg_mode == "light")
    bg_rgb = (246, 246, 248) if bg_is_light else (18, 20, 26)
    bg_label = bg_mode

def rel_lum(r, g, b):
    def ch(v):
        x = v / 255.0
        return x / 12.92 if x <= 0.03928 else ((x + 0.055) / 1.055) ** 2.4
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)

def contrast(c1, c2):
    l1, l2 = rel_lum(*c1), rel_lum(*c2)
    hi, lo = (l1, l2) if l1 >= l2 else (l2, l1)
    return (hi + 0.05) / (lo + 0.05)

def parse_hex(val):
    if not isinstance(val, str):
        return None
    s = val.strip().lstrip("#")
    if len(s) == 6 and all(ch in "0123456789abcdefABCDEF" for ch in s):
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
    return None

def adjust_contrast(rgb, target_bg, min_ratio=4.5):
    r, g, b = rgb
    for step in range(1, 22):
        t = step / 22.0
        if bg_is_light:
            cand = (int(r * (1.0 - t)), int(g * (1.0 - t)), int(b * (1.0 - t)))
        else:
            cand = (int(r + (255 - r) * t), int(g + (255 - g) * t), int(b + (255 - b) * t))
        if contrast(cand, target_bg) >= min_ratio:
            return cand
    return (24, 24, 28) if bg_is_light else (235, 240, 250)

def to_hex(rgb):
    return "#%02X%02X%02X" % rgb

targets = []
lcols = (cfg.get("logo") or {}).get("color") or {}
if isinstance(lcols, dict):
    for k in sorted(lcols.keys()):
        targets.append(("logo.color." + str(k), lcols, k))
dcols = (cfg.get("display") or {}).get("color") or {}
if isinstance(dcols, dict):
    for k in ("keys", "title"):
        if k in dcols:
            targets.append(("display.color." + k, dcols, k))

sys.stderr.write(f"WCAG 2.1 Color Contrast Audit (terminal bg: {bg_label})\n")
low_count = 0
checked = 0
changed = 0
for label, container, key in targets:
    val = container.get(key)
    rgb = parse_hex(val)
    if rgb is None:
        continue
    checked += 1
    ratio = contrast(rgb, bg_rgb)
    status = "PASS" if ratio >= 4.5 else ("AA-Large" if ratio >= 3.0 else "LOW")
    if ratio < 4.5:
        low_count += 1
        if do_fix:
            new_rgb = adjust_contrast(rgb, bg_rgb, 4.8)
            new_hex = to_hex(new_rgb)
            new_ratio = contrast(new_rgb, bg_rgb)
            container[key] = new_hex
            changed += 1
            sys.stderr.write(f"  [FIXED] {label:<18} {val} ({ratio:.2f}:1) -> {new_hex} ({new_ratio:.2f}:1)\n")
        else:
            sys.stderr.write(f"  [{status:<8}] {label:<18} {val} ({ratio:.2f}:1 - recommend >= 4.5:1)\n")
    else:
        sys.stderr.write(f"  [PASS    ] {label:<18} {val} ({ratio:.2f}:1)\n")

if checked == 0:
    sys.stderr.write("  No hex colors set in logo.color or display.color (using terminal defaults).\n")
elif low_count == 0:
    sys.stderr.write(f"All {checked} hex color(s) pass WCAG AA contrast.\n")
elif not do_fix:
    sys.stderr.write(f"{low_count}/{checked} color(s) below 4.5:1. Run 'ff color audit --fix' to harmonize.\n")

if do_fix and changed > 0:
    print(json.dumps(cfg, indent=2))
