#pragma once

#include <QDBusConnection>
#include <QDBusVirtualObject>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QVariantMap>
#include <QtQml/qqmlregistration.h>

class MprisPlayer : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(QString serviceSuffix READ serviceSuffix WRITE setServiceSuffix NOTIFY serviceSuffixChanged)
    Q_PROPERTY(QString identity READ identity WRITE setIdentity NOTIFY identityChanged)
    Q_PROPERTY(QString desktopEntry READ desktopEntry WRITE setDesktopEntry NOTIFY desktopEntryChanged)
    Q_PROPERTY(QString playbackStatus READ playbackStatus WRITE setPlaybackStatus NOTIFY playbackStatusChanged)
    Q_PROPERTY(QString title READ title WRITE setTitle NOTIFY titleChanged)
    Q_PROPERTY(QString artUrl READ artUrl WRITE setArtUrl NOTIFY artUrlChanged)
    Q_PROPERTY(QString url READ url WRITE setUrl NOTIFY urlChanged)
    Q_PROPERTY(double length READ length WRITE setLength NOTIFY lengthChanged)
    Q_PROPERTY(double position READ position WRITE setPosition NOTIFY positionChanged)
    Q_PROPERTY(QObject *engine READ engine WRITE setEngine NOTIFY engineChanged)
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(double rate READ rate WRITE setRate NOTIFY rateChanged)
    Q_PROPERTY(QString loopStatus READ loopStatus WRITE setLoopStatus NOTIFY loopStatusChanged)
    Q_PROPERTY(bool shuffle READ shuffle WRITE setShuffle NOTIFY shuffleChanged)
    Q_PROPERTY(bool canGoNext READ canGoNext WRITE setCanGoNext NOTIFY canGoNextChanged)
    Q_PROPERTY(bool canGoPrevious READ canGoPrevious WRITE setCanGoPrevious NOTIFY canGoPreviousChanged)
    Q_PROPERTY(bool canSeek READ canSeek WRITE setCanSeek NOTIFY canSeekChanged)

public:
    explicit MprisPlayer(QObject *parent = nullptr);
    ~MprisPlayer() override;

    bool enabled() const { return m_enabled; }
    void setEnabled(bool enabled);

    QString serviceSuffix() const { return m_serviceSuffix; }
    void setServiceSuffix(const QString &suffix);

    QString identity() const { return m_identity; }
    void setIdentity(const QString &identity);

    QString desktopEntry() const { return m_desktopEntry; }
    void setDesktopEntry(const QString &entry);

    QString playbackStatus() const { return m_playbackStatus; }
    void setPlaybackStatus(const QString &status);

    QString title() const { return m_title; }
    void setTitle(const QString &title);

    QString artUrl() const { return m_artUrl; }
    void setArtUrl(const QString &artUrl);

    QString url() const { return m_url; }
    void setUrl(const QString &url);

    double length() const { return m_length; }
    void setLength(double length);

    double position() const { return m_position; }
    void setPosition(double position);

    QObject *engine() const { return m_engine.data(); }
    void setEngine(QObject *engine);

    double volume() const { return m_volume; }
    void setVolume(double volume);

    double rate() const { return m_rate; }
    void setRate(double rate);

    QString loopStatus() const { return m_loopStatus; }
    void setLoopStatus(const QString &status);

    bool shuffle() const { return m_shuffle; }
    void setShuffle(bool shuffle);

    bool canGoNext() const { return m_canGoNext; }
    void setCanGoNext(bool can);

    bool canGoPrevious() const { return m_canGoPrevious; }
    void setCanGoPrevious(bool can);

    bool canSeek() const { return m_canSeek; }
    void setCanSeek(bool can);

    Q_INVOKABLE void emitSeeked(double positionSeconds);

signals:
    void enabledChanged();
    void serviceSuffixChanged();
    void identityChanged();
    void desktopEntryChanged();
    void playbackStatusChanged();
    void titleChanged();
    void artUrlChanged();
    void urlChanged();
    void lengthChanged();
    void positionChanged();
    void engineChanged();
    void volumeChanged();
    void rateChanged();
    void loopStatusChanged();
    void shuffleChanged();
    void canGoNextChanged();
    void canGoPreviousChanged();
    void canSeekChanged();

    void raiseRequested();
    void quitRequested();
    void playRequested();
    void pauseRequested();
    void playPauseRequested();
    void stopRequested();
    void nextRequested();
    void previousRequested();
    void seekRequested(double offset);
    void setPositionRequested(double position);
    void volumeRequested(double volume);
    void rateRequested(double rate);
    void loopStatusRequested(const QString &status);
    void shuffleRequested(bool shuffle);
    void openUriRequested(const QString &uri);

private:
    friend class MprisDBusObject;

    void registerService();
    void unregisterService();
    void queuePropertyChange(const QString &iface, const QString &name);
    void flushPropertyChanges();
    QVariantMap rootProperties() const;
    QVariantMap playerProperties() const;
    QVariantMap metadataMap() const;
    qint64 currentPositionUsec() const;

    bool m_enabled = false;
    QString m_serviceSuffix = QStringLiteral("ii-video");
    QString m_identity = QStringLiteral("ii Video");
    QString m_desktopEntry = QStringLiteral("ii-video");
    QString m_playbackStatus = QStringLiteral("Stopped");
    QString m_title;
    QString m_artUrl;
    QString m_url;
    double m_length = 0.0;
    double m_position = 0.0;
    QPointer<QObject> m_engine;
    double m_volume = 1.0;
    double m_rate = 1.0;
    QString m_loopStatus = QStringLiteral("None");
    bool m_shuffle = false;
    bool m_canGoNext = false;
    bool m_canGoPrevious = false;
    bool m_canSeek = false;

    QString m_connectionName;
    QString m_serviceName;
    QDBusVirtualObject *m_dbusObject = nullptr;
    bool m_registered = false;

    QSet<QString> m_dirtyRootProps;
    QSet<QString> m_dirtyPlayerProps;
    bool m_flushQueued = false;
};
