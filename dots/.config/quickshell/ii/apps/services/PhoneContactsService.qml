pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Slim PhoneContactsService stand-in for standalone apps: reads the snapshot
 * ii tools keeps of the phone's contacts (`{ hash, list }`, photos beside it)
 * and forwards calls and messages to the shell, which owns the phone link.
 */
Singleton {
    id: root

    property var contacts: []
    readonly property var favoriteIds: Array.from(Config.options?.phone?.contacts?.favoriteIds ?? [])

    function contactById(id) {
        const target = String(id ?? "");
        if (!target)
            return null;
        return root.contacts.find(c => String(c?.id ?? "") === target) ?? null;
    }

    function phoneOf(contact): string {
        const phones = Array.from(contact?.phones ?? []);
        const first = phones.find(phone => phone?.primary) ?? phones[0];
        return String(first?.value ?? first ?? "");
    }

    function openDialer(number) {
        root._ipc("dial", number);
    }

    function composeSms(number) {
        root._ipc("sms", number);
    }

    function _ipc(fn, number) {
        const clean = String(number ?? "").trim();
        if (clean)
            Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "phoneContacts", fn, clean]);
    }

    FileView {
        id: contactsFile
        path: Directories.phoneContactsPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const dir = Directories.phoneContactsPath.replace(/\.json$/, "");
                root.contacts = (JSON.parse(contactsFile.text())?.list ?? []).map(c => Object.assign({}, c, {
                    avatarPath: c.photo ? `${dir}/${c.photo}.jpg` : "",
                    nameless: !c.displayName
                }));
            } catch (e) {
                // The shell is mid-write: the next change brings the full file.
            }
        }
        onLoadFailed: root.contacts = []
    }
}
