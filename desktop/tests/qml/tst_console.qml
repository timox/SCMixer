import QtQuick
import QtTest
import "../../qml/tabs"

Item {
    id: root
    width: 1400
    height: 900

    QtObject {
        id: fakeApi
        property var calls: []
        signal requestFailed(string method, string path, string code, string message)
        signal responseReceived(string method, string path, var body)
        function put(path, body) { calls.push({ method: "PUT", path: path, body: body }); }
        function patchStage(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function post(path, body) { calls.push({ method: "POST", path: path, body: body }); }
        function patch(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function del(path) { calls.push({ method: "DELETE", path: path }); }
    }

    QtObject {
        id: processing
        function source(id) { return {graph: graphsFixture.sources[id] || [], setField: (stage, key, value) => fakeApi.calls.push({id, stage, body:{[key]:value}})} }
        function output(id) {
            return {
                setField: (stage, key, value) => fakeApi.calls.push({id, stage, body:{[key]: value}}),
                setFirstChannel: channel => fakeApi.calls.push({id, channel}),
                copyMasterToCue: () => fakeApi.calls.push({id, action:"copy"})
            }
        }
    }
    QtObject {
        id: fakeSources
        property var done
        function save(id, fields, owner, callback) {
            fakeApi.calls.push({action:"save", id, fields});
            done = callback;
        }
        function remove(id, owner, callback) { fakeApi.calls.push({action:"remove", id}); done = callback }
    }
    ConsoleTab {
        sourceCommands: fakeSources
        processingResources: processing
        id: tab
        anchors.fill: parent
        client: fakeApi
        store: testStore
    }

    function clone(v) { return JSON.parse(JSON.stringify(v)); }
    function strip(id) {
        for (var i = 0; i < tab.list.contentItem.children.length; ++i) {
            var c = tab.list.contentItem.children[i];
            if (c.objectName === "strip-" + id)
                return c;
        }
        return null;
    }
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

    TestCase {
        name: "Console"
        when: windowShown

        function init() { testBridge.reset(); tab.list.positionViewAtBeginning(); fakeApi.calls = []; tab.notice = ""; tab.dialog.close(); }
        function cleanup() { root.width = 1400; root.height = 900; }

        function test_faderShrinksWithoutVerticalScroll() {
            root.height = 700
            const source = strip("src-1")
            const fader = child(source,"fader-volume")
            const viewport = child(tab,"console-viewport")
            waitForPolish(tab)
            const tall = fader.height
            root.height = 400
            waitForPolish(tab)
            tryVerify(() => fader.height < tall)
            tryCompare(viewport,"contentHeight",viewport.height)
            verify(fader.trackHeight > 0)
        }
        function test_fourStereoPairsFitInsideStrip() {
            const state = clone(stateFixture);
            const first = state.sources[0];
            first.width = 8;
            first.inputs = [0,1,2,3].map(i => ({id:"pair-" + i, width:2, firstChannel:2*i+1, displayName:"Paire " + i}));
            testBridge.applyState(state);
            const source = strip(first.id);
            waitForRendering(source);
            for (const name of ["button-processing", "strip-balance"]) {
                const control = child(source,name);
                verify(control.mapToItem(source,control.width,0).x <= source.width - 7, name + " right=" + control.mapToItem(source,control.width,0).x + " strip=" + source.width);
            }
        }

        function test_shortConsoleKeepsLiveControlsAboveFoldedSections() {
            root.height = 400;
            tryVerify(function () { return strip("src-1") !== null; });
            var source = strip("src-1");
            var fader = child(source, "fader-volume");
            var button = child(source, "button-processing");
            tryVerify(function () {
                var bottom = fader.mapToItem(tab, 0, fader.height).y;
                return bottom > 0 && bottom < tab.height;
            });
            var center = button.mapToItem(tab, button.width / 2, button.height / 2);
            verify(center.y > 0 && center.y < tab.height, "position du bouton : " + center);
            compare(child(source, "knob-mix-cue"), null);

            var spy = Qt.createQmlObject("import QtTest; SignalSpy { signalName: \"processingRequested\" }", root);
            spy.target = tab;
            mouseClick(button);
            compare(spy.count, 1);
            compare(spy.signalArguments[0][0], "src-1");
            spy.destroy();
        }

        function test_stageMapOpensExactSourceAndStage() {
            tryVerify(() => !!child(strip("src-2"), "strip-stage-eq"));
            const button = child(strip("src-2"), "strip-stage-eq");
            verify(button !== null, JSON.stringify(strip("src-2")?.resource?.graph?.map(s => s.stage)));
            const spy = Qt.createQmlObject('import QtTest; SignalSpy { signalName: "processingRequested" }', root);
            spy.target = tab;
            button.forceActiveFocus(); keyClick(Qt.Key_Space);
            compare(spy.signalArguments[0][0], "src-2");
            compare(spy.signalArguments[0][1], "eq");
            compare(fakeApi.calls.length, 0);
            spy.destroy();
        }

        function test_narrowConsoleScrollsToCue() {
            root.width = 420;
            root.height = 400;
            var cue = child(tab, "output-strip-cue");
            tryVerify(function () {
                return cue.mapToItem(tab, cue.width, 0).x > tab.width;
            });
            var scrollBar = child(tab, "console-horizontal-scrollbar");
            verify(scrollBar.visible);
            mouseDrag(scrollBar, scrollBar.width / 2, scrollBar.height / 2, scrollBar.width / 2 - 2, 0);
            tryVerify(function () {
                var right = cue.mapToItem(tab, cue.width, 0).x;
                return right > cue.width && right < tab.width;
            });
            root.width = 1400;
            root.height = 900;
            var viewport = child(tab, "console-viewport");
            tryCompare(viewport, "contentX", 0);
            tryCompare(viewport, "contentHeight", viewport.height);
            tryCompare(scrollBar, "visible", false);
        }

        function test_faderSendsOnlyVolume() {
            tryVerify(function () { return strip("src-2") !== null; });
            var fader = child(strip("src-2"), "fader-volume");
            verify(fader !== null);
            fader.moved(0.42);
            compare(fakeApi.calls.length, 1);
            compare(fakeApi.calls[0].id, "src-2");
            compare(fakeApi.calls[0].stage, "mix");
            var expected = { volume: 0.42 };
            compare(JSON.stringify(fakeApi.calls[0].body), JSON.stringify(expected));
            compare(fader.confirmedValue, stateFixture.sources[1].processing.mix.volume, "affichage inchangé sans réponse de l'API");
        }

        function test_processingButtonRequestsTab() {
            tryVerify(function () { return strip("src-2") !== null; });
            var spy = Qt.createQmlObject("import QtTest; SignalSpy { signalName: \"processingRequested\" }", root);
            spy.target = tab;
            const button = child(strip("src-2"), "button-processing");
            compare(button.Accessible.role, Accessible.Button);
            verify(button.Accessible.name.includes(strip("src-2").name));
            button.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Space);
            compare(spy.count, 1);
            compare(spy.signalArguments[0][0], "src-2");
            compare(fakeApi.calls.length, 0);
        }

        function test_faderConvertsAmplitudeAndAlignsWithRms() {
            const source = child(strip("src-1"), "fader-volume");
            const master = child(child(tab, "output-strip-master"), "fader-output-volume");
            for (const fader of [source, master]) {
                compare(fader.display.kind, "db");
                compare(fader.toDisplayValue(0), -Infinity);
                compare(fader.toDisplayValue(1), 0);
                fuzzyCompare(fader.toDisplayValue(0.5), -6.0206, 0.0001);
                verify(fader.valueText.includes("dB"));
            }
            const output = child(tab, "output-strip-master");
            testBridge.applyEvent("outputMeter", {output:"master",channel:"left",peakDb:-6,rmsDb:-6});
            master.confirmedValue = 0.5;
            const thumb = child(master,"fader-thumb");
            const bar = child(child(output,"meter-left"),"rms-bar");
            tryVerify(() => Math.abs(thumb.mapToItem(output,0,thumb.height/2).y - bar.mapToItem(output,0,0).y) <= 1);
            {
                const field = child(output,"fader-readout"); // lot 5 : champ « gain » sous le fader
                field.forceActiveFocus(); field.text="2"; keyClick(Qt.Key_Return); verify(field.invalid);
                field.text="-6"; keyClick(Qt.Key_Return);
                fuzzyCompare(fakeApi.calls[0].body.volume,Math.pow(10,-6/20),0.00001);
            }
        }

        function test_outputStripVolumeSendsOnlyVolume() {
            var strip = child(tab, "output-strip-master");
            verify(strip !== null);
            child(strip, "fader-output-volume").moved(0.6);
            compare(fakeApi.calls.length, 1);
            compare(fakeApi.calls[0].id, "master");
            compare(fakeApi.calls[0].stage, "mix");
            var expected = { volume: 0.6 };
            compare(JSON.stringify(fakeApi.calls[0].body), JSON.stringify(expected));
        }

        function test_outputStripsOpenProcessingAndCopy() {
            var spy = Qt.createQmlObject("import QtTest; SignalSpy { signalName: \"outputProcessingRequested\" }", root);
            spy.target = tab;
            child(child(tab, "output-strip-cue"), "button-processing").clicked();
            compare(spy.signalArguments[0][0], "cue");
            verify(!child(child(tab, "output-strip-master"), "button-copy-master").visible);
            child(child(tab, "output-strip-cue"), "button-copy-master").clicked();
            compare(fakeApi.calls[fakeApi.calls.length - 1].id, "cue");
            compare(fakeApi.calls[fakeApi.calls.length - 1].action, "copy");
        }

        function test_clipperPulseTargetsOnlyItsOutputAndExpires() {
            const master = child(tab, "clip-indicator-master")
            const cue = child(tab, "clip-indicator-cue")
            testBridge.applyEvent("outputClip", { output: "cue" })
            compare(cue.lit, true)
            compare(master.lit, false)
            tryCompare(cue, "lit", false, 1500)
        }

        function test_outputMeterUpdatesCueRight() {
            testBridge.applyEvent("outputMeter", { output: "cue", channel: "right", peakDb: -3, rmsDb: -9 });
            compare(child(child(tab, "output-strip-cue"), "meter-right").rmsDb, -9);
            compare(child(child(tab, "output-strip-cue"), "meter-left").rmsDb, -120);
            compare(child(child(tab, "output-strip-master"), "meter-right").rmsDb, -120);
        }

        // Audit V-05 : la paire de sortie est déclarée à TimoxVasio ; lecture seule, lien vers le routage.
        function test_outputPairIsReadOnly() {
            const cue = child(tab,"output-strip-cue");
            const pair = child(cue,"output-channel-pair-cue");
            verify(pair.children.some(c => c.text === "Sorties 3–4"));
            const spy = Qt.createQmlObject('import QtTest; SignalSpy { signalName: "routingRequested" }', root);
            spy.target = tab;
            const link = child(cue,"output-routing-link");
            link.forceActiveFocus(Qt.TabFocusReason); keyClick(Qt.Key_Space);
            compare(spy.count, 1);
            compare(fakeApi.calls.length, 0);
            spy.destroy();
        }

        function test_mixSheetAndOutputNumbers() {
            verify(child(strip("src-1"),"toggle-dsp-implementation") !== null);
            // Lot 5 (maquette 01-mixage) : un champ « crête » (max G/D) remplace les lectures Crête/RMS G/D.
            const peak = child(child(tab,"output-strip-cue"),"strip-peak");
            compare(peak.text, "—");
            testBridge.applyEvent("outputMeter", {output:"cue",channel:"left",peakDb:-3,rmsDb:-9});
            verify(peak.text.includes("-3"), peak.text);
            testBridge.applyEvent("outputMeter", {output:"cue",channel:"left",peakDb:-120,rmsDb:-120});
        }

        function test_dialogClosesWhenSourceDisappears() {
            tab.dialog.openFor(tab.sourceAt("src-2"));
            tryVerify(function () { return tab.dialog.opened; });
            var state = clone(stateFixture);
            state.sources.splice(1, 1);
            testBridge.applyState(state);
            tryVerify(function () { return !tab.dialog.opened; });
            verify(tab.notice.indexOf("src-2") >= 0, tab.notice);
        }

        function test_dialogShowsApiErrorAsReturned() {
            const state = clone(stateFixture)
            state.inputDevice = {inputChannelCount: 16, pairAlignment: "any"}
            testBridge.applyState(state)
            tab.dialog.openFor(null);
            tryVerify(function () { return tab.dialog.opened; });
            tab.dialog.submit();
            compare(fakeApi.calls[0].action, "save");
            compare(fakeApi.calls[0].id, "");
            fakeSources.done(false, "Cette source ne peut plus être modifiée.");
            compare(tab.dialog.errorText, "Cette source ne peut plus être modifiée.");
            verify(tab.dialog.opened);
            tab.dialog.submit();
            const stale = fakeSources.done;
            tryVerify(() => tab.dialog.delayed, 4000);
            const closeButton = findChild(tab.dialog.contentItem, "button-close-source");
            verify(closeButton.enabled);
            mouseClick(closeButton);
            tryVerify(() => !tab.dialog.opened);
            tab.dialog.openFor(tab.sourceAt("src-2"));
            stale(false, "Délai dépassé");
            compare(tab.notice, "Délai dépassé");
            tryVerify(() => tab.dialog.opened);
            tab.dialog.submit();
            fakeSources.done(true, "");
            tryVerify(function () { return !tab.dialog.opened; });
        }

        function test_sixtyFourSources() {
            root.height = 400;
            var state = clone(stateFixture);
            var template = state.sources[0];
            state.sources = [];
            for (var i = 0; i < 64; ++i) {
                var s = clone(template);
                s.id = "src-" + (i + 1);
                s.name = "Source " + (i + 1);
                s.displayName = s.name;
                s.firstChannel = i + 1;
                s.inputs = [{id:s.id + ".in1", first:s.firstChannel, width:1, displayName:s.name}];
                state.sources.push(s);
            }
            testBridge.applyState(state);
            compare(tab.list.count, 64);
            var scrollBar = child(tab, "sources-horizontal-scrollbar");
            tryVerify(function () { return scrollBar.visible && scrollBar.width > 0; });
            const fader = child(strip("src-1"), "fader-volume")
            mouseWheel(fader, fader.width / 2, fader.height / 2, 0, -120)
            tryVerify(() => tab.list.contentX > tab.list.originX)
            compare(fakeApi.calls.length, 0)
            tab.list.positionViewAtBeginning()
            waitForPolish(tab)
            var thumb = Math.max(3, scrollBar.width * scrollBar.visualSize / 2);
            mouseDrag(scrollBar, thumb, scrollBar.height / 2, scrollBar.width - thumb - 2, 0);
            tryVerify(function () { return strip("src-64") !== null; });
            testBridge.applyEvent("sourceMeter", { sourceId: "src-64", peakDb: -6, rmsDb: -12,
                inputs:[{inputId:"src-64.in1", peakDb:-9, rmsDb:-15}] });
            tryVerify(() => !!findChild(strip("src-64"), "meter-src-64.in1"));
            compare(child(strip("src-64"), "meter-src-64.in1").peakDb, -9);
        }
    }
}
