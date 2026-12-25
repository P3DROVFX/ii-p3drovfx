#include "mprisplayer.h"

#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusVariant>
#include <QUrl>

#include <atomic>
#include <cmath>

namespace {

constexpr const char *kObjectPath = "/org/mpris/MediaPlayer2";
constexpr const char *kRootIface = "org.mpris.MediaPlayer2";
constexpr const char *kPlayerIface = "org.mpris.MediaPlayer2.Player";
constexpr const char *kPropsIface = "org.freedesktop.DBus.Properties";
constexpr const char *kIntrospectIface = "org.freedesktop.DBus.Introspectable";
constexpr const char *kTrackIdPath = "/org/mpris/MediaPlayer2/Track/0";

std::atomic<quint64> g_connCounter{0};

QString sanitizeUrl(const QString &input)
{
    if (input.isEmpty() || !input.contains(QLatin1String("://")))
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

const char *kIntrospectionXml = R"xml(<!DOCTYPE node PUBLIC "-//freedesktop//DTD D-BUS Object Introspection 1.0//EN"
"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd">
<node>
  <interface name="org.freedesktop.DBus.Introspectable">
    <method name="Introspect">
      <arg name="xml_data" type="s" direction="out"/>
    </method>
  </interface>
  <interface name="org.freedesktop.DBus.Properties">
    <method name="Get">
      <arg name="interface_name" type="s" direction="in"/>
      <arg name="property_name" type="s" direction="in"/>
      <arg name="value" type="v" direction="out"/>
    </method>
    <method name="Set">
      <arg name="interface_name" type="s" direction="in"/>
      <arg name="property_name" type="s" direction="in"/>
      <arg name="value" type="v" direction="in"/>
    </method>
    <method name="GetAll">
      <arg name="interface_name" type="s" direction="in"/>
      <arg name="properties" type="a{sv}" direction="out"/>
    </method>
    <signal name="PropertiesChanged">
      <arg name="interface_name" type="s"/>
      <arg name="changed_properties" type="a{sv}"/>
      <arg name="invalidated_properties" type="as"/>
    </signal>
  </interface>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Play"/>
    <method name="Seek">
      <arg name="Offset" type="x" direction="in"/>
    </method>
    <method name="SetPosition">
      <arg name="TrackId" type="o" direction="in"/>
      <arg name="Position" type="x" direction="in"/>
    </method>
    <method name="OpenUri">
      <arg name="Uri" type="s" direction="in"/>
    </method>
    <signal name="Seeked">
      <arg name="Position" type="x"/>
    </signal>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="LoopStatus" type="s" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/>
    <property name="Shuffle" type="b" access="readwrite"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Volume" type="d" access="readwrite"/>
    <property name="Position" type="x" access="read"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>)xml";

} // namespace

class MprisDBusObject : public QDBusVirtualObject {
public:
    explicit MprisDBusObject(MprisPlayer *owner) : m_owner(owner) {}

    QString introspect(const QString &) const override
    {
        return QString::fromUtf8(kIntrospectionXml);
    }

