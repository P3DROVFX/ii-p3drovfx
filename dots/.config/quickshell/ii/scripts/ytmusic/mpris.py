"""MPRIS for the ii Music queue. No mpv URLs or account data on D-Bus."""
import json
import os
import sys
import time
from contextlib import ExitStack
from urllib.parse import parse_qsl, urlsplit

import dbus
import dbus.service as service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib, GLibUnix
import scrobbler

ROOT = "org.mpris.MediaPlayer2"
PLAYER = ROOT + ".Player"
PROPS = dbus.PROPERTIES_IFACE
PATH = "/org/mpris/MediaPlayer2"
LOOP_STATUSES = ("None", "Track", "Playlist")
SECRET_QUERY_KEYS = frozenset({
    "api_key", "api-key", "apikey", "access_token", "access-token",
    "x-emby-token", "token", "password", "passwd", "auth", "authorization",
})


def safe_art_url(raw):
    url = str(raw or "").strip()
    if not url:
        return ""
    try:
        parsed = urlsplit(url)
        scheme = parsed.scheme.lower()
        if scheme == "file":
            return url
        if scheme not in ("http", "https"):
            return ""
        if not parsed.hostname:
            return ""
        if "@" in parsed.netloc or parsed.username is not None or parsed.password is not None:
            return ""
        _ = parsed.port
    except ValueError:
        return ""
    if parsed.query:
        for key, _ in parse_qsl(parsed.query, keep_blank_values=True):
            if key.lower() in SECRET_QUERY_KEYS:
                return ""
    return url


def emit(op, value=None):
    print(json.dumps(dict(op=op, value=value)), flush=True)


