pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Connected segmented condition pill matching Expressive File Manager's Conditions.tsx:CondChip.
 * Segments: [ Field ▾ | Operator ▾ | Value / Input | × ] with 18px outer / 6px inner radii.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Row {
    id: root

    required property var cond
    required property var menuHost
    property var fieldsMeta: ({})       // { fieldKey: { label, icon, ops:[], unit?, choices?:[] } }
    property string tone: "surface"     // "surface" | "secondary"

    signal conditionChanged(var nextCond)
    signal removeRequested()

    spacing: 2

    readonly property string fieldKey: String(root.cond?.field ?? "name")
    readonly property var fieldDef: root.fieldsMeta[root.fieldKey] ?? { label: "Name", icon: "text_fields", ops: ["contains"] }
    readonly property string opVal: String(root.cond?.op ?? (fieldDef.ops?.[0] ?? "contains"))
    readonly property string valStr: String(root.cond?.value ?? "")
    readonly property bool hasChoices: Array.isArray(fieldDef.choices) && fieldDef.choices.length > 0
    readonly property bool hasPresets: Array.isArray(fieldDef.presets) && fieldDef.presets.length > 0

    readonly property color bgCol: root.tone === "secondary"
        ? Qt.alpha(Appearance.colors.colOnSecondaryContainer, 0.10)
        : Appearance.m3colors.m3surfaceContainerHighest
    readonly property color bgHover: root.tone === "secondary"
        ? Qt.alpha(Appearance.colors.colOnSecondaryContainer, 0.16)
        : Appearance.colors.colSurfaceContainerHighestHover
    readonly property color fgCol: root.tone === "secondary"
        ? Appearance.colors.colOnSecondaryContainer
        : Appearance.colors.colOnSurface

    readonly property real outerR: Math.round(18 * Appearance.rounding.scale)
    readonly property real innerR: Math.round(6 * Appearance.rounding.scale)

    function _defaultForField(k: string): var {
        const f = root.fieldsMeta[k] ?? { ops: ["contains"] };
        let defVal = "";
        if (Array.isArray(f.choices) && f.choices.length > 0)
            defVal = String(f.choices[0]);
        else if (Array.isArray(f.presets) && f.presets.length > 0)
            defVal = String(f.presets[0]);
        else if (k === "size")
            defVal = "100";
        else if (k === "age")
            defVal = "30";
        else if (k === "ext")
            defVal = "png, jpg, webp";
        else if (k === "date")
            defVal = new Date().toISOString().slice(0, 10);
        return {
            id: root.cond?.id ?? ("cd-" + Date.now()),
            field: k,
            op: String(f.ops?.[0] ?? "is"),
            value: defVal
        };
    }

    // 1. Field selector segment
    RippleButton {
        id: fieldBtn
        implicitHeight: 36
        implicitWidth: Math.ceil(fieldRow.implicitWidth) + 24
        width: implicitWidth
        height: implicitHeight
        topLeftRadius: root.outerR
        bottomLeftRadius: root.outerR
        topRightRadius: root.innerR
        bottomRightRadius: root.innerR
        padding: 0
        colBackground: root.bgCol
        colBackgroundHover: root.bgHover
        onClicked: {
            if (!root.menuHost)
                return;
            const keys = Object.keys(root.fieldsMeta);
            const items = [];
            for (let i = 0; i < keys.length; i++) {
                const k = keys[i];
                const f = root.fieldsMeta[k];
                items.push({
                    icon: String(f.icon ?? "filter_alt"),
                    label: Translation.tr(String(f.label ?? k)),
                    checked: k === root.fieldKey,
                    onClick: () => root.conditionChanged(root._defaultForField(k))
                });
            }
            root.menuHost.openAtItem(fieldBtn, [items], 220, "left");
        }

        contentItem: Item {
            anchors.fill: parent
            Row {
                id: fieldRow
                anchors.centerIn: parent
                spacing: 5
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(root.fieldDef.icon ?? "filter_alt")
                    iconSize: 16
                    color: root.fgCol
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr(String(root.fieldDef.label ?? root.fieldKey))
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    color: root.fgCol
                }
            }
        }
    }

    // 2. Operator selector segment
    RippleButton {
        id: opBtn
        implicitHeight: 36
        implicitWidth: Math.ceil(opRow.implicitWidth) + 22
        width: implicitWidth
        height: implicitHeight
        buttonRadius: root.innerR
        padding: 0
        colBackground: root.bgCol
        colBackgroundHover: root.bgHover
        onClicked: {
            if (!root.menuHost)
                return;
            const ops = Array.isArray(root.fieldDef.ops) ? root.fieldDef.ops : [];
            const items = [];
            for (let i = 0; i < ops.length; i++) {
                const o = String(ops[i]);
                items.push({
                    label: Translation.tr(o),
                    checked: o === root.opVal,
                    onClick: () => root.conditionChanged(Object.assign({}, root.cond, { op: o }))
                });
            }
            root.menuHost.openAtItem(opBtn, [items], 200, "left");
        }

        contentItem: Item {
            anchors.fill: parent
            Row {
                id: opRow
                anchors.centerIn: parent
                spacing: 3
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr(root.opVal)
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    opacity: 0.9
                    color: root.fgCol
                }
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "arrow_drop_down"
                    iconSize: 16
                    color: root.fgCol
                    opacity: 0.8
                }
            }
        }
    }

    // 3A. Choice value selector segment
    RippleButton {
        id: choiceBtn
        visible: root.hasChoices
        implicitHeight: 36
        implicitWidth: Math.ceil(choiceRow.implicitWidth) + 22
        width: implicitWidth
        height: implicitHeight
        buttonRadius: root.innerR
        padding: 0
        colBackground: root.bgCol
        colBackgroundHover: root.bgHover
        onClicked: {
            if (!root.menuHost)
                return;
            const choices = Array.isArray(root.fieldDef.choices) ? root.fieldDef.choices : [];
            const items = [];
            for (let i = 0; i < choices.length; i++) {
                const v = String(choices[i]);
                items.push({
                    label: Translation.tr(v),
                    checked: v === root.valStr,
                    onClick: () => root.conditionChanged(Object.assign({}, root.cond, { value: v }))
                });
            }
            root.menuHost.openAtItem(choiceBtn, [items], 200, "left");
        }

        contentItem: Item {
            anchors.fill: parent
            Row {
                id: choiceRow
                anchors.centerIn: parent
                spacing: 3
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr(root.valStr)
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: root.fgCol
                }
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "arrow_drop_down"
                    iconSize: 16
                    color: root.fgCol
                    opacity: 0.8
                }
            }
        }
    }

    // 3B. Free text / numeric input segment
    Rectangle {
        visible: !root.hasChoices
        implicitHeight: 36
        implicitWidth: inputRow.implicitWidth + 20
        radius: root.innerR
        color: root.bgCol

        Row {
            id: inputRow
            anchors.centerIn: parent
            spacing: 5

            TextInput {
                id: valInput
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(36, Math.min(180, contentWidth + 8))
                text: root.valStr
                font.family: Appearance.font.family.main
                font.pixelSize: 13
                font.weight: Font.Bold
                color: root.fgCol
                selectionColor: Appearance.colors.colPrimaryContainer
                selectedTextColor: Appearance.colors.colOnPrimaryContainer
                clip: true
                onTextEdited: root.conditionChanged(Object.assign({}, root.cond, { value: text }))

                StyledText {
                    visible: valInput.text.length === 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("value")
                    font.pixelSize: 13
                    font.weight: Font.Bold
                    color: root.fgCol
                    opacity: 0.45
                }
            }

            StyledText {
                visible: String(root.fieldDef.unit ?? "").length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: String(root.fieldDef.unit ?? "")
                font.pixelSize: 12
                font.weight: Font.Medium
                color: root.fgCol
                opacity: 0.7
            }

            RippleButton {
                id: presetBtn
                visible: root.hasPresets
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: 22
                implicitHeight: 22
                width: 22
                height: 22
                buttonRadius: 11
                padding: 0
                colBackground: "transparent"
                colBackgroundHover: Qt.alpha(root.fgCol, 0.14)
                onClicked: {
                    if (!root.menuHost)
                        return;
                    const presets = Array.isArray(root.fieldDef.presets) ? root.fieldDef.presets : [];
                    const items = presets.map(v => ({
                        label: String(v),
                        checked: String(v) === root.valStr,
                        onClick: () => root.conditionChanged(Object.assign({}, root.cond, { value: String(v) }))
                    }));
                    root.menuHost.openAtItem(presetBtn, [items], 230, "left");
                }
                contentItem: MaterialSymbol {
                    anchors.centerIn: parent
                    text: "arrow_drop_down"
                    iconSize: 16
                    color: root.fgCol
                    opacity: 0.85
                }
            }
        }
    }

    // 4. Remove segment
    RippleButton {
        implicitHeight: 36
        implicitWidth: 32
        width: implicitWidth
        height: implicitHeight
        topLeftRadius: root.innerR
        bottomLeftRadius: root.innerR
        topRightRadius: root.outerR
        bottomRightRadius: root.outerR
        padding: 0
        colBackground: root.bgCol
        colBackgroundHover: root.bgHover
        onClicked: root.removeRequested()

        contentItem: MaterialSymbol {
            anchors.centerIn: parent
            text: "close"
            iconSize: 16
            color: root.fgCol
            opacity: 0.8
        }
    }
}
