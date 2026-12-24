#pragma once

#include "sharedvideo.h"

#include <QSGGeometryNode>

#include <array>

class QQuickWindow;
class VideoMaterial;
class VideoTextures;

// Draws the current picture of a SharedVideo: two textures (luma, chroma) and a
// colour matrix, straight into the window. No framebuffer of its own.
// Lives on the render thread.
class VideoNode : public QSGGeometryNode {
public:
    // `*self` points to this node for as long as it lives.
    VideoNode(QQuickWindow *window, std::shared_ptr<VideoNode *> self);
    ~VideoNode() override;

    // During sync, GUI thread blocked.
    void setFrame(std::shared_ptr<const VideoFrame> frame);
    void setRect(const QRectF &rect);

    std::shared_ptr<VideoTextures> textures() const;
    QPointF textureCoordinate(QPointF point) const;

    // During rendering, GUI thread free: the upload happens here.
    void preprocess() override;

private:
    void updateGeometry();

    std::shared_ptr<VideoNode *> m_self;
    QQuickWindow *m_window;
    VideoMaterial *m_material;
    std::shared_ptr<const VideoFrame> m_pending;
    QRectF m_rect;
    // What the geometry depends on, of the last picture.
    QSize m_size;
    QRectF m_visible{0, 0, 1, 1}; // the part of the upright picture on screen, 0..1
    int m_rotation = 0;
    double m_sampleAspect = 1.0;
};

// The video again, blurred, along one edge: see EdgeBlurItem.
class EdgeBlurNode : public QSGGeometryNode {
public:
    struct Corner {
        QPointF position;
        QPointF texture;
        float distance; // from the blurred edge, 0..1
    };

    explicit EdgeBlurNode(std::shared_ptr<VideoTextures> textures);

    std::shared_ptr<VideoTextures> textures() const;
    // Sigmas in texture coordinates; `solid` is the share at full strength.
    void update(const std::array<Corner, 4> &corners, QSizeF strongSigma, QSizeF mediumSigma, float solid);
};
