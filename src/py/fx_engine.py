import json, math, os, queue, random, re, select, signal, shutil, struct, subprocess, sys, termios, threading, time, tty, unicodedata

category = sys.argv[1]
mode = sys.argv[2].lower()
logo_file, info_raw_file, info_ansi_file, mods_file, cfg_file, self_bin, active_fx_file, init_cols_raw = sys.argv[3:11]
logo_ansi_file = sys.argv[11] if len(sys.argv) > 11 else ""
term_caps_raw = sys.argv[12] if len(sys.argv) > 12 else "ansi|truecolor|0|halfblock|auto"
_tc_parts = (term_caps_raw.split("|") + ["ansi", "truecolor", "0", "halfblock", "auto"])[:5]
cap_proto, cap_color, cap_ssh_s, cap_tier, cap_ff_type = _tc_parts
cap_ssh = (cap_ssh_s == "1")

def load_lines(p):
    try:
        with open(p, "r", encoding="utf-8", errors="replace") as f:
            return [line.rstrip("\r\n") for line in f]
    except Exception:
        return []

raw_logo_lines = load_lines(logo_file)
raw_logo_ansi = load_lines(logo_ansi_file) if logo_ansi_file else []
raw_info_lines = load_lines(info_raw_file)
raw_info_ansi = load_lines(info_ansi_file)
mod_names = [m.strip() for m in load_lines(mods_file) if m.strip()]

if not raw_logo_lines:
    raw_logo_lines = ["   /\\   ", "  /  \\  ", " / /\\ \\ ", "/_/  \\_\\"]
if not raw_info_lines:
    raw_info_lines = [
        "user@fastfetch",
        "--------------",
        "OS: Linux (fastfetch-config)",
        "Kernel: 6.12-fastfetch",
        "CPU: Ultra-Core 60fps Engine",
        "GPU: Terminal Graphics 24-bit",
        "Memory: 4.20 GiB / 32.00 GiB",
    ]


stop_flag = False
resized_flag = False
def _on_sig(signum, _frame):
    global stop_flag
    stop_flag = True
def _on_winch(signum, _frame):
    global resized_flag
    resized_flag = True

signal.signal(signal.SIGINT, _on_sig)
signal.signal(signal.SIGTERM, _on_sig)
if hasattr(signal, "SIGWINCH"):
    signal.signal(signal.SIGWINCH, _on_winch)

tty_fd = None
old_tattr = None
try:
    tty_fd = os.open("/dev/tty", os.O_RDWR)
    old_tattr = termios.tcgetattr(tty_fd)
    tty.setraw(tty_fd)
except Exception:
    sys.exit(1)

def write_tty(s):
    try:
        os.write(tty_fd, s.encode("utf-8", errors="replace"))
    except Exception:
        pass

def enter_screen():
    write_tty("\x1b[?1049h\x1b[?25l\x1b[?1000h\x1b[?1002h\x1b[?1003h\x1b[?1006h\x1b[2J\x1b[H")

def clear_mode_screen():
    write_tty("\x1b[0m\x1b[2J\x1b[H")

def leave_screen():
    write_tty("\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[?25h\x1b[?1049l\x1b[0m")
    if old_tattr is not None and tty_fd is not None:
        try:
            termios.tcsetattr(tty_fd, termios.TCSADRAIN, old_tattr)
        except Exception:
            pass

def get_term_size():
    sz = shutil.get_terminal_size((100, 32))
    return max(60, sz.columns), max(20, sz.lines)

def hsv_to_rgb(h, s, v):
    h = h % 1.0
    i = int(h * 6.0)
    f = (h * 6.0) - i
    p = int(255 * v * (1.0 - s))
    q = int(255 * v * (1.0 - f * s))
    t = int(255 * v * (1.0 - (1.0 - f) * s))
    v255 = int(255 * v)
    i %= 6
    if i == 0: return v255, t, p
    if i == 1: return q, v255, p
    if i == 2: return p, v255, t
    if i == 3: return p, q, v255
    if i == 4: return t, p, v255
    return v255, p, q

def rgb_fg(r, g, b):
    return f"\x1b[38;2;{max(0,min(255,int(r)))};{max(0,min(255,int(g)))};{max(0,min(255,int(b)))}m"

def rgb_bg(r, g, b):
    return f"\x1b[48;2;{max(0,min(255,int(r)))};{max(0,min(255,int(g)))};{max(0,min(255,int(b)))}m"

_ANSI16_RGB = {
    30: (40, 44, 52), 31: (224, 92, 92), 32: (98, 210, 120), 33: (235, 195, 85),
    34: (95, 165, 245), 35: (205, 120, 230), 36: (75, 215, 235), 37: (225, 230, 240),
    90: (125, 132, 148), 91: (255, 115, 115), 92: (125, 245, 145), 93: (255, 225, 110),
    94: (125, 195, 255), 95: (235, 150, 255), 96: (110, 245, 255), 97: (255, 255, 255),
}

def ansi256_to_rgb(idx):
    idx = max(0, min(255, int(idx)))
    if idx < 8:
        return _ANSI16_RGB.get(30 + idx, (200, 200, 200))
    if idx < 16:
        return _ANSI16_RGB.get(90 + (idx - 8), (255, 255, 255))
    if idx < 232:
        n = idx - 16
        r = n // 36
        g = (n % 36) // 6
        b = n % 6
        steps = (0, 95, 135, 175, 215, 255)
        return (steps[r], steps[g], steps[b])
    v = 8 + (idx - 232) * 10
    return (v, v, v)

_CSI_RE = re.compile(r"\x1b\[([0-9;?]*)([A-Za-z])")
_OSC_RE = re.compile(r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)")

def parse_ansi_line(line, fallback_sgr=""):
    clean = _OSC_RE.sub("", line.rstrip("\r\n"))
    bold = False
    dim = False
    fg_seq = ""
    bg_seq = ""
    fg_rgb = None
    bg_rgb = None
    cells = []
    pos = 0
    n = len(clean)

    def cur_sgr():
        parts = []
        if bold: parts.append("\x1b[1m")
        if dim: parts.append("\x1b[2m")
        if fg_seq: parts.append(fg_seq)
        if bg_seq: parts.append(bg_seq)
        return "".join(parts)

    while pos < n:
        ch = clean[pos]
        if ch == "\x1b":
            m = _CSI_RE.match(clean, pos)
            if m:
                params_s, cmd = m.group(1), m.group(2)
                if cmd == "m":
                    raw_p = [int(x) for x in params_s.split(";") if x.isdigit()] if params_s else [0]
                    if not raw_p:
                        raw_p = [0]
                    i = 0
                    while i < len(raw_p):
                        p = raw_p[i]
                        if p == 0:
                            bold = dim = False
                            fg_seq = bg_seq = ""
                            fg_rgb = bg_rgb = None
                        elif p == 1:
                            bold = True
                        elif p == 2:
                            dim = True
                        elif p == 22:
                            bold = dim = False
                        elif p == 39:
                            fg_seq = ""; fg_rgb = None
                        elif p == 49:
                            bg_seq = ""; bg_rgb = None
                        elif (30 <= p <= 37) or (90 <= p <= 97):
                            fg_seq = f"\x1b[{p}m"
                            fg_rgb = _ANSI16_RGB.get(p)
                        elif (40 <= p <= 47) or (100 <= p <= 107):
                            bg_seq = f"\x1b[{p}m"
                            bg_rgb = _ANSI16_RGB.get(p - 10)
                        elif p == 38 and i + 1 < len(raw_p):
                            if raw_p[i + 1] == 5 and i + 2 < len(raw_p):
                                idx = raw_p[i + 2]
                                fg_seq = f"\x1b[38;5;{idx}m"
                                fg_rgb = ansi256_to_rgb(idx)
                                i += 2
                            elif raw_p[i + 1] == 2 and i + 4 < len(raw_p):
                                r, g, b = raw_p[i + 2], raw_p[i + 3], raw_p[i + 4]
                                fg_seq = f"\x1b[38;2;{r};{g};{b}m"
                                fg_rgb = (r, g, b)
                                i += 4
                        elif p == 48 and i + 1 < len(raw_p):
                            if raw_p[i + 1] == 5 and i + 2 < len(raw_p):
                                idx = raw_p[i + 2]
                                bg_seq = f"\x1b[48;5;{idx}m"
                                bg_rgb = ansi256_to_rgb(idx)
                                i += 2
                            elif raw_p[i + 1] == 2 and i + 4 < len(raw_p):
                                r, g, b = raw_p[i + 2], raw_p[i + 3], raw_p[i + 4]
                                bg_seq = f"\x1b[48;2;{r};{g};{b}m"
                                bg_rgb = (r, g, b)
                                i += 4
                        i += 1
                elif cmd == "C":
                    cnt = int(params_s) if params_s.isdigit() else 1
                    sgr_now = cur_sgr()
                    cells.extend([(" ", sgr_now, bg_rgb)] * min(80, max(1, cnt)))
                pos = m.end()
                continue
            pos += 1
            continue
        if ch == "\t":
            sgr_now = cur_sgr()
            cells.extend([(" ", sgr_now, bg_rgb)] * 4)
            pos += 1
            continue
        if ord(ch) < 32:
            pos += 1
            continue
        if (unicodedata.combining(ch) or ch in ("\ufe0e", "\ufe0f", "\u200d")) and cells:
            pc, ps, pr = cells[-1]
            cells[-1] = (pc + ch, ps, pr)
            pos += 1
            continue
        sgr_now = cur_sgr()
        if not sgr_now and ch != " " and fallback_sgr:
            sgr_now = fallback_sgr
        c_rgb = fg_rgb if (ch != " " and fg_rgb is not None) else (bg_rgb if bg_rgb is not None else fg_rgb)
        cells.append((ch, sgr_now, c_rgb))
        pos += 1
    return cells

def cells_to_ansi(cells, max_w=None, tint_sgr=None, bg_sgr=""):
    if max_w is not None:
        cells = cells[:max_w]
    if not cells:
        return ""
    out = []
    last_sgr = None
    for ch, sgr, _rgb in cells:
        eff_sgr = tint_sgr if (tint_sgr and ch != " ") else sgr
        if eff_sgr != last_sgr:
            out.append("\x1b[0m")
            if bg_sgr:
                out.append(bg_sgr)
            if eff_sgr:
                out.append(eff_sgr)
            last_sgr = eff_sgr
        elif bg_sgr and last_sgr is None:
            out.append(bg_sgr)
        out.append(ch)
    out.append("\x1b[0m")
    return "".join(out)

def format_info_line(txt, max_w, is_sel=False, ptr="", row_idx=None):
    hl = "\x1b[48;5;236m" if is_sel else ""
    mw = max(8, max_w)
    use_idx = row_idx
    if use_idx is None:
        use_idx = _info_text_to_idx.get(txt)
    if use_idx is not None and 0 <= use_idx < len(info_ansi_cells) and info_ansi_cells[use_idx]:
        return ptr + cells_to_ansi(info_ansi_cells[use_idx], max_w=mw, bg_sgr=hl)
    txt = txt[:mw]
    if ":" in txt:
        k_p, v_p = txt.split(":", 1)
        return f"{ptr}{hl}{key_c_ansi}{k_p}:\x1b[0m{hl}\x1b[1;37m{v_p}\x1b[0m"
    if txt.startswith("-") or txt.startswith("─") or txt.startswith("="):
        return f"{ptr}{hl}\x1b[2;36m{txt}\x1b[0m"
    return f"{ptr}{hl}{title_c_ansi}{txt}\x1b[0m"

def render_logo_row(r, tint_sgr=None, bg_sgr=""):
    if 0 <= r < len(logo_cells):
        return cells_to_ansi(logo_cells[r], max_w=logo_w, tint_sgr=tint_sgr, bg_sgr=bg_sgr)
    return (bg_sgr + (" " * logo_w) + "\x1b[0m") if bg_sgr else (" " * logo_w)

clean_mode = (os.environ.get("FF_CLEAN_DISPLAY") == "1") or (category == "clean")
body_top = 1 if clean_mode else 3

def finish_frame(out, drawn_body_rows, rows, footer_str, toast_str=None):
    start_row = body_top + drawn_body_rows
    if clean_mode:
        for ry in range(start_row, rows + 1):
            out.append(f"\x1b[{ry};1H\x1b[K")
        out.append("\x1b[0m\x1b[?2026l")
        write_tty("".join(out))
        return
    # Explicitly clear every remaining row down to rows-1 so old text never bleeds through
    end_row = (rows - 1) if toast_str is not None else rows
    for ry in range(start_row, end_row):
        out.append(f"\x1b[{ry};1H\x1b[K")
    if toast_str is not None:
        out.append(f"\x1b[{rows-1};1H{toast_str}\x1b[K\x1b[0m")
    out.append(f"\x1b[{rows};1H{footer_str}\x1b[K\x1b[0m\x1b[?2026l")
    write_tty("".join(out))

mouse_re = re.compile(r"\x1b\[<(\d+);(\d+);(\d+)([Mm])")

def poll_inputs():
    events = []
    while True:
        r, _, _ = select.select([tty_fd], [], [], 0)
        if not r:
            break
        try:
            data = os.read(tty_fd, 1024).decode("utf-8", errors="ignore")
        except Exception:
            break
        if not data:
            break
        pos = 0
        while pos < len(data):
            m = mouse_re.match(data, pos)
            if m:
                btn, col, row, state = int(m.group(1)), int(m.group(2)), int(m.group(3)), m.group(4)
                events.append(("MOUSE", btn, col, row, state))
                pos = m.end()
                continue
            if data.startswith("\x1b[A", pos): events.append(("KEY", "UP")); pos += 3; continue
            if data.startswith("\x1b[B", pos): events.append(("KEY", "DOWN")); pos += 3; continue
            if data.startswith("\x1b[C", pos): events.append(("KEY", "RIGHT")); pos += 3; continue
            if data.startswith("\x1b[D", pos): events.append(("KEY", "LEFT")); pos += 3; continue
            if data.startswith("\x1b[3~", pos): events.append(("KEY", "DEL")); pos += 4; continue
            if data[pos] == "\x1b":
                if pos + 1 == len(data):
                    events.append(("KEY", "ESC"))
                pos += 1
                continue
            ch = data[pos]
            if ch in ("\r", "\n"):
                events.append(("KEY", "ENTER"))
            elif ch == "\t":
                events.append(("KEY", "TAB"))
            elif ch == "\x03":
                events.append(("KEY", "QUIT"))
            elif ch in ("\x7f", "\x08"):
                events.append(("KEY", "BACKSPACE"))
            else:
                events.append(("KEY", ch))
            pos += 1
    return events

def parse_color_ansi(spec, fallback="\x1b[1;36m"):
    s = (spec or "").strip().lower()
    if not s:
        return fallback
    if s.startswith("#") and len(s) in (4, 7):
        try:
            hx = s[1:]
            if len(hx) == 3:
                hx = "".join(c * 2 for c in hx)
            return f"\x1b[1m\x1b[38;2;{int(hx[0:2],16)};{int(hx[2:4],16)};{int(hx[4:6],16)}m"
        except Exception:
            return fallback
    cmap = {
        "black": "\x1b[1;30m", "red": "\x1b[1;31m", "green": "\x1b[1;32m",
        "yellow": "\x1b[1;33m", "blue": "\x1b[1;34m", "magenta": "\x1b[1;35m",
        "cyan": "\x1b[1;36m", "white": "\x1b[1;37m",
        "light_black": "\x1b[1;90m", "light_red": "\x1b[1;91m", "light_green": "\x1b[1;92m",
        "light_yellow": "\x1b[1;93m", "light_blue": "\x1b[1;94m", "light_magenta": "\x1b[1;95m",
        "light_cyan": "\x1b[1;96m", "light_white": "\x1b[1;97m",
    }
    return cmap.get(s, fallback)

_col_parts = (init_cols_raw.split("|") + ["", "", "", "0", "2", "4"])[:6]
logo_c1_ansi = parse_color_ansi(_col_parts[0], "\x1b[1;36m")
key_c_ansi = parse_color_ansi(_col_parts[1], logo_c1_ansi)
title_c_ansi = parse_color_ansi(_col_parts[2], "\x1b[1;32m")
try:
    logo_pad_top = max(0, min(6, int(_col_parts[3] or 0)))
except Exception:
    logo_pad_top = 0
try:
    logo_pad_left = max(1, min(12, int(_col_parts[4] or 2)))
except Exception:
    logo_pad_left = 2
try:
    logo_pad_right = max(2, min(12, int(_col_parts[5] or 4)))
except Exception:
    logo_pad_right = 4

def build_logo_state(plain_fallback, ansi_lines):
    term_c, _ = get_term_size()
    max_lw = max(24, term_c - 26)
    src = ansi_lines if ansi_lines else plain_fallback
    parsed = [parse_ansi_line(l, logo_c1_ansi) for l in src]
    plain = ["".join(c[0] for c in row) for row in parsed]
    if not any(l.strip() for l in plain):
        parsed = [parse_ansi_line(l, logo_c1_ansi) for l in plain_fallback]
        plain = ["".join(c[0] for c in row) for row in parsed]
    lh = len(plain)
    lw = max((len(l) for l in plain), default=12)
    lw = max(12, min(max_lw, lw))
    grid = [l.ljust(lw)[:lw] for l in plain]
    cells = []
    for row in parsed:
        r_cells = row[:lw]
        if len(r_cells) < lw:
            r_cells = r_cells + [(" ", "", None)] * (lw - len(r_cells))
        cells.append(r_cells)
    return plain, lh, lw, grid, cells

def build_info_state(plain_lines, ansi_lines):
    non_empty_ansi = [l for l in ansi_lines if "".join(c[0] for c in parse_ansi_line(l)).strip()]
    if non_empty_ansi:
        cells = [parse_ansi_line(l) for l in non_empty_ansi]
        plain = ["".join(c[0] for c in row) for row in cells]
    else:
        plain = list(plain_lines)
        cells = [[] for _ in plain]
    idx_map = {}
    for i, t in enumerate(plain):
        idx_map.setdefault(t, i)
    return plain, cells, idx_map

logo_lines, logo_h, logo_w, logo_grid, logo_cells = build_logo_state(raw_logo_lines, raw_logo_ansi)
info_lines, info_ansi_cells, _info_text_to_idx = build_info_state(raw_info_lines, raw_info_ansi)

persist_fx_route = (not clean_mode) and ((category == "interact") or (os.environ.get("FF_FROM_ACTIVE_FX") == "1"))
fx_prefs_file = os.path.join(os.path.dirname(cfg_file), ".fx_prefs.json")

def load_fx_prefs():
    try:
        if os.path.isfile(fx_prefs_file):
            with open(fx_prefs_file, "r", encoding="utf-8", errors="replace") as f:
                data = json.load(f)
                if isinstance(data, dict):
                    return data
    except Exception:
        pass
    return {}

def save_fx_prefs():
    try:
        d = os.path.dirname(fx_prefs_file)
        os.makedirs(d, exist_ok=True)
        tmp = fx_prefs_file + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(fx_prefs, f, separators=(",", ":"))
        os.replace(tmp, fx_prefs_file)
    except Exception:
        pass

fx_prefs = load_fx_prefs()

last_fx_file = os.path.join(os.path.dirname(active_fx_file), ".last_effect") if active_fx_file else ""

def read_active_fx():
    try:
        if active_fx_file and os.path.isfile(active_fx_file):
            with open(active_fx_file, "r", encoding="utf-8", errors="replace") as f:
                v = f.read().strip().lower()
                if v and v not in ("off", "none"):
                    return v
    except Exception:
        pass
    return "none"

def read_last_fx():
    try:
        if last_fx_file and os.path.isfile(last_fx_file):
            with open(last_fx_file, "r", encoding="utf-8", errors="replace") as f:
                v = f.read().strip().lower()
                if v and v not in ("off", "none"):
                    return v
    except Exception:
        pass
    return "rainbow"

def save_active_fx(fx_name):
    if not active_fx_file:
        return
    try:
        cfg_dir = os.path.dirname(cfg_file)
        fast_meta = os.path.join(cfg_dir, ".fast_meta")
        if os.path.exists(fast_meta):
            os.remove(fast_meta)
        val = (fx_name or "").strip().lower()
        if not val or val in ("off", "none", "clear", "reset"):
            prev = read_active_fx()
            if prev != "none" and last_fx_file:
                os.makedirs(os.path.dirname(last_fx_file), exist_ok=True)
                with open(last_fx_file, "w", encoding="utf-8") as lf:
                    lf.write(prev + "\n")
            if os.path.exists(active_fx_file):
                os.remove(active_fx_file)
        else:
            os.makedirs(os.path.dirname(active_fx_file), exist_ok=True)
            with open(active_fx_file, "w", encoding="utf-8") as f:
                f.write(val + "\n")
            if last_fx_file:
                with open(last_fx_file, "w", encoding="utf-8") as lf:
                    lf.write(val + "\n")
    except Exception:
        pass

