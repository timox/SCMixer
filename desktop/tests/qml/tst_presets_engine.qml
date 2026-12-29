import QtQuick
import QtTest
import "../../qml/tabs"
import "../../qml/controls/EngineStatus.js" as EngineStatus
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
        property var portable: ({})
        property int dispatched: 0
        function preparePortable(key) { portable = {name:key, phase:"ready", message:"Profil"} }
        function dismissPortable() { portable = {} }
        function dismissError() { error = "" }
        property string loaded: ""
        signal saved(double request, string name)
        signal circuitCreated(double request, string id, string target, string name)
        property var circuitRequest: ({})
        function saveCircuit(name, target, sourceId, ports) {
            circuitRequest = {name,target,sourceId,ports}
            return 11
        }
        function copyCircuit(name,id) {
            circuitRequest = {name,id}
            return 12
        }
        property string modelName: ""
        property bool decks: false
        property string mixerId: ""
        function saveMixer(name,id) { mixerId = id; modelName = name; return 9 }
        function save(name) { return 7 }
        function saveModel(name, dj) { modelName = name; decks = dj; return 8 }
        property var vstRequest: ({})
        function saveEffects(name, width, effects, standalone) { vstRequest = {name:name, width:width, effects:effects, standalone:standalone}; return 10 }
        function load(id) { loaded = id }
        function refresh() {}
    }
    QtObject {
        id: physicalInventory
        property var channels: []
        property string error: ""
        property int reads: 0
        function refresh() { ++reads; channels = [] }
    }
    PresetsTab {
        id: presets
        width: 700; height: 400
        resource: presetModel
        physicalOutputs: physicalInventory
        property var opened: null
        onCircuitRequested: (id,target,name) => opened = {id,target,name}
    }
    QtObject {
        id: engineCommands
        signal panicFailed(string message)
        property var done
        property var selected
        function audio(action, fields, owner, callback) {
            if (action === "select") selected = fields
            if (action === "wasapi-list") {
                callback(true, "", JSON.stringify({
                    outputs: [{id:"out", name:"Sortie USB", interface:"usb", channels:2}],
                    inputs: [{id:"in", name:"Entrée USB", interface:"usb", channels:8},
                             {id:"in-2", name:"Autre interface", interface:"built-in", channels:2}]
                }))
                return
            }
            callback(true,"",JSON.stringify(action === "list" ? {drivers:["USB"]} : {inputs:4, outputs:2, sampleRate:48000, bufferFrames:128}))
        }
        function send(action, callback) { fakeApi.post("/api/engine/" + action, {}); done = callback }
        function start(owner, callback) { send("start", callback) }
        function stop(owner, callback) { send("stop", callback) }
        function restart(owner, callback) { send("restart", callback) }
        function resetProcessing(owner, callback) { fakeApi.post("/api/processing/reset", {}); done = callback }
    }
    EngineTab { id: engineTab; notifications: logModel; benches: benchesModel; y: 400; width: 1400; height: 500; commands: engineCommands; store: testStore }
    QtObject { id: recordingErrors; signal stopFailed(string message) }
    EngineBar { id: bar; notifications: logModel; recordingResource: recordingErrors; x: 700; width: 700; commands: engineCommands; store: testStore; connected: true }
    // Lot 4 : l'état du moteur quitte la barre d'outils pour la barre d'état.
    StatusBar { id: statusBar; y: 360; width: 1400; store: testStore; connected: true }
    ListModel {
        id: logModel
        property string lastActionError: ""
        function reportError(message) {
            lastActionError = message
            append({seq: 0, time: "2026-12-04T12:34:56.789", stream: "error", message: message})
        }
        property string error: ""
        property bool loading: false
        property int retries: 0
        function refresh() { ++retries }
    }
    LogTab { id: logTab; x: 700; y: 40; width: 700; height: 360; resource: logModel }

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
            tryVerify(() => alert.visible && alert.text.includes("Chaîne sans réponse") && alert.text.includes("redémarrer le moteur"));
            verify(alert.text.includes(source.name) && alert.text.includes("Piano") && alert.text.includes("55921b01"));
            compare(testStore.insertFailures[0].sourceId, source.id);
            source.inserts[0].status = "active";
            testBridge.applyState(state);
            tryVerify(() => !alert.visible);
            source.inserts[0].status = "failed";
            testBridge.applyState(state);
            tryVerify(() => alert.visible && alert.text.includes("Incident VST3"));
            testBridge.applyState(state);
            tryVerify(() => alert.visible && alert.text.includes("à confirmer"));
            source.inserts[0].directConfirmed = true;
            testBridge.applyState(state);
            tryVerify(() => alert.visible && alert.text.includes("Chemin direct confirmé"));
            delete source.inserts;
            testBridge.applyState(state);
            tryVerify(() => !alert.visible);
        }

        function test_routingLane() {
            compare(logTab.routingLane("Erreur de routage · couloir : src-4"), "src-4")
            compare(logTab.routingLane('Routing error {"laneId":"master"}'), "master")
            compare(logTab.routingLane("Erreur de routage TimoxVasio"), "")
            compare(logTab.routingLane("Enregistrement du couloir src-4"), "")
        }

        function test_journalEnColonneEtroite() {
            const previousWidth = logTab.width;
            try {
                logTab.width = 335;
                const caption = findChild(logTab, "journal-count");
                const action = findChild(logTab, "button-follow");
                tryVerify(() => caption.mapToItem(logTab, 0, caption.height).y <= action.mapToItem(logTab, 0, 0).y
                          && caption.contentWidth <= caption.width && action.mapToItem(logTab, action.width, 0).x <= logTab.width);
            } finally {
                logTab.width = previousWidth;
            }
        }

        function test_audioLatenciesAndExpectedInputs() {
            const state = engineState("running", {})
            Object.assign(state.engine, {inputLatencyMs: 0, outputLatencyMs: null, expectedInputChannels: [1, 3, 4, 5, 8]})
            testBridge.applyState(state)
            compare(child(engineTab, "diagnostic-audio-4").text, "0 ms")
            compare(child(engineTab, "diagnostic-audio-5").text, "Indisponible")
            compare(child(engineTab, "diagnostic-audio-6").text, "1, 3–5, 8")
            state.engine.expectedInputChannels = []
            testBridge.applyState(state)
            compare(child(engineTab, "diagnostic-audio-6").text, "Aucune")
            delete state.engine.expectedInputChannels
            testBridge.applyState(state)
            compare(child(engineTab, "diagnostic-audio-6").text, "Indisponible")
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

        function test_newCircuitUsesConfirmedIdentity() {
            presets.opened = null
            presetModel.circuitRequest = ({})
            presetModel.list = []
            const dialog = presets.circuitCreationDialog
            try {
                child(presets, "open-vst3-chain-editor").clicked()
                tryCompare(dialog, "visible", true)
                child(dialog.contentItem, "circuit-name").text = "Circuit VST"
                child(dialog.footer, "create-circuit-confirm").clicked()
                compare(presetModel.circuitRequest, {name:"Circuit VST",target:"vst3",sourceId:"",ports:[]})
                compare(presets.opened, null)
                presetModel.circuitCreated(10,"preset-old","vst3","Autre")
                compare(presets.opened, null)
                presetModel.circuitCreated(11,"preset-42","vst3","Circuit VST")
                compare(presets.opened,{id:"preset-42",target:"vst3",name:"Circuit VST"})
                presetModel.list = [{id:"preset-8",name:"Collection",deliveryTarget:"vst3",circuitTemplate:true}]
                child(presets, "open-vst3-chain-editor").clicked()
                tryCompare(dialog,"visible", true)
                child(dialog.contentItem,"circuit-name").text = "Copie"
                child(dialog.contentItem,"circuit-copy").currentIndex = 0
                child(dialog.footer,"create-circuit-confirm").clicked()
                compare(presetModel.circuitRequest,{name:"Copie",id:"preset-8"})
                presetModel.circuitCreated(12,"preset-43","vst3","Copie")
                compare(presets.opened.id,"preset-43")
            } finally {
                dialog.close()
                presetModel.list = []
            }
        }

        function test_standaloneCircuitUsesReportedIndividualChannels() {
            presets.opened = null
            presetModel.circuitRequest = ({})
            presets.circuitSources = [{id:"src-1",name:"Source",width:2}]
            presetModel.list = []
            physicalInventory.channels = [1,2]
            physicalInventory.reads = 0
            const dialog = presets.circuitCreationDialog
            try {
                child(presets, "open-standalone-chain-editor").clicked()
                tryCompare(dialog, "visible", true)
                compare(physicalInventory.reads, 1)
                compare(presets.availableOutputChannels, [])
                child(dialog.contentItem,"circuit-name").text = "Console"
                child(dialog.contentItem,"circuit-source").currentIndex = 0
                physicalInventory.channels = [1,2,9,10,13]
                const first = child(dialog.contentItem, "circuit-port-first")
                const width = child(dialog.contentItem, "circuit-port-width")
                const add = child(dialog.contentItem, "circuit-add-port")
                first.text = "10"
                width.text = "2"
                verify(!add.enabled)
                first.text = "9"
                verify(add.enabled)
                add.clicked()
                compare(dialog.ports, [{firstChannel:9,width:2}])
                const confirm = child(dialog.footer, "create-circuit-confirm")
                verify(confirm.enabled)
                physicalInventory.channels = [1,2]
                verify(!confirm.enabled)
                physicalInventory.channels = [1,2,9,10,13]
                confirm.clicked()
                compare(presetModel.circuitRequest, {name:"Console",target:"standalone",sourceId:"src-1",ports:[{firstChannel:9,width:2}]})
                presetModel.circuitCreated(11,"preset-44","standalone","Console")
                compare(presets.opened.id, "preset-44")
            } finally {
                dialog.close()
                presets.circuitSources = []
                physicalInventory.channels = []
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

        function test_mixerByInput() {
            presetModel.loaded = ""
            const combo = child(presets,"mixer-source")
            presets.mixers = [{id:"src-8",name:"DJ",count:4,pairs:"9–10, 11–12, 13–14, 15–16"}]
            try {
                combo.currentIndex = 1
                verify(combo.currentText.includes("15–16"))
                child(presets,"create-mix").clicked()
                compare(presetModel.mixerId,"src-8")
                compare(presetModel.loaded,"")
            } finally { combo.currentIndex = 0; presets.mixers = [] }
        }

        function test_modelsRequireSeparateApply() {
            presetModel.loaded = "";
            var field = child(presets, "field-preset-name");
            field.text = "Soirée";
            child(presets, "create-mix").clicked();
            verify(presetModel.decks);
            compare(presetModel.modelName, "Soirée");
            compare(field.text, "Soirée");
            child(presets, "save-model").clicked();
            verify(!presetModel.decks);
            compare(presetModel.modelName, "Soirée");
            compare(presetModel.loaded, "");
        }

        function test_targetDraftsAndLateSave() {
            const target = child(presets, "model-delivery-target")
            const field = child(presets, "field-preset-name")
            try {
                field.text = "Soirée"
                child(presets, "save-model").clicked()
                presetModel.preparePortable("standalone")
                target.currentIndex = 1
                compare(field.text, "")
                verify(!presets.buildInfo.phase)
                field.text = "Soirée"
                presetModel.saved(8, "Soirée")
                compare(field.text, "Soirée")
                field.text = "Concert"
                target.currentIndex = 0
                compare(field.text, "Soirée")
                target.currentIndex = 1
                compare(field.text, "Concert")
            } finally {
                field.clear()
                target.currentIndex = 0
                field.clear()
            }
        }

        function test_vst3CreationUsesFilteredLibrary() {
            const target = child(presets, "model-delivery-target")
            const field = child(presets, "field-preset-name")
            presets.parameters = {
                source: {
                    inputCompressor: {vst3Effect:{name:"Sidechain",variantId:"inputCompressor",sidechainWidth:1}},
                    lp: {scDsp: {
                        warm:{name:"Warm Channel",variantId:"warm",vst3:true},
                        volume:{name:"Volume seul",variantId:"volume",vst3:true,hostGainMax:true},
                        low:{name:"Low End",variantId:"faust.lowend",vst3:true,engine:"faust",inputs:2,outputs:2,
                            profiles:["Tight Kick","Deep Bass"], lfoTargets:[
                                {parameter:"mix",depthControl:"modDepth_mix",min:-100,max:100,unit:"%"},
                                {parameter:"punch",depthControl:"modDepth_punch",min:-15,max:15,unit:"dB"}
                            ]},
                        file:{name:"FilePlayer",variantId:"file"}
                    }}
                },
                output: {eq:{vst3Effect:{name:"Égaliseur paramétrique",variantId:"output.eq",width:2}}}
            }
            try {
                target.currentIndex = 1
                verify(!child(presets, "button-save").visible)
                verify(!child(presets, "save-model").visible)
                field.text = "Warm"
                const library = child(presets, "vst3-dsp-library")
                compare(library.count, 5)
                library.currentIndex = library.find("Warm Channel")
                const configure = child(presets, "vst3-configure-lfo")
                verify(!configure.visible)
                child(presets, "vst3-add-dsp").clicked()
                library.currentIndex = library.find("Low End")
                const profile = child(presets, "vst3-dsp-profile")
                compare(profile.count, 3)
                profile.currentIndex = 2
                const addLfo = child(presets, "vst3-add-modulation")
                const rate = child(presets, "vst3-modulation-rate")
                const depth = child(presets, "vst3-modulation-depth")
                const parameter = child(presets, "vst3-modulation-parameter")
                configure.clicked()
                verify(child(presets, "vst3-modulation-sheet").visible)
                verify(!addLfo.enabled)
                parameter.currentIndex = parameter.find("mix")
                compare(rate.validator.locale, "C")
                compare(depth.validator.locale, "C")
                rate.text = "0.5"
                depth.text = "-101"
                verify(!addLfo.enabled)
                depth.text = "-20"
                verify(addLfo.enabled)
                addLfo.clicked()
                child(presets, "vst3-configure-envelope").clicked()
                compare(parameter.count, 1)
                compare(parameter.currentText, "punch")
                rate.text = "3.25"
                depth.text = "-5.5"
                const release = child(presets, "vst3-modulation-release")
                verify(release.visible)
                verify(!addLfo.enabled)
                release.text = "100.25"
                verify(addLfo.enabled)
                addLfo.clicked()
                verify(!configure.visible)
                child(presets, "vst3-add-dsp").clicked()
                library.currentIndex = library.find("Sidechain")
                child(presets, "vst3-add-parallel-dsp").clicked()
                library.currentIndex = library.find("Égaliseur paramétrique")
                child(presets, "vst3-add-dsp").clicked()
                library.currentIndex = library.find("Volume seul")
                const gainMax = child(presets, "vst3-gain-max")
                const add = child(presets, "vst3-add-dsp")
                verify(gainMax.visible)
                compare(gainMax.validator.locale, "C")
                compare(gainMax.text, "1")
                gainMax.text = "0.75"
                verify(!add.enabled)
                gainMax.text = "8.5"
                verify(add.enabled)
                add.clicked()
                const width = child(presets, "vst3-host-width")
                const save = child(presets, "create-vst3-model")
                width.currentIndex = 0
                compare(library.find("Égaliseur paramétrique"), -1)
                compare(library.find("Low End"), -1)
                verify(!save.enabled)
                width.currentIndex = 1
                save.clicked()
                compare(presetModel.vstRequest.name, "Warm")
                compare(presetModel.vstRequest.width, 2)
                compare(presetModel.vstRequest.effects, ["warm", {id:"faust.lowend",profile:"Deep Bass",modulation:[
                    {source:"lfo",parameter:"mix",rateHz:0.5,depth:-20},
                    {source:"envelope",parameter:"punch",attackMs:3.25,releaseMs:100.25,depth:-5.5}
                ]}, {id:"inputCompressor",parallel:true}, "output.eq", {id:"volume",gainMax:8.5}])
                compare(presetModel.vstRequest.standalone, false)
                target.currentIndex = 2
                compare(field.text, "")
                field.text = "Chaîne"
                verify(!save.enabled)
                presets.vstChain = ["faust.lowend"]
                verify(save.enabled)
                save.clicked()
                compare(presetModel.vstRequest.standalone, true)
            } finally {
                presets.vstChain = []
                presets.parameters = ({})
                target.currentIndex = 0
                field.clear()
            }
        }

        function test_optimiserSansAppliquer() {
            presetModel.loaded = ""
            presetModel.list = [{id:"preset-8",name:"DJ",withOutputs:true,createdAt:"2026-11-06T00:00:00.000Z"}]
            tryVerify(() => child(presets.list,"preset-preset-8") !== null)
            const optimize = child(child(presets.list,"preset-preset-8"),"optimize-model")
            verify(optimize.visible)
            optimize.clicked()
            compare(presetModel.portable.name,"preset-8")
            compare(presetModel.dispatched,0)
            compare(child(presets,"dispatch-model"),null)
            compare(presetModel.loaded,"")
            presetModel.dismissPortable()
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

        function test_asioChoixUnique() {
            const state = engineState("stopped", null)
            state.engine.audioSelection = {driver:null, only:null}
            testBridge.applyState(state)
            child(engineTab, "choose-timox").clicked()
            compare(engineCommands.selected.driver, null)
            compare(engineCommands.selected.only, null)
            child(engineTab, "choose-asio").clicked()
            const driver = child(engineTab,"audio-driver")
            compare(driver.count, 1)
            driver.currentIndex = 0
            driver.activated(0)
            const single = child(engineTab,"audio-only")
            compare(single.currentIndex,-1)
            const save = child(engineTab,"audio-save")
            verify(!save.enabled)
            single.currentIndex = 1
            verify(save.enabled)
            save.clicked()
            compare(engineCommands.selected.driver,"USB")
            compare(engineCommands.selected.only,"cue")
        }

        function test_wasapiChoixMemeInterface() {
            const state = engineState("stopped", null)
            state.engine.audioSelection = {driver:null, only:null}
            testBridge.applyState(state)
            child(engineTab, "choose-wasapi").clicked()
            const output = child(engineTab, "wasapi-output")
            const input = child(engineTab, "wasapi-input")
            const only = child(engineTab, "wasapi-only")
            const save = child(engineTab, "save-wasapi")
            const mode = child(engineTab, "wasapi-mode")
            compare(output.currentIndex, -1)
            verify(!save.enabled)
            output.currentIndex = 0
            output.activated(0)
            compare(input.count, 1)
            input.currentIndex = 0
            verify(!save.enabled)
            only.currentIndex = 1
            compare(mode.currentIndex, -1)
            verify(!save.enabled)
            mode.currentIndex = 1
            verify(save.enabled)
            save.clicked()
            compare(engineCommands.selected.input, "in")
            compare(engineCommands.selected.output, "out")
            compare(engineCommands.selected.mode, "exclusive")
            compare(engineCommands.selected.only, "cue")
            state.engine.audioBackend = "wasapi"
            state.engine.audioSelection = {mode:"exclusive", outputName:"Windows WASAPI : Sortie USB"}
            testBridge.applyState(state)
            compare(child(engineTab, "selected-audio-backend").text, "Mode audio choisi · WASAPI direct · Exclusif · Sortie USB")
            compare(child(statusBar, "status-audio").text, "● WASAPI direct · Exclusif · Sortie USB · arrêté")
        }

        function test_restoringDisablesLifecycle() {
            testBridge.applyState(engineState("restoring", null));
            verify(!engineTab.startButton.enabled);
            verify(!engineTab.stopButton.enabled);
            verify(!engineTab.restartButton.enabled);
            testBridge.applyState(engineState("stopped", null));
            verify(engineTab.startButton.enabled);
            verify(!engineTab.stopButton.enabled);
            engineTab.startButton.clicked();
            compare(posts("/api/engine/start"), 1);
        }

        function test_clockReadOnly() {
            testBridge.applyState(engineState("stopped", null));
            compare(child(engineTab, "diagnostic-audio-1").text, "—");
            compare(child(engineTab, "control-sampleRate"), null);
            compare(child(engineTab, "control-bufferFrames"), null);
            testBridge.applyState(engineState("running", { sampleRate: 48000, bufferFrames: 512 }));
            compare(child(engineTab, "diagnostic-audio-1").text, "48000 Hz");
            compare(child(engineTab, "diagnostic-audio-3").text, "512 trames");
        }

        function test_waitingTimoxAllowsStop() {
            testBridge.applyState(engineState("waitingTimox", null));
            verify(engineTab.stopButton.enabled);
            verify(!engineTab.restartButton.enabled);
            engineTab.stopButton.clicked();
            compare(posts("/api/engine/stop"), 1);
        }

        function test_engineStatusFormatting() {
            compare(EngineStatus.label("waitingTimox"), "attente TimoxVasio")
            compare(EngineStatus.timeLabel("invalide"), "")
            compare(EngineStatus.timeLabel("2026-12-04T12:34:56.789"), "12:34:56.789")
            compare(EngineStatus.streamColor("stderr"), "stateDangerText")
        }

        function test_startErrorShownAsReturned() {
            testBridge.applyState(engineState("stopped", null));
            engineTab.startButton.clicked();
            engineCommands.done(false, "TimoxVasio n'est pas prêt : transport arrêté.");
            compare(engineTab.lastError, "TimoxVasio n'est pas prêt : transport arrêté.");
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
            verify(engineTab.startButton.enabled);
            verify(!engineTab.stopButton.enabled);
            verify(!child(bar, "bar-reset-all").enabled, "RAZ globale impossible moteur arrêté");
            engineTab.startButton.clicked();
            compare(posts("/api/engine/start"), 1);
            testBridge.applyState(engineState("running", { sampleRate: 48000, bufferFrames: 512 }));
            verify(!engineTab.startButton.enabled);
            engineTab.restartButton.clicked();
            compare(posts("/api/engine/restart"), 1);
            engineTab.stopButton.clicked();
            compare(posts("/api/engine/stop"), 1);
            verify(child(statusBar, "engine-status").text.indexOf("en marche") >= 0, child(statusBar, "engine-status").text);
            engineCommands.done(false, "Le moteur change d'état.");
            compare(engineTab.lastError, "Le moteur change d'état.");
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

        function test_failedGlobalStopRemainsVisible() {
            recordingErrors.stopFailed("Échec de l’arrêt");
            compare(engineTab.lastError, "Échec de l’arrêt");
            const logView = findChild(logTab, "log-view");
            const row = logModel.count - 1;
            logView.positionViewAtIndex(row, ListView.Contain);
            tryVerify(() => !!logView.itemAtIndex(row));
            compare(findChild(logView.itemAtIndex(row), "journal-line").text, engineTab.lastError);
            compare(findChild(logView.itemAtIndex(row), "journal-line").stamp, "12:34:56.789");
        }

        function test_journal_filters_and_reveals_error() {
            logModel.clear()
            logModel.append({seq:1,time:"2026-12-04T12:34:56.789",stream:"stdout",message:"  server ready"})
            logModel.reportError("Échec du démarrage")
            logTab.stream = "stdout"
            const view = findChild(logTab, "log-view")
            tryCompare(view, "count", 1)
            compare(view.model.lines().includes("  server ready"), true)
            findChild(logTab, "journal-search").text = "inconnu"
            tryCompare(view, "count", 0)
            logTab.showMessage("Échec du démarrage")
            tryCompare(view, "count", 2)
            compare(view.currentIndex, 1)
            compare(view.follow, false)
            compare(view.model.lines().includes("Échec du démarrage"), true)
        }

        function test_logOffersRetryOnError() {
            logTab.connected = true;
            logModel.error = "Délai dépassé";
            const retry = findChild(logTab, "journal-retry");
            verify(retry.visible);
            const before = logModel.retries;
            mouseClick(retry);
            compare(logModel.retries, before + 1);
        }
    }
}
