#include "mpvitem.h"

#include "videonode.h"

#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QUrl>

MpvItem::MpvItem(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
}

MpvItem::~MpvItem()
{
    close();
}

void MpvItem::componentComplete()
{
    QQuickItem::componentComplete();
    open();
}

void MpvItem::setSource(const QString &source)
{
    if (source == m_source)
        return;
    m_source = source;
    close();
    setHasVideo(false);
    setError(QString());
    if (isComponentComplete())
        open();
    emit sourceChanged();
}

void MpvItem::setPaused(bool paused)
{
    if (paused == m_paused)
        return;
    m_paused = paused;
    updatePlaying();
    emit pausedChanged();
}

void MpvItem::open()
{
    if (m_source.isEmpty())
        return;
    const QString path = m_source.startsWith(QStringLiteral("file://")) ? QUrl(m_source).toLocalFile() : m_source;
    m_video = SharedVideo::acquire(path);
    connect(m_video.get(), &SharedVideo::frameChanged, this, [this] {
        // A paused item keeps its picture while another screen plays on.
        if (m_playing || !m_hasVideo)
            takeFrame();
    });
    connect(m_video.get(), &SharedVideo::decoderChanged, this, &MpvItem::hwdecChanged);
    connect(m_video.get(), &SharedVideo::failed, this, [this] { setError(m_video->errorString()); });
    updatePlaying();
    // Another screen may have it running, or have found it broken, already.
    takeFrame();
    setError(m_video->errorString());
    emit hwdecChanged();
}

void MpvItem::close()
{
    if (!m_video)
        return;
    if (m_playing)
        m_video->removePlayer();
    m_playing = false;
    m_video->disconnect(this);
    m_video.reset();
}

void MpvItem::updatePlaying()
{
    const bool playing = m_video && !m_paused;
    if (playing == m_playing)
        return;
    m_playing = playing;
    if (playing)
        m_video->addPlayer();
    else if (m_video)
        m_video->removePlayer();
}

void MpvItem::takeFrame()
{
    if (!m_video->currentFrame())
        return;
    m_frameDirty = true;
    update();
    emit frameAdvanced();
    setHasVideo(true);
}

void MpvItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    update();
}

QSGNode *MpvItem::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    if (!m_video || !m_hasVideo || window()->rendererInterface()->graphicsApi() != QSGRendererInterface::OpenGL) {
        delete old;
        return nullptr;
    }
    auto *node = static_cast<VideoNode *>(old);
    if (!node) {
        node = new VideoNode(window(), m_node);
        // An edge blur that synced before this found no node to draw from.
        QMetaObject::invokeMethod(this, &MpvItem::frameAdvanced, Qt::QueuedConnection);
        m_frameDirty = true; // a new window (or scene graph) has nothing uploaded
    }
    node->setRect(boundingRect());
    if (m_frameDirty)
        node->setFrame(m_video->currentFrame());
    m_frameDirty = false;
    return node;
}

void MpvItem::setHasVideo(bool value)
{
    if (value == m_hasVideo)
        return;
    m_hasVideo = value;
    emit hasVideoChanged();
}

void MpvItem::setError(const QString &error)
{
    if (error == m_error)
        return;
    m_error = error;
    if (!error.isEmpty())
        qWarning("MpvWallpaper: %s: %s", qUtf8Printable(m_source), qUtf8Printable(error));
    emit errorStringChanged();
}
