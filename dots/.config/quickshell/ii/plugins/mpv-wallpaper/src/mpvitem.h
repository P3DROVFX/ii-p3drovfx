#pragma once

#include "sharedvideo.h"

#include <QQuickItem>
#include <QtQml/qqmlregistration.h>

class VideoNode;

// A looping, muted video in the scene graph; layers, effects and transforms
// apply to it like to any item. Items with the same source share one decoder and
// stay in step. While paused, the last picture stays on screen.
class MpvItem : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY pausedChanged)
    // True once the current file has produced a picture.
    Q_PROPERTY(bool hasVideo READ hasVideo NOTIFY hasVideoChanged)
    // vaapi, vulkan, nvdec, "no" for software, or empty before the first file.
    Q_PROPERTY(QString hwdec READ hwdec NOTIFY hwdecChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorStringChanged)

public:
    explicit MpvItem(QQuickItem *parent = nullptr);
    ~MpvItem() override;

    QString source() const { return m_source; }
    void setSource(const QString &source);
    bool paused() const { return m_paused; }
    void setPaused(bool paused);
    bool hasVideo() const { return m_hasVideo; }
    QString hwdec() const { return m_video ? m_video->decoder() : QString(); }
    QString errorString() const { return m_error; }

    // The node drawing this item, during sync only.
    VideoNode *videoNode() const { return *m_node; }

signals:
    void sourceChanged();
    void pausedChanged();
    void hasVideoChanged();
    void hwdecChanged();
    void errorStringChanged();
    // A new picture goes up with the next frame of the window.
    void frameAdvanced();

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    QSGNode *updatePaintNode(QSGNode *node, UpdatePaintNodeData *) override;

private:
    void open();
    void close();
    void takeFrame();
    void updatePlaying();
    void setHasVideo(bool value);
    void setError(const QString &error);

    std::shared_ptr<SharedVideo> m_video;
    // Cleared by the node itself: the scene graph deletes it whenever it likes.
    std::shared_ptr<VideoNode *> m_node = std::make_shared<VideoNode *>(nullptr);
    QString m_source;
    QString m_error;
    bool m_frameDirty = false;
    bool m_paused = false;
    bool m_playing = false; // counted as a player of m_video
    bool m_hasVideo = false;
};
