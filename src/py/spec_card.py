import getpass, json, os, platform, shutil, socket, subprocess, sys, time

acc_map = {
    "cyan":     ((56, 189, 248), (125, 242, 255)),
    "lavender": ((140, 132, 224), (196, 167, 255)),
    "emerald":  ((52, 184, 138), (80, 250, 165)),
    "amber":    ((226, 158, 64), (255, 208, 112)),
    "rose":     ((226, 104, 136), (255, 122, 162)),
    "mono":     ((130, 138, 152), (235, 240, 248)),
}
acc = os.environ.get("FF_CARD_ACC", "cyan")
c_bdr, c_hi = acc_map.get(acc, acc_map["cyan"])
BDR = f"\033[38;2;{c_bdr[0]};{c_bdr[1]};{c_bdr[2]}m"
HI  = f"\033[1;38;2;{c_hi[0]};{c_hi[1]};{c_hi[2]}m"
DIM = "\033[38;2;120;130;148m"
WHT = "\033[1;97m"
RST = "\033[0m"

def bar(pct, w=18):
    pct = max(0.0, min(100.0, float(pct)))
    fill = int(round(pct / 100.0 * w))
    if pct >= 85:
        rgb = (248, 113, 113)
    elif pct >= 65:
        rgb = (251, 191, 36)
    else:
        rgb = c_hi
    return f"\033[38;2;{rgb[0]};{rgb[1]};{rgb[2]}m{'━' * fill}\033[38;2;54;60;74m{'─' * (w - fill)}{RST}"

def strip_ansi(s):
    out = []
    i = 0
    n = len(s)
    while i < n:
        if s[i] == "\033" and i + 1 < n and s[i + 1] == "[":
            i += 2
            while i < n and not ("@" <= s[i] <= "~"):
                i += 1
            i += 1
        else:
            out.append(s[i])
            i += 1
    return "".join(out)

# Fast /proc metrics (zero artificial delay)
def read_cpu_pct():
    try:
        def snap():
            with open("/proc/stat") as f:
                p = f.readline().split()
            vals = [int(x) for x in p[1:9]]
            idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
            return idle, sum(vals)
        i1, t1 = snap()
        time.sleep(0.04)
        i2, t2 = snap()
        dt = max(1, t2 - t1)
        return max(0.0, min(100.0, (1.0 - (i2 - i1) / dt) * 100.0))
    except Exception:
        return 0.0

def read_mem():
    info = {}
    try:
        with open("/proc/meminfo") as f:
            for line in f:
                p = line.split()
                if len(p) >= 2:
                    info[p[0].rstrip(":")] = int(p[1])
    except Exception:
        pass
    tot = info.get("MemTotal", 0)
    avail = info.get("MemAvailable", info.get("MemFree", 0))
    used = max(0, tot - avail)
    gb = 1024.0 * 1024.0
    return used / gb, tot / gb, (used / tot * 100.0) if tot > 0 else 0.0

def read_os():
    try:
        with open("/etc/os-release") as f:
            for line in f:
                if line.startswith("PRETTY_NAME="):
                    return line.split("=", 1)[1].strip().strip('"')
    except Exception:
        pass
    return f"{platform.system()} {platform.release()}"

def read_uptime():
    try:
        sec = int(float(open("/proc/uptime").read().split()[0]))
        d, rem = divmod(sec, 86400)
        h, rem = divmod(rem, 3600)
        m, _ = divmod(rem, 60)
        parts = []
        if d: parts.append(f"{d}d")
        if h: parts.append(f"{h}h")
        parts.append(f"{m}m")
        return " ".join(parts)
    except Exception:
        return "n/a"

def read_battery():
    base = "/sys/class/power_supply"
    if os.path.isdir(base):
        for d in sorted(os.listdir(base)):
            if d.startswith("BAT"):
                cp = os.path.join(base, d, "capacity")
                sp = os.path.join(base, d, "status")
                if os.path.isfile(cp):
                    try:
                        return int(open(cp).read().strip()), (open(sp).read().strip() if os.path.isfile(sp) else "")
                    except Exception:
                        pass
    return None, ""

