#include "sharedvideo.h"

#include <QDir>
#include <QFile>
#include <QHash>
#include <QStringList>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/display.h>
#include <libavutil/hwcontext.h>
#include <libavutil/imgutils.h>
#include <libavutil/opt.h>
#include <libswscale/swscale.h>
#ifdef HAVE_LIBVA
#include <libavutil/hwcontext_vaapi.h>
#include <va/va.h>
#endif
}

#include <pthread.h>
#include <sys/mman.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdlib>
#include <vector>

using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;

namespace {

// Nobody playing for this long closes the decoder. Long enough that hopping
// between workspaces does not reopen it, short enough to matter.
constexpr auto kSuspendDelay = 4s;

QString avError(int code)
{
    char text[AV_ERROR_MAX_STRING_SIZE] = {};
    av_strerror(code, text, sizeof(text));
    return QString::fromUtf8(text);
}

struct HwChoice {
    AVHWDeviceType type;
    QByteArray device; // empty = the library's default
    const char *name;
    QByteArray driver; // VA-API driver to force, or empty
};

QByteArray readLine(const QString &path)
{
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll().trimmed() : QByteArray();
}

// Hardware decoders, cheapest first:
//  - VA-API on an AMD/Intel GPU. No NVIDIA memory at all, even when the NVIDIA
//    card draws the desktop.
//  - Vulkan Video, for NVIDIA alone: about half the VRAM of NVDEC, whose CUDA
//    context costs ~200 MiB before the first frame.
//  - NVDEC, for drivers without Vulkan Video.
// Software decoding is what remains when all of them refuse the file.
QList<HwChoice> hwChoices()
{
    QList<HwChoice> choices;
    // Tests and bug reports: vaapi, vulkan, cuda or none.
    const QByteArray only = qgetenv("II_VIDEO_DECODER");
    if (only == "none")
        return choices;

    const QByteArray vaDriver = qgetenv("LIBVA_DRIVER_NAME");
    const auto nodes = QDir(QStringLiteral("/dev/dri")).entryList({QStringLiteral("renderD*")}, QDir::System, QDir::Name);
    for (const QString &node : nodes) {
        const QByteArray vendor = readLine(QStringLiteral("/sys/class/drm/%1/device/vendor").arg(node));
        if (vendor == "0x10de")
            continue; // nvidia-vaapi-driver is NVDEC with extra steps
        // A session that points VA-API at the NVIDIA card would break this node.
        QByteArray driver;
        if (vaDriver.startsWith("nvidia"))
            driver = vendor == "0x8086" ? "iHD" : "radeonsi";
        choices.append({AV_HWDEVICE_TYPE_VAAPI, "/dev/dri/" + node.toUtf8(), "vaapi", driver});
    }
    if (QFile::exists(QStringLiteral("/dev/nvidiactl"))) {
        choices.append({AV_HWDEVICE_TYPE_VULKAN, {}, "vulkan", {}});
        choices.append({AV_HWDEVICE_TYPE_CUDA, {}, "nvdec", {}});
    }
    if (!only.isEmpty())
        choices.removeIf([&](const HwChoice &c) { return only != av_hwdevice_get_type_name(c.type); });
    return choices;
}

AVPixelFormat hwPixelFormat(const AVCodec *codec, AVHWDeviceType type)
{
    for (int i = 0;; ++i) {
        const AVCodecHWConfig *config = avcodec_get_hw_config(codec, i);
        if (!config)
            return AV_PIX_FMT_NONE;
        if (config->device_type == type && (config->methods & AV_CODEC_HW_CONFIG_METHOD_HW_DEVICE_CTX))
            return config->pix_fmt;
    }
}

// `opaque` holds the only pixel format we accept. Falling back to software here
// would silently decode on the CPU with one thread: refuse, and let the caller
// try the next decoder.
AVPixelFormat pickHwFormat(AVCodecContext *context, const AVPixelFormat *formats)
{
    const auto wanted = static_cast<AVPixelFormat>(reinterpret_cast<intptr_t>(context->opaque));
    for (const AVPixelFormat *f = formats; *f != AV_PIX_FMT_NONE; ++f) {
        if (*f == wanted)
            return *f;
    }
    return AV_PIX_FMT_NONE;
}

#ifdef HAVE_LIBVA
// Pictures the GPU writes straight into this process's memory.
//
// Reading a decoded surface back the usual way (av_hwframe_transfer_data) costs
// ~3 ms of CPU per 1080p picture on Intel: the driver untiles it on the CPU, then
// FFmpeg copies it. Wrapping our own pages in a VA surface and letting the GPU
// copy into them costs 0.07 ms. Drivers that cannot (Mesa) return nothing here
// and take the usual way.
class VaapiPool : public std::enable_shared_from_this<VaapiPool> {
public:
    explicit VaapiPool(AVBufferRef *device)
        : m_device(av_buffer_ref(device))
        , m_display(static_cast<AVVAAPIDeviceContext *>(reinterpret_cast<AVHWDeviceContext *>(device->data)->hwctx)->display)
    {
    }

