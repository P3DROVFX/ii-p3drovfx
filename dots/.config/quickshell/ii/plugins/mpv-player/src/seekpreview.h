#pragma once

#include <QImage>
#include <QQuickItem>
#include <QTimer>
#include <QtQml/qqmlregistration.h>

#include <atomic>
#include <condition_variable>
#include <list>
#include <mutex>
#include <thread>
#include <unordered_map>

struct mpv_handle;

class SeekPreview : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(double time READ time WRITE setTime NOTIFY timeChanged)
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(double radius READ radius WRITE setRadius NOTIFY radiusChanged)
    Q_PROPERTY(double aspect READ aspect NOTIFY aspectChanged)
    Q_PROPERTY(bool ready READ ready NOTIFY readyChanged)
    Q_PROPERTY(bool hasFrame READ hasFrame NOTIFY hasFrameChanged)

public:
    explicit SeekPreview(QQuickItem *parent = nullptr);
    ~SeekPreview() override;

    QString source() const { return m_source; }
    void setSource(const QString &source);

    double time() const { return m_time; }
    void setTime(double time);

    bool active() const { return m_active; }
    void setActive(bool active);

    double radius() const { return m_radius; }
    void setRadius(double radius);

    double aspect() const { return m_aspect; }
    bool ready() const { return m_ready; }
    bool hasFrame() const { return m_hasFrame; }

signals:
    void sourceChanged();
    void timeChanged();
    void activeChanged();
    void radiusChanged();
    void aspectChanged();
    void readyChanged();
    void hasFrameChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;

private:
    void scheduleRelease();
    void releaseWorkerAndCache();
    void ensureWorker();
    void requestDecode();
    void workerLoop();
    void applyFrame(const QImage &img, double aspect, quint64 gen);
    void wakeMpv();

    struct CacheEntry {
        qint64 keyMs;
        QImage image;
        double aspect;
    };

    QString m_source;
    double m_time = 0.0;
    bool m_active = false;
    double m_radius = 0.0;
    double m_aspect = 16.0 / 9.0;
    bool m_ready = false;
    bool m_hasFrame = false;

    QImage m_currentImage;
    bool m_imageDirty = false;
    QTimer m_releaseTimer;

    // Shared with worker thread
    std::mutex m_mutex;
    std::condition_variable m_cv;
    std::thread m_worker;
    bool m_workerRunning = false;
    bool m_stopRequested = false;
    bool m_hasRequest = false;
    QString m_reqSource;
    double m_reqTime = 0.0;
    int m_reqWidth = 320;
    int m_reqHeight = 180;
    double m_reqRadius = 0.0;
    quint64 m_generation = 0;

    // Guarded by m_mpvMutex so wakeMpv() never touches a destroyed handle.
    std::mutex m_mpvMutex;
    mpv_handle *m_activeMpv = nullptr;
    std::atomic<bool> m_renderUpdatePending{false};

    // Accessed only on worker thread except when stopped/cleared.
    std::list<CacheEntry> m_lru;
    std::unordered_map<qint64, std::list<CacheEntry>::iterator> m_lruMap;
    QString m_cacheSource;
};
