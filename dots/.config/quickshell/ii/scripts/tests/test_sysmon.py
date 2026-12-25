#!/usr/bin/env python3
"""scripts/sysmon against computers that only exist as files (SYSMON_ROOT).

Run: python3 scripts/tests/test_sysmon.py
"""
import json
import os
import shutil
import signal
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BIN = ROOT / "scripts/sysmon/sysmon"
STATUS = """Name:\t{comm}
State:\tS (sleeping)
Tgid:\t{pid}
PPid:\t{ppid}
Uid:\t{uid}\t{uid}\t{uid}\t{uid}
VmRSS:\t{rss} kB
RssAnon:\t{rss} kB
RssFile:\t0 kB
RssShmem:\t0 kB
VmSwap:\t0 kB
Threads:\t2
"""


class Box:
    """A made-up /proc and /sys."""

    def __init__(self):
        self.root = Path(tempfile.mkdtemp(prefix="sysmon-"))
        self.state = self.root / "state"
        self.write("/proc/uptime", "5000.0 9000.0")
        self.write("/proc/sys/kernel/osrelease", "6.18.0")
        self.write("/proc/self/mountinfo", "")
        self.write("/proc/net/wireless", "h\nh\n")
        self.write("/etc/os-release", 'NAME="Test Linux"\nPRETTY_NAME="Test Linux 1"\nID=test\n')
        self.write("/etc/hostname", "box")
        self.write("/proc/meminfo", "MemTotal: 16000000 kB\nMemFree: 2000000 kB\nMemAvailable: 6000000 kB\n"
                   "Buffers: 100000 kB\nCached: 4000000 kB\nSReclaimable: 100000 kB\nShmem: 200000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n")
        self.cpu(4, 0)

    def write(self, path, text):
        p = self.root / path.lstrip("/")
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(str(text) + "\n")

    def cpu(self, n, busy):
        """n threads, with `busy` ticks of work in each."""
        rows = [f"cpu{i} {busy} 0 0 {10000 - busy} 0 0 0 0 0 0" for i in range(n)]
        self.write("/proc/stat", "\n".join([f"cpu  {busy * n} 0 0 {(10000 - busy) * n} 0 0 0 0 0 0", *rows, "btime 1700000000"]))
        self.write("/proc/cpuinfo", "\n".join(
            f"processor\t: {i}\nmodel name\t: Test CPU 9000\nphysical id\t: 0\ncore id\t: {i // 2}\ncpu MHz\t: 3000\n" for i in range(n)))
        self.write("/sys/devices/system/cpu/online", f"0-{n - 1}")

    def proc(self, pid, comm, ppid=1, uid=1000, rss=100000, start=100, ticks=0):
        d = f"/proc/{pid}"
        self.write(f"{d}/stat", f"{pid} ({comm}) S {ppid} {pid} {pid} 0 -1 0 0 0 0 0 {ticks} 0 0 0 20 0 2 0 {start} 0 {rss // 4} 0")
        self.write(f"{d}/statm", f"{rss} {rss // 4} 0 0 0 0 0")
        self.write(f"{d}/status", STATUS.format(pid=pid, comm=comm, ppid=ppid, uid=uid, rss=rss))
        self.write(f"{d}/comm", comm)
        self.write(f"{d}/cmdline", f"/usr/bin/{comm}")
        self.write(f"{d}/cgroup", "0::/user.slice")

    def battery(self, name, percent, status, **more):
        d = f"/sys/class/power_supply/{name}"
        for k, v in {"type": "Battery", "scope": "System", "present": 1, "capacity": percent, "status": status, "energy_full": 50000000,
                     "energy_full_design": 60000000, "energy_now": percent * 500000, "power_now": 10000000, "voltage_now": 12000000, **more}.items():
            self.write(f"{d}/{k}", v)

    def once(self):
        out = subprocess.run([BIN, "once", "--state", self.state], env={**os.environ, "SYSMON_ROOT": str(self.root)}, capture_output=True, text=True, timeout=20)
        return self.parse(out.stdout)

    @staticmethod
    def parse(text):
        messages = {}
        for line in text.splitlines():
            m = json.loads(line)
            messages[m["type"]] = m
        return messages

    def close(self):
        shutil.rmtree(self.root)


class Live:
    def __init__(self, box=None, state=None):
        env = {**os.environ, **({"SYSMON_ROOT": str(box.root)} if box else {})}
        self.state = state or tempfile.mkdtemp(prefix="sysmon-state-")
        self.p = subprocess.Popen([BIN, "live", "--interval", "500", "--state", self.state], env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)

    def say(self, line):
        self.p.stdin.write(line + "\n")
        self.p.stdin.flush()

    def until(self, test, limit=80):
        for _ in range(limit):
            m = json.loads(self.p.stdout.readline())
            if test(m):
                return m
        raise AssertionError("the message never came")

    def close(self):
        self.say("quit")
        self.p.wait(5)
        self.p.stdin.close()
        self.p.stdout.close()
        shutil.rmtree(self.state, ignore_errors=True)


