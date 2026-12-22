import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.music

// The shell's scroll bar in the app's colours.
StyledScrollBar {
    thumbColor: Config.options?.appearance?.colorfulScrollbar ? MusicStyle.colPrimary : MusicStyle.colOnSurfaceVariant
}
