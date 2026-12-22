pragma Singleton

import QtQuick
import Quickshell
import qs.clock.components
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** The Programs app's own measures and its install types; colours and motion are ClockStyle's. */
Singleton {
    id: root

    readonly property int compactMax: 860
    readonly property int railWidth: 248
    readonly property int sheetWidth: 380
    readonly property int rowHeight: 72
    readonly property int rowIcon: 44
    readonly property int groupGap: 3

    // One object per weight: every distinct set of axes opens another face of the font.
    readonly property var axesMedium: ({ "wght": 560, "wdth": 100, "ROND": 100 })
    readonly property var axesBold: ({ "wght": 680, "wdth": 100, "ROND": 100 })

    /// Install types in the order the rail lists them.
    readonly property var kinds: [
        { id: "rpm", label: "RPM", icon: "package_2" },
        { id: "pacman", label: "Pacman", icon: "package_2" },
        { id: "aur", label: "AUR", icon: "deployed_code_account" },
        { id: "apt", label: "DEB", icon: "package_2" },
        { id: "portage", label: "Portage", icon: "package_2" },
        { id: "nix", label: "Nix", icon: "ac_unit" },
        { id: "flatpak", label: "Flatpak", icon: "deployed_code" },
        { id: "snap", label: "Snap", icon: "view_in_ar" },
        { id: "appimage", label: "AppImage", icon: "draft" },
        { id: "manual", label: Translation.tr("Manual install"), icon: "folder_zip" },
        { id: "steam", label: Translation.tr("Steam game"), icon: "stadia_controller" },
        { id: "webapp", label: Translation.tr("Web app"), icon: "public" },
        { id: "shortcut", label: Translation.tr("Shortcut"), icon: "shortcut" }
    ]

    function typeOf(program: var): string {
        return program?.origin === "aur" ? "aur" : (program?.kind ?? "");
    }

    function kindOf(program: var): var {
        return root.kinds.find(k => k.id === root.typeOf(program)) ?? root.kinds[root.kinds.length - 1];
    }

    function bytes(value: real): string {
        if (!(value > 0))
            return "";
        const units = ["B", "kB", "MB", "GB", "TB"];
        let index = 0;
        while (value >= 1000 && index < units.length - 1) {
            value /= 1000;
            index++;
        }
        return `${value.toLocaleString(Qt.locale(), "f", index >= 3 && value < 100 ? 1 : 0)} ${units[index]}`;
    }

    function shortPath(path: string): string {
        const home = String(Quickshell.env("HOME") ?? "");
        return home.length > 0 && path.startsWith(home + "/") ? "~" + path.slice(home.length) : path;
    }
}
