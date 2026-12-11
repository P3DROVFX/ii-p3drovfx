#!/usr/bin/env python3
"""Sample what the shell and Hyprland are doing during the first seconds of a boot.

Started by qs-guard.sh when ~/.cache/ii-boot-trace/enable exists (one boot per flag:
the flag is removed so a trace never runs unasked). It polls /proc every 20 ms for
--seconds and writes one TSV per run into ~/.cache/ii-boot-trace/:

  t_ms  proc  tid  comm  state  cpu_ms  majflt  syscall  wchan  read_kb

state/syscall/wchan say where a thread is when it is not running: poll/epoll (idle,
waiting on the compositor or a timer), futex (waiting on another thread, e.g. the
QML loader), D state or page-fault wchan (disk). PSI and whole-system CPU go in
rows with proc=sys. `boot-trace.py report <tsv>` summarises a trace.
"""

import os
import sys
import time
from pathlib import Path

TICK = os.sysconf("SC_CLK_TCK")
OUT = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "ii-boot-trace"
SYSCALLS = {0: "read", 7: "poll", 17: "pread64", 19: "readv", 202: "futex", 232: "epoll_wait",
            271: "ppoll", 281: "epoll_pwait", 441: "epoll_pwait2", 257: "openat", 262: "newfstatat",
            332: "statx", 89: "readlink", 9: "mmap", 1: "write", 20: "writev", 46: "sendmsg",
            47: "recvmsg", 45: "recvfrom", 35: "nanosleep", 230: "clock_nanosleep", 61: "wait4"}


def read(path):
    try:
        with open(path, "rb") as f:
            return f.read().decode(errors="replace")
    except OSError:
        return ""


def find(comm):
    for d in os.listdir("/proc"):
        if d.isdigit() and read(f"/proc/{d}/comm").strip() == comm:
            yield int(d)


def threads(pid, label, now, rows):
    io = read(f"/proc/{pid}/io")
    rkb = next((int(l.split()[1]) // 1024 for l in io.splitlines() if l.startswith("read_bytes")), -1)
    try:
        tids = os.listdir(f"/proc/{pid}/task")
    except OSError:
        return
    for tid in tids:
        stat = read(f"/proc/{pid}/task/{tid}/stat")
        if not stat:
            continue
        comm = stat[stat.index("(") + 1:stat.rindex(")")].replace(" ", "_")
        f = stat[stat.rindex(")") + 2:].split()
        cpu = (int(f[11]) + int(f[12])) * 1000 // TICK
        sc = read(f"/proc/{pid}/task/{tid}/syscall").split()
        name = "running" if not sc or sc[0] == "running" else SYSCALLS.get(int(sc[0]) if sc[0].lstrip("-").isdigit() else -1, sc[0])
        wchan = read(f"/proc/{pid}/task/{tid}/wchan").strip() or "-"
        rows.append(f"{now}\t{label}\t{tid}\t{comm}\t{f[0]}\t{cpu}\t{f[9]}\t{name}\t{wchan}\t{rkb}")


def psi(now, rows):
    vals = []
    for kind in ("cpu", "io", "memory"):
        line = read(f"/proc/pressure/{kind}").splitlines()
        vals.append(line[0].rsplit("total=", 1)[1] if line else "0")
    cpu = read("/proc/stat").splitlines()[0].split()[1:]
    busy = sum(map(int, cpu)) - int(cpu[3]) - int(cpu[4])
    rows.append(f"{now}\tsys\t0\tpsi_cpu_io_mem\t-\t{busy * 1000 // TICK}\t0\t{'/'.join(vals)}\t-\t-")


def trace(seconds):
    OUT.mkdir(parents=True, exist_ok=True)
    start = time.monotonic()
    path = OUT / time.strftime("%Y%m%d-%H%M%S.tsv")
    rows = [f"# start_wall={time.time():.3f} uptime={read('/proc/uptime').split()[0]}",
            "t_ms\tproc\ttid\tcomm\tstate\tcpu_ms\tmajflt\tsyscall\twchan\tread_kb"]
    hypr = next(find("Hyprland"), None)
    while time.monotonic() - start < seconds:
        now = round((time.monotonic() - start) * 1000)
        for pid in list(find("qs")) + list(find("quickshell")):
            threads(pid, "qs", now, rows)
        if hypr:
            threads(hypr, "hypr", now, rows)
        psi(now, rows)
        time.sleep(0.02)
    path.write_text("\n".join(rows) + "\n")
    print(path)


def report(path, until_ms=None):
    """Per qs main thread: how its wall time splits between states, per 500 ms bucket."""
    from collections import Counter, defaultdict
    buckets = defaultdict(Counter)
    cpu = {}
    rows = [l.split("\t") for l in Path(path).read_text().splitlines() if not l.startswith(("#", "t_ms"))]
    # `qs ipc` clients (the guard's liveness check) share the comm; the shell lives longest.
    mains = Counter(r[2] for r in rows if r[1] == "qs" and r[3] in ("qs", "quickshell"))
    shell = mains.most_common(1)[0][0] if mains else None
    for t, proc, tid, comm, state, c, majflt, sc, wchan, rkb in rows:
        if tid != shell:
            continue
        t = int(t)
        if until_ms and t > until_ms:
            break
        what = "RUN" if state == "R" else f"{state}:{sc}:{wchan}"
        buckets[t // 500][what] += 1
        cpu[t // 500] = (int(c), int(majflt), int(rkb))
    for b in sorted(buckets):
        total = sum(buckets[b].values())
        top = ", ".join(f"{k} {100 * v // total}%" for k, v in buckets[b].most_common(4))
        c, m, r = cpu[b]
        print(f"{b * 500:>6} ms  cpu={c:>5} ms majflt={m:>6} read={r:>6} KB | {top}")


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "report":
        report(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else None)
    else:
        trace(float(sys.argv[1]) if len(sys.argv) > 1 else 20)
