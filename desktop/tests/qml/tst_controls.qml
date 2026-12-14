import QtQuick
import QtTest
import "../../qml/controls"

Item {
    id: root
    width: 800
    height: 600
    property string requestError: ""

    ErrorBanner {
        id: boundError
        x: 20; y: 530
        width: 350
        height: implicitHeight
        text: root.requestError
        timeoutMs: 200
    }

    // Faux client : enregistre les appels, émet requestFailed comme ApiClient.
    QtObject {
        id: fakeApi
        function helpUrl(name) { return fakeApi.baseUrl + "/api/supercollider/help/" + name }
        function help(name, owner) { return {document: {title:name}, loading:false, error:"", refresh:() => {}} }
        property string baseUrl: "http://127.0.0.1:3100"
        property var calls: []
        signal requestFailed(string method, string path, string code, string message)
        function put(path, body) { calls.push({ method: "PUT", path: path, body: body }); }
        function patchStage(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function post(path, body) { calls.push({ method: "POST", path: path, body: body }); }
    }

    Knob {
        id: knob
        x: 20; y: 20
        from: 0; to: 1; stepSize: 0; defaultValue: 0.5
        confirmedValue: 0.25
        property var movedValues: []
        onMoved: function (v) { movedValues.push(v) }
    }

    StageControls {
        id: lpPanel
        x: 100; y: 20
        width: 640
        dspLibrary: fakeApi
        client: fakeApi
        dspTarget: QtObject {
            readonly property string scope: "source"
            readonly property string targetId: "src-2"
            signal failed(string stage, string message)
            function setFields(stage, body) { fakeApi.patchStage("/api/sources/src-2/processing/" + stage, body) }
            function resetStage(stage) { fakeApi.post("/api/sources/src-2/processing/" + stage + "/reset", {}) }
        }
        stage: "lp"
        descriptors: parametersFixture.source.lp
        value: stateFixture.sources[1].processing.lp
        context: ({ width: 2 })
        docs: graphsFixture.sources["src-2"].filter(function (s) { return s.stage === "lp"; })[0].docs
    }

    ChainStrip {
        id: chainStrip
        x: 20; y: 420
        width: 760
        chain: graphsFixture.outputs.master
        pageOf: function (stage) { return stage; }
        currentPage: "eq"
        property string lastPicked: ""
        onPicked: function (stage) { lastPicked = stage }
    }

    Knob {
        id: longLabel
        x: 20; y: 120
        label: "Pente au-dessus du seuil"
        from: 0; to: 1
        confirmedValue: 0.5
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

    function findDescriptor(stage, key) {
        return stage.fields.filter(function (f) { return f.key === key; })[0];
    }

    TestCase {
        name: "Controles"
        when: windowShown

        function init() {
            chainStrip.chain = graphsFixture.outputs.master;
            chainStrip.lastPicked = "";
            fakeApi.calls = [];
            knob.movedValues = [];
            lpPanel.errorText = "";
            root.requestError = "";
        }

        function test_errorBannerCanDismissBoundMessages() {
            root.requestError = "Première erreur";
            verify(boundError.visible);
            tryCompare(boundError, "visible", false);
            compare(boundError.text, "Première erreur");

            root.requestError = "Nouvelle erreur";
            verify(boundError.visible);
            mouseClick(child(boundError, "close-error"));
            verify(!boundError.visible);

            root.requestError = "Erreur suivante";
            verify(boundError.visible);
            compare(boundError.text, "Erreur suivante");
        }

        function test_knobDragThenReturnsToConfirmed() {
            mousePress(knob, 28, 30);
            mouseMove(knob, 28, 10);
            mouseMove(knob, 28, 0);
            verify(knob.dragging, "glissement en cours");
            verify(knob.movedValues.length > 0, "moved émis pendant le glissement");
            verify(knob.displayedValue > 0.25, "l'affichage suit la souris");
            mouseRelease(knob, 28, 0);
            compare(knob.displayedValue, 0.25, "au relâchement, l'affichage reprend la valeur confirmée");
        }

        function test_chainKeyboardBringsLastStageIntoView() {
            const previousWidth = chainStrip.width;
            try {
                chainStrip.width = 200;
                const stages = chainStrip.chain;
                child(chainStrip, "block-" + stages[0].stage).forceActiveFocus();
                for (let i = 1; i < stages.length; ++i) {
                    keyClick(Qt.Key_Right);
                    compare(chainStrip.lastPicked, stages[i].stage);
                }
                const last = child(chainStrip, "block-" + stages[stages.length - 1].stage);
                verify(last.activeFocus);
                const x = last.mapToItem(chainStrip, 0, 0).x;
                verify(x >= 0 && x + last.width <= chainStrip.width + 1);
                keyClick(Qt.Key_Left);
                compare(chainStrip.lastPicked, stages[stages.length - 2].stage);
            } finally {
                chainStrip.width = previousWidth;
            }
        }

        function test_knobDoubleClickSendsDefault() {
            mouseDoubleClickSequence(knob, 28, 30);
            compare(knob.movedValues[knob.movedValues.length - 1], 0.5);
        }

        function test_knobEditsExactValueAndRejectsOutOfRange() {
            var field = child(knob, "knob-value");
            verify(field !== null);
            mouseClick(field);
            field.text = "0,2468";
            keyClick(Qt.Key_Return);
            compare(knob.movedValues, [0.2468]);
            compare(knob.displayedValue, 0.25);

            mouseClick(field);
            field.text = "2";
            keyClick(Qt.Key_Return);
            compare(knob.movedValues.length, 1);
            keyClick(Qt.Key_Escape);
            compare(field.text, knob.valueText);
        }

        function test_filterKnobEditsFrequencyInHz() {
            var field = child(lpPanel.control("freq").editor, "knob-value");
            verify(field !== null);
            mouseClick(field);
            field.text = "1,25 kHz";
            keyClick(Qt.Key_Return);
            compare(fakeApi.calls.length, 1);
            var value = lpPanel.value;
            fuzzyCompare(fakeApi.calls[0].body.freq, Math.log(1250 / value.minHz) / Math.log(value.maxHz / value.minHz), 1e-8);
        }

        function test_stagePanelSendsEditedField() {
            var q = lpPanel.control("q");
            verify(q !== null);
            q.edited(2.5);
            compare(fakeApi.calls.length, 1);
            compare(fakeApi.calls[0].path, "/api/sources/src-2/processing/lp");
            compare(fakeApi.calls[0].body.q, 2.5);
            compare(Object.keys(fakeApi.calls[0].body), ["q"]);
            compare(fakeApi.calls[0].method, "PATCH");
        }

        function test_stagePanelShowsApiErrorAndKeepsConfirmed() {
            var freq = lpPanel.control("freq").editor;
            lpPanel.dspTarget.failed("hp", "autre étage");
            compare(lpPanel.errorText, "");
            lpPanel.dspTarget.failed("lp", "Modèle refusé.");
            compare(lpPanel.errorText, "Modèle refusé.");
            compare(freq.displayedValue, lpPanel.value.freq);
        }

        function test_fieldsFollowModelAndDescriptorBounds() {
            compare(lpPanel.control("gain"), null, "gain masqué hors MoogFF");
            verify(lpPanel.control("q") !== null, "q visible pour BLowPass");
            var moog = {};
            for (var k in lpPanel.value) moog[k] = lpPanel.value[k];
            moog.model = "MoogFF";
            lpPanel.value = moog;
            verify(lpPanel.control("gain") !== null, "gain visible pour MoogFF");
            compare(lpPanel.control("q"), null, "q masqué pour MoogFF");
            var d = findDescriptor(parametersFixture.source.lp, "freq");
            var freq = lpPanel.control("freq").editor;
            compare(freq.from, d.min);
            compare(freq.to, d.max);
            lpPanel.value = stateFixture.sources[1].processing.lp;
        }

        function test_longLabelWrapsWithoutTruncation() {
            var caption = child(longLabel, "knob-caption");
            verify(caption !== null);
            compare(caption.fontSizeMode, Text.FixedSize);
            verify(caption.font.pixelSize >= 11);
            verify(!caption.truncated, "libellé non tronqué");
            verify(caption.contentHeight <= caption.height + 1, "contenu dans la hauteur réservée");
        }

        function test_frequencyShownInHzFromPublishedConversion() {
            var freq = lpPanel.control("freq").editor;
            var v = lpPanel.value;
            var hz = v.minHz * Math.pow(v.maxHz / v.minHz, v.freq);
            verify(freq.valueText.indexOf("Hz") > 0, freq.valueText);
            var shown = parseFloat(freq.valueText) * (freq.valueText.indexOf("kHz") > 0 ? 1000 : 1);
            verify(Math.abs(shown - hz) / hz < 0.01, freq.valueText + " / " + hz);
        }

        function test_previewFollowsDragWithoutSending() {
            var control = lpPanel.control("freq");
            control.previewChanged("freq", true, 0.2);
            verify(lpPanel.dragging);
            compare(lpPanel.preview.freq, 0.2);
            compare(lpPanel.value.freq, stateFixture.sources[1].processing.lp.freq, "état confirmé inchangé");
            compare(fakeApi.calls.length, 0, "l'aperçu n'envoie rien");
            control.previewChanged("freq", false, 0.2);
            verify(!lpPanel.dragging);
            compare(lpPanel.preview.freq, lpPanel.value.freq);
        }

        function test_advancedFieldsFoldedAndActivationFirst() {
            var adv = parametersFixture.source.lp.fields.filter(function (f) { return f.group === "advanced"; });
            verify(adv.length > 0);
            compare(lpPanel.advancedFields.length, adv.length);
            compare(lpPanel.barFields[0].key, "enabled");
            compare(lpPanel.control("inserted"), null);
            verify(lpPanel.mainFields.every(function (f) { return f.group === "main" && f.type !== "boolean" && f.type !== "enum"; }));
        }

        // Confirmation du moteur pendant un glissement : la valeur change, les potentiomètres ne sont pas recréés.
        function test_confirmedValueKeepsControlInstances() {
            var key = lpPanel.mainFields[0].key;
            var before = lpPanel.control(key);
            verify(before);
            var saved = lpPanel.value;
            var next = Object.assign({}, saved);
            next[key] = saved[key];
            lpPanel.value = next;
            compare(lpPanel.control(key), before);
            lpPanel.value = saved;
            compare(lpPanel.control(key), before);
        }

        function test_docLinksFromProcessingGraph() {
            var model = stateFixture.sources[1].processing.lp.model;
            var fiche = child(lpPanel, "toggle-dsp-implementation");
            fiche.notesLocation = testDspNotesLocation;
            mouseClick(fiche);
            tryVerify(function () { return fiche.popup.visible; });
            var link = child(fiche.popup.contentItem, "doc-" + model);
            verify(link !== null, "lien vers l'aide de " + model);
            compare(link.url, fakeApi.baseUrl + "/api/supercollider/help/" + model);
            fiche.popup.close();
            tryCompare(fiche.popup, "visible", false);
        }

        function test_chainStripOrderStateAndPick() {
            var stages = graphsFixture.outputs.master.map(function (s) { return s.stage; });
            for (var i = 0; i < stages.length; ++i)
                verify(child(chainStrip, "block-" + stages[i]) !== null, stages[i]);
            var infra = child(chainStrip, "block-infraHpf");
            compare(child(infra, "led").color.a > 0, graphsFixture.outputs.master[0].enabled);
            var block = child(chainStrip, "block-eq");
            var lastBlock = child(chainStrip, "block-limiter");
            tryVerify(function () { return block.mapToItem(chainStrip, 0, 0).x < lastBlock.mapToItem(chainStrip, 0, 0).x; });
            mouseClick(block, block.width / 2, block.height / 2);
            tryCompare(chainStrip, "lastPicked", "eq");
        }

        function test_chainStripFlagsUnloadedModel() {
            var chain = JSON.parse(JSON.stringify(graphsFixture.outputs.master));
            var comp = chain.filter(function (stage) { return stage.stage === "compressor"; })[0];
            verify(!!comp);
            comp.requestedModel = "FaustRMS";
            comp.loadedModel = null;
            comp.inserted = true;
            chainStrip.chain = chain;
            verify(child(child(chainStrip, "block-compressor"), "mismatch").visible);
            chainStrip.chain = graphsFixture.outputs.master;
            tryVerify(function () { return !child(child(chainStrip, "block-compressor"), "mismatch").visible; });
        }
    }
}
