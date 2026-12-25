#include "seekpreview.h"

#include <QElapsedTimer>
#include <QFileInfo>
#include <QPainter>
#include <QPainterPath>
#include <QQuickWindow>
#include <QSGSimpleTextureNode>
#include <QSGTexture>
#include <QUrl>

#include <mpv/client.h>
#include <mpv/render.h>

#include <algorithm>
#include <clocale>
#include <cmath>
#include <cstring>

namespace {

constexpr size_t kMaxCacheEntries = 24;
constexpr int kMaxPreviewWidth = 480;
constexpr int kReleaseDelayMs = 5000;
constexpr int kSeekTimeoutMs = 1500;
constexpr int kLoadTimeoutMs = 1500;

QString toLocalFileOnly(const QString &source)
{
    if (source.isEmpty())
        return {};
    if (source.startsWith(QLatin1String("file://")))
        return QUrl(source).toLocalFile();
    if (source.contains(QLatin1String("://")))
        return {};
    return source;
}

QImage roundCorners(const QImage &src, double radius)
{
    if (radius <= 0.0 || src.isNull())
        return src;
    QImage out(src.size(), QImage::Format_ARGB32_Premultiplied);
    out.fill(Qt::transparent);
    QPainter p(&out);
    p.setRenderHint(QPainter::Antialiasing, true);
    QPainterPath path;
    path.addRoundedRect(QRectF(0, 0, src.width(), src.height()), radius, radius);
    p.setClipPath(path);
    p.drawImage(0, 0, src);
    p.end();
    return out;
}

struct MpvPreviewState {
    mpv_handle *mpv = nullptr;
    mpv_render_context *renderCtx = nullptr;
    QString openPath;
    bool fileLoaded = false;

    std::mutex *ownerMpvMutex = nullptr;
    mpv_handle **ownerActiveMpv = nullptr;
    std::atomic<bool> *renderFlag = nullptr;

    ~MpvPreviewState() { destroy(); }

    static void onRenderUpdate(void *ctx)
    {
        auto *self = static_cast<MpvPreviewState *>(ctx);
        if (self->renderFlag)
            self->renderFlag->store(true, std::memory_order_release);
        // Only called while renderCtx is alive; renderCtx is freed before mpv.
        if (self->mpv)
            mpv_wakeup(self->mpv);
    }

    bool ensureCreated()
    {
        if (mpv && renderCtx)
            return true;
        destroy();

        // libmpv refuses any other numeric locale; setlocale is not thread-safe, so only when needed.
        const char *numeric = std::setlocale(LC_NUMERIC, nullptr);
        if (!numeric || std::strcmp(numeric, "C") != 0)
            std::setlocale(LC_NUMERIC, "C");
        mpv = mpv_create();
        if (!mpv)
            return false;

        auto setOpt = [this](const char *name, const char *val) {
            mpv_set_option_string(mpv, name, val);
        };

        setOpt("config", "no");
        setOpt("terminal", "no");
        setOpt("input-default-bindings", "no");
        setOpt("input-vo-keyboard", "no");
        setOpt("input-builtin-bindings", "no");
        setOpt("input-builtin-dragging", "no");
        setOpt("input-cursor", "no");
        setOpt("load-scripts", "no");
        setOpt("ytdl", "no");
        setOpt("osc", "no");
        setOpt("osd-level", "0");
        setOpt("aid", "no");
        setOpt("sid", "no");
        setOpt("ao", "null");
        setOpt("vo", "libmpv");
        setOpt("hwdec", "no");
        setOpt("pause", "yes");
        setOpt("keep-open", "yes");
        setOpt("hr-seek", "no");
        setOpt("demuxer-max-bytes", "4MiB");
        setOpt("demuxer-max-back-bytes", "1MiB");
        setOpt("cache", "no");
        setOpt("vd-lavc-threads", "2");
        setOpt("vd-lavc-skiploopfilter", "all");
        setOpt("vd-lavc-fast", "yes");
        setOpt("sws-fast", "yes");
        setOpt("audio-display", "no");
        setOpt("video-timing-offset", "0");
        setOpt("sub-auto", "no");
        setOpt("audio-file-auto", "no");

        if (mpv_initialize(mpv) < 0) {
            mpv_terminate_destroy(mpv);
            mpv = nullptr;
            return false;
        }

        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_SW)},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        if (mpv_render_context_create(&renderCtx, mpv, params) < 0) {
            renderCtx = nullptr;
            mpv_terminate_destroy(mpv);
            mpv = nullptr;
            return false;
        }

        if (renderFlag)
            renderFlag->store(false, std::memory_order_release);
        mpv_render_context_set_update_callback(renderCtx, &MpvPreviewState::onRenderUpdate, this);

