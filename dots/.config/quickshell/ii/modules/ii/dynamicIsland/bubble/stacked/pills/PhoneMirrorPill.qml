import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/** The phone on this screen; its recording takes the pill over, in red, for as long as it runs. */
MarkerPill {
    readonly property bool recording: PhoneScrcpyService.recordingRunning
    symbol: recording ? "screen_record" : "mobile_screen_share"
    shape: MaterialShape.Shape.Square
    text: recording ? PhoneScrcpyService._fmtDuration(PhoneScrcpyService.recordingElapsedMs)
        : KdeConnectService.activeDeviceDisplayName || Translation.tr("Phone")
    tabular: recording
    markerColor: recording ? Appearance.m3colors.m3error : Appearance.colors.colPrimary
    markerInk: recording ? Appearance.m3colors.m3onError : Appearance.colors.colOnPrimary
}