    ~VaapiPool()
    {
        for (Slot &slot : m_slots) {
            vaDestroySurfaces(m_display, &slot.surface, 1);
            munmap(slot.memory, size());
        }
        av_buffer_unref(&m_device);
    }

    AVFrame *copy(const AVFrame *source)
    {
        const auto *frames = reinterpret_cast<const AVHWFramesContext *>(source->hw_frames_ctx->data);
        const bool deep = frames->sw_format == AV_PIX_FMT_P010;
        if (!deep && frames->sw_format != AV_PIX_FMT_NV12)
            return nullptr;
        if (m_slots.empty()) {
            m_width = source->width;
            m_height = source->height;
            m_deep = deep;
        } else if (source->width != m_width || source->height != m_height || deep != m_deep) {
            return nullptr;
        }
        const int index = freeSlot();
        if (index < 0)
            return nullptr;
        Slot &slot = m_slots[index];

        VACopyObject from{}, to{};
        from.obj_type = to.obj_type = VACopyObjectSurface;
        from.object.surface_id = VASurfaceID(reinterpret_cast<uintptr_t>(source->data[3]));
        to.object.surface_id = slot.surface;
        VACopyOption option{};
        option.bits.va_copy_sync = VA_EXEC_SYNC;
        if (vaCopy(m_display, &to, &from, option) != VA_STATUS_SUCCESS || vaSyncSurface(m_display, slot.surface) != VA_STATUS_SUCCESS)
            return nullptr;

        AVFrame *frame = av_frame_alloc();
        frame->format = frames->sw_format;
        frame->width = m_width;
        frame->height = m_height;
        frame->data[0] = slot.memory;
        frame->data[1] = slot.memory + stride() * alignedHeight();
        frame->linesize[0] = frame->linesize[1] = stride();
        slot.busy = true;
        // The buffer keeps the pool, and gives its slot back when the last window
        // is done with the picture.
        frame->buf[0] = av_buffer_create(slot.memory, size(), [](void *opaque, uint8_t *memory) {
            const std::unique_ptr<std::shared_ptr<VaapiPool>> pool(static_cast<std::shared_ptr<VaapiPool> *>(opaque));
            (*pool)->giveBack(memory);
        }, new std::shared_ptr<VaapiPool>(shared_from_this()), AV_BUFFER_FLAG_READONLY);
        return frame;
    }

private:
    struct Slot {
        uint8_t *memory;
        VASurfaceID surface;
        bool busy;
    };

    int stride() const { return (m_width * (m_deep ? 2 : 1) + 127) & ~127; }
    int alignedHeight() const { return (m_height + 15) & ~15; }
    size_t size() const { return (size_t(stride()) * alignedHeight() * 3 / 2 + 4095) & ~size_t(4095); }

