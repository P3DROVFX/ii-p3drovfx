#include "idleguard.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusReply>

IdleGuard::IdleGuard(QObject *parent)
    : QObject(parent)
{
}

IdleGuard::~IdleGuard()
{
    release();
}

void IdleGuard::setActive(bool active)
{
    if (m_active == active)
        return;
    m_active = active;
    emit activeChanged();
    if (m_active)
        acquire();
    else
        release();
}

void IdleGuard::setReason(const QString &reason)
{
    if (m_reason == reason)
        return;
    m_reason = reason;
    emit reasonChanged();
}

void IdleGuard::setState(bool held, const QString &method)
{
    if (m_held != held) {
        m_held = held;
        emit heldChanged();
    }
    if (m_method != method) {
        m_method = method;
        emit methodChanged();
    }
}

void IdleGuard::acquire()
{
    const quint64 gen = ++m_generation;
    Q_UNUSED(gen);
    tryScreenSaver();
}

void IdleGuard::tryScreenSaver()
{
    const quint64 gen = m_generation;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected()) {
        tryLogind();
        return;
    }

    QDBusMessage call = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.ScreenSaver"),
        QStringLiteral("/org/freedesktop/ScreenSaver"),
        QStringLiteral("org.freedesktop.ScreenSaver"),
        QStringLiteral("Inhibit"));
    call << QStringLiteral("ii Video") << m_reason;

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, gen]() {
        watcher->deleteLater();
        QDBusReply<quint32> reply = *watcher;
        if (!reply.isValid()) {
            if (gen == m_generation && m_active)
                tryLogind();
            return;
        }
        const quint32 cookie = reply.value();
        if (gen != m_generation || !m_active) {
            // Release stale cookie immediately.
            QDBusMessage uninhibit = QDBusMessage::createMethodCall(
                QStringLiteral("org.freedesktop.ScreenSaver"),
                QStringLiteral("/org/freedesktop/ScreenSaver"),
                QStringLiteral("org.freedesktop.ScreenSaver"),
                QStringLiteral("UnInhibit"));
            uninhibit << cookie;
            QDBusConnection::sessionBus().asyncCall(uninhibit);
            return;
        }
        m_cookie = cookie;
        setState(true, QStringLiteral("screensaver"));
    });
}

void IdleGuard::tryLogind()
{
    const quint64 gen = m_generation;
    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        setState(false, QString());
        return;
    }

    QDBusMessage call = QDBusMessage::createMethodCall(
        QStringLiteral("org.freedesktop.login1"),
        QStringLiteral("/org/freedesktop/login1"),
        QStringLiteral("org.freedesktop.login1.Manager"),
        QStringLiteral("Inhibit"));
    call << QStringLiteral("idle")
         << QStringLiteral("ii Video")
         << m_reason
         << QStringLiteral("block");

    auto *watcher = new QDBusPendingCallWatcher(bus.asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, watcher, gen]() {
        watcher->deleteLater();
        QDBusReply<QDBusUnixFileDescriptor> reply = *watcher;
        if (!reply.isValid()) {
            if (gen == m_generation)
                setState(false, QString());
            return;
        }
        if (gen != m_generation || !m_active)
            return;
        m_logindFd = reply.value();
        setState(true, QStringLiteral("logind"));
    });
}

void IdleGuard::release()
{
    ++m_generation;
    if (m_cookie != 0) {
        const quint32 cookie = m_cookie;
        m_cookie = 0;
        QDBusMessage uninhibit = QDBusMessage::createMethodCall(
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("/org/freedesktop/ScreenSaver"),
            QStringLiteral("org.freedesktop.ScreenSaver"),
            QStringLiteral("UnInhibit"));
        uninhibit << cookie;
        QDBusConnection::sessionBus().asyncCall(uninhibit);
    }
    m_logindFd = QDBusUnixFileDescriptor();
    setState(false, QString());
}
