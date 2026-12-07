#pragma once

#include <QPointer>
#include <QQuickItem>
#include <QString>
#include <qqmlregistration.h>

class SandTransitionItem : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QQuickItem *fromSource READ fromSource WRITE setFromSource NOTIFY fromSourceChanged)
    Q_PROPERTY(QQuickItem *toSource READ toSource WRITE setToSource NOTIFY toSourceChanged)
    Q_PROPERTY(qreal progress READ progress WRITE setProgress NOTIFY progressChanged)
    Q_PROPERTY(int style READ style WRITE setStyle NOTIFY styleChanged)
    Q_PROPERTY(QString quality READ quality WRITE setQuality NOTIFY qualityChanged)

public:
    explicit SandTransitionItem(QQuickItem *parent = nullptr);
    ~SandTransitionItem() override = default;

    QQuickItem *fromSource() const { return m_fromSource.data(); }
    void setFromSource(QQuickItem *item);

    QQuickItem *toSource() const { return m_toSource.data(); }
    void setToSource(QQuickItem *item);

    qreal progress() const { return m_progress; }
    void setProgress(qreal value);

    int style() const { return m_style; }
    void setStyle(int value);

    QString quality() const { return m_quality; }
    void setQuality(const QString &value);

signals:
    void fromSourceChanged();
    void toSourceChanged();
    void progressChanged();
    void styleChanged();
    void qualityChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;

private:
    QSize resolveGridSize() const;

    QPointer<QQuickItem> m_fromSource;
    QPointer<QQuickItem> m_toSource;
    qreal m_progress = 0.0;
    int m_style = 14; // sand-tornado default
    QString m_quality = QStringLiteral("auto");
};
