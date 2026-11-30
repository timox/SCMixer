#include <QHostAddress>
#include <QQuickWindow>
#include <QWebSocketServer>
#include <QtEndian>
#include <QtTest>
#include <memory>

#include "WaveformView.h"

class TestWaveform : public QObject {
    Q_OBJECT

private slots:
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
        WaveformView pre(window.contentItem());
        WaveformView other(window.contentItem());
        for (auto *view : {&pre, &other}) {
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
        pre.setVisible(false);
        QCOMPARE(peer->state(), QAbstractSocket::ConnectedState);
        other.setVisible(false);
        QTRY_COMPARE(peer->state(), QAbstractSocket::UnconnectedState);
        QCOMPARE(accepted.count(), 1);
    }
};

QTEST_MAIN(TestWaveform)
#include "tst_waveform.moc"
