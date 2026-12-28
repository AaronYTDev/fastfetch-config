import base64, os, re, select, signal, struct, subprocess, sys, tempfile, termios, time, zlib

src = sys.argv[1]
out_w, out_h = int(sys.argv[2]), int(sys.argv[3])
bw, bh = int(sys.argv[4]), int(sys.argv[5])
logo_row, logo_col = int(sys.argv[6]), int(sys.argv[7])
fps = max(1, min(120, int(sys.argv[8])))
aplayer = sys.argv[9]
shm_base = sys.argv[10]
loop_mode = int(sys.argv[11]) if len(sys.argv) > 11 else 1
vol = max(0, min(100, int(sys.argv[12]))) if len(sys.argv) > 12 else 100
logos_dir = sys.argv[13] if len(sys.argv) > 13 else ""
speed_opts = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]
try:
    req_spd = float(sys.argv[14]) if len(sys.argv) > 14 else 1.0
except Exception:
    req_spd = 1.0
spd_idx = min(range(len(speed_opts)), key=lambda i: abs(speed_opts[i] - req_spd))
hint_row = int(sys.argv[15]) if len(sys.argv) > 15 else 0
start_sec = sys.argv[16] if len(sys.argv) > 16 else ""
dur_sec = sys.argv[17] if len(sys.argv) > 17 else ""

frame_bytes = out_w * out_h * 3
frame_dt = 1.0 / fps
stop_flag = False

def _on_sig(signum, frame):
    global stop_flag
    stop_flag = True

signal.signal(signal.SIGINT, _on_sig)
signal.signal(signal.SIGTERM, _on_sig)
if hasattr(signal, "SIGHUP"):
    signal.signal(signal.SIGHUP, _on_sig)

work_dir = tempfile.mkdtemp(prefix="ff-k60-", dir=shm_base)
buf_paths = [os.path.join(work_dir, "a.rgb"), os.path.join(work_dir, "b.rgb")]
seqs = [
    f"\x1b[?2026h\x1b[s\x1b[{logo_row};{logo_col}H\x1b_Ga=T,f=24,t=f,i=42069,p=1,s={out_w},v={out_h},c={bw},r={bh},C=1,q=2;{base64.b64encode(p.encode()).decode('ascii')}\x1b\\\x1b[u\x1b[?2026l".encode("ascii")
    for p in buf_paths
]

def write_rgb_png(path, rgb_bytes, w, h):
    def _chunk(tag, data):
        return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    stride = w * 3
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw.extend(rgb_bytes[y * stride:(y + 1) * stride])
    png = bytearray(b"\x89PNG\r\n\x1a\n")
    png.extend(_chunk(b"IHDR", struct.pack("!IIBBBBB", w, h, 8, 2, 0, 0, 0)))
    png.extend(_chunk(b"IDAT", zlib.compress(bytes(raw), 6)))
    png.extend(_chunk(b"IEND", b""))
    with open(path, "wb") as pf:
        pf.write(png)

def read_exact(pipe, n):
    chunks = []
    rem = n
    while rem > 0 and not stop_flag:
        data = pipe.read(rem)
        if not data:
            return None
        chunks.append(data)
        rem -= len(data)
    if rem != 0:
        return None
    return b"".join(chunks) if len(chunks) > 1 else chunks[0]

