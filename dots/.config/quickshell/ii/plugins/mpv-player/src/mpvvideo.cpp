#include "mpvvideo.h"

#include <QColor>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QOpenGLContext>
#include <QOpenGLFramebufferObject>
#include <QOpenGLFramebufferObjectFormat>
#include <QOpenGLFunctions>
#include <QQuickWindow>
#include <QSGRendererInterface>
#include <QStandardPaths>
#include <QUrl>
#include <QtGui/qguiapplication_platform.h>

#include <mpv/client.h>
#include <mpv/render_gl.h>

#include <clocale>
#include <cmath>
#include <fcntl.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif
#include <thread>
#include <unistd.h>

namespace {

constexpr quint64 kKeyframeSeekReplyId = 0x5345454bULL;
constexpr quint64 kExactSeekReplyTag = 0x534b000000000000ULL;
constexpr quint64 kBufferedObserveId = 0x42554646ULL;

QString sanitizeForLog(const QString &input)
{
    if (!input.contains(QLatin1String("://")))
        return input;
    QUrl url(input);
    if (!url.isValid())
        return input;
    url.setUserName(QString());
    url.setPassword(QString());
    url.setQuery(QString());
    url.setFragment(QString());
    return url.toString();
}

void *glProcAddress(void *, const char *name)
{
    QOpenGLContext *context = QOpenGLContext::currentContext();
    return context ? reinterpret_cast<void *>(context->getProcAddress(name)) : nullptr;
}

template<typename Fn>
void postToItem(const std::shared_ptr<MpvCore> &core, Fn fn)
{
    if (!core || !core->alive.load(std::memory_order_acquire))
        return;
    QPointer<QQuickItem> item = core->item;
    if (!item || !qApp)
        return;
    QMetaObject::invokeMethod(qApp, [core, item, fn = std::move(fn)]() mutable {
        if (!core->alive.load(std::memory_order_acquire))
            return;
        if (auto *video = qobject_cast<MpvVideo *>(item.data()))
            fn(video);
    }, Qt::QueuedConnection);
}

void setOptionSilent(mpv_handle *mpv, const char *name, const char *value)
{
    mpv_set_option_string(mpv, name, value);
}

void setOptionWarn(mpv_handle *mpv, const char *name, const char *value)
{
    const int err = mpv_set_option_string(mpv, name, value);
    if (err < 0)
        qWarning("MpvPlayer: option %s=%s rejected: %s", name, value, mpv_error_string(err));
}

QVariant mpvNodeToVariant(const mpv_node *node)
{
    if (!node)
        return {};
    switch (node->format) {
    case MPV_FORMAT_STRING:
        return node->u.string ? QString::fromUtf8(node->u.string) : QString();
    case MPV_FORMAT_FLAG:
        return node->u.flag != 0;
    case MPV_FORMAT_INT64:
        return static_cast<qlonglong>(node->u.int64);
    case MPV_FORMAT_DOUBLE:
        return node->u.double_;
    case MPV_FORMAT_NODE_ARRAY: {
        QVariantList list;
        if (node->u.list) {
            list.reserve(node->u.list->num);
            for (int i = 0; i < node->u.list->num; ++i)
                list.append(mpvNodeToVariant(&node->u.list->values[i]));
        }
        return list;
    }
    case MPV_FORMAT_NODE_MAP: {
        QVariantMap map;
        if (node->u.list) {
            for (int i = 0; i < node->u.list->num; ++i) {
                if (node->u.list->keys && node->u.list->keys[i]) {
                    map.insert(QString::fromUtf8(node->u.list->keys[i]),
                               mpvNodeToVariant(&node->u.list->values[i]));
                }
            }
        }
        return map;
    }
    case MPV_FORMAT_NONE:
    default:
        return {};
    }
}

QString findPreferredVaapiDevice()
{
    QDir drmDir(QStringLiteral("/sys/class/drm"));
    const QStringList entries = drmDir.entryList({QStringLiteral("renderD*")}, QDir::Dirs, QDir::Name);
    for (const QString &entry : entries) {
        QFile vendorFile(drmDir.filePath(entry + QStringLiteral("/device/vendor")));
        if (!vendorFile.open(QIODevice::ReadOnly))
            continue;
        const QByteArray vendor = vendorFile.readAll().trimmed().toLower();
        if (vendor == "0x8086" || vendor == "0x1002") {
            const QString devPath = QStringLiteral("/dev/dri/") + entry;
            if (QFileInfo::exists(devPath))
                return devPath;
        }
    }
    return {};
}

bool isNetworkUrl(const QString &source)
{
    return source.startsWith(QLatin1String("http://"), Qt::CaseInsensitive)
        || source.startsWith(QLatin1String("https://"), Qt::CaseInsensitive);
}

bool isDirectMediaUrl(const QString &source)
{
    const QUrl url(source);
    const QString path = url.path().toLower();
    static const char *const kExts[] = {
        ".mp4", ".mkv", ".webm", ".mov", ".avi", ".m4v", ".ts", ".m2ts",
        ".m3u8", ".mpd", ".flv", ".wmv", ".ogv", ".ogg", ".opus", ".mp3",
        ".flac", ".wav", ".aac", ".m4a",
    };
    for (const char *ext : kExts) {
        if (path.endsWith(QLatin1String(ext)))
            return true;
    }
    return false;
}

QString toMpvLocalOrUrl(const QString &source)
{
    if (source.startsWith(QLatin1String("file://")))
        return QUrl(source).toLocalFile();
    return source;
}

QString toMpvColor(const QString &colorStr)
{
    if (colorStr.isEmpty())
        return {};
    const QColor c(colorStr);
    if (!c.isValid())
        return colorStr;
    return c.name(QColor::HexArgb);
}

QString readMpvString(mpv_handle *mpv, const char *name)
{
    char *val = mpv_get_property_string(mpv, name);
    if (!val)
        return {};
    const QString out = QString::fromUtf8(val);
    mpv_free(val);
    return out;
}

bool readMpvDouble(mpv_handle *mpv, const char *name, double *out)
{
    double v = 0.0;
    if (mpv_get_property(mpv, name, MPV_FORMAT_DOUBLE, &v) < 0)
        return false;
    *out = v;
    return true;
}

bool readMpvInt64(mpv_handle *mpv, const char *name, qint64 *out)
{
    int64_t v = 0;
    if (mpv_get_property(mpv, name, MPV_FORMAT_INT64, &v) < 0)
        return false;
    *out = v;
    return true;
}

bool readMpvFlag(mpv_handle *mpv, const char *name, bool *out)
{
    int v = 0;
    if (mpv_get_property(mpv, name, MPV_FORMAT_FLAG, &v) < 0)
        return false;
    *out = (v != 0);
    return true;
}

} // namespace

void MpvCore::freeRenderContext()
{
    mpv_render_context *c = nullptr;
    {
        std::lock_guard<std::mutex> lock(ctxMutex);
        c = ctx.exchange(nullptr, std::memory_order_acq_rel);
        if (c)
            mpv_render_context_set_update_callback(c, nullptr, nullptr);
    }
    if (c)
        mpv_render_context_free(c);

    // Must outlive mpv_render_context_free.
    int fd = -1;
    mpv_opengl_drm_params_v2 *params = nullptr;
    {
        std::lock_guard<std::mutex> lock(ctxMutex);
        fd = vaapiRenderFd;
        vaapiRenderFd = -1;
        params = static_cast<mpv_opengl_drm_params_v2 *>(drmParams);
        drmParams = nullptr;
    }
    delete params;
    if (fd >= 0)
        ::close(fd);
}

MpvCore::~MpvCore()
{
    mpv_handle *h = mpv;
    mpv = nullptr;

    freeRenderContext();

    if (h) {
        mpv_set_wakeup_callback(h, nullptr, nullptr);
        // Tear down off the GUI thread so slow audio/demux shutdown never stalls UI.
        std::thread([h]() {
            mpv_terminate_destroy(h);
#ifdef __GLIBC__
            malloc_trim(0);
#endif
        }).detach();
    }
}

class MpvRenderer : public QQuickFramebufferObject::Renderer {
public:
    explicit MpvRenderer(std::shared_ptr<MpvCore> core)
        : m_core(std::move(core))
    {
    }

    ~MpvRenderer() override
    {
        // Render thread with GL context current: only safe place to free ctx.
        m_core->freeRenderContext();
    }

    QOpenGLFramebufferObject *createFramebufferObject(const QSize &size) override
    {
        if (!m_core->ctx.load(std::memory_order_acquire) && m_core->mpv)
            createContext();
        m_lastSize = size;
        m_sizeChanged = true;
        m_clearedOnce = false;
        QOpenGLFramebufferObjectFormat format;
        format.setAttachment(QOpenGLFramebufferObject::NoAttachment);
        return new QOpenGLFramebufferObject(size, format);
    }

