"""What a controller says to the gaming mode, with events written by hand."""

import errno
import os
from pathlib import Path
import struct
import sys
import threading
import time
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "games"))

import gamepad as g  # noqa: E402

AXES = {g.STICK_X: (-32768, 32767), g.STICK_Y: (-32768, 32767), g.ABS_Z: (0, 255), g.ABS_RZ: (0, 255), g.HAT_X: (-1, 1), g.HAT_Y: (-1, 1)}


class PadTests(unittest.TestCase):
    def press(self, pad, code):
        out = pad.feed(g.EV_KEY, code, 1)
        pad.feed(g.EV_KEY, code, 0)
        return out

    def test_the_same_place_does_the_same_on_each_controller(self):
        xbox, sony, nintendo = (g.Pad(v, AXES) for v in (0x045E, g.SONY, g.NINTENDO))
        # Left and upper button: each driver has its own code for them.
        self.assertEqual([self.press(xbox, c) for c in (g.NORTH, g.WEST)], [["favorite"], ["search"]])
        self.assertEqual([self.press(sony, c) for c in (g.WEST, g.NORTH)], [["favorite"], ["search"]])
        # The one that says A accepts.
        self.assertEqual([self.press(p, g.SOUTH) for p in (xbox, sony, nintendo)], [["accept"], ["accept"], ["back"]])
        self.assertEqual(self.press(nintendo, g.EAST), ["accept"])
        self.assertEqual([xbox.kind, sony.kind, nintendo.kind, g.Pad(0x2DC8, AXES).kind], ["xbox", "playstation", "nintendo", "xbox"])

    def test_the_cross_and_the_stick(self):
        pad = g.Pad(0, AXES)
        self.assertEqual(pad.feed(g.EV_ABS, g.HAT_Y, -1), ["up"])
        self.assertEqual(pad.direction(), "up")
        self.assertEqual(pad.feed(g.EV_ABS, g.HAT_Y, 0), [])
        self.assertEqual(pad.direction(), "")
        self.assertEqual(pad.feed(g.EV_ABS, g.STICK_X, 9000), [])
        self.assertEqual(pad.feed(g.EV_ABS, g.STICK_X, 30000), ["right"])
        # Shaking near the limit is not many presses, and a diagonal does not change the direction.
        self.assertEqual([pad.feed(g.EV_ABS, g.STICK_X, v) for v in (17000, 20000, 15000)], [[], [], []])
        self.assertEqual(pad.feed(g.EV_ABS, g.STICK_X, 30000) + pad.feed(g.EV_ABS, g.STICK_Y, 29000), [])
        self.assertEqual(pad.feed(g.EV_ABS, g.STICK_X, 0), ["down"])
        pad.feed(g.EV_ABS, g.STICK_Y, 0)
        self.assertEqual(pad.direction(), "")

    def test_a_trigger_that_is_an_axis_and_a_button_is_one_press(self):
        pad = g.Pad(g.SONY, AXES)
        said = pad.feed(g.EV_KEY, g.TL2, 1)
        for value in (40, 130, 255, 100, 20):
            said += pad.feed(g.EV_ABS, g.ABS_Z, value)
        self.assertEqual(said + pad.feed(g.EV_KEY, g.TL2, 0), ["previous"])
        # Where the second stick uses those axes, the triggers are others.
        other = g.Pad(0, {**AXES, g.ABS_GAS: (0, 1023), g.ABS_BRAKE: (0, 1023)})
        self.assertEqual(other.feed(g.EV_ABS, g.ABS_RZ, 255) + other.feed(g.EV_ABS, g.ABS_GAS, 1023), ["next"])

    def test_what_was_held_when_it_came_back_is_not_a_press(self):
        pad = g.Pad(0, AXES)
        pad.start_over([g.SOUTH], {g.STICK_X: 32767})
        self.assertEqual(pad.feed(g.EV_KEY, g.SOUTH, 1) + pad.feed(g.EV_KEY, g.SOUTH, 0), [])
        self.assertEqual(pad.feed(g.EV_KEY, g.SOUTH, 1), ["accept"])