        if (ownerMpvMutex && ownerActiveMpv) {
            std::lock_guard<std::mutex> lock(*ownerMpvMutex);
            *ownerActiveMpv = mpv;
        }
        return true;
    }

    void destroy()
    {
        if (ownerMpvMutex && ownerActiveMpv) {
            std::lock_guard<std::mutex> lock(*ownerMpvMutex);
            if (*ownerActiveMpv == mpv)
                *ownerActiveMpv = nullptr;
        }
        if (renderCtx) {
            // Free render context before mpv handle; clear callback first.
            mpv_render_context_set_update_callback(renderCtx, nullptr, nullptr);
            mpv_render_context_free(renderCtx);
            renderCtx = nullptr;
        }
        if (mpv) {
            mpv_terminate_destroy(mpv);
            mpv = nullptr;
        }
        openPath.clear();
        fileLoaded = false;
    }

    void drainEvents()
    {
        while (mpv) {
            mpv_event *ev = mpv_wait_event(mpv, 0.0);
            if (!ev || ev->event_id == MPV_EVENT_NONE)
                break;
        }
    }

    bool waitForEvent(int timeoutMs, bool wantFileLoaded, bool wantRestartOrFrame,
                      const std::function<bool()> &aborted)
    {
        QElapsedTimer timer;
        timer.start();
        while (timer.elapsed() < timeoutMs) {
            if (aborted())
                return false;

            const double remainSec = std::max(0.0, (timeoutMs - timer.elapsed()) / 1000.0);
            mpv_event *ev = mpv_wait_event(mpv, std::min(remainSec, 0.05));
            if (aborted())
                return false;

            if (ev && ev->event_id == MPV_EVENT_FILE_LOADED && wantFileLoaded) {
                fileLoaded = true;
                return true;
            }
            if (ev && ev->event_id == MPV_EVENT_END_FILE) {
                auto *end = static_cast<mpv_event_end_file *>(ev->data);
                if (end && end->reason == MPV_END_FILE_REASON_ERROR)
                    return false;
            }
            if (ev && ev->event_id == MPV_EVENT_PLAYBACK_RESTART && wantRestartOrFrame)
                return true;
            if (wantRestartOrFrame && renderFlag && renderFlag->load(std::memory_order_acquire)) {
                const uint64_t flags = mpv_render_context_update(renderCtx);
                renderFlag->store(false, std::memory_order_release);
                if (flags & MPV_RENDER_UPDATE_FRAME)
                    return true;
            }
        }
        return false;
    }

    double currentAspect() const
    {
        if (!mpv)
            return 16.0 / 9.0;
        double aspect = 0.0;
        if (mpv_get_property(mpv, "video-out-params/aspect", MPV_FORMAT_DOUBLE, &aspect) >= 0
            && std::isfinite(aspect) && aspect > 0.05) {
            return aspect;
        }
        int64_t dw = 0;
        int64_t dh = 0;
        if (mpv_get_property(mpv, "dwidth", MPV_FORMAT_INT64, &dw) >= 0
            && mpv_get_property(mpv, "dheight", MPV_FORMAT_INT64, &dh) >= 0
            && dw > 0 && dh > 0) {
            return static_cast<double>(dw) / static_cast<double>(dh);
        }
        return 16.0 / 9.0;
    }

    bool loadIfNeeded(const QString &path, const std::function<bool()> &aborted)
    {
        if (!ensureCreated())
            return false;
        if (openPath == path && fileLoaded)
            return true;

        drainEvents();
        if (renderFlag)
            renderFlag->store(false, std::memory_order_release);

        fileLoaded = false;
        openPath.clear();
        const QByteArray utf8 = path.toUtf8();
        const char *cmd[] = {"loadfile", utf8.constData(), "replace", nullptr};
        if (mpv_command(mpv, cmd) < 0)
            return false;

        if (!waitForEvent(kLoadTimeoutMs, true, false, aborted))
            return false;

        openPath = path;
        return true;
    }

    bool decodeKeyframe(const QString &path, double timeSec, int reqW, int reqH, double radius,
                        QImage *outImage, double *outAspect,
                        const std::function<bool()> &aborted)
    {
        Q_UNUSED(reqH);
        const bool wasSameFile = (openPath == path && fileLoaded);
        if (!loadIfNeeded(path, aborted))
            return false;

        if (aborted())
            return false;

        // Clear any pending update flag from before our seek.
        if (renderFlag)
            renderFlag->store(false, std::memory_order_release);
        if (renderCtx)
            mpv_render_context_update(renderCtx);

        if (timeSec > 0.0 || wasSameFile) {
            const QByteArray posStr = QByteArray::number(std::max(0.0, timeSec), 'f', 3);
            const char *seekCmd[] = {"seek", posStr.constData(), "absolute+keyframes", nullptr};
            if (mpv_command(mpv, seekCmd) < 0)
                return false;
        }

        // Wait for playback restart or a new rendered frame (max 1.5s).
        if (!waitForEvent(kSeekTimeoutMs, false, true, aborted))
            return false;

        if (aborted() || !renderCtx)
            return false;

        const double aspect = currentAspect();
        *outAspect = aspect;

        int dstW = std::clamp(reqW, 16, kMaxPreviewWidth);
        int dstH = std::max(16, static_cast<int>(std::lround(dstW / std::max(0.05, aspect))));
        if (dstH > kMaxPreviewWidth) {
            const double scale = static_cast<double>(kMaxPreviewWidth) / static_cast<double>(dstH);
            dstH = kMaxPreviewWidth;
            dstW = std::max(16, static_cast<int>(std::lround(dstW * scale)));
        }

        // Qt Format_RGB32 is 0xFFRRGGBB native-endian -> BGRX on little-endian, matching "bgr0".
        QImage img(dstW, dstH, QImage::Format_RGB32);
        img.fill(Qt::black);
        int swSize[2] = {dstW, dstH};
        char swFmt[] = "bgr0";
        size_t swStride = static_cast<size_t>(img.bytesPerLine());
        void *swPtr = img.bits();
        mpv_render_param rparams[] = {
            {MPV_RENDER_PARAM_SW_SIZE, swSize},
            {MPV_RENDER_PARAM_SW_FORMAT, swFmt},
            {MPV_RENDER_PARAM_SW_STRIDE, &swStride},
            {MPV_RENDER_PARAM_SW_POINTER, swPtr},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        if (mpv_render_context_render(renderCtx, rparams) < 0)
            return false;

        *outImage = radius > 0.0 ? roundCorners(img, radius) : img;
        return !outImage->isNull();
    }
};

} // namespace

