#include <QCoreApplication>
#include <QDataStream>
#include <QDir>
#include <QElapsedTimer>
#include <QFont>
#include <QFontDatabase>
#include <QGuiApplication>
#include <memory>
#include <QFile>
#include <QQuickWindow>
#include <QWebSocketServer>
#include <cmath>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlContext>
#include <QQmlEngine>
#include <QTemporaryDir>
#include <QUrl>
#include <QtQuickTest>

#include "CurveMath.h"
#include "GraphLayout.h"
#include "ObjectTreeModel.h"
#include "ProcessingResources.h"
#include "FakeApiTransport.h"
#include "DspLibrary.h"
#include "WorkspaceSettings.h"
#include "NotesStore.h"
#include "JournalFilter.h"
#include "StateStore.h"
#include "GlobalActions.h"
#include "WaveformView.h"

namespace {
QJsonObject fixture(const char *name)
{
    QFile file(QStringLiteral(DESKTOP_FIXTURES "/%1.json").arg(QLatin1String(name)));
    if (!file.open(QIODevice::ReadOnly))
        qFatal("fixture absente : %s", name);
    return QJsonDocument::fromJson(file.readAll()).object();
}
} // namespace

// Accès réservé aux tests : applique au magasin un état ou un événement comme le ferait l'API.
class TestBridge : public QObject
{
    Q_OBJECT
public:
    explicit TestBridge(StateStore *store)
        : m_store(store)
    {
        m_clock.start();
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
    }
    Q_INVOKABLE double monotonicMs() const { return m_clock.nsecsElapsed() / 1000000.0; }
    Q_INVOKABLE QObject *variants(const QString &scope, const QString &stage, QObject *owner)
    {
        return library.variants(scope, stage, owner);
    }
    Q_INVOKABLE QVariantMap lastCall() const
    {
        const auto &last = transport.requests.last();
        return {{"method", last.method},
                {"path", last.url.toString(QUrl::RemoveScheme | QUrl::RemoveAuthority)},
                {"body", QJsonDocument::fromJson(last.body).toVariant()}};
    }
    Q_INVOKABLE void reply(int status, QJSValue body)
    {
        transport.reply(transport.requests.size() - 1, status, QJsonDocument::fromVariant(body.toVariant()).toJson());
    }
    Q_INVOKABLE WaveformStream *openTestWave()
    {
        if (!waveServer.isListening() && !waveServer.listen(QHostAddress::LocalHost))
            return nullptr;
        return new WaveformStream(QUrl(QStringLiteral("http://127.0.0.1:%1").arg(waveServer.serverPort())), this);
    }
    Q_INVOKABLE bool sendTestWave(int index)
    {
        if (!waveServer.hasPendingConnections())
            return false;
        auto *socket = waveServer.nextPendingConnection();
        for (int tap = 0; tap < 2; ++tap) {
            QByteArray bytes;
            QDataStream out(&bytes, QIODevice::WriteOnly);
            out.setByteOrder(QDataStream::LittleEndian);
            out.setFloatingPointPrecision(QDataStream::SinglePrecision);
            constexpr quint16 bins = 384;
            out << quint16(index) << quint8(tap) << quint8(0) << bins;
            for (int bin = 0; bin < bins; ++bin) {
                const float amplitude
                    = float((tap ? .65 : 1.) * (.45 * std::sin(bin * .08) + .25 * std::sin(bin * .21 + tap * .35)));
                out << amplitude - .05f << amplitude + .05f;
            }
            socket->sendBinaryMessage(bytes);
        }
        return true;
    }
    Q_INVOKABLE bool captureMeasures(QQuickWindow *window, const QString &name)
    {
        const auto dir = qEnvironmentVariable("SCMIXER_MEASURES_CAPTURES");
        return dir.isEmpty() || (window && window->grabWindow().save(QDir(dir).filePath(name + ".png")));
    }
    Q_INVOKABLE void applyState(const QVariantMap &state) { m_store->applyState(QJsonObject::fromVariantMap(state)); }
    Q_INVOKABLE void applyParameters(const QVariantMap &parameters)
    {
        m_store->applyParameters(QJsonObject::fromVariantMap(parameters));
    }
    Q_INVOKABLE void applyEvent(const QString &type, const QVariantMap &data)
    {
        m_store->applyEvent(type, QJsonObject::fromVariantMap(data));
    }
    Q_INVOKABLE void reset()
    {
        m_store->applyState(fixture("state"));
        m_store->applyParameters(fixture("parameters"));
    }

private:
    QElapsedTimer m_clock;
    QWebSocketServer waveServer{QStringLiteral("Mesures Qt Test"), QWebSocketServer::NonSecureMode};
    StateStore *m_store;
    FakeChannel channel;
    FakeTransport transport;
    ApiClient api{QUrl("http://127.0.0.1"), &transport, &channel};
    DspLibrary library{&api};
};