def read_top3():
    try:
        out = subprocess.check_output(
            ["ps", "-eo", "pcpu,pmem,comm", "--sort=-pcpu"],
            stderr=subprocess.DEVNULL, timeout=0.6
        ).decode("utf-8", errors="ignore").splitlines()
        res = []
        for ln in out[1:4]:
            p = ln.split(None, 2)
            if len(p) == 3:
                res.append((p[0], p[1], p[2][:18]))
        return res
    except Exception:
        return []

cpu_p = read_cpu_pct()
mem_u, mem_t, mem_p = read_mem()
try:
    stv = os.statvfs("/")
    dk_t = (stv.f_blocks * stv.f_frsize) / (1024.0 ** 3)
    dk_u = ((stv.f_blocks - stv.f_bfree) * stv.f_frsize) / (1024.0 ** 3)
    dk_p = (dk_u / dk_t * 100.0) if dk_t > 0 else 0.0
except Exception:
    dk_u = dk_t = dk_p = 0.0
try:
    la = os.getloadavg()
except Exception:
    la = (0.0, 0.0, 0.0)

bat_p, bat_s = read_battery()
cores = os.cpu_count() or 1
user = getpass.getuser()
host = socket.gethostname()
os_name = read_os()[:38]
kern = platform.release()[:24]
up_s = read_uptime()
procs = read_top3()

cfg = {}
try:
    cfg = json.loads(os.environ.get("FF_CARD_CFG", "{}"))
except Exception:
    cfg = {}
logo_src = (cfg.get("logo") or {}).get("source") or "auto"
logo_src = os.path.basename(str(logo_src))[:18] or "auto"
mod_cnt = len(cfg.get("modules") or [])
colors = (cfg.get("logo") or {}).get("color") or {}

swatches = []
for k in sorted(colors.keys()):
    val = str(colors[k]).strip().lstrip("#")
    if len(val) == 6 and all(ch in "0123456789abcdefABCDEF" for ch in val):
        r, g, b = int(val[0:2], 16), int(val[2:4], 16), int(val[4:6], 16)
        swatches.append(f"\033[38;2;{r};{g};{b}m██\033[0m")
if not swatches:
    for r, g, b in ((248,113,113),(251,191,36),(74,222,128),(56,189,248),(167,139,250),(244,114,182)):
        swatches.append(f"\033[38;2;{r};{g};{b}m██\033[0m")

W = 62
inner = W - 2
def row(text=""):
    vis = len(strip_ansi(text))
    pad = max(0, inner - 2 - vis)
    print(f"  {BDR}│{RST} {text}{' ' * pad} {BDR}│{RST}")

print()
print(f"  {BDR}╭{'─' * inner}╮{RST}")
row(f"{HI}{user}@{host}{RST}  {DIM}·  {os.environ.get('FF_CARD_VER', '')}{RST}")
row(f"{DIM}{os_name}  ({kern}){RST}")
print(f"  {DIM}├{'─' * inner}┤{RST}")
row(f"{HI}CPU {RST} {bar(cpu_p)}  {WHT}{cpu_p:4.1f}%{RST}  {DIM}{cores} cores  load {la[0]:.2f}{RST}")
row(f"{HI}MEM {RST} {bar(mem_p)}  {WHT}{mem_p:4.0f}%{RST}   {DIM}{mem_u:.1f} / {mem_t:.1f} GiB{RST}")
row(f"{HI}DSK {RST} {bar(dk_p)}  {WHT}{dk_p:4.0f}%{RST}   {DIM}{dk_u:.0f} / {dk_t:.0f} GiB (/){RST}")
if bat_p is not None:
    row(f"{HI}BAT {RST} {bar(bat_p)}  {WHT}{bat_p:4d}%{RST}   {DIM}{bat_s}{RST}")
row(f"{HI}UP  {RST} {WHT}{up_s:<14}{RST}  {DIM}logo:{logo_src}  mods:{mod_cnt}{RST}")
if procs:
    print(f"  {DIM}├{'─' * inner}┤{RST}")
    top_str = "   ".join(f"{WHT}{c}{RST} {DIM}{pc}%{RST}" for pc, _, c in procs[:3])
    row(f"{DIM}TOP {RST} {top_str}")
print(f"  {DIM}├{'─' * inner}┤{RST}")
row(f"{DIM}PAL {RST} {' '.join(swatches[:8])}   {DIM}accent:{acc}{RST}")
print(f"  {BDR}╰{'─' * inner}╯{RST}")
print()
