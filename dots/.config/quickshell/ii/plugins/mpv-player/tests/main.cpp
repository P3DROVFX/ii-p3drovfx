#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusVirtualObject>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QGuiApplication>
#include <QImage>
#include <QProcess>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickWindow>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <cmath>
#include <cstdio>

namespace {

int g_failures = 0;

void check(bool cond, const char *name, const QString &detail = QString())
{
    if (cond) {
        std::printf("PASS: %s\n", name);
    } else {
        g_failures++;
        std::printf("FAIL: %s%s%s\n", name,
                    detail.isEmpty() ? "" : " — ",
                    detail.isEmpty() ? "" : qUtf8Printable(detail));
    }
    std::fflush(stdout);
}

void pumpUntil(int timeoutMs, const std::function<bool()> &pred)
{
    QElapsedTimer t;
    t.start();
    while (t.elapsed() < timeoutMs) {
        if (pred())
            return;
        QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
        QTimer::singleShot(15, []() {});
    }
}

void pumpMs(int ms)
{
    QEventLoop loop;
    QTimer::singleShot(ms, &loop, &QEventLoop::quit);
    loop.exec();
}

long readRssKb()
{
    QFile f(QStringLiteral("/proc/self/status"));
    if (!f.open(QIODevice::ReadOnly))
        return -1;
    const QList<QByteArray> lines = f.readAll().split('\n');
    for (const QByteArray &line : lines) {
        if (line.startsWith("VmRSS:")) {
            const auto parts = line.mid(6).simplified().split(' ');
            if (!parts.isEmpty())
                return parts.first().toLong();
        }
    }
    return -1;
}

class FakeScreenSaver : public QDBusVirtualObject {
public:
    int inhibitCalls = 0;
    int uninhibitCalls = 0;
    quint32 nextCookie = 42;

    QString introspect(const QString &) const override
    {
        return QStringLiteral(R"xml(
<node>
  <interface name="org.freedesktop.ScreenSaver">
    <method name="Inhibit">
      <arg name="application_name" type="s" direction="in"/>
      <arg name="reason_for_inhibit" type="s" direction="in"/>
      <arg name="cookie" type="u" direction="out"/>
    </method>
    <method name="UnInhibit">
      <arg name="cookie" type="u" direction="in"/>
    </method>
  </interface>
</node>)xml");
    }

