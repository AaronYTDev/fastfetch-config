import subprocess, sys, time

cfg = sys.argv[1]
mods = sys.argv[2:]
results = []
for m in mods:
    t0 = time.perf_counter()
    try:
        subprocess.run(
            ["fastfetch", "--config", cfg, "--logo-type", "none", "--structure", m, "--pipe"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=5.0
        )
    except Exception:
        pass
    ms = (time.perf_counter() - t0) * 1000.0
    results.append((ms, m))

results.sort(reverse=True)
max_ms = max([r[0] for r in results] + [1.0])
total_ms = sum(r[0] for r in results)
print(f"\n  {'Module':<16} {'Latency':>9}   Bar")
print("  " + "-" * 48)
for ms, m in results:
    bar_w = max(1, int(round((ms / max_ms) * 20)))
    flag = "  [SLOW]" if ms >= 80.0 else ""
    bar = "#" * bar_w
    print(f"  {m:<16} {ms:7.1f} ms   {bar}{flag}")
print("  " + "-" * 48)
print(f"  Sum of individual module calls: {total_ms:.1f} ms")
if results and results[0][0] >= 80.0:
    print(f"  Tip: Removing slow module '{results[0][1]}' with 'ff {results[0][1]} off' speeds up startup.")