    int freeSlot()
    {
        const std::lock_guard lock(m_mutex);
        for (size_t i = 0; i < m_slots.size(); ++i) {
            if (!m_slots[i].busy)
                return int(i);
        }
        // On screen, waiting for its time, and one per window still uploading.
        if (m_slots.size() >= 6)
            return -1;
        // Not the allocator's: it would hold on to the pages after the decoder closes.
        void *mapping = mmap(nullptr, size(), PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (mapping == MAP_FAILED)
            return -1;
        auto *memory = static_cast<uint8_t *>(mapping);

        uintptr_t address = reinterpret_cast<uintptr_t>(memory);
        VASurfaceAttribExternalBuffers buffer{};
        buffer.pixel_format = m_deep ? VA_FOURCC_P010 : VA_FOURCC_NV12;
        buffer.width = m_width;
        buffer.height = m_height;
        buffer.data_size = size();
        buffer.num_planes = 2;
        buffer.pitches[0] = buffer.pitches[1] = stride();
        buffer.offsets[1] = stride() * alignedHeight();
        buffer.buffers = &address;
        buffer.num_buffers = 1;
        VASurfaceAttrib attributes[3]{};
        for (VASurfaceAttrib &attribute : attributes)
            attribute.flags = VA_SURFACE_ATTRIB_SETTABLE;
        attributes[0].type = VASurfaceAttribPixelFormat;
        attributes[0].value.type = VAGenericValueTypeInteger;
        attributes[0].value.value.i = buffer.pixel_format;
        attributes[1].type = VASurfaceAttribMemoryType;
        attributes[1].value.type = VAGenericValueTypeInteger;
        attributes[1].value.value.i = VA_SURFACE_ATTRIB_MEM_TYPE_USER_PTR;
        attributes[2].type = VASurfaceAttribExternalBufferDescriptor;
        attributes[2].value.type = VAGenericValueTypePointer;
        attributes[2].value.value.p = &buffer;
        VASurfaceID surface = VA_INVALID_ID;
        if (vaCreateSurfaces(m_display, m_deep ? VA_RT_FORMAT_YUV420_10 : VA_RT_FORMAT_YUV420, m_width, m_height,
                &surface, 1, attributes, 3) != VA_STATUS_SUCCESS) {
            munmap(memory, size());
            return -1;
        }
        m_slots.push_back({memory, surface, false});
        return int(m_slots.size()) - 1;
    }

    void giveBack(const uint8_t *memory)
    {
        const std::lock_guard lock(m_mutex);
        for (Slot &slot : m_slots) {
            if (slot.memory == memory)
                slot.busy = false;
        }
    }

    AVBufferRef *m_device;
    VADisplay m_display;
    std::mutex m_mutex;
    std::vector<Slot> m_slots;
    int m_width = 0;
    int m_height = 0;
    bool m_deep = false;
};
#endif

// The same picture in memory that belongs to nobody else.
AVFrame *detachedCopy(const AVFrame *source)
{
    AVFrame *copy = av_frame_alloc();
    copy->format = source->format;
    copy->width = source->width;
    copy->height = source->height;
    if (av_frame_get_buffer(copy, 0) < 0 || av_frame_copy(copy, source) < 0 || av_frame_copy_props(copy, source) < 0)
        av_frame_free(&copy);
    return copy;
}

} // namespace

VideoFrame::~VideoFrame()
{
    av_frame_free(&frame);
}

// Everything that is thrown away when playback is suspended. Worker thread only.
struct SharedVideo::Session {
    AVFormatContext *format = nullptr;
    AVCodecContext *codec = nullptr;
    AVPacket *packet = av_packet_alloc();
    AVFrame *decoded = av_frame_alloc();
    SwsContext *scaler = nullptr;
    AVPixelFormat hwFormat = AV_PIX_FMT_NONE;
    int stream = -1;
    double timeBase = 0;
    int64_t startPts = 0; // media time 0
    double frameDuration = 1.0 / 30;
    int rotation = 0;
    bool draining = false;
    int hwIndex = 0; // next entry of hwChoices() to try
    QString decoderName;
#ifdef HAVE_LIBVA
    std::shared_ptr<VaapiPool> vaapiPool;
#endif

    ~Session()
    {
        sws_freeContext(scaler);
        av_frame_free(&decoded);
        av_packet_free(&packet);
        avcodec_free_context(&codec);
        avformat_close_input(&format);
    }

    int openFile(const char *path)
    {
        if (int r = avformat_open_input(&format, path, nullptr, nullptr); r < 0)
            return r;
        if (int r = avformat_find_stream_info(format, nullptr); r < 0)
            return r;
        stream = av_find_best_stream(format, AVMEDIA_TYPE_VIDEO, -1, -1, nullptr, 0);
        if (stream < 0)
            return stream;
        for (unsigned i = 0; i < format->nb_streams; ++i)
            format->streams[i]->discard = int(i) == stream ? AVDISCARD_DEFAULT : AVDISCARD_ALL;

        AVStream *s = format->streams[stream];
        timeBase = av_q2d(s->time_base);
        startPts = s->start_time == AV_NOPTS_VALUE ? 0 : s->start_time;
        const AVRational rate = av_guess_frame_rate(format, s, nullptr);
        if (rate.num > 0 && rate.den > 0)
            frameDuration = av_q2d(av_inv_q(rate));
        const AVPacketSideData *matrix = av_packet_side_data_get(s->codecpar->coded_side_data,
            s->codecpar->nb_coded_side_data, AV_PKT_DATA_DISPLAYMATRIX);
        if (matrix) {
            const double angle = av_display_rotation_get(reinterpret_cast<const int32_t *>(matrix->data));
            if (!std::isnan(angle))
                rotation = ((int(std::lround(-angle / 90)) * 90) % 360 + 360) % 360;
        }
        return openDecoder();
    }

