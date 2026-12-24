#pragma once

#include "mpvitem.h"

#include <QPointer>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

// A progressive blur of a MpvItem along one edge, for the bar's fade.
//
// The QML way (ShaderEffectSource of the wallpaper, then blurs of it) redraws the
// whole window twice for every picture of the video, because a live source always
// asks for one more frame after its content changes; each of those frames makes the
// compositor blur and compose the full screen again. This draws in the same pass as
// the video, from the textures it already uploaded.
class EdgeBlurItem : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT

    // Has to be in the same window, and drawn before this item.
    Q_PROPERTY(MpvItem *video READ video WRITE setVideo NOTIFY changed)
    // The edge the blur starts from: Qt.TopEdge, BottomEdge, LeftEdge or RightEdge.
    Q_PROPERTY(Qt::Edge edge MEMBER m_edge NOTIFY changed)
    // Share of the item, from the edge, that keeps the full blur.
    Q_PROPERTY(qreal solid MEMBER m_solid NOTIFY changed)
    // Standard deviations in pixels: at the edge, and where the blur fades out.
    Q_PROPERTY(qreal strongSigma MEMBER m_strongSigma NOTIFY changed)
    Q_PROPERTY(qreal mediumSigma MEMBER m_mediumSigma NOTIFY changed)
    // Never read. Bind whatever moves the video relative to this item, so the blur
    // follows it while the video is paused.
    Q_PROPERTY(QVariant follow MEMBER m_follow NOTIFY changed)

public:
    explicit EdgeBlurItem(QQuickItem *parent = nullptr);

    MpvItem *video() const { return m_video; }
    void setVideo(MpvItem *video);

signals:
    void changed();

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    QSGNode *updatePaintNode(QSGNode *node, UpdatePaintNodeData *) override;

private:
    QPointer<MpvItem> m_video;
    Qt::Edge m_edge = Qt::TopEdge;
    qreal m_solid = 0;
    qreal m_strongSigma = 15;
    qreal m_mediumSigma = 6.5;
    QVariant m_follow;
};
