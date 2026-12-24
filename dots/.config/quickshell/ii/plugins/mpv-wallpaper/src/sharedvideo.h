#pragma once

#include <QObject>
#include <QString>

#include <atomic>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <thread>

struct AVFrame;

// A decoded picture, ready to be drawn. Shared by every window that shows it.
struct VideoFrame {
    explicit VideoFrame(AVFrame *f) : frame(f) {}
    ~VideoFrame();
    VideoFrame(const VideoFrame &) = delete;
    VideoFrame &operator=(const VideoFrame &) = delete;

    // NV12 or P010, in system memory.
    AVFrame *frame;
    int rotation = 0; // clockwise, 0/90/180/270
    double sampleAspect = 1.0;
};

// One decoder per file, however many screens show it.
//
// Each screen used to run its own libmpv: on NVIDIA that is a CUDA context and an
// NVDEC session per screen, ~320 MiB of VRAM and ~160 MB of RAM each, kept even
// while the video was paused behind windows. Here one thread decodes, windows
// only upload the current picture, and when nobody plays for a few seconds the
// decoder is closed: a paused wallpaper costs the last picture, nothing else.
//
// Decoders are tried cheapest first (openDecoder()). Pictures always reach the
// windows through system memory: windows have unrelated GL contexts, and on a
// hybrid laptop the GPU that decodes for free is not the one that draws.
class SharedVideo : public QObject {
    Q_OBJECT

public:
    // The running decoder for `path`, or a new one. GUI thread only.
    static std::shared_ptr<SharedVideo> acquire(const QString &path);

    explicit SharedVideo(const QString &path);
    ~SharedVideo() override;

    // How many items want the video moving. GUI thread only.
    void addPlayer();
    void removePlayer();

    std::shared_ptr<const VideoFrame> currentFrame() const;
    QString decoder() const;
    QString errorString() const;

signals:
    // Queued to the GUI thread, never more than one pending.
    void frameChanged();
    void decoderChanged();
    void failed();

private:
    struct Session;

    void run();
    void publish(std::shared_ptr<const VideoFrame> frame);
    void setDecoder(const QString &name);
    void fail(const QString &error);

    const QByteArray m_path;

    mutable std::mutex m_mutex;
    std::condition_variable m_wake;
    int m_players = 0;
    bool m_quit = false;
    std::shared_ptr<const VideoFrame> m_frame;
    QString m_decoder;
    QString m_error;

    std::atomic_bool m_framePosted{false};
    std::thread m_thread;
};
