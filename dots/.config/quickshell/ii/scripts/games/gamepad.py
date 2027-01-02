#!/usr/bin/env python3
"""Reads the controllers for the gaming mode, and says what was asked with them.

Started by apps/gamesHub/services/HubPad.qml as `python3 -I -S gamepad.py`. It imports only
what is built into Python, since it stays for as long as the gaming mode does.

Writes a line for each thing that happens:
    press NAME       up, down, left, right, accept, back, favorite, search, menu, details, undo,
                     previous, next, tabPrevious, tabNext, home
    repeat NAME      a direction that is being held
    pads [KIND ...]  the controllers that are connected: xbox, playstation or nintendo

Reads a line to know who the controller is for:
    hub     the gaming mode is in front
    alone   the same with a game open, which would hear every button too: games read the
            controller with or without the focus. Nobody else gets it until the next line
    game    the game is. Only the middle button is read, and the kernel does not even wake
            this process for the rest: a stick sends up to a thousand events a second

Steam makes a second controller out of each one, for its games. It repeats the first, so it
is not read, and is only kept from the game with the others.
"""

import array
import errno
import fcntl
import os
import select
import struct
import sys
import time

import _socket

EV_SYN, EV_KEY, EV_ABS = 0, 1, 3
SYN_DROPPED = 3
SOUTH, EAST, NORTH, WEST = 0x130, 0x131, 0x133, 0x134
TL, TR, TL2, TR2, SELECT, START, MODE, THUMBR = 0x136, 0x137, 0x138, 0x139, 0x13A, 0x13B, 0x13C, 0x13E
DPAD = {0x220: "up", 0x221: "down", 0x222: "left", 0x223: "right"}
STICK_X, STICK_Y, ABS_Z, RIGHT_X, RIGHT_Y, ABS_RZ, ABS_GAS, ABS_BRAKE, HAT_X, HAT_Y = 0, 1, 2, 3, 4, 5, 9, 10, 0x10, 0x11

EVIOCGID = 0x80084502
EVIOCGKEY = 0x80604518
EVIOCGBIT_KEY = 0x80604521
EVIOCGBIT_ABS = 0x80084523
EVIOCGABS = 0x80184540
EVIOCSMASK = 0x40104593
EVIOCGRAB = 0x40044590
EVENT = struct.Struct("llHHi")
KEY_BYTES, ABS_BYTES = 96, 8

REPEAT_AFTER, REPEAT_EVERY = 0.4, 0.08
PUSHED, RELEASED = 0.55, 0.35  # of a stick's way
PULLED, LET_GO = 0.5, 0.3      # of a trigger's
DIRECTIONS = ("up", "down", "left", "right")
SONY, NINTENDO = 0x054C, 0x057E
STEAM_COPY = (0x28DE, 0x11FF)
AT_REST = 0.12        # of an axis' way
TAKE_ANYWAY = 1.5     # seconds: a stick that never rests


def bit(bits: bytes, number: int) -> bool:
    return bool(bits[number >> 3] >> (number & 7) & 1)


class Pad:
    """What one controller says, as names. Knows nothing of files, so that it can be tested."""

    def __init__(self, vendor: int, axes: dict[int, tuple[int, int]]):
        """`axes` has the least and the most of each axis that exists."""
        self.kind = {SONY: "playstation", NINTENDO: "nintendo"}.get(vendor, "xbox")
        self.axes = axes
        self.buttons = {SOUTH: "accept", EAST: "back", TL: "tabPrevious", TR: "tabNext", TL2: "previous", TR2: "next",
                        SELECT: "undo", START: "menu", THUMBR: "details", MODE: "home", **DPAD}
        # The kernel calls them by the place they are in, and most drivers by the letter on them:
        # on an Xbox controller, NORTH is the X, which is on the left.
        if self.kind == "xbox":
            self.buttons.update({NORTH: "favorite", WEST: "search"})
        else:
            self.buttons.update({NORTH: "search", WEST: "favorite"})
        if self.kind == "nintendo":
            # The A is on the right there, and it is the one that accepts.
            self.buttons.update({SOUTH: "back", EAST: "accept"})
        if ABS_BRAKE in axes:
            self.triggers = {ABS_BRAKE: "previous", ABS_GAS: "next"}
        else:
            self.triggers = {ABS_Z: "previous", ABS_RZ: "next"}
        self.stick = {STICK_X: 0.0, STICK_Y: 0.0}
        # What is held, by where it comes from. A name that comes from two places is pressed once.
        self.held: dict[object, str] = {}

    def feed(self, kind: int, code: int, value: int) -> list[str]:
        """The names that are pressed with this event."""
        if kind == EV_KEY and code in self.buttons:
            return self._set(code, self.buttons[code] if value else "")
        if kind != EV_ABS:
            return []
        if code in (HAT_X, HAT_Y):
            names = ("left", "right") if code == HAT_X else ("up", "down")
            return self._set(code, names[value > 0] if value else "")
        if code in self.stick:
            return self._push(code, value)
        if code in self.triggers and code in self.axes:
            # Some say it as a button too, and those are the same press.
            least, most = self.axes[code]
            way = (value - least) / max(1, most - least)
            name = self.triggers[code]
            if way >= PULLED or (way > LET_GO and self.held.get(code)):
                return self._set(code, name)
            return self._set(code, "")
        return []

    def _push(self, code: int, value: int) -> list[str]:
        least, most = self.axes.get(code, (-32768, 32767))
        self.stick[code] = (value - least) / max(1, most - least) * 2 - 1
        x, y = self.stick[STICK_X], self.stick[STICK_Y]
        far = max(abs(x), abs(y))
        now = self.held.get("stick", "")
        if far < (RELEASED if now else PUSHED):
            return self._set("stick", "")
        # Across, the direction it already had goes on: it does not jump between two.
        if now and abs(abs(x) - abs(y)) < 0.15:
            return []
        name = ("left", "right")[x > 0] if abs(x) > abs(y) else ("up", "down")[y > 0]
        return self._set("stick", name)

    def _set(self, where: object, name: str) -> list[str]:
        if self.held.get(where, "") == name:
            return []
        new = bool(name) and name not in self.held.values()
        if name:
            self.held[where] = name
        else:
            self.held.pop(where, None)
        return [name] if new else []

    def start_over(self, pressed: list[int], axes: dict[int, int]) -> None:
        """Takes what is held now as already known, so that closing a game with a button does not press it here."""
        self.held.clear()
        for code in pressed:
            self.feed(EV_KEY, code, 1)
        for code, value in axes.items():
            self.feed(EV_ABS, code, value)

    def direction(self) -> str:
        return next((name for name in self.held.values() if name in DIRECTIONS), "")