    void render() override
    {
        QOpenGLFramebufferObject *fbo = framebufferObject();
        if (!fbo)
            return;

        if (!m_clearedOnce) {
            m_clearedOnce = true;
            if (auto *glCtx = QOpenGLContext::currentContext()) {
                if (auto *gl = glCtx->functions()) {
                    gl->glClearColor(0.0f, 0.0f, 0.0f, 0.0f);
                    gl->glClear(GL_COLOR_BUFFER_BIT);
                }
            }
        }

        mpv_render_context *c = m_core->ctx.load(std::memory_order_acquire);
        if (!c)
            return;

        const uint64_t flags = mpv_render_context_update(c);
        const bool hasNewFrame = (flags & MPV_RENDER_UPDATE_FRAME) != 0;
        const bool force = m_sizeChanged || m_core->needsRender.exchange(false, std::memory_order_acq_rel);
        if (!hasNewFrame && !force && !m_renderedOnce)
            return;
        m_sizeChanged = false;
        m_renderedOnce = true;

        QQuickWindow *window = m_window.data();
        if (window)
            window->beginExternalCommands();

        mpv_opengl_fbo target{
            static_cast<int>(fbo->handle()),
            fbo->width(),
            fbo->height(),
            0
        };
        int flipY = 0;
        int blockForTargetTime = 0;
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_OPENGL_FBO, &target},
            {MPV_RENDER_PARAM_FLIP_Y, &flipY},
            {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &blockForTargetTime},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        mpv_render_context_render(c, params);

        if (window)
            window->endExternalCommands();
    }

    void synchronize(QQuickFramebufferObject *item) override
    {
        m_window = item->window();
        if (auto *fbo = framebufferObject()) {
            if (fbo->size() != m_lastSize) {
                m_lastSize = fbo->size();
                m_sizeChanged = true;
            }
        }
    }

private:
    void createContext()
    {
        QQuickWindow *window = m_window.data();
        if (window && window->rendererInterface()) {
            const auto api = window->rendererInterface()->graphicsApi();
            if (api != QSGRendererInterface::OpenGL && api != QSGRendererInterface::Unknown) {
                postToItem(m_core, [](MpvVideo *video) {
                    video->setFailed(QStringLiteral("libmpv requires the OpenGL scene graph backend"));
                });
                return;
            }
        }

        bool isSoftwareOrNvidia = false;
        if (!m_rendererQueried) {
            m_rendererQueried = true;
            if (auto *glCtx = QOpenGLContext::currentContext()) {
                if (auto *gl = glCtx->functions()) {
                    if (const GLubyte *r = gl->glGetString(GL_RENDERER)) {
                        const QString name = QString::fromUtf8(reinterpret_cast<const char *>(r));
                        m_rendererName = name;
                        postToItem(m_core, [name](MpvVideo *video) {
                            video->setRendererName(name);
                        });
                    }
                }
            }
        }
        const QString rLower = m_rendererName.toLower();
        isSoftwareOrNvidia = rLower.contains(QLatin1String("nvidia"))
            || rLower.contains(QLatin1String("llvmpipe"))
            || rLower.contains(QLatin1String("softpipe"))
            || rLower.contains(QLatin1String("swiftshader"));

        mpv_opengl_init_params glInit{glProcAddress, nullptr};
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
            {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &glInit},
            {MPV_RENDER_PARAM_INVALID, nullptr},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };

        int vaapiFd = -1;
        std::unique_ptr<mpv_opengl_drm_params_v2> drmParams;
        // Only pass DRM_DISPLAY_V2 for zero-copy VAAPI when GL is on the Intel/AMD
        // GPU itself; cross-GPU dmabuf import into NVIDIA produces corrupted frames.
        const QString vaapiDev = isSoftwareOrNvidia ? QString() : findPreferredVaapiDevice();
        if (!vaapiDev.isEmpty()) {
            const QByteArray devUtf8 = vaapiDev.toUtf8();
            vaapiFd = ::open(devUtf8.constData(), O_RDWR | O_CLOEXEC);
            if (vaapiFd >= 0) {
                drmParams = std::make_unique<mpv_opengl_drm_params_v2>();
                drmParams->fd = -1;
                drmParams->crtc_id = 0;
                drmParams->connector_id = 0;
                drmParams->atomic_request_ptr = nullptr;
                drmParams->render_fd = vaapiFd;
                params[2] = {MPV_RENDER_PARAM_DRM_DISPLAY_V2, drmParams.get()};
            }
        }
#if QT_CONFIG(wayland)
        if (vaapiFd < 0) {
            if (auto *wayland = qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>()) {
                if (wl_display *display = wayland->display())
                    params[2] = {MPV_RENDER_PARAM_WL_DISPLAY, display};
            }
        }
#endif
        // "auto" makes libmpv load every interop here, CUDA included. Load only the one this
        // GPU can use: the *-copy decoders open their own device and need none.
        const char *interop = vaapiFd >= 0 ? "vaapi"
            : (!findPreferredVaapiDevice().isEmpty() ? "no" : "auto");
        mpv_set_option_string(m_core->mpv, "gpu-hwdec-interop", interop);

        mpv_render_context *newCtx = nullptr;
        const int err = mpv_render_context_create(&newCtx, m_core->mpv, params);
        if (err < 0 || !newCtx) {
            if (vaapiFd >= 0)
                ::close(vaapiFd);
            const QString msg = QStringLiteral("Failed to create mpv OpenGL render context: %1")
                .arg(QString::fromUtf8(mpv_error_string(err)));
            postToItem(m_core, [msg](MpvVideo *video) {
                video->setFailed(msg);
            });
            return;
        }

        // Capture shared_ptr by value in a heap wrapper? No: mpv frees callbacks only
        // when we unset them in ~MpvRenderer / ~MpvCore before destroying the context,
        // so raw pointer to MpvCore (owned by MpvRenderer via shared_ptr) is safe.
        {
            std::lock_guard<std::mutex> lock(m_core->ctxMutex);
            m_core->vaapiRenderFd = vaapiFd;
            m_core->drmParams = drmParams.release();
            m_core->ctx.store(newCtx, std::memory_order_release);
        }
        mpv_render_context_set_update_callback(newCtx, [](void *data) {
            auto *core = static_cast<MpvCore *>(data);
            if (!core->alive.load(std::memory_order_acquire))
                return;
            core->needsRender.store(true, std::memory_order_release);
            if (core->updateQueued.exchange(true, std::memory_order_acq_rel))
                return;
            QPointer<QQuickItem> item = core->item;
            if (!item || !qApp) {
                core->updateQueued.store(false, std::memory_order_release);
                return;
            }
            QMetaObject::invokeMethod(qApp, [core, item]() {
                core->updateQueued.store(false, std::memory_order_release);
                if (!core->alive.load(std::memory_order_acquire))
                    return;
                if (auto *video = qobject_cast<MpvVideo *>(item.data())) {
                    video->update();
                    emit video->frameReady();
                }
            }, Qt::QueuedConnection);
        }, m_core.get());

        postToItem(m_core, [](MpvVideo *video) {
            video->onContextReady();
        });
    }

    std::shared_ptr<MpvCore> m_core;
    QPointer<QQuickWindow> m_window;
    QSize m_lastSize;
    bool m_sizeChanged = false;
    bool m_renderedOnce = false;
    bool m_clearedOnce = false;
    bool m_rendererQueried = false;
    QString m_rendererName;
};

MpvVideo::MpvVideo(QQuickItem *parent)
    : QQuickFramebufferObject(parent)
    , m_core(std::make_shared<MpvCore>())
{
    m_core->item = this;
    setFlag(ItemHasContents, true);
    m_positionTimer.start();
    m_bufferedTimer.start();
    initMpv();
}

MpvVideo::~MpvVideo()
{
    m_core->alive.store(false, std::memory_order_release);
    if (m_connectedWindow) {
        disconnect(m_connectedWindow, nullptr, this, nullptr);
        m_connectedWindow = nullptr;
    }
    if (m_core->mpv)
        mpv_set_wakeup_callback(m_core->mpv, nullptr, nullptr);
}

QQuickFramebufferObject::Renderer *MpvVideo::createRenderer() const
{
    return new MpvRenderer(m_core);
}