// Données de test produites par l'API (engine/tools/export-fixtures.mjs) et magasin d'état réel.
class Setup : public QObject
{
    Q_OBJECT
public slots:
    void qmlEngineAvailable(QQmlEngine *engine)
    {
        QCoreApplication::setOrganizationName(QStringLiteral("SCMixerTests"));
        auto *store = new StateStore(engine);
        auto *bridge = new TestBridge(store);
        bridge->setParent(engine);
        bridge->reset();
        QQmlContext *context = engine->rootContext();
        const QUrl bench(qEnvironmentVariable("SCMIXER_RESPONSE_BENCH_URL"));
        if (bench.scheme() == "http" && bench.host() == "127.0.0.1" && bench.port() > 0) {
            m_benchTransport = std::make_unique<NetworkTransport>(engine);
            auto *api = new ApiClient(bench, m_benchTransport.get(), new WebSocketChannel(engine), engine);
            context->setContextProperty("benchMaster", new ProcessingTarget(api, "master", false, engine));
            context->setContextProperty(
                "benchSource",
                new ProcessingTarget(api, qEnvironmentVariable("SCMIXER_RESPONSE_BENCH_SOURCE"), true, engine));
            api->start();
        }
        // Bancs de capture (docs/controles) : SCMIXER_TEST_FONTS=<dossier des .ttf> donne la police de
        // l'application comme dans scmixer.exe (rôle fontSans). Sans la variable, rien ne change.
        const QDir fonts(qEnvironmentVariable("SCMIXER_TEST_FONTS"));
        if (qEnvironmentVariableIsSet("SCMIXER_TEST_FONTS")) {
            for (const QString &file : fonts.entryList({QStringLiteral("*.ttf")}))
                QFontDatabase::addApplicationFont(fonts.filePath(file));
            if (auto *theme = engine->singletonInstance<QObject *>("SCMixer.Theme", "Theme")) {
                QFont font = QGuiApplication::font();
                font.setFamily(theme->property("fontSans").toString());
                QGuiApplication::setFont(font);
            }
        }
        context->setContextProperty(QStringLiteral("parametersFixture"), fixture("parameters").toVariantMap());
        context->setContextProperty(QStringLiteral("stateFixture"), fixture("state").toVariantMap());
        context->setContextProperty(QStringLiteral("measuredBHiPassFixture"),
                                    fixture("measured-bhipass80").toVariantMap());
        context->setContextProperty(QStringLiteral("graphsFixture"), fixture("graphs").toVariantMap());
        context->setContextProperty(QStringLiteral("topologyFixture"), fixture("signal-topology").toVariantMap());
        context->setContextProperty(QStringLiteral("testStore"), store);
        context->setContextProperty(QStringLiteral("testBridge"), bridge);
        context->setContextProperty(QStringLiteral("testCurves"), new CurveMath(engine));
        context->setContextProperty(QStringLiteral("testSpectrumCapture"),
                                    m_notes.filePath(QStringLiteral("spectrumgraph-visual-check.png")));
        context->setContextProperty(QStringLiteral("testDspNotesLocation"),
                                    QUrl::fromLocalFile(m_notes.filePath(QStringLiteral("dsp-notes.ini"))));
    }

    void applicationAvailable()
    {
        registerWaveformTypes();
        registerGraphLayoutType();
        qmlRegisterSingletonType<GlobalActions>(
            "SCMixer.Actions", 1, 0, "GlobalActions", [](QQmlEngine *engine, QJSEngine *) -> QObject * {
                auto *store = engine->rootContext()->contextProperty("testStore").value<StateStore *>();
                return new GlobalActions(store, engine);
            });
        qmlRegisterSingletonType<NotesStore>("SCMixer.Settings", 1, 0, "NotesStore",
                                             [](QQmlEngine *, QJSEngine *) -> QObject * { return new NotesStore; });
        qmlRegisterType<JournalFilter>("SCMixer.Models", 1, 0, "JournalFilter");
        qmlRegisterType<ObjectTreeModel>("SCMixer.Models", 1, 0, "ObjectTreeModel");
        qmlRegisterType<WorkspaceSettings>("SCMixer.Settings", 1, 0, "WorkspaceSettings");
    }

private:
    QTemporaryDir m_notes;
    std::unique_ptr<NetworkTransport> m_benchTransport;
};

QUICK_TEST_MAIN_WITH_SETUP(qml, Setup)
#include "tst_qml.moc"