class ProcessTests(unittest.TestCase):
    """main(), over pipes in place of /dev/input and with the kernel's answers written here."""

    def setUp(self):
        import tempfile
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = tmp.name
        self.masks, self.keys_down, self.grabs = [], set(), []
        self.copies = set()
        (self.said_r, said_w), (ask_r, self.ask_w) = os.pipe(), os.pipe()
        real_read, real_write, real_poll = os.read, os.write, g.select.poll

        class Poll:
            def __init__(self):
                self.real = real_poll()
                self.register = lambda fd, what: self.real.register(ask_r if fd == 0 else fd, what)
                self.unregister = self.real.unregister

            def poll(self, wait):
                return [(0 if fd == ask_r else fd, what) for fd, what in self.real.poll(wait)]

        patches = (mock.patch.object(g.fcntl, "ioctl", self.ioctl), mock.patch.object(g, "news", lambda: None), mock.patch.object(g.select, "poll", Poll),
                   mock.patch.object(g.os, "read", lambda fd, n: real_read(ask_r if fd == 0 else fd, n)),
                   mock.patch.object(g.os, "write", lambda fd, d: real_write(said_w if fd == 1 else fd, d)))
        for patch in patches:
            patch.start()
            self.addCleanup(patch.stop)
        self.pads = {}
        self.text = b""
        self.thread = threading.Thread(target=g.main, args=(self.folder,), daemon=True)
        self.addCleanup(self.close)

    def close(self):
        os.close(self.ask_w)
        self.thread.join(5)
        self.assertFalse(self.thread.is_alive(), "it goes on without the gaming mode")

    def plug(self, name, keyboard=False):
        path = os.path.join(self.folder, name)
        os.mkfifo(path)
        self.pads[name] = os.open(path, os.O_RDWR | os.O_NONBLOCK)
        if keyboard:
            self.keyboard = os.stat(path).st_ino
        return self.pads[name]

    def ioctl(self, fd, request, data=b""):
        if request == g.EVIOCSMASK:
            self.masks.append(struct.unpack("IIQ", data)[:2])
            return data
        if request == g.EVIOCGID:
            return struct.pack("4H", 3, *(g.STEAM_COPY if os.fstat(fd).st_ino in self.copies else (0x045E, 1)), 1)
        if request == g.EVIOCGRAB:
            self.grabs.append((os.fstat(fd).st_ino, data))
            return 0
        if request == g.EVIOCGBIT_ABS:
            bits = bytearray(8)
            for code in AXES:
                bits[code >> 3] |= 1 << (code & 7)
            return bytes(bits)
        if request in (g.EVIOCGBIT_KEY, g.EVIOCGKEY):
            bits = bytearray(96)
            for code in ([g.SOUTH] if request == g.EVIOCGBIT_KEY else self.keys_down):
                if os.fstat(fd).st_ino != getattr(self, "keyboard", None):
                    bits[code >> 3] |= 1 << (code & 7)
            return bytes(bits)
        least, most = AXES[request - g.EVIOCGABS]
        return struct.pack("6i", 0 if least else least, least, most, 0, 0, 0)

    def send(self, fd, kind, code, value):
        os.write(fd, g.EVENT.pack(0, 0, kind, code, value) + g.EVENT.pack(0, 0, 0, 0, 0))

    def heard(self, count, seconds=3):
        limit = time.monotonic() + seconds
        os.set_blocking(self.said_r, False)
        while self.text.count(b"\n") < count and time.monotonic() < limit:
            try:
                self.text += os.read(self.said_r, 4096)
            except BlockingIOError:
                time.sleep(0.01)
        lines, self.text = self.text.decode().splitlines(), b""
        return lines

    def test_presses_repeats_and_who_it_is_for(self):
        self.plug("event0", keyboard=True)
        pad = self.plug("event1")
        self.thread.start()
        self.assertEqual(self.heard(1), ["pads xbox"])
        self.send(pad, g.EV_KEY, g.SOUTH, 1)
        self.send(pad, g.EV_KEY, g.SOUTH, 0)
        self.assertEqual(self.heard(1), ["press accept"])
        self.send(pad, g.EV_ABS, g.HAT_X, 1)
        self.assertEqual(self.heard(4)[:4], ["press right", "repeat right", "repeat right", "repeat right"])
        self.send(pad, g.EV_ABS, g.HAT_X, 0)
        time.sleep(0.15)
        self.heard(1, 0.1)
        os.write(self.ask_w, b"game\n")
        time.sleep(0.1)
        self.send(pad, g.EV_KEY, g.SOUTH, 1)
        self.send(pad, g.EV_KEY, g.SOUTH, 0)
        self.send(pad, g.EV_KEY, g.MODE, 1)
        self.assertEqual(self.heard(2, 0.4), ["press home"])
        self.assertEqual(self.masks, [(g.EV_KEY, 96), (g.EV_ABS, 8)] * 2)

    def until(self, what, seconds=3):
        limit = time.monotonic() + seconds
        while not what() and time.monotonic() < limit:
            time.sleep(0.01)
        return what()

    def test_the_game_does_not_hear_what_is_pressed_in_the_menu(self):
        real, copy = self.plug("event1"), self.plug("event2")
        one, two = (os.fstat(fd).st_ino for fd in (real, copy))
        self.copies.add(two)
        self.thread.start()
        # Steam's copy is not one more, and what it repeats is not said twice.
        self.assertEqual(self.heard(1), ["pads xbox"])
        os.write(self.ask_w, b"game\n")
        time.sleep(0.05)
        self.assertEqual(self.grabs, [])
        # With a button still down it waits: for the game it would stay down.
        self.keys_down = {g.MODE}
        os.write(self.ask_w, b"alone\n")
        time.sleep(0.2)
        self.assertEqual(self.grabs, [])
        self.keys_down = set()
        self.assertTrue(self.until(lambda: len(self.grabs) == 2))
        self.assertEqual(sorted(self.grabs), sorted([(one, 1), (two, 1)]))
        for pad in (real, copy):
            self.send(pad, g.EV_KEY, g.SOUTH, 1)
            self.send(pad, g.EV_KEY, g.SOUTH, 0)
        self.assertEqual(self.heard(2, 0.4), ["press accept"])
        # One that comes now is taken too, and all are given back.
        late = os.fstat(self.plug("event3")).st_ino
        self.assertTrue(self.until(lambda: (late, 1) in self.grabs, 5))
        os.write(self.ask_w, b"game\n")
        self.assertTrue(self.until(lambda: len(self.grabs) == 6))
        self.assertEqual({who for who, on in self.grabs if not on}, {one, two, late})

    def test_one_that_never_rests_is_taken_anyway(self):
        self.plug("event1")
        self.keys_down = {g.SOUTH}
        with mock.patch.object(g, "TAKE_ANYWAY", 0.3):
            self.thread.start()
            self.heard(1)
            os.write(self.ask_w, b"alone\n")
            self.assertTrue(self.until(lambda: self.grabs, 2))

    def test_steams_copy_is_read_when_it_is_all_there_is(self):
        pad = self.plug("event1")
        self.copies.add(os.fstat(pad).st_ino)
        self.thread.start()
        self.assertEqual(self.heard(1), ["pads xbox"])
        self.send(pad, g.EV_KEY, g.EAST, 1)
        self.assertEqual(self.heard(1), ["press back"])

    def test_one_that_is_taken_off_is_forgotten(self):
        pad = self.plug("event1")
        self.thread.start()
        self.assertEqual(self.heard(1), ["pads xbox"])
        real = g.os.read
        with mock.patch.object(g.os, "read", lambda fd, n: (_ for _ in ()).throw(OSError(errno.ENODEV, "gone")) if n == g.EVENT.size * 64 else real(fd, n)):
            self.send(pad, g.EV_KEY, g.SOUTH, 1)
            self.assertEqual(self.heard(1), ["pads"])
            os.unlink(os.path.join(self.folder, "event1"))


if __name__ == "__main__":
    unittest.main()