void MpvVideo::initMpv()
{
    std::setlocale(LC_NUMERIC, "C");
    mpv_handle *mpv = mpv_create();
    if (!mpv) {
        setFailed(QStringLiteral("mpv_create failed"));
        return;
    }
    m_core->mpv = mpv;

    // Disable config, scripts, terminal, input bindings, and OSD.
    setOptionWarn(mpv, "config", "no");
    setOptionWarn(mpv, "load-scripts", "no");
    setOptionSilent(mpv, "osc", "no");
    setOptionSilent(mpv, "load-stats-overlay", "no");
    setOptionSilent(mpv, "load-console", "no");
    setOptionSilent(mpv, "load-osd-console", "no");
    setOptionSilent(mpv, "load-auto-profiles", "no");
    setOptionSilent(mpv, "load-select", "no");
    setOptionSilent(mpv, "load-commands", "no");
    setOptionSilent(mpv, "load-positioning", "no");
    setOptionSilent(mpv, "load-context-menu", "no");
    setOptionWarn(mpv, "terminal", "no");
    setOptionWarn(mpv, "input-default-bindings", "no");
    setOptionWarn(mpv, "input-vo-keyboard", "no");
    setOptionWarn(mpv, "input-media-keys", "no");
    setOptionWarn(mpv, "osd-level", "0");

    setOptionWarn(mpv, "vo", "libmpv");
    setOptionWarn(mpv, "idle", "yes");
    setOptionWarn(mpv, "keep-open", "yes");
    setOptionWarn(mpv, "ytdl", "no");
    setOptionWarn(mpv, "cache", "auto");
    setOptionWarn(mpv, "demuxer-max-bytes", "16MiB");
    setOptionWarn(mpv, "demuxer-max-back-bytes", "4MiB");
    setOptionWarn(mpv, "sub-auto", m_autoLoadSubtitles ? "fuzzy" : "no");
    setOptionWarn(mpv, "audio-client-name", "ii Video");
    setOptionWarn(mpv, "force-window", "no");
    setOptionWarn(mpv, "audio-display", "no");
    setOptionWarn(mpv, "volume-max", "150");
    setOptionWarn(mpv, "save-position-on-quit", "no");
    setOptionWarn(mpv, "resume-playback", "no");
    setOptionWarn(mpv, "hwdec-codecs", "all");

    const QByteArray aoOverride = qgetenv("II_VIDEO_AO");
    if (!aoOverride.isEmpty())
        setOptionWarn(mpv, "ao", aoOverride.constData());

    m_vaapiDevice = findPreferredVaapiDevice();
    if (!m_vaapiDevice.isEmpty())
        setOptionSilent(mpv, "vaapi-device", m_vaapiDevice.toUtf8().constData());

    if (mpv_initialize(mpv) < 0) {
        setFailed(QStringLiteral("mpv_initialize failed"));
        return;
    }

    m_backendVersion = readMpvString(mpv, "mpv-version");
    emit backendVersionChanged();

    applyHwdec();
    applyQuality();
    applyFillMode();
    applySubtitleAssOverride();

    // Observe properties.
    mpv_observe_property(mpv, 0, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, 0, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, 0, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, 0, "eof-reached", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, 0, "paused-for-cache", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, 0, "seekable", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, 0, "media-title", MPV_FORMAT_STRING);
    mpv_observe_property(mpv, 0, "hwdec-current", MPV_FORMAT_STRING);
    mpv_observe_property(mpv, 0, "chapter", MPV_FORMAT_INT64);
    mpv_observe_property(mpv, 0, "width", MPV_FORMAT_INT64);
    mpv_observe_property(mpv, 0, "height", MPV_FORMAT_INT64);
    mpv_observe_property(mpv, 0, "video-params/aspect", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, 0, "track-list", MPV_FORMAT_NODE);
    mpv_observe_property(mpv, 0, "chapter-list", MPV_FORMAT_NODE);
    mpv_observe_property(mpv, 0, "metadata", MPV_FORMAT_NODE);
    mpv_observe_property(mpv, 0, "aid", MPV_FORMAT_INT64);
    mpv_observe_property(mpv, 0, "sid", MPV_FORMAT_INT64);
    mpv_observe_property(mpv, 0, "volume", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, 0, "mute", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, 0, "speed", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, 0, "ab-loop-a", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, 0, "ab-loop-b", MPV_FORMAT_DOUBLE);

    updateBufferedObservation();

    const QByteArray logLevel = qgetenv("II_VIDEO_MPV_LOG");
    mpv_request_log_messages(mpv, logLevel.isEmpty() ? "error" : logLevel.constData());
    mpv_set_wakeup_callback(mpv, [](void *data) {
        auto *core = static_cast<MpvCore *>(data);
        if (!core->alive.load(std::memory_order_acquire))
            return;
        if (core->eventsQueued.exchange(true, std::memory_order_acq_rel))
            return;
        QPointer<QQuickItem> item = core->item;
        if (!item || !qApp) {
            core->eventsQueued.store(false, std::memory_order_release);
            return;
        }
        QMetaObject::invokeMethod(qApp, [core, item]() {
            core->eventsQueued.store(false, std::memory_order_release);
            if (!core->alive.load(std::memory_order_acquire))
                return;
            if (auto *video = qobject_cast<MpvVideo *>(item.data()))
                video->drainEvents();
        }, Qt::QueuedConnection);
    }, m_core.get());
}

void MpvVideo::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickFramebufferObject::itemChange(change, value);
    if (change == ItemSceneChange) {
        if (m_connectedWindow) {
            disconnect(m_connectedWindow, nullptr, this, nullptr);
            m_connectedWindow = nullptr;
        }
        if (QQuickWindow *win = value.window) {
            m_connectedWindow = win;
            connect(win, &QQuickWindow::frameSwapped, this, &MpvVideo::onFrameSwapped, Qt::DirectConnection);
            checkGraphicsApi();
        }
    }
}

void MpvVideo::checkGraphicsApi()
{
    if (!m_connectedWindow || !m_connectedWindow->rendererInterface())
        return;
    const auto api = m_connectedWindow->rendererInterface()->graphicsApi();
    if (api != QSGRendererInterface::OpenGL && api != QSGRendererInterface::Unknown) {
        setFailed(QStringLiteral("libmpv requires the OpenGL scene graph backend"));
    }
}

void MpvVideo::onFrameSwapped()
{
    std::lock_guard<std::mutex> lock(m_core->ctxMutex);
    mpv_render_context *c = m_core->ctx.load(std::memory_order_acquire);
    if (c)
        mpv_render_context_report_swap(c);
}

void MpvVideo::onContextReady()
{
    setReady(true);
    if (m_pendingLoad || !m_source.isEmpty()) {
        m_pendingLoad = false;
        loadSource();
    }
}

void MpvVideo::setFailed(const QString &error)
{
    if (m_failed && m_errorString == error)
        return;
    m_failed = true;
    setError(error);
    setStatus(QStringLiteral("error"));
    emit failedChanged();
    emit errorOccurred(error);
}

void MpvVideo::setStatus(const QString &status)
{
    if (m_status == status)
        return;
    m_status = status;
    emit statusChanged();
    updatePlaying();
}

void MpvVideo::setError(const QString &error)
{
    if (m_errorString == error)
        return;
    m_errorString = error;
    if (!error.isEmpty())
        qWarning("MpvPlayer: %s", qUtf8Printable(sanitizeForLog(error)));
    emit errorStringChanged();
}

void MpvVideo::setReady(bool ready)
{
    if (m_ready == ready)
        return;
    m_ready = ready;
    emit readyChanged();
}

void MpvVideo::setRendererName(const QString &name)
{
    if (m_rendererName == name)
        return;
    m_rendererName = name;
    emit rendererNameChanged();
}

void MpvVideo::updatePlaying()
{
    const bool nowPlaying = m_fileLoaded && !m_paused && !m_eofReached
        && m_status != QLatin1String("idle")
        && m_status != QLatin1String("error")
        && m_status != QLatin1String("ended");
    if (nowPlaying == m_playing)
        return;
    m_playing = nowPlaying;
    emit playingChanged();
}

void MpvVideo::updateVideoDimensions()
{
    int w = m_rawVideoWidth;
    int h = m_rawVideoHeight;
    if (w > 0 && h > 0 && m_videoAspect > 0.0) {
        const double rawAspect = double(w) / double(h);
        if (std::abs(m_videoAspect - rawAspect) > 0.01)
            w = qRound(h * m_videoAspect);
    }
    const int rot = ((m_rotation90 % 360) + 360) % 360;
    if (rot == 90 || rot == 270)
        std::swap(w, h);
    if (w != m_videoWidth) {
        m_videoWidth = w;
        emit videoWidthChanged();
    }
    if (h != m_videoHeight) {
        m_videoHeight = h;
        emit videoHeightChanged();
    }
}

void MpvVideo::applyFillMode()
{
    if (!m_core->mpv)
        return;
    if (m_fillMode == QLatin1String("fill")) {
        setMpvPropertyString("keepaspect", QStringLiteral("yes"));
        setMpvPropertyDouble("panscan", 1.0);
        setMpvPropertyString("video-unscaled", QStringLiteral("no"));
    } else if (m_fillMode == QLatin1String("stretch")) {
        setMpvPropertyString("keepaspect", QStringLiteral("no"));
        setMpvPropertyDouble("panscan", 0.0);
        setMpvPropertyString("video-unscaled", QStringLiteral("no"));
    } else if (m_fillMode == QLatin1String("original")) {
        setMpvPropertyString("keepaspect", QStringLiteral("yes"));
        setMpvPropertyDouble("panscan", 0.0);
        setMpvPropertyString("video-unscaled", QStringLiteral("yes"));
    } else {
        setMpvPropertyString("keepaspect", QStringLiteral("yes"));
        setMpvPropertyDouble("panscan", 0.0);
        setMpvPropertyString("video-unscaled", QStringLiteral("no"));
    }
}

