import QtQuick
import QtTest
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.dashboard.icons

Item {
    id: harness
    width: 320
    height: 240

    function hasRunningAnimation(item) {
        if (!item)
            return false;
        const lists = [item.data, item.resources];
        for (let l = 0; l < lists.length; l++) {
            const list = lists[l];
            if (!list)
                continue;
            for (let i = 0; i < list.length; i++) {
                const obj = list[i];
                if (!obj)
                    continue;
                if (obj.running === true && obj.loops !== undefined)
                    return true;
                if (obj.running === true && typeof obj.start === "function" && typeof obj.stop === "function"
                        && obj.interval === undefined)
                    return true;
                if (obj.children !== undefined || obj.resources !== undefined) {
                    if (hasRunningAnimation(obj))
                        return true;
                }
            }
        }
        return false;
    }

    function hasRunningTimer(item) {
        if (!item)
            return false;
        const lists = [item.data, item.resources];
        for (let l = 0; l < lists.length; l++) {
            const list = lists[l];
            if (!list)
                continue;
            for (let i = 0; i < list.length; i++) {
                const obj = list[i];
                if (obj && obj.running === true && obj.interval !== undefined && obj.repeat !== undefined)
                    return true;
            }
        }
        return false;
    }

    Item {
        id: standaloneHost
        visible: true

        BluetoothIcon {
            id: standaloneBt
            live: true
        }

        WifiIcon {
            id: standaloneWifi
            live: true
        }

        EthernetIcon {
            id: standaloneEth
            live: true
        }

        AlarmIcon {
            id: standaloneAlarm
            live: true
            scheduled: true
        }

        MusicRecognitionIcon {
            id: standaloneSongRec
            live: true
        }

        EncryptedDnsIcon {
            id: standaloneDns
            live: true
        }

        TimerIcon {
            id: standaloneTimer
            live: true
        }
    }

    Item {
        id: driverHost
        property bool live: true

        DashboardIconDriver {
            id: driver
            live: driverHost.live
            wifiIcon: driverWifi
            ethernetIcon: driverEth
            bluetoothIcon: driverBt
            dnsIcon: driverDns
            songRecIcon: driverSongRec
            alarmIcon: driverAlarm
        }

        WifiIcon {
            id: driverWifi
            live: driverHost.live
        }

        EthernetIcon {
            id: driverEth
            live: driverHost.live
        }

        BluetoothIcon {
            id: driverBt
            live: driverHost.live
        }

        EncryptedDnsIcon {
            id: driverDns
            live: driverHost.live
        }

        MusicRecognitionIcon {
            id: driverSongRec
            live: driverHost.live
        }

        AlarmIcon {
            id: driverAlarm
            live: driverHost.live
            scheduled: true
            ringing: driver.alarmRinging
        }
    }

    Item {
        id: loadingHost
        visible: true

        MaterialLoadingIndicator {
            id: spinner
            loading: true
            live: true
        }
    }

    TestCase {
        name: "HiddenAnimationsLive"

        function resetServices() {
            GlobalStates.dashboardWifiDialogOpen = false;
            GlobalStates.dashboardBluetoothDialogOpen = false;
            GlobalStates.alarmRinging = false;
            BluetoothStatus.enabled = true;
            BluetoothStatus.connected = false;
            BluetoothStatus.discovering = false;
            Network.ready = true;
            Network.ethernet = false;
            Network.wifiStatus = "connected";
            Network.networkStrength = 80;
            NetworkState.wiredConnecting = false;
            Hotspot.running = false;
            DnsOverTls.active = false;
            DnsOverTls.busy = false;
            SongRec.running = false;
        }

        function init() {
            resetServices();
            standaloneHost.visible = true;
            standaloneBt.live = true;
            standaloneBt.activeLoopCue = "";
            standaloneBt.pauseAnimations();
            standaloneWifi.live = true;
            standaloneWifi.activeLoopCue = "";
            standaloneWifi.pauseAnimations();
            standaloneEth.live = true;
            standaloneEth.activeLoopCue = "";
            standaloneEth.pauseAnimations();
            standaloneAlarm.live = true;
            standaloneAlarm.activeLoopCue = "";
            standaloneAlarm.pauseAnimations();
            standaloneSongRec.live = true;
            standaloneSongRec.activeLoopCue = "";
            standaloneSongRec.pauseAnimations();
            standaloneDns.live = true;
            standaloneDns.activeLoopCue = "";
            standaloneDns.pauseAnimations();
            standaloneTimer.live = true;
            standaloneTimer.activeLoopCue = "";
            standaloneTimer.pauseAnimations();

            driver.driverReady = true;
            driverHost.live = true;
            driver.pauseAllIcons();
            driver.shownNetworkKind = "wifi";

            loadingHost.visible = true;
            spinner.loading = true;
            spinner.live = true;
        }

        function test_bluetooth_icon_pauses_and_resumes_with_live_and_visible() {
            standaloneBt.play("scanning");
            verify(harness.hasRunningAnimation(standaloneBt), "Bluetooth scanAnim runs while live and visible");
            verify(standaloneBt.busy);
            compare(standaloneBt.activeLoopCue, "scanning");

            standaloneBt.live = false;
            verify(!harness.hasRunningAnimation(standaloneBt), "Bluetooth scanAnim stops immediately when !live");
            verify(!standaloneBt.busy);
            compare(standaloneBt.activeLoopCue, "scanning");

            standaloneBt.live = true;
            verify(harness.hasRunningAnimation(standaloneBt), "Bluetooth scanAnim resumes cleanly when live returns");
            verify(standaloneBt.busy);

            standaloneHost.visible = false;
            verify(!harness.hasRunningAnimation(standaloneBt), "Bluetooth scanAnim stops when ancestor becomes hidden");
            verify(!standaloneBt.busy);

            standaloneHost.visible = true;
            verify(harness.hasRunningAnimation(standaloneBt), "Bluetooth scanAnim resumes when ancestor becomes visible");

            // Settling while paused clears the suspended loop cue so reveal stays at rest.
            standaloneBt.live = false;
            standaloneBt.play("settle");
            compare(standaloneBt.activeLoopCue, "");
            standaloneBt.live = true;
            verify(!harness.hasRunningAnimation(standaloneBt), "Settled scan does not restart on reveal");
            verify(!standaloneBt.busy);
        }

        function test_all_other_looping_icons_pause_and_resume() {
            const cases = [
                { icon: standaloneWifi, loopCue: "searching", endCue: "settle" },
                { icon: standaloneEth, loopCue: "connecting", endCue: "settle" },
                { icon: standaloneAlarm, loopCue: "ringing", endCue: "stopped" },
                { icon: standaloneSongRec, loopCue: "listening", endCue: "off" },
                { icon: standaloneDns, loopCue: "switching", endCue: "off" }
            ];

            for (let i = 0; i < cases.length; i++) {
                const entry = cases[i];
                entry.icon.play(entry.loopCue);
                verify(harness.hasRunningAnimation(entry.icon), entry.loopCue + " starts while live");

                entry.icon.live = false;
                verify(!harness.hasRunningAnimation(entry.icon), entry.loopCue + " stops when !live");
                verify(!entry.icon.busy);

                entry.icon.live = true;
                verify(harness.hasRunningAnimation(entry.icon), entry.loopCue + " resumes when live returns");

                entry.icon.live = false;
                entry.icon.play(entry.endCue);
                entry.icon.live = true;
                verify(!harness.hasRunningAnimation(entry.icon), entry.loopCue + " stays stopped after " + entry.endCue + " while paused");
            }

            // TimerIcon one-shot cue does not run while paused.
            standaloneTimer.live = false;
            standaloneTimer.play("start");
            verify(!harness.hasRunningAnimation(standaloneTimer));
            verify(!standaloneTimer.busy);
        }

        function test_dashboard_icon_driver_gates_bluetooth_scan_while_hidden() {
            // Simulate auto-hidden bar / hidden dock when periodic BlueZ discovery begins.
            driverHost.live = false;
            BluetoothStatus.discovering = true;

            compare(driver.bluetoothCue, "scanning");
            verify(!harness.hasRunningAnimation(driverBt), "Hidden driver must not start scanAnim on Bluetooth discovery");
            verify(!driverBt.busy);

            // Revealing the bar/dock while discovery is still active resumes scanning immediately.
            driverHost.live = true;
            verify(harness.hasRunningAnimation(driverBt), "Revealing driver resumes ongoing Bluetooth scan");
            verify(driverBt.busy);

            // Hiding again stops scanning immediately.
            driverHost.live = false;
            verify(!harness.hasRunningAnimation(driverBt), "Hiding driver stops active Bluetooth scan");
            verify(!driverBt.busy);

            // Discovery ends while still hidden; revealing afterward must remain settled.
            BluetoothStatus.discovering = false;
            compare(driver.bluetoothCue, "idle");
            driverHost.live = true;
            verify(!harness.hasRunningAnimation(driverBt), "Reveal after discovery finished stays idle");
            verify(!driverBt.busy);
        }

        function test_dashboard_icon_driver_resumes_other_ongoing_loops() {
            driverHost.live = false;
            Network.wifiStatus = "connecting";
            DnsOverTls.busy = true;
            SongRec.running = true;
            GlobalStates.alarmRinging = true;

            verify(!harness.hasRunningAnimation(driverWifi));
            verify(!harness.hasRunningAnimation(driverDns));
            verify(!harness.hasRunningAnimation(driverSongRec));
            verify(!harness.hasRunningAnimation(driverAlarm));

            driverHost.live = true;
            verify(harness.hasRunningAnimation(driverWifi), "Wi-Fi search resumes on reveal");
            verify(harness.hasRunningAnimation(driverDns), "DNS switching resumes on reveal");
            verify(harness.hasRunningAnimation(driverSongRec), "Music recognition resumes on reveal");
            verify(harness.hasRunningAnimation(driverAlarm), "Ringing alarm resumes on reveal");

            driverHost.live = false;
            verify(!harness.hasRunningAnimation(driverWifi));
            verify(!harness.hasRunningAnimation(driverDns));
            verify(!harness.hasRunningAnimation(driverSongRec));
            verify(!harness.hasRunningAnimation(driverAlarm));
        }

        function test_material_loading_indicator_pauses_when_hidden_or_not_live() {
            verify(spinner.animating);
            verify(harness.hasRunningTimer(spinner), "Loading timer runs while visible and live");
            const startAngle = spinner.continuousRotation;
            tryVerify(() => spinner.continuousRotation !== startAngle, 500, "Loading rotation advances while visible and live");

            loadingHost.visible = false;
            verify(!spinner.animating);
            verify(!harness.hasRunningTimer(spinner), "Loading timer stops when hidden");
            const hiddenAngle = spinner.continuousRotation;
            wait(80);
            compare(spinner.continuousRotation, hiddenAngle, "Loading rotation stays frozen when hidden");

            loadingHost.visible = true;
            verify(spinner.animating);
            verify(harness.hasRunningTimer(spinner), "Loading timer resumes when visible again");
            const resumedVisibleAngle = spinner.continuousRotation;
            tryVerify(() => spinner.continuousRotation !== resumedVisibleAngle, 500, "Loading rotation resumes when visible again");

            spinner.live = false;
            verify(!spinner.animating);
            verify(!harness.hasRunningTimer(spinner));
            const pausedLiveAngle = spinner.continuousRotation;
            wait(80);
            compare(spinner.continuousRotation, pausedLiveAngle, "Loading rotation stays frozen when !live");

            spinner.live = true;
            verify(spinner.animating);
            verify(harness.hasRunningTimer(spinner));
            const resumedLiveAngle = spinner.continuousRotation;
            tryVerify(() => spinner.continuousRotation !== resumedLiveAngle, 500, "Loading rotation resumes when live returns");
        }
    }
}
