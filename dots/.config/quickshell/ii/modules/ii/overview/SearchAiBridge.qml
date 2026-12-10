import QtQuick
import qs.services
import qs.services.ai

// Loaded only while the search AI surface is active.
Item {
    visible: false
    readonly property var service: Ai
    readonly property var actions: AiActionRegistry
}
