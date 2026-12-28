import os, select, shutil, sys, termios, time, tty

DIGITS = {
    "0": ["█▀▀█", "█  █", "█  █", "█  █", "█▄▄█"],
    "1": ["  ▄█", "   █", "   █", "   █", "   █"],
    "2": ["█▀▀█", "   █", "▄▀▀█", "█   ", "█▄▄█"],
    "3": ["█▀▀█", "   █", " ▀▀█", "   █", "█▄▄█"],
    "4": ["█  █", "█  █", "█▄▄█", "   █", "   █"],
    "5": ["█▀▀▀", "█   ", "▀▀▀█", "   █", "█▄▄█"],
    "6": ["█▀▀▀", "█   ", "█▀▀█", "█  █", "█▄▄█"],
    "7": ["▀▀▀█", "   █", "  █ ", "  █ ", "  █ "],
    "8": ["█▀▀█", "█  █", "█▀▀█", "█  █", "█▄▄█"],
    "9": ["█▀▀█", "█  █", "█▄▄█", "   █", "▄▄▄█"],
    ":": ["    ", "  ▄ ", "    ", "  ▄ ", "    "],
    " ": ["    ", "    ", "    ", "    ", "    "],
}
ACCENTS = [
    ("cyan",     (56, 189, 248),  (125, 242, 255)),
    ("lavender", (140, 132, 224), (196, 167, 255)),
    ("emerald",  (52, 184, 138),  (80, 250, 165)),
    ("amber",    (226, 158, 64),  (255, 208, 112)),
    ("rose",     (226, 104, 136), (255, 122, 162)),
    ("mono",     (150, 158, 172), (240, 245, 250)),
]
init_acc = os.environ.get("FF_CLK_ACC", "cyan")
acc_idx = 0
for i, (n, _, _) in enumerate(ACCENTS):
    if n == init_acc:
        acc_idx = i
        break

use_24 = os.environ.get("FF_CLK_24", "1") == "1"
show_sec = True
once = os.environ.get("FF_CLK_ONCE", "0") == "1"

def mini_sys():
    try:
        la = os.getloadavg()[0]
    except Exception:
        la = 0.0
    mem_pct = 0.0
    try:
        info = {}
        with open("/proc/meminfo") as f:
            for ln in f:
                p = ln.split()
                if len(p) >= 2: info[p[0].rstrip(":")] = int(p[1])
        mt = info.get("MemTotal", 0)
        ma = info.get("MemAvailable", info.get("MemFree", 0))
        if mt > 0:
            mem_pct = (mt - ma) / mt * 100.0
    except Exception:
        pass
    return f"LOAD {la:.2f}   ·   RAM {mem_pct:.0f}%"

def render_lines():
    _, bdr_rgb, hi_rgb = ACCENTS[acc_idx]
    bdr = f"\033[38;2;{bdr_rgb[0]};{bdr_rgb[1]};{bdr_rgb[2]}m"
    hi = f"\033[1;38;2;{hi_rgb[0]};{hi_rgb[1]};{hi_rgb[2]}m"
    dim = "\033[38;2;125;135;152m"
    rst = "\033[0m"
    now = time.localtime()
    fmt = "%H:%M:%S" if (use_24 and show_sec) else ("%H:%M" if use_24 else ("%I:%M:%S" if show_sec else "%I:%M"))
    tstr = time.strftime(fmt, now)
    ampm = "" if use_24 else time.strftime(" %p", now)
    dstr = time.strftime("%A, %B %d, %Y", now)
    rows = [""] * 5
    for ch in tstr:
        g = DIGITS.get(ch, DIGITS[" "])
        for r in range(5):
            rows[r] += g[r] + " "
    out = [f"{hi}{r.rstrip()}{rst}" for r in rows]
    out.append("")
    out.append(f"{bdr}{dstr}{ampm}{rst}")
    out.append(f"{dim}{mini_sys()}{rst}")
    return out, len(rows[0].rstrip())

if once:
    lines, _ = render_lines()
    print()
    for ln in lines:
        print("  " + ln)
    print()
    sys.exit(0)

fd = sys.stdin.fileno()
old_tty = termios.tcgetattr(fd)
try:
    tty.setraw(fd)
    sys.stdout.write("\033[?1049h\033[?25l\033[2J")
    sys.stdout.flush()
    while True:
        cols, rows = shutil.get_terminal_size((80, 24))
        art, art_w = render_lines()
        top_pad = max(1, (rows - len(art) - 2) // 2)
        buf = ["\033[?2026h\033[2J"]
        for idx, line in enumerate(art):
            # Center clock art cleanly
            vis_w = art_w if idx < 5 else len(line) - line.count("\033") * 12
            if idx >= 5:
                # Accurate strip length
                clean = ""
                i = 0
                while i < len(line):
                    if line[i] == "\033" and i + 1 < len(line) and line[i+1] == "[":
                        i += 2
                        while i < len(line) and not ("@" <= line[i] <= "~"):
                            i += 1
                        i += 1
                    else:
                        clean += line[i]
                        i += 1
                vis_w = len(clean)
            left = max(1, (cols - vis_w) // 2)
            buf.append(f"\033[{top_pad + idx};{left}H{line}")
        hint = "[1/2] 12h/24h   [S] Seconds   [C] Accent   [Q/Esc] Exit"
        hleft = max(1, (cols - len(hint)) // 2)
        buf.append(f"\033[{max(1, rows - 1)};{hleft}H\033[2m{hint}\033[0m\033[?2026l")
        sys.stdout.write("".join(buf))
        sys.stdout.flush()

        rlist, _, _ = select.select([fd], [], [], 0.25)
        if rlist:
            ch = os.read(fd, 8)
            if ch in (b"q", b"Q", b"\x1b", b"\x03"):
                break
            elif ch in (b"1", b"2"):
                use_24 = not use_24
            elif ch in (b"s", b"S"):
                show_sec = not show_sec
            elif ch in (b"c", b"C"):
                acc_idx = (acc_idx + 1) % len(ACCENTS)
finally:
    termios.tcsetattr(fd, termios.TCSADRAIN, old_tty)
    sys.stdout.write("\033[?25h\033[?1049l")
    sys.stdout.flush()
