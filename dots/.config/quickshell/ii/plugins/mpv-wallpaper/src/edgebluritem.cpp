#include "edgebluritem.h"

#include "videonode.h"

#include <QTransform>

#include <cmath>

EdgeBlurItem::EdgeBlurItem(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(this, &EdgeBlurItem::changed, this, &QQuickItem::update);
}

void EdgeBlurItem::setVideo(MpvItem *video)
{
    if (video == m_video)
        return;
    if (m_video)
        m_video->disconnect(this);
    m_video = video;
    if (video) {
        connect(video, &MpvItem::frameAdvanced, this, &QQuickItem::update);
        connect(video, &QObject::destroyed, this, &EdgeBlurItem::changed);
    }
    emit changed();
}

void EdgeBlurItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    update();
}

QSGNode *EdgeBlurItem::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<EdgeBlurNode *>(old);
    // Null until the video has synced once; it announces itself then.
    VideoNode *videoNode = m_video && m_video->window() == window() ? m_video->videoNode() : nullptr;
    if (!videoNode || width() <= 0 || height() <= 0 || m_video->width() <= 0 || m_video->height() <= 0) {
        delete node;
        return nullptr;
    }
    if (node && node->textures() != videoNode->textures()) {
        delete node;
        node = nullptr;
    }
    if (!node)
        node = new EdgeBlurNode(videoNode->textures());

    const QTransform toVideo = itemTransform(m_video, nullptr);
    const auto textureAt = [&](QPointF point) {
        const QPointF p = toVideo.map(point);
        return videoNode->textureCoordinate({p.x() / m_video->width(), p.y() / m_video->height()});
    };
    const auto distance = [&](QPointF point) -> float {
        switch (m_edge) {
        case Qt::BottomEdge:
            return 1 - point.y() / height();
        case Qt::LeftEdge:
            return point.x() / width();
        case Qt::RightEdge:
            return 1 - point.x() / width();
        default:
            return point.y() / height();
        }
    };
    std::array<EdgeBlurNode::Corner, 4> corners;
    const QPointF points[] = {{0, 0}, {0, height()}, {width(), 0}, {width(), height()}};
    for (int i = 0; i < 4; ++i)
        corners[i] = {points[i], textureAt(points[i]), distance(points[i])};

    // One pixel of this item, in texture coordinates.
    const QPointF origin = textureAt({0, 0}), right = textureAt({1, 0}) - origin, down = textureAt({0, 1}) - origin;
    const QSizeF pixel(std::hypot(right.x(), down.x()), std::hypot(right.y(), down.y()));
    node->update(corners, pixel * m_strongSigma, pixel * m_mediumSigma, float(qBound(0.0, m_solid, 0.999)));
    return node;
}
