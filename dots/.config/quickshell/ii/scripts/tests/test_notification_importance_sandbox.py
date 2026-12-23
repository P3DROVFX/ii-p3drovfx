#!/usr/bin/env python3
"""Sandbox QML compile + runtime smoke test for notification importance and sections.

Runs under II_SANDBOX=1 with isolated XDG dirs and QT_QPA_PLATFORM=offscreen so it
never touches the live shell or user files.
"""

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

QML_TARGETS = [
    "modules/common/Config.qml",
    "services/Notifications.qml",
    "modules/common/widgets/NotificationGroup.qml",
    "modules/common/widgets/NotificationListView.qml",
    "modules/common/notifications/NotificationList.qml",
    "modules/ii/notificationPopup/NotificationPopup.qml",
    "modules/ii/lock/LockNotifications.qml",
    "modules/settings/configs/NotificationsConfig.qml",
    "modules/waffle/notificationCenter/NotificationPaneContent.qml",
    "modules/waffle/notificationPopup/WaffleNotificationPopup.qml",
]


# A card must be able to replace and clear a rule Settings saved under both names, and a
# phone relay held back by Do Not Disturb must still pop up when it comes again.
CARD_AND_PHONE_TESTS = """
    Timer {
        id: ruleTimer
        interval: 250
        repeat: true
        property int step: 0
        function zap() { return Notifications.list.find(n => n && n.appName === "ZapZap"); }
        function group() {
            return Object.values(Notifications.sectionGroupsByKey).find(g => g.appName === "ZapZap");
        }
        function relay() {
            Quickshell.execDetached(["notify-send", "-a", "KDE Connect", "Ana", "Are you there?"]);
        }
        function fail(code, ...what) { stop(); console.warn("FAIL:", ...what); Qt.exit(code); }
        onTriggered: {
            const conf = Config.options.notifications.importance;
            switch (step++) {
            case 0:
                conf.priorityApps = ["ZapZap", "com.rtosta.zapzap"];
                Notifications.publishInternalNotification({
                    appName: "ZapZap", desktopEntry: "com.rtosta.zapzap", summary: "Hi", body: "There"
                });
                break;
            case 1:
                if (zap()?.section !== "priority")
                    return fail(13, "Settings rule", zap()?.section);
                Notifications.setAppImportanceRule(group().ruleKeys, "silent");
                break;
            case 2:
                if (zap()?.section !== "silent" || conf.priorityApps.length !== 0)
                    return fail(14, "card cannot replace a Settings rule", zap()?.section);
                Notifications.setAppImportanceRule(group().ruleKeys, "auto");
                break;
            case 3:
                if (zap()?.section !== "general" || conf.silentApps.length !== 0
                        || Notifications.appImportanceRule(group().ruleKeys) !== "auto")
                    return fail(15, "card cannot clear a Settings rule", zap()?.section);
                Notifications.silent = true;
                relay();
                break;
            case 5:
                if (Notifications.list.some(n => n && n.phone))
                    return fail(16, "phone relay kept under DND");
                Notifications.silent = false;
                relay();
                break;
            case 7:
                if (!Notifications.popupList.some(n => n.phone && n.summary === "Ana"))
                    return fail(17, "phone relay held by DND was dropped as a repeat");
                stop();
                console.warn("SANDBOX_RUNTIME_OK");
                Qt.exit(0);
            }
        }
    }
"""


