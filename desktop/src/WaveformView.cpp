#include "WaveformView.h"

#include <QSGFlatColorMaterial>
#include <QSGGeometryNode>
#include <QtEndian>
#include <QtQml/qqml.h>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <limits>

namespace {
constexpr qsizetype HeaderBytes = 6;
constexpr qsizetype PairBytes = 2 * sizeof(float);
constexpr quint64 MaxFrameBytes = HeaderBytes + PairBytes * std::numeric_limits<quint16>::max();
static_assert(sizeof(float) == sizeof(quint32) && std::numeric_limits<float>::is_iec559);

class WaveLines : public QSGGeometryNode {
public:
    WaveLines()
    {
        auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_Point2D(), 0);
        geometry->setDrawingMode(QSGGeometry::DrawLines);
        geometry->setVertexDataPattern(QSGGeometry::DynamicPattern);
        setGeometry(geometry);
        setMaterial(new QSGFlatColorMaterial);
        setFlags(OwnsGeometry | OwnsMaterial);
    }

    void draw(const QVector<float> &values, const QColor &color, qreal width, qreal height)
    {
        auto *vertices = geometry();
        if (vertices->vertexCount() != values.size())
            vertices->allocate(int(values.size()));
        auto *points = vertices->vertexDataAsPoint2D();
        const auto size = values.size();
        for (qsizetype i = 0; i < size; i += 2) {
            const float x = float((i + 1) * width / size);
            points[i].set(x, y(values.at(i), height));
            points[i + 1].set(x, y(values.at(i + 1), height));
        }
        vertices->markVertexDataDirty();
        markDirty(DirtyGeometry);
        auto *fill = static_cast<QSGFlatColorMaterial *>(material());
        if (fill->color() != color) {
            fill->setColor(color);
            markDirty(DirtyMaterial);
        }
    }

private:
    static float y(float sample, qreal height)
    {
        return float((1.0f - std::clamp(sample, -1.0f, 1.0f)) * height * 0.5);
    }
};
}

std::optional<WaveformFrame> WaveformFrame::decode(QByteArrayView bytes)
{
    if (bytes.size() < HeaderBytes || bytes[3] != 0 || (bytes[2] != 0 && bytes[2] != 1))
        return std::nullopt;
    const auto pairs = qFromLittleEndian<quint16>(bytes.data() + 4);
    if (pairs == 0 || bytes.size() != HeaderBytes + pairs * PairBytes)
        return std::nullopt;
    WaveformFrame frame{qFromLittleEndian<quint16>(bytes.data()), quint8(bytes[2]), {}};
    frame.extrema.resize(2 * pairs);
    for (qsizetype i = 0; i < frame.extrema.size(); ++i) {
        const quint32 bits = qFromLittleEndian<quint32>(bytes.data() + HeaderBytes + i * sizeof(float));
        float sample;
        std::memcpy(&sample, &bits, sizeof(sample));
        if (!std::isfinite(sample) || ((i % 2) && sample < frame.extrema.at(i - 1)))
            return std::nullopt;
        frame.extrema[i] = sample;
    }
    return frame;
}

WaveformStream::WaveformStream(const QUrl &baseUrl, QObject *parent) : QObject(parent), m_url(baseUrl)
{
    m_url.setScheme(m_url.scheme() == QStringLiteral("https") ? QStringLiteral("wss") : QStringLiteral("ws"));
    m_url.setPath(QStringLiteral("/api/ws/viz"));
    m_socket.setMaxAllowedIncomingFrameSize(MaxFrameBytes);
    m_socket.setMaxAllowedIncomingMessageSize(MaxFrameBytes);
    m_retry.setInterval(2000);
    m_retry.setSingleShot(true);
    connect(&m_retry, &QTimer::timeout, this, &WaveformStream::open);
    connect(&m_socket, &QWebSocket::errorOccurred, this, &WaveformStream::reconnect);
    connect(&m_socket, &QWebSocket::disconnected, this, [this] {
        for (WaveformView *view : m_views)
            view->clear();
        reconnect();
    });
    connect(&m_socket, &QWebSocket::binaryMessageReceived, this, [this](const QByteArray &bytes) {
        if (const auto frame = WaveformFrame::decode(bytes))
            for (WaveformView *view : m_views)
                if (view->sourceIndex() == frame->sourceIndex)
                    view->receive(*frame);
    });
}