def reload_canvas_state(reload_logo=True, reload_info=True):
    global info_lines, info_ansi_cells, _info_text_to_idx, mod_names, logo_lines, logo_h, logo_w, logo_grid, logo_cells, logo_c1_ansi, key_c_ansi, title_c_ansi, logo_pad_top, logo_pad_left, logo_pad_right
    if reload_logo:
        try:
            dump = subprocess.check_output([self_bin, "_interact-dump"], stderr=subprocess.DEVNULL).decode("utf-8", errors="replace")
            if "\n__FF_MODS__\n" in dump or dump.endswith("\n__FF_MODS__"):
                head_part, mod_part = dump.split("__FF_MODS__", 1)
                head_lines = [l.rstrip("\r") for l in head_part.splitlines()]
                if head_lines and head_lines[0].startswith("COLORS\t"):
                    cp = (head_lines[0].split("\t") + ["", "", "", "0", "2", "4"])[1:7]
                    logo_c1_ansi = parse_color_ansi(cp[0], "\x1b[1;36m")
                    key_c_ansi = parse_color_ansi(cp[1], logo_c1_ansi)
                    title_c_ansi = parse_color_ansi(cp[2], "\x1b[1;32m")
                    try: logo_pad_top = max(0, min(6, int(cp[3] or 0)))
                    except Exception: pass
                    try: logo_pad_left = max(1, min(12, int(cp[4] or 2)))
                    except Exception: pass
                    try: logo_pad_right = max(2, min(12, int(cp[5] or 4)))
                    except Exception: pass
                    head_lines = head_lines[1:]
                if head_lines:
                    logo_lines, logo_h, logo_w, logo_grid, logo_cells = build_logo_state(head_lines, head_lines)
                mod_names = [m.strip() for m in mod_part.splitlines() if m.strip()]
        except Exception:
            pass
    if reload_info:
        try:
            out = subprocess.check_output(["fastfetch", "--config", cfg_file, "--logo", "none", "--pipe", "false"], stderr=subprocess.DEVNULL).decode("utf-8", errors="replace")
            ansi_out = [l.rstrip("\r") for l in out.splitlines()]
            raw = [re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", l).rstrip("\r") for l in ansi_out if re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", l).strip()]
            info_lines, info_ansi_cells, _info_text_to_idx = build_info_state(raw, ansi_out)
        except Exception:
            pass

def reload_fastfetch_info():
    reload_canvas_state(reload_logo=True, reload_info=True)

def prompt_inline_text(prompt_label, default_val=""):
    cols, rows = get_term_size()
    buf = list(default_val)
    while not stop_flag:
        s = "".join(buf)
        bar = f"\x1b[{rows-1};1H\x1b[48;5;236m\x1b[1;36m ▸ {prompt_label}: \x1b[1;37m{s}█\x1b[K\x1b[0m"
        write_tty("\x1b[?2026h" + bar + "\x1b[?2026l")
        r, _, _ = select.select([tty_fd], [], [], 0.05)
        if not r:
            continue
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("ESC", "QUIT"):
                    return None
                if k == "ENTER":
                    return "".join(buf)
                if k == "BACKSPACE":
                    if buf:
                        buf.pop()
                elif len(k) == 1 and ord(k) >= 32:
                    buf.append(k)
    return None