    // Opens the next decoder that takes the stream, starting at hwIndex.
    int openDecoder()
    {
        const AVCodecParameters *parameters = format->streams[stream]->codecpar;
        const QList<HwChoice> choices = hwChoices();
        while (hwIndex < choices.size()) {
            const HwChoice &choice = choices.at(hwIndex++);
            // libdav1d and friends have no hwaccel; the native decoders do.
            const AVCodec *decoder = nullptr;
            void *it = nullptr;
            AVPixelFormat pixelFormat = AV_PIX_FMT_NONE;
            while (const AVCodec *c = av_codec_iterate(&it)) {
                if (av_codec_is_decoder(c) && c->id == parameters->codec_id
                    && (pixelFormat = hwPixelFormat(c, choice.type)) != AV_PIX_FMT_NONE) {
                    decoder = c;
                    break;
                }
            }
            if (!decoder)
                continue;
            AVDictionary *options = nullptr;
            if (!choice.driver.isEmpty())
                av_dict_set(&options, "driver", choice.driver.constData(), 0);
            AVBufferRef *device = nullptr;
            const int r = av_hwdevice_ctx_create(&device, choice.type,
                choice.device.isEmpty() ? nullptr : choice.device.constData(), options, 0);
            av_dict_free(&options);
            if (r < 0)
                continue;
            const int opened = openCodec(decoder, parameters, device, pixelFormat);
            av_buffer_unref(&device);
            if (opened >= 0) {
                decoderName = QString::fromLatin1(choice.name);
                return 0;
            }
        }
        decoderName = QStringLiteral("no");
        const AVCodec *decoder = avcodec_find_decoder(parameters->codec_id);
        return decoder ? openCodec(decoder, parameters, nullptr, AV_PIX_FMT_NONE) : AVERROR_DECODER_NOT_FOUND;
    }

    int openCodec(const AVCodec *decoder, const AVCodecParameters *parameters, AVBufferRef *device, AVPixelFormat pixelFormat)
    {
        avcodec_free_context(&codec);
        codec = avcodec_alloc_context3(decoder);
        avcodec_parameters_to_context(codec, parameters);
        codec->pkt_timebase = format->streams[stream]->time_base;
        hwFormat = pixelFormat;
#ifdef HAVE_LIBVA
        vaapiPool = pixelFormat == AV_PIX_FMT_VAAPI ? std::make_shared<VaapiPool>(device) : nullptr;
#endif
        if (device) {
            codec->hw_device_ctx = av_buffer_ref(device);
            codec->opaque = reinterpret_cast<void *>(intptr_t(pixelFormat));
            codec->get_format = pickHwFormat;
            // Frame threads only add surfaces: the GPU does the work.
            codec->thread_count = 1;
        } else {
            codec->thread_count = 2;
        }
        return avcodec_open2(codec, decoder, nullptr);
    }

    void seek(double seconds)
    {
        const int64_t pts = startPts + int64_t(seconds / timeBase);
        avformat_seek_file(format, stream, INT64_MIN, pts, pts, 0);
        avcodec_flush_buffers(codec);
        draining = false;
    }

    // Decodes one picture into `decoded`: 0, AVERROR_EOF at the end of the file,
    // or an error.
    int decode()
    {
        while (true) {
            const int r = avcodec_receive_frame(codec, decoded);
            if (r != AVERROR(EAGAIN))
                return r;
            const int read = av_read_frame(format, packet);
            if (read == AVERROR_EOF) {
                if (draining)
                    return AVERROR_EOF;
                draining = true;
                avcodec_send_packet(codec, nullptr);
                continue;
            }
            if (read < 0)
                return read;
            int sent = 0;
            if (packet->stream_index == stream)
                sent = avcodec_send_packet(codec, packet);
            av_packet_unref(packet);
            // A damaged packet is not the end of the video.
            if (sent < 0 && sent != AVERROR_INVALIDDATA && sent != AVERROR(EAGAIN))
                return sent;
        }
    }