    bool handleMessage(const QDBusMessage &message, const QDBusConnection &connection) override
    {
        const QString iface = message.interface();
        const QString member = message.member();

        if (iface == QLatin1String(kIntrospectIface) && member == QLatin1String("Introspect")) {
            connection.send(message.createReply(QString::fromUtf8(kIntrospectionXml)));
            return true;
        }

        if (iface == QLatin1String(kPropsIface)) {
            if (member == QLatin1String("Get") && message.arguments().size() == 2) {
                const QString reqIface = message.arguments().at(0).toString();
                const QString propName = message.arguments().at(1).toString();
                QVariantMap props = propsForInterface(reqIface);
                if (!props.contains(propName)) {
                    connection.send(message.createErrorReply(
                        QDBusError::InvalidArgs,
                        QStringLiteral("Unknown property %1.%2").arg(reqIface, propName)));
                    return true;
                }
                connection.send(message.createReply(QVariant::fromValue(QDBusVariant(props.value(propName)))));
                return true;
            }
            if (member == QLatin1String("GetAll") && message.arguments().size() == 1) {
                const QString reqIface = message.arguments().at(0).toString();
                connection.send(message.createReply(propsForInterface(reqIface)));
                return true;
            }
            if (member == QLatin1String("Set") && message.arguments().size() == 3) {
                const QString reqIface = message.arguments().at(0).toString();
                const QString propName = message.arguments().at(1).toString();
                const QVariant val = message.arguments().at(2).value<QDBusVariant>().variant();
                if (reqIface == QLatin1String(kPlayerIface)) {
                    if (propName == QLatin1String("Volume")) {
                        emit m_owner->volumeRequested(qBound(0.0, val.toDouble(), 1.0));
                        connection.send(message.createReply());
                        return true;
                    }
                    if (propName == QLatin1String("Rate")) {
                        emit m_owner->rateRequested(qBound(0.25, val.toDouble(), 4.0));
                        connection.send(message.createReply());
                        return true;
                    }
                    if (propName == QLatin1String("LoopStatus")) {
                        emit m_owner->loopStatusRequested(val.toString());
                        connection.send(message.createReply());
                        return true;
                    }
                    if (propName == QLatin1String("Shuffle")) {
                        emit m_owner->shuffleRequested(val.toBool());
                        connection.send(message.createReply());
                        return true;
                    }
                }
                connection.send(message.createErrorReply(
                    QDBusError::InvalidArgs,
                    QStringLiteral("Property %1.%2 is not writable").arg(reqIface, propName)));
                return true;
            }
            return false;
        }

        if (iface == QLatin1String(kRootIface)) {
            if (member == QLatin1String("Raise")) {
                emit m_owner->raiseRequested();
                connection.send(message.createReply());
                return true;
            }
            if (member == QLatin1String("Quit")) {
                emit m_owner->quitRequested();
                connection.send(message.createReply());
                return true;
            }
            return false;
        }

        if (iface == QLatin1String(kPlayerIface)) {
            if (member == QLatin1String("Play")) {
                emit m_owner->playRequested();
            } else if (member == QLatin1String("Pause")) {
                emit m_owner->pauseRequested();
            } else if (member == QLatin1String("PlayPause")) {
                emit m_owner->playPauseRequested();
            } else if (member == QLatin1String("Stop")) {
                emit m_owner->stopRequested();
            } else if (member == QLatin1String("Next")) {
                emit m_owner->nextRequested();
            } else if (member == QLatin1String("Previous")) {
                emit m_owner->previousRequested();
            } else if (member == QLatin1String("Seek") && message.arguments().size() == 1) {
                const qlonglong offsetUsec = message.arguments().at(0).toLongLong();
                emit m_owner->seekRequested(double(offsetUsec) / 1000000.0);
            } else if (member == QLatin1String("SetPosition") && message.arguments().size() == 2) {
                const qlonglong posUsec = message.arguments().at(1).toLongLong();
                emit m_owner->setPositionRequested(double(posUsec) / 1000000.0);
            } else if (member == QLatin1String("OpenUri") && message.arguments().size() == 1) {
                emit m_owner->openUriRequested(message.arguments().at(0).toString());
            } else {
                return false;
            }
            connection.send(message.createReply());
            return true;
        }

        return false;
    }

private:
    QVariantMap propsForInterface(const QString &iface) const
    {
        if (iface == QLatin1String(kRootIface))
            return m_owner->rootProperties();
        if (iface == QLatin1String(kPlayerIface))
            return m_owner->playerProperties();
        return {};
    }

    MprisPlayer *m_owner;
};

MprisPlayer::MprisPlayer(QObject *parent)
    : QObject(parent)
{
}

MprisPlayer::~MprisPlayer()
{
    unregisterService();
}

void MprisPlayer::setEnabled(bool enabled)
{
    if (m_enabled == enabled)
        return;
    m_enabled = enabled;
    if (m_enabled)
        registerService();
    else
        unregisterService();
    emit enabledChanged();
}

void MprisPlayer::setServiceSuffix(const QString &suffix)
{
    if (m_serviceSuffix == suffix)
        return;
    m_serviceSuffix = suffix;
    emit serviceSuffixChanged();
    if (m_enabled) {
        unregisterService();
        registerService();
    }
}

void MprisPlayer::setIdentity(const QString &identity)
{
    if (m_identity == identity)
        return;
    m_identity = identity;
    emit identityChanged();
    queuePropertyChange(QString::fromLatin1(kRootIface), QStringLiteral("Identity"));
}

void MprisPlayer::setDesktopEntry(const QString &entry)
{
    if (m_desktopEntry == entry)
        return;
    m_desktopEntry = entry;
    emit desktopEntryChanged();
    queuePropertyChange(QString::fromLatin1(kRootIface), QStringLiteral("DesktopEntry"));
}

void MprisPlayer::setPlaybackStatus(const QString &status)
{
    if (m_playbackStatus == status)
        return;
    m_playbackStatus = status;
    emit playbackStatusChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("PlaybackStatus"));
}

void MprisPlayer::setTitle(const QString &title)
{
    if (m_title == title)
        return;
    m_title = title;
    emit titleChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("Metadata"));
}

void MprisPlayer::setArtUrl(const QString &artUrl)
{
    if (m_artUrl == artUrl)
        return;
    m_artUrl = artUrl;
    emit artUrlChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("Metadata"));
}

void MprisPlayer::setUrl(const QString &url)
{
    if (m_url == url)
        return;
    m_url = url;
    emit urlChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("Metadata"));
}