void MpvVideo::applyQuality()
{
    if (!m_core->mpv)
        return;
    if (m_quality == QLatin1String("fast")) {
        setMpvPropertyString("scale", QStringLiteral("bilinear"));
        setMpvPropertyString("dscale", QStringLiteral("bilinear"));
        setMpvPropertyString("cscale", QStringLiteral("bilinear"));
        setMpvPropertyString("deband", QStringLiteral("no"));
        setMpvPropertyString("dither-depth", QStringLiteral("no"));
        setMpvPropertyString("correct-downscaling", QStringLiteral("no"));
        setMpvPropertyString("linear-downscaling", QStringLiteral("no"));
        setMpvPropertyString("sigmoid-upscaling", QStringLiteral("no"));
        setMpvPropertyString("hdr-compute-peak", QStringLiteral("no"));
        setMpvPropertyString("hdr-peak-percentile", QStringLiteral("0"));
        setMpvPropertyString("hdr-contrast-recovery", QStringLiteral("0"));
    } else if (m_quality == QLatin1String("high")) {
        // Reset from fast before applying high-quality profile.
        setMpvPropertyString("scale", QStringLiteral("spline36"));
        setMpvPropertyString("dscale", QStringLiteral("hermite"));
        setMpvPropertyString("cscale", QStringLiteral("bilinear"));
        setMpvPropertyString("deband", QStringLiteral("no"));
        setMpvPropertyString("dither-depth", QStringLiteral("auto"));
        setMpvPropertyString("correct-downscaling", QStringLiteral("no"));
        setMpvPropertyString("linear-downscaling", QStringLiteral("yes"));
        setMpvPropertyString("sigmoid-upscaling", QStringLiteral("yes"));
        setMpvPropertyString("hdr-compute-peak", QStringLiteral("auto"));
        setMpvPropertyString("hdr-peak-percentile", QStringLiteral("0"));
        setMpvPropertyString("hdr-contrast-recovery", QStringLiteral("0"));
        setMpvPropertyString("profile", QStringLiteral("high-quality"));
    } else {
        // balanced: mpv defaults with correct-downscaling off for lower GPU cost.
        setMpvPropertyString("scale", QStringLiteral("spline36"));
        setMpvPropertyString("dscale", QStringLiteral("hermite"));
        setMpvPropertyString("cscale", QStringLiteral("bilinear"));
        setMpvPropertyString("deband", QStringLiteral("no"));
        setMpvPropertyString("dither-depth", QStringLiteral("auto"));
        setMpvPropertyString("correct-downscaling", QStringLiteral("no"));
        setMpvPropertyString("linear-downscaling", QStringLiteral("yes"));
        setMpvPropertyString("sigmoid-upscaling", QStringLiteral("yes"));
        setMpvPropertyString("hdr-compute-peak", QStringLiteral("auto"));
        setMpvPropertyString("hdr-peak-percentile", QStringLiteral("0"));
        setMpvPropertyString("hdr-contrast-recovery", QStringLiteral("0"));
    }
}

void MpvVideo::applyHwdec()
{
    if (!m_core->mpv)
        return;
    if (m_hwdec.isEmpty() || m_hwdec == QLatin1String("auto")) {
        // Only try VAAPI first when an Intel/AMD render node is present;
        // NVDEC stays last before software because CUDA uses much more VRAM.
        if (!m_vaapiDevice.isEmpty())
            setMpvPropertyString("hwdec", QStringLiteral("vaapi,vaapi-copy,nvdec,nvdec-copy"));
        else
            setMpvPropertyString("hwdec", QStringLiteral("nvdec,nvdec-copy"));
    } else {
        setMpvPropertyString("hwdec", m_hwdec);
    }
}

void MpvVideo::applyNormalize()
{
    if (!m_core->mpv)
        return;
    if (m_normalize) {
        const char *args[] = {
            "af", "add", "@norm:lavfi=[dynaudnorm=f=150:g=15]", nullptr
        };
        runCommandAsync(args);
    } else {
        const char *args[] = {
            "af", "remove", "@norm", nullptr
        };
        runCommandAsync(args);
    }
}

void MpvVideo::applySubtitleAssOverride()
{
    if (!m_core->mpv)
        return;
    // "scale" keeps the file's look, but size and position still answer.
    setMpvPropertyString("sub-ass-override",
                         m_subtitleKeepAss ? QStringLiteral("scale") : QStringLiteral("force"));
}

void MpvVideo::updateBufferedObservation()
{
    if (!m_core->mpv)
        return;
    if (m_positionInterval <= 0 && m_bufferedObserved) {
        mpv_unobserve_property(m_core->mpv, kBufferedObserveId);
        m_bufferedObserved = false;
    } else if (m_positionInterval > 0 && !m_bufferedObserved) {
        mpv_observe_property(m_core->mpv, kBufferedObserveId, "demuxer-cache-time", MPV_FORMAT_DOUBLE);
        m_bufferedObserved = true;
    }
}

void MpvVideo::setMpvPropertyString(const char *name, const QString &value)
{
    if (!m_core->mpv)
        return;
    const QByteArray utf8 = value.toUtf8();
    mpv_set_property_string(m_core->mpv, name, utf8.constData());
}

void MpvVideo::setMpvPropertyDouble(const char *name, double value)
{
    if (!m_core->mpv)
        return;
    mpv_set_property_async(m_core->mpv, 0, name, MPV_FORMAT_DOUBLE, &value);
}

void MpvVideo::setMpvPropertyFlag(const char *name, bool value)
{
    if (!m_core->mpv)
        return;
    int flag = value ? 1 : 0;
    mpv_set_property_async(m_core->mpv, 0, name, MPV_FORMAT_FLAG, &flag);
}

void MpvVideo::setMpvPropertyInt64(const char *name, qint64 value)
{
    if (!m_core->mpv)
        return;
    int64_t v = value;
    mpv_set_property_async(m_core->mpv, 0, name, MPV_FORMAT_INT64, &v);
}

void MpvVideo::runCommandAsync(const char *const *args, quint64 replyId)
{
    if (!m_core->mpv)
        return;
    mpv_command_async(m_core->mpv, replyId, const_cast<const char **>(args));
}

QVariantMap MpvVideo::caps() const
{
    return {
        {QStringLiteral("tracks"), true},
        {QStringLiteral("chapters"), true},
        {QStringLiteral("subtitleStyle"), true},
        {QStringLiteral("externalSubtitles"), true},
        {QStringLiteral("abLoop"), true},
        {QStringLiteral("frameStep"), true},
        {QStringLiteral("picture"), true},
        {QStringLiteral("zoom"), true},
        {QStringLiteral("deinterlace"), true},
        {QStringLiteral("audioDevices"), true},
        {QStringLiteral("audioDelay"), true},
        {QStringLiteral("normalize"), true},
        {QStringLiteral("boost"), true},
        {QStringLiteral("stats"), true},
        {QStringLiteral("hwdec"), true},
        {QStringLiteral("network"), true},
    };
}

// Property setters

void MpvVideo::setSource(const QString &source)
{
    if (m_source == source)
        return;
    m_source = source;
    m_fileLoaded = false;
    m_eofReached = false;
    m_endedEmitted = false;
    m_seeking = false;
    m_hasPendingSeekTarget = false;
    m_pendingSeekTarget = 0.0;
    m_hasDeferredSeek = false;
    m_deferredSeekTarget = 0.0;
    m_deferredSeekKeyframe = false;
    m_keyframeSeekInFlight = false;
    m_hasPendingKeyframeSeek = false;
    m_pendingKeyframeSeekTarget = 0.0;
    m_activeEntryId = 0;
    m_loadCount++;
    setError(QString());

    if (m_source.isEmpty()) {
        m_position = 0.0;
        m_duration = 0.0;
        m_buffered = 0.0;
        m_seekable = false;
        m_title.clear();
        m_audioTracks.clear();
        m_subtitleTracks.clear();
        m_videoTracks.clear();
        m_chapters.clear();
        m_chapter = -1;
        m_metadata.clear();
        emit positionChanged();
        emit durationChanged();
        emit bufferedChanged();
        emit seekableChanged();
        emit titleChanged();
        emit audioTracksChanged();
        emit subtitleTracksChanged();
        emit videoTracksChanged();
        emit chaptersChanged();
        emit chapterChanged();
        emit metadataChanged();
        if (m_core->mpv) {
            const char *args[] = {"stop", nullptr};
            runCommandAsync(args);
        }
        setStatus(QStringLiteral("idle"));
    } else if (!m_failed) {
        setStatus(QStringLiteral("loading"));
        if (m_core->ctx.load(std::memory_order_acquire))
            loadSource();
        else
            m_pendingLoad = true;
    }

    emit sourceChanged();
    updatePlaying();
}