class Device:
    """A controller that is open."""

    def __init__(self, path: str):
        self.path, self.fd = path, os.open(path, os.O_RDONLY | os.O_NONBLOCK | os.O_CLOEXEC)
        try:
            keys = fcntl.ioctl(self.fd, EVIOCGBIT_KEY, bytes(KEY_BYTES))
            if not bit(keys, SOUTH):
                raise OSError(errno.ENODEV, "not a controller")
            _, vendor, product, _ = struct.unpack("4H", fcntl.ioctl(self.fd, EVIOCGID, bytes(8)))
            self.copy = (vendor, product) == STEAM_COPY
            self.heard, self.taken = not self.copy, False
            there = fcntl.ioctl(self.fd, EVIOCGBIT_ABS, bytes(ABS_BYTES))
            self.codes = [c for c in (STICK_X, STICK_Y, ABS_Z, RIGHT_X, RIGHT_Y, ABS_RZ, ABS_GAS, ABS_BRAKE, HAT_X, HAT_Y) if bit(there, c)]
            self.pad = Pad(vendor, {c: self._axis(c)[1:3] for c in self.codes})
        except BaseException:
            os.close(self.fd)
            raise

    def _axis(self, code: int) -> tuple:
        return struct.unpack("6i", fcntl.ioctl(self.fd, EVIOCGABS + code, bytes(24)))

    def listen(self, everything: bool) -> None:
        everything = everything and self.heard
        keys = bytearray(KEY_BYTES)
        if everything:
            keys[:] = b"\xff" * KEY_BYTES
        elif self.heard:
            keys[MODE >> 3] |= 1 << (MODE & 7)
        for kind, codes in ((EV_KEY, keys), (EV_ABS, bytearray((b"\xff" if everything else b"\0") * ABS_BYTES))):
            held = array.array("B", codes)
            try:
                fcntl.ioctl(self.fd, EVIOCSMASK, struct.pack("IIQ", kind, len(held), held.buffer_info()[0]))
            except OSError:
                pass  # a kernel without it: the events come, and main() does not pass them on
        self.again()

    def again(self) -> None:
        try:
            while os.read(self.fd, EVENT.size * 64):
                pass
        except BlockingIOError:
            pass
        keys = fcntl.ioctl(self.fd, EVIOCGKEY, bytes(KEY_BYTES))
        self.pad.start_over([c for c in self.pad.buttons if bit(keys, c)], {c: self._axis(c)[0] for c in self.codes})

    def at_rest(self) -> bool:
        """Taken from the game with a button down, that button would stay down for it."""
        keys = fcntl.ioctl(self.fd, EVIOCGKEY, bytes(KEY_BYTES))
        if any(bit(keys, c) for c in (*range(0x120, 0x140), *DPAD)):
            return False
        for code in self.codes:
            value, least, most = self._axis(code)[:3]
            way = (value - least) / max(1, most - least)
            if (way if code in self.pad.triggers else abs(way - 0.5)) > AT_REST:
                return False
        return True

    def take(self, on: bool) -> None:
        if on != self.taken:
            self.taken = on
            try:
                fcntl.ioctl(self.fd, EVIOCGRAB, int(on))
            except OSError:
                pass  # somebody else has it: the game does not hear it either

    def read(self) -> list[str]:
        out, data = [], os.read(self.fd, EVENT.size * 64)
        for _, _, kind, code, value in EVENT.iter_unpack(data):
            if kind == EV_SYN and code == SYN_DROPPED:
                self.again()
                break
            out += self.pad.feed(kind, code, value)
        return out

    def close(self) -> None:
        os.close(self.fd)


