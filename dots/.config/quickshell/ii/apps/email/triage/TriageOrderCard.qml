import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs.modules.common
import qs.modules.common.widgets
import qs.services

ColumnLayout {
    id: root

    property var card: null
    property bool showDetails: false
    signal actionTriggered(var action, string extraText)

    readonly property var payload: (card && card.payload) ? card.payload : ({})
    readonly property int stage: Math.max(0, Math.min(3, Number(payload.stage || 0)))
    readonly property string itemName: payload.itemName || (card ? (card.title || "") : "")
    readonly property int itemCount: Math.max(1, Number(payload.itemCount || 1))
    readonly property string itemImage: payload.itemImage || ""
    readonly property string merchant: payload.merchant || (card ? (card.subtitle || "") : "")
    readonly property string orderNumber: payload.orderNumber || ""
    readonly property string etaKind: payload.etaKind || ""
    readonly property string etaValue: payload.etaValue || ""

    readonly property string deliveryHeadline: {
        if (stage >= 3) return Translation.tr("Delivered");
        if (etaKind === "today") return Translation.tr("Arriving today");
        if (etaKind === "tomorrow") return Translation.tr("Arriving tomorrow");
        if (etaKind === "date" && etaValue) return Translation.tr("Expected delivery: %1").arg(etaValue);
        if (etaKind === "text" && etaValue) return etaValue;
        if (stage === 2) return Translation.tr("Out for delivery");
        if (stage === 1) return Translation.tr("Your package has shipped");
        if (payload.paymentConfirmed) return Translation.tr("Payment confirmed");
        return Translation.tr("Order confirmed");
    }

    readonly property string statusText: {
        if (stage >= 3) return Translation.tr("Delivered");
        if (stage === 2) return Translation.tr("Out for delivery");
        if (stage === 1) return Translation.tr("Shipped");
        if (payload.paymentConfirmed) return Translation.tr("Payment confirmed");
        return Translation.tr("Order placed");
    }

    readonly property string statusIcon: {
        if (stage >= 3) return "check_circle";
        if (stage === 2) return "local_shipping";
        if (stage === 1) return "package_2";
        return "receipt_long";
    }

    readonly property var detailRows: {
        const rows = [];
        if (payload.carrier) rows.push({ label: Translation.tr("Carrier"), value: payload.carrier });
        if (payload.trackingNumber) rows.push({ label: Translation.tr("Tracking"), value: payload.trackingNumber });
        if (payload.total) rows.push({ label: Translation.tr("Total"), value: payload.total });
        if (payload.deliveryAddress) rows.push({ label: Translation.tr("Destination"), value: payload.deliveryAddress });
        return rows;
    }

    spacing: 16

    // 1. Product Header (Thumbnail + Full Item Title + Item Count & Merchant)
    RowLayout {
        Layout.fillWidth: true
        spacing: 14

        // Product thumbnail or M3E Cookie6Sided fallback
        Item {
            Layout.preferredWidth: 58
            Layout.preferredHeight: 58
            Layout.alignment: Qt.AlignVCenter

            readonly property bool imageReady: root.itemImage !== "" && productImg.status === Image.Ready

            MaterialShape {
                anchors.fill: parent
                visible: !parent.imageReady
                shape: MaterialShape.Shape.Cookie6Sided
                color: root.stage >= 3
                    ? Appearance.m3colors.m3successContainer
                    : Appearance.colors.colPrimaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.statusIcon
                    iconSize: 26
                    color: root.stage >= 3
                        ? Appearance.m3colors.m3onSuccessContainer
                        : Appearance.colors.colOnPrimaryContainer
                }
            }

            Rectangle {
                id: productImgBox
                anchors.fill: parent
                visible: parent.imageReady
                radius: Appearance.rounding.normal
                color: "#ffffff"
                antialiasing: true
                layer.enabled: true
                layer.smooth: true
                layer.effect: OpacityMask {
                    maskSource: Rectangle {
                        width: productImgBox.width
                        height: productImgBox.height
                        radius: productImgBox.radius
                        antialiasing: true
                    }
                }

                Image {
                    id: productImg
                    anchors.fill: parent
                    anchors.margins: 4
                    source: root.itemImage
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    smooth: true
                    mipmap: true
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 3

            StyledText {
                Layout.fillWidth: true
                text: root.itemName
                font.family: Appearance.font.family.title
                font.pixelSize: Appearance.font.pixelSize.large
                font.weight: Font.Bold
                color: Appearance.colors.colOnSurface
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: {
                    const countTxt = root.itemCount === 1
                        ? Translation.tr("1 item")
                        : Translation.tr("%1 items").arg(root.itemCount);
                    return root.merchant ? (countTxt + " · " + root.merchant) : countTxt;
                }
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnSurfaceVariant
                elide: Text.ElideRight
            }
        }
    }

    // 2. Hero Delivery Card (ETA Headline + Order Number Tile + 4-Stage Progress Bar)
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: heroColumn.implicitHeight + 36
        radius: Appearance.rounding.large
        color: Appearance.m3colors.m3surfaceContainerHigh

        ColumnLayout {
            id: heroColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 18
            spacing: 20

            // Top Row: Delivery Headline + Order Number Pill
            Flow {
                Layout.fillWidth: true
                spacing: 14

                ColumnLayout {
                    width: root.orderNumber !== "" && parent.width >= 480
                        ? Math.max(220, parent.width - orderNumberTile.implicitWidth - 18)
                        : parent.width
                    spacing: 6

                    StyledText {
                        Layout.fillWidth: true
                        text: root.deliveryHeadline
                        font.family: Appearance.font.family.title
                        font.pixelSize: 26
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnSurface
                        wrapMode: Text.WordWrap
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        MaterialSymbol {
                            text: root.statusIcon
                            iconSize: 16
                            color: root.stage >= 3
                                ? Appearance.m3colors.m3success
                                : Appearance.colors.colPrimary
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.merchant
                                ? (root.statusText + " · " + Translation.tr("Estimated by %1").arg(root.merchant))
                                : root.statusText
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnSurfaceVariant
                            elide: Text.ElideRight
                        }
                    }
                }

                // Copyable Order Number Tile (inspired by Gmail's "# Order number" block)
                RippleButton {
                    id: orderNumberTile
                    visible: root.orderNumber !== ""
                    padding: 0
                    implicitWidth: Math.ceil(orderTileRow.implicitWidth + 24)
                    implicitHeight: 52
                    buttonRadius: Appearance.rounding.normal
                    colBackground: Appearance.m3colors.m3surfaceContainerHighest
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active

                    onClicked: {
                        root.actionTriggered({
                            id: "copy_order_number",
                            label: Translation.tr("Copy order number"),
                            handler: "copy_text",
                            copyText: root.orderNumber
                        }, "");
                    }

                    contentItem: Item {
                        anchors.fill: parent

                        RowLayout {
                            id: orderTileRow
                            anchors.centerIn: parent
                            spacing: 10

                            StyledText {
                                text: "#"
                                font.family: Appearance.font.family.title
                                font.pixelSize: 20
                                font.weight: Font.Bold
                                color: Appearance.colors.colPrimary
                            }

                            ColumnLayout {
                                spacing: 1

                                StyledText {
                                    text: Translation.tr("Order number")
                                    font.pixelSize: Appearance.font.pixelSize.smallest
                                    font.weight: Font.Bold
                                    color: Appearance.colors.colOnSurfaceVariant
                                }

                                StyledText {
                                    text: root.orderNumber
                                    font.family: Appearance.font.family.monospace
                                    font.pixelSize: Appearance.font.pixelSize.small
                                    font.weight: Font.DemiBold
                                    color: Appearance.colors.colOnSurface
                                }
                            }

                            MaterialSymbol {
                                text: "content_copy"
                                iconSize: 15
                                color: Appearance.colors.colOnSurfaceVariant
                                opacity: orderNumberTile.hovered ? 1.0 : 0.65
                            }
                        }
                    }
                }
            }

            // 4-Stage Shipping Progress Stepper
            ColumnLayout {
                id: stepperCol
                Layout.fillWidth: true
                spacing: 8

                readonly property var stages: [
                    { label: Translation.tr("Ordered"), icon: "receipt_long" },
                    { label: Translation.tr("Shipped"), icon: "inventory_2" },
                    { label: Translation.tr("Out for delivery"), icon: "local_shipping" },
                    { label: Translation.tr("Delivered"), icon: "check" }
                ]

                // Segmented M3E pill track
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: 4
                        delegate: Rectangle {
                            required property int index
                            readonly property bool completed: index <= root.stage
                            readonly property bool current: index === root.stage

                            Layout.fillWidth: true
                            Layout.preferredHeight: current ? 8 : 6
                            radius: height / 2
                            color: completed
                                ? (root.stage >= 3 ? Appearance.m3colors.m3success : Appearance.colors.colPrimary)
                                : Appearance.m3colors.m3surfaceContainerHighest
                        }
                    }
                }

                // Stage labels
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: stepperCol.stages
                        delegate: StyledText {
                            required property var modelData
                            required property int index
                            readonly property bool completed: index <= root.stage
                            readonly property bool current: index === root.stage

                            Layout.fillWidth: true
                            text: modelData.label
                            horizontalAlignment: index === 0 ? Text.AlignLeft : (index === 3 ? Text.AlignRight : Text.AlignHCenter)
                            font.pixelSize: Appearance.font.pixelSize.smallest
                            font.weight: current ? Font.Bold : Font.Normal
                            color: current
                                ? Appearance.colors.colOnSurface
                                : (completed ? Appearance.colors.colOnSurfaceVariant : Appearance.colors.colOnSurfaceVariant)
                            opacity: completed ? 1.0 : 0.55
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    // 3. Optional Structured Details (toggled via top "Details" button, zero raw HTML/text)
    ColumnLayout {
        visible: root.showDetails && root.detailRows.length > 0
        Layout.fillWidth: true
        spacing: 4

        Repeater {
            model: root.detailRows
            delegate: Rectangle {
                required property var modelData
                required property int index
                readonly property int totalCount: root.detailRows.length

                Layout.fillWidth: true
                Layout.preferredHeight: 44
                color: Appearance.m3colors.m3surfaceContainerHigh
                topLeftRadius: index === 0 ? Appearance.rounding.large : Appearance.rounding.verysmall
                topRightRadius: index === 0 ? Appearance.rounding.large : Appearance.rounding.verysmall
                bottomLeftRadius: index === totalCount - 1 ? Appearance.rounding.large : Appearance.rounding.verysmall
                bottomRightRadius: index === totalCount - 1 ? Appearance.rounding.large : Appearance.rounding.verysmall

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16

                    StyledText {
                        text: modelData.label || ""
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSurfaceVariant
                    }

                    Item { Layout.fillWidth: true }

                    StyledText {
                        text: modelData.value || ""
                        font.pixelSize: Appearance.font.pixelSize.small
                        font.weight: Font.Bold
                        color: Appearance.colors.colOnSurface
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    // 4. Primary & Secondary Actions (Track package | View order | View item)
    Flow {
        Layout.fillWidth: true
        spacing: 10

        Repeater {
            model: (root.card && root.card.actions) ? root.card.actions : []
            delegate: TriageActionButton {
                required property var modelData
                label: Translation.tr(modelData.label || "")
                iconName: modelData.icon || ""
                style: modelData.style || "tonal"
                onClicked: root.actionTriggered(modelData, "")
            }
        }
    }
}