void MpvVideo::loadSource()
{
    if (!m_core->mpv || m_source.isEmpty() || m_failed)
        return;

    const bool network = isNetworkUrl(m_source);
    if (network) {
        setMpvPropertyString("demuxer-max-bytes", QStringLiteral("64MiB"));
        setMpvPropertyString("demuxer-max-back-bytes", QStringLiteral("16MiB"));
        const bool useYtdl = !isDirectMediaUrl(m_source)
            && !QStandardPaths::findExecutable(QStringLiteral("yt-dlp")).isEmpty();
        setMpvPropertyString("ytdl", useYtdl ? QStringLiteral("yes") : QStringLiteral("no"));
    } else {
        setMpvPropertyString("demuxer-max-bytes", QStringLiteral("16MiB"));
        setMpvPropertyString("demuxer-max-back-bytes", QStringLiteral("4MiB"));
        setMpvPropertyString("ytdl", QStringLiteral("no"));
    }

    const QByteArray target = toMpvLocalOrUrl(m_source).toUtf8();
    const double startAt = m_startAt;
    if (m_startAt != 0.0) {
        m_startAt = 0.0;
        emit startAtChanged();
    }

    // Use mpv_command_node_async with per-file options map:
    // ["loadfile", target, "replace", -1, { "start": "<startAt>" }]
    mpv_node args[5];
    args[0].format = MPV_FORMAT_STRING;
    args[0].u.string = const_cast<char *>("loadfile");
    args[1].format = MPV_FORMAT_STRING;
    args[1].u.string = const_cast<char *>(target.constData());
    args[2].format = MPV_FORMAT_STRING;
    args[2].u.string = const_cast<char *>("replace");
    args[3].format = MPV_FORMAT_INT64;
    args[3].u.int64 = -1;

    mpv_node optValues[1];
    char *optKeys[1];
    QByteArray startStr;
    mpv_node_list optList{};
    if (startAt > 0.0) {
        startStr = QByteArray::number(startAt, 'f', 3);
        optKeys[0] = const_cast<char *>("start");
        optValues[0].format = MPV_FORMAT_STRING;
        optValues[0].u.string = const_cast<char *>(startStr.constData());
        optList.num = 1;
        optList.values = optValues;
        optList.keys = optKeys;
    } else {
        optList.num = 0;
        optList.values = nullptr;
        optList.keys = nullptr;
    }
    args[4].format = MPV_FORMAT_NODE_MAP;
    args[4].u.list = &optList;

    mpv_node_list cmdList{};
    cmdList.num = 5;
    cmdList.values = args;
    cmdList.keys = nullptr;

    mpv_node cmd{};
    cmd.format = MPV_FORMAT_NODE_ARRAY;
    cmd.u.list = &cmdList;

    // mpv copies node contents synchronously before returning from async call.
    mpv_command_node_async(m_core->mpv, 0, &cmd);
}

void MpvVideo::setPaused(bool paused)
{
    if (m_paused == paused)
        return;
    m_paused = paused;
    setMpvPropertyFlag("pause", paused);
    emit pausedChanged();
    updatePlaying();
    if (paused)
        emitPosition(true);
}

void MpvVideo::setVolume(double volume)
{
    const double clamped = qBound(0.0, volume, m_volumeMax);
    if (qFuzzyCompare(m_volume, clamped))
        return;
    m_volume = clamped;
    setMpvPropertyDouble("volume", m_volume);
    emit volumeChanged();
}

void MpvVideo::setVolumeMax(double volumeMax)
{
    const double clamped = qBound(100.0, volumeMax, 150.0);
    if (qFuzzyCompare(m_volumeMax, clamped))
        return;
    m_volumeMax = clamped;
    setMpvPropertyDouble("volume-max", m_volumeMax);
    emit volumeMaxChanged();
    if (m_volume > m_volumeMax)
        setVolume(m_volumeMax);
}

void MpvVideo::setMuted(bool muted)
{
    if (m_muted == muted)
        return;
    m_muted = muted;
    setMpvPropertyFlag("mute", muted);
    emit mutedChanged();
}

void MpvVideo::setSpeed(double speed)
{
    const double clamped = qBound(0.1, speed, 16.0);
    if (qFuzzyCompare(m_speed, clamped))
        return;
    m_speed = clamped;
    setMpvPropertyDouble("speed", m_speed);
    emit speedChanged();
}

void MpvVideo::setLoopFile(bool loopFile)
{
    if (m_loopFile == loopFile)
        return;
    m_loopFile = loopFile;
    setMpvPropertyString("loop-file", loopFile ? QStringLiteral("inf") : QStringLiteral("no"));
    emit loopFileChanged();
}

void MpvVideo::setAudioDelay(double delay)
{
    if (qFuzzyCompare(m_audioDelay, delay))
        return;
    m_audioDelay = delay;
    setMpvPropertyDouble("audio-delay", delay);
    emit audioDelayChanged();
}

void MpvVideo::setSubtitleDelay(double delay)
{
    if (qFuzzyCompare(m_subtitleDelay, delay))
        return;
    m_subtitleDelay = delay;
    setMpvPropertyDouble("sub-delay", delay);
    emit subtitleDelayChanged();
}

void MpvVideo::setSubtitleScale(double scale)
{
    if (qFuzzyCompare(m_subtitleScale, scale))
        return;
    m_subtitleScale = scale;
    setMpvPropertyDouble("sub-scale", scale);
    emit subtitleScaleChanged();
}

void MpvVideo::setSubtitlePosition(double position)
{
    const double clamped = qBound(0.0, position, 100.0);
    if (qFuzzyCompare(m_subtitlePosition, clamped))
        return;
    m_subtitlePosition = clamped;
    setMpvPropertyDouble("sub-pos", clamped);
    emit subtitlePositionChanged();
}

void MpvVideo::setSubtitleFont(const QString &font)
{
    if (m_subtitleFont == font)
        return;
    m_subtitleFont = font;
    setMpvPropertyString("sub-font", font);
    emit subtitleFontChanged();
}

void MpvVideo::setSubtitleColor(const QString &color)
{
    if (m_subtitleColor == color)
        return;
    m_subtitleColor = color;
    if (!color.isEmpty())
        setMpvPropertyString("sub-color", toMpvColor(color));
    emit subtitleColorChanged();
}

void MpvVideo::setSubtitleOutline(double outline)
{
    if (qFuzzyCompare(m_subtitleOutline, outline))
        return;
    m_subtitleOutline = outline;
    setMpvPropertyDouble("sub-border-size", outline);
    emit subtitleOutlineChanged();
}

void MpvVideo::setSubtitleBackground(const QString &background)
{
    if (m_subtitleBackground == background)
        return;
    m_subtitleBackground = background;
    const QColor color(background);
    const bool box = color.isValid() && color.alpha() > 0;
    setMpvPropertyString("sub-back-color", box ? toMpvColor(background) : QStringLiteral("#00000000"));
    // In the default style the back colour is only that of the shadow; in the box style the shadow offset pads the box.
    setMpvPropertyString("sub-border-style",
                         box ? QStringLiteral("background-box") : QStringLiteral("outline-and-shadow"));
    setMpvPropertyDouble("sub-shadow-offset", box ? 6.0 : 0.0);
    emit subtitleBackgroundChanged();
}

void MpvVideo::setSubtitleKeepAss(bool keep)
{
    if (m_subtitleKeepAss == keep)
        return;
    m_subtitleKeepAss = keep;
    applySubtitleAssOverride();
    emit subtitleKeepAssChanged();
}

void MpvVideo::setSubtitlesVisible(bool visible)
{
    if (m_subtitlesVisible == visible)
        return;
    m_subtitlesVisible = visible;
    setMpvPropertyFlag("sub-visibility", visible);
    emit subtitlesVisibleChanged();
}

void MpvVideo::setAspect(const QString &aspect)
{
    if (m_aspect == aspect)
        return;
    m_aspect = aspect;
    setMpvPropertyString("video-aspect-override", aspect.isEmpty() ? QStringLiteral("-1") : aspect);
    emit aspectChanged();
}

void MpvVideo::setFillMode(const QString &mode)
{
    if (m_fillMode == mode)
        return;
    m_fillMode = mode;
    applyFillMode();
    emit fillModeChanged();
}

void MpvVideo::setRotation90(int rotation)
{
    const int normalized = ((rotation % 360) + 360) % 360;
    const int snapped = ((normalized + 45) / 90) * 90 % 360;
    if (m_rotation90 == snapped)
        return;
    m_rotation90 = snapped;
    setMpvPropertyInt64("video-rotate", snapped);
    updateVideoDimensions();
    emit rotation90Changed();
}

void MpvVideo::setZoom(double zoom)
{
    if (qFuzzyCompare(m_zoom, zoom))
        return;
    m_zoom = zoom;
    setMpvPropertyDouble("video-zoom", zoom);
    emit zoomChanged();
}

void MpvVideo::setPanX(double panX)
{
    const double clamped = qBound(-1.0, panX, 1.0);
    if (qFuzzyCompare(m_panX, clamped))
        return;
    m_panX = clamped;
    setMpvPropertyDouble("video-pan-x", clamped);
    emit panXChanged();
}

void MpvVideo::setPanY(double panY)
{
    const double clamped = qBound(-1.0, panY, 1.0);
    if (qFuzzyCompare(m_panY, clamped))
        return;
    m_panY = clamped;
    setMpvPropertyDouble("video-pan-y", clamped);
    emit panYChanged();
}

void MpvVideo::setBrightness(double brightness)
{
    const double clamped = qBound(-100.0, brightness, 100.0);
    if (qFuzzyCompare(m_brightness, clamped))
        return;
    m_brightness = clamped;
    setMpvPropertyDouble("brightness", clamped);
    emit brightnessChanged();
}

void MpvVideo::setContrast(double contrast)
{
    const double clamped = qBound(-100.0, contrast, 100.0);
    if (qFuzzyCompare(m_contrast, clamped))
        return;
    m_contrast = clamped;
    setMpvPropertyDouble("contrast", clamped);
    emit contrastChanged();
}

void MpvVideo::setSaturation(double saturation)
{
    const double clamped = qBound(-100.0, saturation, 100.0);
    if (qFuzzyCompare(m_saturation, clamped))
        return;
    m_saturation = clamped;
    setMpvPropertyDouble("saturation", clamped);
    emit saturationChanged();
}

