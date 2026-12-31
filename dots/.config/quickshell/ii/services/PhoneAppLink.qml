pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services.phoneApp

/**
 * The door the ii tools app (apps/iitools.qml) comes in through: one local socket.
 *
 * The app runs in its own process and owns no phone link, notification server or ADB poller;
 * it shows what this shell already knows. While no app is connected this is a listening socket
 * and nothing else: PhoneAppBridge, which reads the phone services, only exists while one is.
 *
 * One JSON object per line, both ways:
 *   app   → { sub: ["device", "notifs"] }        what the page on screen needs, whole list each time
 *           { call: "device.ping", args: [] }    one of PhoneAppBridge's commands
 *           { set: { "phone.scrcpy.maxFps": 60 } }
 *   shell → { topic: "device", data: {…} }       now, and again whenever it changes
 *           { toast: "Ping sent", ok: true }
 */
Singleton {
    id: root

    // The Settings app loads some of the shell's services too: only one process may listen.
    readonly property bool inShell: Quickshell.env("II_SETTINGS_APP") !== "1"
    readonly property bool enabled: Config.ready && root.inShell && (Config.options?.iiToolsApp?.enable ?? true)
    readonly property string socketPath: {
        const dir = Quickshell.env("XDG_RUNTIME_DIR");
        return dir ? `${dir}/ii-tools-app.sock` : "";
    }
    property list<var> clients: []

    SocketServer {
        active: root.enabled && root.socketPath !== ""
        path: root.socketPath
        handler: Socket {
            id: client
            property list<string> topics: []

            function send(message: var): void {
                if (!client.connected)
                    return;
                client.write(JSON.stringify(message) + "\n");
                client.flush();
            }

            parser: SplitParser {
                onRead: line => root._receive(client, line)
            }
            onConnectedChanged: {
                if (client.connected)
                    root.clients = [...root.clients, client];
                else
                    root.clients = root.clients.filter(c => c !== client);
            }
        }
    }

    function _receive(client: var, line: string): void {
        let message = null;
        try {
            message = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (!message || typeof message !== "object" || !bridge.item)
            return;
        if (Array.isArray(message.sub)) {
            const before = client.topics;
            client.topics = message.sub.map(String);
            bridge.item.refresh(client, client.topics.filter(t => !before.includes(t)));
        }
        if (typeof message.call === "string")
            bridge.item.call(message.call, Array.isArray(message.args) ? message.args : []);
        if (message.set && typeof message.set === "object")
            bridge.item.configure(message.set);
    }

    LazyLoader {
        id: bridge
        active: root.clients.length > 0
        component: PhoneAppBridge {
            clients: root.clients
        }
    }
}