    double decodedTime() const
    {
        const int64_t pts = decoded->best_effort_timestamp;
        return pts == AV_NOPTS_VALUE ? NAN : (pts - startPts) * timeBase;
    }

    // `decoded` as an NV12/P010 picture in system memory.
    std::shared_ptr<const VideoFrame> download()
    {
        AVFrame *picture = nullptr;
#ifdef HAVE_LIBVA
        if (vaapiPool && !(picture = vaapiPool->copy(decoded)))
            vaapiPool.reset(); // not on this driver
        if (picture)
            av_frame_copy_props(picture, decoded);
#endif
        if (picture) {
            // Already here.
        } else if (picture = av_frame_alloc(); hwFormat != AV_PIX_FMT_NONE) {
            if (av_hwframe_transfer_data(picture, decoded, 0) < 0) {
                av_frame_free(&picture);
                return nullptr;
            }
            av_frame_copy_props(picture, decoded);
        } else {
            av_frame_ref(picture, decoded);
        }
        if (picture->format != AV_PIX_FMT_NV12 && picture->format != AV_PIX_FMT_P010) {
            AVFrame *converted = av_frame_alloc();
            converted->format = AV_PIX_FMT_NV12;
            converted->width = picture->width;
            converted->height = picture->height;
            scaler = sws_getCachedContext(scaler, picture->width, picture->height, AVPixelFormat(picture->format),
                picture->width, picture->height, AV_PIX_FMT_NV12, SWS_POINT, nullptr, nullptr, nullptr);
            const bool ok = scaler && av_frame_get_buffer(converted, 0) >= 0
                && sws_scale(scaler, picture->data, picture->linesize, 0, picture->height, converted->data, converted->linesize) > 0;
            av_frame_copy_props(converted, picture);
            av_frame_free(&picture);
            if (!ok) {
                av_frame_free(&converted);
                return nullptr;
            }
            picture = converted;
        }
        auto result = std::make_shared<VideoFrame>(picture);
        result->rotation = rotation;
        if (decoded->sample_aspect_ratio.num > 0 && decoded->sample_aspect_ratio.den > 0)
            result->sampleAspect = av_q2d(decoded->sample_aspect_ratio);
        return result;
    }
};

std::shared_ptr<SharedVideo> SharedVideo::acquire(const QString &path)
{
    static QHash<QString, std::weak_ptr<SharedVideo>> videos;
    videos.removeIf([](const auto &entry) { return entry.value().expired(); });
    std::shared_ptr<SharedVideo> video = videos.value(path).lock();
    if (!video) {
        video = std::make_shared<SharedVideo>(path);
        videos.insert(path, video);
    }
    return video;
}

SharedVideo::SharedVideo(const QString &path)
    : m_path(QFile::encodeName(path))
{
    av_log_set_level(qEnvironmentVariableIsSet("II_VIDEO_DEBUG") ? AV_LOG_VERBOSE : AV_LOG_FATAL);
    m_thread = std::thread([this] {
        pthread_setname_np(pthread_self(), "video-wallpaper");
        run();
    });
}

SharedVideo::~SharedVideo()
{
    {
        const std::lock_guard lock(m_mutex);
        m_quit = true;
    }
    m_wake.notify_all();
    m_thread.join();
}

void SharedVideo::addPlayer()
{
    {
        const std::lock_guard lock(m_mutex);
        ++m_players;
    }
    m_wake.notify_all();
}

void SharedVideo::removePlayer()
{
    {
        const std::lock_guard lock(m_mutex);
        --m_players;
    }
    m_wake.notify_all();
}

std::shared_ptr<const VideoFrame> SharedVideo::currentFrame() const
{
    const std::lock_guard lock(m_mutex);
    return m_frame;
}

QString SharedVideo::decoder() const
{
    const std::lock_guard lock(m_mutex);
    return m_decoder;
}

QString SharedVideo::errorString() const
{
    const std::lock_guard lock(m_mutex);
    return m_error;
}

void SharedVideo::publish(std::shared_ptr<const VideoFrame> frame)
{
    {
        const std::lock_guard lock(m_mutex);
        m_frame = std::move(frame);
    }
    // Every posted event runs through the application's event filters (the KDE
    // platform theme installs several), so coalesce.
    if (!m_framePosted.exchange(true)) {
        QMetaObject::invokeMethod(this, [this] {
            m_framePosted = false;
            emit frameChanged();
        }, Qt::QueuedConnection);
    }
}

void SharedVideo::setDecoder(const QString &name)
{
    {
        const std::lock_guard lock(m_mutex);
        if (name == m_decoder)
            return;
        m_decoder = name;
    }
    QMetaObject::invokeMethod(this, &SharedVideo::decoderChanged, Qt::QueuedConnection);
}

void SharedVideo::fail(const QString &error)
{
    {
        const std::lock_guard lock(m_mutex);
        m_error = error;
    }
    QMetaObject::invokeMethod(this, &SharedVideo::failed, Qt::QueuedConnection);
}

void SharedVideo::run()
{
    std::unique_ptr<Session> session;
    double position = 0;      // media time of the picture on screen
    bool havePicture = false; // the first one is decoded even while paused
    bool restartClock = true;
    Clock::time_point origin; // when media time 0 of this lap is due
    int decodeErrors = 0;

    std::unique_lock lock(m_mutex);
    while (!m_quit) {
        if (m_players <= 0 && havePicture) {
            restartClock = true;
            const auto stirred = [this] { return m_quit || m_players > 0; };
            if (!session) {
                m_wake.wait(lock, stirred);
            } else if (!m_wake.wait_for(lock, kSuspendDelay, stirred)) {
                // Close the decoder. The picture stays, for windows that are
                // rebuilt meanwhile, but not in the decoder's memory.
                const std::shared_ptr<const VideoFrame> last = m_frame;
                lock.unlock();
                auto kept = std::make_shared<VideoFrame>(detachedCopy(last->frame));
                kept->rotation = last->rotation;
                kept->sampleAspect = last->sampleAspect;
                session.reset();
                lock.lock();
                if (kept->frame)
                    m_frame = std::move(kept);
            }
            continue;
        }
        lock.unlock();

        if (!session) {
            session = std::make_unique<Session>();
            if (const int r = session->openFile(m_path.constData()); r < 0) {
                fail(avError(r));
                return;
            }
            if (position > 0)
                session->seek(position);
            setDecoder(session->decoderName);
        }

        int result = session->decode();
        std::shared_ptr<const VideoFrame> picture;
        double time = 0;
        bool skip = false;
        if (result == 0) {
            time = session->decodedTime();
            if (std::isnan(time))
                time = position + session->frameDuration;
            // After a resume, run from the key frame up to where it stopped.
            skip = restartClock && havePicture && time < position - 0.001;
            if (!skip && !(picture = session->download()))
                result = AVERROR_EXTERNAL;
            av_frame_unref(session->decoded);
        }

        if (result == AVERROR_EOF) {
            if (!havePicture) {
                fail(QStringLiteral("no picture in the file"));
                return;
            }
            // Next lap. The last picture keeps its full duration on screen.
            if (!restartClock)
                origin += std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>(position + session->frameDuration));
            position = 0;
            session->seek(0);
        } else if (result < 0) {
            // Some drivers accept a stream and fail on its first picture. Move on
            // to the next decoder; in software, skip the damage.
            if (session->hwFormat != AV_PIX_FMT_NONE) {
                const int opened = session->openDecoder();
                if (opened < 0) {
                    fail(avError(opened));
                    return;
                }
                setDecoder(session->decoderName);
                session->seek(position);
            } else if (++decodeErrors > 100) {
                fail(avError(result));
                return;
            }
        } else if (!skip) {
            decodeErrors = 0;
            const auto due = [&] {
                return origin + std::chrono::duration_cast<Clock::duration>(std::chrono::duration<double>(time));
            };
            const Clock::time_point now = Clock::now();
            // Suspended laptop, or a machine that cannot keep up: start over from
            // here instead of racing through the backlog.
            if (restartClock || now - due() > 500ms) {
                origin += now - due();
                restartClock = false;
            }
            lock.lock();
            m_wake.wait_until(lock, due(), [&] { return m_quit || (m_players <= 0 && havePicture); });
            if (m_quit)
                break;
            lock.unlock();
            position = time;
            havePicture = true;
            publish(std::move(picture));
        }
        lock.lock();
    }
}
