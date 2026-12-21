"""Exercise hotspot.sh against mocked nmcli/iw/pkexec, without touching the host."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "network" / "hotspot.sh"
SOURCE = "11111111-1111-1111-1111-111111111111"
UPLINK = "22222222-2222-2222-2222-222222222222"

MOCK = r"""
import fcntl
import json
import os
from pathlib import Path
import sys

name = Path(sys.argv[0]).name
args = sys.argv[1:]
env = os.environ
state = Path(env["MOCK_STATE"])
run_dir = Path(env["II_HOTSPOT_RUN_DIR"])
with (state / "calls").open("a") as log:
    log.write(json.dumps([name, *args]) + "\n")

if name == "iw":
    if args == ["dev", "wlan0", "info"]:
        print("wiphy 7\nchannel %s (%s MHz), width: 80 MHz" % (env["CHANNEL"], env["FREQ"]))
    elif args == ["phy", "phy7", "info"]:
        print("\t\t\t* %s.0 MHz [%s] (22.0 dBm)%s" % (env["FREQ"], env["CHANNEL"], env["CHANNEL_FLAGS"]))
        print("\tvalid interface combinations:")
        print("\t\t * " + env["COMBINATION"])
        print("\t\t   total <= 3, #channels <= 1")
        print("\tHT Capability overrides:")
    else:
        sys.exit(1)
elif name == "pkexec":
    if env["PKEXEC_RC"] != "0":
        sys.exit(int(env["PKEXEC_RC"]))
    # Stand-in for hotspot-root.sh run: hold the lock, report, wait for "stop".
    (state / "request").write_text(sys.stdin.read())
    token = args[args.index("run") + 1]
    lock = open(run_dir / "lock", "w")
    fcntl.flock(lock, fcntl.LOCK_EX)
    if env["HELPER_FAILS"]:
        (run_dir / "status").write_text(token + " failed " + env["HELPER_FAILS"] + "\n")
        sys.exit(1)
    os.mkfifo(run_dir / "control")
    (run_dir / "status").write_text(token + " running ii-hotspot-ap a 149 192.168.12.1\n")
    with open(run_dir / "control") as control:
        control.readline()
    os.unlink(run_dir / "control")
    (run_dir / "status").write_text(token + " stopped\n")
elif name in ("hostapd", "dnsmasq"):
    pass
elif args == ["-g", "UUID", "connection", "show", "--active"]:
    if env["WIFI"] == "connected":
        print(env["UPLINK"])
elif args == ["-t", "-f", "UUID,DEVICE", "connection", "show", "--active"]:
    if env["WIFI"] == "connected":
        print(env["UPLINK"] + ":wlan0")
elif args[:4] == ["-g", "GENERAL.STATE", "device", "show"]:
    print("100 (connected)" if env["WIFI"] == "connected" else "30 (disconnected)")
elif args[:4] == ["-g", "GENERAL.CONNECTION", "device", "show"]:
    print("Home")
elif args[:4] == ["-e", "no", "-g", "802-11-wireless.ssid,802-11-wireless.hidden,802-11-wireless-security.key-mgmt"]:
    print("My AP\nno\nwpa-psk")
elif args[:4] == ["-s", "-e", "no", "-g"]:
    print("hunter2hunter2")
elif args[:4] == ["--wait", "25", "connection", "up"]:
    if env["WIFI"] == "connected":
        sys.exit("would replace the active Wi-Fi connection")
else:
    sys.exit("unexpected command: " + repr(args))
