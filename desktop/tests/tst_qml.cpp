#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlContext>
#include <QQmlEngine>
#include <QTemporaryDir>
#include <QUrl>
#include <QtQuickTest>

#include "CurveMath.h"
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
}

// Accès réservé aux tests : applique au magasin un état ou un événement comme le ferait l'API.
class TestBridge : public QObject {
    Q_OBJECT
public:
    explicit TestBridge(StateStore *store) : m_store(store)
    {
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
    }
    Q_INVOKABLE QObject *variants(const QString &scope, const QString &stage, QObject *owner)
    {
        return library.variants(scope, stage, owner);
    }
    Q_INVOKABLE QVariantMap lastCall() const
    {
        const auto &last = transport.requests.last();
        return {{"method", last.method}, {"path", last.url.toString(QUrl::RemoveScheme | QUrl::RemoveAuthority)},
                {"body", QJsonDocument::fromJson(last.body).toVariant()}};
    }
    Q_INVOKABLE void reply(int status, QJSValue body)
    {
        transport.reply(transport.requests.size() - 1, status, QJsonDocument::fromVariant(body.toVariant()).toJson());
    }
    Q_INVOKABLE void applyState(const QVariantMap &state) { m_store->applyState(QJsonObject::fromVariantMap(state)); }
    Q_INVOKABLE void applyParameters(const QVariantMap &parameters) { m_store->applyParameters(QJsonObject::fromVariantMap(parameters)); }
    Q_INVOKABLE void applyEvent(const QString &type, const QVariantMap &data) { m_store->applyEvent(type, QJsonObject::fromVariantMap(data)); }
    Q_INVOKABLE void reset()
    {
        m_store->applyState(fixture("state"));
        m_store->applyParameters(fixture("parameters"));
    }

private:
    StateStore *m_store;
    FakeChannel channel;
    FakeTransport transport;
    ApiClient api{QUrl("http://127.0.0.1"), &transport, &channel};
    DspLibrary library{&api};
};

// Données de test produites par l'API (engine/tools/export-fixtures.mjs) et magasin d'état réel.
class Setup : public QObject {
    Q_OBJECT
public slots:
    void qmlEngineAvailable(QQmlEngine *engine)
    {
        auto *store = new StateStore(engine);
        auto *bridge = new TestBridge(store);
        bridge->setParent(engine);
        bridge->reset();
        QQmlContext *context = engine->rootContext();
        context->setContextProperty(QStringLiteral("parametersFixture"), fixture("parameters").toVariantMap());
        context->setContextProperty(QStringLiteral("stateFixture"), fixture("state").toVariantMap());
        context->setContextProperty(QStringLiteral("graphsFixture"), fixture("graphs").toVariantMap());
        context->setContextProperty(QStringLiteral("topologyFixture"), fixture("signal-topology").toVariantMap());
        context->setContextProperty(QStringLiteral("testStore"), store);
        context->setContextProperty(QStringLiteral("testBridge"), bridge);
        context->setContextProperty(QStringLiteral("testCurves"), new CurveMath(engine));
        context->setContextProperty(QStringLiteral("testSpectrumCapture"), m_notes.filePath(QStringLiteral("spectrumgraph-visual-check.png")));
        context->setContextProperty(QStringLiteral("testDspNotesLocation"), QUrl::fromLocalFile(m_notes.filePath(QStringLiteral("dsp-notes.ini"))));
    }

    void applicationAvailable() {
        registerWaveformTypes();
        qmlRegisterSingletonType<GlobalActions>("SCMixer.Actions", 1, 0, "GlobalActions",
            [](QQmlEngine *engine, QJSEngine *) -> QObject * {
                auto *store = engine->rootContext()->contextProperty("testStore").value<StateStore *>();
                return new GlobalActions(store, engine);
            });
        qmlRegisterSingletonType<NotesStore>("SCMixer.Settings", 1, 0, "NotesStore",
            [](QQmlEngine *, QJSEngine *) -> QObject * { return new NotesStore; });
        qmlRegisterType<JournalFilter>("SCMixer.Models", 1, 0, "JournalFilter");
        qmlRegisterType<WorkspaceSettings>("SCMixer.Settings", 1, 0, "WorkspaceSettings");
    }

private:
    QTemporaryDir m_notes;
};

QUICK_TEST_MAIN_WITH_SETUP(qml, Setup)
#include "tst_qml.moc"
