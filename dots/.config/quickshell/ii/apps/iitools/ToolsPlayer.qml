pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import qs.modules.common

/// What the phone is playing. ii tools and KDE Connect both put it on the session bus as an MPRIS
/// player, so the app reads it there like any other, position included.
Singleton {
    readonly property MprisPlayer player: Mpris.players.values.find(p => /iitools_|kdeconnect/i.test(p?.dbusName ?? "")) ?? null
}