"""


class HotspotTest(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.addCleanup(self.stop_helper)
        root = Path(self.directory.name)
        self.state = root / "state"
        self.run_dir = root / "run"
        self.runtime = root / "xdg"
        for path in (self.state, self.run_dir, self.runtime):
            path.mkdir()
        bin_dir = root / "bin"
        bin_dir.mkdir()
        dispatcher = bin_dir / "mock"
        dispatcher.write_text(f"#!{os.sys.executable}\n{MOCK}")
        dispatcher.chmod(0o755)
        for executable in ("iw", "nmcli", "pkexec", "hostapd", "dnsmasq"):
            (bin_dir / executable).symlink_to(dispatcher)
        self.env = {
            **os.environ,
            "PATH": f"{bin_dir}:{os.environ['PATH']}",
            "XDG_RUNTIME_DIR": str(self.runtime),
            "II_HOTSPOT_RUN_DIR": str(self.run_dir),
            # Never see the host's own hotspot interface or NetworkManager drop-in.
            "II_HOTSPOT_NET_DIR": str(root / "net"),
            "II_HOTSPOT_NM_CONF": str(root / "nm.conf"),
            "MOCK_STATE": str(self.state),
            "COMBINATION": "#{ managed } <= 1, #{ AP, P2P-GO } <= 1,",
            "CHANNEL": "149",
            "FREQ": "5745",
            "CHANNEL_FLAGS": "",
            "WIFI": "connected",
            "PKEXEC_RC": "0",
            "HELPER_FAILS": "",
            "UPLINK": UPLINK,
        }

    def stop_helper(self):
        control = self.run_dir / "control"
        if control.exists():
            with open(control, "w") as pipe:
                pipe.write("stop\n")
            time.sleep(0.3)

    def run_hotspot(self, *args):
        return subprocess.run(
            ["bash", str(SCRIPT), *args],
            env=self.env, capture_output=True, text=True, timeout=15,
        )

    def commands(self):
        calls = self.state / "calls"
        if not calls.exists():
            return []
        return [json.loads(line) for line in calls.read_text().splitlines()]

    def calls_to(self, name):
        return [command for command in self.commands() if command[0] == name]

    def activations(self):
        return [command for command in self.commands()
                if command[:5] == ["nmcli", "--wait", "25", "connection", "up"]]

    def test_connected_wifi_runs_hostapd_helper_and_keeps_the_client(self):
        result = self.run_hotspot("start", SOURCE, "wlan0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.activations(), [])
        [pkexec] = self.calls_to("pkexec")
        self.assertEqual(pkexec[-3:], ["wlan0", "149", "a"])
        request = (self.state / "request").read_text().splitlines()
        self.assertEqual(request, ["4d79204150", "wpa-psk", "no", "hunter2hunter2"])
        # The password must not sit in the runtime directory after the start.
        leftovers = {path.name for path in self.runtime.iterdir()} - {"ii-hotspot.lock", "ii-hotspot.log"}
        self.assertEqual(leftovers, set())
        self.assertNotIn("hunter2", " ".join(pkexec))

        self.assertEqual(self.run_hotspot("status").stdout.strip(), "ii-hotspot-ap a")

        result = self.run_hotspot("stop", SOURCE)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.run_hotspot("status").stdout.strip(), "")
        self.assertNotIn(["nmcli", "connection", "down", "uuid", UPLINK], self.commands())

    def test_adapter_without_concurrent_support_explains_the_way_out(self):
        self.env["COMBINATION"] = "#{ managed, AP } <= 1, #{ P2P-device } <= 1,"
        result = self.run_hotspot("start", SOURCE, "wlan0")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('cannot run an access point while connected to "Home"', result.stderr)
        self.assertEqual(self.calls_to("pkexec"), [])
        self.assertEqual(self.activations(), [])

    def test_no_ir_channel_is_refused_before_asking_for_approval(self):
        self.env.update(CHANNEL="36", FREQ="5180", CHANNEL_FLAGS=" (no IR)")
        result = self.run_hotspot("start", SOURCE, "wlan0")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("channel 36", result.stderr)
        self.assertEqual(self.calls_to("pkexec"), [])

    def test_helper_failure_reaches_the_user(self):
        self.env["HELPER_FAILS"] = "hostapd could not start the access point on channel 149."
        result = self.run_hotspot("start", SOURCE, "wlan0")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(result.stderr.strip(), "Error: hostapd could not start the access point on channel 149.")

    def test_cancelled_approval_is_reported(self):
        self.env["PKEXEC_RC"] = "126"
        result = self.run_hotspot("start", SOURCE, "wlan0")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("approval was cancelled", result.stderr)

    def test_disconnected_wifi_uses_networkmanager_on_the_adapter(self):
        self.env["WIFI"] = "disconnected"
        result = self.run_hotspot("start", SOURCE, "wlan0")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.activations(),
                         [["nmcli", "--wait", "25", "connection", "up", "uuid", SOURCE, "ifname", "wlan0"]])
        self.assertEqual(self.calls_to("pkexec"), [])


if __name__ == "__main__":
    unittest.main()