void MpvVideo::setGamma(double gamma)
{
    const double clamped = qBound(-100.0, gamma, 100.0);
    if (qFuzzyCompare(m_gamma, clamped))
        return;
    m_gamma = clamped;
    setMpvPropertyDouble("gamma", clamped);
    emit gammaChanged();
}

void MpvVideo::setDeinterlace(bool deinterlace)
{
    if (m_deinterlace == deinterlace)
        return;
    m_deinterlace = deinterlace;
    setMpvPropertyFlag("deinterlace", deinterlace);
    emit deinterlaceChanged();
}

void MpvVideo::setHwdec(const QString &hwdec)
{
    if (m_hwdec == hwdec)
        return;
    m_hwdec = hwdec;
    applyHwdec();
    emit hwdecChanged();
}

void MpvVideo::setQuality(const QString &quality)
{
    if (m_quality == quality)
        return;
    m_quality = quality;
    applyQuality();
    emit qualityChanged();
}

void MpvVideo::setNormalize(bool normalize)
{
    if (m_normalize == normalize)
        return;
    m_normalize = normalize;
    applyNormalize();
    emit normalizeChanged();
}

void MpvVideo::setAudioDevice(const QString &device)
{
    if (m_audioDevice == device)
        return;
    m_audioDevice = device;
    setMpvPropertyString("audio-device", device.isEmpty() ? QStringLiteral("auto") : device);
    emit audioDeviceChanged();
}

void MpvVideo::setPreferredAudioLanguage(const QString &lang)
{
    if (m_preferredAudioLanguage == lang)
        return;
    m_preferredAudioLanguage = lang;
    setMpvPropertyString("alang", lang);
    emit preferredAudioLanguageChanged();
}

void MpvVideo::setPreferredSubtitleLanguage(const QString &lang)
{
    if (m_preferredSubtitleLanguage == lang)
        return;
    m_preferredSubtitleLanguage = lang;
    setMpvPropertyString("slang", lang);
    emit preferredSubtitleLanguageChanged();
}

void MpvVideo::setAutoLoadSubtitles(bool autoLoad)
{
    if (m_autoLoadSubtitles == autoLoad)
        return;
    m_autoLoadSubtitles = autoLoad;
    setMpvPropertyString("sub-auto", autoLoad ? QStringLiteral("fuzzy") : QStringLiteral("no"));
    emit autoLoadSubtitlesChanged();
}

void MpvVideo::setStartAt(double startAt)
{
    const double val = qMax(0.0, startAt);
    if (qFuzzyCompare(m_startAt, val))
        return;
    m_startAt = val;
    emit startAtChanged();
}

void MpvVideo::setPositionInterval(int interval)
{
    const int val = qMax(0, interval);
    if (m_positionInterval == val)
        return;
    m_positionInterval = val;
    updateBufferedObservation();
    emit positionIntervalChanged();
}

// Methods

void MpvVideo::play()
{
    if (m_eofReached || m_status == QLatin1String("ended")) {
        m_eofReached = false;
        m_endedEmitted = false;
        seek(0.0);
        setStatus(QStringLiteral("ready"));
    }
    setPaused(false);
}

void MpvVideo::pause()
{
    setPaused(true);
}

void MpvVideo::togglePause()
{
    if (m_paused || m_eofReached || m_status == QLatin1String("ended"))
        play();
    else
        pause();
}

void MpvVideo::stop()
{
    setSource(QString());
}

double MpvVideo::clampSeekTarget(double seconds) const
{
    double target = qMax(0.0, seconds);
    if (m_duration > 0.0)
        target = qMin(target, m_duration);
    return target;
}

void MpvVideo::dispatchSeek(double seconds, bool keyframe)
{
    const double target = clampSeekTarget(seconds);
    if (!m_core->mpv || !m_fileLoaded) {
        m_hasDeferredSeek = true;
        m_deferredSeekTarget = target;
        m_deferredSeekKeyframe = keyframe;
        if (keyframe)
            m_keyframeSeekInFlight = false;
        return;
    }
    const QByteArray posStr = QByteArray::number(target, 'f', 4);
    const char *mode = keyframe ? "absolute+keyframes" : "absolute+exact";
    const char *args[] = {"seek", posStr.constData(), mode, nullptr};
    m_seeking = true;
    m_eofReached = false;
    m_endedEmitted = false;
    if (m_status == QLatin1String("ended"))
        setStatus(QStringLiteral("ready"));
    const quint64 replyId = keyframe
        ? kKeyframeSeekReplyId
        : (kExactSeekReplyTag | (++m_seekSeq));
    runCommandAsync(args, replyId);
}

void MpvVideo::seek(double seconds)
{
    m_hasPendingKeyframeSeek = false;
    const double target = clampSeekTarget(seconds);
    m_hasPendingSeekTarget = true;
    m_pendingSeekTarget = target;
    dispatchSeek(target, false);
}

void MpvVideo::seekKeyframe(double seconds)
{
    const double target = clampSeekTarget(seconds);
    if (!m_core->mpv || !m_fileLoaded) {
        m_hasDeferredSeek = true;
        m_deferredSeekTarget = target;
        m_deferredSeekKeyframe = true;
        return;
    }
    if (m_keyframeSeekInFlight) {
        m_hasPendingKeyframeSeek = true;
        m_pendingKeyframeSeekTarget = target;
        return;
    }
    m_keyframeSeekInFlight = true;
    dispatchSeek(target, true);
}

void MpvVideo::seekRelative(double deltaSeconds)
{
    const double base = m_hasPendingSeekTarget ? m_pendingSeekTarget : m_position;
    seek(base + deltaSeconds);
}

void MpvVideo::frameStep()
{
    if (!m_core->mpv)
        return;
    const char *args[] = {"frame-step", nullptr};
    runCommandAsync(args);
}

void MpvVideo::frameBackStep()
{
    if (!m_core->mpv)
        return;
    const char *args[] = {"frame-back-step", nullptr};
    runCommandAsync(args);
}

void MpvVideo::selectAudioTrack(int id)
{
    if (id <= 0)
        setMpvPropertyString("aid", QStringLiteral("no"));
    else
        setMpvPropertyInt64("aid", id);
}

void MpvVideo::selectSubtitleTrack(int id)
{
    if (id <= 0)
        setMpvPropertyString("sid", QStringLiteral("no"));
    else
        setMpvPropertyInt64("sid", id);
}

void MpvVideo::loadSubtitle(const QString &path)
{
    if (!m_core->mpv || path.isEmpty())
        return;
    const QByteArray local = toMpvLocalOrUrl(path).toUtf8();
    const char *args[] = {"sub-add", local.constData(), "select", nullptr};
    runCommandAsync(args);
}

void MpvVideo::loadAudio(const QString &path)
{
    if (!m_core->mpv || path.isEmpty())
        return;
    const QByteArray local = toMpvLocalOrUrl(path).toUtf8();
    const char *args[] = {"audio-add", local.constData(), "select", nullptr};
    runCommandAsync(args);
}

void MpvVideo::selectChapter(int index)
{
    if (!m_core->mpv || index < 0)
        return;
    setMpvPropertyInt64("chapter", index);
}

void MpvVideo::setABLoop(double a, double b)
{
    if (!m_core->mpv)
        return;
    if (a < 0.0)
        setMpvPropertyString("ab-loop-a", QStringLiteral("no"));
    else
        setMpvPropertyString("ab-loop-a", QString::number(a, 'f', 6));

    if (b < 0.0)
        setMpvPropertyString("ab-loop-b", QStringLiteral("no"));
    else
        setMpvPropertyString("ab-loop-b", QString::number(b, 'f', 6));
}

void MpvVideo::clearABLoop()
{
    setABLoop(-1.0, -1.0);
}

void MpvVideo::resetPicture()
{
    setBrightness(0.0);
    setContrast(0.0);
    setSaturation(0.0);
    setGamma(0.0);
    setZoom(0.0);
    setPanX(0.0);
    setPanY(0.0);
    setRotation90(0);
    setAspect(QString());
}

void MpvVideo::refreshAudioDevices()
{
    if (!m_core->mpv)
        return;
    mpv_node node{};
    if (mpv_get_property(m_core->mpv, "audio-device-list", MPV_FORMAT_NODE, &node) < 0)
        return;
    const QVariantList raw = mpvNodeToVariant(&node).toList();
    mpv_free_node_contents(&node);
    QVariantList result;
    result.reserve(raw.size());
    for (const QVariant &item : raw) {
        const QVariantMap map = item.toMap();
        result.append(QVariantMap{
            {QStringLiteral("name"), map.value(QStringLiteral("name")).toString()},
            {QStringLiteral("description"), map.value(QStringLiteral("description")).toString()},
        });
    }
    m_audioDevices = result;
    emit audioDevicesChanged();
}