class Player(service.Object):
    def __init__(self, bus):
        self.name = service.BusName(scrobbler.NAME, bus, do_not_queue=True)
        super().__init__(self.name, PATH)
        self.base = dict(CanQuit=False, CanRaise=True, HasTrackList=False,
                         Identity="ii Music", DesktopEntry="ii-music",
                         SupportedUriSchemes=dbus.Array([], signature="s"),
                         SupportedMimeTypes=dbus.Array([], signature="s"))
        self.props = dict(PlaybackStatus="Stopped", CanControl=True, CanPlay=False,
                          CanPause=False, CanGoNext=False, CanGoPrevious=False,
                          CanSeek=False, Rate=1.0, MinimumRate=1.0, MaximumRate=1.0,
                          Volume=1.0, LoopStatus="None", Shuffle=False,
                          Metadata=dbus.Dictionary({}, signature="sv"))
        self.start = self.offset = 0
        self.external = ExitStack()
        self.daemon = self.mirror = None

    def position(self):
        elapsed = time.monotonic() - self.start if self.props["PlaybackStatus"] == "Playing" else 0
        pos = self.offset + int(elapsed * 1e6)
        return dbus.Int64(min(pos, self.props["Metadata"].get("mpris:length", pos)))

    def update(self, data):
        active = data["state"] in ("playing", "paused")
        meta = dbus.Dictionary({}, signature="sv")
        # A track still loading keeps its metadata: without it every skip looks to the
        # shell (and the phone it feeds) as the player going away and coming back.
        if active or data["state"] == "loading":
            meta["mpris:trackid"] = dbus.ObjectPath(PATH + "/track/" + str(int(data["serial"])))
            meta["xesam:title"] = data["title"]
            meta["xesam:artist"] = dbus.Array(data["artists"], signature="s")
            if data["duration"] > 0:
                meta["mpris:length"] = dbus.Int64(round(data["duration"] * 1000))
            if data["album"]:
                meta["xesam:album"] = data["album"]
            # https: YouTube Music; file://: local covers cached by sources.py;
            # http(s): a media server's image endpoint (no credentials in the URL).
            art_url = safe_art_url(data.get("cover", ""))
            if art_url:
                meta["mpris:artUrl"] = art_url
            # Where the shell reads the queue (MusicQueueLink.qml): a socket in the user's
            # own runtime folder, so the queue itself never goes on the bus.
            if data.get("queue"):
                meta["ii:queue"] = data["queue"]
            if data.get("mix"):
                meta["ii:mix"] = True
        pos = round(data["position"] * 1000)
        jumped = active and meta == self.props["Metadata"] and abs(self.position() - pos) > 1500000
        # Loading is over: clients that counted from the metadata start counting now.
        started = active and meta == self.props["Metadata"] and self.props["PlaybackStatus"] == "Stopped"
        self.start, self.offset = time.monotonic(), pos
        loop_status = data.get("loopStatus", "None")
        if loop_status not in LOOP_STATUSES:
            loop_status = "None"
        shuffle = bool(data.get("shuffle", False))
        values = dict(PlaybackStatus=data["state"].capitalize() if active else "Stopped",
                      CanPlay=active, CanPause=active, CanSeek=active and data["duration"] > 0,
                      CanGoNext=data["next"], CanGoPrevious=data["previous"],
                      Volume=float(data["volume"]),
                      LoopStatus=loop_status if active else "None",
                      Shuffle=shuffle if active else False,
                      Metadata=meta)
        changed = {k: v for k, v in values.items() if self.props[k] != v}
        self.props.update(changed)
        if changed:
            self.PropertiesChanged(PLAYER, changed, [])
        if jumped or started or data.get("seeked"):
            self.Seeked(pos)
        if not data["external"]:
            self.stop_external()
            return
        self.latest = data
        if self.mirror:
            self.mirror.update(self.external_data())
        elif self.daemon is None:
            try:
                if not scrobbler.status()["connected"]:
                    return
                self.daemon, bus = scrobbler.run_daemon(self.external)
                GLib.timeout_add(100, self.watch, self.daemon, bus)
            except (OSError, RuntimeError, dbus.DBusException):
                self.stop_external()
                emit("failed")

    def external_data(self):
        # 0.5.10 rejects empty albums. Keep the public metadata unchanged.
        data = dict(self.latest, external=False, album=self.latest["album"] or "Unknown Album", queue="")
        if data["state"] == "loading":
            data["state"] = "stopped"
        return data

    def stop_external(self):
        if self.daemon:
            self.daemon = self.mirror = None
        self.external.close()

    def watch(self, daemon, bus):
        if self.daemon is not daemon:
            return False
        try:
            if daemon.poll() is not None or not bus.get_is_connected():
                raise RuntimeError("Scrobbler stopped")
            if not self.mirror:
                # 0.5.10 skips the last ListNames entry. Announce the player
                # after the daemon has joined and installed its signal matches.
                if any(n.startswith(":") and n != bus.get_unique_name() for n in bus.list_names()):
                    self.mirror = Player(bus)
                    self.mirror.update(self.external_data())
                    GLib.timeout_add_seconds(5, self.watch, daemon, bus)
                    return False
            return True
        except (RuntimeError, dbus.DBusException):
            self.stop_external()
            emit("failed")
            return False

    @service.signal(PROPS, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated): pass

    @service.signal(PLAYER, signature="x")
    def Seeked(self, position): pass

    @service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        if interface == ROOT:
            return self.base
        if interface == PLAYER:
            return dict(self.props, Position=self.position())
        raise dbus.exceptions.DBusException("Unknown interface", name="org.freedesktop.DBus.Error.UnknownInterface")

    @service.method(PROPS, in_signature="ss", out_signature="v")
    def Get(self, interface, key):
        values = self.GetAll(interface)
        if key not in values:
            raise dbus.exceptions.DBusException("Unknown property", name="org.freedesktop.DBus.Error.UnknownProperty")
        return values[key]

    @service.method(PROPS, in_signature="ssv")
    def Set(self, interface, key, value):
        if interface == PLAYER and key == "Volume" and isinstance(value, dbus.Double):
            emit("volume", min(1.0, max(0.0, float(value))))
        elif interface == PLAYER and key == "LoopStatus":
            if not isinstance(value, (dbus.String, str)) or str(value) not in LOOP_STATUSES:
                raise dbus.exceptions.DBusException("Invalid LoopStatus", name="org.freedesktop.DBus.Error.InvalidArgs")
            emit("loop", str(value))
        elif interface == PLAYER and key == "Shuffle":
            if not isinstance(value, (dbus.Boolean, bool)):
                raise dbus.exceptions.DBusException("Invalid Shuffle", name="org.freedesktop.DBus.Error.InvalidArgs")
            emit("shuffle", bool(value))
        else:
            raise dbus.exceptions.DBusException("Read only", name="org.freedesktop.DBus.Error.PropertyReadOnly")

    @service.method(ROOT)
    def Raise(self): emit("raise")

    @service.method(ROOT)
    def Quit(self): pass

    @service.method(PLAYER)
    def PlayPause(self): emit("toggle")

    @service.method(PLAYER)
    def Play(self): emit("play")

    @service.method(PLAYER)
    def Pause(self): emit("pause")

    @service.method(PLAYER)
    def Stop(self): emit("stop")

    @service.method(PLAYER)
    def Next(self):
        if self.props["CanGoNext"]: emit("next")

    @service.method(PLAYER)
    def Previous(self):
        if self.props["CanGoPrevious"]: emit("previous")

    @service.method(PLAYER, in_signature="x")
    def Seek(self, offset):
        if self.props["CanSeek"]:
            target = self.position() + offset
            if target > self.props["Metadata"]["mpris:length"]:
                self.Next()
            else:
                emit("seek", max(0, target) / 1000)

    @service.method(PLAYER, in_signature="ox")
    def SetPosition(self, track, position):
        meta = self.props["Metadata"]
        if track == meta.get("mpris:trackid") and 0 <= position <= meta.get("mpris:length", -1):
            emit("seek", position / 1000)

    @service.method(PLAYER, in_signature="s")
    def OpenUri(self, uri): pass


def main():
    DBusGMainLoop(set_as_default=True)
    loop = GLib.MainLoop()
    player = Player(dbus.SessionBus())
    buffer = bytearray()

    def receive(fd, condition):
        chunk = os.read(fd, 65536)
        if not chunk:
            loop.quit()
            return False
        buffer.extend(chunk)
        while b"\n" in buffer:
            line, _, rest = buffer.partition(b"\n")
            buffer[:] = rest
            player.update(json.loads(line))
        return True

    GLib.io_add_watch(0, GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, receive)
    GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, 15, loop.quit)
    try:
        loop.run()
    finally:
        player.external.close()


if __name__ == "__main__":
    main()
