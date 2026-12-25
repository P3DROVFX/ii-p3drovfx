#!/usr/bin/env python3
"""Print the PCI slot of the GPU the running Wayland compositor draws with.

The answer is the main device of zwp_linux_dmabuf_v1's default feedback. A client that draws
on another GPU may show nothing at all: with the compositor on NVIDIA, buffers from an Intel
GPU come out black. Prints nothing and exits 1 when the compositor does not say.
"""
import array
import os
import socket
import struct
import sys


def connect():
    fd = os.environ.get("WAYLAND_DISPLAY") or "wayland-0"
    path = fd if fd.startswith("/") else os.path.join(os.environ["XDG_RUNTIME_DIR"], fd)
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(1.0)
    sock.connect(path)
    return sock


def request(sock, obj, opcode, payload=b""):
    sock.sendall(struct.pack("=II", obj, (8 + len(payload)) << 16 | opcode) + payload)


def text(value):
    raw = value.encode() + b"\0"
    return struct.pack("=I", len(raw)) + raw + b"\0" * (-len(raw) % 4)


def events(sock):
    data = b""
    while True:
        while len(data) >= 8:
            obj, word = struct.unpack_from("=II", data)
            size = word >> 16
            if size < 8 or len(data) < size:
                break
            yield obj, word & 0xFFFF, data[8:size]
            data = data[size:]
        chunk, control, _, _ = sock.recvmsg(65536, socket.CMSG_SPACE(64))
        for level, kind, raw in control:  # the format table; not needed here
            if level == socket.SOL_SOCKET and kind == socket.SCM_RIGHTS:
                fds = array.array("i")
                fds.frombytes(raw[: len(raw) - len(raw) % fds.itemsize])
                for fd in fds:
                    os.close(fd)
        if not chunk:
            return
        data += chunk


def main_device():
    registry, sync, dmabuf, feedback = 2, 3, 4, 5
    with connect() as sock:
        request(sock, 1, 1, struct.pack("=I", registry))  # wl_display.get_registry
        request(sock, 1, 0, struct.pack("=I", sync))  # wl_display.sync
        name = 0
        for obj, opcode, body in events(sock):
            if obj == 1 and opcode == 0:  # wl_display.error
                return None
            if obj == registry and opcode == 0:
                number, length = struct.unpack_from("=II", body)
                interface = body[8 : 8 + length - 1].decode()
                version = struct.unpack_from("=I", body, 8 + length + (-length % 4))[0]
                if interface == "zwp_linux_dmabuf_v1" and version >= 4:
                    name = number
            elif obj == sync and opcode == 0:
                if not name:
                    return None
                request(sock, registry, 0, struct.pack("=I", name) + text("zwp_linux_dmabuf_v1") + struct.pack("=II", 4, dmabuf))
                request(sock, dmabuf, 2, struct.pack("=I", feedback))  # get_default_feedback
            elif obj == feedback and opcode == 2:  # main_device
                size = struct.unpack_from("=I", body)[0]
                return int.from_bytes(body[4 : 4 + size], sys.byteorder)
    return None


def main():
    try:
        device = main_device()
    except (OSError, KeyError, struct.error, UnicodeDecodeError):
        device = None
    if not device:
        return 1
    root = os.environ.get("II_VIDEO_SYSFS_ROOT", "/sys")
    node = os.path.realpath(f"{root}/dev/char/{os.major(device)}:{os.minor(device)}/device")
    print(os.path.basename(node))
    return 0


if __name__ == "__main__":
    sys.exit(main())