SeekPreview::SeekPreview(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents, true);
    m_releaseTimer.setSingleShot(true);
    m_releaseTimer.setInterval(kReleaseDelayMs);
    connect(&m_releaseTimer, &QTimer::timeout, this, &SeekPreview::releaseWorkerAndCache);
}

SeekPreview::~SeekPreview()
{
    m_releaseTimer.stop();
    releaseWorkerAndCache();
}

void SeekPreview::setSource(const QString &source)
{
    if (m_source == source)
        return;
    m_source = source;
    m_hasFrame = false;
    m_ready = false;
    m_currentImage = QImage();
    m_imageDirty = true;
    emit sourceChanged();
    emit hasFrameChanged();
    emit readyChanged();
    update();

    releaseWorkerAndCache();
    if (m_active && !toLocalFileOnly(m_source).isEmpty())
        requestDecode();
}

void SeekPreview::setTime(double time)
{
    const double val = qMax(0.0, time);
    if (qFuzzyCompare(m_time, val))
        return;
    m_time = val;
    emit timeChanged();
    if (m_active)
        requestDecode();
}

void SeekPreview::setActive(bool active)
{
    if (m_active == active)
        return;
    m_active = active;
    emit activeChanged();
    if (m_active) {
        m_releaseTimer.stop();
        if (!toLocalFileOnly(m_source).isEmpty())
            requestDecode();
    } else {
        scheduleRelease();
    }
}

void SeekPreview::setRadius(double radius)
{
    const double val = qMax(0.0, radius);
    if (qFuzzyCompare(m_radius, val))
        return;
    m_radius = val;
    emit radiusChanged();
    if (m_active && !toLocalFileOnly(m_source).isEmpty())
        requestDecode();
}

void SeekPreview::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (m_active && newGeometry.size() != oldGeometry.size())
        requestDecode();
}

void SeekPreview::scheduleRelease()
{
    m_releaseTimer.start();
}

void SeekPreview::wakeMpv()
{
    std::lock_guard<std::mutex> lock(m_mpvMutex);
    if (m_activeMpv)
        mpv_wakeup(m_activeMpv);
}

void SeekPreview::releaseWorkerAndCache()
{
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_stopRequested = true;
        m_hasRequest = false;
        m_generation++;
    }
    m_cv.notify_all();
    wakeMpv();
    if (m_worker.joinable())
        m_worker.join();
    m_workerRunning = false;
    m_lru.clear();
    m_lruMap.clear();
    m_cacheSource.clear();
}

