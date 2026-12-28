import os, struct, subprocess, sys, zlib

src, dst, target_w, style = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]

def load_rgb_pil(path):
    from PIL import Image
    im = Image.open(path).convert("RGB")
    return im.size[0], im.size[1], im.tobytes()

def load_rgb_png_stdlib(path):
    raw = open(path, "rb").read()
    if not raw.startswith(b"\x89PNG\r\n\x1a\n"):
        return None
    pos = 8
    w = h = bd = ct = 0
    idat = bytearray()
    while pos + 8 <= len(raw):
        ln, typ = struct.unpack(">I4s", raw[pos:pos+8])
        chunk = raw[pos+8:pos+8+ln]
        pos += 12 + ln
        if typ == b"IHDR":
            w, h, bd, ct = struct.unpack(">IIBB", chunk[:10])
        elif typ == b"IDAT":
            idat.extend(chunk)
        elif typ == b"IEND":
            break
    if bd != 8 or ct not in (2, 6) or w <= 0 or h <= 0:
        return None
    bpp = 3 if ct == 2 else 4
    data = zlib.decompress(bytes(idat))
    stride = w * bpp
    recon = bytearray(h * stride)
    di = 0
    for y in range(h):
        ftype = data[di]; di += 1
        row_off = y * stride
        for x in range(stride):
            v = data[di]; di += 1
            a = recon[row_off + x - bpp] if x >= bpp else 0
            b = recon[row_off - stride + x] if y > 0 else 0
            c = recon[row_off - stride + x - bpp] if (y > 0 and x >= bpp) else 0
            if ftype == 1: v = (v + a) & 255
            elif ftype == 2: v = (v + b) & 255
            elif ftype == 3: v = (v + ((a + b) >> 1)) & 255
            elif ftype == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                v = (v + pr) & 255
            recon[row_off + x] = v
    if bpp == 3:
        return w, h, bytes(recon)
    rgb = bytearray(w * h * 3)
    oi = 0
    for i in range(0, len(recon), 4):
        rgb[oi:oi+3] = recon[i:i+3]
        oi += 3
    return w, h, bytes(rgb)

def load_rgb_ffmpeg(path, out_w, out_h):
    cmd = ["ffmpeg", "-nostdin", "-loglevel", "quiet", "-i", path, "-frames:v", "1",
           "-vf", f"scale={out_w}:{out_h}:flags=area", "-pix_fmt", "rgb24", "-f", "rawvideo", "pipe:1"]
    out = subprocess.check_output(cmd, stderr=subprocess.DEVNULL, timeout=8)
    if len(out) == out_w * out_h * 3:
        return out_w, out_h, out
    return None

img = None
try:
    img = load_rgb_pil(src)
except Exception:
    pass
if img is None:
    try:
        img = load_rgb_png_stdlib(src)
    except Exception:
        pass

if img is None:
    est_h = max(8, target_w)
    try:
        img = load_rgb_ffmpeg(src, target_w, est_h)
    except Exception:
        pass

if img is None:
    sys.stderr.write("Unable to decode image (install chafa, Pillow, or ffmpeg)\n")
    sys.exit(1)

sw, sh, buf = img
aspect = sh / max(1.0, float(sw))
if style == "blocks":
    pw = target_w
    ph = max(4, int(round(pw * aspect)))
    if ph % 2 == 1: ph += 1
elif style == "braille":
    pw = target_w * 2
    ph = max(8, int(round(target_w * aspect * 2.0)))
    ph = ((ph + 3) // 4) * 4
else:
    pw = target_w
    ph = max(6, int(round(pw * aspect * 0.52)))

def sample(x, y):
    sx = min(sw - 1, int(x * sw / pw))
    sy = min(sh - 1, int(y * sh / ph))
    idx = (sy * sw + sx) * 3
    return buf[idx], buf[idx+1], buf[idx+2]

lines = []
if style == "blocks":
    for y in range(0, ph, 2):
        row = []
        for x in range(pw):
            r1, g1, b1 = sample(x, y)
            r2, g2, b2 = sample(x, min(ph - 1, y + 1))
            row.append(f"\033[38;2;{r1};{g1};{b1};48;2;{r2};{g2};{b2}m▀")
        lines.append("".join(row) + "\033[0m")
elif style == "braille":
    dot_bits = ((0, 0, 0x01), (0, 1, 0x02), (0, 2, 0x04), (1, 0, 0x08),
                (1, 1, 0x10), (1, 2, 0x20), (0, 3, 0x40), (1, 3, 0x80))
    for y in range(0, ph, 4):
        row = []
        for x in range(0, pw, 2):
            mask = 0
            ar = ag = ab = cnt = 0
            for dx, dy, bit in dot_bits:
                r, g, b = sample(min(pw - 1, x + dx), min(ph - 1, y + dy))
                lum = 0.299 * r + 0.587 * g + 0.114 * b
                if lum > 58:
                    mask |= bit
                    ar += r; ag += g; ab += b; cnt += 1
            ch = chr(0x2800 + mask)
            if cnt > 0:
                row.append(f"\033[38;2;{ar//cnt};{ag//cnt};{ab//cnt}m{ch}")
            else:
                row.append(" ")
        lines.append("".join(row) + "\033[0m")
else:
    ramp = " .:-=+*#%@"
    for y in range(ph):
        row = []
        for x in range(pw):
            r, g, b = sample(x, y)
            lum = int(0.299 * r + 0.587 * g + 0.114 * b)
            ch = ramp[min(len(ramp) - 1, lum * len(ramp) // 256)]
            row.append(f"\033[38;2;{r};{g};{b}m{ch}")
        lines.append("".join(row) + "\033[0m")

with open(dst, "w", encoding="utf-8") as f:
    f.write("\n".join(lines) + "\n")