    bool handleMessage(const QDBusMessage &msg, const QDBusConnection &conn) override
    {
        if (msg.interface() == QLatin1String("org.freedesktop.ScreenSaver")) {
            if (msg.member() == QLatin1String("Inhibit")) {
                inhibitCalls++;
                conn.send(msg.createReply(nextCookie++));
                return true;
            }
            if (msg.member() == QLatin1String("UnInhibit")) {
                uninhibitCalls++;
                conn.send(msg.createReply());
                return true;
            }
        }
        return false;
    }
};

class PositionProvider : public QObject {
    Q_OBJECT
    Q_PROPERTY(double position READ position WRITE setPosition NOTIFY positionChanged)
public:
    explicit PositionProvider(QObject *parent = nullptr) : QObject(parent) {}
    double position() const { return m_pos; }
    void setPosition(double p) { m_pos = p; emit positionChanged(); }
signals:
    void positionChanged();
private:
    double m_pos = 12.5;
};

class SignalSpyHelper : public QObject {
    Q_OBJECT
public:
    int loadedCount = 0;
    int endedCount = 0;
    int errorCount = 0;
    int seekedCount = 0;
    int playPauseCount = 0;
    QString lastError;

public slots:
    void onLoaded() { loadedCount++; }
    void onEnded() { endedCount++; }
    void onError(const QString &msg) { errorCount++; lastError = msg; }
    void onSeeked() { seekedCount++; }
    void onPlayPause() { playPauseCount++; }
};

QObject *createQmlObject(QQmlEngine &engine, const QByteArray &qml, QObject *parent = nullptr)
{
    QQmlComponent comp(&engine);
    comp.setData(qml, QUrl());
    if (comp.isError()) {
        std::printf("QML ERROR: %s\n", qUtf8Printable(comp.errorString()));
        return nullptr;
    }
    QObject *obj = comp.create();
    if (obj && parent)
        obj->setParent(parent);
    return obj;
}

int runSoftwareRhiTest(QQmlEngine &engine)
{
    QQuickWindow win;
    win.resize(320, 180);
    win.show();
    QObject *obj = createQmlObject(engine, R"qml(
        import QtQuick
        import MpvPlayer 1.0
        MpvVideo { width: 320; height: 180 }
    )qml");
    check(obj != nullptr, "software_rhi_create");
    if (!obj)
        return 1;
    auto *item = qobject_cast<QQuickItem *>(obj);
    item->setParentItem(win.contentItem());
    pumpUntil(3000, [&]() { return obj->property("failed").toBool(); });
    check(obj->property("failed").toBool(), "software_rhi_sets_failed_true",
          obj->property("errorString").toString());
    delete obj;
    return g_failures == 0 ? 0 : 1;
}

int runFullTests(QQmlEngine &engine, const QString &mediaDir)
{
    const QString mkv = mediaDir + QStringLiteral("/sample.mkv");
    const QString webm = mediaDir + QStringLiteral("/sample.webm");
    const QString truncated = mediaDir + QStringLiteral("/truncated.mkv");
    const QString textFile = mediaDir + QStringLiteral("/notvideo.txt");
    const QString extSrt = mediaDir + QStringLiteral("/ext.srt");

    QQuickWindow win;
    win.resize(480, 270);
    win.setColor(Qt::black);
    win.show();

    QObject *video = createQmlObject(engine, R"qml(
        import QtQuick
        import MpvPlayer 1.0
        MpvVideo {
            anchors.fill: parent
        }
    )qml");
    check(video != nullptr, "create_mpvvideo");
    if (!video)
        return 1;

    auto *videoItem = qobject_cast<QQuickItem *>(video);
    videoItem->setParentItem(win.contentItem());
    videoItem->setWidth(win.width());
    videoItem->setHeight(win.height());

    SignalSpyHelper spy;
    QObject::connect(video, SIGNAL(loaded()), &spy, SLOT(onLoaded()));
    QObject::connect(video, SIGNAL(ended()), &spy, SLOT(onEnded()));
    QObject::connect(video, SIGNAL(errorOccurred(QString)), &spy, SLOT(onError(QString)));
    QObject::connect(video, SIGNAL(seeked()), &spy, SLOT(onSeeked()));

    check(video->property("backendName").toString() == QLatin1String("libmpv"), "backend_name");
    check(!video->property("failed").toBool(), "opengl_not_failed",
          video->property("errorString").toString());

    // 1. Load sample.mkv
    video->setProperty("source", mkv);
    pumpUntil(5000, [&]() {
        return spy.loadedCount > 0 && video->property("videoWidth").toInt() > 0;
    });
    check(spy.loadedCount >= 1, "load_mkv_loaded");
    check(video->property("status").toString() == QLatin1String("ready"), "load_mkv_status_ready",
          video->property("status").toString());
    check(video->property("duration").toDouble() > 3.0, "load_mkv_duration",
          QString::number(video->property("duration").toDouble()));
    check(video->property("videoWidth").toInt() > 0 && video->property("videoHeight").toInt() > 0,
          "load_mkv_dimensions",
          QStringLiteral("%1x%2").arg(video->property("videoWidth").toInt())
                                 .arg(video->property("videoHeight").toInt()));

    // Frame non-black check
    pumpMs(400);
    const QString rendererName = video->property("rendererName").toString();
    std::printf("INFO: rendererName=%s\n", qUtf8Printable(rendererName));
    check(!rendererName.isEmpty(), "renderer_name_non_empty");

    const QImage shot = win.grabWindow();
    double sumLuma = 0.0;
    int nonBlack = 0;
    const int step = 4;
    int sampled = 0;
    for (int y = 0; y < shot.height(); y += step) {
        for (int x = 0; x < shot.width(); x += step) {
            const QRgb px = shot.pixel(x, y);
            const double luma = 0.2126 * qRed(px) + 0.7152 * qGreen(px) + 0.0722 * qBlue(px);
            sumLuma += luma;
            if (luma > 8.0)
                nonBlack++;
            sampled++;
        }
    }
    const double avgLuma = sampled > 0 ? sumLuma / sampled : 0.0;
    std::printf("INFO: frame grab %dx%d avgLuma=%.2f nonBlack=%d/%d\n",
                shot.width(), shot.height(), avgLuma, nonBlack, sampled);
    check(nonBlack > 10 && avgLuma > 2.0, "frame_not_black",
          QStringLiteral("avgLuma=%1 nonBlack=%2").arg(avgLuma).arg(nonBlack));

    // testsrc2 draws its dark timer box in the top-left corner over a plain red bar,
    // so an upside-down or wrongly coloured picture fails here.
    const auto meanRed = [&shot](int y0) {
        int sum = 0, n = 0;
        for (int y = y0; y < y0 + shot.height() / 20; ++y) {
            for (int x = 2; x < shot.width() / 10; ++x, ++n)
                sum += qRed(shot.pixel(x, y));
        }
        return n > 0 ? sum / n : 0;
    };
    const int redTop = meanRed(1);
    const int redBottom = meanRed(shot.height() - shot.height() / 20 - 1);
    const QRgb corner = shot.pixel(4, shot.height() - 4);
    check(redBottom > 200 && redTop < redBottom - 40 && qGreen(corner) < 80 && qBlue(corner) < 80,
          "picture_upright", QStringLiteral("redTop=%1 redBottom=%2").arg(redTop).arg(redBottom));

    // Quality switch: high -> balanced -> fast -> balanced must not crash or stall
    video->setProperty("quality", QStringLiteral("high"));
    pumpMs(50);
    video->setProperty("quality", QStringLiteral("balanced"));
    pumpMs(50);
    video->setProperty("quality", QStringLiteral("fast"));
    pumpMs(50);
    video->setProperty("quality", QStringLiteral("balanced"));
    pumpMs(50);
    check(video->property("quality").toString() == QLatin1String("balanced"), "quality_roundtrip");

    // mediaInfo()
    QVariantMap info;
    QMetaObject::invokeMethod(video, "mediaInfo", Q_RETURN_ARG(QVariantMap, info));
    check(info.contains(QStringLiteral("container")) && info.contains(QStringLiteral("video")),
          "media_info_populated",
          QStringLiteral("keys=%1").arg(info.keys().join(',')));
    std::printf("INFO: hwdecCurrent=%s container=%s\n",
                qUtf8Printable(video->property("hwdecCurrent").toString()),
                qUtf8Printable(info.value(QStringLiteral("container")).toString()));

    // 2. Pause / Play / TogglePause
    QMetaObject::invokeMethod(video, "pause");
    pumpUntil(1000, [&]() { return video->property("paused").toBool(); });
    check(video->property("paused").toBool() && !video->property("playing").toBool(), "pause");
    QMetaObject::invokeMethod(video, "play");
    pumpUntil(1000, [&]() { return !video->property("paused").toBool(); });
    check(!video->property("paused").toBool(), "play");

    // 3. Seek accuracy
    QMetaObject::invokeMethod(video, "pause");
    pumpMs(100);
    const int prevSeeked = spy.seekedCount;
    QMetaObject::invokeMethod(video, "seek", Q_ARG(double, 2.0));
    pumpUntil(2000, [&]() {
        return spy.seekedCount > prevSeeked
            && std::abs(video->property("position").toDouble() - 2.0) < 0.35;
    });
    const double posAfterSeek = video->property("position").toDouble();
    check(std::abs(posAfterSeek - 2.0) < 0.35, "seek_accuracy",
          QStringLiteral("pos=%1").arg(posAfterSeek));

    // 3b. Rapid seekRelative (5 presses must move 5 steps, clamped to duration)
    QMetaObject::invokeMethod(video, "seek", Q_ARG(double, 0.2));
    pumpUntil(2000, [&]() { return std::abs(video->property("position").toDouble() - 0.2) < 0.25; });
    const int prevSeekedRel = spy.seekedCount;
    for (int i = 0; i < 5; ++i)
        QMetaObject::invokeMethod(video, "seekRelative", Q_ARG(double, 0.5));
    pumpUntil(2500, [&]() {
        return spy.seekedCount > prevSeekedRel
            && std::abs(video->property("position").toDouble() - 2.7) < 0.45;
    });
    const double posAfter5 = video->property("position").toDouble();
    check(std::abs(posAfter5 - 2.7) < 0.45, "seek_relative_5_steps",
          QStringLiteral("pos=%1 (expected ~2.7)").arg(posAfter5));

    // 3c. seekRelative clamps to duration
    const double dur = video->property("duration").toDouble();
    const int prevSeekedClamp = spy.seekedCount;
    QMetaObject::invokeMethod(video, "seekRelative", Q_ARG(double, 999.0));
    pumpUntil(2000, [&]() {
        return spy.seekedCount > prevSeekedClamp
            && video->property("position").toDouble() >= dur - 0.6;
    });
    check(video->property("position").toDouble() <= dur + 0.1
              && video->property("position").toDouble() >= dur - 0.6,
          "seek_relative_clamped",
          QStringLiteral("pos=%1 dur=%2").arg(video->property("position").toDouble()).arg(dur));

    // 3d. Deferred seek before FILE_LOADED
    video->setProperty("source", webm);
    QMetaObject::invokeMethod(video, "seek", Q_ARG(double, 1.2));
    pumpUntil(3000, [&]() {
        return video->property("status").toString() == QLatin1String("ready")
            && std::abs(video->property("position").toDouble() - 1.2) < 0.45;
    });
    check(std::abs(video->property("position").toDouble() - 1.2) < 0.45,
          "deferred_seek_on_load",
          QStringLiteral("pos=%1").arg(video->property("position").toDouble()));

    // 3e. Keyframe seek state cleared across setSource mid-scrub
    video->setProperty("source", mkv);
    pumpUntil(3000, [&]() { return video->property("status").toString() == QLatin1String("ready"); });
    QMetaObject::invokeMethod(video, "seekKeyframe", Q_ARG(double, 1.0));
    QMetaObject::invokeMethod(video, "seekKeyframe", Q_ARG(double, 2.0));
    video->setProperty("source", webm);
    pumpUntil(3000, [&]() { return video->property("status").toString() == QLatin1String("ready"); });
    QMetaObject::invokeMethod(video, "seekKeyframe", Q_ARG(double, 1.0));
    pumpUntil(2000, [&]() {
        return std::abs(video->property("position").toDouble() - 1.0) < 0.8;
    });
    check(std::abs(video->property("position").toDouble() - 1.0) < 0.8,
          "keyframe_seek_after_switch",
          QStringLiteral("pos=%1").arg(video->property("position").toDouble()));

    // Switch back to mkv for remaining tests
    video->setProperty("source", mkv);
    pumpUntil(3000, [&]() { return video->property("status").toString() == QLatin1String("ready"); });
    QMetaObject::invokeMethod(video, "pause");
    pumpMs(100);

    // 4. Volume & Speed
    video->setProperty("volumeMax", 150.0);
    video->setProperty("volume", 42.0);
    video->setProperty("speed", 2.0);
    pumpMs(150);
    check(std::abs(video->property("volume").toDouble() - 42.0) < 0.5, "volume_set");
    video->setProperty("volume", 130.0);
    pumpMs(150);
    check(std::abs(video->property("volume").toDouble() - 130.0) < 0.5, "volume_boost_130");
    check(std::abs(video->property("speed").toDouble() - 2.0) < 0.05, "speed_set");
    video->setProperty("speed", 1.0);

    // 5. Tracks (2 audio, 2 subs)
    pumpUntil(1000, [&]() {
        return video->property("audioTracks").toList().size() >= 2
            && video->property("subtitleTracks").toList().size() >= 2;
    });
    const int aCount = video->property("audioTracks").toList().size();
    const int sCount = video->property("subtitleTracks").toList().size();
    check(aCount >= 2, "audio_tracks_count", QString::number(aCount));
    check(sCount >= 2, "subtitle_tracks_count", QString::number(sCount));
    QMetaObject::invokeMethod(video, "selectAudioTrack", Q_ARG(int, 2));
    pumpUntil(1000, [&]() { return video->property("audioTrack").toInt() == 2; });
    check(video->property("audioTrack").toInt() == 2, "select_audio_track_2");

    // 6. External subtitle
    QMetaObject::invokeMethod(video, "loadSubtitle", Q_ARG(QString, extSrt));
    pumpUntil(1500, [&]() {
        return video->property("subtitleTracks").toList().size() > sCount;
    });
    check(video->property("subtitleTracks").toList().size() > sCount, "load_external_subtitle");

    // 7. Chapters
    const QVariantList chapters = video->property("chapters").toList();
    check(chapters.size() >= 2, "chapters_count", QString::number(chapters.size()));
    QMetaObject::invokeMethod(video, "selectChapter", Q_ARG(int, 1));
    pumpUntil(1000, [&]() { return video->property("chapter").toInt() == 1; });
    check(video->property("chapter").toInt() == 1, "select_chapter_1");

    // 8. A-B loop
    QMetaObject::invokeMethod(video, "setABLoop", Q_ARG(double, 0.5), Q_ARG(double, 1.5));
    pumpUntil(1000, [&]() {
        return std::abs(video->property("loopA").toDouble() - 0.5) < 0.01
            && std::abs(video->property("loopB").toDouble() - 1.5) < 0.01;
    });
    check(std::abs(video->property("loopA").toDouble() - 0.5) < 0.01, "ab_loop_set");
    QMetaObject::invokeMethod(video, "clearABLoop");
    pumpUntil(1000, [&]() { return video->property("loopA").toDouble() < 0.0; });
    check(video->property("loopA").toDouble() < 0.0 && video->property("loopB").toDouble() < 0.0,
          "ab_loop_clear");

    // 9. EOF once (short webm at high speed)
    spy.endedCount = 0;
    video->setProperty("source", webm);
    pumpUntil(3000, [&]() { return video->property("status").toString() == QLatin1String("ready"); });
    video->setProperty("speed", 4.0);
    QMetaObject::invokeMethod(video, "play");
    pumpUntil(4000, [&]() { return spy.endedCount > 0; });
    pumpMs(400);
    check(spy.endedCount == 1, "eof_emitted_once", QString::number(spy.endedCount));
    check(video->property("status").toString() == QLatin1String("ended"), "eof_status_ended");
    QMetaObject::invokeMethod(video, "play");
    pumpUntil(1500, [&]() {
        return video->property("status").toString() != QLatin1String("ended")
            && video->property("position").toDouble() < 0.5;
    });
    check(video->property("position").toDouble() < 0.5, "play_after_eof_restarts");
    video->setProperty("speed", 1.0);

    // 10. Missing file
    spy.errorCount = 0;
    video->setProperty("source", mediaDir + QStringLiteral("/does-not-exist.mkv"));
    pumpUntil(3000, [&]() { return spy.errorCount > 0; });
    check(spy.errorCount > 0 && video->property("status").toString() == QLatin1String("error"),
          "missing_file_error");

    // 11. Invalid files (text + truncated)
    spy.errorCount = 0;
    video->setProperty("source", textFile);
    pumpUntil(3000, [&]() { return spy.errorCount > 0; });
    check(spy.errorCount > 0, "text_file_error");

    spy.errorCount = 0;
    video->setProperty("source", truncated);
    pumpUntil(3000, [&]() {
        return spy.errorCount > 0 || video->property("status").toString() == QLatin1String("error")
            || video->property("status").toString() == QLatin1String("ended");
    });
    check(true, "truncated_file_no_crash");

    // 12. 30 rapid source switches
    const int beforeRapidLoaded = spy.loadedCount;
    for (int i = 0; i < 30; ++i) {
        video->setProperty("source", (i % 2 == 0) ? mkv : webm);
        if (i % 5 == 0)
            QCoreApplication::processEvents(QEventLoop::AllEvents, 5);
    }
    pumpUntil(5000, [&]() {
        return spy.loadedCount > beforeRapidLoaded
            && video->property("status").toString() == QLatin1String("ready");
    });
    check(video->property("status").toString() == QLatin1String("ready"), "rapid_30_switches");

    // Clean up main item before RSS loop
    delete video;
    pumpMs(200);

    // 13. Create/destroy 20 times + RSS check
    long rssFirst = 0, rssLast = 0;
    for (int i = 0; i < 20; ++i) {
        QObject *v = createQmlObject(engine, R"qml(
            import QtQuick
            import MpvPlayer 1.0
            MpvVideo { width: 320; height: 180 }
        )qml");
        auto *it = qobject_cast<QQuickItem *>(v);
        it->setParentItem(win.contentItem());
        v->setProperty("source", webm);
        pumpMs(60);
        delete v;
        pumpMs(40);
        if (i == 4 || i == 9 || i == 14 || i == 19) {
            const long rss = readRssKb();
            std::printf("INFO: create/destroy iter %d RSS=%ld KiB\n", i + 1, rss);
            if (i == 4) rssFirst = rss;
            if (i == 19) rssLast = rss;
        }
    }
    check(rssLast - rssFirst < 30 * 1024, "create_destroy_20_rss_bounded",
          QStringLiteral("delta=%1 KiB").arg(rssLast - rssFirst));

    // 14. SeekPreview: upright + colours at 3 times, 200 fast requests, broken file,
    // source change during decode, and create/destroy x20 RSS check.
    QObject *preview = createQmlObject(engine, R"qml(
        import QtQuick
        import MpvPlayer 1.0
        SeekPreview { width: 160; height: 90; radius: 0 }
    )qml");
    check(preview != nullptr, "create_seekpreview");
    if (preview) {
        auto *pItem = qobject_cast<QQuickItem *>(preview);
        pItem->setParentItem(win.contentItem());
        pItem->setX(0);
        pItem->setY(0);
        preview->setProperty("source", mkv);
        preview->setProperty("time", 0.5);
        preview->setProperty("active", true);
        pumpUntil(4000, [&]() { return preview->property("hasFrame").toBool(); });
        check(preview->property("hasFrame").toBool() && preview->property("ready").toBool(),
              "seekpreview_has_frame");
        check(preview->property("aspect").toDouble() > 0.5, "seekpreview_aspect");

        // Check picture is upright & has right colours (red bottom-left bar, dark timer top-left) at 3 times.
        bool allUpright = true;
        QString uprightDetail;
        for (double ts : {0.5, 1.5, 2.5}) {
            preview->setProperty("time", ts);
            pumpMs(250);
            const QImage pshot = win.grabWindow().copy(0, 0, 160, 90);
            const auto meanR = [&pshot](int y0) {
                int sum = 0, n = 0;
                for (int y = y0; y < y0 + 6; ++y) {
                    for (int x = 2; x < 18; ++x, ++n)
                        sum += qRed(pshot.pixel(x, y));
                }
                return n > 0 ? sum / n : 0;
            };
            const int rTop = meanR(2);
            const int rBot = meanR(82);
            const QRgb botPx = pshot.pixel(8, 86);
            const bool ok = (rBot > 180 && rTop < rBot - 40 && qGreen(botPx) < 90 && qBlue(botPx) < 90);
            if (!ok) {
                allUpright = false;
                uprightDetail += QStringLiteral(" t=%1(rTop=%2 rBot=%3 g=%4 b=%5)")
                    .arg(ts).arg(rTop).arg(rBot).arg(qGreen(botPx)).arg(qBlue(botPx));
            }
        }
        check(allUpright, "seekpreview_upright_colors_3_times", uprightDetail);

        // 200 fast requests -> coalesced and completes quickly.
        QElapsedTimer burstTimer;
        burstTimer.start();
        for (int i = 0; i < 200; ++i)
            preview->setProperty("time", (i % 30) * 0.1);
        const qint64 burstMs = burstTimer.elapsed();
        pumpMs(400);
        check(burstMs < 1500 && preview->property("hasFrame").toBool(),
              "seekpreview_200_fast_requests_bounded",
              QStringLiteral("burstMs=%1").arg(burstMs));

        // Source change during decode.
        preview->setProperty("time", 1.2);
        preview->setProperty("source", webm);
        pumpUntil(3000, [&]() { return preview->property("hasFrame").toBool(); });
        check(preview->property("hasFrame").toBool(), "seekpreview_source_change_during_decode");

        // Broken file must not crash or hang.
        preview->setProperty("source", truncated);
        preview->setProperty("time", 0.5);
        pumpMs(300);
        preview->setProperty("source", textFile);
        preview->setProperty("time", 0.5);
        pumpMs(300);
        check(true, "seekpreview_broken_file_no_crash");

        preview->setProperty("active", false);
        delete preview;
    }

    // 14b. SeekPreview create/destroy x20 RSS bounded.
    long spRssFirst = 0, spRssLast = 0;
    for (int i = 0; i < 20; ++i) {
        QObject *sp = createQmlObject(engine, R"qml(
            import QtQuick
            import MpvPlayer 1.0
            SeekPreview { width: 160; height: 90; radius: 8 }
        )qml");
        auto *spItem = qobject_cast<QQuickItem *>(sp);
        spItem->setParentItem(win.contentItem());
        sp->setProperty("source", mkv);
        sp->setProperty("time", 0.5);
        sp->setProperty("active", true);
        pumpMs(120);
        delete sp;
        pumpMs(40);
        if (i == 4) spRssFirst = readRssKb();
        if (i == 19) spRssLast = readRssKb();
    }
    std::printf("INFO: SeekPreview create/destroy 20 delta=%ld KiB\n", spRssLast - spRssFirst);
    check(spRssLast - spRssFirst < 30 * 1024, "seekpreview_create_destroy_20_rss_bounded",
          QStringLiteral("delta=%1 KiB").arg(spRssLast - spRssFirst));

    // 15. MprisPlayer via gdbus
    QObject *mpris = createQmlObject(engine, R"qml(
        import MpvPlayer 1.0
        MprisPlayer {
            serviceSuffix: "ii-video-test"
            identity: "ii Video Test"
            title: "Sample"
            url: "https://user:secret@example.com/v.mp4?token=abc"
            length: 42.0
            playbackStatus: "Playing"
            enabled: true
        }
    )qml");
    check(mpris != nullptr, "create_mprisplayer");
    if (mpris) {
        PositionProvider provider;
        mpris->setProperty("engine", QVariant::fromValue(&provider));
        QObject::connect(mpris, SIGNAL(playPauseRequested()), &spy, SLOT(onPlayPause()));
        pumpMs(100);

        auto runGdbus = [](const QStringList &args) -> QString {
            QProcess p;
            p.start(QStringLiteral("gdbus"), args);
            QElapsedTimer t;
            t.start();
            while (p.state() != QProcess::NotRunning && t.elapsed() < 3000)
                QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
            return QString::fromUtf8(p.readAllStandardOutput()).trimmed();
        };

        const QString ident = runGdbus({
            QStringLiteral("call"), QStringLiteral("--session"),
            QStringLiteral("--dest"), QStringLiteral("org.mpris.MediaPlayer2.ii-video-test"),
            QStringLiteral("--object-path"), QStringLiteral("/org/mpris/MediaPlayer2"),
            QStringLiteral("--method"), QStringLiteral("org.freedesktop.DBus.Properties.Get"),
            QStringLiteral("org.mpris.MediaPlayer2"), QStringLiteral("Identity")
        });
        check(ident.contains(QStringLiteral("ii Video Test")), "mpris_identity_gdbus", ident);

        const QString meta = runGdbus({
            QStringLiteral("call"), QStringLiteral("--session"),
            QStringLiteral("--dest"), QStringLiteral("org.mpris.MediaPlayer2.ii-video-test"),
            QStringLiteral("--object-path"), QStringLiteral("/org/mpris/MediaPlayer2"),
            QStringLiteral("--method"), QStringLiteral("org.freedesktop.DBus.Properties.Get"),
            QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Metadata")
        });
        check(meta.contains(QStringLiteral("https://example.com/v.mp4"))
                  && !meta.contains(QStringLiteral("secret"))
                  && !meta.contains(QStringLiteral("token")),
              "mpris_url_sanitized", meta);

        const QString pos = runGdbus({
            QStringLiteral("call"), QStringLiteral("--session"),
            QStringLiteral("--dest"), QStringLiteral("org.mpris.MediaPlayer2.ii-video-test"),
            QStringLiteral("--object-path"), QStringLiteral("/org/mpris/MediaPlayer2"),
            QStringLiteral("--method"), QStringLiteral("org.freedesktop.DBus.Properties.Get"),
            QStringLiteral("org.mpris.MediaPlayer2.Player"), QStringLiteral("Position")
        });
        check(pos.contains(QStringLiteral("12500000")), "mpris_position_from_engine", pos);

        runGdbus({
            QStringLiteral("call"), QStringLiteral("--session"),
            QStringLiteral("--dest"), QStringLiteral("org.mpris.MediaPlayer2.ii-video-test"),
            QStringLiteral("--object-path"), QStringLiteral("/org/mpris/MediaPlayer2"),
            QStringLiteral("--method"), QStringLiteral("org.mpris.MediaPlayer2.Player.PlayPause")
        });
        pumpMs(100);
        check(spy.playPauseCount == 1, "mpris_playpause_signal");
        delete mpris;
    }

    // 16. IdleGuard with fake ScreenSaver
    FakeScreenSaver fakeSs;
    QDBusConnection bus = QDBusConnection::sessionBus();
    bus.registerVirtualObject(QStringLiteral("/org/freedesktop/ScreenSaver"), &fakeSs);
    bus.registerService(QStringLiteral("org.freedesktop.ScreenSaver"));

    QObject *guard = createQmlObject(engine, R"qml(
        import MpvPlayer 1.0
        IdleGuard { reason: "Test playback" }
    )qml");
    check(guard != nullptr, "create_idleguard");
    if (guard) {
        guard->setProperty("active", true);
        pumpUntil(1500, [&]() { return guard->property("held").toBool(); });
        check(guard->property("held").toBool()
                  && guard->property("method").toString() == QLatin1String("screensaver")
                  && fakeSs.inhibitCalls == 1,
              "idleguard_inhibit_screensaver");
        guard->setProperty("active", false);
        pumpUntil(1000, [&]() { return fakeSs.uninhibitCalls == 1 && !guard->property("held").toBool(); });
        check(!guard->property("held").toBool() && fakeSs.uninhibitCalls == 1,
              "idleguard_uninhibit_screensaver");
        delete guard;
    }
    bus.unregisterService(QStringLiteral("org.freedesktop.ScreenSaver"));
    bus.unregisterObject(QStringLiteral("/org/freedesktop/ScreenSaver"));

    std::printf("\nTOTAL FAILURES: %d\n", g_failures);
    return g_failures == 0 ? 0 : 1;
}

} // namespace

int main(int argc, char **argv)
{
    const QStringList args = [&]() {
        QStringList a;
        for (int i = 1; i < argc; ++i)
            a.append(QString::fromLocal8Bit(argv[i]));
        return a;
    }();

    QGuiApplication app(argc, argv);
    QQmlEngine engine;
    const QString importPath = QString::fromLocal8Bit(qgetenv("QML_IMPORT_PATH"));
    if (!importPath.isEmpty()) {
        for (const QString &p : importPath.split(':'))
            engine.addImportPath(p);
    }

    if (args.contains(QStringLiteral("--test-software")))
        return runSoftwareRhiTest(engine);

    const QString mediaDir = args.isEmpty() ? QStringLiteral(".") : args.first();
    return runFullTests(engine, mediaDir);
}

#include "main.moc"