void SeekPreview::ensureWorker()
{
    if (m_workerRunning)
        return;
    m_stopRequested = false;
    m_workerRunning = true;
    m_worker = std::thread([this]() { workerLoop(); });
}

void SeekPreview::requestDecode()
{
    const QString local = toLocalFileOnly(m_source);
    if (local.isEmpty() || !QFileInfo::exists(local))
        return;
    ensureWorker();
    const double dpr = window() ? std::max(1.0, window()->devicePixelRatio()) : 1.0;
    const int w = width() > 0
        ? std::clamp(static_cast<int>(std::lround(width() * dpr)), 16, kMaxPreviewWidth)
        : 320;
    const int h = height() > 0
        ? std::max(16, static_cast<int>(std::lround(height() * dpr)))
        : 180;
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_reqSource = local;
        m_reqTime = m_time;
        m_reqWidth = w;
        m_reqHeight = h;
        m_reqRadius = m_radius;
        m_hasRequest = true;
    }
    m_cv.notify_one();
    wakeMpv();
}

void SeekPreview::workerLoop()
{
    MpvPreviewState state;
    state.ownerMpvMutex = &m_mpvMutex;
    state.ownerActiveMpv = &m_activeMpv;
    state.renderFlag = &m_renderUpdatePending;

    while (true) {
        QString reqSource;
        double reqTime = 0.0;
        int reqW = 320;
        int reqH = 180;
        double reqRadius = 0.0;
        quint64 gen = 0;

        {
            std::unique_lock<std::mutex> lock(m_mutex);
            m_cv.wait(lock, [this]() { return m_stopRequested || m_hasRequest; });
            if (m_stopRequested)
                break;
            reqSource = m_reqSource;
            reqTime = m_reqTime;
            reqW = m_reqWidth;
            reqH = m_reqHeight;
            reqRadius = m_reqRadius;
            gen = m_generation;
            m_hasRequest = false;
        }

        if (m_cacheSource != reqSource) {
            m_lru.clear();
            m_lruMap.clear();
            m_cacheSource = reqSource;
        }

        // Quantize to 1s buckets for quick cache lookup while scrubbing.
        const qint64 bucketKey = static_cast<qint64>(std::llround(reqTime));
        auto it = m_lruMap.find(bucketKey);
        if (it != m_lruMap.end()) {
            m_lru.splice(m_lru.begin(), m_lru, it->second);
            const QImage img = it->second->image;
            const double aspect = it->second->aspect;
            QMetaObject::invokeMethod(this, [this, img, aspect, gen]() {
                applyFrame(img, aspect, gen);
            }, Qt::QueuedConnection);
            continue;
        }

        auto aborted = [this, gen]() {
            std::lock_guard<std::mutex> lock(m_mutex);
            return m_stopRequested || m_hasRequest || gen != m_generation;
        };

        QImage img;
        double aspect = 16.0 / 9.0;
        if (!state.decodeKeyframe(reqSource, reqTime, reqW, reqH, reqRadius, &img, &aspect, aborted))
            continue;

        m_lru.push_front(CacheEntry{bucketKey, img, aspect});
        m_lruMap[bucketKey] = m_lru.begin();
        while (m_lru.size() > kMaxCacheEntries) {
            m_lruMap.erase(m_lru.back().keyMs);
            m_lru.pop_back();
        }

        QMetaObject::invokeMethod(this, [this, img, aspect, gen]() {
            applyFrame(img, aspect, gen);
        }, Qt::QueuedConnection);
    }

    // Destroy render context and libmpv handle on the worker thread.
    state.destroy();
}

void SeekPreview::applyFrame(const QImage &img, double aspect, quint64 gen)
{
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        if (gen != m_generation)
            return;
    }
    m_currentImage = img;
    m_imageDirty = true;
    if (!qFuzzyCompare(m_aspect, aspect)) {
        m_aspect = aspect;
        emit aspectChanged();
    }
    if (!m_ready) {
        m_ready = true;
        emit readyChanged();
    }
    if (!m_hasFrame) {
        m_hasFrame = true;
        emit hasFrameChanged();
    }
    update();
}

QSGNode *SeekPreview::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    if (m_currentImage.isNull() || !window()) {
        delete oldNode;
        return nullptr;
    }

    auto *node = static_cast<QSGSimpleTextureNode *>(oldNode);
    if (!node) {
        node = new QSGSimpleTextureNode();
        node->setOwnsTexture(true);
    }

    if (m_imageDirty) {
        QSGTexture *tex = window()->createTextureFromImage(m_currentImage);
        node->setTexture(tex);
        node->setFiltering(QSGTexture::Linear);
        m_imageDirty = false;
    }

    node->setRect(boundingRect());
    return node;
}