def start_audio(spd):
    procs = []
    if not aplayer:
        return procs
    devnull = subprocess.DEVNULL
    try:
        if aplayer == "ffplay":
            floop = "0" if loop_mode else "1"
            cmd = ["ffplay", "-nodisp", "-vn", "-loglevel", "quiet", "-volume", str(vol), "-loop", floop]
            if start_sec: cmd += ["-ss", start_sec]
            if dur_sec: cmd += ["-t", dur_sec]
            if abs(spd - 1.0) > 0.01:
                cmd += ["-af", f"atempo={spd}"]
            cmd.append(src)
            procs.append(subprocess.Popen(cmd, stdin=devnull, stdout=devnull, stderr=devnull))
        elif aplayer == "mpv":
            mloop = "--loop-file=inf" if loop_mode else "--loop-file=no"
            mcmd = ["mpv", "--no-video", mloop, f"--volume={vol}", f"--speed={spd}", "--really-quiet", "--no-terminal"]
            if start_sec: mcmd.append(f"--start={start_sec}")
            if dur_sec: mcmd.append(f"--length={dur_sec}")
            mcmd.append(src)
            procs.append(subprocess.Popen(mcmd, stdin=devnull, stdout=devnull, stderr=devnull))
        elif aplayer == "cvlc":
            varg = "--loop" if loop_mode else "--play-and-exit"
            vcmd = ["cvlc", "--no-video", varg, f"--rate={spd}", "--quiet"]
            if start_sec: vcmd.append(f"--start-time={start_sec}")
            if dur_sec: vcmd.append(f"--run-time={dur_sec}")
            vcmd.append(src)
            procs.append(subprocess.Popen(vcmd, stdin=devnull, stdout=devnull, stderr=devnull))
        elif aplayer in ("paplay", "pw-play", "aplay"):
            sloop = "-1" if loop_mode else "0"
            af_flt = f"atempo={spd},volume={vol}/100" if abs(spd - 1.0) > 0.01 else f"volume={vol}/100"
            ac_ff = ["ffmpeg", "-v", "error", "-nostdin", "-stream_loop", sloop]
            if start_sec: ac_ff += ["-ss", start_sec]
            if dur_sec: ac_ff += ["-t", dur_sec]
            ac_ff += ["-i", src, "-vn", "-af", af_flt, "-f", "s16le", "-acodec", "pcm_s16le", "-ar", "44100", "-ac", "2", "-"]
            p1 = subprocess.Popen(ac_ff, stdin=devnull, stdout=subprocess.PIPE, stderr=devnull)
            if aplayer == "paplay":
                acmd = ["paplay", "--raw", "--format=s16le", "--rate=44100", "--channels=2"]
            elif aplayer == "pw-play":
                acmd = ["pw-play", "--raw", "--format=s16", "--rate=44100", "--channels=2", "-"]
            else:
                acmd = ["aplay", "-q", "-f", "S16_LE", "-r", "44100", "-c", "2", "-t", "raw", "-"]
            p2 = subprocess.Popen(acmd, stdin=p1.stdout, stdout=devnull, stderr=devnull)
            if p1.stdout:
                p1.stdout.close()
            procs.extend([p1, p2])
        elif aplayer == "afplay":
            af_cmd = 'trap "kill $ap 2>/dev/null; exit 0" TERM INT; while true; do afplay "$1" </dev/null >/dev/null 2>&1 & ap=$!; wait $ap || break; [ "$2" = "0" ] && break; done'
            procs.append(subprocess.Popen(
                ["bash", "-c", af_cmd, "_", src, str(loop_mode)],
                stdin=devnull, stdout=devnull, stderr=devnull
            ))
    except Exception:
        pass
    return procs

def stop_procs(procs, ff_p):
    for p in procs:
        try: p.terminate()
        except Exception: pass
    if ff_p is not None:
        try: ff_p.terminate()
        except Exception: pass
    for p in procs:
        try: p.wait(timeout=0.25)
        except Exception:
            try: p.kill()
            except Exception: pass
    if ff_p is not None:
        try: ff_p.wait(timeout=0.25)
        except Exception:
            try: ff_p.kill()
            except Exception: pass

def set_procs_paused(procs, ff_p, pause_state):
    sig = getattr(signal, "SIGSTOP", None) if pause_state else getattr(signal, "SIGCONT", None)
    if sig is None:
        return
    for p in procs:
        try:
            os.kill(p.pid, sig)
        except Exception:
            pass
    if ff_p is not None:
        try:
            os.kill(ff_p.pid, sig)
        except Exception:
            pass

