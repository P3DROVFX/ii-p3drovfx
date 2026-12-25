#pragma once

#include <QElapsedTimer>
#include <QPointer>
#include <QQuickFramebufferObject>
#include <QVariantList>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <memory>
#include <mutex>

struct mpv_handle;
struct mpv_render_context;

struct MpvCore {
    ~MpvCore();
    void freeRenderContext();

    mpv_handle *mpv = nullptr;
    std::atomic<mpv_render_context *> ctx{nullptr};
    // Guards render context free vs frameSwapped report_swap.
    std::mutex ctxMutex;
    int vaapiRenderFd = -1;
    void *drmParams = nullptr;
    QPointer<QQuickItem> item;
    std::atomic_bool updateQueued{false};
    std::atomic_bool eventsQueued{false};
    std::atomic_bool alive{true};
    std::atomic_bool needsRender{false};
};

class MpvVideo : public QQuickFramebufferObject {
    Q_OBJECT
    QML_ELEMENT

    // Read/write properties matching the engine contract.
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY pausedChanged)
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(double volumeMax READ volumeMax WRITE setVolumeMax NOTIFY volumeMaxChanged)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY mutedChanged)
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY speedChanged)
    Q_PROPERTY(bool loopFile READ loopFile WRITE setLoopFile NOTIFY loopFileChanged)
    Q_PROPERTY(double audioDelay READ audioDelay WRITE setAudioDelay NOTIFY audioDelayChanged)
    Q_PROPERTY(double subtitleDelay READ subtitleDelay WRITE setSubtitleDelay NOTIFY subtitleDelayChanged)
    Q_PROPERTY(double subtitleScale READ subtitleScale WRITE setSubtitleScale NOTIFY subtitleScaleChanged)
    Q_PROPERTY(double subtitlePosition READ subtitlePosition WRITE setSubtitlePosition NOTIFY subtitlePositionChanged)
    Q_PROPERTY(QString subtitleFont READ subtitleFont WRITE setSubtitleFont NOTIFY subtitleFontChanged)
    Q_PROPERTY(QString subtitleColor READ subtitleColor WRITE setSubtitleColor NOTIFY subtitleColorChanged)
    Q_PROPERTY(double subtitleOutline READ subtitleOutline WRITE setSubtitleOutline NOTIFY subtitleOutlineChanged)
    Q_PROPERTY(QString subtitleBackground READ subtitleBackground WRITE setSubtitleBackground NOTIFY subtitleBackgroundChanged)
    Q_PROPERTY(bool subtitleKeepAss READ subtitleKeepAss WRITE setSubtitleKeepAss NOTIFY subtitleKeepAssChanged)
    Q_PROPERTY(bool subtitlesVisible READ subtitlesVisible WRITE setSubtitlesVisible NOTIFY subtitlesVisibleChanged)
    Q_PROPERTY(QString aspect READ aspect WRITE setAspect NOTIFY aspectChanged)
    Q_PROPERTY(QString fillMode READ fillMode WRITE setFillMode NOTIFY fillModeChanged)
    Q_PROPERTY(int rotation90 READ rotation90 WRITE setRotation90 NOTIFY rotation90Changed)
    Q_PROPERTY(double zoom READ zoom WRITE setZoom NOTIFY zoomChanged)
    Q_PROPERTY(double panX READ panX WRITE setPanX NOTIFY panXChanged)
    Q_PROPERTY(double panY READ panY WRITE setPanY NOTIFY panYChanged)
    Q_PROPERTY(double brightness READ brightness WRITE setBrightness NOTIFY brightnessChanged)
    Q_PROPERTY(double contrast READ contrast WRITE setContrast NOTIFY contrastChanged)
    Q_PROPERTY(double saturation READ saturation WRITE setSaturation NOTIFY saturationChanged)
    Q_PROPERTY(double gamma READ gamma WRITE setGamma NOTIFY gammaChanged)
    Q_PROPERTY(bool deinterlace READ deinterlace WRITE setDeinterlace NOTIFY deinterlaceChanged)
    Q_PROPERTY(QString hwdec READ hwdec WRITE setHwdec NOTIFY hwdecChanged)
    Q_PROPERTY(QString quality READ quality WRITE setQuality NOTIFY qualityChanged)
    Q_PROPERTY(bool normalize READ normalize WRITE setNormalize NOTIFY normalizeChanged)
    Q_PROPERTY(QString audioDevice READ audioDevice WRITE setAudioDevice NOTIFY audioDeviceChanged)
    Q_PROPERTY(QString preferredAudioLanguage READ preferredAudioLanguage WRITE setPreferredAudioLanguage NOTIFY preferredAudioLanguageChanged)
    Q_PROPERTY(QString preferredSubtitleLanguage READ preferredSubtitleLanguage WRITE setPreferredSubtitleLanguage NOTIFY preferredSubtitleLanguageChanged)
    Q_PROPERTY(bool autoLoadSubtitles READ autoLoadSubtitles WRITE setAutoLoadSubtitles NOTIFY autoLoadSubtitlesChanged)
    Q_PROPERTY(double startAt READ startAt WRITE setStartAt NOTIFY startAtChanged)
    Q_PROPERTY(int positionInterval READ positionInterval WRITE setPositionInterval NOTIFY positionIntervalChanged)

    // Read-only properties matching the engine contract.
    Q_PROPERTY(QString backendName READ backendName CONSTANT)
    Q_PROPERTY(QString backendVersion READ backendVersion NOTIFY backendVersionChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(bool failed READ failed NOTIFY failedChanged)
    Q_PROPERTY(QString status READ status NOTIFY statusChanged)
    Q_PROPERTY(QString errorString READ errorString NOTIFY errorStringChanged)
    Q_PROPERTY(bool playing READ playing NOTIFY playingChanged)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(double buffered READ buffered NOTIFY bufferedChanged)
    Q_PROPERTY(bool seekable READ seekable NOTIFY seekableChanged)
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    Q_PROPERTY(int videoWidth READ videoWidth NOTIFY videoWidthChanged)
    Q_PROPERTY(int videoHeight READ videoHeight NOTIFY videoHeightChanged)
    Q_PROPERTY(QVariantList audioTracks READ audioTracks NOTIFY audioTracksChanged)
    Q_PROPERTY(QVariantList subtitleTracks READ subtitleTracks NOTIFY subtitleTracksChanged)
    Q_PROPERTY(QVariantList videoTracks READ videoTracks NOTIFY videoTracksChanged)
    Q_PROPERTY(int audioTrack READ audioTrack NOTIFY audioTrackChanged)
    Q_PROPERTY(int subtitleTrack READ subtitleTrack NOTIFY subtitleTrackChanged)
    Q_PROPERTY(QVariantList chapters READ chapters NOTIFY chaptersChanged)
    Q_PROPERTY(int chapter READ chapter NOTIFY chapterChanged)
    Q_PROPERTY(QVariantList audioDevices READ audioDevices NOTIFY audioDevicesChanged)
    Q_PROPERTY(double loopA READ loopA NOTIFY loopAChanged)
    Q_PROPERTY(double loopB READ loopB NOTIFY loopBChanged)
    Q_PROPERTY(QString hwdecCurrent READ hwdecCurrent NOTIFY hwdecCurrentChanged)
    Q_PROPERTY(QString rendererName READ rendererName NOTIFY rendererNameChanged)
    Q_PROPERTY(QVariantMap metadata READ metadata NOTIFY metadataChanged)
    Q_PROPERTY(QVariantMap caps READ caps CONSTANT)

public:
    explicit MpvVideo(QQuickItem *parent = nullptr);
    ~MpvVideo() override;

    Renderer *createRenderer() const override;

    // Getters / setters
    QString source() const { return m_source; }
    void setSource(const QString &source);

    bool paused() const { return m_paused; }
    void setPaused(bool paused);

    double volume() const { return m_volume; }
    void setVolume(double volume);

    double volumeMax() const { return m_volumeMax; }
    void setVolumeMax(double volumeMax);

    bool muted() const { return m_muted; }
    void setMuted(bool muted);

    double speed() const { return m_speed; }
    void setSpeed(double speed);

    bool loopFile() const { return m_loopFile; }
    void setLoopFile(bool loopFile);

    double audioDelay() const { return m_audioDelay; }
    void setAudioDelay(double delay);

    double subtitleDelay() const { return m_subtitleDelay; }
    void setSubtitleDelay(double delay);

    double subtitleScale() const { return m_subtitleScale; }
    void setSubtitleScale(double scale);

    double subtitlePosition() const { return m_subtitlePosition; }
    void setSubtitlePosition(double position);

    QString subtitleFont() const { return m_subtitleFont; }
    void setSubtitleFont(const QString &font);

    QString subtitleColor() const { return m_subtitleColor; }
    void setSubtitleColor(const QString &color);

    double subtitleOutline() const { return m_subtitleOutline; }
    void setSubtitleOutline(double outline);

    QString subtitleBackground() const { return m_subtitleBackground; }
    void setSubtitleBackground(const QString &background);

    bool subtitleKeepAss() const { return m_subtitleKeepAss; }
    void setSubtitleKeepAss(bool keep);

    bool subtitlesVisible() const { return m_subtitlesVisible; }
    void setSubtitlesVisible(bool visible);

    QString aspect() const { return m_aspect; }
    void setAspect(const QString &aspect);

    QString fillMode() const { return m_fillMode; }
    void setFillMode(const QString &mode);

    int rotation90() const { return m_rotation90; }
    void setRotation90(int rotation);

    double zoom() const { return m_zoom; }
    void setZoom(double zoom);

    double panX() const { return m_panX; }
    void setPanX(double panX);

    double panY() const { return m_panY; }
    void setPanY(double panY);

    double brightness() const { return m_brightness; }
    void setBrightness(double brightness);

    double contrast() const { return m_contrast; }
    void setContrast(double contrast);

    double saturation() const { return m_saturation; }
    void setSaturation(double saturation);

    double gamma() const { return m_gamma; }
    void setGamma(double gamma);

    bool deinterlace() const { return m_deinterlace; }
    void setDeinterlace(bool deinterlace);

    QString hwdec() const { return m_hwdec; }
    void setHwdec(const QString &hwdec);

    QString quality() const { return m_quality; }
    void setQuality(const QString &quality);

    bool normalize() const { return m_normalize; }
    void setNormalize(bool normalize);

    QString audioDevice() const { return m_audioDevice; }
    void setAudioDevice(const QString &device);

    QString preferredAudioLanguage() const { return m_preferredAudioLanguage; }
    void setPreferredAudioLanguage(const QString &lang);

    QString preferredSubtitleLanguage() const { return m_preferredSubtitleLanguage; }
    void setPreferredSubtitleLanguage(const QString &lang);

    bool autoLoadSubtitles() const { return m_autoLoadSubtitles; }
    void setAutoLoadSubtitles(bool autoLoad);

    double startAt() const { return m_startAt; }
    void setStartAt(double startAt);

    int positionInterval() const { return m_positionInterval; }
    void setPositionInterval(int interval);

    // Read-only getters
    QString backendName() const { return QStringLiteral("libmpv"); }
    QString backendVersion() const { return m_backendVersion; }
    bool ready() const { return m_ready; }
    bool failed() const { return m_failed; }
    QString status() const { return m_status; }
    QString errorString() const { return m_errorString; }
    bool playing() const { return m_playing; }
    double position() const { return m_position; }
    double duration() const { return m_duration; }
    double buffered() const { return m_buffered; }
    bool seekable() const { return m_seekable; }
    QString title() const { return m_title; }
    int videoWidth() const { return m_videoWidth; }
    int videoHeight() const { return m_videoHeight; }
    QVariantList audioTracks() const { return m_audioTracks; }
    QVariantList subtitleTracks() const { return m_subtitleTracks; }
    QVariantList videoTracks() const { return m_videoTracks; }
    int audioTrack() const { return m_audioTrack; }
    int subtitleTrack() const { return m_subtitleTrack; }
    QVariantList chapters() const { return m_chapters; }
    int chapter() const { return m_chapter; }
    QVariantList audioDevices() const { return m_audioDevices; }
    double loopA() const { return m_loopA; }
    double loopB() const { return m_loopB; }
    QString hwdecCurrent() const { return m_hwdecCurrent; }
    QString rendererName() const { return m_rendererName; }
    QVariantMap metadata() const { return m_metadata; }
    QVariantMap caps() const;

    // Methods
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void togglePause();
    Q_INVOKABLE void stop();
    Q_INVOKABLE void seek(double seconds);
    Q_INVOKABLE void seekKeyframe(double seconds);
    Q_INVOKABLE void seekRelative(double deltaSeconds);
    Q_INVOKABLE void frameStep();
    Q_INVOKABLE void frameBackStep();
    Q_INVOKABLE void selectAudioTrack(int id);
    Q_INVOKABLE void selectSubtitleTrack(int id);
    Q_INVOKABLE void loadSubtitle(const QString &path);
    Q_INVOKABLE void loadAudio(const QString &path);
    Q_INVOKABLE void selectChapter(int index);
    Q_INVOKABLE void setABLoop(double a, double b);
    Q_INVOKABLE void clearABLoop();
    Q_INVOKABLE void resetPicture();
    Q_INVOKABLE void refreshAudioDevices();
    Q_INVOKABLE QVariantMap mediaInfo() const;

    std::shared_ptr<MpvCore> core() const { return m_core; }

signals:
    // A new video frame is about to be drawn; animations tied to it cost no extra repaint.
    void frameReady();
    void sourceChanged();
    void pausedChanged();
    void volumeChanged();
    void volumeMaxChanged();
    void mutedChanged();
    void speedChanged();
    void loopFileChanged();
    void audioDelayChanged();
    void subtitleDelayChanged();
    void subtitleScaleChanged();
    void subtitlePositionChanged();
    void subtitleFontChanged();
    void subtitleColorChanged();
    void subtitleOutlineChanged();
    void subtitleBackgroundChanged();
    void subtitleKeepAssChanged();
    void subtitlesVisibleChanged();
    void aspectChanged();
    void fillModeChanged();
    void rotation90Changed();
    void zoomChanged();
    void panXChanged();
    void panYChanged();
    void brightnessChanged();
    void contrastChanged();
    void saturationChanged();
    void gammaChanged();
    void deinterlaceChanged();
    void hwdecChanged();
    void qualityChanged();
    void normalizeChanged();
    void audioDeviceChanged();
    void preferredAudioLanguageChanged();
    void preferredSubtitleLanguageChanged();
    void autoLoadSubtitlesChanged();
    void startAtChanged();
    void positionIntervalChanged();

    void backendVersionChanged();
    void readyChanged();
    void failedChanged();
    void statusChanged();
    void errorStringChanged();
    void playingChanged();
    void positionChanged();
    void durationChanged();
    void bufferedChanged();
    void seekableChanged();
    void titleChanged();
    void videoWidthChanged();
    void videoHeightChanged();
    void audioTracksChanged();
    void subtitleTracksChanged();
    void videoTracksChanged();
    void audioTrackChanged();
    void subtitleTrackChanged();
    void chaptersChanged();
    void chapterChanged();
    void audioDevicesChanged();
    void loopAChanged();
    void loopBChanged();
    void hwdecCurrentChanged();
    void rendererNameChanged();
    void metadataChanged();

    void loaded();
    void ended();
    void errorOccurred(const QString &message);
    void seeked();

protected:
    void itemChange(ItemChange change, const ItemChangeData &value) override;

private slots:
    void loadSource();
    void drainEvents();
    void onContextReady();
    void onFrameSwapped();
    void checkGraphicsApi();

private:
    friend class MpvRenderer;

    void initMpv();
    void setFailed(const QString &error);
    void setStatus(const QString &status);
    void setError(const QString &error);
    void setReady(bool ready);
    void setRendererName(const QString &name);
    void updatePlaying();
    void updateVideoDimensions();
    void applyFillMode();
    void applyQuality();
    void applyHwdec();
    void applyNormalize();
    void applySubtitleAssOverride();
    void updateBufferedObservation();
    double clampSeekTarget(double seconds) const;
    void dispatchSeek(double seconds, bool keyframe);
    void emitPosition(bool force);
    void handleTrackList(const QVariant &value);
    void handleChapterList(const QVariant &value);
    void setMpvPropertyString(const char *name, const QString &value);
    void setMpvPropertyDouble(const char *name, double value);
    void setMpvPropertyFlag(const char *name, bool value);
    void setMpvPropertyInt64(const char *name, qint64 value);
    void runCommandAsync(const char *const *args, quint64 replyId = 0);

    std::shared_ptr<MpvCore> m_core;
    QPointer<QQuickWindow> m_connectedWindow;

    QString m_source;
    bool m_paused = false;
    double m_volume = 100.0;
    double m_volumeMax = 150.0;
    bool m_muted = false;
    double m_speed = 1.0;
    bool m_loopFile = false;
    double m_audioDelay = 0.0;
    double m_subtitleDelay = 0.0;
    double m_subtitleScale = 1.0;
    double m_subtitlePosition = 100.0;
    QString m_subtitleFont;
    QString m_subtitleColor;
    double m_subtitleOutline = 3.0;
    QString m_subtitleBackground;
    bool m_subtitleKeepAss = true;
    bool m_subtitlesVisible = true;
    QString m_aspect;
    QString m_fillMode = QStringLiteral("fit");
    int m_rotation90 = 0;
    double m_zoom = 0.0;
    double m_panX = 0.0;
    double m_panY = 0.0;
    double m_brightness = 0.0;
    double m_contrast = 0.0;
    double m_saturation = 0.0;
    double m_gamma = 0.0;
    bool m_deinterlace = false;
    QString m_hwdec = QStringLiteral("auto");
    QString m_quality = QStringLiteral("balanced");
    bool m_normalize = false;
    QString m_audioDevice = QStringLiteral("auto");
    QString m_preferredAudioLanguage;
    QString m_preferredSubtitleLanguage;
    bool m_autoLoadSubtitles = true;
    double m_startAt = 0.0;
    int m_positionInterval = 250;

    QString m_backendVersion;
    bool m_ready = false;
    bool m_failed = false;
    QString m_status = QStringLiteral("idle");
    QString m_errorString;
    bool m_playing = false;
    double m_position = 0.0;
    double m_duration = 0.0;
    double m_buffered = 0.0;
    bool m_seekable = false;
    QString m_title;
    int m_rawVideoWidth = 0;
    int m_rawVideoHeight = 0;
    double m_videoAspect = 0.0;
    int m_videoWidth = 0;
    int m_videoHeight = 0;
    QVariantList m_audioTracks;
    QVariantList m_subtitleTracks;
    QVariantList m_videoTracks;
    int m_audioTrack = 0;
    int m_subtitleTrack = 0;
    QVariantList m_chapters;
    int m_chapter = -1;
    QVariantList m_audioDevices;
    double m_loopA = -1.0;
    double m_loopB = -1.0;
    QString m_hwdecCurrent;
    QString m_rendererName;
    QString m_vaapiDevice;
    QVariantMap m_metadata;

    bool m_fileLoaded = false;
    bool m_eofReached = false;
    bool m_endedEmitted = false;
    bool m_seeking = false;
    bool m_bufferedObserved = false;
    bool m_pendingLoad = false;
    bool m_keyframeSeekInFlight = false;
    bool m_hasPendingKeyframeSeek = false;
    double m_pendingKeyframeSeekTarget = 0.0;
    bool m_hasPendingSeekTarget = false;
    double m_pendingSeekTarget = 0.0;
    quint32 m_seekSeq = 0;
    quint32 m_lastSeekReplySeq = 0;
    bool m_hasDeferredSeek = false;
    double m_deferredSeekTarget = 0.0;
    bool m_deferredSeekKeyframe = false;
    qint64 m_activeEntryId = 0;
    quint64 m_loadCount = 0;

    QElapsedTimer m_positionTimer;
    QElapsedTimer m_bufferedTimer;
};