void MprisPlayer::setLength(double length)
{
    if (qFuzzyCompare(m_length, length))
        return;
    m_length = length;
    emit lengthChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("Metadata"));
}

void MprisPlayer::setPosition(double position)
{
    if (qFuzzyCompare(m_position, position))
        return;
    m_position = position;
    emit positionChanged();
}

void MprisPlayer::setEngine(QObject *engine)
{
    if (m_engine == engine)
        return;
    m_engine = engine;
    emit engineChanged();
}

void MprisPlayer::setVolume(double volume)
{
    const double clamped = qBound(0.0, volume, 1.0);
    if (qFuzzyCompare(m_volume, clamped))
        return;
    m_volume = clamped;
    emit volumeChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("Volume"));
}

void MprisPlayer::setRate(double rate)
{
    const double clamped = qBound(0.25, rate, 4.0);
    if (qFuzzyCompare(m_rate, clamped))
        return;
    m_rate = clamped;
    emit rateChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("Rate"));
}

void MprisPlayer::setLoopStatus(const QString &status)
{
    if (m_loopStatus == status)
        return;
    m_loopStatus = status;
    emit loopStatusChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("LoopStatus"));
}

void MprisPlayer::setShuffle(bool shuffle)
{
    if (m_shuffle == shuffle)
        return;
    m_shuffle = shuffle;
    emit shuffleChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("Shuffle"));
}

void MprisPlayer::setCanGoNext(bool can)
{
    if (m_canGoNext == can)
        return;
    m_canGoNext = can;
    emit canGoNextChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("CanGoNext"));
}

void MprisPlayer::setCanGoPrevious(bool can)
{
    if (m_canGoPrevious == can)
        return;
    m_canGoPrevious = can;
    emit canGoPreviousChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("CanGoPrevious"));
}

void MprisPlayer::setCanSeek(bool can)
{
    if (m_canSeek == can)
        return;
    m_canSeek = can;
    emit canSeekChanged();
    queuePropertyChange(QString::fromLatin1(kPlayerIface), QStringLiteral("CanSeek"));
}

void MprisPlayer::emitSeeked(double positionSeconds)
{
    if (!m_registered || m_connectionName.isEmpty())
        return;
    QDBusConnection conn(m_connectionName);
    QDBusMessage sig = QDBusMessage::createSignal(
        QString::fromLatin1(kObjectPath),
        QString::fromLatin1(kPlayerIface),
        QStringLiteral("Seeked"));
    sig << static_cast<qlonglong>(std::llround(qMax(0.0, positionSeconds) * 1000000.0));
    conn.send(sig);
}

void MprisPlayer::registerService()
{
    if (m_registered)
        return;
    const QString suffix = m_serviceSuffix.isEmpty() ? QStringLiteral("ii-video") : m_serviceSuffix;
    m_connectionName = QStringLiteral("ii-mpris-%1").arg(++g_connCounter);
    m_serviceName = QStringLiteral("org.mpris.MediaPlayer2.") + suffix;

    QDBusConnection conn = QDBusConnection::connectToBus(QDBusConnection::SessionBus, m_connectionName);
    if (!conn.isConnected()) {
        qWarning("MpvPlayer: MprisPlayer failed to connect to session bus");
        QDBusConnection::disconnectFromBus(m_connectionName);
        m_connectionName.clear();
        return;
    }

    if (!m_dbusObject)
        m_dbusObject = new MprisDBusObject(this);
    conn.registerVirtualObject(QString::fromLatin1(kObjectPath), m_dbusObject, QDBusConnection::SingleNode);
    if (!conn.registerService(m_serviceName)) {
        qWarning("MpvPlayer: MprisPlayer failed to register service %s", qUtf8Printable(m_serviceName));
        conn.unregisterObject(QString::fromLatin1(kObjectPath));
        QDBusConnection::disconnectFromBus(m_connectionName);
        m_connectionName.clear();
        return;
    }
    m_registered = true;
}

void MprisPlayer::unregisterService()
{
    if (!m_connectionName.isEmpty()) {
        QDBusConnection conn(m_connectionName);
        if (conn.isConnected()) {
            conn.unregisterService(m_serviceName);
            conn.unregisterObject(QString::fromLatin1(kObjectPath));
        }
        QDBusConnection::disconnectFromBus(m_connectionName);
        m_connectionName.clear();
    }
    m_registered = false;
    delete m_dbusObject;
    m_dbusObject = nullptr;
    m_dirtyRootProps.clear();
    m_dirtyPlayerProps.clear();
    m_flushQueued = false;
}