@unittest.skipUnless(BIN.exists(), "run scripts/cpp-helpers.sh build sysmon first")
class SysmonTest(unittest.TestCase):
    def setUp(self):
        self.box = Box()
        self.addCleanup(self.box.close)

    def test_bare_machine_has_no_ghost_parts(self):
        m = self.box.once()
        self.assertEqual(m["machine"]["host"], "box")
        for kind in ("gpu", "npu", "disk", "net", "bat"):
            self.assertEqual(m["machine"][kind], [], kind)
        self.assertEqual(m["machine"]["cpu"][0]["threads"], 4)
        self.assertEqual(m["machine"]["mem"]["total"], 16000000 * 1024)

    def test_core_types(self):
        self.box.cpu(8, 0)
        self.box.write("/sys/devices/cpu_atom/cpus", "4-7")
        for c in range(4, 8):
            self.box.write(f"/sys/devices/system/cpu/cpu{c}/cache/index3/size", "24576K")
        groups = self.box.once()["machine"]["cpu"][0]["groups"]
        self.assertEqual([(g["kind"], g["cpus"]) for g in groups], [("performance", [0, 1, 2, 3]), ("efficiency", [4, 5, 6, 7])])

    def test_two_batteries_and_a_charge_limit(self):
        self.box.battery("BAT0", 80, "Not charging", charge_control_end_threshold=80, power_now=0)
        self.box.battery("BAT1", 40, "Discharging")
        self.box.write("/sys/class/power_supply/AC/type", "Mains")
        self.box.write("/sys/class/power_supply/AC/online", 1)
        m = self.box.once()
        bats = {b["id"]: b for b in m["tick"]["bat"]}
        self.assertEqual({k: b["percent"] for k, b in bats.items()}, {"BAT0": 80, "BAT1": 40})
        self.assertTrue(bats["BAT0"]["held"])
        self.assertFalse(bats["BAT1"]["held"])
        self.assertEqual(m["machine"]["bat"][0]["limit"], 80)
        self.assertEqual(bats["BAT1"]["power"], 10)

    def test_sleeping_card_is_not_read(self):
        dev = "/sys/class/drm/card0/device"
        for k, v in {"vendor": "0x1002", "device": "0x7480", "class": "0x030000", "power/runtime_status": "suspended", "gpu_busy_percent": 55,
                     "uevent": "DRIVER=amdgpu\nPCI_SLOT_NAME=0000:03:00.0"}.items():
            self.box.write(f"{dev}/{k}", v)
        self.box.write("/sys/bus/pci/drivers/amdgpu/bind", "")
        os.symlink("../../../../bus/pci/drivers/amdgpu", self.box.root / dev.lstrip("/") / "driver")
        m = self.box.once()
        self.assertEqual(len(m["machine"]["gpu"]), 1)
        g = m["tick"]["gpu"][0]
        self.assertEqual(g["state"], "sleep")
        self.assertIsNone(g["usage"])
        self.box.write(f"{dev}/power/runtime_status", "active")
        g = self.box.once()["tick"]["gpu"][0]
        self.assertEqual((g["state"], g["usage"]), ("ok", 55))

    def test_processes_group_under_their_program(self):
        self.box.proc(1, "systemd", ppid=0, uid=0)
        self.box.proc(200, "browser")
        self.box.proc(201, "browser", ppid=200)
        info = {r[0]: r for r in self.box.once()["tick"]["info"]}
        self.assertEqual(info[201][7], 200)

    def test_parts_that_leave_while_running(self):
        self.box.battery("BAT0", 50, "Discharging")
        live = Live(self.box)
        self.addCleanup(live.close)
        self.assertEqual(len(live.until(lambda m: m["type"] == "machine")["bat"]), 1)
        shutil.rmtree(self.box.root / "sys/class/power_supply/BAT0")
        live.say("rescan")
        self.assertEqual(live.until(lambda m: m["type"] == "machine")["bat"], [])

    def test_signals_only_reach_the_process_they_were_meant_for(self):
        child = subprocess.Popen(["sleep", "60"])
        self.addCleanup(lambda: child.poll() is None and child.kill())
        live = Live()
        self.addCleanup(live.close)
        live.say("want procs")
        row = live.until(lambda m: m["type"] == "tick" and any(r[0] == child.pid for r in m.get("info", [])))
        start = next(r[8] for r in row["info"] if r[0] == child.pid)
        live.say(f"signal TERM {child.pid}:{start + 1}")
        live.until(lambda m: m["type"] == "result")
        time.sleep(0.2)
        self.assertIsNone(child.poll(), "a recycled pid was signalled")
        live.say(f"signal TERM {child.pid}:{start}")
        live.until(lambda m: m["type"] == "result")
        self.assertEqual(child.wait(3), -signal.SIGTERM)

    def test_history_reads_back_what_was_recorded(self):
        self.box.state.mkdir()
        now = int(time.time())
        for back in range(30):
            t = now - back * 60
            f = self.box.state / (time.strftime("%Y%m%d", time.localtime(t)) + ".log")
            f.write_text(f"{t}|40|8000000000||||||bal\n" + (f.read_text() if f.exists() else ""))
        live = Live(self.box, self.box.state)
        self.addCleanup(live.close)
        live.say("history 1h")
        cpu = live.until(lambda m: m["type"] == "history")["cpu"]
        seen = [v for v in cpu if v is not None]
        self.assertEqual(set(seen), {40})
        self.assertTrue(25 <= len(seen) <= 32, len(seen))
        self.assertIsNone(cpu[0])

    def test_memory_counts_shared_pages_once_per_program(self):
        self.box.proc(200, "browser")
        self.box.proc(201, "browser", ppid=200)
        self.box.write("/proc/200/statm", "9000 1000 250 0 0 0 0")
        self.box.write("/proc/201/statm", "9000 2000 500 0 0 0 0")
        live = Live(self.box)
        self.addCleanup(live.close)
        live.say("want procs")
        page = os.sysconf("SC_PAGESIZE")
        rows = live.until(lambda m: m["type"] == "tick" and m.get("rows"))["rows"]
        self.assertEqual(next(r for r in rows if r[0] == 200)[2], (750 + 1500 + 500) * page)
        live.say("expand 200")
        kids = live.until(lambda m: m["type"] == "rows")["kids"]["200"]
        self.assertEqual([k[2] for k in kids], [1000 * page, 2000 * page])

    def test_tree_adds_up_each_branch(self):
        self.box.proc(300, "term")
        self.box.proc(301, "shell", ppid=300)
        self.box.proc(302, "editor", ppid=301)
        for pid, whole, shared in ((300, 1000, 200), (301, 500, 100), (302, 3000, 600)):
            self.box.write(f"/proc/{pid}/statm", f"9000 {whole} {shared} 0 0 0 0")
        live = Live(self.box)
        self.addCleanup(live.close)
        live.say("want procs,tree")
        page = os.sysconf("SC_PAGESIZE")
        tree = live.until(lambda m: m.get("tree"))["tree"]
        at = {r[0]: r for r in tree}
        order = [r[0] for r in tree]
        self.assertLess(order.index(300), order.index(301))
        self.assertEqual((at[300][2], at[300][6], at[300][8]), (1000 * page, 3, (800 + 400 + 2400 + 600) * page))
        self.assertEqual((at[302][2], at[302][6], at[302][8]), (3000 * page, 1, 3000 * page))
        live.say("want procs")
        self.assertNotIn("tree", live.until(lambda m: m["type"] == "tick" and m.get("rows")))

    def test_a_new_parent_is_told(self):
        self.box.proc(300, "term")
        self.box.proc(301, "shell", ppid=300)
        live = Live(self.box)
        self.addCleanup(live.close)
        parent = lambda m, up: any(i[0] == 301 and i[6] == up for i in m.get("info", []))
        live.until(lambda m: parent(m, 300))
        self.box.proc(301, "shell", ppid=1)
        live.until(lambda m: parent(m, 1))

    def test_memory_adds_up_to_the_whole(self):
        mem = self.box.once()["tick"]["mem"]
        self.assertLessEqual(mem["used"] + mem["cache"], 14000000 * 1024)

    def accessories(self, lines):
        self.box.state.mkdir()
        (self.box.state / "accessories.log").write_text("".join(f"{t}|AA:BB|{f}|{p}|audio-headset|Phones\n" for t, f, p in lines))
        live = Live(self.box, self.box.state)
        self.addCleanup(live.close)
        live.say("accessories")
        return live.until(lambda m: m["type"] == "accessories")["list"][0]

    def test_accessory_use_since_the_last_charge(self):
        now = int(time.time())
        t0 = now - 6000
        lines = [(t0 + i * 300, "cp" if i < 10 else "c", 90 - i) for i in range(20)]  # 95 min, half of it playing
        lines += [(t0 + 5700, "", 71), (now - 60, "c", 100)]
        d = self.accessories(lines)
        old, new = d["cycles"]
        self.assertEqual((old["from"], old["to"], old["connected"], old["played"]), (90, 71, 5700, 3000))
        self.assertEqual((new["from"], new["to"]), (100, 100))
        self.assertAlmostEqual(d["life"], 5700 / 19 * 100, delta=2)
        self.assertTrue(d["connected"])
        self.assertAlmostEqual(sum(x[0] for x in d["days"]), 3000, delta=1)

    def test_time_nobody_watched_is_not_use(self):
        now = int(time.time())
        d = self.accessories([(now - 9000, "cp", 80), (now - 8700, "cp", 80), (now - 4000, "c", 50), (now - 3900, "", "")])
        self.assertEqual((d["cycles"][0]["connected"], d["cycles"][0]["played"]), (400, 300))
        self.assertEqual((d["connected"], d["percent"]), (False, 50))


if __name__ == "__main__":
    unittest.main()
