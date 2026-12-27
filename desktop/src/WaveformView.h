#pragma once

#include <QByteArrayView>
#include <QColor>
#include <QElapsedTimer>
#include <QPointer>
#include <QQuickItem>
#include <QSet>
#include <QVector>
#include <QWebSocket>
#include <array>
#include <optional>

class WaveformView;

struct WaveformFrame
{
    quint16 sourceIndex;
    quint8 tap;
    QVector<float> extrema;

    static std::optional<WaveformFrame> decode(QByteArrayView bytes);
};

class WaveformStream : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool connected READ isConnected NOTIFY statusChanged)
    Q_PROPERTY(bool canOpen READ canOpen NOTIFY statusChanged)
    Q_PROPERTY(QString error READ error NOTIFY statusChanged)

public:
    explicit WaveformStream(const QUrl &baseUrl, QObject *parent = nullptr);
    ~WaveformStream() override;
    bool isConnected() const { return m_socket.state() == QAbstractSocket::ConnectedState && m_error.isEmpty(); }
    bool canOpen() const { return !m_views.isEmpty() && m_socket.state() == QAbstractSocket::UnconnectedState; }
    QString error() const { return m_error; }
    Q_INVOKABLE void open();

signals:
    void statusChanged();

private:
    friend class WaveformView;
    void subscribe(WaveformView *view);
    void unsubscribe(WaveformView *view);
    void connectionLost(const QString &message);

    QUrl m_url;
    QSet<WaveformView *> m_views;
    QString m_error;
    QWebSocket m_socket;
};

class WaveformView : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(QString sourceId READ sourceId WRITE setSourceId NOTIFY sourceIdChanged)
    Q_PROPERTY(int sourceIndex READ sourceIndex WRITE setSourceIndex NOTIFY sourceIndexChanged)
    Q_PROPERTY(QColor preColor READ preColor WRITE setPreColor NOTIFY preColorChanged)
    Q_PROPERTY(QColor postColor READ postColor WRITE setPostColor NOTIFY postColorChanged)
    Q_PROPERTY(qreal preStroke MEMBER m_preStroke NOTIFY strokeChanged)
    Q_PROPERTY(qreal postStroke MEMBER m_postStroke NOTIFY strokeChanged)
    Q_PROPERTY(WaveformStream *stream READ stream WRITE setStream NOTIFY streamChanged)
    Q_PROPERTY(bool frozen READ frozen WRITE setFrozen NOTIFY frozenChanged)
    Q_PROPERTY(bool hasFrame READ hasFrame NOTIFY hasFrameChanged)
    Q_PROPERTY(int displayInterval MEMBER m_displayInterval)

public:
    explicit WaveformView(QQuickItem *parent = nullptr);
    ~WaveformView() override;

    QString sourceId() const { return m_sourceId; }
    int sourceIndex() const { return m_sourceIndex; }
    QColor preColor() const { return m_preColor; }
    QColor postColor() const { return m_postColor; }
    WaveformStream *stream() const { return m_stream; }
    bool frozen() const { return m_frozen; }
    bool hasFrame() const { return !m_extrema[0].isEmpty(); }
    void setFrozen(bool frozen);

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
    void strokeChanged();
    void streamChanged();
    void frozenChanged();
    void hasFrameChanged();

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
    qreal m_preStroke = 3.0;
    qreal m_postStroke = 2.0;
    QPointer<WaveformStream> m_stream;
    bool m_subscribed = false;
    std::array<QVector<float>, 2> m_extrema;
    std::array<QVector<float>, 2> m_pending;
    QElapsedTimer m_lastDisplay;
    int m_displayInterval = 250;
    bool m_frozen = false;
};

void registerWaveformTypes();