QVariantMap MpvVideo::mediaInfo() const
{
    QVariantMap info;
    if (!m_core->mpv || m_source.isEmpty())
        return info;

    mpv_handle *mpv = m_core->mpv;
    const QString localPath = toMpvLocalOrUrl(m_source);
    info.insert(QStringLiteral("path"), localPath);
    if (!isNetworkUrl(m_source)) {
        const QFileInfo fi(localPath);
        if (fi.exists()) {
            info.insert(QStringLiteral("fileName"), fi.fileName());
            info.insert(QStringLiteral("fileSize"), fi.size());
        }
    } else {
        const QString fn = QUrl(m_source).fileName();
        if (!fn.isEmpty())
            info.insert(QStringLiteral("fileName"), fn);
    }

    const QString container = readMpvString(mpv, "file-format");
    if (!container.isEmpty())
        info.insert(QStringLiteral("container"), container);

    double d = 0.0;
    if (readMpvDouble(mpv, "duration", &d))
        info.insert(QStringLiteral("duration"), d);

    // Video info
    QVariantMap video;
    const QString vCodec = readMpvString(mpv, "video-codec");
    if (!vCodec.isEmpty())
        video.insert(QStringLiteral("codec"), vCodec);
    const QString vDecoder = readMpvString(mpv, "current-tracks/video/decoder-desc");
    if (!vDecoder.isEmpty())
        video.insert(QStringLiteral("decoder"), vDecoder);
    qint64 i64 = 0;
    if (readMpvInt64(mpv, "video-params/w", &i64))
        video.insert(QStringLiteral("width"), i64);
    if (readMpvInt64(mpv, "video-params/h", &i64))
        video.insert(QStringLiteral("height"), i64);
    if (readMpvDouble(mpv, "video-params/aspect", &d))
        video.insert(QStringLiteral("aspect"), d);
    if (readMpvDouble(mpv, "container-fps", &d))
        video.insert(QStringLiteral("fps"), d);
    if (readMpvDouble(mpv, "estimated-vf-fps", &d))
        video.insert(QStringLiteral("estimatedFps"), d);
    if (readMpvDouble(mpv, "video-bitrate", &d) && d > 0.0)
        video.insert(QStringLiteral("bitrate"), d);
    const QString pixFmt = readMpvString(mpv, "video-params/pixelformat");
    if (!pixFmt.isEmpty())
        video.insert(QStringLiteral("pixelFormat"), pixFmt);
    const QString colorMatrix = readMpvString(mpv, "video-params/colormatrix");
    if (!colorMatrix.isEmpty())
        video.insert(QStringLiteral("colorMatrix"), colorMatrix);
    const QString primaries = readMpvString(mpv, "video-params/primaries");
    if (!primaries.isEmpty())
        video.insert(QStringLiteral("primaries"), primaries);
    const QString gamma = readMpvString(mpv, "video-params/gamma");
    if (!gamma.isEmpty())
        video.insert(QStringLiteral("gamma"), gamma);
    if (readMpvDouble(mpv, "video-params/sig-peak", &d) && d > 0.0) {
        video.insert(QStringLiteral("maxLuma"), d * 203.0);
        video.insert(QStringLiteral("hdr"), d > 1.01);
    } else if (gamma == QLatin1String("pq") || gamma == QLatin1String("hlg")) {
        video.insert(QStringLiteral("hdr"), true);
    }
    if (!video.isEmpty())
        info.insert(QStringLiteral("video"), video);

    // Audio info
    QVariantMap audio;
    const QString aCodec = readMpvString(mpv, "audio-codec-name");
    if (!aCodec.isEmpty())
        audio.insert(QStringLiteral("codec"), aCodec);
    if (readMpvInt64(mpv, "audio-params/channel-count", &i64))
        audio.insert(QStringLiteral("channels"), i64);
    if (readMpvInt64(mpv, "audio-params/samplerate", &i64))
        audio.insert(QStringLiteral("sampleRate"), i64);
    if (readMpvDouble(mpv, "audio-bitrate", &d) && d > 0.0)
        audio.insert(QStringLiteral("bitrate"), d);
    const QString aFmt = readMpvString(mpv, "audio-params/format");
    if (!aFmt.isEmpty())
        audio.insert(QStringLiteral("format"), aFmt);
    if (!audio.isEmpty())
        info.insert(QStringLiteral("audio"), audio);

    if (!m_hwdecCurrent.isEmpty())
        info.insert(QStringLiteral("hwdec"), m_hwdecCurrent);

    qint64 dropDec = 0, dropOut = 0;
    const bool hasDropDec = readMpvInt64(mpv, "decoder-frame-drop-count", &dropDec);
    const bool hasDropOut = readMpvInt64(mpv, "frame-drop-count", &dropOut);
    if (hasDropDec || hasDropOut)
        info.insert(QStringLiteral("droppedFrames"), dropDec + dropOut);

    if (readMpvDouble(mpv, "demuxer-cache-duration", &d))
        info.insert(QStringLiteral("cacheSeconds"), d);
    if (readMpvInt64(mpv, "demuxer-cache-state/fw-bytes", &i64))
        info.insert(QStringLiteral("cacheBytes"), i64);

    return info;
}

void MpvVideo::emitPosition(bool force)
{
    if (force) {
        m_positionTimer.restart();
        emit positionChanged();
        return;
    }
    if (m_positionInterval <= 0)
        return;
    if (m_positionTimer.elapsed() >= m_positionInterval) {
        m_positionTimer.restart();
        emit positionChanged();
    }
}

void MpvVideo::handleTrackList(const QVariant &value)
{
    const QVariantList raw = value.toList();
    QVariantList audio, subs, video;
    for (const QVariant &entry : raw) {
        const QVariantMap t = entry.toMap();
        const QString type = t.value(QStringLiteral("type")).toString();
        QVariantMap out{
            {QStringLiteral("id"), t.value(QStringLiteral("id")).toInt()},
            {QStringLiteral("title"), t.value(QStringLiteral("title")).toString()},
            {QStringLiteral("lang"), t.value(QStringLiteral("lang")).toString()},
            {QStringLiteral("codec"), t.value(QStringLiteral("codec")).toString()},
            {QStringLiteral("channels"), t.value(QStringLiteral("demux-channel-count")).toInt()},
            {QStringLiteral("external"), t.value(QStringLiteral("external")).toBool()},
            {QStringLiteral("isDefault"), t.value(QStringLiteral("default")).toBool()},
            {QStringLiteral("forced"), t.value(QStringLiteral("forced")).toBool()},
            {QStringLiteral("selected"), t.value(QStringLiteral("selected")).toBool()},
        };
        if (type == QLatin1String("audio"))
            audio.append(out);
        else if (type == QLatin1String("sub"))
            subs.append(out);
        else if (type == QLatin1String("video"))
            video.append(out);
    }
    m_audioTracks = audio;
    m_subtitleTracks = subs;
    m_videoTracks = video;
    emit audioTracksChanged();
    emit subtitleTracksChanged();
    emit videoTracksChanged();
}

void MpvVideo::handleChapterList(const QVariant &value)
{
    const QVariantList raw = value.toList();
    QVariantList out;
    out.reserve(raw.size());
    for (const QVariant &entry : raw) {
        const QVariantMap c = entry.toMap();
        out.append(QVariantMap{
            {QStringLiteral("title"), c.value(QStringLiteral("title")).toString()},
            {QStringLiteral("time"), c.value(QStringLiteral("time")).toDouble()},
        });
    }
    m_chapters = out;
    emit chaptersChanged();
}