def start_ffmpeg(spd):
    sloop = "-1" if loop_mode else "0"
    vf = f"setpts=PTS/{spd},fps={fps},scale={out_w}:{out_h}:flags=fast_bilinear,format=rgb24" if abs(spd - 1.0) > 0.01 else f"fps={fps},scale={out_w}:{out_h}:flags=fast_bilinear,format=rgb24"
    cmd = ["ffmpeg", "-v", "error", "-nostdin", "-stream_loop", sloop]
    if start_sec: cmd += ["-ss", start_sec]
    if dur_sec: cmd += ["-t", dur_sec]
    cmd += ["-i", src, "-vf", vf, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    return subprocess.Popen(
        cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        bufsize=frame_bytes * 4,
    )

def update_hint(msg):
    if tty_fd is not None and hint_row > 0:
        try:
            os.write(tty_fd, f"\x1b[s\x1b[{hint_row};1H\x1b[2m{msg}\x1b[0m\x1b[K\x1b[u".encode("utf-8", errors="ignore"))
        except Exception:
            pass

tty_fd = None
old_attrs = None
ff_proc = None
audio_procs = []

try:
    tty_fd = os.open("/dev/tty", os.O_RDWR)
    old_attrs = termios.tcgetattr(tty_fd)
    new_attrs = termios.tcgetattr(tty_fd)
    new_attrs[3] &= ~(termios.ICANON | termios.ECHO)
    new_attrs[6][termios.VMIN] = 0
    new_attrs[6][termios.VTIME] = 0
    termios.tcsetattr(tty_fd, termios.TCSADRAIN, new_attrs)

    cur_spd = speed_opts[spd_idx]
    ff_proc = start_ffmpeg(cur_spd)
    idx = 0
    t0 = None
    last_frame = None
    while not stop_flag:
        frame = read_exact(ff_proc.stdout, frame_bytes)
        if frame is None:
            break
        last_frame = frame
        if t0 is None:
            t0 = time.monotonic()
            audio_procs = start_audio(cur_spd)

        slot = idx & 1
        with open(buf_paths[slot], "wb") as bf:
            bf.write(frame)
        os.write(tty_fd, seqs[slot])
        idx += 1

        target = t0 + idx * frame_dt
        rem = target - time.monotonic()
        key_data = b""
        if rem > 0.001:
            r, _, _ = select.select([tty_fd], [], [], min(rem, 0.2))
            if r:
                key_data = os.read(tty_fd, 16)
        else:
            r, _, _ = select.select([tty_fd], [], [], 0)
            if r:
                key_data = os.read(tty_fd, 16)
            elif rem < -(frame_dt * 2.0):
                skipped = read_exact(ff_proc.stdout, frame_bytes)
                if skipped is None:
                    break
                last_frame = skipped
                idx += 1

        if key_data:
            if key_data in (b" ", b"p", b"P"):
                t_pause = time.monotonic()
                set_procs_paused(audio_procs, ff_proc, True)
                update_hint(f"  (PAUSED @ {cur_spd:g}x - [Space/p] resume  [q] stop)")
                while not stop_flag:
                    pr, _, _ = select.select([tty_fd], [], [], 0.2)
                    if pr:
                        pk = os.read(tty_fd, 16)
                        if pk in (b" ", b"p", b"P"):
                            set_procs_paused(audio_procs, ff_proc, False)
                            t0 += (time.monotonic() - t_pause)
                            update_hint(f"  (playing @ {fps}fps {cur_spd:g}x - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)")
                            break
                        else:
                            set_procs_paused(audio_procs, ff_proc, False)
                            stop_flag = True
                            break
                if stop_flag:
                    break
            elif key_data in (b"[", b"-", b"<", b"]", b"+", b"=", b">"):
                old_i = spd_idx
                if key_data in (b"[", b"-", b"<"):
                    spd_idx = max(0, spd_idx - 1)
                else:
                    spd_idx = min(len(speed_opts) - 1, spd_idx + 1)
                if spd_idx != old_i:
                    cur_spd = speed_opts[spd_idx]
                    stop_procs(audio_procs, ff_proc)
                    audio_procs = []
                    ff_proc = start_ffmpeg(cur_spd)
                    idx = 0
                    t0 = None
                update_hint(f"  (speed: {cur_spd:g}x @ {fps}fps - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)")
            elif key_data in (b"r", b"R"):
                stop_procs(audio_procs, ff_proc)
                audio_procs = []
                ff_proc = start_ffmpeg(cur_spd)
                idx = 0
                t0 = None
                update_hint(f"  (restarted @ {cur_spd:g}x - [Space] pause  [[/]] speed  [r] restart  [c] snap  [q] stop)")
            elif key_data in (b"c", b"C"):
                if last_frame is not None and logos_dir:
                    try:
                        os.makedirs(logos_dir, exist_ok=True)
                        base = re.sub(r"[^A-Za-z0-9._-]+", "_", os.path.splitext(os.path.basename(src))[0])[:28] or "video"
                        snap_name = f"snap_{base}_{int(time.time())}.png"
                        write_rgb_png(os.path.join(logos_dir, snap_name), last_frame, out_w, out_h)
                        update_hint(f"  (saved snapshot: logos/{snap_name})")
                    except Exception:
                        update_hint("  (snapshot failed)")
            else:
                break
finally:
    set_procs_paused(audio_procs, ff_proc, False)
    stop_procs(audio_procs, ff_proc)
    if tty_fd is not None:
        if old_attrs is not None:
            try:
                termios.tcsetattr(tty_fd, termios.TCSADRAIN, old_attrs)
            except Exception:
                pass
        try:
            os.close(tty_fd)
        except Exception:
            pass
    time.sleep(0.03)
    for p in buf_paths:
        try:
            os.unlink(p)
        except Exception:
            pass
    try:
        os.rmdir(work_dir)
    except Exception:
        pass
