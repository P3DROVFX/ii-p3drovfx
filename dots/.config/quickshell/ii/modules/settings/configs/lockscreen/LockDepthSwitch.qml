import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../../common/functions/lock_faces.js" as LockFaces

/**
 * Relógio's depth: the wallpaper's subject in front of a corner of the numerals. Says why when
 * it can do nothing: a face that stays in front, or no cutout model to find the subject with.
 */
ConfigSwitch {
    readonly property bool inFront: LockFaces.isLine(Config.options.lock.clockFace)

    buttonIcon: "layers"
    text: Translation.tr("Depth")
    description: inFront ? Translation.tr("Stretched always stays in front")
        : !DepthEffect.active ? Translation.tr("Turn on the depth effect in Background first")
        : checked ? Translation.tr("The subject passes in front of the numbers")
        : Translation.tr("The numbers stay in front of the picture")
    enabled: !inFront && DepthEffect.active
    checked: Config.options.lock.clockDepth
    onCheckedChanged: Config.options.lock.clockDepth = checked
}
