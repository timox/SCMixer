#pragma once

#include <QByteArrayView>
#include <QColor>
#include <QPointer>
#include <QQuickItem>
#include <QSet>
#include <QTimer>
#include <QVector>
#include <QWebSocket>
#include <array>
#include <optional>

class WaveformView;

struct WaveformFrame {
    quint16 sourceIndex;
    quint8 tap;
    QVector<float> extrema;

    static std::optional<WaveformFrame> decode(QByteArrayView bytes);
};

class WaveformStream : public QObject {
    Q_OBJECT

public:
    explicit WaveformStream(const QUrl &baseUrl, QObject *parent = nullptr);
    ~WaveformStream() override;

private:
    friend class WaveformView;
    void subscribe(WaveformView *view);
    void unsubscribe(WaveformView *view);
    void open();
    void reconnect();

    QUrl m_url;
    QSet<WaveformView *> m_views;
    QTimer m_retry;
    QWebSocket m_socket;
};

class WaveformView : public QQuickItem {
    Q_OBJECT
    Q_PROPERTY(QString sourceId READ sourceId WRITE setSourceId NOTIFY sourceIdChanged)
    Q_PROPERTY(int sourceIndex READ sourceIndex WRITE setSourceIndex NOTIFY sourceIndexChanged)
    Q_PROPERTY(QColor preColor READ preColor WRITE setPreColor NOTIFY preColorChanged)
    Q_PROPERTY(QColor postColor READ postColor WRITE setPostColor NOTIFY postColorChanged)
    Q_PROPERTY(WaveformStream *stream READ stream WRITE setStream NOTIFY streamChanged)

public:
    explicit WaveformView(QQuickItem *parent = nullptr);
    ~WaveformView() override;

    QString sourceId() const { return m_sourceId; }
    int sourceIndex() const { return m_sourceIndex; }
    QColor preColor() const { return m_preColor; }
    QColor postColor() const { return m_postColor; }
    WaveformStream *stream() const { return m_stream; }

    void setSourceId(const QString &id);
    void setSourceIndex(int index);
    void setPreColor(const QColor &color);
    void setPostColor(const QColor &color);
    void setStream(WaveformStream *stream);

signals:
    void sourceIdChanged();
    void sourceIndexChanged();
    void preColorChanged();
    void postColorChanged();
    void streamChanged();

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) override;

private:
    friend class WaveformStream;
    void syncSubscription();
    void unsubscribe();
    void clear();
    void receive(const WaveformFrame &frame);

    QString m_sourceId;
    int m_sourceIndex = -1;
    QColor m_preColor = Qt::gray;
    QColor m_postColor = Qt::cyan;
    QPointer<WaveformStream> m_stream;
    bool m_subscribed = false;
    std::array<QVector<float>, 2> m_extrema;
};

void registerWaveformTypes();