def main():
    qs_bin = shutil.which("qs")
    if not qs_bin:
        print("SKIP: qs not found in PATH")
        return 0

    with tempfile.TemporaryDirectory(prefix="ii-notif-importance-") as tmp_str:
        tmp = Path(tmp_str)
        qml_cache = tmp / "qml-cache"
        subprocess.run(
            [
                sys.executable,
                str(ROOT / "scripts/apps/ensure-settings-qml-cache.py"),
                str(ROOT / "apps/settingsApp"),
                str(qml_cache),
            ],
            check=True,
            capture_output=True,
        )

        qml_import_root = qml_cache / "qml"
        qs_dir = qml_import_root / "qs"

        # Verify every modified QML file compiles cleanly (Component.Ready) and
        # exercise Notifications.qml runtime behavior in sandbox.
        probe_dir = tmp / "probe"
        probe_dir.mkdir()
        target_urls = ",\n        ".join(
            f'"{(qs_dir / rel).as_uri()}"' for rel in QML_TARGETS
        )

        # Seed a legacy notifications.json (old format without section/category/origin)
        cache_home = tmp / "xdg-cache"
        notif_dir = cache_home / "quickshell/notifications"
        notif_dir.mkdir(parents=True)
        (notif_dir / "notifications.json").write_text(
            '[{"notificationId": 10, "actions": [], "appIcon": "", "appName": "Discord", '
            '"body": "Old message", "image": "", "summary": "Legacy", "time": 1700000000000, "urgency": "normal"}]',
            encoding="utf-8",
        )

        probe_qml = probe_dir / "probe.qml"
        probe_qml.write_text(
            f"//@ pragma Env QML2_IMPORT_PATH={qml_import_root}\n"
            "//@ pragma Env QS_NO_FILE_VFS=1\n"
            "import QtQuick\n"
            "import Quickshell\n"
            "import qs.modules.common\n"
            "import qs.services\n"
            "ShellRoot {\n"
            "    id: root\n"
            "    readonly property var targets: [\n"
            f"        {target_urls}\n"
            "    ]\n"
            "    Component.onCompleted: {\n"
            "        let failures = 0;\n"
            "        for (let i = 0; i < targets.length; i++) {\n"
            "            const url = targets[i];\n"
            "            const comp = Qt.createComponent(url, Component.PreferSynchronous);\n"
            '            if (comp.status !== Component.Ready) {\n'
            '                console.warn("COMPILE_FAIL", url, comp.errorString());\n'
            '                failures++;\n'
            '            } else {\n'
            '                console.warn("COMPILE_OK", url);\n'
            '            }\n'
            "        }\n"
            "        if (failures > 0) {\n"
            "            Qt.exit(1);\n"
            "            return;\n"
            "        }\n"
            "        // Wait for Notifications._initialized before running runtime assertions\n"
            "        if (Notifications._initialized) {\n"
            "            root.runRuntimeTests();\n"
            "        } else {\n"
            "            initWaitTimer.start();\n"
            "        }\n"
            "    }\n"
            "    Timer {\n"
            "        id: initWaitTimer\n"
            "        interval: 30\n"
            "        repeat: true\n"
            "        property int tries: 0\n"
            "        onTriggered: {\n"
            "            tries++;\n"
            "            if (Notifications._initialized || tries > 60) {\n"
            "                stop();\n"
            "                root.runRuntimeTests();\n"
            "            }\n"
            "        }\n"
            "    }\n"
            "    function runRuntimeTests() {\n"
            "        // 1. Legacy history entry MUST be loaded and placed in general\n"
            "        const legacy = Notifications.findTrackedNotification(10);\n"
            '        if (!legacy || legacy.section !== "general") {\n'
            '            console.warn("FAIL: legacy history entry missing or wrong section", legacy ? legacy.section : "null");\n'
            "            Qt.exit(9);\n"
            "            return;\n"
            "        }\n"
            "        // 2. Exercise Notifications service behavior in sandbox\n"
            "        Notifications.silent = true;\n"
            "        const remId = Notifications.publishInternalNotification({\n"
            '            appName: "Reminder",\n'
            '            category: "reminder",\n'
            '            summary: "Pay bill",\n'
            '            body: "Due today",\n'
            '            urgency: "critical"\n'
            "        });\n"
            "        if (remId === null || remId === undefined) {\n"
            '            console.warn("FAIL: DND dropped internal notification instead of storing it");\n'
            "            Qt.exit(2);\n"
            "            return;\n"
            "        }\n"
            "        const remObj = Notifications.findTrackedNotification(remId);\n"
            '        if (!remObj || remObj.urgency !== "2" || remObj.section !== "priority" || remObj.popup !== false) {\n'
            '            console.warn("FAIL: Reminder under DND", remObj?.urgency, remObj?.section, remObj?.popup);\n'
            "            Qt.exit(3);\n"
            "            return;\n"
            "        }\n"
            "        const alarmId = Notifications.publishInternalNotification({\n"
            '            appName: "Alarm",\n'
            '            category: "alarm",\n'
            '            summary: "Wake up",\n'
            '            body: "07:00",\n'
            '            urgency: "critical"\n'
            "        });\n"
            "        const alarmObj = Notifications.findTrackedNotification(alarmId);\n"
            '        if (!alarmObj || alarmObj.bypassDnd !== true || alarmObj.popup !== true) {\n'
            '            console.warn("FAIL: Alarm should bypass DND", alarmObj?.bypassDnd, alarmObj?.popup);\n'
            "            Qt.exit(4);\n"
            "            return;\n"
            "        }\n"
            "        Notifications.silent = false;\n"
            "        // 3. Silent phone relay must NOT get stuck invisible in Notifications.list\n"
            "        const silentPhoneId = Notifications.publishInternalNotification({\n"
            '            appName: "PhoneSync",\n'
            '            summary: "Background",\n'
            '            body: "Silent phone relay",\n'
            '            urgency: "low",\n'
            "            phone: true\n"
            "        });\n"
            "        if (silentPhoneId !== null) {\n"
            '            console.warn("FAIL: silent phone relay should not be queued", silentPhoneId);\n'
            "            Qt.exit(10);\n"
            "            return;\n"
            "        }\n"
            "        const dlId = Notifications.publishInternalNotification({\n"
            '            appName: "File Manager",\n'
            '            category: "transfer.complete",\n'
            '            summary: "Done",\n'
            '            body: "archive.zip"\n'
            "        });\n"
            "        const dlObj = Notifications.findTrackedNotification(dlId);\n"
            '        if (!dlObj || dlObj.section !== "general") {\n'
            '            console.warn("FAIL: Transfer should be general", dlObj?.section);\n'
            "            Qt.exit(5);\n"
            "            return;\n"
            "        }\n"
            "        const lowId = Notifications.publishInternalNotification({\n"
            '            appName: "SyncTool",\n'
            '            summary: "Synced",\n'
            '            body: "3 files",\n'
            '            urgency: "low"\n'
            "        });\n"
            "        const lowObj = Notifications.findTrackedNotification(lowId);\n"
            '        if (!lowObj || lowObj.section !== "silent" || lowObj.popup !== false) {\n'
            '            console.warn("FAIL: Low urgency should be silent without popup", lowObj?.section, lowObj?.popup);\n'
            "            Qt.exit(6);\n"
            "            return;\n"
            "        }\n"
            "        // Flush pending batch into Notifications.list\n"
            "        checkTimer.start();\n"
            "    }\n"
            "    Timer {\n"
            "        id: checkTimer\n"
            "        interval: 120\n"
            "        repeat: false\n"
            "        onTriggered: {\n"
            "            const leakedPhones = Notifications.list.filter(n => n && n.phone);\n"
            "            if (leakedPhones.length !== 0) {\n"
            '                console.warn("FAIL: silent phone relay leaked into list", leakedPhones.length);\n'
            "                Qt.exit(11);\n"
            "                return;\n"
            "            }\n"
            "            const collapsed = Notifications.sectionRows(false);\n"
            "            const expanded = Notifications.sectionRows(true);\n"
            '            const hasSilentHeader = collapsed.some(r => r.kind === "header" && r.section === "silent");\n'
            '            const hasSilentGroupCollapsed = collapsed.some(r => r.kind === "group" && r.section === "silent");\n'
            '            const hasSilentGroupExpanded = expanded.some(r => r.kind === "group" && r.section === "silent");\n'
            "            if (!hasSilentHeader || hasSilentGroupCollapsed || !hasSilentGroupExpanded) {\n"
            '                console.warn("FAIL: sectionRows silent collapse", hasSilentHeader, hasSilentGroupCollapsed, hasSilentGroupExpanded);\n'
            "                Qt.exit(7);\n"
            "                return;\n"
            "            }\n"
            '            Notifications.discardSection("silent");\n'
            '            const afterClear = Notifications.list.filter(n => n && n.section === "silent");\n'
            "            if (afterClear.length !== 0 || Notifications.list.length < 3) {\n"
            '                console.warn("FAIL: discardSection(silent)", afterClear.length, Notifications.list.length);\n'
            "                Qt.exit(8);\n"
            "                return;\n"
            "            }\n"
            "            // 4. Rule change must coalesce into a single reclassifyAll()\n"
            "            const beforeCount = Notifications._reclassifyCount;\n"
            '            Notifications.setAppImportanceRule("File Manager", "priority");\n'
            "            reclassifyCheckTimer.beforeCount = beforeCount;\n"
            "            reclassifyCheckTimer.start();\n"
            "        }\n"
            "    }\n"
            "    Timer {\n"
            "        id: reclassifyCheckTimer\n"
            "        interval: 40\n"
            "        repeat: false\n"
            "        property int beforeCount: 0\n"
            "        onTriggered: {\n"
            "            const delta = Notifications._reclassifyCount - beforeCount;\n"
            "            if (delta !== 1) {\n"
            '                console.warn("FAIL: expected 1 coalesced reclassifyAll, got", delta);\n'
            "                Qt.exit(12);\n"
            "                return;\n"
            "            }\n"
            "            ruleTimer.start();\n"
            "        }\n"
            "    }\n"
            + CARD_AND_PHONE_TESTS +
            "}\n",
            encoding="utf-8",
        )

        env = dict(
            os.environ,
            II_SANDBOX="1",
            XDG_CONFIG_HOME=str(tmp / "xdg-config"),
            XDG_CACHE_HOME=str(cache_home),
            XDG_STATE_HOME=str(tmp / "xdg-state"),
        )
        dbus_run = shutil.which("dbus-run-session")
        cmd = [dbus_run, "--", qs_bin, "-p", str(probe_qml)] if dbus_run else [qs_bin, "-p", str(probe_qml)]
        proc = subprocess.run(
            cmd,
            env=env,
            capture_output=True,
            text=True,
            timeout=25,
        )
        output = (proc.stdout or "") + "\n" + (proc.stderr or "")
        if proc.returncode != 0 or "SANDBOX_RUNTIME_OK" not in output:
            print(output)
            return proc.returncode or 1
        print(f"sandbox QML OK ({len(QML_TARGETS)} files compiled + runtime verified)")
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
