import QtQuick
import QtTest
import "../../qml/tabs"
import "../../qml/panels"

Item {
    width: 1400
    height: 900

    QtObject {
        id: fakeApi
        property var calls: []
        signal requestFailed(string method, string path, string code, string message)
        signal responseReceived(string method, string path, var body)
        signal eventReceived(string type, var data)
        function get(path) { calls.push({ method: "GET", path: path }); }
        function put(path, body) { calls.push({ method: "PUT", path: path, body: body }); }
        function post(path, body) { calls.push({ method: "POST", path: path, body: body }); }
        function del(path) { calls.push({ method: "DELETE", path: path }); }
    }

    QtObject {
        id: benchesModel
        property int starts: 0
        property var eqState: ({running:false})
        property var compressorResult: ({})
        property bool compressorRunning: false
        property string error: ""
        function startEq() { ++starts }
    }
    QtObject {
        id: presetModel
        property var list: []
        property string error: ""
        property string loaded: ""
        signal saved(double request, string name)
        function save(name) { return 7 }
        function load(id) { loaded = id }
        function refresh() {}
    }
    PresetsTab { id: presets; width: 700; height: 400; resource: presetModel }
    EngineTab { id: engineTab; benches: benchesModel; y: 400; width: 1400; height: 500; client: fakeApi; store: testStore }
    EngineBar { id: bar; x: 700; width: 700; client: fakeApi; store: testStore; connected: true; baseUrl: "http://127.0.0.1:3100" }
    LogTab { id: logTab; x: 700; y: 40; width: 700; height: 360; client: fakeApi }

    function child(item, name) {
        if (!item)
            return null;
        if (item.objectName === name)
            return item;
        for (var i = 0; i < item.children.length; ++i) {
            var found = child(item.children[i], name);
            if (found)
                return found;
        }
        return null;
    }
    function gets(path) { return fakeApi.calls.filter(function (c) { return c.method === "GET" && c.path === path; }).length; }
    function posts(path) { return fakeApi.calls.filter(function (c) { return c.method === "POST" && c.path === path; }).length; }
    function engineState(status, audioClock) {
        var state = JSON.parse(JSON.stringify(stateFixture));
        state.engine.status = status;
        state.engine.audioClock = audioClock;
        return state;
    }

    TestCase {
        name: "PresetsMoteur"
        when: windowShown

        function init() { testBridge.reset(); fakeApi.calls = []; }

        function test_alerteInsertIdentifieSourceEtInstance() {
            const state = engineState("running", {});
            const source = state.sources[1];
            source.inserts = [{instanceId: "55921b01-abcd", name: "Piano", status: "unresponsive"}];
            testBridge.applyState(state);
            const alert = child(bar, "vst-global-alert");
            tryVerify(() => alert.visible && alert.text.includes("Chaîne sans réponse"));
            verify(alert.text.includes(source.name) && alert.text.includes("Piano") && alert.text.includes("55921b01"));
            compare(testStore.insertFailures[0].sourceId, source.id);
            source.inserts[0].status = "active";
            testBridge.applyState(state);
            tryVerify(() => !alert.visible);
            source.inserts[0].status = "failed";
            testBridge.applyState(state);
            tryVerify(() => alert.visible && alert.text.includes("Incident VST3"));
            source.inserts[0].status = "ejected";
            testBridge.applyState(state);
            tryVerify(() => alert.visible && alert.text.includes("éjecté") && alert.text.includes("à confirmer"));
            source.inserts[0].directConfirmed = true;
            testBridge.applyState(state);
            tryVerify(() => alert.visible && alert.text.includes("Chemin direct confirmé"));
            delete source.inserts;
            testBridge.applyState(state);
            tryVerify(() => !alert.visible);
        }

        function test_journalEnColonneEtroite() {
            const previousWidth = logTab.width;
            try {
                logTab.width = 335;
                const caption = findChild(logTab, "journal-count");
                const action = findChild(logTab, "button-follow");
                tryVerify(() => caption.x + caption.width <= action.x && caption.contentWidth <= caption.width);
            } finally {
                logTab.width = previousWidth;
            }
        }

        function test_moteurEnColonneEtroite() {
            const previousWidth = engineTab.width;
            const previousHeight = engineTab.height;
            try {
                engineTab.width = 335;
                engineTab.height = 140;
                const viewport = findChild(engineTab, "engine-scroll");
                const sections = findChild(engineTab, "engine-sections");
                tryCompare(sections, "columns", 1);
                tryVerify(() => viewport.contentHeight > viewport.availableHeight);
                tryVerify(() => engineTab.restartButton.mapToItem(viewport, engineTab.restartButton.width, 0).x <= viewport.width);
                engineTab.width = 1200;
                tryCompare(sections, "columns", 2);
            } finally {
                engineTab.width = previousWidth;
                engineTab.height = previousHeight;
            }
        }

        function test_saveKeepsDraftAcrossRefusalAndOtherResponses() {
            const field = child(presets, "field-preset-name");
            field.text = "Soirée";
            child(presets, "button-save").toggled(true);
            presetModel.error = "Connexion interrompue";
            compare(field.text, "Soirée");
            presetModel.saved(6, "Soirée");
            compare(field.text, "Soirée");
            field.text = "Nouveau nom";
            presetModel.saved(7, "Soirée");
            compare(field.text, "Nouveau nom");
        }

        function test_applyNeedsConfirmation() {
            presetModel.loaded = "";
            presetModel.list = [{ id: "preset-1", name: "Soirée", createdAt: "2026-11-06T00:00:00.000Z" }];
            tryVerify(function () { return child(presets.list, "preset-preset-1") !== null; });
            var apply = child(child(presets.list, "preset-preset-1"), "apply");
            apply.toggled(true);
            compare(presetModel.loaded, "", "aucun appel sans confirmation");
            verify(apply.armed);
            apply.toggled(true);
            compare(presetModel.loaded, "preset-1");
        }

        function test_restoringDisablesLifecycle() {
            testBridge.applyState(engineState("restoring", null));
            verify(!engineTab.startButton.enabled);
            verify(!engineTab.stopButton.enabled);
            verify(!engineTab.restartButton.enabled);
            testBridge.applyState(engineState("stopped", null));
            verify(engineTab.startButton.enabled);
            verify(!engineTab.stopButton.enabled);
            engineTab.startButton.toggled(true);
            compare(posts("/api/engine/start"), 1);
        }

        function test_clockReadOnly() {
            testBridge.applyState(engineState("stopped", null));
            verify(engineTab.clockText.indexOf("moteur arrêté") >= 0, engineTab.clockText);
            compare(child(engineTab, "control-sampleRate"), null);
            compare(child(engineTab, "control-bufferFrames"), null);
            testBridge.applyState(engineState("running", { sampleRate: 48000, bufferFrames: 512 }));
            verify(engineTab.clockText.indexOf("48000 Hz") >= 0 && engineTab.clockText.indexOf("512") >= 0, engineTab.clockText);
        }

        function test_waitingTimoxAllowsStop() {
            testBridge.applyState(engineState("waitingTimox", null));
            verify(engineTab.stopButton.enabled);
            verify(child(bar, "bar-stop").enabled);
            verify(!engineTab.restartButton.enabled);
            verify(!child(bar, "bar-restart").enabled);
            child(bar, "bar-stop").clicked();
            engineTab.stopButton.toggled(true);
            compare(posts("/api/engine/stop"), 2);
        }

        function test_startErrorShownAsReturned() {
            testBridge.applyState(engineState("stopped", null));
            fakeApi.requestFailed("POST", "/api/engine/start", "TIMOXVASIO_NOT_READY", "TimoxVasio n'est pas prêt : transport arrêté.");
            compare(engineTab.errorText, "TimoxVasio n'est pas prêt : transport arrêté.");
        }

        function test_eqBenchSendsStartIntent() {
            testBridge.applyState(engineState("running", { sampleRate: 48000, bufferFrames: 512 }));
            const before = benchesModel.starts;
            child(engineTab, "button-eq-bench").toggled(true);
            compare(benchesModel.starts, before + 1);
            verify(!child(engineTab, "button-eq-bench").checked);
        }

        function test_engineBarCommandsFollowStatus() {
            testBridge.applyState(engineState("stopped", null));
            verify(child(bar, "bar-start").enabled);
            verify(!child(bar, "bar-stop").enabled);
            verify(!child(bar, "bar-reset-all").enabled, "RAZ globale impossible moteur arrêté");
            child(bar, "bar-start").clicked();
            compare(posts("/api/engine/start"), 1);
            testBridge.applyState(engineState("running", { sampleRate: 48000, bufferFrames: 512 }));
            verify(!child(bar, "bar-start").enabled);
            child(bar, "bar-restart").clicked();
            compare(posts("/api/engine/restart"), 1);
            child(bar, "bar-stop").clicked();
            compare(posts("/api/engine/stop"), 1);
            verify(child(bar, "engine-status").text.indexOf("en marche") >= 0, child(bar, "engine-status").text);
            fakeApi.requestFailed("POST", "/api/engine/stop", "ENGINE_BUSY", "Le moteur change d'état.");
            compare(bar.errorText, "Le moteur change d'état.");
        }

        function test_globalResetNeedsConfirmation() {
            testBridge.applyState(engineState("running", { sampleRate: 48000, bufferFrames: 512 }));
            var reset = child(bar, "bar-reset-all");
            reset.toggled(true);
            compare(posts("/api/processing/reset"), 0, "aucun appel sans confirmation");
            verify(reset.armed);
            reset.toggled(true);
            compare(posts("/api/processing/reset"), 1);
        }

        function test_logLoadsThenAppendsEventsOnce() {
            logTab.lines.clear();
            logTab.lastSeq = 0;
            logTab.connected = false;
            logTab.connected = true;
            compare(gets("/api/engine/log?after=0"), 1);
            fakeApi.responseReceived("GET", "/api/engine/log?after=0", { lastSeq: 2, lines: [
                { seq: 1, time: "2026-11-06T10:00:00.000Z", stream: "service", text: "moteur running" },
                { seq: 2, time: "2026-11-06T10:00:01.000Z", stream: "stdout", text: "MX-SIZING {}" }] });
            compare(logTab.lines.count, 2);
            fakeApi.eventReceived("engineLog", { seq: 2, time: "2026-11-06T10:00:01.000Z", stream: "stdout", text: "MX-SIZING {}" });
            fakeApi.eventReceived("engineLog", { seq: 3, time: "2026-11-06T10:00:02.000Z", stream: "stderr", text: "ERROR: x" });
            compare(logTab.lines.count, 3, "ligne déjà affichée ignorée");
            compare(logTab.lines.get(2).message, "ERROR: x");
            logTab.connected = false;
            logTab.connected = true;
            compare(gets("/api/engine/log?after=3"), 1, "reconnexion : reprise après la dernière ligne");
            fakeApi.requestFailed("GET", "/api/engine/log?after=3", "NETWORK", "Délai dépassé");
            compare(logTab.lines.count, 3);
            compare(logTab.loadError, "Délai dépassé");
            const retry = findChild(logTab, "journal-retry");
            verify(retry.visible);
            mouseClick(retry);
            compare(gets("/api/engine/log?after=3"), 2);
            fakeApi.eventReceived("engineLog", {seq: 5, time: "", stream: "service", text: "direct"});
            fakeApi.responseReceived("GET", "/api/engine/log?after=3", {lastSeq: 4, lines: [
                {seq: 4, time: "", stream: "service", text: "historique"}]});
            compare(logTab.lines.get(3).message, "historique");
            compare(logTab.lines.get(4).message, "direct");
            logTab.reload();
            fakeApi.responseReceived("GET", "/api/engine/log?after=5", {lastSeq: 1, lines: []});
            compare(gets("/api/engine/log?after=0"), 2);
            fakeApi.responseReceived("GET", "/api/engine/log?after=0", {lastSeq: 1, lines: [
                {seq: 1, time: "", stream: "service", text: "nouveau processus"}]});
            compare(logTab.lines.count, 1);
            compare(logTab.lines.get(0).message, "nouveau processus");
        }
    }
}
