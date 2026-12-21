pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Flow of M3EConditionChips joined by "AND" captions plus a dashed "+ Condition" pill
 * matching Expressive File Manager's Conditions.tsx:CondList.
 * Zero shell-service dependencies (safe for standalone apps/ processes).
 */
Flow {
    id: root

    property var conds: []
    required property var menuHost
    property var fieldsMeta: ({})
    property string tone: "surface"     // "surface" | "secondary"

    signal edited(var nextConds)

    spacing: 8

    function _defaultCond(fieldKey: string): var {
        const f = root.fieldsMeta[fieldKey] ?? { ops: ["contains"] };
        let defVal = "";
        if (Array.isArray(f.choices) && f.choices.length > 0)
            defVal = String(f.choices[0]);
        else if (fieldKey === "size")
            defVal = "100";
        else if (fieldKey === "age")
            defVal = "30";
        return {
            id: "cd-" + Date.now().toString(36) + "-" + Math.floor(Math.random() * 9999),
            field: fieldKey,
            op: String(f.ops?.[0] ?? "is"),
            value: defVal
        };
    }

    Repeater {
        model: root.conds ?? []

        delegate: Row {
            required property var modelData
            required property int index
            spacing: 8

            StyledText {
                visible: index > 0
                anchors.verticalCenter: parent.verticalCenter
                text: Translation.tr("AND")
                font.pixelSize: 10
                font.weight: Font.Bold
                font.letterSpacing: 0.6
                color: root.tone === "secondary"
                    ? Appearance.colors.colOnSecondaryContainer
                    : Appearance.colors.colSubtext
                opacity: 0.7
            }

            M3EConditionChip {
                anchors.verticalCenter: parent.verticalCenter
                cond: modelData
                menuHost: root.menuHost
                fieldsMeta: root.fieldsMeta
                tone: root.tone
                onConditionChanged: nextCond => {
                    const arr = (root.conds ?? []).slice();
                    arr[index] = nextCond;
                    root.edited(arr);
                }
                onRemoveRequested: {
                    const arr = (root.conds ?? []).slice();
                    arr.splice(index, 1);
                    root.edited(arr);
                }
            }
        }
    }

    // Dashed "+ Condition" pill button
    Item {
        id: addCondBtn
        implicitHeight: 36
        implicitWidth: addCondRow.implicitWidth + 24

        DashedBorder {
            anchors.fill: parent
            radius: 18
            color: root.tone === "secondary"
                ? Qt.alpha(Appearance.colors.colOnSecondaryContainer, 0.45)
                : Qt.alpha(Appearance.colors.colOutline, 0.6)
            borderWidth: 1
            dashLength: 5
            gapLength: 4
        }

        RippleButton {
            anchors.fill: parent
            buttonRadius: 18
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: root.tone === "secondary"
                ? Qt.alpha(Appearance.colors.colOnSecondaryContainer, 0.08)
                : Qt.alpha(Appearance.colors.colOnSurface, 0.06)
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
                        onClick: () => {
                            const arr = (root.conds ?? []).slice();
                            arr.push(root._defaultCond(k));
                            root.edited(arr);
                        }
                    });
                }
                root.menuHost.openAtItem(addCondBtn, [items], 220, "left");
            }

            contentItem: Item {
                anchors.fill: parent
                Row {
                    id: addCondRow
                    anchors.centerIn: parent
                    spacing: 5
                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "add"
                        iconSize: 16
                        color: root.tone === "secondary"
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colOnSurfaceVariant
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Translation.tr("Condition")
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: root.tone === "secondary"
                            ? Appearance.colors.colOnSecondaryContainer
                            : Appearance.colors.colOnSurfaceVariant
                    }
                }
            }
        }
    }
}
