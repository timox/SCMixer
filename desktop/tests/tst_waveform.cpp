#include "SpectrumHistory.h"
#include <QHostAddress>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QWebSocketServer>
#include <QtEndian>
#include <QtTest>
#include <memory>

#include "WaveformView.h"

class InspectableWaveform : public WaveformView
{
public:
    using WaveformView::updatePaintNode;
    using WaveformView::WaveformView;
};

class TestWaveform : public QObject
{
    Q_OBJECT

private slots:
    void spectrogram()
    {
        SpectrumHistory item;
        item.setSize({96, 31});
        QVariantList bands(31, -72.);
        bands[0] = 0.;
        item.append(bands, true, Qt::cyan, Qt::yellow);
        bands[0] = -72.;
        for (int i = 1; i < 96; ++i)
            item.append(bands, false, Qt::cyan, Qt::yellow);
        QImage out(96, 31, QImage::Format_ARGB32_Premultiplied);
        out.fill(Qt::transparent);
        QPainter painter(&out);
        item.paint(&painter);
        QCOMPARE(out.pixelColor(0, 30), QColor(Qt::yellow));
        QCOMPARE(out.pixelColor(0, 0), QColor(Qt::yellow));
        QCOMPARE(out.pixelColor(1, 30).alpha(), 0);
        item.append(bands, false, Qt::cyan, Qt::yellow);
        QCOMPARE(item.count(), 96);
        painter.setCompositionMode(QPainter::CompositionMode_Source);
        item.paint(&painter);
        QCOMPARE(out.pixelColor(0, 30).alpha(), 0);
        item.clear();
        QCOMPARE(item.count(), 0);
    }
    void decodesUnalignedLittleEndianPairs()
    {
        const QByteArray bytes = QByteArray::fromHex("010201000200000080be0000003f000080bf0000803f");
        const auto frame = WaveformFrame::decode(bytes);
        QVERIFY(frame.has_value());
        QCOMPARE(frame->sourceIndex, 513);
        QCOMPARE(frame->tap, 1);
        QCOMPARE(frame->extrema, (QVector<float>{-0.25f, 0.5f, -1.0f, 1.0f}));
    }

    void rejectsMalformedFrames()
    {
        QByteArray bytes = QByteArray::fromHex("000001000100000000000000803f");
        QVERIFY(WaveformFrame::decode(bytes).has_value());
        QVERIFY(!WaveformFrame::decode(bytes.chopped(1)));
        bytes[3] = 1;
        QVERIFY(!WaveformFrame::decode(bytes));
        bytes[3] = 0;
        qToLittleEndian<quint32>(0x7f800000, bytes.data() + 6);
        QVERIFY(!WaveformFrame::decode(bytes));
    }

    void sharesOneSocketAndClosesWhenTheLastViewIsHidden()
    {
        QWebSocketServer server(QStringLiteral("Waveform test"), QWebSocketServer::NonSecureMode);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QSignalSpy accepted(&server, &QWebSocketServer::newConnection);
        WaveformStream stream(QUrl(QStringLiteral("http://127.0.0.1:%1").arg(server.serverPort())));
        QQuickWindow window;
        InspectableWaveform pre(window.contentItem());
        WaveformView other(window.contentItem());
        pre.setSize(QSizeF(100, 100));
        for (WaveformView *view : {static_cast<WaveformView *>(&pre), &other}) {
            view->setVisible(false);
            view->setSourceId(QStringLiteral("src-1"));
            view->setSourceIndex(0);
            view->setStream(&stream);
        }
        QCOMPARE(accepted.count(), 0);
        pre.setVisible(true);
        other.setVisible(true);
        QTRY_COMPARE(accepted.count(), 1);
        std::unique_ptr<QWebSocket> peer(server.nextPendingConnection());
        QVERIFY(peer);
        QCOMPARE(peer->requestUrl().path(), QStringLiteral("/api/ws/viz"));

        const auto inspect = [&](QSGNode *root) {
            pre.updatePaintNode(root, nullptr);
            return static_cast<QSGGeometryNode *>(root->firstChild())->geometry();
        };
        std::unique_ptr<QSGNode> root(pre.updatePaintNode(nullptr, nullptr));
        const auto sendPair = [&](QByteArray bytes) {
            peer->sendBinaryMessage(bytes);
            bytes[2] = 1;
            peer->sendBinaryMessage(bytes);
        };
        sendPair(QByteArray::fromHex("000000000100000080bf0000803f"));
        QTRY_COMPARE(inspect(root.get())->vertexCount(), 6);
        auto *geometry = inspect(root.get());
        const auto *vertices = geometry->vertexDataAsPoint2D();
        QCOMPARE(vertices[0].x, 48.5f);
        QCOMPARE(vertices[0].y, 100.0f);
        QCOMPARE(vertices[1].y, 0.0f);
        sendPair(QByteArray::fromHex("000000000100000000bf0000003f"));
        QTest::qWait(50);
        QCOMPARE(inspect(root.get())->vertexDataAsPoint2D()[0].y, 100.0f);
        pre.setFrozen(true);
        QTest::qWait(260);
        sendPair(QByteArray::fromHex("000000000100000000bf0000003f"));
        QTest::qWait(50);
        QCOMPARE(inspect(root.get())->vertexDataAsPoint2D()[0].y, 100.0f);
        QCOMPARE(
            static_cast<QSGGeometryNode *>(root->firstChild()->nextSibling())->geometry()->vertexDataAsPoint2D()[0].y,
            100.0f);
        pre.setFrozen(false);
        sendPair(QByteArray::fromHex("000000000100000000bf0000003f"));
        QTRY_COMPARE(inspect(root.get())->vertexDataAsPoint2D()[0].y, 76.5f);
        QCOMPARE(geometry->vertexDataAsPoint2D(), vertices);

        pre.setFrozen(true);
        pre.setSourceIndex(1);
        QVERIFY(!pre.frozen());
        QVERIFY(!pre.hasFrame());
        QCOMPARE(inspect(root.get())->vertexCount(), 0);

        // A live subscription remains requested after the peer closes, but never reopens itself.
        peer->close();
        QTRY_VERIFY(!stream.error().isEmpty());
        QTRY_VERIFY(stream.canOpen());
        QTest::qWait(2100);
        QCOMPARE(accepted.count(), 1);
        stream.open();
        QTRY_COMPARE(accepted.count(), 2);
        peer.reset(server.nextPendingConnection());
        QVERIFY(peer);
        QTRY_VERIFY(stream.isConnected());
        QVERIFY(stream.error().isEmpty());

        pre.setVisible(false);
        QCOMPARE(peer->state(), QAbstractSocket::ConnectedState);
        other.setVisible(false);
        QTRY_COMPARE(peer->state(), QAbstractSocket::UnconnectedState);
        QCOMPARE(accepted.count(), 2);
    }
};

QTEST_MAIN(TestWaveform)
#include "tst_waveform.moc"
