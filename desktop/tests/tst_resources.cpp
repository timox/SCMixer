#include "Benches.h"
#include "Presets.h"
#include "PhysicalOutputs.h"
#include "Sources.h"
#include "StateStore.h"
#include "ApiDocument.h"
#include "EngineCommands.h"
#include "VstInserts.h"
#include "DspLibrary.h"
#include <QJSEngine>
#include <QQmlEngine>
#include <QUuid>
#include "ProcessingResources.h"
#include <QPointer>
#include "EngineLog.h"
#include "Recording.h"
#include "Analyzer.h"
#include "ScGraphResource.h"
#include "FakeApiTransport.h"
#include <QFile>
#include <QJsonDocument>
#include <QtTest>
#include <QScopeGuard>

class TestResources : public QObject
{
    Q_OBJECT
private slots:
    void circuitObjectCommandsUsePublicEndpoints()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        QQmlEngine js;
        QObject owner;
        QQmlEngine::setContextForObject(&owner, js.rootContext());
        SourceListModel sources;
        ProcessingResources resources(&api, &sources);
        const auto done = js.evaluate("(data, message) => { result = data; error = message }");
        resources.readCircuit("model", &owner, done);
        QCOMPARE(transport.requests.last().method, "GET");
        QCOMPARE(transport.requests.last().url.path(), "/api/models/model/circuit");
        transport.reply(transport.requests.size() - 1, 200, R"({"id":"model","revision":"rev"})");
        QCOMPARE(js.globalObject().property("result").property("revision").toString(), "rev");
        const QVariantMap body{{"revision", "rev"}, {"values", QVariantMap{{"drive", 9}}}};
        resources.editCircuitComponent("model", "step", body, &owner, done);
        QCOMPARE(transport.requests.last().method, "PATCH");
        QCOMPARE(transport.requests.last().url.path(), "/api/models/model/circuit/components/step");
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().toVariantMap(), body);
        resources.removeCircuitComponent("model", "step", "rev", &owner, done);
        QCOMPARE(transport.requests.last().method, "DELETE");
        QCOMPARE(transport.requests.last().url.query(), "revision=rev");
        const QVariantMap routing{{"revision", "rev"}, {"type", "createBus"}, {"name", "Bus"}, {"width", 2}};
        resources.editCircuitRouting("model", routing, &owner, done);
        QCOMPARE(transport.requests.last().method, "PATCH");
        QCOMPARE(transport.requests.last().url.path(), "/api/models/model/circuit/routing");
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().toVariantMap(), routing);
    }

    void compositionCommandsUsePublicEndpoints()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        QQmlEngine js;
        QObject owner;
        QQmlEngine::setContextForObject(&owner, js.rootContext());
        SourceListModel sources;
        ProcessingResources resources(&api, &sources);
        const auto done = js.evaluate("(data, message) => { result = data; error = message }");
        resources.readFaustPrimitives(&owner, done);
        QCOMPARE(transport.requests.last().method, "GET");
        QCOMPARE(transport.requests.last().url.path(), "/api/components/primitives");
        transport.reply(transport.requests.size() - 1, 200, R"([{"symbol":"multiply"}])");
        QCOMPARE(js.evaluate("JSON.parse(JSON.stringify(result))[0].symbol").toString(), "multiply");
        resources.readComponentDefinition("definition", &owner, done);
        QCOMPARE(transport.requests.last().method, "GET");
        QCOMPARE(transport.requests.last().url.path(), "/api/components/definition");
        transport.reply(transport.requests.size() - 1, 200, R"({"id":"definition"})");
        QCOMPARE(js.globalObject().property("result").property("id").toString(), "definition");
        const QVariantMap body{{"name", "Gain"}, {"inputs", 1}};
        resources.publishFaustComposition(body, &owner, done);
        QCOMPARE(transport.requests.last().method, "POST");
        QCOMPARE(transport.requests.last().url.path(), "/api/components/compositions");
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().toVariantMap(), body);
    }

    void measuredChainAndPreviewUseSelectedTarget()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        ProcessingTarget source(&api, "src-3", true, this);
        ProcessingTarget cue(&api, "cue", false, this);
        QQmlEngine js;
        QObject owner;
        QQmlEngine::setContextForObject(&owner, js.rootContext());
        const auto done = js.evaluate("(data, message) => { result = data; error = message }");
        source.readResponse(128, {}, &owner, done);
        QCOMPARE(transport.requests.last().method, "GET");
        QCOMPARE(transport.requests.last().url.path(), "/api/sources/src-3/response");
        QCOMPARE(transport.requests.last().url.query(), "points=128");
        transport.reply(transport.requests.size() - 1, 200, R"({"revision":3,"neutral":true,"points":[]})");
        QCOMPARE(js.globalObject().property("result").property("revision").toInt(), 3);
        const QVariantMap overrides{{"eq", QVariantMap{{"gain", 3.0}}}};
        cue.readResponse(160, overrides, &owner, done);
        QCOMPARE(transport.requests.last().method, "POST");
        QCOMPARE(transport.requests.last().url.path(), "/api/outputs/cue/response/preview");
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body)
                     .object()
                     .value("overrides")
                     .toObject()
                     .toVariantMap(),
                 overrides);
        QSignalSpy sourceChanged(&source, &ProcessingTarget::responseChanged);
        QSignalSpy cueChanged(&cue, &ProcessingTarget::responseChanged);
        emit channel.textReceived(R"({"type":"response.changed","data":{"target":"cue","revision":4}})");
        QCOMPARE(sourceChanged.count(), 0);
        QCOMPARE(cueChanged.count(), 1);
        QCOMPARE(cueChanged.first().first().toLongLong(), 4);
    }

    void twoVariantEditorsReceiveOnlyTheirOwnCopy()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        DspLibrary library(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QObject owner;
        auto *a = qobject_cast<DspVariantsResource *>(library.variants("source", "hp", &owner));
        auto *b = qobject_cast<DspVariantsResource *>(library.variants("source", "hp", &owner));
        QVERIFY(a && b);
        const int request = transport.requests.size();
        a->copyCurrent("src-1");
        a->copyCurrent("src-1");
        b->copyCurrent("src-2");
        QCOMPARE(transport.requests.size(), request + 2);
        transport.reply(request + 1, 201, R"({"scope":"source","stage":"hp","id":"copy-b"})");
        QVERIFY(a->pending());
        QVERIFY(a->entries().isEmpty());
        QCOMPARE(b->entries().first().toMap().value("id"), "copy-b");
        QSignalSpy failure(a, &DspVariantsResource::failed);
        transport.reply(request, 201, R"({"scope":"source","stage":"lp","id":"wrong"})");
        QCOMPARE(failure.size(), 1);
        QVERIFY(!a->pending());
        QVERIFY(a->entries().isEmpty());
    }

    // V9 : une fiche relit la bibliothèque de son étage quand une autre fiche ou l'API la modifie.
    void variantsFollowTheirStageEvents()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        DspLibrary library(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QObject owner;
        auto *resource = qobject_cast<DspVariantsResource *>(library.variants("source", "hp", &owner));
        QVERIFY(resource);
        const int request = transport.requests.size();
        emit channel.textReceived(
            R"({"type":"dspVariants.changed","data":{"id":"source.lp","revision":1,"variantId":"v1"}})");
        QCOMPARE(transport.requests.size(), request);
        emit channel.textReceived(
            R"({"type":"dspVariants.changed","data":{"id":"source.hp","revision":2,"variantId":"v2"}})");
        QCOMPARE(transport.requests.size(), request + 1);
        QVERIFY(transport.requests.last().url.toString().contains("stage=hp"));
        transport.reply(request, 200, R"([{"id":"v2","scope":"source","stage":"hp"}])");
        QCOMPARE(resource->entries().size(), 1);
    }

    void appliesVariantToTheExplicitTarget()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        DspLibrary library(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QObject owner;
        auto *resource = qobject_cast<DspVariantsResource *>(library.variants("source", "hp", &owner));
        for (const QString &target : {QStringLiteral("src-33"), QStringLiteral("src-42")}) {
            const int index = transport.requests.size();
            resource->apply("variant-test", target);
            QCOMPARE(transport.requests.size(), index + 1);
            QCOMPARE(transport.requests.last().method, "POST");
            QCOMPARE(transport.requests.last().url.path(), "/api/processing-variants/variant-test/apply");
            QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().value("target").toString(),
                     target);
            transport.reply(index, 200, "{}");
        }
    }

    void spectrumIsAddressedToItsInspector()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        ScGraphResource graph(ScGraphResource::Kind::SignalTopology, &api);
        QQmlEngine js;
        QObject inspector;
        QQmlEngine::setContextForObject(&inspector, js.rootContext());
        const auto done = js.evaluate("(frame, message) => { result = frame; error = message; }");
        const QVariantMap selection{{"id", "eq"}, {"nodeId", 42}, {"input", 9}, {"output", 11}, {"revision", "rev"}};
        graph.measureSpectrum(selection, &inspector, done);
        QCOMPARE(transport.requests.last().method, "POST");
        QCOMPARE(transport.requests.last().url.path(), "/api/signal-topology/spectrum");
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().toVariantMap(), selection);
        transport.reply(transport.requests.size() - 1, 200, R"({"binHz":5.86,"before":[-35],"after":[-26]})");
        QCOMPARE(js.globalObject().property("result").property("after").property(0).toNumber(), -26.0);
    }

    void helpReturnsHtmlToItsSheet()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1:3100"), &transport, &channel);
        DspLibrary dsp(&api);
        QJSEngine js;
        const auto done = js.evaluate("(ok, text) => { result = ok; html = text; }");
        QObject sheet;
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        dsp.readHelp("SOS", &sheet, done);
        QCOMPARE(transport.requests.last().url, dsp.helpUrl("SOS"));
        const QString html = QStringLiteral("<p>Fréquence</p>");
        transport.reply(transport.requests.size() - 1, 200, html.toUtf8());
        QVERIFY(js.globalObject().property("result").toBool());
        QCOMPARE(js.globalObject().property("html").toString(), html);
        dsp.readHelp("SOS", &sheet, done);
        transport.reply(transport.requests.size() - 1, 404, R"({"error":{"code":"MISSING"}})");
        QVERIFY(!js.globalObject().property("result").toBool());
    }

    void helpBlocksUseTheDocumentContract()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        DspLibrary dsp(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QObject owner;
        auto *help = qobject_cast<ApiDocument *>(dsp.help("SOS", &owner));
        QVERIFY(help);
        help->refresh();
        QCOMPARE(transport.requests.last().url.path(), QString("/api/supercollider/help/SOS"));
        QCOMPARE(transport.requests.last().url.query(), QString("format=json"));
        transport.reply(transport.requests.size() - 1, 200, R"json({"title":"SOS","examples":["SOS.ar(in)"]})json");
        QCOMPARE(help->document().value("title").toString(), QString("SOS"));
    }

    void compiledGraphsAreReadOnDemandForEachSheet()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        DspLibrary dsp(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QObject owner;
        const int before = transport.requests.size();
        auto *first = qobject_cast<ApiDocument *>(dsp.graph("mx_test", &owner));
        auto *second = qobject_cast<ApiDocument *>(dsp.graph("mx_test", &owner));
        QVERIFY(first && second && first != second);
        QCOMPARE(transport.requests.size(), before);
        first->refresh();
        second->refresh();
        QCOMPARE(transport.requests.last().url.path(), QString("/api/synthdefs/mx_test/graph"));
        transport.reply(before + 1, 200, R"({"synthDef":"mx_test","nodes":[]})");
        transport.reply(before, 404, R"({"error":{"code":"MISSING","message":"Introuvable"}})");
        QCOMPARE(first->error(), QString("Introuvable"));
        QCOMPARE(second->document().value("synthDef").toString(), QString("mx_test"));
    }

    void vstInsertCommandsAddressTheConfirmedInstance()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        VstInserts inserts(&api);
        QJSEngine js;
        const auto done = js.evaluate("() => {}");
        inserts.add("src-1", "C:/Test.vst3", this, done);
        const auto add = transport.requests.last();
        const auto id = add.url.fileName();
        QVERIFY(!QUuid(id).isNull());
        QCOMPARE(add.method, QString("PUT"));
        QCOMPARE(add.url.path(), "/api/sources/src-1/inserts/" + id);
        const auto body = QJsonDocument::fromJson(add.body).object();
        QCOMPARE(body["pluginPath"].toString(), QString("C:/Test.vst3"));
        QCOMPARE(body["beforeStage"].toString(), QString("mix"));
        QVERIFY(!body.contains("firstChannel"));
        inserts.addBefore("src-1", "C:/Test.vst3", "stable-step", this, done);
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object()["beforeStep"].toString(),
                 QString("stable-step"));
        inserts.insertOnChannels("src-1", "C:/Test.vst3", "stable-step", 3, this, done);
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().value("firstChannel").toInt(), 3);
        inserts.insertOnChannels("src-1", "C:/Test.vst3", "", 1, this, done);
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().value("firstChannel").toInt(), 1);
        inserts.replace("src-1", id, "C:/New.vst3", this, done);
        QCOMPARE(transport.requests.last().url, add.url);
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object()["pluginPath"].toString(),
                 QString("C:/New.vst3"));
        inserts.remove("src-1", id, this, done);
        QCOMPARE(transport.requests.last().method, QString("DELETE"));
        QCOMPARE(transport.requests.last().url, add.url);
    }

    void vstCatalogRetainsConfirmedSettingsOnRejection()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        VstInserts inserts(&api);
        auto *catalog = inserts.catalog();
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        catalog->refresh();
        QCOMPARE(transport.requests.last().url.path(), QString("/api/plugins/catalog"));
        transport.reply(transport.requests.size() - 1, 200, R"({"directories":["D:/VST3"],"blacklist":[]})");
        catalog->save({}, {"D:/bad.vst3"});
        QCOMPARE(transport.requests.last().method, QString("PUT"));
        QCOMPARE(transport.requests.last().url.path(), QString("/api/plugins/settings"));
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object()["blacklist"].toArray().size(), 1);
        transport.reply(transport.requests.size() - 1, 409, R"({"error":{"code":"BUSY","message":"Occupé"}})");
        QCOMPARE(catalog->document()["directories"].toStringList(), QStringList{"D:/VST3"});
        QCOMPARE(catalog->error(), QString("Occupé"));
        catalog->exclude({"D:/A.vst3", "D:/B.vst3"});
        QCOMPARE(transport.requests.last().method, QString("POST"));
        QCOMPARE(transport.requests.last().url.path(), QString("/api/plugins/blacklist"));
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object()["files"].toArray().size(), 2);
        transport.reply(transport.requests.size() - 1, 200, R"({"blacklist":["D:/A.vst3","D:/B.vst3"]})");
        QCOMPARE(catalog->document()["blacklist"].toStringList().size(), 2);
        catalog->rescan({"D:/C.vst3"});
        QCOMPARE(transport.requests.last().method, QString("POST"));
        QCOMPARE(transport.requests.last().url.path(), QString("/api/plugins/catalog/rescan"));
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object()["files"].toArray().at(0).toString(),
                 QString("D:/C.vst3"));
        transport.reply(transport.requests.size() - 1, 202, R"({"scanning":true})");
        catalog->scan();
        QCOMPARE(transport.requests.last().url.path(), QString("/api/plugins/scan"));
        QCOMPARE(transport.requests.last().method, QString("POST"));
        emit channel.disconnected();
        transport.reply(transport.requests.size() - 1, 202, R"({"scanning":true})");
        QVERIFY(catalog->document().isEmpty());
    }

    void vstControlsAddressGenerationAndNormalizedIndex()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        VstInserts inserts(&api);
        QJSEngine js;
        const auto done = js.evaluate("() => {}");
        inserts.controls("src-1", "one", 4, this, done);
        const auto &read = transport.requests.last();
        QCOMPARE(read.url.path(), QString("/api/sources/src-1/inserts/one/controls"));
        QCOMPARE(read.url.query(), QString("generation=4"));
        inserts.setControl("src-1", "one", 4, 237, 0.123456, this, done);
        const auto update = transport.requests.last();
        QCOMPARE(update.url.path(), QString("/api/sources/src-1/inserts/one/controls/237"));
        QCOMPARE(update.method, QString("PUT"));
        const auto fields = QJsonDocument::fromJson(update.body).object();
        QCOMPARE(fields["generation"].toInt(), 4);
        QCOMPARE(fields["value"].toDouble(), 0.123456);
        inserts.editor("src-1", "one", 4, true, this, done);
        QCOMPARE(transport.requests.last().url.path(), QString("/api/sources/src-1/inserts/one/editor"));
        QVERIFY(QJsonDocument::fromJson(transport.requests.last().body).object()["visible"].toBool());
    }

    void engineCommandsUseTheirDeclaredOperations()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        EngineCommands commands(&api);
        QJSEngine js;
        const auto done = js.evaluate("(ok, message) => { reply = message }");
        commands.start(this, done);
        commands.stop(this, done);
        commands.restart(this, done);
        commands.resetProcessing(this, done);
        QStringList paths;
        for (const auto &request : transport.requests) {
            QCOMPARE(request.method, QString("POST"));
            paths.append(request.url.path());
        }
        QCOMPARE(
            paths,
            (QStringList{"/api/engine/start", "/api/engine/stop", "/api/engine/restart", "/api/processing/reset"}));
        transport.reply(1, 409, R"({"error":{"code":"BUSY","message":"Occupé"}})");
        QCOMPARE(js.globalObject().property("reply").toString(), QString("Occupé"));
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QSignalSpy failure(&commands, &EngineCommands::panicFailed);
        commands.setPanic(true);
        const auto panic = transport.requests.last();
        QCOMPARE(panic.url.path(), QString("/api/processing/panic"));
        QCOMPARE(QJsonDocument::fromJson(panic.body).object().value("enabled").toBool(), true);
        transport.reply(transport.requests.size() - 1, 409, R"({"error":{"code":"BUSY","message":"Occupé"}})");
        QCOMPARE(failure.size(), 1);
    }

    void apiDescriptionKeepsTheLastPublishedContract()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        ApiDocument description(&api, ApiRoutes::getOpenapiJson(), nullptr, ApiDocument::Retention::LastConfirmed);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        description.refresh();
        const int request = transport.requests.size() - 1;
        QCOMPARE(transport.requests.last().url.path(), QString("/api/openapi.json"));
        transport.reply(request, 200, R"({"openapi":"3.1.0","paths":{}})");
        description.refresh();
        transport.reply(request + 1, 503, R"({"error":{"code":"BUSY","message":"Occupé"}})");
        QCOMPARE(description.error(), QString("Occupé"));
        QCOMPARE(description.document().value("openapi").toString(), QString("3.1.0"));
        emit channel.disconnected();
        QVERIFY(description.document().contains("paths"));
    }

    void overviewShowsStoredTargetsEvenWhenAudioIsStopped()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        ApiDocument overview(&api, ApiRoutes::getProcessingOverview());
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        overview.refresh();
        const int first = transport.requests.size() - 1;
        QCOMPARE(transport.requests[first].url.path(), QString("/api/processing/overview"));
        overview.refresh();
        overview.refresh();
        QCOMPARE(transport.requests.size(), first + 1);
        transport.reply(first, 200, R"({"engineStatus":"stopped","targets":[{"id":"master"}]})");
        QCOMPARE(overview.document().value("engineStatus").toString(), QString("stopped"));
        QCOMPARE(transport.requests.size(), first + 2);
        transport.reply(first + 1, 503, R"({"error":{"code":"BUSY","message":"Occupé"}})");
        QVERIFY(!overview.loading());
        QCOMPARE(overview.error(), QString("Occupé"));
        QVERIFY(overview.document().isEmpty());
        overview.refresh();
        emit channel.disconnected();
        transport.reply(first + 2, 200, R"({"targets":[]})");
        QVERIFY(overview.document().isEmpty());
        QVERIFY(!overview.loading());
    }

    void sourceCommandsDeliverOnlyToTheirDialog()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Sources sources(&api);
        QJSEngine js;
        const auto first = js.evaluate("(ok, msg) => { first = ok }");
        const auto second = js.evaluate("(ok, msg) => { second = msg }");
        sources.save({}, {{"name", "A"}}, this, first);
        sources.save({}, {{"name", "B"}}, this, second);
        QCOMPARE(transport.requests.first().method, QString("POST"));
        QCOMPARE(transport.requests.first().url.path(), QString("/api/sources"));
        transport.reply(1, 409, R"({"error":{"code":"CHANNEL_OVERLAP","message":"Chevauchement"}})");
        QVERIFY(js.globalObject().property("first").isUndefined());
        QCOMPARE(js.globalObject().property("second").toString(), QString("Chevauchement"));
        transport.reply(0, 201, R"({"id":"src-1"})");
        QVERIFY(js.globalObject().property("first").toBool());
        sources.save("src-1", {{"name", "C"}}, this, first);
        QCOMPARE(transport.requests.last().method, QString("PATCH"));
        QCOMPARE(transport.requests.last().url.path(), QString("/api/sources/src-1"));
        sources.remove("src-1", this, first);
        QCOMPARE(transport.requests.last().method, QString("DELETE"));
        QCOMPARE(transport.requests.last().url.path(), QString("/api/sources/src-1"));
    }

    void sourceRemovalReportsRefusalWithoutReload()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Sources sources(&api);
        QJSEngine js;
        sources.remove("src-1", this, js.evaluate("(ok,msg) => { confirmed=ok; message=msg }"));
        transport.reply(0, 409, R"({"error":{"code":"REFUSED","message":"Refus"}})");
        QCOMPARE(transport.requests.size(), 1);
        QVERIFY(!js.globalObject().property("confirmed").toBool());
        QCOMPARE(js.globalObject().property("message").toString(), QString("Refus"));
    }

    void sourceRemovalUsesEvents_data()
    {
        QTest::addColumn<bool>("eventFirst");
        QTest::newRow("event-first") << true;
        QTest::newRow("reply-first") << false;
    }

    void sourceRemovalUsesEvents()
    {
        QFETCH(bool, eventFirst);
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Sources sources(&api);
        StateStore store;
        store.attach(&api);
        emit channel.textReceived(R"({"type":"stateChanged","data":{"sources":[{"id":"src-1"},{"id":"src-2"}]}})");
        QCOMPARE(store.sources()->rowCount(), 2);
        QJSEngine js;
        const auto done = js.evaluate("(ok,msg) => { confirmed=ok }");
        sources.remove("src-1", this, done);
        sources.remove("src-2", this, done);
        if (eventFirst)
            emit channel.textReceived(R"({"type":"stateChanged","data":{"sources":[]}})");
        transport.reply(1, 204, "");
        transport.reply(0, 204, "");
        QCOMPARE(transport.requests.size(), 2);
        QVERIFY(js.globalObject().property("confirmed").toBool());
        QCOMPARE(store.sources()->rowCount(), eventFirst ? 0 : 2);
        if (!eventFirst)
            emit channel.textReceived(R"({"type":"stateChanged","data":{"sources":[]}})");
        QCOMPARE(store.sources()->rowCount(), 0);
    }

    void workspaceCommandsUseTheSelectedTarget()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        ProcessingTarget source(&api, "src-3", true, this);
        ProcessingTarget master(&api, "master", false, this);
        source.reset();
        QCOMPARE(transport.requests.last().method, "POST");
        QCOMPARE(transport.requests.last().url.path(), "/api/sources/src-3/processing/reset");
        master.reset();
        QCOMPARE(transport.requests.last().url.path(), "/api/outputs/master/reset");
        const int start = transport.requests.size();
        master.setVizEnabled(true);
        source.setVizEnabled(true);
        source.setVizEnabled(true);
        source.setVizEnabled(false);
        QCOMPARE(transport.requests.size(), start + 1);
        QCOMPARE(transport.requests.last().url.path(), "/api/sources/src-3/viz");
        QCOMPARE(transport.requests.last().method, "PUT");
        QCOMPARE(transport.requests.last().body, R"({"enabled":true})");
        QSignalSpy failure(&source, &ProcessingTarget::failed);
        transport.reply(start, 409, R"({"error":{"code":"REFUSED","message":"Refus"}})");
        QCOMPARE(failure.first().first(), "viz");
        QCOMPARE(transport.requests.size(), start + 2);
        QCOMPARE(transport.requests.last().body, R"({"enabled":false})");
    }

    void laneMutationsSendIdentityRevisionAndExplicitChannels()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        SourceListModel sources;
        ProcessingResources resources(&api, &sources);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QQmlEngine engine;
        QObject owner;
        QQmlEngine::setContextForObject(&owner, engine.rootContext());
        const auto done = engine.evaluate("(data, message) => { result = data; error = message }");
        auto verifyRequest = [&](const QString &method, const QString &path, const QJsonObject &body) {
            const auto &request = transport.requests.last();
            QCOMPARE(request.method, method);
            QCOMPARE(request.url.path(), path);
            QCOMPARE(QJsonDocument::fromJson(request.body).object(), body);
            transport.reply(transport.requests.size() - 1, 200, R"({"lane":{"revision":9}})");
        };
        resources.insertLaneStep("b", {{"type", "processing"}, {"stage", "hp"}}, 8, &owner, done);
        verifyRequest("POST", "/api/lanes/b/steps", {{"type", "processing"}, {"stage", "hp"}, {"revision", 8}});
        resources.moveStep("b", "eq", QVariant(), 8, &owner, done);
        verifyRequest("PATCH", "/api/lanes/b/steps/eq", {{"after", QJsonValue::Null}, {"revision", 8}});
        resources.editLaneCut("l", "s", false, 480, 8, &owner, done);
        verifyRequest("DELETE", "/api/lanes/l/steps/s/cuts", {{"hz", 480}, {"revision", 8}});
        resources.replaceLaneStep("l", "s", {{"type", "processing"}, {"stage", "eq"}}, 4, &owner, done);
        verifyRequest("POST", "/api/lanes/l/steps/s/replace",
                      {{"type", "processing"}, {"stage", "eq"}, {"revision", 4}});
        resources.renameLane("b", "Batterie", 5, &owner, done);
        verifyRequest("PATCH", "/api/lanes/b", {{"name", "Batterie"}, {"revision", 5}});
        resources.monitorLane("b", {{"solo", true}}, 8, &owner, done);
        verifyRequest("PATCH", "/api/lanes/b/monitor", {{"solo", true}, {"revision", 8}});
        resources.undoLane("l", "token", 9, &owner, done);
        verifyRequest("POST", "/api/lanes/l/undo", {{"token", "token"}, {"revision", 9}});
        resources.setLaneSpectrum({"b", "low"}, &owner, done);
        verifyRequest("PUT", "/api/lanes/spectrum", {{"points", QJsonArray{"b", "low"}}});
        resources.setLaneSpectrum({}, &owner, done);
        verifyRequest("PUT", "/api/lanes/spectrum", {{"points", QJsonArray{}}});
        const QVariantList map{QVariantMap{{"from", 3}, {"to", 1}}};
        const QVariantList destinations{
            QVariantMap{{"kind", "lane"}, {"laneId", "master"}, {"channelMap", map}, {"levelDb", -6}, {"mute", false}}};
        resources.createBus("Retour", 3, destinations, &owner, done);
        verifyRequest("POST", "/api/lanes",
                      {{"name", "Retour"}, {"width", 3}, {"destinations", QJsonArray::fromVariantList(destinations)}});
        resources.removeBus("l", 9, &owner, done);
        QCOMPARE(transport.requests.last().method, "DELETE");
        QCOMPARE(transport.requests.last().url.query(), "revision=9");
    }

    void circuitLaneRequestsAreScopedByOwner()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        SourceListModel sources;
        ProcessingResources resources(&api, &sources);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QQmlEngine engine;
        QObject live, a, b;
        a.setProperty("modelId", "preset-1");
        b.setProperty("modelId", "preset-2");
        for (auto *owner : {&live, &a, &b})
            QQmlEngine::setContextForObject(owner, engine.rootContext());
        const auto done = engine.evaluate("() => {}");
        resources.readLanes(&a, done);
        QCOMPARE(transport.requests.last().url.query(), "model=preset-1");
        resources.readLane("circuit-entry", &b, done);
        QCOMPARE(transport.requests.last().url.path(), "/api/lanes/circuit-entry");
        QCOMPARE(transport.requests.last().url.query(), "model=preset-2");
        resources.insertLaneStep("transit", {{"type", "effect"}, {"selection", "faust.lowend"}}, 8, &a, done);
        QCOMPARE(transport.requests.last().url.query(), "model=preset-1");
        resources.removeLaneStep("transit", "eq", 9, &b, done);
        QCOMPARE(transport.requests.last().url.query(), "revision=9&model=preset-2");
        resources.setLaneSpectrum({}, &a, done); // Rejected by the API, never sent to live.
        QCOMPARE(transport.requests.last().url.query(), "model=preset-1");
        resources.readLanes(&live, done);
        QVERIFY(transport.requests.last().url.query().isEmpty());
    }

    void processingTargetsShareIdentityAndUseConfirmedGraphs()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        SourceListModel sources;
        sources.setSources(QJsonArray{QJsonObject{{"id", "src-2"}}});
        ProcessingResources resources(&api, &sources);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QPointer<ProcessingTarget> source = qobject_cast<ProcessingTarget *>(resources.source("src-2"));
        QVERIFY(source);
        QCOMPARE(resources.source("src-2"), source.data());
        QVERIFY(!resources.source("src-404"));
        const int before = transport.requests.size();
        source->refresh();
        source->refresh();
        QCOMPARE(transport.requests[before].url.path(), QString("/api/sources/src-2/processing-graph"));
        transport.reply(before + 1, 200, R"([{"stage":"eq"}])");
        transport.reply(before, 200, "[]");
        QCOMPARE(source->graph().size(), 1);
        source->setEnabled("eq", true);
        QCOMPARE(transport.requests.last().method, QString("PATCH"));
        QCOMPARE(transport.requests.last().url.path(), QString("/api/sources/src-2/processing/eq"));
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object(), (QJsonObject{{"enabled", true}}));
        transport.reply(before + 2, 200, "{}");
        source->setField("bandCompressor/low", "thresholdDb", -12);
        QCOMPARE(transport.requests.last().url.path(), QString("/api/sources/src-2/processing/bandCompressor/low"));
        source->resetStage("bandCompressor/low");
        QCOMPARE(transport.requests.last().url.path(),
                 QString("/api/sources/src-2/processing/bandCompressor/low/reset"));
        source->resetLowPassState();
        QCOMPARE(transport.requests.last().url.path(), QString("/api/sources/src-2/processing/lp/reset-state"));
        const int inFlight = transport.requests.size() - 1;
        sources.setSources({});
        QTRY_VERIFY(source.isNull());
        transport.reply(inFlight, 200, "{}");

        auto *cue = qobject_cast<ProcessingTarget *>(resources.output("cue"));
        QVERIFY(cue);
        QCOMPARE(resources.output("cue"), cue);
        cue->setField("mix", "volume", 0.6);
        QCOMPARE(transport.requests.last().url.path(), QString("/api/outputs/cue/mix"));
        cue->setFirstChannel(3);
        const int changing = transport.requests.size() - 1;
        cue->setFirstChannel(5);
        cue->setFirstChannel(7);
        QCOMPARE(transport.requests.size(), changing + 1);
        transport.reply(changing, 200, "{}");
        QCOMPARE(transport.requests.last().url.path(), QString("/api/outputs/cue/channels"));
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object()["firstChannel"].toInt(), 7);
        cue->resetStage("eq");
        QCOMPARE(transport.requests.last().url.path(), QString("/api/outputs/cue/eq/reset"));
        cue->copyMasterToCue();
        QCOMPARE(transport.requests.last().url.path(), QString("/api/outputs/cue/copy-master"));
    }

    void nodeTreeUsesCurrentResponseAndClearsOnDisconnect()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        ScGraphResource tree(ScGraphResource::Kind::NodeTree, &api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        tree.refresh();
        const int first = transport.requests.size() - 1;
        QCOMPARE(transport.requests[first].url.path(), QString("/api/engine/node-tree"));
        tree.refresh();
        tree.refresh();
        QCOMPARE(transport.requests.size(), first + 1);
        transport.reply(first, 200, R"({"rootId":0,"nodes":[]})");
        QCOMPARE(transport.requests.size(), first + 2);
        transport.reply(first + 1, 200, R"({"rootId":0,"nodes":[{"nodeId":8,"parentId":0}]})");
        QCOMPARE(tree.snapshot().value("nodes").toList().size(), 1);
        tree.refresh();
        transport.reply(first + 2, 200, R"({"rootId":0})");
        QVERIFY(!tree.error().isEmpty());
        QVERIFY(tree.snapshot().isEmpty());
        tree.refresh();
        emit channel.disconnected();
        transport.reply(first + 3, 200, R"({"rootId":0,"nodes":[]})");
        QVERIFY(tree.snapshot().isEmpty());
        QVERIFY(tree.error().isEmpty());
    }

    void topologyRetainsItsLastConfirmedRevision()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        ScGraphResource tree(ScGraphResource::Kind::NodeTree, &api);
        ScGraphResource routes(ScGraphResource::Kind::SignalTopology, &api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        tree.refresh();
        routes.refresh();
        const int last = transport.requests.size() - 1;
        QCOMPARE(transport.requests[last].url.path(), QString("/api/signal-topology"));
        transport.reply(
            last, 200,
            R"({"status":"running","revision":"a","capturedAt":"2026-12-03T19:00:00Z","groups":[{"id":"root"}],"nodes":[],"buses":[],"edges":[],"orphans":[]})");
        transport.reply(last - 1, 503, R"({"error":{"code":"BUSY","message":"Indisponible"}})");
        QCOMPARE(tree.error(), QString("Indisponible"));
        QCOMPARE(routes.snapshot().value("groups").toList().size(), 1);
        routes.refresh();
        transport.reply(
            last + 1, 200,
            R"({"status":"stale","revision":null,"capturedAt":null,"groups":[],"nodes":[],"buses":[],"edges":[],"orphans":[]})");
        QCOMPARE(routes.status(), QString("stale"));
        QCOMPARE(routes.snapshot().value("revision").toString(), QString("a"));
        routes.refresh();
        emit channel.textReceived(R"({"type":"stateChanged","data":{"engine":{"status":"stopped"}}})");
        transport.reply(last + 2, 200, R"({"status":"running","groups":[{"id":"master"}]})");
        QCOMPARE(routes.snapshot().value("revision").toString(), QString("a"));
        QCOMPARE(routes.status(), QString("stopped"));
        emit channel.disconnected();
        QCOMPARE(routes.status(), QString("disconnected"));
        QCOMPARE(routes.snapshot().value("revision").toString(), QString("a"));
    }

    void analyzerWaitsForConfirmationAndReleasesPendingOnFailure()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        StateStore store;
        store.attach(&api);
        Analyzer analyzer(&api, &store);
        QSignalSpy started(&analyzer, &Analyzer::started);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{"analyzer":{"state":"stopped"}}})");
        analyzer.start();
        const int request = transport.requests.size() - 1;
        QCOMPARE(transport.requests.last().url.path(), QString("/api/analyzer/start"));
        analyzer.start();
        QCOMPARE(transport.requests.size(), request + 1);
        QVERIFY(analyzer.pending());
        transport.reply(request, 200, R"({"state":"running"})");
        QCOMPARE(started.size(), 1);
        QCOMPARE(analyzer.state().value("state").toString(), QString("stopped"));
        emit channel.textReceived(R"({"type":"analyzerChanged","data":{"state":"running"}})");
        emit channel.textReceived(R"({"type":"masterSpectrum","data":{"mid":[-6]}})");
        QCOMPARE(analyzer.spectrum().value("mid").toList().first().toInt(), -6);
        analyzer.stop();
        QCOMPARE(transport.requests.last().url.path(), QString("/api/analyzer/stop"));
        transport.reply(request + 1, 503, R"({"error":{"code":"BUSY","message":"Occupé"}})");
        QVERIFY(!analyzer.pending());
        QCOMPARE(analyzer.error(), QString("Occupé"));
        QCOMPARE(analyzer.state().value("state").toString(), QString("running"));
        analyzer.dismissError();
        QVERIFY(analyzer.error().isEmpty());
        analyzer.stop();
        emit channel.disconnected();
        QVERIFY(!analyzer.pending());
    }

    void recordingCommandsWaitForStateAndExposeCurrentError()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        StateStore store;
        store.attach(&api);
        Recording rec(&api, &store);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{"recording":{"state":"stopped"}}})");
        rec.start("float");
        int request = transport.requests.size() - 1;
        QCOMPARE(transport.requests[request].url.path(), QString("/api/recording/start"));
        QCOMPARE(QJsonDocument::fromJson(transport.requests[request].body).object()["sampleFormat"].toString(),
                 QString("float"));
        transport.reply(request, 200, R"({"state":"recording"})");
        QCOMPARE(rec.state().value("state").toString(), QString("stopped"));
        emit channel.textReceived(R"({"type":"recordingChanged","data":{"state":"recording"}})");
        QCOMPARE(rec.state().value("state").toString(), QString("recording"));
        rec.pause();
        QCOMPARE(transport.requests[++request].url.path(), QString("/api/recording/pause"));
        QSignalSpy failure(&rec, &Recording::stopFailed);
        rec.stop();
        QCOMPARE(transport.requests[request + 1].url.path(), QString("/api/recording/stop"));
        transport.reply(request + 1, 409, R"({"error":{"code":"BUSY","message":"Occupé"}})");
        transport.reply(request, 200, "{}");
        QCOMPARE(rec.error(), QString("Occupé"));
        QCOMPARE(failure.size(), 1);
        rec.resume();
        QCOMPARE(transport.requests.last().url.path(), QString("/api/recording/resume"));
        QVERIFY(rec.error().isEmpty());
    }

    void actionFailureAppearsInJournalWithoutAdvancingServerCursor()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        EngineLog log(&api);
        log.reportError("Délai dépassé");
        QCOMPARE(log.lastActionError(), QString("Délai dépassé"));
        QCOMPARE(log.rowCount(), 1);
        QCOMPARE(log.data(log.index(0), log.roleNames().key("message")).toString(), log.lastActionError());
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QCOMPARE(transport.requests.last().url.query(), QString("after=0"));
        const auto reply = [&](QByteArray body) {
            transport.reply(transport.requests.size() - 1, 200, body);
        };
        reply(R"({"lastSeq":2,"lines":[{"seq":2}]})");
        log.refresh();
        reply(R"({"lastSeq":0,"lines":[]})");
        reply(R"({"lastSeq":0,"lines":[]})");
        QCOMPARE(log.rowCount(), 1);
        QCOMPARE(log.data(log.index(0), log.roleNames().key("message")).toString(), log.lastActionError());
    }

    void journalRecoversMissingHistoryAndMergesLiveEvents()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        EngineLog log(&api);
        const auto connectApi = [&] {
            emit channel.connected();
            emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        };
        const auto live = [&](int seq) {
            emit channel.textReceived(QString(R"({"type":"engineLog","data":{"seq":%1,"text":"direct"}})").arg(seq));
        };
        const auto reply = [&](int status, QByteArray body) {
            transport.reply(transport.requests.size() - 1, status, body);
        };
        connectApi();
        QCOMPARE(transport.requests.last().url.query(), QString("after=0"));
        live(2);
        reply(200, R"({"lastSeq":2,"lines":[{"seq":1},{"seq":2}]})");
        live(3);
        QCOMPARE(log.rowCount(), 3);
        emit channel.disconnected();
        connectApi();
        QCOMPARE(transport.requests.last().url.query(), QString("after=3"));
        live(5);
        reply(503, R"({"error":{"code":"BUSY","message":"Indisponible"}})");
        QCOMPARE(log.error(), QString("Indisponible"));
        live(6);
        log.refresh();
        QCOMPARE(transport.requests.last().url.query(), QString("after=3"));
        reply(200, R"({"lastSeq":4,"lines":[{"seq":4,"text":"historique"}]})");
        QCOMPARE(log.rowCount(), 6);
        const int message = log.roleNames().key("message");
        QCOMPARE(log.data(log.index(3), message).toString(), QString("historique"));
        QCOMPARE(log.data(log.index(4), message).toString(), QString("direct"));
        log.refresh();
        reply(200, R"({"lastSeq":1,"lines":[]})");
        QCOMPARE(transport.requests.last().url.query(), QString("after=0"));
        reply(200, R"({"lastSeq":1,"lines":[{"seq":1,"text":"redémarrage"}]})");
        QCOMPARE(log.rowCount(), 1);
        QCOMPARE(log.data(log.index(0), message).toString(), QString("redémarrage"));
    }

    void portableReadsOnlySelectedModel()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        int i = transport.requests.size() - 1;
        transport.reply(i, 200,
                        R"([{"id":"a","name":"A","withOutputs":true},{"id":"b","name":"B","withOutputs":true}])");
        QSignalSpy previews(&presets, &Presets::previewRequested);
        presets.preparePortable("a");
        QCOMPARE(transport.requests.last().method, QString("GET"));
        QCOMPARE(transport.requests.last().url.path(), QString("/api/models/a"));
        presets.preparePortable("b");
        transport.reply(i + 1, 400, R"({"error":{"code":"VALIDATION","message":"ancien"}})");
        QCOMPARE(presets.portable()["phase"].toString(), QString("reading"));
        transport.reply(i + 2, 400, R"({"error":{"code":"VALIDATION","message":"VST"}})");
        QCOMPARE(presets.portable()["message"].toString(), QString("VST"));
        presets.preparePortable("b");
        transport.reply(i + 3, 200, R"({"first":[1,3,5,7,1,3],"strips":[]})");
        QCOMPARE(presets.portable()["phase"].toString(), QString("error"));
        const auto revision = QString(64, 'a'), savedRevision = QString(64, 'b');
        const QJsonArray lanes{QJsonObject{{"id", "lane-src-1"}, {"kind", "source"}}};
        auto model = [&](const QJsonObject &graph) {
            return QJsonDocument(QJsonObject{{"columns", QJsonArray{}},
                                             {"id", "a"},
                                             {"maquette", QJsonObject{}},
                                             {"eventRevision", 1},
                                             {"revision", revision},
                                             {"portable", graph}})
                .toJson();
        };
        // A graph in another format is refused with its cause, without opening the preview.
        presets.preparePortable("a");
        transport.reply(i + 4, 200, model(QJsonObject{{"format", "scmixer.mixer.v2"}, {"lanes", lanes}}));
        QCOMPARE(presets.portable()["phase"].toString(), QString("error"));
        QVERIFY(presets.portable()["message"].toString().contains("Graphe portable"));
        QCOMPARE(previews.size(), 0);
        presets.preparePortable("a");
        const auto event = QJsonDocument(QJsonObject{
            {"type", "models.changed"},
            {"data",
             QJsonObject{{"id", "a"},
                         {"revision", 2},
                         {"maquette", QJsonObject{{"revision", revision}, {"layoutRevision", savedRevision}}}}}});
        emit channel.textReceived(QString::fromUtf8(event.toJson()));
        transport.reply(i + 5, 200, model(QJsonObject{{"format", "scmixer.graph.v1"}, {"lanes", lanes}}));
        QCOMPARE(presets.portable()["phase"].toString(), QString("ready"));
        QCOMPARE(previews.size(), 1);
        QCOMPARE(previews.first().first().toString(), QString("A"));
        QCOMPARE(QJsonDocument::fromJson(previews.first().at(1).toByteArray())
                     .object()["portable"]
                     .toObject()["lanes"]
                     .toArray(),
                 lanes);
        QCOMPARE(QJsonDocument::fromJson(previews.first().at(1).toByteArray())
                     .object()["maquette"]
                     .toObject()["layoutRevision"]
                     .toString(),
                 savedRevision);
        presets.dismissPortable();
        QVERIFY(presets.portable().isEmpty());
    }

    void circuitStudioRequiresACompiledGraph()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        transport.reply(transport.requests.size() - 1, 200,
                        R"([{"id":"a","name":"A","deliveryTarget":"vst3","circuit":true}])");
        QSignalSpy previews(&presets, &Presets::previewRequested);
        presets.preparePortable("a");
        QCOMPARE(presets.portable()["id"].toString(), QString("a"));
        QJsonObject model{{"id", "a"}, {"circuit", true}, {"revision", QString(64, 'a')}};
        model["columns"] = QJsonArray{};
        model["maquette"] = QJsonObject{};
        model["problems"] = QJsonArray{"Sortie non raccordée"};
        transport.reply(transport.requests.size() - 1, 200, QJsonDocument(model).toJson());
        QCOMPARE(previews.size(), 0);
        QCOMPARE(presets.portable()["phase"].toString(), QString("error"));
        QCOMPARE(presets.portable()["message"].toString(), QString("Sortie non raccordée"));
        QCOMPARE(presets.portable()["id"].toString(), QString("a"));
        presets.preparePortable("a");
        QJsonArray lanes;
        lanes.append(QJsonObject{{"id", "entry"}, {"kind", "source"}});
        lanes.append(QJsonObject{{"id", "exit"}, {"kind", "output"}});
        model["portable"] = QJsonObject{{"format", "scmixer.graph.v1"}, {"lanes", lanes}};
        model.remove("problems");
        transport.reply(transport.requests.size() - 1, 200, QJsonDocument(model).toJson());
        QCOMPARE(previews.size(), 1);
        QCOMPARE(presets.portable()["phase"].toString(), QString("ready"));
    }

    void identicalMixerReportsExistingModelWithoutRefreshing()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        const auto initial = transport.requests.size();
        presets.saveModel("Mix", true);
        transport.reply(initial, 200, R"({"id":"preset-29","name":"Mix","withOutputs":true,"reused":true})");
        QVERIFY(presets.modelNotice().contains("déjà enregistré"));
        QVERIFY(presets.modelNotice().contains("preset-29"));
        QCOMPARE(transport.requests.size(), initial + 1);
    }

    void savingModelClearsPreviousMaquetteAndExplainsOmittedProbe()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        transport.reply(transport.requests.size() - 1, 200, R"([{"id":"old","name":"Ancien","withOutputs":true}])");
        presets.preparePortable("old");
        transport.reply(transport.requests.size() - 1, 400, R"({"error":{"code":"VALIDATION","message":"Refus"}})");
        QCOMPARE(presets.portable()["phase"].toString(), QString("error"));
        presets.saveModel("Nouvelle copie", false);
        transport.reply(transport.requests.size() - 1, 201, R"({"id":"new","omittedProbes":["lane-old@entry"]})");
        QVERIFY(presets.portable().isEmpty());
        QVERIFY(presets.modelNotice().contains("Nouvelle copie"));
        QVERIFY(presets.modelNotice().contains("1 sonde"));
        QCOMPARE(presets.modelNoticeDetails(), QString("lane-old@entry"));
        QVERIFY(presets.error().isEmpty());
    }

    void auditionUsesBothFilesAndStopsAfterLoading()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        presets.startAudition("preset-2", QDir::temp().filePath("main.wav"), QDir::temp().filePath("key.wav"), 0);
        QCOMPARE(transport.requests.last().url.path(), "/api/models/preset-2/audition");
        auto body = [&]() {
            return QJsonDocument::fromJson(transport.requests.last().body).object();
        };
        QVERIFY(body()["host"].toString().endsWith("main.wav"));
        QVERIFY(body()["key"].toString().endsWith("key.wav"));
        presets.stopAudition();
        QCOMPARE(body()["action"].toString(), "start");
        transport.reply(transport.requests.size() - 1, 204, {});
        QCOMPARE(body()["action"].toString(), "stop");
        transport.reply(transport.requests.size() - 1, 204, {});
        QVERIFY(presets.audition()["phase"].toString().isEmpty());
    }

    void discardedDraftCanCloseAfterEngineRestart()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        QSignalSpy resolved(&presets, &Presets::circuitResolved);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        presets.resolveCircuit("preset-2", "discard");
        transport.reply(transport.requests.size() - 1, 0, {});
        QCOMPARE(resolved.count(), 1);
        QVERIFY(!resolved.takeFirst().at(3).toString().isEmpty());
        for (const QString &action : {QStringLiteral("save"), QStringLiteral("discard")}) {
            presets.resolveCircuit("preset-2", action);
            transport.reply(transport.requests.size() - 1, 404, R"({"error":{"code":"NOT_FOUND","message":"Absent"}})");
            QCOMPARE(resolved.count(), 1);
            QCOMPARE(resolved.takeFirst().at(3).toString().isEmpty(), action == "discard");
        }
    }

    void circuitCreationUsesExplicitTargetAndConfirmedId()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        QSignalSpy opened(&presets, &Presets::circuitCreated);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        const auto first = presets.saveCircuit("VST", "vst3");
        const int request = transport.requests.size() - 1;
        const QVariantMap host{{"name", "VST"}, {"template", "vst3Circuit"}, {"draft", true}};
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().toVariantMap(), host);
        const QVariantList ports{QVariantMap{{"firstChannel", 9}, {"width", 2}}};
        const auto second = presets.saveCircuit("Console", "standalone", "src-3", ports);
        QVariantMap physical{
            {"name", "Console"}, {"template", "standaloneCircuit"}, {"draft", true}, {"sourceId", "src-3"}};
        physical.insert("outputPorts", ports);
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().toVariantMap(), physical);
        QVERIFY(second > first);
        transport.reply(request, 201, R"({"id":"preset-1","deliveryTarget":"vst3","circuit":true})");
        QCOMPARE(opened.size(), 0);
        transport.reply(request + 1, 201, R"({"id":"preset-2","deliveryTarget":"standalone","circuit":true})");
        QCOMPARE(opened.size(), 1);
        QCOMPARE(opened.last().at(0).toULongLong(), second);
        QCOMPARE(opened.last().at(1).toString(), "preset-2");
        QCOMPARE(opened.last().at(2).toString(), "standalone");
        presets.copyCircuit("Variante", "preset-2");
        const QVariantMap copy{
            {"name", "Variante"}, {"template", "circuitCopy"}, {"draft", true}, {"presetId", "preset-2"}};
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().toVariantMap(), copy);
    }

    void physicalCircuitChannelsComeFromTheCurrentInventory()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        PhysicalOutputs physical(&api);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        const int initial = transport.requests.size() - 1;
        QCOMPARE(transport.requests.last().url.path(), "/api/outputs/physical");
        transport.reply(initial, 200, R"({"pairs":[{"channels":[1,2]}],"channels":[1,2,9,10,13]})");
        QCOMPARE(physical.channels().size(), 5);
        QCOMPARE(physical.channels().last().toInt(), 13);
        QCOMPARE(physical.pairs().size(), 1);
        physical.refresh();
        const int stale = transport.requests.size() - 1;
        QVERIFY(physical.channels().isEmpty());
        QCOMPARE(physical.pairs().size(), 1);
        physical.refresh();
        const int current = transport.requests.size() - 1;
        transport.reply(current, 200, R"({"pairs":[],"channels":[1,2]})");
        transport.reply(stale, 200, R"({"pairs":[],"channels":[9,10,13]})");
        QCOMPARE(physical.channels().size(), 2);
        physical.refresh();
        transport.reply(transport.requests.size() - 1, 400, R"({"error":{"code":"VALIDATION","message":"Refus"}})");
        QVERIFY(physical.channels().isEmpty());
        QCOMPARE(physical.error(), QString("Refus"));
        emit channel.disconnected();
        QVERIFY(physical.channels().isEmpty());
    }

    void presetsIgnoreStaleListsAndReportFailedSaves()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        Presets presets(&api);
        QSignalSpy saved(&presets, &Presets::saved);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        const int oldRead = transport.requests.size() - 1;
        const auto ticket = presets.save("Soirée");
        QCOMPARE(transport.requests.last().method, QString("POST"));
        transport.reply(oldRead + 1, 201, R"({"id":"p1"})");
        QCOMPARE(saved.size(), 1);
        QCOMPARE(saved.first().first().toULongLong(), ticket);
        // La liste suit presets.changed, pas la réponse de la commande.
        QCOMPARE(transport.requests.size(), oldRead + 2);
        emit channel.textReceived(R"({"type":"presets.changed","data":{"id":"p1","revision":1}})");
        transport.reply(oldRead + 2, 200, R"([{"id":"p1"}])");
        transport.reply(oldRead, 200, "[]");
        QCOMPARE(presets.list().size(), 1);
        presets.save("Essai");
        transport.reply(oldRead + 3, 409, R"({"error":{"code":"BUSY","message":"Refus"}})");
        QCOMPARE(saved.size(), 1);
        QCOMPARE(presets.error(), QString("Refus"));
        presets.remove("p1");
        QCOMPARE(transport.requests.last().method, QString("DELETE"));
        transport.reply(oldRead + 4, 204, {});
        emit channel.textReceived(R"({"type":"presets.changed","data":{"id":"p1","revision":2,"removed":true}})");
        transport.reply(oldRead + 5, 200, "[]");
        QVERIFY(presets.list().isEmpty());
        QSignalSpy probes(&presets, &Presets::probesLoaded);
        QVariantList rows{QVariantMap{{"point", "lane-master@entry"}, {"mode", "history"}}};
        presets.saveModel("Analyse", false, rows);
        QCOMPARE(QJsonDocument::fromJson(transport.requests.last().body).object().value("probes").toVariant().toList(),
                 rows);
        transport.reply(oldRead + 6, 201, R"({"id":"p2"})");
        presets.load("p2");
        transport.reply(oldRead + 7, 409, R"({"error":{"code":"BUSY","message":"Refus"}})");
        presets.load("p1");
        transport.reply(oldRead + 8, 200, R"({})");
        QCOMPARE(probes.size(), 0);
        presets.load("p2");
        transport.reply(oldRead + 9, 200, R"({"probes":[{"point":"lane-master@entry","mode":"history"}]})");
        QCOMPARE(probes.size(), 0);
        emit channel.textReceived(
            R"({"type":"modelProbes","data":{"probes":[{"point":"lane-master@entry","mode":"history"}]}})");
        QCOMPARE(probes.size(), 1);
        QCOMPARE(probes.first().first().toList(), rows);
    }

    void benchUsesConfirmedValuesAndKeepsPendingEdits()
    {
        FakeTransport transport;
        FakeChannel channel;
        ApiClient api(QUrl("http://127.0.0.1"), &transport, &channel);
        StateStore store;
        QFile file(QStringLiteral(DESKTOP_FIXTURES "/parameters.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        store.applyParameters(QJsonDocument::fromJson(file.readAll()).object());
        store.applyState({{"engine", QJsonObject{{"status", "running"}}}});
        Benches benches(&api, &store);
        emit channel.connected();
        emit channel.textReceived(R"({"type":"stateChanged","data":{}})");
        QCOMPARE(transport.requests.last().url.path(), QString("/api/benches/eq"));
        transport.reply(transport.requests.size() - 1, 200, R"({"running":false})");
        benches.startEq();
        const auto start = transport.requests.last();
        QCOMPARE(start.method, QString("POST"));
        QCOMPARE(start.url.path(), QString("/api/benches/eq/start"));
        const auto defaults = QJsonDocument::fromJson(start.body).object();
        QCOMPARE(defaults["method"].toString(), QString("threeBand"));
        QCOMPARE(defaults["parameters"].toObject()["low"].toDouble(), 0.5);
        QVERIFY(!benches.eqState().value("running").toBool());
        const QByteArray initial
            = R"({"running":true,"method":"threeBand","parameters":{"low":0.5,"mid":0.5,"high":0.5}})";
        transport.reply(transport.requests.size() - 1, 200, initial);
        benches.setEq("low", 0.2);
        int current = transport.requests.size() - 1;
        benches.setEq("mid", 0.7);
        benches.setEq("high", 0.8);
        QCOMPARE(transport.requests.size(), current + 1);
        transport.reply(current, 400, R"({"error":{"code":"VALIDATION","message":"Refus"}})");
        QCOMPARE(transport.requests.size(), current + 2);
        const auto params = QJsonDocument::fromJson(transport.requests.last().body).object()["parameters"].toObject();
        QCOMPARE(params["low"].toDouble(), 0.5);
        QCOMPARE(params["mid"].toDouble(), 0.7);
        QCOMPARE(params["high"].toDouble(), 0.8);
        benches.stopEq();
        transport.reply(++current, 200, initial);
        QCOMPARE(transport.requests.last().url.path(), QString("/api/benches/eq/stop"));
        emit channel.disconnected();
        transport.reply(++current, 200, initial);
        QVERIFY(benches.eqState().isEmpty());
    }
};
QTEST_GUILESS_MAIN(TestResources)
#include "tst_resources.moc"