# ── MODE 1: INTERACTIVE GRABBER HAND (`ff fx hand` / `ff grab`) ──
def run_hand_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    target_row = min(max(0, len(info_lines) - 1), max(0, int(fx_prefs.get("hand_target_row", min(2, max(0, len(info_lines) - 1))))))
    auto_mode = bool(fx_prefs.get("hand_auto", True))
    hand_state = "IDLE"
    hand_x = logo_w + 1
    grabbed_idx = -1
    grabbed_text = ""
    stolen_lines = {}
    crunch_particles = []
    shake_t = 0.0
    auto_timer = time.monotonic() + 0.6
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1

    def persist_hand():
        fx_prefs["hand_auto"] = auto_mode
        fx_prefs["hand_target_row"] = target_row
        save_fx_prefs()

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    persist_hand()
                    return None
                elif k == "TAB" and not clean_mode:
                    persist_hand()
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    persist_hand()
                    return "__SANDBOX__"
                elif k in ("UP", "k", "K", "w", "W"):
                    target_row = (target_row - 1) % max(1, len(info_lines))
                    auto_mode = False
                    persist_hand()
                elif k in ("DOWN", "j", "J", "s", "S"):
                    target_row = (target_row + 1) % max(1, len(info_lines))
                    auto_mode = False
                    persist_hand()
                elif k in (" ", "ENTER", "g", "G"):
                    if hand_state == "IDLE" and target_row not in stolen_lines:
                        hand_state = "REACHING"
                        grabbed_idx = target_row
                        hand_x = logo_w
                elif k in ("t", "T"):
                    if stolen_lines:
                        restore_i = sorted(stolen_lines.keys())[-1]
                        grabbed_idx = restore_i
                        grabbed_text = stolen_lines.pop(restore_i)
                        hand_x = max(4, logo_w // 2)
                        hand_state = "THROWING"
                elif k in ("a", "A"):
                    auto_mode = not auto_mode
                    auto_timer = t0 + 0.4
                    persist_hand()
                elif k in ("r", "R"):
                    stolen_lines.clear()
                    hand_state = "IDLE"
                    crunch_particles.clear()
                    auto_mode = True
                    persist_hand()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                line_idx = mr - body_top
                if 0 <= line_idx < len(info_lines):
                    target_row = line_idx
                if st == "M" and (btn & 3) == 0 and hand_state == "IDLE":
                    if target_row in stolen_lines:
                        grabbed_idx = target_row
                        grabbed_text = stolen_lines.pop(target_row)
                        hand_x = max(4, logo_w // 2)
                        hand_state = "THROWING"
                    else:
                        hand_state = "REACHING"
                        grabbed_idx = target_row
                        hand_x = logo_w
                        auto_mode = False
                        persist_hand()
                elif st == "M" and (btn & 3) == 2 and stolen_lines:
                    restore_i = sorted(stolen_lines.keys())[-1]
                    grabbed_idx = restore_i
                    grabbed_text = stolen_lines.pop(restore_i)
                    hand_x = max(4, logo_w // 2)
                    hand_state = "THROWING"

        if auto_mode and hand_state == "IDLE" and t0 >= auto_timer:
            avail = [i for i in range(len(info_lines)) if i not in stolen_lines and info_lines[i].strip()]
            if avail:
                target_row = random.choice(avail)
                grabbed_idx = target_row
                hand_x = logo_w
                hand_state = "REACHING"
            else:
                stolen_lines.clear()
                auto_timer = t0 + 1.0

        if hand_state == "REACHING":
            hand_x += 2.6
            if hand_x >= info_col + 2:
                hand_x = info_col + 2
                hand_state = "GRABBING"
                shake_t = t0 + 0.32
                grabbed_text = info_lines[grabbed_idx] if 0 <= grabbed_idx < len(info_lines) else ""
                stolen_lines[grabbed_idx] = grabbed_text
        elif hand_state == "GRABBING":
            if t0 >= shake_t:
                hand_state = "PULLING"
        elif hand_state == "PULLING":
            hand_x -= 2.4
            if hand_x <= max(4, logo_w // 2):
                hand_state = "CRUNCHING"
                hy = body_top + grabbed_idx
                for _ in range(22):
                    ch = random.choice(list(grabbed_text.strip() or "*#@%!"))
                    crunch_particles.append([float(max(4, logo_w // 2)), float(hy), random.uniform(-1.8, 2.2), random.uniform(-0.9, 0.9), ch, random.uniform(0.0, 1.0), 18])
                shake_t = t0 + 0.35
        elif hand_state == "CRUNCHING":
            if t0 >= shake_t:
                hand_state = "IDLE"
                auto_timer = t0 + 0.9
        elif hand_state == "THROWING":
            hand_x += 3.0
            if hand_x >= info_col:
                hand_state = "IDLE"
                auto_timer = t0 + 0.9

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH INTERACTIVE GRABBER HAND\x1b[0m  \x1b[2m|  Stolen Specs: \x1b[1;33m{len(stolen_lines)}/{len(info_lines)}\x1b[0m  \x1b[2m|  Auto: \x1b[1;32m{'ON' if auto_mode else 'OFF'}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)) + (0 if clean_mode else 2))
        for r in range(max_h):
            l_col = "\x1b[1;31m" if hand_state == "CRUNCHING" else None
            l_rendered = render_logo_row(r, tint_sgr=l_col)
            line_buf = (" " * logo_pad_left) + l_rendered + gap_spaces
            if r < len(info_lines):
                is_sel = (not clean_mode) and (r == target_row)
                ptr = "\x1b[1;33m▸\x1b[0m " if is_sel else "  "
                if r in stolen_lines:
                    if hand_state in ("GRABBING", "PULLING") and r == grabbed_idx:
                        pass
                    else:
                        ghost = "░" * min(28, max(8, len(info_lines[r])))
                        line_buf += f"{ptr}\x1b[2;31m[SNATCHED BY LOGO] {ghost}\x1b[0m"
                else:
                    line_buf += format_info_line(info_lines[r], cols - info_col - 4, is_sel, ptr, row_idx=r)
            out.append(line_buf + "\x1b[K\r\n")

        active_r = grabbed_idx if hand_state != "IDLE" else target_row
        hy = body_top + max(0, min(max_avail - 1, active_r))
        arm_start = max(4, logo_pad_left + logo_w - 2)
        hx = int(hand_x)
        if hand_state == "IDLE":
            out.append(f"\x1b[{hy};{arm_start}H\x1b[1;33m═══╣🖐\x1b[0m")
        else:
            if hand_state == "GRABBING":
                jitter_y = hy + random.choice([-1, 0, 1]) if random.random() < 0.5 else hy
                hy = max(body_top, min(rows - (1 if clean_mode else 3), jitter_y))
            arm_len = max(1, hx - arm_start)
            arm_str = "═" * (arm_len - 1) + "╬"
            claw = "🖐" if hand_state == "REACHING" else ("✊" if hand_state in ("GRABBING", "PULLING") else "💥")
            out.append(f"\x1b[{hy};{arm_start}H\x1b[1;33m{arm_str}{claw}\x1b[0m")
            if hand_state in ("GRABBING", "PULLING", "THROWING") and grabbed_text:
                yank_col = max(2, min(cols - 15, hx + 2))
                clipped = grabbed_text[:max(6, cols - yank_col - 2)]
                out.append(f"\x1b[{hy};{yank_col}H\x1b[48;2;180;30;60m\x1b[1;37m {clipped} \x1b[0m")

        next_p = []
        p_ymax = rows if clean_mode else (rows - 3)
        for p in crunch_particles:
            p[0] += p[2]; p[1] += p[3]; p[3] += 0.08; p[6] -= 1
            px, py = int(p[0]), int(p[1])
            if p[6] > 0 and 2 <= px < cols - 1 and body_top <= py <= p_ymax:
                r_c, g_c, b_c = hsv_to_rgb(p[5], 0.9, 1.0)
                out.append(f"\x1b[{py};{px}H{rgb_fg(r_c, g_c, b_c)}\x1b[1m{p[4]}\x1b[0m")
                next_p.append(p)
        crunch_particles = next_p

        footer = "\x1b[48;5;235m\x1b[1;36m [Click/Space]\x1b[0m\x1b[48;5;235m Grab  \x1b[1;33m[↑/↓]\x1b[0m\x1b[48;5;235m Aim  \x1b[1;32m[t]\x1b[0m\x1b[48;5;235m Throw  \x1b[1;35m[a]\x1b[0m\x1b[48;5;235m Auto  \x1b[1;37m[r]\x1b[0m\x1b[48;5;235m Reset  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;33m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        dt = time.monotonic() - t0
        if dt < 0.025:
            time.sleep(0.025 - dt)

# ── MODE 2: INTERACTIVE 3D EXTRUDED LOGO (`ff 3d` / `ff fx 3d`) ──
def run_3d_fx():
    clear_mode_screen()
    pts_raw = []
    min_c, max_c, min_r, max_r = logo_w, 0, logo_h, 0
    for r, row_cells in enumerate(logo_cells):
        for c, (ch, _sgr, c_rgb) in enumerate(row_cells):
            if ch != " ":
                pts_raw.append((c, r, ch, c_rgb or (90, 215, 245)))
                if c < min_c: min_c = c
                if c > max_c: max_c = c
                if r < min_r: min_r = r
                if r > max_r: max_r = r
    if not pts_raw:
        pts_raw = [(0, 0, "#", (90, 215, 245))]
        min_c = max_c = min_r = max_r = 0

    span_c = max(2.0, (max_c - min_c + 1) * 0.5)
    span_r = max(2.0, float(max_r - min_r + 1))
    mid_c = (min_c + max_c) / 2.0
    mid_r = (min_r + max_r) / 2.0
    norm_r = 10.0 / max(1.0, max(span_c * 0.5, span_r * 0.5))
    pts_2d = [((c - mid_c) * 0.5 * norm_r, (r - mid_r) * norm_r, ch, c_rgb) for c, r, ch, c_rgb in pts_raw]

    shader_names = ["True-Color 3D", "Voxel Depth (█▓▒░)", "Rainbow 3D Chrome", "Cyber Hologram", "Extruded ASCII", "Synced Theme 3D"]
    theme_acc = fx_prefs.get("theme_accent_rgb") or [90, 215, 245]
    theme_sec = fx_prefs.get("theme_secondary_rgb") or [160, 120, 255]
    if not (isinstance(theme_acc, list) and len(theme_acc) == 3):
        theme_acc = [90, 215, 245]
    if not (isinstance(theme_sec, list) and len(theme_sec) == 3):
        theme_sec = [160, 120, 255]
    yaw = float(fx_prefs.get("3d_yaw", 0.0))
    pitch = float(fx_prefs.get("3d_pitch", 0.15))
    auto_spin = bool(fx_prefs.get("3d_auto_spin", True))
    zoom = max(0.45, min(2.2, float(fx_prefs.get("3d_zoom", 1.05))))
    depth_layers = max(2, min(9, int(fx_prefs.get("3d_depth", 5))))
    shader_mode = int(fx_prefs.get("3d_shader", 0)) % len(shader_names)
    drag_last = None

    def persist_3d():
        fx_prefs["3d_yaw"] = round(yaw, 4)
        fx_prefs["3d_pitch"] = round(pitch, 4)
        fx_prefs["3d_auto_spin"] = auto_spin
        fx_prefs["3d_zoom"] = round(zoom, 3)
        fx_prefs["3d_depth"] = depth_layers
        fx_prefs["3d_shader"] = shader_mode
        save_fx_prefs()

    try:
      while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        max_avail = (rows - 1) if clean_mode else (rows - 4)
        box_w = min(max(30, cols - 26), max(34, logo_w + 10))
        box_h = min(max_avail, max(18, logo_h + 4))
        info_col = box_w + max(4, logo_pad_right + 1)
        gap_spaces = " " * max(2, logo_pad_right)

        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    persist_3d()
                    return None
                elif k == "TAB" and not clean_mode:
                    persist_3d()
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    persist_3d()
                    return "__SANDBOX__"
                elif k in ("LEFT", "a", "A", "h"):
                    yaw -= 0.14; auto_spin = False; persist_3d()
                elif k in ("RIGHT", "l"):
                    yaw += 0.14; auto_spin = False; persist_3d()
                elif k in ("UP", "w", "W", "k"):
                    pitch -= 0.12; auto_spin = False; persist_3d()
                elif k in ("DOWN", "j"):
                    pitch += 0.12; auto_spin = False; persist_3d()
                elif k == " ":
                    auto_spin = not auto_spin; persist_3d()
                elif k in ("+", "="):
                    zoom = min(2.2, zoom + 0.12); persist_3d()
                elif k in ("-", "_"):
                    zoom = max(0.45, zoom - 0.12); persist_3d()
                elif k in ("d", "D", "[", "]"):
                    depth_layers = 2 + ((depth_layers - 1) % 8); persist_3d()
                elif k in ("s", "S", "c", "C"):
                    shader_mode = (shader_mode + 1) % len(shader_names); persist_3d()
                elif k in ("r", "R"):
                    yaw, pitch, zoom, depth_layers, shader_mode, auto_spin = 0.0, 0.15, 1.05, 5, 0, True
                    persist_3d()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if btn == 64:
                    zoom = min(2.2, zoom + 0.1); persist_3d()
                elif btn == 65:
                    zoom = max(0.45, zoom - 0.1); persist_3d()
                elif (btn & 32) and drag_last is not None:
                    yaw += (mc - drag_last[0]) * 0.07
                    pitch += (mr - drag_last[1]) * 0.06
                    drag_last = (mc, mr)
                    auto_spin = False
                    persist_3d()
                elif st == "M" and (btn & 3) == 0:
                    drag_last = (mc, mr)
                elif st == "m":
                    drag_last = None

        if auto_spin:
            yaw += 0.065
            pitch = math.sin(t0 * 0.9) * 0.25

        cos_y, sin_y = math.cos(yaw), math.sin(yaw)
        cos_x, sin_x = math.cos(pitch), math.sin(pitch)
        zbuf = [[-999.0] * box_w for _ in range(box_h)]
        cbuf = [[" "] * box_w for _ in range(box_h)]
        colbuf = [[""] * box_w for _ in range(box_h)]

        half_w = box_w / 2.0
        half_h = box_h / 2.0
        fit_s = min((box_w - 4) / 46.0, (box_h - 3) / 23.0)
        shades = "·░▒▓█"

        for z_idx in range(depth_layers):
            z0 = (z_idx - (depth_layers - 1) / 2.0) * (3.2 / max(1, depth_layers - 1))
            is_front = (z_idx == depth_layers - 1)
            is_edge = (z_idx == 0 or is_front)
            for x0, y0, ch, (cr, cg, cb) in pts_2d:
                rx = x0 * cos_y + z0 * sin_y
                rz = -x0 * sin_y + z0 * cos_y
                ry = y0 * cos_x - rz * sin_x
                rz2 = y0 * sin_x + rz * cos_x
                fov = 34.0
                persp = (fov / max(8.0, fov - rz2)) * fit_s * zoom
                sx = int(round(half_w + rx * persp * 2.0))
                sy = int(round(half_h + ry * persp))
                if 0 <= sx < box_w and 0 <= sy < box_h and rz2 > zbuf[sy][sx]:
                    zbuf[sy][sx] = rz2
                    lum = max(0.0, min(1.0, (rz2 + 10.0) / 20.0))
                    if is_edge:
                        lum = min(1.0, lum + 0.18)
                    if shader_mode == 0:
                        lit = 0.42 + 0.68 * lum
                        cbuf[sy][sx] = ch if is_edge else ("▓" if lum > 0.55 else "▒")
                        colbuf[sy][sx] = rgb_fg(min(255, cr * lit), min(255, cg * lit), min(255, cb * lit))
                    elif shader_mode == 1:
                        s_ch = shades[min(len(shades) - 1, int(lum * len(shades)))]
                        cbuf[sy][sx] = s_ch
                        colbuf[sy][sx] = rgb_fg(40 + 180 * lum, 140 + 115 * lum, 200 + 55 * lum)
                    elif shader_mode == 2:
                        s_ch = shades[min(len(shades) - 1, int(lum * len(shades)))]
                        hue = (t0 * 0.25 + (sx + sy) * 0.03) % 1.0
                        r_c, g_c, b_c = hsv_to_rgb(hue, 0.85, 0.35 + 0.65 * lum)
                        cbuf[sy][sx] = s_ch
                        colbuf[sy][sx] = rgb_fg(r_c, g_c, b_c)
                    elif shader_mode == 3:
                        scan = 1.0 if (sy + int(t0 * 15)) % 3 != 0 else 0.55
                        cbuf[sy][sx] = "▓" if is_edge else "░"
                        colbuf[sy][sx] = rgb_fg(20 * scan, 255 * lum * scan, 180 * lum * scan)
                    elif shader_mode == 4:
                        cbuf[sy][sx] = ch if is_edge else "▒"
                        colbuf[sy][sx] = rgb_fg(70 + 185 * lum, 170 + 85 * lum, 255)
                    else:
                        t_mix = max(0.0, min(1.0, (sy / max(1.0, float(box_h - 1))) * 0.65 + (1.0 - lum) * 0.35))
                        tr = theme_acc[0] * (1.0 - t_mix) + theme_sec[0] * t_mix
                        tg = theme_acc[1] * (1.0 - t_mix) + theme_sec[1] * t_mix
                        tb = theme_acc[2] * (1.0 - t_mix) + theme_sec[2] * t_mix
                        lit = 0.45 + 0.65 * lum
                        cbuf[sy][sx] = ch if is_edge else ("▓" if lum > 0.5 else "░")
                        colbuf[sy][sx] = rgb_fg(min(255, tr * lit), min(255, tg * lit), min(255, tb * lit))

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH 3D EXTRUDED LOGO ENGINE\x1b[0m  \x1b[2m|  Shader: \x1b[1;33m{shader_names[shader_mode]}\x1b[0m  \x1b[2m|  Depth: \x1b[1;32m{depth_layers}x\x1b[0m  \x1b[2m|  Zoom: \x1b[1;37m{zoom:.2f}x\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 94)) + "\x1b[0m\x1b[K\r\n")

        total_rows = min(max_avail, max(box_h, len(info_lines)))
        for r in range(total_rows):
            row_chars = []
            if r < box_h:
                for c in range(box_w):
                    if cbuf[r][c] != " ":
                        row_chars.append(f"{colbuf[r][c]}{cbuf[r][c]}\x1b[0m")
                    else:
                        row_chars.append(" ")
            else:
                row_chars.append(" " * box_w)
            line_str = " " + "".join(row_chars) + gap_spaces
            if r < len(info_lines):
                line_str += format_info_line(info_lines[r], cols - info_col - 2, row_idx=r)
            out.append(line_str + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;36m [Drag/Arrows]\x1b[0m\x1b[48;5;235m Spin  \x1b[1;33m[+/-]\x1b[0m\x1b[48;5;235m Zoom  \x1b[1;32m[c]\x1b[0m\x1b[48;5;235m Shader  \x1b[1;35m[d]\x1b[0m\x1b[48;5;235m Depth  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;33m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_rows, rows, footer)
        dt = time.monotonic() - t0
        if dt < 0.022:
            time.sleep(0.022 - dt)
    finally:
        persist_3d()

# ── MODE 3: CHOMP / PAC-MAN EATING YOUR OUTPUT (`ff chomp` / `ff fx chomp`) ──
def run_chomp_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
    eaten = [set() for _ in range(len(info_lines))]
    pac_row = min(max(0, len(info_lines) - 1), max(0, int(fx_prefs.get("chomp_row", min(2, max(0, len(info_lines) - 1))))))
    pac_x = float(logo_pad_left + logo_w + 1)
    bytes_eaten = 0
    crumbs = []

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("UP", "w", "W", "k"):
                    pac_row = (pac_row - 1) % max(1, len(info_lines))
                    pac_x = float(info_col)
                    fx_prefs["chomp_row"] = pac_row; save_fx_prefs()
                elif k in ("DOWN", "s", "S", "j"):
                    pac_row = (pac_row + 1) % max(1, len(info_lines))
                    pac_x = float(info_col)
                    fx_prefs["chomp_row"] = pac_row; save_fx_prefs()
                elif k in ("r", "R"):
                    eaten = [set() for _ in range(len(info_lines))]
                    bytes_eaten = 0
                    pac_x = float(logo_w + 1)
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and 0 <= mr - body_top < len(info_lines):
                    pac_row = mr - body_top
                    pac_x = float(info_col)
                    fx_prefs["chomp_row"] = pac_row; save_fx_prefs()

        pac_x += 1.15
        rel_c = int(pac_x) - info_col
        if 0 <= pac_row < len(info_lines):
            line_len = len(info_lines[pac_row])
            for c_idx in range(max(0, rel_c - 1), min(line_len, rel_c + 1)):
                if c_idx not in eaten[pac_row] and info_lines[pac_row][c_idx] != " ":
                    eaten[pac_row].add(c_idx)
                    bytes_eaten += 1
                    crumbs.append([float(info_col + c_idx), float(body_top + pac_row), random.uniform(-0.8, -0.2), random.uniform(-0.5, 0.5), 12])
            if rel_c > line_len + 4:
                uneaten_rows = [i for i in range(len(info_lines)) if len(eaten[i]) < len(info_lines[i].replace(" ", ""))]
                if uneaten_rows:
                    pac_row = uneaten_rows[0]
                    pac_x = float(logo_w + 1)
                else:
                    eaten = [set() for _ in range(len(info_lines))]
                    pac_row = 0
                    pac_x = float(logo_w + 1)

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;33mFASTFETCH LOGO CHOMPER\x1b[0m  \x1b[2m|  Hardware Specs Eaten: \x1b[1;32m{bytes_eaten} B\x1b[0m  \x1b[2m|  Target Line: \x1b[1;36m#{pac_row + 1}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[33m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)))
        for r in range(max_h):
            row_buf = (" " * logo_pad_left) + render_logo_row(r) + gap_spaces
            if r < len(info_lines):
                chars = []
                row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
                for idx, ch in enumerate(info_lines[r][:max(10, cols - info_col - 2)]):
                    if idx in eaten[r]:
                        chars.append("\x1b[2;33m·\x1b[0m" if idx % 3 == 0 else " ")
                    else:
                        sc = row_c[idx][1] if idx < len(row_c) and row_c[idx][1] else "\x1b[1;37m"
                        chars.append(f"{sc}{ch}\x1b[0m")
                row_buf += "".join(chars)
            out.append(row_buf + "\x1b[K\r\n")

        mouth_open = (int(t0 * 14) % 2 == 0)
        pac_sprite = "\x1b[1;33mᗧ\x1b[0m" if mouth_open else "\x1b[1;33m●\x1b[0m"
        py = body_top + pac_row
        px = max(2, min(cols - 3, int(pac_x)))
        y_max = rows if clean_mode else (rows - 1)
        if body_top <= py <= y_max:
            out.append(f"\x1b[{py};{px}H{pac_sprite}")

        next_c = []
        for cr in crumbs:
            cr[0] += cr[2]; cr[1] += cr[3]; cr[4] -= 1
            if cr[4] > 0 and 2 <= int(cr[0]) < cols - 1 and body_top <= int(cr[1]) <= y_max:
                out.append(f"\x1b[{int(cr[1])};{int(cr[0])}H\x1b[1;33m*\x1b[0m")
                next_c.append(cr)
        crumbs = next_c

        footer = "\x1b[48;5;235m\x1b[1;33m [↑/↓/Click]\x1b[0m\x1b[48;5;235m Steer  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Respawn  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        time.sleep(0.025)

# ── MODE 4: LOGO LASER CANNON (`ff laser` / `ff fx laser`) ──
def run_laser_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
    aim_row = min(max(0, len(info_lines) - 1), max(0, int(fx_prefs.get("laser_row", min(2, max(0, len(info_lines) - 1))))))
    firing = bool(fx_prefs.get("laser_firing", True))
    heat_map = {}
    sparks = []

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    fx_prefs["laser_row"] = aim_row
                    fx_prefs["laser_firing"] = firing
                    save_fx_prefs()
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("UP", "w", "W", "k"):
                    aim_row = (aim_row - 1) % max(1, len(info_lines))
                    fx_prefs["laser_row"] = aim_row; save_fx_prefs()
                elif k in ("DOWN", "s", "S", "j"):
                    aim_row = (aim_row + 1) % max(1, len(info_lines))
                    fx_prefs["laser_row"] = aim_row; save_fx_prefs()
                elif k == " ":
                    firing = not firing
                    fx_prefs["laser_firing"] = firing; save_fx_prefs()
                elif k in ("r", "R"):
                    heat_map.clear()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if btn == 64:
                    aim_row = (aim_row - 1) % max(1, len(info_lines))
                    fx_prefs["laser_row"] = aim_row; save_fx_prefs()
                elif btn == 65:
                    aim_row = (aim_row + 1) % max(1, len(info_lines))
                    fx_prefs["laser_row"] = aim_row; save_fx_prefs()
                elif 0 <= mr - body_top < len(info_lines):
                    aim_row = mr - body_top
                    fx_prefs["laser_row"] = aim_row
                if st == "M" and (btn & 3) == 0 and btn not in (64, 65):
                    firing = True
                    fx_prefs["laser_firing"] = True; save_fx_prefs()

        if firing and 0 <= aim_row < len(info_lines):
            line = info_lines[aim_row]
            hit_c = len(line)
            for idx, ch in enumerate(line):
                if ch != " " and heat_map.get((aim_row, idx), 0.0) < 1.5:
                    hit_c = idx
                    heat_map[(aim_row, idx)] = heat_map.get((aim_row, idx), 0.0) + 0.38
                    break
            beam_end_x = min(cols - 2, info_col + hit_c)
            for _ in range(4):
                sparks.append([float(beam_end_x), float(body_top + aim_row), random.uniform(-1.5, 1.5), random.uniform(-0.8, 0.8), random.choice(["*", "+", "·", "×"]), 10])
        else:
            beam_end_x = logo_w // 2

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;31mFASTFETCH LOGO LASER CANNON\x1b[0m  \x1b[2m|  Laser: \x1b[1;33m{'FIRING' if firing else 'STANDBY'}\x1b[0m  \x1b[2m|  Target Row: \x1b[1;36m#{aim_row + 1}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[31m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)))
        for r in range(max_h):
            row_buf = (" " * logo_pad_left) + render_logo_row(r) + gap_spaces
            if r < len(info_lines):
                chars = []
                row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
                for idx, ch in enumerate(info_lines[r][:max(10, cols - info_col - 2)]):
                    h = heat_map.get((r, idx), 0.0)
                    if h >= 1.5:
                        chars.append("\x1b[2;31m░\x1b[0m" if ch != " " else " ")
                    elif h > 0.8:
                        chars.append(f"\x1b[1;37;41m{ch}\x1b[0m")
                    elif h > 0.2:
                        chars.append(f"\x1b[1;33m{ch}\x1b[0m")
                    else:
                        sc = row_c[idx][1] if idx < len(row_c) and row_c[idx][1] else "\x1b[1;37m"
                        chars.append(f"{sc}{ch}\x1b[0m")
                row_buf += "".join(chars)
            out.append(row_buf + "\x1b[K\r\n")

        origin_x = max(4, logo_pad_left + logo_w // 2 + 1)
        target_y = body_top + aim_row
        y_max = rows if clean_mode else (rows - 1)
        if firing and body_top <= target_y <= y_max and beam_end_x > origin_x:
            beam_len = beam_end_x - origin_x
            core_ch = "═" if int(t0 * 30) % 2 == 0 else "━"
            out.append(f"\x1b[{target_y};{origin_x}H\x1b[1;37;41m◉\x1b[0m\x1b[1;31m{core_ch * max(0, beam_len - 1)}\x1b[1;33m✸\x1b[0m")

        next_s = []
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[3] += 0.07; sp[5] -= 1
            if sp[5] > 0 and 2 <= int(sp[0]) < cols - 1 and body_top <= int(sp[1]) <= y_max:
                col_s = "\x1b[1;33m" if sp[5] > 5 else "\x1b[1;31m"
                out.append(f"\x1b[{int(sp[1])};{int(sp[0])}H{col_s}{sp[4]}\x1b[0m")
                next_s.append(sp)
        sparks = next_s

        footer = "\x1b[48;5;235m\x1b[1;31m [Hover/↑/↓]\x1b[0m\x1b[48;5;235m Aim  \x1b[1;33m[Click/Space]\x1b[0m\x1b[48;5;235m Fire  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Repair  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;37m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        time.sleep(0.025)

# ── MODE 5: 2D RIGID-BODY / PARTICLE GRAVITY PHYSICS (`ff gravity` / `ff fx gravity`) ──
def run_gravity_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    info_col = logo_pad_left + logo_w + max(2, logo_pad_right) + 1
    particles = []
    # Each particle: [x, y, vx, vy, ch, col, home_x, home_y, delay, settled]
    for r, line in enumerate(logo_grid):
        r_cells = logo_cells[r] if r < len(logo_cells) else []
        for c, ch in enumerate(line):
            if ch != " ":
                pcol = r_cells[c][1] if c < len(r_cells) and r_cells[c][1] else logo_c1_ansi
                hx = float(logo_pad_left + 1 + c)
                hy = float(body_top + r)
                particles.append([hx, hy, 0.0, 0.0, ch, pcol, hx, hy, (logo_h - r) * 0.025 + random.uniform(0.0, 0.15), False])
    for r, line in enumerate(info_lines):
        row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
        for c, ch in enumerate(line[:max(10, cols - info_col - 2)]):
            if ch != " ":
                col = row_c[c][1] if c < len(row_c) and row_c[c][1] else (key_c_ansi if c < line.find(":") + 1 else "\x1b[1;37m")
                particles.append([float(info_col + c), float(body_top + r), 0.0, 0.0, ch, col, float(info_col + c), float(body_top + r), (len(info_lines) - r) * 0.03 + random.uniform(0.02, 0.25), False])

    start_t = time.monotonic()
    rewinding = False
    grav_dir = float(fx_prefs.get("grav_dir", 1.0))  # 1.0 = down, -1.0 = ceiling, 0.0 = zero-G
    if grav_dir not in (-1.0, 0.0, 1.0):
        grav_dir = 1.0

    def blast(bx, by):
        nonlocal rewinding
        rewinding = False
        for p in particles:
            dx = p[0] - bx
            dy = (p[1] - by) * 1.8
            dist = max(1.1, math.hypot(dx, dy))
            force = min(4.8, 24.0 / dist)
            p[2] += (dx / dist) * force + random.uniform(-0.8, 0.8)
            p[3] += (dy / dist) * force - random.uniform(0.9, 2.4) * grav_dir
            p[8] = 0.0
            p[9] = False

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        floor_y = rows if clean_mode else (rows - 2)
        ceil_y = body_top
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k == " ":
                    blast(cols / 2.0, float(floor_y - 2))
                elif k in ("g", "G"):
                    grav_dir = -1.0 if grav_dir == 1.0 else (0.0 if grav_dir == -1.0 else 1.0)
                    fx_prefs["grav_dir"] = grav_dir; save_fx_prefs()
                    rewinding = False
                    for p in particles:
                        p[9] = False
                        p[3] += grav_dir * 0.4 + random.uniform(-0.4, 0.4)
                elif k in ("r", "R"):
                    rewinding = not rewinding
                    if not rewinding:
                        start_t = time.monotonic()
                        for p in particles:
                            p[9] = False
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and (btn & 3) == 0:
                    blast(float(mc), float(mr))

        elapsed = t0 - start_t
        grid = {}
        occupied = set()

        if rewinding:
            for p in particles:
                dx = p[6] - p[0]
                dy = p[7] - p[1]
                if abs(dx) < 0.45 and abs(dy) < 0.45:
                    p[0], p[1] = p[6], p[7]
                    p[2], p[3] = 0.0, 0.0
                else:
                    p[0] += dx * 0.26
                    p[1] += dy * 0.26
                    p[2] *= 0.4; p[3] *= 0.4
                gx, gy = int(round(p[0])), int(round(p[1]))
                if 1 <= gx < cols and ceil_y <= gy <= floor_y:
                    grid[(gx, gy)] = (p[5], p[4])
        else:
            # First reserve positions of particles still waiting on their crumble delay
            for p in particles:
                if elapsed < p[8]:
                    gx, gy = int(round(p[0])), int(round(p[1]))
                    occupied.add((gx, gy))
                    grid[(gx, gy)] = (p[5], p[4])

            # Process active particles from bottom-to-top (or top-to-bottom if inverted gravity)
            # so falling characters collide with and stack on top of characters below them!
            active_ps = [p for p in particles if elapsed >= p[8]]
            active_ps.sort(key=lambda item: -item[1] if grav_dir >= 0 else item[1])

            for p in active_ps:
                p[3] += 0.14 * grav_dir
                if grav_dir == 0.0:
                    p[2] *= 0.98; p[3] *= 0.98
                nx = p[0] + p[2]
                ny = p[1] + p[3]
                if nx < 1.0:
                    nx = 1.0; p[2] = -p[2] * 0.65
                elif nx >= cols - 2:
                    nx = float(cols - 2); p[2] = -p[2] * 0.65
                if ny < ceil_y:
                    ny = float(ceil_y); p[3] = -p[3] * 0.45; p[2] *= 0.8
                elif ny > floor_y:
                    ny = float(floor_y); p[3] = -p[3] * 0.45; p[2] *= 0.8

                gx = max(1, min(cols - 2, int(round(nx))))
                gy = max(ceil_y, min(floor_y, int(round(ny))))

                # Particle-to-particle collision & sand-pile stacking
                if (gx, gy) in occupied:
                    step_y = 1 if grav_dir >= 0 else -1
                    prev_gx = max(1, min(cols - 2, int(round(p[0]))))
                    prev_gy = max(ceil_y, min(floor_y, int(round(p[1]))))
                    # Try diagonal slide (left or right) like real falling debris
                    dirs = [-1, 1] if ((gx + gy) % 2 == 0) else [1, -1]
                    placed = False
                    for d_x in dirs:
                        cand_x = max(1, min(cols - 2, prev_gx + d_x))
                        cand_y = max(ceil_y, min(floor_y, prev_gy + step_y))
                        if (cand_x, cand_y) not in occupied:
                            gx, gy = cand_x, cand_y
                            nx, ny = float(gx), float(gy)
                            p[2] = d_x * 0.25
                            p[3] *= 0.3
                            placed = True
                            break
                    if not placed:
                        # Rest directly on top of the blocking text character
                        if (prev_gx, prev_gy) not in occupied:
                            gx, gy = prev_gx, prev_gy
                        else:
                            # Search nearest unoccupied cell above/around
                            for lift in range(1, rows):
                                test_y = gy - step_y * lift
                                if ceil_y <= test_y <= floor_y and (gx, test_y) not in occupied:
                                    gy = test_y
                                    break
                                found_side = False
                                for dx_s in (-1, 1, -2, 2):
                                    tx = max(1, min(cols - 2, gx + dx_s))
                                    ty = max(ceil_y, min(floor_y, gy - step_y * (lift - 1)))
                                    if (tx, ty) not in occupied:
                                        gx, gy = tx, ty
                                        found_side = True
                                        break
                                if found_side:
                                    break
                        nx, ny = float(gx), float(gy)
                        p[3] = -p[3] * 0.25 if abs(p[3]) > 0.5 else 0.0
                        p[2] *= 0.6

                p[0], p[1] = nx, ny
                occupied.add((gx, gy))
                grid[(gx, gy)] = (p[5], p[4])

        g_lbl = "MAGNET REWIND" if rewinding else ("FLOOR COLLISION" if grav_dir > 0 else ("CEILING GRAVITY" if grav_dir < 0 else "ZERO-G FLOAT"))
        out = ["\x1b[?2026h\x1b[2J\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;35mFASTFETCH 2D RIGID-BODY TEXT PHYSICS\x1b[0m  \x1b[2m|  Letters: \x1b[1;33m{len(particles)}\x1b[0m  \x1b[2m|  Mode: \x1b[1;32m{g_lbl}\x1b[0m\r\n")
            out.append("\x1b[35m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\r\n")
        for (gx, gy), (col, ch) in grid.items():
            out.append(f"\x1b[{gy};{gx}H{col}{ch}\x1b[0m")
        if not clean_mode:
            out.append(f"\x1b[{rows};1H\x1b[48;5;235m\x1b[1;33m [Click/Space]\x1b[0m\x1b[48;5;235m Blast  \x1b[1;36m[g]\x1b[0m\x1b[48;5;235m Gravity  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Rewind  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit\x1b[K\x1b[0m")
        out.append("\x1b[?2026l")
        write_tty("".join(out))
        time.sleep(0.024)

# ── MODE 5B: BLACK HOLE VORTEX (`ff vortex` / `ff fx vortex`) ──
def run_vortex_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    info_col = logo_pad_left + logo_w + max(2, logo_pad_right) + 1
    pts = []
    for r, line in enumerate(logo_grid):
        r_cells = logo_cells[r] if r < len(logo_cells) else []
        for c, ch in enumerate(line):
            if ch != " ":
                pcol = r_cells[c][1] if c < len(r_cells) and r_cells[c][1] else logo_c1_ansi
                hx = float(logo_pad_left + 1 + c)
                hy = float(body_top + r)
                pts.append([hx, hy, ch, pcol, hx, hy])
    for r, line in enumerate(info_lines):
        row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
        for c, ch in enumerate(line[:max(10, cols - info_col - 2)]):
            if ch != " ":
                pcol = row_c[c][1] if c < len(row_c) and row_c[c][1] else (key_c_ansi if c < line.find(":") + 1 else "\x1b[1;37m")
                pts.append([float(info_col + c), float(body_top + r), ch, pcol, float(info_col + c), float(body_top + r)])

    cx = cols * max(0.05, min(0.95, float(fx_prefs.get("vortex_cx_rel", 0.5))))
    cy = rows * max(0.15, min(0.9, float(fx_prefs.get("vortex_cy_rel", 0.5))))
    rewinding = False
    repel = bool(fx_prefs.get("vortex_repel", False))

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        y_max = rows if clean_mode else (rows - 2)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    fx_prefs["vortex_cx_rel"] = round(cx / max(1, cols), 3)
                    fx_prefs["vortex_cy_rel"] = round(cy / max(1, rows), 3)
                    save_fx_prefs()
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("r", "R"):
                    rewinding = not rewinding
                    if not rewinding:
                        cx, cy = cols / 2.0, rows / 2.0
                        fx_prefs["vortex_cx_rel"] = 0.5; fx_prefs["vortex_cy_rel"] = 0.5; save_fx_prefs()
                elif k == " ":
                    repel = not repel
                    fx_prefs["vortex_repel"] = repel; save_fx_prefs()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                cx, cy = float(mc), float(max(body_top + 1, min(y_max, mr)))
                if st == "M" and (btn & 3) == 0:
                    rewinding = False
                    fx_prefs["vortex_cx_rel"] = round(cx / max(1, cols), 3)
                    fx_prefs["vortex_cy_rel"] = round(cy / max(1, rows), 3)
                    save_fx_prefs()

        grid = {}
        for p in pts:
            if rewinding:
                p[0] += (p[4] - p[0]) * 0.22
                p[1] += (p[5] - p[1]) * 0.22
            else:
                dx = p[0] - cx
                dy = (p[1] - cy) * 2.0
                dist = max(1.5, math.hypot(dx, dy))
                ang = math.atan2(dy, dx) + (0.18 / math.sqrt(dist * 0.25))
                rad = dist + (0.45 if repel else -0.18)
                rad = max(2.2, min(float(cols * 0.55), rad))
                p[0] = cx + math.cos(ang) * rad
                p[1] = cy + (math.sin(ang) * rad) * 0.5
            gx, gy = int(round(p[0])), int(round(p[1]))
            if 1 <= gx < cols - 1 and body_top <= gy <= y_max:
                if rewinding and abs(p[0] - p[4]) < 4.0 and abs(p[1] - p[5]) < 2.0:
                    grid[(gx, gy)] = (p[3], p[2])
                else:
                    hue = (math.atan2(gy - cy, gx - cx) / (2 * math.pi) + t0 * 0.3) % 1.0
                    rc, gc, bc = hsv_to_rgb(hue, 0.85, 1.0)
                    grid[(gx, gy)] = (rgb_fg(rc, gc, bc), p[2])

        out = ["\x1b[?2026h\x1b[2J\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH BLACK HOLE SINGULARITY VORTEX\x1b[0m  \x1b[2m|  Core: ({int(cx)}, {int(cy)})  |  Mode: \x1b[1;33m{'REWIND' if rewinding else ('SUPERNOVA' if repel else 'ACCRETION DISK')}\x1b[0m\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\r\n")
        for (gx, gy), (col, ch) in grid.items():
            out.append(f"\x1b[{gy};{gx}H{col}{ch}\x1b[0m")
        if body_top <= int(cy) <= y_max and 2 <= int(cx) < cols - 2:
            out.append(f"\x1b[{int(cy)};{int(cx)}H\x1b[1;37;45m◎\x1b[0m")
        if not clean_mode:
            out.append(f"\x1b[{rows};1H\x1b[48;5;235m\x1b[1;36m [Click/Move]\x1b[0m\x1b[48;5;235m Core  \x1b[1;33m[Space]\x1b[0m\x1b[48;5;235m Supernova  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Restore  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit\x1b[K\x1b[0m")
        out.append("\x1b[?2026l")
        write_tty("".join(out))
        time.sleep(0.025)

# ── MODE 5C: LOGO FIREWORKS SHOW (`ff fireworks` / `ff fx fireworks`) ──
def run_fireworks_fx():
    clear_mode_screen()
    cols, rows = get_term_size()
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
    rockets = []
    sparks = []
    next_launch = time.monotonic()

    def spawn_burst(bx, by):
        hue = random.random()
        chars = ["*", "✦", "✧", "+", "·", "•"]
        for i in range(36):
            ang = (i / 36.0) * 2.0 * math.pi + random.uniform(-0.1, 0.1)
            spd = random.uniform(0.6, 2.2)
            sparks.append([float(bx), float(by), math.cos(ang) * spd, math.sin(ang) * spd * 0.55, random.choice(chars), (hue + random.uniform(-0.08, 0.08)) % 1.0, random.randint(16, 28)])

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k == " ":
                    spawn_burst(random.randint(8, cols - 8), random.randint(body_top + 2, max(body_top + 3, rows - 8)))
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M":
                    spawn_burst(mc, max(body_top + 1, min(rows - 2, mr)))

        if t0 >= next_launch:
            next_launch = t0 + random.uniform(0.35, 0.75)
            rockets.append([float(random.randint(4, max(6, logo_w))), float(body_top + logo_h // 2), random.uniform(0.5, 2.2), random.uniform(-0.9, -0.35), random.random(), random.randint(10, 22)])

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;33mFASTFETCH 24-BIT LOGO FIREWORKS\x1b[0m  \x1b[2m|  Active Sparks: \x1b[1;36m{len(sparks)}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[33m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)))
        for r in range(max_h):
            line_buf = (" " * logo_pad_left) + render_logo_row(r) + gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2, row_idx=r)
            out.append(line_buf + "\x1b[K\r\n")

        y_max = rows if clean_mode else (rows - 1)
        next_r = []
        for rk in rockets:
            rk[0] += rk[2]; rk[1] += rk[3]; rk[3] += 0.035; rk[5] -= 1
            if rk[5] <= 0 or rk[1] <= body_top + 1:
                spawn_burst(rk[0], max(float(body_top + 1), rk[1]))
            else:
                rx_i, ry_i = int(rk[0]), int(rk[1])
                if 2 <= rx_i < cols - 1 and body_top <= ry_i <= y_max:
                    out.append(f"\x1b[{ry_i};{rx_i}H\x1b[1;33m▲\x1b[0m")
                next_r.append(rk)
        rockets = next_r

        next_sp = []
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[3] += 0.04; sp[2] *= 0.96; sp[6] -= 1
            sx_i, sy_i = int(sp[0]), int(sp[1])
            if sp[6] > 0 and 2 <= sx_i < cols - 1 and body_top <= sy_i <= y_max:
                rc, gc, bc = hsv_to_rgb(sp[5], 0.85, min(1.0, sp[6] / 14.0))
                out.append(f"\x1b[{sy_i};{sx_i}H{rgb_fg(rc, gc, bc)}\x1b[1m{sp[4]}\x1b[0m")
                next_sp.append(sp)
        sparks = next_sp

        footer = "\x1b[48;5;235m\x1b[1;33m [Click/Space]\x1b[0m\x1b[48;5;235m Launch Burst  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q/Esc]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        time.sleep(0.025)

# ── MODE 5D: LIVE SYSTEM TELEMETRY PULSE (`ff pulse` / `ff fx pulse`) ──
def read_pulse_metrics(prev_stat):
    cpu_pct = 0.0
    cur_stat = prev_stat
    try:
        with open("/proc/stat", "r", encoding="utf-8", errors="ignore") as f:
            parts = f.readline().split()
            if parts and parts[0] == "cpu":
                vals = [int(x) for x in parts[1:8]]
                tot = sum(vals)
                idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
                if prev_stat is not None:
                    dt = max(1, tot - prev_stat[0])
                    di = max(0, idle - prev_stat[1])
                    cpu_pct = max(0.0, min(100.0, (1.0 - di / float(dt)) * 100.0))
                cur_stat = (tot, idle)
    except Exception:
        pass
    mem_pct, mem_used, mem_tot = 0.0, 0.0, 0.0
    try:
        info = {}
        with open("/proc/meminfo", "r", encoding="utf-8", errors="ignore") as f:
            for line in f:
                if ":" in line:
                    k, v = line.split(":", 1)
                    num = v.strip().split()[0]
                    if num.isdigit():
                        info[k] = int(num)
        mtot = info.get("MemTotal", 0)
        mavail = info.get("MemAvailable", info.get("MemFree", 0) + info.get("Buffers", 0) + info.get("Cached", 0))
        if mtot > 0:
            mused = max(0, mtot - mavail)
            mem_pct = (mused / float(mtot)) * 100.0
            mem_used = mused / 1048576.0
            mem_tot = mtot / 1048576.0
    except Exception:
        pass
    load_s = "0.00 0.00 0.00"
    try:
        l1, l5, l15 = os.getloadavg()
        load_s = f"{l1:.2f} {l5:.2f} {l15:.2f}"
    except Exception:
        pass
    return cpu_pct, mem_pct, mem_used, mem_tot, load_s, cur_stat

def run_pulse_fx():
    clear_mode_screen()
    style_names = ["Spectrum Bars", "Neon Pulse Logo", "Compact Meters"]
    style_mode = int(fx_prefs.get("pulse_style", 0)) % len(style_names)
    prev_stat = None
    cpu_pct, mem_pct, mem_used, mem_tot, load_s, prev_stat = read_pulse_metrics(prev_stat)
    cpu_hist = [cpu_pct] * 20
    last_sample = 0.0
    sparks = "▁▂▃▄▅▆▇█"

    def make_bar(pct, width):
        w = max(8, width)
        fill = int(round((max(0.0, min(100.0, pct)) / 100.0) * w))
        parts = []
        for idx in range(w):
            ratio = idx / float(max(1, w - 1))
            if idx < fill:
                hue = max(0.0, min(0.36, 0.36 * (1.0 - ratio)))
                rc, gc, bc = hsv_to_rgb(hue, 0.9, 1.0)
                parts.append(f"{rgb_fg(rc, gc, bc)}█")
            else:
                parts.append("\x1b[38;2;55;60;72m░")
        return "".join(parts) + "\x1b[0m"

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("a", "A", "m", "M", " "):
                    style_mode = (style_mode + 1) % len(style_names)
                    fx_prefs["pulse_style"] = style_mode; save_fx_prefs()
                elif k in ("r", "R"):
                    cpu_hist = [0.0] * 20
                    last_sample = 0.0

        if t0 - last_sample >= 0.25:
            last_sample = t0
            cpu_pct, mem_pct, mem_used, mem_tot, load_s, prev_stat = read_pulse_metrics(prev_stat)
            cpu_hist = (cpu_hist + [cpu_pct])[-24:]

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;32mFASTFETCH LIVE PULSE MONITOR\x1b[0m  \x1b[2m|  Style: \x1b[1;36m{style_names[style_mode]}\x1b[0m  \x1b[2m|  CPU: \x1b[1;33m{cpu_pct:4.1f}%\x1b[0m  \x1b[2m|  RAM: \x1b[1;35m{mem_pct:4.1f}%\x1b[0m\x1b[K\r\n")
            out.append("\x1b[32m" + ("─" * min(cols - 1, 94)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        extra_rows = 2 if style_mode == 2 else 3
        body_h = min(max(1, max_avail - extra_rows), max(logo_h, len(info_lines)))
        pulse_hue = (max(0.0, 0.55 - (cpu_pct / 100.0) * 0.45) + math.sin(t0 * 3.0) * 0.04) % 1.0
        pr, pg, pb = hsv_to_rgb(pulse_hue, 0.85, 0.95)
        pulse_sgr = f"\x1b[1m{rgb_fg(pr, pg, pb)}" if style_mode == 1 else None

        for r in range(body_h):
            line_buf = (" " * logo_pad_left) + render_logo_row(r, tint_sgr=pulse_sgr) + gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2, row_idx=r)
            out.append(line_buf + "\x1b[K\r\n")

        sp_str = "".join(sparks[min(7, max(0, int((v / 100.0) * 7.9)))] for v in cpu_hist[-20:])
        bar_w = min(28, max(10, cols - 48))
        if style_mode == 2:
            out.append(f"  \x1b[1;36mCPU\x1b[0m {cpu_pct:4.1f}% {make_bar(cpu_pct, min(16, bar_w))}  \x1b[1;35mRAM\x1b[0m {mem_used:.1f}/{mem_tot:.1f}G ({mem_pct:4.1f}%)  \x1b[1;33mLoad\x1b[0m {load_s}\x1b[K\r\n")
            out.append(f"  \x1b[2mHistory:\x1b[0m \x1b[1;32m{sp_str}\x1b[0m\x1b[K\r\n")
        else:
            out.append("  \x1b[2m" + ("─" * min(cols - 6, 66)) + "\x1b[0m\x1b[K\r\n")
            out.append(f"  \x1b[1;36mCPU \x1b[0m {make_bar(cpu_pct, bar_w)} \x1b[1;33m{cpu_pct:5.1f}%\x1b[0m  \x1b[1;32m{sp_str}\x1b[0m\x1b[K\r\n")
            out.append(f"  \x1b[1;35mRAM \x1b[0m {make_bar(mem_pct, bar_w)} \x1b[1;37m{mem_used:4.1f}/{mem_tot:.1f}G\x1b[0m  \x1b[2mLoad:\x1b[0m \x1b[1;36m{load_s}\x1b[0m\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;32m [a/Space]\x1b[0m\x1b[48;5;235m Style  \x1b[1;33m[r]\x1b[0m\x1b[48;5;235m Reset  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q/Esc]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, body_h + extra_rows, rows, footer)
        time.sleep(0.05)

# ── MODE 6: MULTI-SHADER ENGINE (MATRIX / RAINBOW / GLITCH / WAVE / FIRE) ──
def run_shader_fx(kind):
    clear_mode_screen()
    cols, rows = get_term_size()
    gap_spaces = " " * max(2, logo_pad_right)
    info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
    shader_modes = ["matrix", "rainbow", "glitch", "fire", "wave"]
    if kind not in shader_modes:
        kind = "matrix"
    palette_idx = int(fx_prefs.get("shader_palette", 0)) % 4
    drops = [random.randint(-20, rows) for _ in range(250)]
    decode_start = time.monotonic()
    glyphs = "0123456789ABCDEF@#$%&*+<>?/|~"

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif k == "TAB" and not clean_mode:
                    return "__NEXT__"
                elif k in ("i", "I") and not clean_mode:
                    return "__SANDBOX__"
                elif k in ("m", "M", " "):
                    kind = shader_modes[(shader_modes.index(kind) + 1) % len(shader_modes)]
                    decode_start = time.monotonic()
                    if persist_fx_route or clean_mode:
                        save_active_fx(kind)
                elif k in ("c", "C"):
                    palette_idx = (palette_idx + 1) % 4
                    fx_prefs["shader_palette"] = palette_idx; save_fx_prefs()
                elif k in ("r", "R"):
                    decode_start = time.monotonic()

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            title_map = {
                "matrix": "MATRIX DIGITAL RAIN DECODER",
                "glitch": "CYBERPUNK CRT CHROMATIC GLITCH",
                "wave": "60FPS SINE-WAVE RIPPLE SHADER",
                "rainbow": "24-BIT HSV PRISM RAINBOW SHADER",
                "fire": "THERMAL PLASMA FIRE SHADER",
            }
            out.append(f" \x1b[1;36mFASTFETCH {title_map.get(kind, kind.upper())}\x1b[0m  \x1b[2m|  [m/Space] Switch Shader  [c] Palette  [r] Replay  [q] Quit\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        max_avail = (rows - 1) if clean_mode else (rows - 4)
        max_h = min(max_avail, max(logo_h, len(info_lines)) + (0 if clean_mode else 2))
        if kind == "matrix":
            for c_i in range(min(len(drops), cols)):
                if c_i % 2 == 0:
                    drops[c_i] = (drops[c_i] + 1) % (max_h + 12)
        elapsed = t0 - decode_start

        for r in range(max_h):
            l_part = logo_grid[r] if r < logo_h else (" " * logo_w)
            i_part = info_lines[r] if r < len(info_lines) else ""
            raw_line = ((" " * logo_pad_left) + l_part + gap_spaces + i_part)[:cols - 2]
            l_cells_r = logo_cells[r] if r < len(logo_cells) else []
            i_cells_r = info_ansi_cells[r] if r < len(info_ansi_cells) else []

            shift_x = 0
            if kind == "wave":
                shift_x = int(round(math.sin(t0 * 5.0 + r * 0.45) * 3.0))
                if shift_x > 0:
                    raw_line = (" " * shift_x) + raw_line
                elif shift_x < 0:
                    raw_line = raw_line[min(len(raw_line), -shift_x):]
            elif kind == "glitch" and random.random() < 0.18:
                slice_shift = random.choice([-4, -2, 2, 4])
                shift_x = slice_shift
                if slice_shift > 0:
                    raw_line = (" " * slice_shift) + raw_line
                else:
                    raw_line = raw_line[min(len(raw_line), -slice_shift):]

            rendered = []
            for c, ch in enumerate(raw_line):
                if kind == "matrix":
                    d_y = drops[c % len(drops)]
                    if ch != " ":
                        if elapsed * 18.0 > c + r * 1.6:
                            cols_p = ("\x1b[1;32m", "\x1b[1;36m", "\x1b[1;31m", "\x1b[1;33m")
                            rendered.append(f"{cols_p[palette_idx]}{ch}\x1b[0m")
                        else:
                            rendered.append(f"\x1b[1;37m{random.choice(glyphs)}\x1b[0m")
                    else:
                        if r == d_y:
                            rendered.append(f"\x1b[1;37m{random.choice(glyphs)}\x1b[0m")
                        elif 0 < d_y - r < 6:
                            rendered.append(f"\x1b[2;32m{random.choice(glyphs)}\x1b[0m")
                        else:
                            rendered.append(" ")
                elif kind in ("rainbow", "wave"):
                    if ch == " ":
                        rendered.append(" ")
                    else:
                        hue = (c * 0.015 + r * 0.045 - t0 * 0.45 + palette_idx * 0.25) % 1.0
                        rc, gc, bc = hsv_to_rgb(hue, 0.85, 1.0)
                        rendered.append(f"{rgb_fg(rc, gc, bc)}{ch}\x1b[0m")
                elif kind == "fire":
                    if ch == " ":
                        if r > max_h - 4 and random.random() < 0.25:
                            rendered.append("\x1b[2;31m.\x1b[0m")
                        else:
                            rendered.append(" ")
                    else:
                        heat = max(0.0, min(1.0, (r / max(1.0, max_h - 1.0)) + math.sin(c * 0.35 + t0 * 8.0) * 0.22))
                        rc = 255
                        gc = int(255 * min(1.0, heat * 1.35))
                        bc = int(180 * max(0.0, heat - 0.65) * 2.5)
                        rendered.append(f"{rgb_fg(rc, gc, bc)}\x1b[1m{ch}\x1b[0m")
                elif kind == "glitch":
                    if ch == " ":
                        rendered.append(" ")
                    elif random.random() < 0.04:
                        rendered.append(f"\x1b[1;35m{random.choice(glyphs)}\x1b[0m")
                    elif random.random() < 0.08:
                        col = "\x1b[1;31m" if (c % 2 == 0) else "\x1b[1;36m"
                        rendered.append(f"{col}{ch}\x1b[0m")
                    else:
                        orig_c = c - shift_x
                        info_off = (info_col - 1)
                        if logo_pad_left <= orig_c < logo_pad_left + logo_w and (orig_c - logo_pad_left) < len(l_cells_r):
                            col = l_cells_r[orig_c - logo_pad_left][1] or logo_c1_ansi
                        elif orig_c >= info_off and (orig_c - info_off) < len(i_cells_r):
                            col = i_cells_r[orig_c - info_off][1] or "\x1b[1;37m"
                        else:
                            col = logo_c1_ansi if orig_c < info_off else "\x1b[1;37m"
                        rendered.append(f"{col}{ch}\x1b[0m")
            out.append("".join(rendered) + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;32m [m/Space]\x1b[0m\x1b[48;5;235m Switch Shader  \x1b[1;36m[c]\x1b[0m\x1b[48;5;235m Palette  \x1b[1;33m[r]\x1b[0m\x1b[48;5;235m Replay  \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235m NextFX  \x1b[1;35m[i]\x1b[0m\x1b[48;5;235m Canvas  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, max_h, rows, footer)
        time.sleep(0.025)

# ── GAME 1: PLAYABLE SNAKE INSIDE LOGO + UNBOUNDED OUTPUT-EATING MODE (`ff game snake`) ──
def run_snake_game():
    clear_mode_screen()
    cols, rows = get_term_size()
    bw = max(26, min(38, logo_w + 4))
    bh = max(14, min(20, logo_h + 2))
    info_col = bw + 6
    unbounded = False
    eaten_specs = set()
    snake = [(bw // 2, bh // 2), (bw // 2 - 1, bh // 2), (bw // 2 - 2, bh // 2), (bw // 2 - 3, bh // 2)]
    dx, dy = 1, 0
    score = 0
    high_score = 0
    paused = False
    game_over = False
    bonus_star = None  # (x, y, expire_t)
    sparks = []

    def spawn_apple():
        for _ in range(100):
            ax = random.randint(1, bw - 2)
            ay = random.randint(1, bh - 2)
            if (ax, ay) not in snake:
                return (ax, ay)
        return (2, 2)

    apple = spawn_apple()

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        info_col = bw + 6
        gap_spaces = " " * max(2, info_col - (2 + bw) - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("UP", "w", "W", "k") and dy == 0:
                    dx, dy = 0, -1
                elif k in ("DOWN", "s", "S", "j") and dy == 0:
                    dx, dy = 0, 1
                elif k in ("LEFT", "a", "A", "h") and dx == 0:
                    dx, dy = -1, 0
                elif k in ("RIGHT", "d", "D", "l") and dx == 0:
                    dx, dy = 1, 0
                elif k in ("u", "U"):
                    unbounded = not unbounded
                elif k in ("p", "P", " "):
                    if game_over:
                        snake = [(bw // 2, bh // 2), (bw // 2 - 1, bh // 2), (bw // 2 - 2, bh // 2), (bw // 2 - 3, bh // 2)]
                        dx, dy = 1, 0; score = 0; eaten_specs.clear(); game_over = False
                    else:
                        paused = not paused
                elif k in ("r", "R"):
                    snake = [(bw // 2, bh // 2), (bw // 2 - 1, bh // 2), (bw // 2 - 2, bh // 2), (bw // 2 - 3, bh // 2)]
                    dx, dy = 1, 0; score = 0; eaten_specs.clear(); game_over = False
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and (btn & 3) == 0:
                    hx, hy = snake[0]
                    tx, ty = mc - 3, mr - body_top
                    if abs(tx - hx) > abs(ty - hy):
                        if tx > hx and dx == 0: dx, dy = 1, 0
                        elif tx < hx and dx == 0: dx, dy = -1, 0
                    else:
                        if ty > hy and dy == 0: dx, dy = 0, 1
                        elif ty < hy and dy == 0: dx, dy = 0, -1

        max_x = (cols - 5) if unbounded else (bw - 2)
        max_y = max(bh - 2, min(rows - (2 if clean_mode else 5), len(info_lines) - 1)) if unbounded else (bh - 2)

        if bonus_star is None and random.random() < 0.015:
            bx_s, by_s = spawn_apple()
            if (bx_s, by_s) != apple:
                bonus_star = (bx_s, by_s, t0 + 6.0)
        elif bonus_star is not None and t0 > bonus_star[2]:
            bonus_star = None

        if not paused and not game_over:
            hx, hy = snake[0]
            nx, ny = hx + dx, hy + dy
            if unbounded:
                if nx < 1: nx = max_x
                elif nx > max_x: nx = 1
                if ny < 1: ny = max_y
                elif ny > max_y: ny = 1
            else:
                if nx < 1 or nx > bw - 2 or ny < 1 or ny > bh - 2:
                    game_over = True
            if not game_over and (nx, ny) in snake:
                game_over = True

            if not game_over:
                snake.insert(0, (nx, ny))
                grew = False
                if (nx, ny) == apple:
                    score += 10
                    high_score = max(high_score, score)
                    for _ in range(8):
                        sparks.append([float(3 + nx), float(body_top + ny), random.uniform(-1.2, 1.2), random.uniform(-0.7, 0.7), 8])
                    apple = spawn_apple()
                    grew = True
                elif bonus_star is not None and (nx, ny) == (bonus_star[0], bonus_star[1]):
                    score += 35
                    high_score = max(high_score, score)
                    bonus_star = None
                    grew = True
                info_c = (nx + 3) - info_col
                if unbounded and 0 <= ny < len(info_lines) and 0 <= info_c < len(info_lines[ny]):
                    if (ny, info_c) not in eaten_specs and info_lines[ny][info_c] != " ":
                        eaten_specs.add((ny, info_c))
                        score += 5
                        high_score = max(high_score, score)
                        if len(eaten_specs) % 3 == 0:
                            grew = True
                if not grew:
                    snake.pop()

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            ub_lbl = "\x1b[1;35mUNBOUNDED (EATING SPECS!)\x1b[0m" if unbounded else "\x1b[1;36mLOGO ARENA\x1b[0m"
            out.append(f" \x1b[1;32mFASTFETCH LOGO SNAKE\x1b[0m  |  Score: \x1b[1;33m{score}\x1b[0m (Best: {high_score})  |  Len: \x1b[1;36m{len(snake)}\x1b[0m  |  {ub_lbl}\x1b[K\r\n")
            out.append("\x1b[32m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r < bh:
                if r == 0:
                    line_buf = "  \x1b[1;36m╔" + ("═" * (bw - 2)) + ("╡\x1b[0m" if unbounded else "╗\x1b[0m")
                elif r == bh - 1:
                    line_buf = "  \x1b[1;36m╚" + ("═" * (bw - 2)) + ("╡\x1b[0m" if unbounded else "╝\x1b[0m")
                else:
                    r_wall = "\x1b[1;35m·\x1b[0m" if unbounded else "\x1b[1;36m║\x1b[0m"
                    wm = []
                    r_cells = logo_cells[r - 1] if (r - 1) < len(logo_cells) else []
                    for c_i in range(1, bw - 1):
                        if r - 1 < logo_h and c_i - 1 < len(logo_grid[r - 1]) and logo_grid[r - 1][c_i - 1] != " ":
                            wcol = r_cells[c_i - 1][1] if (c_i - 1) < len(r_cells) and r_cells[c_i - 1][1] else "\x1b[2;36m"
                            wm.append(f"\x1b[2m{wcol}{logo_grid[r - 1][c_i - 1]}\x1b[0m")
                        else:
                            wm.append("\x1b[2;30m·\x1b[0m" if (r + c_i) % 2 == 0 else " ")
                    line_buf = f"  \x1b[1;36m║\x1b[0m" + "".join(wm) + r_wall
            else:
                line_buf = " " * (2 + bw)
            line_buf += gap_spaces
            if r < len(info_lines):
                chars = []
                row_c = info_ansi_cells[r] if r < len(info_ansi_cells) else []
                for idx, ch in enumerate(info_lines[r][:max(10, cols - info_col - 2)]):
                    if (r, idx) in eaten_specs:
                        chars.append("\x1b[2;32m·\x1b[0m")
                    else:
                        col = row_c[idx][1] if idx < len(row_c) and row_c[idx][1] else ("\x1b[1;36m" if idx <= info_lines[r].find(":") else "\x1b[1;37m")
                        chars.append(f"{col}{ch}\x1b[0m")
                line_buf += "".join(chars)
            out.append(line_buf + "\x1b[K\r\n")

        ap_col = "\x1b[1;31m" if int(t0 * 8) % 2 == 0 else "\x1b[38;2;255;90;90m"
        out.append(f"\x1b[{body_top + apple[1]};{2 + apple[0] + 1}H{ap_col}●\x1b[0m")
        if bonus_star is not None:
            out.append(f"\x1b[{body_top + bonus_star[1]};{2 + bonus_star[0] + 1}H\x1b[1;33m★\x1b[0m")

        s_len = max(1, len(snake))
        y_lim = rows if clean_mode else (rows - 1)
        for idx in range(len(snake) - 1, -1, -1):
            sx, sy = snake[idx]
            scr_x = 2 + sx + 1
            scr_y = body_top + sy
            if 2 <= scr_x < cols - 1 and body_top <= scr_y < y_lim:
                if idx == 0:
                    head_ch = "▶" if dx > 0 else ("◀" if dx < 0 else ("▲" if dy < 0 else "▼"))
                    out.append(f"\x1b[{scr_y};{scr_x}H\x1b[1;33m{head_ch}\x1b[0m")
                else:
                    ratio = 1.0 - (idx / float(s_len))
                    rc, gc, bc = int(30 * ratio), int(140 + 115 * ratio), int(110 + 120 * (1.0 - ratio))
                    ch = "█" if idx < s_len * 0.6 else "▓"
                    out.append(f"\x1b[{scr_y};{scr_x}H{rgb_fg(rc, gc, bc)}{ch}\x1b[0m")

        next_sp = []
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[4] -= 1
            if sp[4] > 0 and 2 <= int(sp[0]) < cols - 1 and body_top <= int(sp[1]) < y_lim:
                out.append(f"\x1b[{int(sp[1])};{int(sp[0])}H\x1b[1;33m*\x1b[0m")
                next_sp.append(sp)
        sparks = next_sp

        if game_over:
            out.append(f"\x1b[{body_top + bh // 2};{4 + max(1, bw // 2 - 11)}H\x1b[41;1;37m GAME OVER! [Space/r] \x1b[0m")

        footer = "\x1b[48;5;235m\x1b[1;32m [Arrows/WASD/Click]\x1b[0m\x1b[48;5;235m Steer  \x1b[1;35m[u]\x1b[0m\x1b[48;5;235m Unbounded Mode (Eat Output!)  \x1b[1;33m[Space]\x1b[0m\x1b[48;5;235m Pause/Restart  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.062 if dx != 0 else 0.08)

# ── GAME 2: LOGO BRICK-BREAKER / BREAKOUT (`ff game breakout`) ──
def run_breakout_game():
    clear_mode_screen()
    cols, rows = get_term_size()
    bw = max(30, min(42, logo_w + 6))
    bh = max(18, min(22, logo_h + 6))
    info_col = bw + 6
    unbounded = False

    def build_bricks():
        bmap = {}
        for r, line in enumerate(logo_grid):
            if r + 2 >= bh - 5:
                break
            for c, ch in enumerate(line):
                if ch != " " and 1 <= c + 2 < bw - 1:
                    bmap[(c + 2, r + 2)] = ch
        return bmap

    bricks = build_bricks()
    base_paddle_w = 8
    paddle_w = base_paddle_w
    paddle_x = float(bw // 2 - paddle_w // 2)
    balls = [[float(bw // 2), float(bh - 4), 0.65, -0.55]]
    ball_trail = []
    powerups = []  # [x, y, kind] where kind in ('W', 'M')
    sparks = []
    score = 0
    lives = 3

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        info_col = bw + 6
        gap_spaces = " " * max(2, info_col - (2 + bw) - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("LEFT", "a", "A", "h"):
                    paddle_x = max(1.0, paddle_x - 3.2)
                elif k in ("RIGHT", "d", "D", "l"):
                    paddle_x = min(float(bw - 1 - paddle_w), paddle_x + 3.2)
                elif k in ("u", "U"):
                    unbounded = not unbounded
                    if unbounded:
                        for r, line in enumerate(info_lines):
                            if 1 <= r < bh - 3:
                                for c, ch in enumerate(line[:max(8, cols - info_col - 4)]):
                                    if ch != " ":
                                        bricks[(info_col - 2 + c, r)] = ch
                elif k in ("r", "R"):
                    bricks = build_bricks(); paddle_w = base_paddle_w
                    score = 0; lives = 3
                    balls = [[float(bw // 2), float(bh - 4), 0.65, -0.55]]
                    powerups.clear()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                paddle_x = max(1.0, min(float(bw - 1 - paddle_w), float(mc - 3 - paddle_w // 2)))

        max_arena_x = (cols - 5) if unbounded else (bw - 2)
        next_balls = []
        for b in balls:
            ball_trail.append([b[0], b[1], 4])
            b[0] += b[2]
            b[1] += b[3]
            if b[0] <= 1:
                b[0] = 1.0; b[2] = abs(b[2])
            elif b[0] >= max_arena_x:
                b[0] = float(max_arena_x); b[2] = -abs(b[2])
            if b[1] <= 1:
                b[1] = 1.0; b[3] = abs(b[3])

            if int(round(b[1])) == bh - 2 and paddle_x - 0.9 <= b[0] <= paddle_x + paddle_w + 0.9 and b[3] > 0:
                b[3] = -abs(b[3])
                offset = (b[0] - (paddle_x + paddle_w / 2.0)) / (paddle_w / 2.0)
                b[2] = max(-1.15, min(1.15, offset * 0.98))

            cell = (int(round(b[0])), int(round(b[1])))
            if cell in bricks:
                del bricks[cell]
                b[3] = -b[3]
                score += 15
                for _ in range(5):
                    sparks.append([float(3 + cell[0]), float(body_top + cell[1]), random.uniform(-1.1, 1.1), random.uniform(-0.6, 0.6), 7])
                if random.random() < 0.14 and cell[0] < bw - 2:
                    powerups.append([float(cell[0]), float(cell[1]), random.choice(["W", "M"])])
                if not bricks:
                    bricks = build_bricks()

            if b[1] < bh - 1:
                next_balls.append(b)

        balls = next_balls
        if not balls:
            lives -= 1
            paddle_w = base_paddle_w
            if lives <= 0:
                bricks = build_bricks(); score = 0; lives = 3
            balls = [[paddle_x + paddle_w / 2.0, float(bh - 3), 0.65, -0.55]]

        next_pu = []
        for pu in powerups:
            pu[1] += 0.25
            if int(round(pu[1])) == bh - 2 and paddle_x - 1.0 <= pu[0] <= paddle_x + paddle_w + 1.0:
                score += 50
                if pu[2] == "W":
                    paddle_w = min(14, paddle_w + 3)
                elif pu[2] == "M" and len(balls) < 4:
                    bx0, by0 = balls[0][0], balls[0][1]
                    balls.append([bx0, by0, -0.65, -0.55])
            elif pu[1] < bh - 1:
                next_pu.append(pu)
        powerups = next_pu

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH LOGO BRICK-BREAKER\x1b[0m  |  Score: \x1b[1;33m{score}\x1b[0m  |  Bricks: \x1b[1;32m{len(bricks)}\x1b[0m  |  Lives: \x1b[1;31m{'♥ ' * lives}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r < bh:
                if r == 0:
                    line_buf = "  \x1b[1;36m╔" + ("═" * (bw - 2)) + ("╡\x1b[0m" if unbounded else "╗\x1b[0m")
                elif r == bh - 1:
                    line_buf = "  \x1b[1;36m╚" + ("═" * (bw - 2)) + "╝\x1b[0m"
                else:
                    r_wall = " " if unbounded else "\x1b[1;36m║\x1b[0m"
                    line_buf = f"  \x1b[1;36m║\x1b[0m" + (" " * (bw - 2)) + r_wall
            else:
                line_buf = " " * (2 + bw)
            line_buf += gap_spaces
            if r < len(info_lines) and not unbounded:
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        y_lim = rows if clean_mode else (rows - 1)
        for (cx, cy), ch in bricks.items():
            scr_x = 2 + cx + 1
            scr_y = body_top + cy
            if 2 <= scr_x < cols - 1 and body_top <= scr_y < y_lim:
                hue = (cy * 0.08 + cx * 0.015) % 1.0
                rc, gc, bc = hsv_to_rgb(hue, 0.82, 1.0)
                out.append(f"\x1b[{scr_y};{scr_x}H{rgb_fg(rc, gc, bc)}\x1b[1m{ch}\x1b[0m")

        for pu in powerups:
            px_u, py_u = 3 + int(round(pu[0])), body_top + int(round(pu[1]))
            if body_top <= py_u < y_lim:
                col_u = "\x1b[1;32m" if pu[2] == "W" else "\x1b[1;35m"
                out.append(f"\x1b[{py_u};{px_u}H{col_u}[{pu[2]}]\x1b[0m")

        next_tr = []
        for tr in ball_trail:
            tr[2] -= 1
            if tr[2] > 0:
                tx_i, ty_i = 3 + int(round(tr[0])), body_top + int(round(tr[1]))
                if 3 <= tx_i < cols - 1 and body_top <= ty_i < y_lim:
                    out.append(f"\x1b[{ty_i};{tx_i}H\x1b[2;36m·\x1b[0m")
                next_tr.append(tr)
        ball_trail = next_tr

        px_i = 2 + int(round(paddle_x)) + 1
        pad_str = "◖" + ("═" * max(1, paddle_w - 2)) + "◗"
        out.append(f"\x1b[{body_top + bh - 2};{px_i}H\x1b[1;33m{pad_str}\x1b[0m")
        for b in balls:
            ball_x = max(3, min(cols - 2, 2 + int(round(b[0])) + 1))
            ball_y = max(body_top, min(y_lim - 1, body_top + int(round(b[1]))))
            out.append(f"\x1b[{ball_y};{ball_x}H\x1b[1;37m●\x1b[0m")

        next_sp = []
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[4] -= 1
            if sp[4] > 0 and 2 <= int(sp[0]) < cols - 1 and body_top <= int(sp[1]) < y_lim:
                out.append(f"\x1b[{int(sp[1])};{int(sp[0])}H\x1b[1;33m*\x1b[0m")
                next_sp.append(sp)
        sparks = next_sp

        footer = "\x1b[48;5;235m\x1b[1;33m [Mouse / ←/→ / A/D]\x1b[0m\x1b[48;5;235m Move Paddle  \x1b[1;35m[u]\x1b[0m\x1b[48;5;235m Smash Output Too!  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Reset  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.025)

# ── GAME 3: PLAYABLE TETRIS INSIDE THE LOGO AREA (`ff game tetris`) ──
def run_tetris_game():
    clear_mode_screen()
    W, H = 10, 18
    board = [[0] * W for _ in range(H)]
    shapes = [
        ([[1, 1, 1, 1]], "\x1b[38;2;0;240;255m\x1b[1m"),      # I Cyan
        ([[1, 1], [1, 1]], "\x1b[38;2;255;220;0m\x1b[1m"),    # O Gold
        ([[0, 1, 0], [1, 1, 1]], "\x1b[38;2;200;80;255m\x1b[1m"), # T Purple
        ([[1, 0, 0], [1, 1, 1]], "\x1b[38;2;60;130;255m\x1b[1m"), # J Blue
        ([[0, 0, 1], [1, 1, 1]], "\x1b[38;2;255;140;30m\x1b[1m"), # L Orange
        ([[0, 1, 1], [1, 1, 0]], "\x1b[38;2;50;235;100m\x1b[1m"), # S Green
        ([[1, 1, 0], [0, 1, 1]], "\x1b[38;2;255;65;85m\x1b[1m"),  # Z Red
    ]
    score = 0
    lines_cleared = 0
    combo = 0
    cur_idx = random.randrange(len(shapes))
    next_idx = random.randrange(len(shapes))
    hold_idx = -1
    can_hold = True
    piece = [row[:] for row in shapes[cur_idx][0]]
    p_col = shapes[cur_idx][1]
    px, py = W // 2 - len(piece[0]) // 2, 0
    last_fall = time.monotonic()
    game_over = False

    def collides(mat, cx, cy):
        for r, row in enumerate(mat):
            for c, val in enumerate(row):
                if val:
                    nx, ny = cx + c, cy + r
                    if nx < 0 or nx >= W or ny >= H:
                        return True
                    if ny >= 0 and board[ny][nx]:
                        return True
        return False

    def rotate(mat):
        return [list(x) for x in zip(*mat[::-1])]

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        panel_w = 12  # Side panel for NEXT, HOLD, LEVEL
        box_total_w = 2 + (W * 2 + 2) + panel_w
        info_col = box_total_w + 3
        gap_spaces = "   "

        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                if game_over:
                    if k in ("r", "R", " ", "ENTER"):
                        board = [[0] * W for _ in range(H)]
                        score = 0; lines_cleared = 0; combo = 0; game_over = False
                    continue
                if k in ("LEFT", "a", "A", "h") and not collides(piece, px - 1, py):
                    px -= 1
                elif k in ("RIGHT", "d", "D", "l") and not collides(piece, px + 1, py):
                    px += 1
                elif k in ("DOWN", "s", "S", "j") and not collides(piece, px, py + 1):
                    py += 1; score += 1
                elif k in ("UP", "w", "W", "k"):
                    rot = rotate(piece)
                    if not collides(rot, px, py):
                        piece = rot
                    elif not collides(rot, px - 1, py):
                        px -= 1; piece = rot
                    elif not collides(rot, px + 1, py):
                        px += 1; piece = rot
                elif k in ("c", "C") and can_hold:
                    can_hold = False
                    if hold_idx == -1:
                        hold_idx = cur_idx
                        cur_idx = next_idx
                        next_idx = random.randrange(len(shapes))
                    else:
                        hold_idx, cur_idx = cur_idx, hold_idx
                    piece = [row[:] for row in shapes[cur_idx][0]]
                    p_col = shapes[cur_idx][1]
                    px, py = W // 2 - len(piece[0]) // 2, 0
                elif k == " ":
                    while not collides(piece, px, py + 1):
                        py += 1; score += 2
                    last_fall = 0.0

        level = 1 + (lines_cleared // 5)
        fall_delay = max(0.10, 0.50 - (level - 1) * 0.045)
        if not game_over and t0 - last_fall >= fall_delay:
            last_fall = t0
            if not collides(piece, px, py + 1):
                py += 1
            else:
                for r, row in enumerate(piece):
                    for c, val in enumerate(row):
                        if val and 0 <= py + r < H and 0 <= px + c < W:
                            board[py + r][px + c] = p_col
                new_b = [row for row in board if not all(row)]
                cleared = H - len(new_b)
                if cleared > 0:
                    combo += 1
                    lines_cleared += cleared
                    score += (cleared * cleared * 100 * level) + (combo * 25)
                    board = [[0] * W for _ in range(cleared)] + new_b
                else:
                    combo = 0
                cur_idx = next_idx
                next_idx = random.randrange(len(shapes))
                piece = [row[:] for row in shapes[cur_idx][0]]
                p_col = shapes[cur_idx][1]
                px, py = W // 2 - len(piece[0]) // 2, 0
                can_hold = True
                if collides(piece, px, py):
                    game_over = True

        gy = py
        while not collides(piece, px, gy + 1):
            gy += 1

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;35mFASTFETCH LOGO TETRIS\x1b[0m  |  Score: \x1b[1;33m{score}\x1b[0m  |  Lines: \x1b[1;32m{lines_cleared}\x1b[0m  |  Level: \x1b[1;36m{level}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[35m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        next_mat, next_col = shapes[next_idx]
        hold_mat, hold_col = (shapes[hold_idx] if hold_idx >= 0 else ([], ""))

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(H + 2, len(info_lines)))
        for r in range(total_h):
            if r == 0:
                line_buf = "  \x1b[1;36m╔" + ("══" * W) + "╗\x1b[0m" + (" " * panel_w)
            elif r == H + 1:
                line_buf = "  \x1b[1;36m╚" + ("══" * W) + "╝\x1b[0m" + (" " * panel_w)
            elif 1 <= r <= H:
                br = r - 1
                cells = []
                for bc in range(W):
                    cell_col = board[br][bc]
                    pr, pc = br - py, bc - px
                    gr, gc = br - gy, bc - px
                    if 0 <= pr < len(piece) and 0 <= pc < len(piece[0]) and piece[pr][pc]:
                        cells.append(f"{p_col}▛▀\x1b[0m")
                    elif 0 <= gr < len(piece) and 0 <= gc < len(piece[0]) and piece[gr][gc]:
                        cells.append("\x1b[2;36m░░\x1b[0m")
                    elif cell_col:
                        cells.append(f"{cell_col}▛▀\x1b[0m")
                    else:
                        cells.append("\x1b[2;30m ·\x1b[0m" if (br + bc) % 2 == 0 else "  ")
                # Build 12-char side HUD for NEXT / HOLD / COMBO
                side_str = " " * panel_w
                if br == 0:
                    side_str = " \x1b[1;33mNEXT:\x1b[0m      "
                elif br in (1, 2):
                    nr = br - 1
                    if nr < len(next_mat):
                        p_vis = "".join((f"{next_col}▛▀\x1b[0m" if v else "  ") for v in next_mat[nr])
                        pad_w = max(0, panel_w - 2 - len(next_mat[nr]) * 2)
                        side_str = "  " + p_vis + (" " * pad_w)
                elif br == 4:
                    side_str = " \x1b[1;36mHOLD [c]:\x1b[0m  "
                elif br in (5, 6):
                    hr = br - 5
                    if hold_idx >= 0 and hr < len(hold_mat):
                        p_vis = "".join((f"{hold_col}▛▀\x1b[0m" if v else "  ") for v in hold_mat[hr])
                        pad_w = max(0, panel_w - 2 - len(hold_mat[hr]) * 2)
                        side_str = "  " + p_vis + (" " * pad_w)
                elif br == 9:
                    s_txt = f" LVL: {level}"
                    side_str = f"\x1b[1;32m{s_txt.ljust(panel_w)}\x1b[0m"
                elif br == 11 and combo > 1:
                    c_txt = f" {combo}x COMBO!"
                    side_str = f"\x1b[1;35m{c_txt.ljust(panel_w)}\x1b[0m"
                line_buf = "  \x1b[1;36m║\x1b[0m" + "".join(cells) + "\x1b[1;36m║\x1b[0m" + side_str
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        if game_over:
            out.append(f"\x1b[{body_top + H // 2};5H\x1b[41;1;37m GAME OVER [Space] \x1b[0m")
        footer = "\x1b[48;5;235m\x1b[1;36m [←/→/A/D]\x1b[0m\x1b[48;5;235m Move  \x1b[1;33m[↑/W]\x1b[0m\x1b[48;5;235m Rotate  \x1b[1;32m[↓/S]\x1b[0m\x1b[48;5;235m Drop  \x1b[1;35m[Space]\x1b[0m\x1b[48;5;235m Hard Drop  \x1b[1;37m[c]\x1b[0m\x1b[48;5;235m Hold  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.025)

# ── GAME 4: 3D RAYCASTER (DOOM / WOLF3D) INSIDE THE LOGO AREA (`ff game doom`) ──
def run_doom_game():
    clear_mode_screen()
    world_map = [
        "11111111111111",
        "10000010000001",
        "10110010220201",
        "10100000000201",
        "10000330000001",
        "10200330011001",
        "10200000010001",
        "10001100000301",
        "10000000200001",
        "11111111111111",
    ]
    map_h = len(world_map)
    map_w = len(world_map[0])
    # Guaranteed open spawn cell (1.5, 1.5) is '0'
    px, py = 1.5, 1.5
    pa = 0.25
    vw = 38
    vh = 18
    pix_h = vh * 2  # 36 vertical subpixels via half-block '▀'
    fov = 1.05
    show_map = True
    health = 100
    ammo = 32
    kills = 0
    muzzle_timer = 0
    walk_phase = 0.0
    damage_flash = 0

    def spawn_demons():
        return [
            {"x": 4.5, "y": 1.5, "hp": 3, "alive": True, "vx": 0.03, "vy": 0.02, "hurt": 0},
            {"x": 8.5, "y": 3.5, "hp": 3, "alive": True, "vx": -0.02, "vy": 0.03, "hurt": 0},
            {"x": 3.5, "y": 6.5, "hp": 3, "alive": True, "vx": 0.03, "vy": -0.02, "hurt": 0},
            {"x": 10.5, "y": 6.5, "hp": 4, "alive": True, "vx": -0.03, "vy": -0.02, "hurt": 0},
            {"x": 7.5, "y": 8.2, "hp": 4, "alive": True, "vx": 0.04, "vy": 0.0, "hurt": 0},
        ]

    demons = spawn_demons()

    def is_free(x, y, pad=0.22):
        for dx in (-pad, pad):
            for dy in (-pad, pad):
                tx, ty = int(x + dx), int(y + dy)
                if ty < 0 or ty >= map_h or tx < 0 or tx >= map_w:
                    return False
                if world_map[ty][tx] != "0":
                    return False
        return True

    def try_move(step_x, step_y):
        nonlocal px, py, walk_phase
        moved = False
        if is_free(px + step_x, py):
            px += step_x
            moved = True
        if is_free(px, py + step_y):
            py += step_y
            moved = True
        if moved:
            walk_phase += 0.45

    def fire_shotgun():
        nonlocal ammo, muzzle_timer, kills
        if ammo <= 0:
            ammo = 16
        ammo -= 1
        muzzle_timer = 3
        best_d = None
        best_dist = 999.0
        for d in demons:
            if not d["alive"]:
                continue
            dx, dy = d["x"] - px, d["y"] - py
            dist = math.hypot(dx, dy)
            ang = math.atan2(dy, dx) - pa
            while ang > math.pi:
                ang -= 2.0 * math.pi
            while ang < -math.pi:
                ang += 2.0 * math.pi
            if abs(ang) < 0.22 and dist < best_dist:
                best_dist = dist
                best_d = d
        if best_d is not None:
            best_d["hp"] -= 2
            best_d["hurt"] = 4
            if best_d["hp"] <= 0:
                best_d["alive"] = False
                kills += 1
                if all(not dm["alive"] for dm in demons):
                    for dm in spawn_demons():
                        demons.append(dm)

    while not stop_flag:
        cols, rows = get_term_size()
        box_total_w = vw + 4
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)

        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("LEFT", "a", "A"):
                    pa -= 0.14
                elif k in ("RIGHT", "d", "D"):
                    pa += 0.14
                elif k in ("UP", "w", "W"):
                    try_move(math.cos(pa) * 0.26, math.sin(pa) * 0.26)
                elif k in ("DOWN", "s", "S"):
                    try_move(-math.cos(pa) * 0.24, -math.sin(pa) * 0.24)
                elif k in ("e", "E"):
                    try_move(math.cos(pa + math.pi / 2) * 0.22, math.sin(pa + math.pi / 2) * 0.22)
                elif k in ("r", "R"):
                    px, py, pa = 1.5, 1.5, 0.25
                    health, ammo, kills = 100, 32, 0
                    demons = spawn_demons()
                elif k in ("m", "M"):
                    show_map = not show_map
                elif k in (" ", "f", "F", "ENTER"):
                    fire_shotgun()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and (btn & 3) == 0:
                    fire_shotgun()
                elif btn == 64:
                    try_move(math.cos(pa) * 0.24, math.sin(pa) * 0.24)
                elif btn == 65:
                    try_move(-math.cos(pa) * 0.22, -math.sin(pa) * 0.22)

        # Update demon AI patrol & player proximity attack
        for d in demons:
            if not d["alive"]:
                continue
            if d["hurt"] > 0:
                d["hurt"] -= 1
            nx, ny = d["x"] + d["vx"], d["y"] + d["vy"]
            if is_free(nx, d["y"], 0.25):
                d["x"] = nx
            else:
                d["vx"] = -d["vx"]
            if is_free(d["x"], ny, 0.25):
                d["y"] = ny
            else:
                d["vy"] = -d["vy"]
            dist_p = math.hypot(d["x"] - px, d["y"] - py)
            if dist_p < 3.6 and dist_p > 0.45:
                d["x"] += ((px - d["x"]) / dist_p) * 0.018
                d["y"] += ((py - d["y"]) / dist_p) * 0.018
            if dist_p < 0.65:
                health = max(0, health - 1)
                damage_flash = 2
                if health == 0:
                    px, py, health, ammo = 1.5, 1.5, 100, 32

        # Initialize 38x36 24-bit subpixel framebuffer
        fb = [[(0, 0, 0) for _ in range(vw)] for _ in range(pix_h)]
        zbuf = [999.0] * vw

        # True DDA raycasting with procedural wall textures
        for c in range(vw):
            ra = (pa - fov / 2.0) + (c / float(vw)) * fov
            rdx, rdy = math.cos(ra), math.sin(ra)
            if abs(rdx) < 1e-6:
                rdx = 1e-6
            if abs(rdy) < 1e-6:
                rdy = 1e-6

            map_x, map_y = int(px), int(py)
            ddx, ddy = abs(1.0 / rdx), abs(1.0 / rdy)
            if rdx < 0:
                step_x = -1
                side_x = (px - map_x) * ddx
            else:
                step_x = 1
                side_x = (map_x + 1.0 - px) * ddx
            if rdy < 0:
                step_y = -1
                side_y = (py - map_y) * ddy
            else:
                step_y = 1
                side_y = (map_y + 1.0 - py) * ddy

            hit_tile = "1"
            side = 0
            for _ in range(48):
                if side_x < side_y:
                    side_x += ddx
                    map_x += step_x
                    side = 0
                else:
                    side_y += ddy
                    map_y += step_y
                    side = 1
                if map_y < 0 or map_y >= map_h or map_x < 0 or map_x >= map_w:
                    hit_tile = "1"
                    break
                if world_map[map_y][map_x] != "0":
                    hit_tile = world_map[map_y][map_x]
                    break

            if side == 0:
                perp_d = (map_x - px + (1 - step_x) / 2.0) / rdx
                wall_x = py + perp_d * rdy
            else:
                perp_d = (map_y - py + (1 - step_y) / 2.0) / rdy
                wall_x = px + perp_d * rdx
            perp_d = max(0.15, abs(perp_d))
            zbuf[c] = perp_d
            wall_x -= math.floor(wall_x)
            tex_x = int(wall_x * 8.0) & 7

            line_h = int(pix_h / perp_d)
            draw_start = (pix_h - line_h) // 2
            draw_end = draw_start + line_h
            shade = max(0.18, min(1.0, 1.15 / (1.0 + perp_d * 0.28)))
            if side == 1:
                shade *= 0.74
            if muzzle_timer > 0:
                shade = min(1.25, shade + 0.22)

            for y in range(pix_h):
                if y < draw_start:
                    # Depth-shaded industrial ceiling
                    cd = (pix_h / 2.0 - y) / (pix_h / 2.0)
                    cr = int(18 * cd)
                    cg = int(24 * cd)
                    cb = int(46 * cd)
                    fb[y][c] = (cr, cg, cb)
                elif y <= draw_end:
                    tex_y = int(((y - draw_start) / max(1.0, float(line_h))) * 8.0) & 7
                    mortar = (tex_y in (0, 4)) or ((tex_x + (4 if tex_y >= 4 else 0)) % 8 == 0)
                    if hit_tile == "1":
                        base = (35, 110, 145) if mortar else (65, 200, 245)
                    elif hit_tile == "2":
                        stripe = ((tex_x + tex_y) % 4 < 2)
                        base = (230, 175, 30) if stripe else (110, 75, 18)
                    else:
                        base = (110, 25, 30) if mortar else (225, 55, 65)
                    fb[y][c] = (
                        min(255, int(base[0] * shade)),
                        min(255, int(base[1] * shade)),
                        min(255, int(base[2] * shade)),
                    )
                else:
                    # Perspective floor with checkerboard tiles
                    fd = (y - pix_h / 2.0) / (pix_h / 2.0)
                    f_bright = max(0.2, min(1.0, fd * 0.95))
                    checker = ((c // 2 + y) % 2 == 0)
                    base_f = (38, 62, 48) if checker else (26, 44, 34)
                    fb[y][c] = (
                        int(base_f[0] * f_bright),
                        int(base_f[1] * f_bright),
                        int(base_f[2] * f_bright),
                    )

        # Project & render 3D Cyber-Demon sprites sorted back-to-front
        alive_demons = [d for d in demons if d["alive"]]
        alive_demons.sort(key=lambda d: math.hypot(d["x"] - px, d["y"] - py), reverse=True)
        for d in alive_demons:
            dx, dy = d["x"] - px, d["y"] - py
            dist = math.hypot(dx, dy)
            if dist < 0.25 or dist > 11.0:
                continue
            ang = math.atan2(dy, dx) - pa
            while ang > math.pi:
                ang -= 2.0 * math.pi
            while ang < -math.pi:
                ang += 2.0 * math.pi
            if abs(ang) > fov * 0.7:
                continue
            sx = int((0.5 + (ang / fov)) * vw)
            sp_h = max(4, min(pix_h, int(pix_h / dist)))
            sp_w = max(3, int(sp_h * 0.65))
            top_y = (pix_h - sp_h) // 2
            left_x = sx - sp_w // 2
            for sc in range(left_x, left_x + sp_w):
                if 0 <= sc < vw and dist < zbuf[sc]:
                    u = (sc - left_x) / max(1.0, float(sp_w - 1))
                    for sy in range(max(0, top_y), min(pix_h, top_y + sp_h)):
                        v = (sy - top_y) / max(1.0, float(sp_h - 1))
                        # Demon silhouette + glowing yellow eyes + horns
                        in_horns = (v < 0.22 and (0.12 < u < 0.30 or 0.70 < u < 0.88))
                        in_head = (0.15 <= v < 0.48 and 0.20 <= u <= 0.80)
                        in_torso = (0.48 <= v < 0.82 and 0.12 <= u <= 0.88)
                        in_legs = (v >= 0.82 and (0.18 <= u <= 0.42 or 0.58 <= u <= 0.82))
                        if in_horns or in_head or in_torso or in_legs:
                            if d["hurt"] > 0:
                                fb[sy][sc] = (255, 255, 255)
                            elif 0.24 <= v <= 0.35 and (0.28 <= u <= 0.42 or 0.58 <= u <= 0.72):
                                fb[sy][sc] = (255, 240, 40)  # Glowing demon eyes
                            elif in_horns:
                                fb[sy][sc] = (210, 190, 150)
                            else:
                                shade_d = max(0.35, min(1.0, 1.2 / (1.0 + dist * 0.25)))
                                fb[sy][sc] = (int(235 * shade_d), int(45 * shade_d), int(75 * shade_d))

        # Render first-person shotgun + walk bob + muzzle flash at bottom center
        bob_x = int(math.sin(walk_phase) * 1.6)
        bob_y = int(abs(math.cos(walk_phase)) * 1.2)
        gx_c = vw // 2 + bob_x
        gy_b = pix_h - 1 + bob_y
        if muzzle_timer > 0:
            for fy in range(max(0, gy_b - 9), max(0, gy_b - 4)):
                for fx in range(max(0, gx_c - 3), min(vw, gx_c + 4)):
                    if abs(fx - gx_c) + abs(fy - (gy_b - 7)) <= 3:
                        fb[fy][fx] = (255, 220, 60) if (fx + fy) % 2 == 0 else (255, 130, 20)
            muzzle_timer -= 1
        for gy in range(max(0, gy_b - 5), pix_h):
            for gx in range(max(0, gx_c - 2), min(vw, gx_c + 3)):
                if gx in (gx_c - 1, gx_c + 1) and gy < gy_b - 1:
                    fb[gy][gx] = (165, 175, 190)  # Twin shotgun barrels
                elif gx == gx_c and gy < gy_b - 1:
                    fb[gy][gx] = (75, 85, 95)     # Center barrel groove
                else:
                    fb[gy][gx] = (130, 85, 45)    # Wood stock

        # Center targeting crosshair
        cy_m, cx_m = pix_h // 2, vw // 2
        fb[cy_m][cx_m] = (80, 255, 120)

        # Overlay compact radar mini-map in top-left corner if enabled
        if show_map:
            for my in range(min(map_h, 9)):
                for mx in range(min(map_w, 12)):
                    if world_map[my][mx] != "0":
                        fb[my + 1][mx + 1] = (90, 210, 250)
                    else:
                        fb[my + 1][mx + 1] = (20, 30, 40)
            for d in alive_demons:
                dmx, dmy = int(d["x"]), int(d["y"])
                if 0 <= dmy < 9 and 0 <= dmx < 12:
                    fb[dmy + 1][dmx + 1] = (255, 50, 60)
            pmx, pmy = int(px), int(py)
            if 0 <= pmy < 9 and 0 <= pmx < 12:
                fb[pmy + 1][pmx + 1] = (80, 255, 100)

        if damage_flash > 0:
            damage_flash -= 1

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;31mFASTFETCH DOOM 3D ENGINE\x1b[0m  |  HP: \x1b[1;32m{health}%\x1b[0m  |  Ammo: \x1b[1;33m{ammo}\x1b[0m  |  Kills: \x1b[1;35m{kills}\x1b[0m  |  Pos: ({px:.1f},{py:.1f})\x1b[K\r\n")
            out.append("\x1b[31m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(vh + 2, len(info_lines)))
        b_col = "\x1b[1;31m" if damage_flash > 0 else "\x1b[1;36m"
        for r in range(total_h):
            if r == 0:
                line_buf = f"  {b_col}╔" + ("═" * vw) + "╗\x1b[0m"
            elif r == vh + 1:
                line_buf = f"  {b_col}╚" + ("═" * vw) + "╝\x1b[0m"
            elif 1 <= r <= vh:
                vr = r - 1
                y_top = vr * 2
                y_bot = vr * 2 + 1
                row_cells = []
                for c in range(vw):
                    tr, tg, tb = fb[y_top][c]
                    br, bg, bb = fb[y_bot][c]
                    row_cells.append(f"\x1b[38;2;{tr};{tg};{tb};48;2;{br};{bg};{bb}m▀")
                line_buf = f"  {b_col}║\x1b[0m" + "".join(row_cells) + f"\x1b[0m{b_col}║\x1b[0m"
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;33m [W/S/↑/↓]\x1b[0m\x1b[48;5;235m Walk  \x1b[1;36m[A/D/←/→]\x1b[0m\x1b[48;5;235m Turn  \x1b[1;31m[Space/Click]\x1b[0m\x1b[48;5;235m Fire Shotgun  \x1b[1;32m[m]\x1b[0m\x1b[48;5;235m Radar Map  \x1b[1;35m[r]\x1b[0m\x1b[48;5;235m Respawn  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.025)

# ── GAME 5: FLAPPY LOGO (`ff game flappy`) & GAME 6: CONWAY'S LIFE (`ff game life`) ──
def run_flappy_game():
    clear_mode_screen()
    bw, bh = 36, 16
    bird_y = float(bh // 2)
    bird_v = 0.0
    pipes = [[bw - 3, random.randint(2, bh - 7)]]
    score = 0
    best = 0
    tick = 0

    while not stop_flag:
        cols, rows = get_term_size()
        box_total_w = bw + 2
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in (" ", "UP", "w", "W"):
                    bird_v = -0.66
            elif ev[0] == "MOUSE":
                if ev[4] == "M":
                    bird_v = -0.66

        bird_v += 0.082
        bird_y += bird_v
        tick += 1
        if tick % 2 == 0:
            for p in pipes:
                p[0] -= 1
            if pipes and pipes[-1][0] < bw - 14:
                pipes.append([bw - 3, random.randint(2, bh - 7)])
            if pipes and pipes[0][0] < 1:
                pipes.pop(0)
                score += 1
                best = max(best, score)

        by_i = int(round(bird_y))
        if by_i < 1 or by_i >= bh - 1:
            bird_y = float(bh // 2); bird_v = 0.0; pipes = [[bw - 3, random.randint(2, bh - 7)]]; score = 0
        for px, gap_y in pipes:
            if px in (5, 6, 7) and not (gap_y <= by_i <= gap_y + 3):
                bird_y = float(bh // 2); bird_v = 0.0; pipes = [[bw - 3, random.randint(2, bh - 7)]]; score = 0

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;33mFASTFETCH FLAPPY ARCADE\x1b[0m  |  Score: \x1b[1;32m{score}\x1b[0m  |  Best: \x1b[1;36m{best}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[33m" + ("─" * min(cols - 1, 90)) + "\x1b[0m\x1b[K\r\n")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r < bh:
                if r == 0:
                    line_buf = "  \x1b[1;36m╔" + ("═" * (bw - 2)) + "╗\x1b[0m"
                elif r == bh - 1:
                    line_buf = "  \x1b[1;32m╚" + ("▀" * (bw - 2)) + "╝\x1b[0m"
                else:
                    row_c = ["\x1b[2;34m·\x1b[0m" if ((r * 7 + c + tick // 2) % 19 == 0) else " " for c in range(bw - 2)]
                    for px, gap_y in pipes:
                        for dx, pch in ((0, "▐"), (1, "█"), (2, "▌")):
                            cx = px - 1 + dx
                            if 0 <= cx < bw - 2 and not (gap_y <= r <= gap_y + 3):
                                col_p = "\x1b[38;2;60;220;100m" if dx != 1 else "\x1b[38;2;120;255;150m"
                                if r == gap_y - 1 or r == gap_y + 4:
                                    col_p = "\x1b[38;2;180;255;190m"
                                row_c[cx] = f"{col_p}{pch}\x1b[0m"
                    if r == by_i:
                        wing = "⋑" if bird_v < 0 else "⋐"
                        row_c[4] = f"\x1b[38;2;255;215;40m{wing}\x1b[0m"
                        row_c[5] = "\x1b[38;2;255;235;80m●\x1b[0m"
                        row_c[6] = "\x1b[38;2;255;110;40m▸\x1b[0m"
                    line_buf = "  \x1b[1;36m║\x1b[0m" + "".join(row_c) + "\x1b[1;36m║\x1b[0m"
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;33m [Space / Up / W / Click]\x1b[0m\x1b[48;5;235m Flap Wings  \x1b[1;31m[q/Esc]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.035)

def run_life_game():
    clear_mode_screen()
    cols, rows = get_term_size()
    info_col = logo_w + 5

    def seed_cells():
        live = {}
        for r, line in enumerate(logo_grid):
            for c, ch in enumerate(line):
                if ch != " ":
                    live[(2 + c, r)] = 1
        for r, line in enumerate(info_lines):
            for c, ch in enumerate(line[:max(10, cols - info_col - 2)]):
                if ch != " ":
                    live[(info_col + c, r)] = 1
        return live

    cells = seed_cells()
    paused = False
    gen = 0

    while not stop_flag:
        cols, rows = get_term_size()
        max_h = (rows - 1) if clean_mode else (rows - 4)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k == " ":
                    paused = not paused
                elif k in ("r", "R"):
                    cells = seed_cells(); gen = 0
                elif k in ("g", "G"):
                    # Spawn a glider at random position
                    gx, gy = random.randint(4, max(6, cols - 10)), random.randint(2, max(4, max_h - 6))
                    for dx, dy in ((1, 0), (2, 1), (0, 2), (1, 2), (2, 2)):
                        cells[(gx + dx, gy + dy)] = 1
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if st == "M" and body_top <= mr < (rows if clean_mode else rows - 1):
                    for dx, dy in ((0, 0), (1, 0), (0, 1), (-1, 0)):
                        cells[(mc + dx, mr - body_top + dy)] = 1

        if not paused:
            counts = {}
            for (cx, cy) in cells:
                for nx in (cx - 1, cx, cx + 1):
                    for ny in (cy - 1, cy, cy + 1):
                        if (nx, ny) != (cx, cy) and 1 <= nx < cols - 1 and 0 <= ny < max_h:
                            counts[(nx, ny)] = counts.get((nx, ny), 0) + 1
            next_cells = {}
            for pt, cnt in counts.items():
                if cnt == 3 or (cnt == 2 and pt in cells):
                    next_cells[pt] = min(20, cells.get(pt, 0) + 1)
            cells = next_cells
            gen += 1

        out = ["\x1b[?2026h\x1b[2J\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH CONWAY'S GAME OF LIFE (24-BIT AGE SPECTRUM)\x1b[0m  |  Gen: \x1b[1;33m{gen}\x1b[0m  |  Live Cells: \x1b[1;32m{len(cells)}\x1b[0m\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\r\n")
        for (cx, cy), age in cells.items():
            if 1 <= cx < cols - 1 and 0 <= cy < max_h:
                if age == 1:
                    col = "\x1b[38;2;160;255;255m"
                elif age < 4:
                    col = "\x1b[38;2;60;235;160m"
                elif age < 9:
                    col = "\x1b[38;2;255;210;60m"
                else:
                    col = "\x1b[38;2;255;75;145m"
                out.append(f"\x1b[{body_top + cy};{cx}H{col}█\x1b[0m")
        if not clean_mode:
            out.append(f"\x1b[{rows};1H\x1b[48;5;235m\x1b[1;33m [Click/Drag]\x1b[0m\x1b[48;5;235m Paint  \x1b[1;35m[g]\x1b[0m\x1b[48;5;235m Spawn Glider  \x1b[1;32m[Space]\x1b[0m\x1b[48;5;235m Pause  \x1b[1;36m[r]\x1b[0m\x1b[48;5;235m Reset to Logo & Specs  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit\x1b[K\x1b[0m")
        out.append("\x1b[?2026l")
        write_tty("".join(out))
        time.sleep(0.055)

# ── GAME 7: SPACE INVADERS INSIDE LOGO (`ff game invaders` / `ff invaders`) ──
def run_invaders_game():
    clear_mode_screen()
    bw, bh = 38, 17
    ship_x = bw // 2
    bullets = []
    enemy_bullets = []
    particles = []
    score = 0
    lives = 3
    wave = 1
    tick = 0
    inv_dir = 1

    def spawn_wave(w_num):
        inv = []
        glyphs = ["👾", "🛸", "👾", "👾"]
        colors = [
            "\x1b[38;2;255;80;120m",
            "\x1b[38;2;255;180;50m",
            "\x1b[38;2;80;240;140m",
            "\x1b[38;2;90;200;255m",
        ]
        for r in range(4):
            for c in range(7):
                inv.append({
                    "x": 4 + c * 4,
                    "y": 2 + r * 2,
                    "col": colors[r % len(colors)],
                    "g1": "▛██▜" if r % 2 == 0 else "╭██╮",
                    "g2": "▝▀▀▘" if r % 2 == 0 else "╰══╯",
                    "alive": True,
                })
        return inv

    invaders = spawn_wave(wave)

    while not stop_flag:
        cols, rows = get_term_size()
        box_total_w = bw + 2
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("LEFT", "a", "A"):
                    ship_x = max(3, ship_x - 2)
                elif k in ("RIGHT", "d", "D"):
                    ship_x = min(bw - 4, ship_x + 2)
                elif k in (" ", "UP", "w", "W", "f", "F"):
                    if len(bullets) < 5:
                        bullets.append([ship_x, bh - 3])
                elif k in ("r", "R"):
                    score = 0; lives = 3; wave = 1
                    invaders = spawn_wave(wave); bullets.clear(); enemy_bullets.clear()
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                ship_x = max(3, min(bw - 4, mc - 3))
                if st == "M" and (btn & 3) == 0 and len(bullets) < 5:
                    bullets.append([ship_x, bh - 3])

        tick += 1
        # Update player bullets
        next_b = []
        for bx, by in bullets:
            by -= 1
            if by <= 0:
                continue
            hit = False
            for inv in invaders:
                if inv["alive"] and inv["y"] == by and (inv["x"] - 1 <= bx <= inv["x"] + 2):
                    inv["alive"] = False
                    hit = True
                    score += 25
                    for _ in range(5):
                        particles.append([float(bx), float(by), random.uniform(-0.8, 0.8), random.uniform(-0.5, 0.5), 6, inv["col"]])
                    break
            if not hit:
                next_b.append([bx, by])
        bullets = next_b

        # March invaders
        alive_inv = [i for i in invaders if i["alive"]]
        if not alive_inv:
            wave += 1
            invaders = spawn_wave(wave)
            alive_inv = invaders
            bullets.clear()
        step_mod = max(3, 10 - wave)
        if tick % step_mod == 0:
            min_x = min(i["x"] for i in alive_inv)
            max_x = max(i["x"] + 2 for i in alive_inv)
            if (inv_dir > 0 and max_x >= bw - 3) or (inv_dir < 0 and min_x <= 2):
                inv_dir = -inv_dir
                for i in alive_inv:
                    i["y"] += 1
                    if i["y"] >= bh - 3:
                        lives = max(0, lives - 1)
                        invaders = spawn_wave(wave)
                        break
            else:
                for i in alive_inv:
                    i["x"] += inv_dir
            if alive_inv and random.random() < 0.45:
                shooter = random.choice(alive_inv)
                enemy_bullets.append([shooter["x"] + 1, shooter["y"] + 1])

        # Update enemy bullets
        next_eb = []
        for ebx, eby in enemy_bullets:
            if tick % 2 == 0:
                eby += 1
            if eby >= bh - 1:
                continue
            if eby == bh - 2 and abs(ebx - ship_x) <= 1:
                lives -= 1
                for _ in range(8):
                    particles.append([float(ship_x), float(bh - 2), random.uniform(-1.0, 1.0), random.uniform(-0.7, 0.3), 8, "\x1b[38;2;255;90;40m"])
                if lives <= 0:
                    score = 0; lives = 3; wave = 1
                    invaders = spawn_wave(wave); bullets.clear(); enemy_bullets.clear()
                    break
                continue
            next_eb.append([ebx, eby])
        enemy_bullets = next_eb

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            hearts = "♥ " * lives
            out.append(f" \x1b[1;35mFASTFETCH SPACE INVADERS\x1b[0m  |  Score: \x1b[1;32m{score}\x1b[0m  |  Wave: \x1b[1;36m{wave}\x1b[0m  |  Lives: \x1b[1;31m{hearts}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[35m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        grid = [[" " for _ in range(bw - 2)] for _ in range(bh - 2)]
        for inv in invaders:
            if inv["alive"]:
                iy = inv["y"] - 1
                ix = inv["x"] - 1
                if 0 <= iy < bh - 2:
                    sprite = "/▲▼\\" if (tick // 5) % 2 == 0 else "\\▼▲/"
                    for dc, ch in enumerate(sprite):
                        if 0 <= ix + dc < bw - 2:
                            grid[iy][ix + dc] = f"{inv['col']}{ch}\x1b[0m"
        for bx, by in bullets:
            if 1 <= by < bh - 1 and 1 <= bx < bw - 1:
                grid[by - 1][bx - 1] = "\x1b[38;2;120;255;255m┃\x1b[0m"
        for ebx, eby in enemy_bullets:
            if 1 <= eby < bh - 1 and 1 <= ebx < bw - 1:
                grid[eby - 1][ebx - 1] = "\x1b[38;2;255;70;90m⚡\x1b[0m" if False else "\x1b[38;2;255;70;90m!\x1b[0m"
        next_p = []
        for px_f, py_f, vx_f, vy_f, life, pcol in particles:
            px_f += vx_f; py_f += vy_f; life -= 1
            if life > 0:
                next_p.append([px_f, py_f, vx_f, vy_f, life, pcol])
                ix, iy = int(round(px_f)) - 1, int(round(py_f)) - 1
                if 0 <= iy < bh - 2 and 0 <= ix < bw - 2:
                    grid[iy][ix] = f"{pcol}✦\x1b[0m"
        particles = next_p

        # Draw defender ship
        sy = bh - 3
        for dc, sch in enumerate("◢▲◣"):
            sx = ship_x - 2 + dc
            if 0 <= sy < bh - 2 and 0 <= sx < bw - 2:
                grid[sy][sx] = f"\x1b[38;2;80;255;180m{sch}\x1b[0m"

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r == 0:
                line_buf = "  \x1b[1;35m╔" + ("═" * (bw - 2)) + "╗\x1b[0m"
            elif r == bh - 1:
                line_buf = "  \x1b[1;35m╚" + ("═" * (bw - 2)) + "╝\x1b[0m"
            elif 1 <= r < bh - 1:
                line_buf = "  \x1b[1;35m║\x1b[0m" + "".join(grid[r - 1]) + "\x1b[1;35m║\x1b[0m"
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;36m [←/→ / A/D / Mouse]\x1b[0m\x1b[48;5;235m Move Defender  \x1b[1;33m[Space / Click]\x1b[0m\x1b[48;5;235m Fire Plasma  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Restart  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.03)

# ── GAME 8: NEON ARCADE PONG INSIDE LOGO (`ff game pong` / `ff pong`) ──
def run_pong_game():
    clear_mode_screen()
    bw, bh = 38, 17
    p_y = float(bh // 2 - 2)
    ai_y = float(bh // 2 - 2)
    pad_h = 4
    bx, by = float(bw // 2), float(bh // 2)
    vx, vy = 0.85, 0.42
    p_score, ai_score = 0, 0
    trail = []

    while not stop_flag:
        cols, rows = get_term_size()
        box_total_w = bw + 2
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("UP", "w", "W"):
                    p_y = max(1.0, p_y - 1.5)
                elif k in ("DOWN", "s", "S"):
                    p_y = min(float(bh - 1 - pad_h), p_y + 1.5)
                elif k in ("r", "R"):
                    p_score, ai_score = 0, 0
                    bx, by = float(bw // 2), float(bh // 2)
            elif ev[0] == "MOUSE":
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if btn == 64:
                    p_y = max(1.0, p_y - 1.2)
                elif btn == 65:
                    p_y = min(float(bh - 1 - pad_h), p_y + 1.2)
                else:
                    p_y = max(1.0, min(float(bh - 1 - pad_h), float(mr - (body_top + 1))))

        trail.append((int(round(bx)), int(round(by))))
        if len(trail) > 5:
            trail.pop(0)

        bx += vx
        by += vy
        if by <= 1.2:
            by = 1.2; vy = abs(vy)
        elif by >= bh - 2.2:
            by = bh - 2.2; vy = -abs(vy)

        # AI paddle tracks ball smoothly
        ai_center = ai_y + pad_h / 2.0
        if by > ai_center + 0.5:
            ai_y = min(float(bh - 1 - pad_h), ai_y + 0.36)
        elif by < ai_center - 0.5:
            ai_y = max(1.0, ai_y - 0.36)

        # Left player paddle collision
        if bx <= 3.2 and vx < 0:
            if p_y - 0.8 <= by <= p_y + pad_h + 0.4:
                bx = 3.2
                vx = min(1.35, abs(vx) * 1.05)
                vy = (by - (p_y + pad_h / 2.0)) * 0.35
            elif bx < 1.0:
                ai_score += 1
                bx, by = float(bw // 2), float(bh // 2)
                vx, vy = 0.82, random.choice([-0.38, 0.38])
                trail.clear()

        # Right AI paddle collision
        if bx >= bw - 4.2 and vx > 0:
            if ai_y - 0.8 <= by <= ai_y + pad_h + 0.4:
                bx = bw - 4.2
                vx = -min(1.35, abs(vx) * 1.05)
                vy = (by - (ai_y + pad_h / 2.0)) * 0.35
            elif bx > bw - 2.0:
                p_score += 1
                bx, by = float(bw // 2), float(bh // 2)
                vx, vy = -0.82, random.choice([-0.38, 0.38])
                trail.clear()

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;36mFASTFETCH NEON ARCADE PONG\x1b[0m  |  YOU: \x1b[1;32m{p_score}\x1b[0m  vs  FASTFETCH AI: \x1b[1;35m{ai_score}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        grid = [[" " for _ in range(bw - 2)] for _ in range(bh - 2)]
        for r_i in range(bh - 2):
            if r_i % 2 == 0:
                grid[r_i][(bw - 2) // 2] = "\x1b[2;36m┊\x1b[0m"
        for idx, (tx, ty) in enumerate(trail):
            if 1 <= ty < bh - 1 and 1 <= tx < bw - 1:
                grid[ty - 1][tx - 1] = "\x1b[38;2;80;160;220m·\x1b[0m" if idx < 3 else "\x1b[38;2;140;220;255m•\x1b[0m"
        py_i = int(round(p_y))
        ai_i = int(round(ai_y))
        for dy in range(pad_h):
            if 1 <= py_i + dy < bh - 1:
                grid[py_i + dy - 1][1] = "\x1b[38;2;80;255;160m█\x1b[0m"
            if 1 <= ai_i + dy < bh - 1:
                grid[ai_i + dy - 1][bw - 4] = "\x1b[38;2;255;90;180m█\x1b[0m"
        ibx, iby = int(round(bx)), int(round(by))
        if 1 <= iby < bh - 1 and 1 <= ibx < bw - 1:
            grid[iby - 1][ibx - 1] = "\x1b[38;2;255;245;100m●\x1b[0m"

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(bh, len(info_lines)))
        for r in range(total_h):
            if r == 0:
                line_buf = "  \x1b[1;36m╔" + ("═" * (bw - 2)) + "╗\x1b[0m"
            elif r == bh - 1:
                line_buf = "  \x1b[1;36m╚" + ("═" * (bw - 2)) + "╝\x1b[0m"
            elif 1 <= r < bh - 1:
                line_buf = "  \x1b[1;36m║\x1b[0m" + "".join(grid[r - 1]) + "\x1b[1;36m║\x1b[0m"
            else:
                line_buf = " " * box_total_w

            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;36m [W/S / ↑/↓ / Mouse / Wheel]\x1b[0m\x1b[48;5;235m Move Paddle  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m Reset Score  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.025)

# ── GAME 9: 2048 PUZZLE INSIDE LOGO (`ff game 2048` / `ff 2048`) ──
def run_2048_game():
    clear_mode_screen()
    board = [[0] * 4 for _ in range(4)]
    score = 0
    best = 0

    def add_tile():
        empty = [(r, c) for r in range(4) for c in range(4) if board[r][c] == 0]
        if empty:
            r, c = random.choice(empty)
            board[r][c] = 4 if random.random() < 0.12 else 2

    add_tile()
    add_tile()

    def slide_row_left(row):
        nonlocal score, best
        vals = [v for v in row if v != 0]
        merged = []
        i = 0
        while i < len(vals):
            if i + 1 < len(vals) and vals[i] == vals[i + 1]:
                nv = vals[i] * 2
                merged.append(nv)
                score += nv
                best = max(best, score)
                i += 2
            else:
                merged.append(vals[i])
                i += 1
        return merged + [0] * (4 - len(merged))

    def move_board(direction):
        nonlocal board
        old = [r[:] for r in board]
        if direction == "LEFT":
            board = [slide_row_left(r) for r in board]
        elif direction == "RIGHT":
            board = [ list(reversed(slide_row_left(list(reversed(r))))) for r in board ]
        elif direction == "UP":
            for c in range(4):
                col = slide_row_left([board[r][c] for r in range(4)])
                for r in range(4):
                    board[r][c] = col[r]
        elif direction == "DOWN":
            for c in range(4):
                col = list(reversed(slide_row_left([board[r][c] for r in range(3, -1, -1)])))
                for r in range(4):
                    board[r][c] = col[r]
        if board != old:
            add_tile()

    tile_styles = {
        0:    ("\x1b[48;2;28;32;42m\x1b[38;2;90;100;120m",  "   ·   "),
        2:    ("\x1b[48;2;55;75;110m\x1b[1;38;2;230;245;255m", "   2   "),
        4:    ("\x1b[48;2;45;115;135m\x1b[1;38;2;235;255;255m", "   4   "),
        8:    ("\x1b[48;2;45;155;115m\x1b[1;38;2;255;255;255m", "   8   "),
        16:   ("\x1b[48;2;115;165;45m\x1b[1;38;2;255;255;255m", "  16   "),
        32:   ("\x1b[48;2;195;140;35m\x1b[1;38;2;255;255;255m", "  32   "),
        64:   ("\x1b[48;2;220;85;45m\x1b[1;38;2;255;255;255m",  "  64   "),
        128:  ("\x1b[48;2;215;45;105m\x1b[1;38;2;255;255;255m", "  128  "),
        256:  ("\x1b[48;2;165;50;205m\x1b[1;38;2;255;255;255m", "  256  "),
        512:  ("\x1b[48;2;95;65;235m\x1b[1;38;2;255;255;255m",  "  512  "),
        1024: ("\x1b[48;2;40;175;235m\x1b[1;38;2;255;255;255m", " 1024  "),
        2048: ("\x1b[48;2;245;195;30m\x1b[1;38;2;20;20;20m",    " ★2048 "),
    }

    while not stop_flag:
        cols, rows = get_term_size()
        box_w = 34
        box_total_w = box_w + 2
        info_col = box_total_w + 4
        gap_spaces = " " * max(1, info_col - box_total_w - 1)
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT"):
                    return
                elif k in ("LEFT", "a", "A", "h", "H"):
                    move_board("LEFT")
                elif k in ("RIGHT", "d", "D", "l", "L"):
                    move_board("RIGHT")
                elif k in ("UP", "w", "W", "k", "K"):
                    move_board("UP")
                elif k in ("DOWN", "s", "S", "j", "J"):
                    move_board("DOWN")
                elif k in ("r", "R"):
                    board = [[0] * 4 for _ in range(4)]
                    score = 0
                    add_tile(); add_tile()

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            out.append(f" \x1b[1;33mFASTFETCH 2048 PUZZLE (INSIDE LOGO)\x1b[0m  |  Score: \x1b[1;32m{score}\x1b[0m  |  Best: \x1b[1;36m{best}\x1b[0m\x1b[K\r\n")
            out.append("\x1b[33m" + ("─" * min(cols - 1, 92)) + "\x1b[0m\x1b[K\r\n")

        # Build 14-row board view (4 tile rows * 3 lines each + top/bottom border)
        board_rows = ["  \x1b[1;36m╔" + ("═" * 32) + "╗\x1b[0m"]
        for tr in range(4):
            top_l = []
            mid_l = []
            bot_l = []
            for tc in range(4):
                val = board[tr][tc]
                st_col, label = tile_styles.get(val, ("\x1b[48;2;250;210;50m\x1b[1;30m", f"{val:^7d}"))
                top_l.append(f"{st_col}       \x1b[0m")
                mid_l.append(f"{st_col}{label}\x1b[0m")
                bot_l.append(f"{st_col}       \x1b[0m")
            board_rows.append("  \x1b[1;36m║\x1b[0m " + " ".join(top_l) + " \x1b[1;36m║\x1b[0m")
            board_rows.append("  \x1b[1;36m║\x1b[0m " + " ".join(mid_l) + " \x1b[1;36m║\x1b[0m")
            board_rows.append("  \x1b[1;36m║\x1b[0m " + " ".join(bot_l) + " \x1b[1;36m║\x1b[0m")
        board_rows.append("  \x1b[1;36m╚" + ("═" * 32) + "╝\x1b[0m")

        total_h = min((rows - 1) if clean_mode else (rows - 4), max(len(board_rows), len(info_lines)))
        for r in range(total_h):
            if r < len(board_rows):
                line_buf = board_rows[r]
            else:
                line_buf = " " * box_total_w
            line_buf += gap_spaces
            if r < len(info_lines):
                line_buf += format_info_line(info_lines[r], cols - info_col - 2)
            out.append(line_buf + "\x1b[K\r\n")

        footer = "\x1b[48;5;235m\x1b[1;36m [Arrow Keys / WASD / HJKL]\x1b[0m\x1b[48;5;235m Slide & Merge Tiles  \x1b[1;32m[r]\x1b[0m\x1b[48;5;235m New Board  \x1b[1;31m[q]\x1b[0m\x1b[48;5;235m Quit"
        finish_frame(out, total_h, rows, footer)
        time.sleep(0.03)

# ── MODE 10: UNIFIED INTERACTIVE CANVAS & MULTI-FX STAGE (`ff interact` / `ff sandbox`) ──
_MOD_KEY_ALIASES = {
    "os": "os", "osname": "os", "distro": "os",
    "host": "host", "kernel": "kernel", "uptime": "uptime",
    "packages": "packages", "pkgs": "packages", "shell": "shell",
    "display": "display", "resolution": "display", "de": "de", "wm": "wm",
    "wmtheme": "wmtheme", "theme": "theme", "icons": "icons", "font": "font",
    "cursor": "cursor", "terminal": "terminal", "terminalfont": "terminalfont",
    "termfont": "terminalfont", "terminalsize": "terminalsize", "terminaltheme": "terminaltheme",
    "cpu": "cpu", "cpuusage": "cpuusage", "gpu": "gpu",
    "memory": "memory", "ram": "memory", "swap": "swap", "disk": "disk",
    "diskio": "diskio", "physicaldisk": "physicaldisk", "physicalmemory": "physicalmemory",
    "battery": "battery", "poweradapter": "poweradapter",
    "localip": "localip", "publicip": "publicip", "wifi": "wifi", "dns": "dns",
    "datetime": "datetime", "date": "datetime", "locale": "locale",
    "vulkan": "vulkan", "opengl": "opengl", "opencl": "opencl",
    "users": "users", "sound": "sound", "audio": "sound",
    "bluetooth": "bluetooth", "camera": "camera", "gamepad": "gamepad",
    "weather": "weather", "wallpaper": "wallpaper", "player": "player", "media": "media",
    "processes": "processes", "loadavg": "loadavg", "initsystem": "initsystem",
    "board": "board", "bios": "bios", "chassis": "chassis", "bootmgr": "bootmgr",
    "brightness": "brightness", "lm": "lm", "btrfs": "btrfs", "zpool": "zpool",
}

def resolve_line_module(idx):
    if not (0 <= idx < len(info_lines)):
        return ("", None, "")
    cur = info_lines[idx]
    stripped = cur.strip()
    if ":" in cur:
        k_p = cur.split(":", 1)[0].strip()
        for ci, m in enumerate(mod_names):
            if m.startswith("custom:") and m[7:].strip().lower() == k_p.lower():
                return (m, ci, k_p)
        base_k = re.sub(r"\s*\([^)]*\)$", "", k_p).strip()
        norm = re.sub(r"[\s_\-]+", "", base_k.lower())
        norm_no_num = re.sub(r"\d+$", "", norm)
        canon = _MOD_KEY_ALIASES.get(norm) or _MOD_KEY_ALIASES.get(norm_no_num)
        if canon:
            for ci, m in enumerate(mod_names):
                if m == canon:
                    return (canon, ci, k_p)
            return (canon, None, k_p)
        if 0 <= idx < len(mod_names):
            return (mod_names[idx], idx, k_p)
        return ("", None, k_p)
    if stripped and set(stripped) <= set("-─═=_~*.") and "separator" in mod_names:
        return ("separator", mod_names.index("separator"), "separator")
    if idx == 0 and ("title" in mod_names or "@" in stripped):
        ci = mod_names.index("title") if "title" in mod_names else None
        return ("title", ci, "title")
    if "colors" in mod_names and (
        "██" in cur or "●" in cur or "◆" in cur or "▲" in cur or "★" in cur
        or idx >= len(info_lines) - 2
    ):
        ci = len(mod_names) - 1 - mod_names[::-1].index("colors")
        return ("colors", ci, "colors")
    if 0 <= idx < len(mod_names):
        return (mod_names[idx], idx, mod_names[idx])
    return ("", None, "")

def run_interact_sandbox():
    clear_mode_screen()
    cols, rows = get_term_size()
    sel = min(max(0, len(info_lines) - 1), max(0, int(fx_prefs.get("canvas_sel", min(2, max(0, len(info_lines) - 1))))))
    overlays = ["none", "rainbow", "matrix", "glitch", "fire", "wave"]
    cur_active = read_active_fx()
    ov_idx = overlays.index(cur_active) if cur_active in overlays else 0
    toast = "Unified Canvas: Click/↑↓ line [Enter]Edit [+]Add [x]Del [s]Shader [a]Toggle ffFX [Tab]FX"
    drops = [random.randint(-15, 30) for _ in range(250)]
    glyphs = "0123456789ABCDEF@#$%&*+"
    sparks = []

    def spawn_sparks(sx, sy):
        hue = random.random()
        for _ in range(18):
            sparks.append([float(sx), float(sy), random.uniform(-1.6, 1.6), random.uniform(-0.8, 0.8), random.choice(["✦", "*", "+", "·"]), (hue + random.uniform(-0.08, 0.08)) % 1.0, random.randint(10, 18)])

    def do_edit_line(target_idx):
        nonlocal sel, toast
        if not (0 <= target_idx < len(info_lines)):
            return
        cur_line = info_lines[target_idx]
        mod_guess, cfg_idx, k_p = resolve_line_module(target_idx)
        val_part = cur_line.split(":", 1)[1].strip() if ":" in cur_line else cur_line
        label_name = mod_guess[7:] if mod_guess.startswith("custom:") else (mod_guess or k_p or f"line {target_idx + 1}")
        hint = " (block/circle/diamond/triangle/star/off)" if mod_guess == "colors" else " (or 'auto' / 'off')"
        new_txt = prompt_inline_text(f"Set '{label_name}'{hint}", val_part)
        if new_txt is not None and new_txt != "":
            if mod_guess.startswith("custom:"):
                if new_txt.strip().lower() in ("off", "hide", "remove", "rm", "none") and cfg_idx is not None:
                    subprocess.run([self_bin, "_interact-del-idx", str(cfg_idx)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    toast = f"Removed custom '{k_p or label_name}' from `ff`"
                else:
                    subprocess.run([self_bin, "_interact-custom-set", str(cfg_idx if cfg_idx is not None else -1), k_p or label_name, new_txt], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    toast = f"Saved custom '{k_p or label_name}' -> {new_txt}"
            elif mod_guess:
                subprocess.run([self_bin, mod_guess, new_txt], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                toast = f"Saved: ff {mod_guess} \"{new_txt}\" (applies to `ff`)"
            else:
                subprocess.run([self_bin, "_interact-custom-set", "-1", k_p or f"Line {target_idx + 1}", new_txt], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                toast = f"Saved line to config -> {new_txt}"
            reload_canvas_state(reload_logo=True, reload_info=True)
            sel = min(sel, max(0, len(info_lines) - 1))
            fx_prefs["canvas_sel"] = sel; save_fx_prefs()
            spawn_sparks(logo_pad_left + logo_w + 6, body_top + sel)
        clear_mode_screen()

    while not stop_flag:
        t0 = time.monotonic()
        cols, rows = get_term_size()
        gap_spaces = " " * max(2, logo_pad_right)
        info_col = logo_pad_left + logo_w + len(gap_spaces) + 1
        for ev in poll_inputs():
            if ev[0] == "KEY":
                k = ev[1]
                if k in ("q", "Q", "ESC", "QUIT") or (clean_mode and k == "ENTER"):
                    return None
                elif not clean_mode:
                    if k == "TAB":
                        return "__NEXT_FX__"
                    elif k in ("UP", "k", "K"):
                        sel = (sel - 1) % max(1, len(info_lines))
                        fx_prefs["canvas_sel"] = sel; save_fx_prefs()
                    elif k in ("DOWN", "j", "J"):
                        sel = (sel + 1) % max(1, len(info_lines))
                        fx_prefs["canvas_sel"] = sel; save_fx_prefs()
                    elif k in ("a", "A"):
                        cur_fx_now = read_active_fx()
                        if cur_fx_now != "none":
                            save_active_fx("none")
                            toast = f"Normal 'ff' FX: OFF (instant fastfetch; [a] restores '{cur_fx_now}')"
                        else:
                            ov_cur = overlays[ov_idx]
                            tgt_fx = ov_cur if ov_cur != "none" else read_last_fx()
                            save_active_fx(tgt_fx)
                            if tgt_fx in overlays:
                                ov_idx = overlays.index(tgt_fx)
                            toast = f"Normal 'ff' FX: ON ({tgt_fx} on `ff`)"
                    elif k in ("s", "S"):
                        ov_idx = (ov_idx + 1) % len(overlays)
                        ov_name = overlays[ov_idx]
                        save_active_fx(ov_name)
                        toast = f"Saved `ff` shader: {ov_name.upper()} (applies on normal `ff`)" if ov_name != "none" else "Saved `ff` shader: OFF (normal fastfetch)"
                    elif k in ("o", "O"):
                        subprocess.run([self_bin, "logo", "random"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        try:
                            l_out = subprocess.check_output([self_bin, "logo"], stderr=subprocess.DEVNULL).decode("utf-8", errors="replace").strip()
                            toast = f"Saved logo: {l_out} ([z] Undo)"
                        except Exception:
                            toast = "Saved random logo!"
                        reload_canvas_state(reload_logo=True, reload_info=True)
                        clear_mode_screen()
                        spawn_sparks(max(4, logo_w // 2), 6)
                    elif k in ("t", "T"):
                        subprocess.run([self_bin, "color", "theme", "random"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        reload_canvas_state(reload_logo=True, reload_info=True)
                        toast = "Saved random color theme! ([z] Undo)"
                        spawn_sparks(max(4, logo_w // 2), 6)
                    elif k in ("+", "="):
                        add_txt = prompt_inline_text("Add module (e.g. weather, cpu, disk, colors, custom:Key:Val)", "")
                        if add_txt and add_txt.strip():
                            val = add_txt.strip()
                            if val.lower().startswith("custom:") and ":" in val[7:]:
                                ck, cv = val[7:].split(":", 1)
                                subprocess.run([self_bin, "_interact-custom-set", "-1", ck.strip(), cv.strip()], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            else:
                                subprocess.run([self_bin, "_interact-add", val], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = max(0, len(info_lines) - 1)
                            toast = f"Added '{val}' to config!"
                        clear_mode_screen()
                    elif k == "ENTER" or k in ("e", "E"):
                        do_edit_line(sel)
                    elif k in ("x", "X", "DEL"):
                        mod_guess, cfg_idx, _ = resolve_line_module(sel)
                        if cfg_idx is not None and 0 <= cfg_idx < len(mod_names):
                            subprocess.run([self_bin, "_interact-del-idx", str(cfg_idx)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = min(sel, max(0, len(info_lines) - 1))
                            toast = f"Removed '{mod_guess or 'module'}' from `ff` ([z] to undo)"
                            spawn_sparks(info_col + 4, body_top + sel)
                        elif mod_guess:
                            subprocess.run([self_bin, mod_guess, "off"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = min(sel, max(0, len(info_lines) - 1))
                            toast = f"Removed '{mod_guess}' from `ff` ([z] to undo)"
                            spawn_sparks(info_col + 4, body_top + sel)
                    elif k in ("z", "Z"):
                        subprocess.run([self_bin, "undo"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        reload_canvas_state(reload_logo=True, reload_info=True)
                        sel = min(sel, max(0, len(info_lines) - 1))
                        clear_mode_screen()
                        toast = "Undid last config change!"
                    elif k in ("[", "u", "U"):
                        mod_guess, cfg_idx, _ = resolve_line_module(sel)
                        if cfg_idx is not None and cfg_idx > 0:
                            subprocess.run([self_bin, "_interact-swap-idx", str(cfg_idx), str(cfg_idx - 1)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = max(0, sel - 1)
                            toast = f"Moved '{mod_guess}' up (saved to `ff`)"
                    elif k in ("]", "d", "D"):
                        mod_guess, cfg_idx, _ = resolve_line_module(sel)
                        if cfg_idx is not None and cfg_idx < len(mod_names) - 1:
                            subprocess.run([self_bin, "_interact-swap-idx", str(cfg_idx), str(cfg_idx + 1)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                            reload_canvas_state(reload_logo=True, reload_info=True)
                            sel = min(max(0, len(info_lines) - 1), sel + 1)
                            toast = f"Moved '{mod_guess}' down (saved to `ff`)"
                    elif k in ("g", "G"):
                        return "hand"
                    elif k == "3":
                        return "3d"
                    elif k in ("l", "L"):
                        return "laser"
                    elif k in ("c", "C"):
                        return "chomp"
                    elif k in ("p", "P"):
                        return "gravity"
                    elif k in ("v", "V"):
                        return "vortex"
                    elif k in ("w", "W", "f", "F"):
                        return "fireworks"
                    elif k in ("b", "B"):
                        return "pulse"
                    elif k in ("1", "2", "4", "5", "6", "7", "8", "9", "0"):
                        game_map = {
                            "1": ("doom", run_doom_game),
                            "2": ("snake", run_snake_game),
                            "4": ("breakout", run_breakout_game),
                            "5": ("tetris", run_tetris_game),
                            "6": ("invaders", run_invaders_game),
                            "7": ("2048", run_2048_game),
                            "8": ("pong", run_pong_game),
                            "9": ("flappy", run_flappy_game),
                            "0": ("life", run_life_game),
                        }
                        g_name, g_fn = game_map[k]
                        save_active_fx(g_name)
                        g_fn()
                        clear_mode_screen()
                        toast = f"Saved game '{g_name.upper()}' for `ff` ([a] toggles FX)"
            elif ev[0] == "MOUSE" and not clean_mode:
                btn, mc, mr, st = ev[1], ev[2], ev[3], ev[4]
                if btn == 64:
                    sel = (sel - 1) % max(1, len(info_lines))
                elif btn == 65:
                    sel = (sel + 1) % max(1, len(info_lines))
                elif st == "M" and (btn & 3) == 0:
                    if 0 <= mr - body_top < len(info_lines) and mc >= info_col - 2:
                        if sel == mr - body_top:
                            do_edit_line(sel)
                        else:
                            sel = mr - body_top
                    elif mc <= logo_pad_left + logo_w + 2:
                        return "3d"

        ov = overlays[ov_idx]
        max_avail = (rows - 1) if clean_mode else (rows - 5)
        max_h = min(max_avail, max(logo_h, len(info_lines)))
        if ov == "matrix":
            for c_i in range(min(len(drops), cols)):
                if c_i % 2 == 0:
                    drops[c_i] = (drops[c_i] + 1) % (max_h + 10)

        out = ["\x1b[?2026h\x1b[H"]
        if not clean_mode:
            ov_tag = f"  \x1b[1;35m[Shader: {ov.upper()}]\x1b[0m" if ov != "none" else ""
            ff_cur = read_active_fx()
            ff_tag = f"  \x1b[1;32m[ff FX: {ff_cur.upper()}]\x1b[0m" if ff_cur != "none" else "  \x1b[2m[ff FX: OFF]\x1b[0m"
            out.append(f" \x1b[1;36mFASTFETCH UNIFIED INTERACTIVE CANVAS\x1b[0m{ov_tag}{ff_tag}\x1b[K\r\n")
            out.append("\x1b[36m" + ("─" * min(cols - 1, 96)) + "\x1b[0m\x1b[K\r\n")

        for r in range(max_h):
            l_str = logo_grid[r] if r < logo_h else (" " * logo_w)
            is_sel = (not clean_mode) and (r == sel)
            ptr = "\x1b[1;33m▸\x1b[0m " if is_sel else "  "
            txt = info_lines[r][:max(10, cols - info_col - 4)] if r < len(info_lines) else ""
            raw_full = ((" " * logo_pad_left) + l_str + gap_spaces + ("  " + txt if r < len(info_lines) else ""))[:cols - 2]

            if ov == "none":
                line_buf = (" " * logo_pad_left) + render_logo_row(r) + gap_spaces
                if r < len(info_lines):
                    line_buf += format_info_line(txt, cols - info_col - 4, is_sel, ptr, row_idx=r)
                out.append(line_buf + "\x1b[K\r\n")
            else:
                shift_x = 0
                if ov == "wave":
                    shift_x = int(round(math.sin(t0 * 5.0 + r * 0.45) * 2.0))
                    if shift_x > 0: raw_full = (" " * shift_x) + raw_full
                    elif shift_x < 0: raw_full = raw_full[min(len(raw_full), -shift_x):]
                elif ov == "glitch" and random.random() < 0.14:
                    shift_x = random.choice([-2, 2])
                    if shift_x > 0: raw_full = (" " * shift_x) + raw_full
                    else: raw_full = raw_full[min(len(raw_full), -shift_x):]
                l_cells_r = logo_cells[r] if r < len(logo_cells) else []
                i_cells_r = info_ansi_cells[r] if r < len(info_ansi_cells) else []
                rendered = []
                bg = "\x1b[48;5;236m" if is_sel else ""
                for c, ch in enumerate(raw_full):
                    use_bg = bg if (is_sel and c >= info_col - 3) else ""
                    if ov == "matrix":
                        d_y = drops[c % len(drops)]
                        if ch != " ":
                            rendered.append(f"{use_bg}\x1b[1;32m{ch}\x1b[0m")
                        elif r == d_y:
                            rendered.append(f"{use_bg}\x1b[1;37m{random.choice(glyphs)}\x1b[0m")
                        elif 0 < d_y - r < 5:
                            rendered.append(f"{use_bg}\x1b[2;32m{random.choice(glyphs)}\x1b[0m")
                        else:
                            rendered.append(f"{use_bg} ")
                    elif ov in ("rainbow", "wave"):
                        if ch == " ":
                            rendered.append(f"{use_bg} ")
                        else:
                            hue = (c * 0.015 + r * 0.045 - t0 * 0.45) % 1.0
                            rc, gc, bc = hsv_to_rgb(hue, 0.85, 1.0)
                            rendered.append(f"{use_bg}{rgb_fg(rc, gc, bc)}{ch}\x1b[0m")
                    elif ov == "fire":
                        if ch == " ":
                            rendered.append(f"{use_bg} ")
                        else:
                            heat = max(0.0, min(1.0, (r / max(1.0, max_h - 1.0)) + math.sin(c * 0.35 + t0 * 8.0) * 0.2))
                            rendered.append(f"{use_bg}{rgb_fg(255, int(255 * min(1.0, heat * 1.35)), int(170 * max(0.0, heat - 0.65) * 2.5))}\x1b[1m{ch}\x1b[0m")
                    else:
                        if ch == " ":
                            rendered.append(f"{use_bg} ")
                        elif random.random() < 0.03:
                            rendered.append(f"{use_bg}\x1b[1;35m{random.choice(glyphs)}\x1b[0m")
                        else:
                            orig_c = c - shift_x
                            info_off = (info_col - 1) + 2
                            if logo_pad_left <= orig_c < logo_pad_left + logo_w and (orig_c - logo_pad_left) < len(l_cells_r):
                                col_s = l_cells_r[orig_c - logo_pad_left][1] or logo_c1_ansi
                            elif orig_c >= info_off and (orig_c - info_off) < len(i_cells_r):
                                col_s = i_cells_r[orig_c - info_off][1] or "\x1b[1;37m"
                            else:
                                col_s = logo_c1_ansi if orig_c < info_col - 1 else "\x1b[1;37m"
                            rendered.append(f"{use_bg}{col_s}{ch}\x1b[0m")
                out.append("".join(rendered) + "\x1b[K\r\n")

        next_sp = []
        sp_ymax = rows if clean_mode else (rows - 3)
        for sp in sparks:
            sp[0] += sp[2]; sp[1] += sp[3]; sp[3] += 0.05; sp[6] -= 1
            sx_i, sy_i = int(sp[0]), int(sp[1])
            if sp[6] > 0 and 2 <= sx_i < cols - 1 and body_top <= sy_i <= sp_ymax:
                rc, gc, bc = hsv_to_rgb(sp[5], 0.9, 1.0)
                out.append(f"\x1b[{sy_i};{sx_i}H{rgb_fg(rc, gc, bc)}\x1b[1m{sp[4]}\x1b[0m")
                next_sp.append(sp)
        sparks = next_sp

        if clean_mode:
            for r in range(body_top + max_h, rows + 1):
                out.append(f"\x1b[{r};1H\x1b[K")
            out.append("\x1b[0m\x1b[?2026l")
        else:
            for r in range(body_top + max_h, rows - 1):
                out.append(f"\x1b[{r};1H\x1b[K")
            out.append(f"\x1b[{rows-1};1H \x1b[1;32m{toast}\x1b[K\x1b[0m")
            out.append(f"\x1b[{rows};1H\x1b[48;5;235m\x1b[1;36m [Enter]\x1b[0m\x1b[48;5;235mEdit \x1b[1;32m[+/x]\x1b[0m\x1b[48;5;235mAdd/Del \x1b[1;32m[[/]]\x1b[0m\x1b[48;5;235mMove \x1b[1;35m[s]\x1b[0m\x1b[48;5;235mShader \x1b[1;32m[a]\x1b[0m\x1b[48;5;235mffFX \x1b[1;33m[o/t]\x1b[0m\x1b[48;5;235mRand \x1b[1;35m[g/3/b/p/v/l/f]\x1b[0m\x1b[48;5;235mFX \x1b[1;33m[1-9,0]\x1b[0m\x1b[48;5;235mGames \x1b[1;36m[Tab]\x1b[0m\x1b[48;5;235mFX \x1b[1;31m[q]\x1b[0m\x1b[48;5;235mQuit\x1b[K\x1b[0m\x1b[?2026l")
        write_tty("".join(out))
        time.sleep(0.028)

fx_cycle = ["hand", "3d", "gravity", "vortex", "laser", "chomp", "fireworks", "pulse", "matrix", "rainbow", "glitch", "fire", "wave"]
fx_aliases = {
    "grab": "hand", "claw": "hand", "snatch": "hand",
    "spin": "3d", "holo": "3d", "extrude": "3d", "cube": "3d",
    "eat": "chomp", "pacman": "chomp",
    "beam": "laser", "vaporize": "laser",
    "physics": "gravity", "shatter": "gravity", "fall": "gravity",
    "blackhole": "vortex", "singularity": "vortex", "galaxy": "vortex",
    "celebrate": "fireworks", "party": "fireworks", "sparks": "fireworks",
    "monitor": "pulse", "statsfx": "pulse", "sysmon": "pulse", "telemetry": "pulse",
    "rain": "matrix", "hacker": "matrix",
    "cyberpunk": "glitch", "crt": "glitch",
    "ripple": "wave", "flag": "wave",
    "flame": "fire", "burn": "fire",
    "prism": "rainbow", "rgb": "rainbow",
    "interact": "canvas", "sandbox": "canvas", "live": "canvas",
}

game_aliases = {
    "doom": "doom", "raycaster": "doom", "3dmaze": "doom", "wolf": "doom", "dungeon": "doom",
    "snake": "snake",
    "breakout": "breakout", "brick": "breakout", "bricks": "breakout",
    "tetris": "tetris", "blocks": "tetris",
    "invaders": "invaders", "spaceinvaders": "invaders", "space": "invaders", "galaga": "invaders",
    "2048": "2048", "tiles": "2048", "puzzle": "2048",
    "pong": "pong", "pingpong": "pong",
    "flappy": "flappy", "bird": "flappy", "tux": "flappy",
    "life": "life", "conway": "life",
}

def dispatch_game_name(gn):
    gn = game_aliases.get((gn or "").lower(), "")
    if gn == "snake": return run_snake_game()
    if gn == "breakout": return run_breakout_game()
    if gn == "pong": return run_pong_game()
    if gn == "tetris": return run_tetris_game()
    if gn == "doom": return run_doom_game()
    if gn == "invaders": return run_invaders_game()
    if gn == "2048": return run_2048_game()
    if gn == "flappy": return run_flappy_game()
    if gn == "life": return run_life_game()
    return None

def dispatch_fx_name(fn):
    fn = fx_aliases.get(fn, game_aliases.get(fn, fn))
    if fn in game_aliases: return dispatch_game_name(fn)
    if fn == "canvas": return run_interact_sandbox()
    if fn == "hand": return run_hand_fx()
    if fn == "3d": return run_3d_fx()
    if fn == "chomp": return run_chomp_fx()
    if fn == "laser": return run_laser_fx()
    if fn == "gravity": return run_gravity_fx()
    if fn == "vortex": return run_vortex_fx()
    if fn == "fireworks": return run_fireworks_fx()
    if fn == "pulse": return run_pulse_fx()
    if fn in ("matrix", "rainbow", "glitch", "fire", "wave"): return run_shader_fx(fn)
    return run_hand_fx()

try:
    enter_screen()
    if category == "game":
        if mode in game_aliases:
            dispatch_game_name(mode)
        else:
            run_doom_game()
    else:
        cur_cat = category
        cur_mode = fx_aliases.get(mode, game_aliases.get(mode, mode))
        if cur_cat == "fx" and cur_mode not in fx_cycle and cur_mode != "canvas" and cur_mode not in game_aliases:
            cur_mode = "hand"
        while not stop_flag:
            if cur_cat == "interact":
                res = run_interact_sandbox()
                if res is None:
                    break
                elif res == "__NEXT_FX__":
                    cur_cat, cur_mode = "fx", fx_cycle[0]
                    if persist_fx_route:
                        save_active_fx(cur_mode)
                elif res in fx_cycle:
                    cur_cat, cur_mode = "fx", res
                    if persist_fx_route:
                        save_active_fx(cur_mode)
                else:
                    break
            else:
                res = dispatch_fx_name(cur_mode)
                if res is None:
                    break
                elif res == "__SANDBOX__":
                    cur_cat = "interact"
                elif res == "__NEXT__":
                    nxt_i = (fx_cycle.index(cur_mode) + 1) % len(fx_cycle)
                    if nxt_i == 0 and category == "interact":
                        cur_cat = "interact"
                    else:
                        cur_mode = fx_cycle[nxt_i]
                        if persist_fx_route:
                            save_active_fx(cur_mode)
                else:
                    break
finally:
    leave_screen()