void MprisPlayer::queuePropertyChange(const QString &iface, const QString &name)
{
    if (!m_registered)
        return;
    if (iface == QLatin1String(kRootIface))
        m_dirtyRootProps.insert(name);
    else if (iface == QLatin1String(kPlayerIface))
        m_dirtyPlayerProps.insert(name);
    if (m_flushQueued)
        return;
    m_flushQueued = true;
    QMetaObject::invokeMethod(this, [this]() {
        flushPropertyChanges();
    }, Qt::QueuedConnection);
}

void MprisPlayer::flushPropertyChanges()
{
    m_flushQueued = false;
    if (!m_registered || m_connectionName.isEmpty()) {
        m_dirtyRootProps.clear();
        m_dirtyPlayerProps.clear();
        return;
    }
    QDBusConnection conn(m_connectionName);

    auto emitChanged = [&](const char *iface, const QSet<QString> &dirty, const QVariantMap &all) {
        if (dirty.isEmpty())
            return;
        QVariantMap changed;
        for (const QString &key : dirty) {
            if (all.contains(key))
                changed.insert(key, all.value(key));
        }
        if (changed.isEmpty())
            return;
        QDBusMessage sig = QDBusMessage::createSignal(
            QString::fromLatin1(kObjectPath),
            QString::fromLatin1(kPropsIface),
            QStringLiteral("PropertiesChanged"));
        sig << QString::fromLatin1(iface) << changed << QStringList();
        conn.send(sig);
    };

    if (!m_dirtyRootProps.isEmpty()) {
        emitChanged(kRootIface, m_dirtyRootProps, rootProperties());
        m_dirtyRootProps.clear();
    }
    if (!m_dirtyPlayerProps.isEmpty()) {
        emitChanged(kPlayerIface, m_dirtyPlayerProps, playerProperties());
        m_dirtyPlayerProps.clear();
    }
}

qint64 MprisPlayer::currentPositionUsec() const
{
    double pos = m_position;
    if (m_engine) {
        const QVariant v = m_engine->property("position");
        if (v.isValid())
            pos = v.toDouble();
    }
    return static_cast<qlonglong>(std::llround(qMax(0.0, pos) * 1000000.0));
}

QVariantMap MprisPlayer::metadataMap() const
{
    QVariantMap meta;
    meta.insert(QStringLiteral("mpris:trackid"),
                QVariant::fromValue(QDBusObjectPath(QString::fromLatin1(kTrackIdPath))));
    if (m_length > 0.0)
        meta.insert(QStringLiteral("mpris:length"),
                    static_cast<qlonglong>(std::llround(m_length * 1000000.0)));
    if (!m_title.isEmpty())
        meta.insert(QStringLiteral("xesam:title"), m_title);
    if (!m_artUrl.isEmpty())
        meta.insert(QStringLiteral("mpris:artUrl"), m_artUrl);
    if (!m_url.isEmpty())
        meta.insert(QStringLiteral("xesam:url"), sanitizeUrl(m_url));
    return meta;
}

QVariantMap MprisPlayer::rootProperties() const
{
    return {
        {QStringLiteral("CanQuit"), true},
        {QStringLiteral("CanRaise"), true},
        {QStringLiteral("HasTrackList"), false},
        {QStringLiteral("Identity"), m_identity},
        {QStringLiteral("DesktopEntry"), m_desktopEntry},
        {QStringLiteral("SupportedUriSchemes"), QStringList{
            QStringLiteral("file"), QStringLiteral("http"), QStringLiteral("https")
        }},
        {QStringLiteral("SupportedMimeTypes"), QStringList{
            QStringLiteral("video/mp4"), QStringLiteral("video/x-matroska"),
            QStringLiteral("video/webm"), QStringLiteral("video/quicktime"),
            QStringLiteral("video/x-msvideo"), QStringLiteral("audio/mpeg"),
            QStringLiteral("audio/flac"), QStringLiteral("audio/ogg"),
        }},
    };
}

QVariantMap MprisPlayer::playerProperties() const
{
    return {
        {QStringLiteral("PlaybackStatus"), m_playbackStatus},
        {QStringLiteral("LoopStatus"), m_loopStatus},
        {QStringLiteral("Rate"), m_rate},
        {QStringLiteral("Shuffle"), m_shuffle},
        {QStringLiteral("Metadata"), metadataMap()},
        {QStringLiteral("Volume"), m_volume},
        {QStringLiteral("Position"), currentPositionUsec()},
        {QStringLiteral("MinimumRate"), 0.25},
        {QStringLiteral("MaximumRate"), 4.0},
        {QStringLiteral("CanGoNext"), m_canGoNext},
        {QStringLiteral("CanGoPrevious"), m_canGoPrevious},
        {QStringLiteral("CanPlay"), true},
        {QStringLiteral("CanPause"), true},
        {QStringLiteral("CanSeek"), m_canSeek},
        {QStringLiteral("CanControl"), true},
    };
}