void MpvVideo::drainEvents()
{
    if (!m_core->mpv)
        return;
    mpv_handle *mpv = m_core->mpv;

    while (true) {
        mpv_event *event = mpv_wait_event(mpv, 0);
        if (!event || event->event_id == MPV_EVENT_NONE)
            break;

        switch (event->event_id) {
        case MPV_EVENT_START_FILE: {
            auto *start = static_cast<mpv_event_start_file *>(event->data);
            m_activeEntryId = start->playlist_entry_id;
            m_fileLoaded = false;
            m_eofReached = false;
            m_endedEmitted = false;
            setError(QString());
            if (!m_source.isEmpty())
                setStatus(QStringLiteral("loading"));
            break;
        }
        case MPV_EVENT_FILE_LOADED: {
            m_fileLoaded = true;
            m_eofReached = false;
            m_endedEmitted = false;
            setStatus(QStringLiteral("ready"));
            emit loaded();
            if (m_hasDeferredSeek) {
                const double target = m_deferredSeekTarget;
                const bool kf = m_deferredSeekKeyframe;
                m_hasDeferredSeek = false;
                m_deferredSeekTarget = 0.0;
                m_deferredSeekKeyframe = false;
                if (kf)
                    seekKeyframe(target);
                else
                    seek(target);
            }
            emitPosition(true);
            break;
        }
        case MPV_EVENT_SEEK: {
            m_seeking = true;
            break;
        }
        case MPV_EVENT_PLAYBACK_RESTART: {
            if (m_seeking) {
                m_seeking = false;
                if (m_lastSeekReplySeq == m_seekSeq)
                    m_hasPendingSeekTarget = false;
                double pos = 0.0;
                if (readMpvDouble(mpv, "time-pos", &pos))
                    m_position = pos;
                emitPosition(true);
                emit seeked();
            }
            updatePlaying();
            break;
        }
        case MPV_EVENT_COMMAND_REPLY: {
            if (event->reply_userdata == kKeyframeSeekReplyId) {
                m_keyframeSeekInFlight = false;
                if (m_hasPendingKeyframeSeek) {
                    m_hasPendingKeyframeSeek = false;
                    const double next = m_pendingKeyframeSeekTarget;
                    m_keyframeSeekInFlight = true;
                    dispatchSeek(next, true);
                }
            } else if ((event->reply_userdata & ~0xFFFFFFFFULL) == kExactSeekReplyTag) {
                m_lastSeekReplySeq = static_cast<quint32>(event->reply_userdata & 0xFFFFFFFFULL);
            }
            break;
        }
        case MPV_EVENT_END_FILE: {
            auto *end = static_cast<mpv_event_end_file *>(event->data);
            // Ignore end events from superseded files during rapid source switches.
            if (m_activeEntryId != 0 && end->playlist_entry_id != m_activeEntryId)
                break;
            if (end->reason == MPV_END_FILE_REASON_ERROR) {
                m_fileLoaded = false;
                setError(QString::fromUtf8(mpv_error_string(end->error)));
                setStatus(QStringLiteral("error"));
                emit errorOccurred(m_errorString);
            } else if (end->reason == MPV_END_FILE_REASON_EOF) {
                m_eofReached = true;
                setStatus(QStringLiteral("ended"));
                emitPosition(true);
                if (!m_endedEmitted) {
                    m_endedEmitted = true;
                    emit ended();
                }
            }
            break;
        }
        case MPV_EVENT_PROPERTY_CHANGE: {
            auto *prop = static_cast<mpv_event_property *>(event->data);
            if (!prop || !prop->name)
                break;
            const char *name = prop->name;

            if (qstrcmp(name, "time-pos") == 0) {
                if (prop->format == MPV_FORMAT_DOUBLE) {
                    m_position = *static_cast<double *>(prop->data);
                    emitPosition(false);
                }
            } else if (qstrcmp(name, "demuxer-cache-time") == 0) {
                if (prop->format == MPV_FORMAT_DOUBLE && m_positionInterval > 0) {
                    const double val = *static_cast<double *>(prop->data);
                    if (m_bufferedTimer.elapsed() >= 1000) {
                        m_bufferedTimer.restart();
                        m_buffered = val;
                        emit bufferedChanged();
                    }
                }
            } else if (qstrcmp(name, "duration") == 0) {
                const double val = (prop->format == MPV_FORMAT_DOUBLE)
                    ? *static_cast<double *>(prop->data) : 0.0;
                if (!qFuzzyCompare(m_duration, val)) {
                    m_duration = val;
                    emit durationChanged();
                }
            } else if (qstrcmp(name, "pause") == 0) {
                if (prop->format == MPV_FORMAT_FLAG) {
                    const bool val = (*static_cast<int *>(prop->data)) != 0;
                    if (m_paused != val) {
                        m_paused = val;
                        emit pausedChanged();
                        updatePlaying();
                        if (val)
                            emitPosition(true);
                    }
                }
            } else if (qstrcmp(name, "eof-reached") == 0) {
                if (prop->format == MPV_FORMAT_FLAG) {
                    const bool val = (*static_cast<int *>(prop->data)) != 0;
                    if (val != m_eofReached) {
                        m_eofReached = val;
                        if (val && m_fileLoaded) {
                            setStatus(QStringLiteral("ended"));
                            emitPosition(true);
                            if (!m_endedEmitted) {
                                m_endedEmitted = true;
                                emit ended();
                            }
                        } else if (!val && m_status == QLatin1String("ended")) {
                            setStatus(QStringLiteral("ready"));
                        }
                        updatePlaying();
                    }
                }
            } else if (qstrcmp(name, "paused-for-cache") == 0) {
                if (prop->format == MPV_FORMAT_FLAG && m_fileLoaded) {
                    const bool buffering = (*static_cast<int *>(prop->data)) != 0;
                    if (buffering && m_status != QLatin1String("buffering"))
                        setStatus(QStringLiteral("buffering"));
                    else if (!buffering && m_status == QLatin1String("buffering"))
                        setStatus(m_eofReached ? QStringLiteral("ended") : QStringLiteral("ready"));
                }
            } else if (qstrcmp(name, "seekable") == 0) {
                if (prop->format == MPV_FORMAT_FLAG) {
                    const bool val = (*static_cast<int *>(prop->data)) != 0;
                    if (m_seekable != val) {
                        m_seekable = val;
                        emit seekableChanged();
                    }
                }
            } else if (qstrcmp(name, "media-title") == 0) {
                const QString val = (prop->format == MPV_FORMAT_STRING)
                    ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QString();
                if (m_title != val) {
                    m_title = val;
                    emit titleChanged();
                }
            } else if (qstrcmp(name, "hwdec-current") == 0) {
                const QString val = (prop->format == MPV_FORMAT_STRING)
                    ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QString();
                if (m_hwdecCurrent != val) {
                    m_hwdecCurrent = val;
                    emit hwdecCurrentChanged();
                }
            } else if (qstrcmp(name, "chapter") == 0) {
                const int val = (prop->format == MPV_FORMAT_INT64)
                    ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : -1;
                if (m_chapter != val) {
                    m_chapter = val;
                    emit chapterChanged();
                }
            } else if (qstrcmp(name, "width") == 0) {
                const int val = (prop->format == MPV_FORMAT_INT64)
                    ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
                if (m_rawVideoWidth != val) {
                    m_rawVideoWidth = val;
                    updateVideoDimensions();
                }
            } else if (qstrcmp(name, "height") == 0) {
                const int val = (prop->format == MPV_FORMAT_INT64)
                    ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
                if (m_rawVideoHeight != val) {
                    m_rawVideoHeight = val;
                    updateVideoDimensions();
                }
            } else if (qstrcmp(name, "video-params/aspect") == 0) {
                const double val = (prop->format == MPV_FORMAT_DOUBLE)
                    ? *static_cast<double *>(prop->data) : 0.0;
                if (!qFuzzyCompare(m_videoAspect, val)) {
                    m_videoAspect = val;
                    updateVideoDimensions();
                }
            } else if (qstrcmp(name, "track-list") == 0) {
                if (prop->format == MPV_FORMAT_NODE)
                    handleTrackList(mpvNodeToVariant(static_cast<mpv_node *>(prop->data)));
            } else if (qstrcmp(name, "chapter-list") == 0) {
                if (prop->format == MPV_FORMAT_NODE)
                    handleChapterList(mpvNodeToVariant(static_cast<mpv_node *>(prop->data)));
            } else if (qstrcmp(name, "metadata") == 0) {
                const QVariantMap val = (prop->format == MPV_FORMAT_NODE)
                    ? mpvNodeToVariant(static_cast<mpv_node *>(prop->data)).toMap()
                    : QVariantMap();
                if (m_metadata != val) {
                    m_metadata = val;
                    emit metadataChanged();
                }
            } else if (qstrcmp(name, "aid") == 0) {
                const int val = (prop->format == MPV_FORMAT_INT64)
                    ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
                if (m_audioTrack != val) {
                    m_audioTrack = val;
                    emit audioTrackChanged();
                }
            } else if (qstrcmp(name, "sid") == 0) {
                const int val = (prop->format == MPV_FORMAT_INT64)
                    ? static_cast<int>(*static_cast<int64_t *>(prop->data)) : 0;
                if (m_subtitleTrack != val) {
                    m_subtitleTrack = val;
                    emit subtitleTrackChanged();
                }
            } else if (qstrcmp(name, "volume") == 0) {
                if (prop->format == MPV_FORMAT_DOUBLE) {
                    const double val = *static_cast<double *>(prop->data);
                    if (!qFuzzyCompare(m_volume, val)) {
                        m_volume = val;
                        emit volumeChanged();
                    }
                }
            } else if (qstrcmp(name, "mute") == 0) {
                if (prop->format == MPV_FORMAT_FLAG) {
                    const bool val = (*static_cast<int *>(prop->data)) != 0;
                    if (m_muted != val) {
                        m_muted = val;
                        emit mutedChanged();
                    }
                }
            } else if (qstrcmp(name, "speed") == 0) {
                if (prop->format == MPV_FORMAT_DOUBLE) {
                    const double val = *static_cast<double *>(prop->data);
                    if (!qFuzzyCompare(m_speed, val)) {
                        m_speed = val;
                        emit speedChanged();
                    }
                }
            } else if (qstrcmp(name, "ab-loop-a") == 0) {
                const double val = (prop->format == MPV_FORMAT_DOUBLE)
                    ? *static_cast<double *>(prop->data) : -1.0;
                if (!qFuzzyCompare(m_loopA, val)) {
                    m_loopA = val;
                    emit loopAChanged();
                }
            } else if (qstrcmp(name, "ab-loop-b") == 0) {
                const double val = (prop->format == MPV_FORMAT_DOUBLE)
                    ? *static_cast<double *>(prop->data) : -1.0;
                if (!qFuzzyCompare(m_loopB, val)) {
                    m_loopB = val;
                    emit loopBChanged();
                }
            }
            break;
        }
        case MPV_EVENT_LOG_MESSAGE: {
            auto *msg = static_cast<mpv_event_log_message *>(event->data);
            if (msg && msg->text) {
                qWarning("MpvPlayer: [%s] %s",
                         msg->prefix ? msg->prefix : "mpv",
                         qUtf8Printable(sanitizeForLog(QString::fromUtf8(msg->text).trimmed())));
            }
            break;
        }
        default:
            break;
        }
    }
}