WaveformStream::~WaveformStream()
{
    disconnect(&m_socket, nullptr, this, nullptr);
}

void WaveformStream::subscribe(WaveformView *view)
{
    const bool first = m_views.isEmpty();
    m_views.insert(view);
    if (first)
        open();
}

void WaveformStream::unsubscribe(WaveformView *view)
{
    m_views.remove(view);
    if (m_views.isEmpty()) {
        m_retry.stop();
        m_socket.abort();
    }
}

void WaveformStream::open()
{
    if (!m_views.isEmpty() && m_socket.state() == QAbstractSocket::UnconnectedState)
        m_socket.open(m_url);
}

void WaveformStream::reconnect()
{
    if (!m_views.isEmpty() && !m_retry.isActive())
        m_retry.start();
}

WaveformView::WaveformView(QQuickItem *parent) : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(this, &QQuickItem::visibleChanged, this, &WaveformView::syncSubscription);
    connect(this, &QQuickItem::windowChanged, this, &WaveformView::syncSubscription);
}

WaveformView::~WaveformView()
{
    if (m_subscribed && m_stream)
        m_stream->unsubscribe(this);
}

void WaveformView::setSourceId(const QString &id)
{
    if (id == m_sourceId)
        return;
    unsubscribe();
    m_sourceId = id;
    syncSubscription();
    emit sourceIdChanged();
}

void WaveformView::setSourceIndex(int index)
{
    if (index == m_sourceIndex)
        return;
    unsubscribe();
    m_sourceIndex = index;
    syncSubscription();
    emit sourceIndexChanged();
}

void WaveformView::setPreColor(const QColor &color)
{
    if (color == m_preColor)
        return;
    m_preColor = color;
    update();
    emit preColorChanged();
}

void WaveformView::setPostColor(const QColor &color)
{
    if (color == m_postColor)
        return;
    m_postColor = color;
    update();
    emit postColorChanged();
}

void WaveformView::setStream(WaveformStream *stream)
{
    if (stream == m_stream)
        return;
    unsubscribe();
    m_stream = stream;
    syncSubscription();
    emit streamChanged();
}

void WaveformView::syncSubscription()
{
    const bool wanted = m_stream && window() && isVisible() && !m_sourceId.isEmpty() && m_sourceIndex >= 0;
    if (!wanted) {
        unsubscribe();
    } else if (!m_subscribed) {
        m_subscribed = true;
        m_stream->subscribe(this);
    }
}

void WaveformView::unsubscribe()
{
    if (!m_subscribed)
        return;
    m_subscribed = false;
    if (m_stream)
        m_stream->unsubscribe(this);
    clear();
}

void WaveformView::clear()
{
    for (auto &values : m_extrema)
        values.clear();
    update();
}

void WaveformView::receive(const WaveformFrame &frame)
{
    m_extrema[frame.tap] = frame.extrema;
    update();
}

void WaveformView::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() != oldGeometry.size())
        update();
}

QSGNode *WaveformView::updatePaintNode(QSGNode *root, UpdatePaintNodeData *)
{
    if (!root) {
        root = new QSGNode;
        root->appendChildNode(new WaveLines);
        root->appendChildNode(new WaveLines);
    }
    static_cast<WaveLines *>(root->firstChild())->draw(m_extrema[0], m_preColor, width(), height());
    static_cast<WaveLines *>(root->lastChild())->draw(m_extrema[1], m_postColor, width(), height());
    return root;
}

void registerWaveformTypes()
{
    qmlRegisterType<WaveformView>("SCMixer.Viz", 1, 0, "WaveformView");
    qmlRegisterUncreatableType<WaveformStream>("SCMixer.Viz", 1, 0, "WaveformStream",
                                            QStringLiteral("Fourni par SCMixer"));
}
