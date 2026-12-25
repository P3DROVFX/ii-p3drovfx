#pragma once

#include <QDBusUnixFileDescriptor>
#include <QObject>
#include <QtQml/qqmlregistration.h>

class IdleGuard : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString reason READ reason WRITE setReason NOTIFY reasonChanged)
    Q_PROPERTY(bool held READ held NOTIFY heldChanged)
    Q_PROPERTY(QString method READ method NOTIFY methodChanged)

public:
    explicit IdleGuard(QObject *parent = nullptr);
    ~IdleGuard() override;

    bool active() const { return m_active; }
    void setActive(bool active);

    QString reason() const { return m_reason; }
    void setReason(const QString &reason);

    bool held() const { return m_held; }
    QString method() const { return m_method; }

signals:
    void activeChanged();
    void reasonChanged();
    void heldChanged();
    void methodChanged();

private:
    void acquire();
    void tryScreenSaver();
    void tryLogind();
    void release();
    void setState(bool held, const QString &method);

    bool m_active = false;
    QString m_reason = QStringLiteral("Video playback");
    bool m_held = false;
    QString m_method;
    quint32 m_cookie = 0;
    QDBusUnixFileDescriptor m_logindFd;
    quint64 m_generation = 0;
};
