import QtQuick
import Quickshell

/**
 * Git state of a file or folder (`fs_helper git-status`), with the emblems Dolphin takes from
 * the icon theme. Untracked and ignored entries show nothing, so a check always means "in the
 * last commit".
 */
Image {
    id: root

    property string gitState: ""
    readonly property string emblem: ({
        committed: "vcs-normal",
        added: "vcs-added",
        staged: "vcs-locally-modified",
        modified: "vcs-locally-modified-unstaged",
        conflict: "vcs-conflicting"
    })[root.gitState] ?? ""

    visible: root.emblem.length > 0
    source: root.emblem.length > 0 ? Quickshell.iconPath(root.emblem, true) : ""
    // One size for every badge: themes draw their 16 px emblems in other colours.
    sourceSize: Qt.size(48, 48)
    mipmap: true
}