def news():
    """A socket where the kernel's devices are announced, or None."""
    try:
        sock = _socket.socket(16, 3, 15)  # AF_NETLINK, SOCK_RAW, NETLINK_KOBJECT_UEVENT
        # 2 is udev, which speaks once the person may open the device. 1 is the kernel itself.
        sock.bind((0, 2))
        sock.setblocking(False)
        return sock
    except OSError:
        return None


def look(folder: str, devices: dict[str, Device]) -> bool:
    """Opens the controllers that came and closes the ones that went. True when something changed."""
    try:
        now = {os.path.join(folder, n) for n in os.listdir(folder) if n.startswith("event")}
    except OSError:
        now = set()
    changed = False
    for path in [p for p in devices if p not in now]:
        devices.pop(path).close()
        changed = True
    for path in sorted(now - devices.keys()):
        try:
            devices[path] = Device(path)
            changed = True
        except OSError:
            continue  # a keyboard, a mouse, or something that is not for this person
    return changed


def main(folder: str = "/dev/input") -> None:
    devices: dict[str, Device] = {}
    everything, alone, commands = True, False, b""
    take_by = 0.0  # while there is a controller to take from the game
    sock = news()
    poll = select.poll()
    poll.register(0, select.POLLIN)
    if sock:
        poll.register(sock.fileno(), select.POLLIN)

    def say(*words: str) -> None:
        os.write(1, (" ".join(words) + "\n").encode())

    def find(first: bool = False) -> None:
        before = {d.fd for d in devices.values()}
        if look(folder, devices) or first:
            now = {d.fd for d in devices.values()}
            for fd in before - now:
                try:
                    poll.unregister(fd)
                except KeyError:
                    pass
            # The copy is all there is where Steam hides the real one.
            real = any(not d.copy for d in devices.values())
            for device in devices.values():
                heard = not (device.copy and real)
                if device.fd not in before or heard != device.heard:
                    device.heard = heard
                    device.listen(everything)
                # Registering again is harmless, and a number can have gone to another device.
                poll.register(device.fd, select.POLLIN)
            count()

    def count() -> None:
        say("pads", *(d.pad.kind for d in devices.values() if d.heard))

    def drop(device: Device) -> None:
        poll.unregister(device.fd)
        devices.pop(device.path).close()
        count()

    find(True)
    held, when = "", 0.0
    look_again = 0.0 if sock else time.monotonic() + 3
    while True:
        limits = [t for t in (when if held else 0.0, look_again, take_by and min(take_by, time.monotonic() + 0.05)) if t]
        wait = max(0, int((min(limits) - time.monotonic()) * 1000) + 1) if limits else None
        ready = dict(poll.poll(wait))
        now = time.monotonic()

        if 0 in ready:
            read = os.read(0, 4096)
            if not read:
                return  # the gaming mode is gone
            commands += read
            while b"\n" in commands:
                line, _, commands = commands.partition(b"\n")
                word = line.strip()
                if word not in (b"hub", b"alone", b"game"):
                    continue
                if alone != (word == b"alone"):
                    alone = not alone
                    take_by = now + TAKE_ANYWAY if alone else 0.0
                    for device in devices.values() if not alone else ():
                        device.take(False)
                if everything != (word != b"game"):
                    everything = not everything
                    for device in devices.values():
                        device.listen(everything)
        if sock and sock.fileno() in ready:
            try:
                while b"input" in sock.recv(65536):
                    look_again = now + 0.3  # the permission can come just after
            except BlockingIOError:
                pass
            except OSError:
                look_again = now + 0.3  # too many at once: some were lost
        if look_again and now >= look_again:
            look_again = 0.0 if sock else now + 3
            find()
            if alone and not take_by and not all(d.taken for d in devices.values()):
                take_by = now + TAKE_ANYWAY

        for device in [d for d in devices.values() if d.fd in ready]:
            try:
                for name in device.read():
                    if device.heard and (everything or name == "home"):
                        say("press", name)
            except OSError:
                drop(device)

        if take_by:
            for device in [d for d in devices.values() if not d.taken]:
                try:
                    if now >= take_by or device.at_rest():
                        device.take(True)
                except OSError:
                    drop(device)
            if all(d.taken for d in devices.values()):
                take_by = 0.0

        # The direction that is held, of whichever controller holds one.
        direction = next((d.pad.direction() for d in devices.values() if d.heard and d.pad.direction()), "") if everything else ""
        if direction != held:
            held, when = direction, now + REPEAT_AFTER
        elif held and now >= when:
            say("repeat", held)
            when = now + REPEAT_EVERY


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (BrokenPipeError, KeyboardInterrupt):
        pass
