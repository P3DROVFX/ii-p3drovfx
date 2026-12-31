import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor

/// Which of the phone's apps may show notifications on this PC.
Sheet {
    id: root
    title: Translation.tr("Apps that notify here")
    line: Translation.tr("Turn off the ones you do not want to see on the PC")
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var list: PhoneLink.link.notifApps.filter(a => a.name.toLowerCase().includes(root.query))
    Follow { topics: ["link"] }
    SearchField { id: search; width: root.scroller.width; base: MonitorStyle.hst; placeholder: Translation.tr("Search apps…") }
    OptionRows {
        width: root.scroller.width
        surface: MonitorStyle.hst
        rows: root.list.map(a => ({ type: "toggle", title: a.name, read: () => PhoneLink.link.notifApps.find(x => x.id === a.id)?.allowed ?? true, write: on => PhoneLink.ask("notifs.allow", a.id, on) }))
    }
}
