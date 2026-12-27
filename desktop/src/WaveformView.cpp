#include "SpectrumHistory.h"
#include "WaveformView.h"

#include <QPainter>
#include <QQuickWindow>
#include <QSGFlatColorMaterial>
#include <QSGGeometryNode>
#include <QSGRenderNode>
#include <QSGRendererInterface>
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

class WaveLines : public QSGGeometryNode
{
public:
    WaveLines()
    {
        auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_Point2D(), 0);
        geometry->setDrawingMode(QSGGeometry::DrawTriangles);
        geometry->setVertexDataPattern(QSGGeometry::DynamicPattern);
        setGeometry(geometry);
        setMaterial(new QSGFlatColorMaterial);
        setFlags(OwnsGeometry | OwnsMaterial);
    }

    void draw(const QVector<float> &values, const QColor &color, qreal width, qreal height, qreal thickness,
              bool dashed = false)
    {
        const float halfWidth = float(thickness / 2);
        auto *vertices = geometry();
        if (vertices->vertexCount() != 3 * values.size())
            vertices->allocate(int(3 * values.size()));
        auto *points = vertices->vertexDataAsPoint2D();
        const auto size = values.size();
        for (qsizetype i = 0; i < size; i += 2) {
            const float x = float((i + 1) * width / size);
            const float left = std::max(0.0f, x - halfWidth);
            const float right = dashed && int(x / 4) % 2 ? left : std::min(float(width), x + halfWidth);
            const float top = std::max(0.0f, y(values.at(i + 1), height) - halfWidth);
            const float bottom = std::min(float(height), y(values.at(i), height) + halfWidth);
            auto *quad = points + 3 * i;
            quad[0].set(left, bottom);
            quad[1].set(left, top);
            quad[2].set(right, top);
            quad[3] = quad[0];
            quad[4] = quad[2];
            quad[5].set(right, bottom);
        }
        vertices->markVertexDataDirty();
        markDirty(DirtyGeometry);
        auto *fill = static_cast<QSGFlatColorMaterial *>(material());
        if (fill->color() != color) {
            fill->setColor(color);
            markDirty(DirtyMaterial);
        }
    }

    QColor color() const { return static_cast<const QSGFlatColorMaterial *>(material())->color(); }

private:
    static float y(float sample, qreal height)
    {
        return float((1.0f - std::clamp(sample, -1.0f, 1.0f)) * height * 0.5);
    }
};

// L’adaptation logicielle de Qt ne dessine pas les géométries personnalisées.
class SoftwareWaveform : public QSGRenderNode
{
public:
    SoftwareWaveform(QQuickWindow *window, const WaveLines *pre, const WaveLines *post)
        : m_window(window)
        , m_traces{pre, post}
    { }

    void updateFrame(qreal width, qreal height)
    {
        m_bounds = QRectF(0, 0, width, height);
        markDirty(DirtyGeometry);
    }

    RenderingFlags flags() const override { return BoundedRectRendering; }
    QRectF rect() const override { return m_bounds; }

    void render(const RenderState *state) override
    {
        auto *painter = static_cast<QPainter *>(
            m_window->rendererInterface()->getResource(m_window, QSGRendererInterface::PainterResource));
        if (!painter)
            return;
        painter->save();
        if (state->clipRegion())
            painter->setClipRegion(*state->clipRegion(), Qt::IntersectClip);
        painter->setTransform(matrix()->toTransform());
        painter->setOpacity(inheritedOpacity());
        painter->setClipRect(m_bounds, Qt::IntersectClip);
        for (const WaveLines *trace : m_traces) {
            const auto *geometry = trace->geometry();
            const auto *points = geometry->vertexDataAsPoint2D();
            m_rects.resize(geometry->vertexCount() / 6);
            for (qsizetype i = 0; i < m_rects.size(); ++i) {
                const auto *quad = points + i * 6;
                m_rects[i].setCoords(quad[0].x, quad[1].y, quad[2].x, quad[0].y);
            }
            painter->setPen(Qt::NoPen);
            painter->setBrush(trace->color());
            painter->drawRects(m_rects.constData(), int(m_rects.size()));
        }
        painter->restore();
    }

private:
    QQuickWindow *m_window;
    std::array<const WaveLines *, 2> m_traces;
    QRectF m_bounds;
    QVector<QRectF> m_rects;
};
} // namespace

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

