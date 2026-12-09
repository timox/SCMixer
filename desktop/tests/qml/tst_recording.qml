import SCMixer.Actions
import QtQuick
import QtTest
import "../../qml/panels"

Item {
    width: 900
    height: 100

    Connections {
        target: GlobalActions
        function onStopRequested() { model.calls.push({action:"stop"}) }
        function onPauseRequested() { model.calls.push({action:"pause"}) }
    }
    QtObject {
        id: model
        property var calls: []
        readonly property var state: testStore.recording
        property string error: ""
        function start(format) { calls.push({action:"start", sampleFormat:format}) }
        function resume() { calls.push({action:"resume"}) }
    }

    RecordBar { id: rec; width: 900; resource: model; store: testStore; connected: true }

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
    function recording(over) {
        var r = { state: "stopped", file: null, sampleFormat: null, sampleRate: null, channels: 2,
                  recordedSeconds: 0, bytes: 0, stopReason: null, error: null };
        for (var k in over)
            r[k] = over[k];
        return r;
    }
    function setRunning(rec) {
        var state = JSON.parse(JSON.stringify(stateFixture));
        state.engine.status = "running";
        state.recording = rec;
        testBridge.applyState(state);
    }

    TestCase {
        name: "Enregistrement"
        when: windowShown

        function init() { testBridge.reset(); model.calls = []; model.error = ""; }

        function test_timoxShowsPendingActivationAndPid() {
            var state = JSON.parse(JSON.stringify(stateFixture));
            state.engine.status = "waitingTimox";
            state.engine.scsynthPid = 7003;
            testBridge.applyState(state);
            compare(rec.timoxInfo, "TimoxVasio · activation des entrées en attente · PID 7003");
            verify(child(rec, "timox-info").visible);
            verify(!child(rec, "rec-start").enabled);
        }

        function test_stoppedOnlyStartEnabled() {
            setRunning(recording({}));
            verify(child(rec, "rec-start").enabled);
            verify(child(rec, "rec-format").enabled);
            verify(!child(rec, "rec-pause").enabled);
            verify(!child(rec, "rec-resume").enabled);
            verify(!child(rec, "rec-stop").enabled);
        }

        function test_startNeedsRunningEngine() {
            var state = JSON.parse(JSON.stringify(stateFixture));
            state.engine.status = "stopped";
            state.recording = recording({});
            testBridge.applyState(state);
            verify(!child(rec, "rec-start").enabled);
        }

        function test_startSendsChosenFormat() {
            setRunning(recording({}));
            var format = child(rec, "rec-format");
            compare(format.currentValue, "int24", "24 bits par défaut");
            format.currentIndex = 2;
            child(rec, "rec-start").clicked();
            compare(model.calls[model.calls.length - 1].sampleFormat, "float");
        }

        function test_recordingAndPausedCommands() {
            setRunning(recording({ state: "recording", sampleFormat: "int24", sampleRate: 48000 }));
            verify(child(rec, "rec-pause").enabled);
            verify(child(rec, "rec-stop").enabled);
            verify(!child(rec, "rec-format").enabled);
            verify(!child(rec, "rec-start").enabled);
            child(rec, "rec-pause").clicked();
            compare(model.calls[model.calls.length - 1].action, "pause");
            testBridge.applyEvent("recordingChanged", recording({ state: "paused", sampleFormat: "int24", sampleRate: 48000 }));
            verify(child(rec, "rec-resume").enabled);
            verify(!child(rec, "rec-pause").enabled);
            child(rec, "rec-resume").clicked();
            compare(model.calls[model.calls.length - 1].action, "resume");
            child(rec, "rec-stop").clicked();
            compare(model.calls[model.calls.length - 1].action, "stop");
        }

        function test_statusShowsPublishedValues() {
            setRunning(recording({ state: "recording", recordedSeconds: 65, bytes: 12500000,
                                file: "C:/x/2026-11-06_21-04-33_master.wav", sampleFormat: "int24", sampleRate: 48000 }));
            var text = child(rec, "rec-status").text;
            verify(text.indexOf("0:01:05") >= 0, text);
            verify(text.indexOf("12.5 Mo") >= 0, text);
            verify(text.indexOf("2026-11-06_21-04-33_master.wav") >= 0, text);
            verify(text.indexOf("C:/x") < 0, "nom seul : " + text);
        }

        function test_stopReasonShown() {
            setRunning(recording({ state: "stopped", stopReason: "sizeLimit", file: "C:/x/a.wav", sampleFormat: "float", sampleRate: 48000 }));
            verify(child(rec, "rec-status").text.indexOf("taille limite atteinte") >= 0, child(rec, "rec-status").text);
            testBridge.applyEvent("recordingChanged", recording({ stopReason: "error", error: "Espace disque insuffisant." }));
            verify(child(rec, "rec-status").text.indexOf("erreur : Espace disque insuffisant.") >= 0, child(rec, "rec-status").text);
        }

        function test_requestErrorShown() {
            setRunning(recording({}));
            model.error = "Le fichier existe déjà.";
            compare(child(rec, "rec-error").text, "Le fichier existe déjà.");
        }
    }
}