WaveformStream::WaveformStream(const QUrl &baseUrl, QObject *parent)
    : QObject(parent)
    , m_url(baseUrl)
{
    m_url.setScheme(m_url.scheme() == QStringLiteral("https") ? QStringLiteral("wss") : QStringLiteral("ws"));
    m_url.setPath(QStringLiteral("/api/ws/viz"));
    m_socket.setMaxAllowedIncomingFrameSize(MaxFrameBytes);
    m_socket.setMaxAllowedIncomingMessageSize(MaxFrameBytes);
    connect(&m_socket, &QWebSocket::stateChanged, this, &WaveformStream::statusChanged);
    connect(&m_socket, &QWebSocket::errorOccurred, this, [this] {
        connectionLost(tr("Échec du flux d’onde : %1").arg(m_socket.errorString()));
        if (m_socket.state() != QAbstractSocket::UnconnectedState)
            m_socket.abort();
    });
    connect(&m_socket, &QWebSocket::disconnected, this, [this] { connectionLost(tr("Flux d’onde interrompu.")); });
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
        m_error.clear();
        if (m_socket.state() != QAbstractSocket::UnconnectedState)
            m_socket.abort();
        else
            emit statusChanged();
    }
}

void WaveformStream::open()
{
    if (!canOpen())
        return;
    m_error.clear();
    m_socket.open(m_url);
}

void WaveformStream::connectionLost(const QString &message)
{
    // A closure without subscribers is intentional. An error and its closure are one failure.
    if (m_views.isEmpty() || !m_error.isEmpty())
        return;
    m_error = message;
    for (WaveformView *view : m_views)
        if (!view->frozen())
            view->clear();
    emit statusChanged();
}

WaveformView::WaveformView(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(this, &WaveformView::strokeChanged, this, &WaveformView::update);
    connect(this, &QQuickItem::visibleChanged, this, &WaveformView::syncSubscription);
    connect(this, &QQuickItem::windowChanged, this, &WaveformView::syncSubscription);
}

WaveformView::~WaveformView()
{
    // QQuickItem can emit windowChanged while its base destructor detaches the item.
    disconnect(this, nullptr, this, nullptr);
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
    const bool displayed = hasFrame();
    for (auto &values : m_extrema)
        values.clear();
    m_pending = {};
    m_lastDisplay.invalidate();
    setFrozen(false);
    if (displayed)
        emit hasFrameChanged();
    update();
}

void WaveformView::setFrozen(bool frozen)
{
    if (m_frozen == frozen || (frozen && !hasFrame()))
        return;
    m_frozen = frozen;
    m_pending = {};
    m_lastDisplay.invalidate();
    emit frozenChanged();
}

void WaveformView::receive(const WaveformFrame &frame)
{
    if (m_frozen)
        return;
    m_pending[frame.tap] = frame.extrema;
    if (m_pending[0].isEmpty() || m_pending[1].isEmpty())
        return;
    if (m_lastDisplay.isValid() && m_lastDisplay.elapsed() < m_displayInterval) {
        m_pending = {};
        return;
    }
    const bool first = !hasFrame();
    m_extrema.swap(m_pending);
    m_pending = {};
    m_lastDisplay.start();
    if (first)
        emit hasFrameChanged();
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
        auto *pre = new WaveLines;
        auto *post = new WaveLines;
        root->appendChildNode(pre);
        root->appendChildNode(post);
        if (window() && window()->rendererInterface()->graphicsApi() == QSGRendererInterface::Software)
            root->appendChildNode(new SoftwareWaveform(window(), pre, post));
    }
    auto *pre = static_cast<WaveLines *>(root->firstChild());
    auto *post = static_cast<WaveLines *>(pre->nextSibling());
    pre->draw(m_extrema[0], m_preColor, width(), height(), m_preStroke, true);
    post->draw(m_extrema[1], m_postColor, width(), height(), m_postStroke);
    if (auto *software = static_cast<SoftwareWaveform *>(post->nextSibling()))
        software->updateFrame(width(), height());
    return root;
}

void registerWaveformTypes()
{
    qmlRegisterType<WaveformView>("SCMixer.Viz", 1, 0, "WaveformView");
    qmlRegisterType<SpectrumHistory>("SCMixer.Viz", 1, 0, "SpectrumHistory");
    qmlRegisterUncreatableType<WaveformStream>("SCMixer.Viz", 1, 0, "WaveformStream",
                                               QStringLiteral("Fourni par SCMixer"));
}
