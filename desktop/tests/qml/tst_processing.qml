import QtQuick
import QtQuick.Controls.Basic
import QtTest
import SCMixer.Theme
import "../../qml/tabs"
import "../../qml/panels/LanePresentation.js" as LanePresentation

Rectangle {
    color: Theme.bgCanvas
    id: root
    width: 1800
    height: 900

    // Faux client : enregistre les appels ; GET processing-graph répond avec les chaînes produites par l'API.
    QtObject {
        id: fakeApi
        property string baseUrl: "http://127.0.0.1:3100"
        property var calls: []
        property bool connected: true
        signal requestFailed(string method, string path, string code, string message)
        signal responseReceived(string method, string path, var body)
        signal eventReceived(string type, var data)
        property var retainedEvents: ({})
        onEventReceived: (type, data) => { if (type === "laneBeat") retainedEvents = Object.assign({}, retainedEvents, {[type]: data}) }
        function retained(type) { return retainedEvents[type] || ({}) }
        function newInsertId() { return "2d0b7087-a5e2-4934-9485-176d894f341c"; }
        function put(path, body) { calls.push({ method: "PUT", path: path, body: body }); }
        function patchStage(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function post(path, body) { calls.push({ method: "POST", path: path, body: body }); }
        function patch(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function del(path) { calls.push({ method: "DELETE", path: path }); }
        function getLatest(path) { get(path); }
        function get(path) {
            calls.push({ method: "GET", path: path });
            var m = path.match(/^\/api\/(sources|outputs)\/([^/]+)\/processing-graph$/);
            if (m) {
                var chain = graphsFixture[m[1]][m[2]];
                if (chain)
                    responseReceived("GET", path, chain);
            }
        }
    }

    QtObject {
        id: topology
        property var snapshot: ({})
        property string status: "running"
        property string error: ""
        property int reads: 0
        property var moves: []
        function moveBlock(step,fields,owner,done) { moves = moves.concat([{step,fields,done}]) }
        function refresh() { ++reads }
    }

    Component {
        id: targetFactory
        QtObject {
            readonly property bool connected: fakeApi.connected
            required property string scope
            required property string targetId
            readonly property string base: scope === "source" ? "/api/sources/" + targetId + "/processing/" : "/api/outputs/" + targetId + "/"
            signal failed(string stage, string message)
            property var graph: []
            function refresh() {
                const group = scope === "source" ? "sources" : "outputs";
                graph = graphsFixture[group][targetId] || [];
                fakeApi.calls.push({method:"GET", path:"/api/" + group + "/" + targetId + "/processing-graph"});
            }
            // Le transport de test fournit les points confirmés, indépendamment de l’aperçu Qt.
            function readResponse(count, overrides, owner, done) {
                done({revision: 1, method: "impulse", points: [{hz: 20, mid: -18}, {hz: 20000, mid: 0}],
                      marks: [], stages: [], excluded: [], neutral: false}, "")
            }
            function readCurve(stage, count, owner, done) {
                const ws = tab.workspace
                if (stage === "eq") {
                    done([{hz: 20, low: 2, mid: 0, high: 0, db: 2}], "",
                         [{key: "low", hz: ws.processing.eq.lowFreq, db: 2}])
                    return
                }
                if (stage === "filters") {
                    const hp = ws.processing.hp
                    const available = !hp?.enabled || !hp.inserted ||
                        (!ws.variants.hp && ws.parameters.source.hp.synthDefs.some(model => model.id === hp.model))
                    done([{hz: 20, hpDb: available ? -20 : null, lpDb: 0}], "",
                         [{key: "hp", hz: 120}, {key: "lp", hz: 6400}])
                    return
                }
                done([{hz: 20, db: 0, inDb: -60, outDb: -60}, {hz: 20000, db: 0, inDb: 0, outDb: 0}], "")
            }
            function readCurvePreview(stage, count, overrides, owner, done) {
                readCurve(stage, count, owner, done)
            }
            function reset() { fakeApi.post(base + "reset", {}) }
            function setVizEnabled(enabled) { fakeApi.put("/api/sources/" + targetId + "/viz", {enabled}) }
            function copyMasterToCue() { fakeApi.post("/api/outputs/cue/copy-master", {}) }
            function setEnabled(stage, on) { setFields(stage, {enabled:on}) }
            function setField(stage, key, value) { setFields(stage, {[key]:value}) }
            function setFields(stage, fields) { fakeApi.patchStage(base + stage, fields) }
            function resetStage(stage) { fakeApi.post(base + stage + "/reset", {}) }
            function resetLowPassState() { fakeApi.post(base + "lp/reset-state", {}) }
        }
    }
    QtObject {
        id: targets
        property var laneData: []
        property var moveRequest: null
        property int moveCount: 0
        property var change: null
        function readLaneLimits(owner,done) { done({minBands:2,maxBands:6,maxPairs:8,maxDepth:2,minDestinations:1},"") }
        function insertLaneStep(lane,body,revision,owner,done) { change={lane,body,revision,done:committing(done)} }
        function undoLane(lane,token,revision,owner,done) { change={lane,token,revision,done:committing(done)} }
        function setDestinations(lane,values,revision,owner,done) { change={lane,values,revision,done:committing(done)} }
        function editLaneCut(lane,step,add,hz,revision,owner,done) { change={lane,step,add,hz,revision,done:committing(done)} }
        function createBus(name,width,values,owner,done) { change={name,width,values,done:committing(done)} }
        function removeBus(lane,revision,owner,done) { change={lane,revision,done:committing(done)} }
        function monitorLane(lane,fields,revision,owner,done) { change={lane,fields,revision,done:committing(done)} }
        function editLaneStep(lane,step,fields,revision,owner,done) { change={lane,step,fields,revision,done:committing(done)} }
        property int laneReads: 0
        property string lastModel: ""
        property int singleReads: 0
        property var served: ({})
        // These scenarios supply the lane API only. The object editor has its
        // own contract fixture in tst_circuit_object_editor.qml.
        function readCircuit(id, owner, done) {
            done(null, "Circuit non fourni par la fixture de carte")
        }
        function readLanes(owner, done) {
            ++laneReads
            lastModel = owner.modelId || ""
            for (const lane of laneData) served[lane.id] = true
            done(root.clone(laneData), "")
        }
        function readLane(id, owner, done) {
            ++singleReads
            const lane = laneData.find(l => l.id === id)
            if (!lane) { done(null, "Couloir inconnu", "NOT_FOUND"); return }
            served[id] = true
            done(root.clone(lane), "", "")
        }
        // Comme le moteur (engine-process.js, #commitSession) : après une commande acceptée, lanes.changed
        // pour chaque couloir servi ou présent ; un couloir retiré est annoncé avec une révision inconnue.
        function announce() {
            const ids = new Set(Object.keys(served).concat(laneData.map(l => l.id)))
            for (const id of ids) {
                const lane = laneData.find(l => l.id === id)
                fakeApi.eventReceived("lanes.changed", {laneId: id, revision: lane ? lane.revision : 1e9})
            }
        }
        function committing(done) { return (reply, error) => { done(reply, error); if (!error) announce() } }
        property var beatConfig: null
        function setBeat(config, owner, done) { beatConfig = config; done(config,"") }
        property var beatWatches: []
        function setBeatWatch(watch, owner, done) { beatWatches = beatWatches.concat([watch]); done({watch},"") }
        property var spectrumRequests: []
        property var spectrumUnplaced: []
        // Listes rendues comme des séquences Qt (QVariantList) : semblables à un tableau, pas des Array.
        function sequence(values) { const out = {length: values.length}; values.forEach((v, i) => out[i] = v); return out }
        function setLaneSpectrum(ids, owner, done) {
            spectrumRequests = spectrumRequests.concat([ids])
            done({points:ids, unplaced:sequence(spectrumUnplaced), bandsHz:sequence(Array.from({length:31}, (_, i) => 1000 * Math.pow(2, (i - 17) / 3))), rateHz:15}, "")
        }
        function moveStep(lane, step, after, revision, owner, done) {
            ++moveCount
            moveRequest = {lane, step, after, revision, done: committing(done)}
        }
        property var cache: new Map()
        function get(scope, id) {
            if (!cache.has(id)) cache.set(id, targetFactory.createObject(root, {scope:scope, targetId:id}))
            return cache.get(id)
        }
        function source(id) { return get("source", id) }
        function output(id) { return get("output", id) }
    }
    QtObject {
        id: compiled
        function variants(scope, stage, owner) { return testBridge.variants(scope, stage, owner) }
        function helpUrl(name) { return fakeApi.baseUrl + "/api/supercollider/help/" + name }
        function help(name, owner) { return {document: {title:name}, loading:false, error:"", refresh:() => {}} }
        property var document: ({})
        property string error: ""
        property bool loading: false
        property string requested: ""
        function graph(name, owner) { requested = name; return compiled }
        function refresh() { fakeApi.get("/api/synthdefs/" + requested + "/graph") }
    }
    ProcessingTab {
        dspLibrary: compiled
        processingResources: targets
        id: tab
        inlineMeasures: root.standalone
        anchors.fill: parent
        client: fakeApi
        store: testStore
        curves: testCurves
    }

    // Les tests unitaires des pages DSP dimensionnent directement la page hors de la carte.
    property bool standalone: false
    Binding {
        target: tab.workspace
        property: "parent"
        value: tab
        when: root.standalone
    }
    function clone(v) { return JSON.parse(JSON.stringify(v)); }
    function laneView() { return child(tab, "lane-view") }
    // Chaque scénario injecte une session locale avant le chargement de la carte.
    function openMap() {
        tab.visible = false
        root.standalone = false
        tab.visible = true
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
    function page() { return child(tab.workspace, "page-loader").item; }
    function patches() { return fakeApi.calls.filter(function (c) { return c.method === "PATCH"; }); }
    function puts() { return fakeApi.calls.filter(function (c) { return c.method === "PUT"; }); }

    TestCase {
        name: "Traitements"
        when: windowShown

        function init() {
            testBridge.reset();
            root.standalone = true
            tab.show(stateFixture.sources[0].id);
            waitForPolish(tab); waitForRendering(tab);
            fakeApi.calls = [];
            tab.notice = "";
            tryVerify(function () { return tab.workspace.chain.length > 0; });
        }

        function cleanup() { if (tab.circuitId) tab.closeMap(); tab.showSession(); tab.workspace.page = "input"; }



        function test_circuitUsesCommonMapWithOwnerScope() {
            targets.laneData = [
                {id:"circuit-entry",kind:"entry",name:"Entrée hôte",width:2,revision:1,steps:[],destinations:[{kind:"lane",laneId:"transit"}]},
                {id:"transit",kind:"bus",name:"Transit",width:2,revision:1,steps:[],destinations:[{kind:"lane",laneId:"circuit-exit"}]},
                {id:"circuit-exit",kind:"exit",name:"Sortie hôte",width:2,revision:1,steps:[],destinations:[]}
            ]
            root.standalone = false
            // The real circuit header is only visible when the presets
            // resource is supplied by the containing workspace.
            tab.presetsResource = {list: [], audition: {}}
            try {
                tab.openCircuit("preset-7","vst3","VST")
                verify(tab.objectEditor)
                const switchToMap = child(tab, "circuit-view-toggle")
                waitForPolish(tab)
                tryVerify(() => switchToMap?.visible && switchToMap.enabled && switchToMap.width > 0 && switchToMap.height > 0)
                mouseClick(switchToMap)
                compare(tab.objectEditor, false)
                tryVerify(() => laneView()?.loaded === true)
                const first = laneView()
                compare(first.modelId,"preset-7")
                compare(first.currentLane,"transit")
                compare(targets.lastModel,"preset-7")
                const libraryOffer = {type:"effect",stage:"lp",label:"Passe-bas",selection:"gfx.lpf",after:[null]}
                targets.laneData[1].library = [libraryOffer]
                const variantRead = targets.laneReads
                fakeApi.eventReceived("dspVariants.changed",{id:"source.lp",variantId:"mine",category:"Filters",label:"Mon filtre"})
                tryCompare(targets,"laneReads",variantRead+1)
                compare(first.lanes[1].library.length,1)
                compare(first.lanes[1].library[0].selection,"gfx.lpf")
                compare(targets.lastModel,"preset-7")
                // Even with a processing offer in the canonical list, do not add an excluded user variant.
                targets.laneData[1].library = [{type:"processing",stage:"hp",label:"Passe-haut",after:[null]}]
                fakeApi.eventReceived("dspVariants.changed",{id:"source.hp",variantId:"mine",category:"Filters",label:"Mon filtre"})
                tryCompare(targets,"laneReads",variantRead+2)
                compare(first.lanes[1].library.length,1)
                verify(!first.lanes[1].library[0].variantId)
                verify(first.editable)
                verify(!first.running)
                const before = targets.singleReads
                fakeApi.eventReceived("lanes.changed",{laneId:"transit",revision:2})
                fakeApi.eventReceived("lanes.changed",{laneId:"transit",revision:2,modelId:"preset-other"})
                wait(40)
                compare(targets.singleReads,before)
                targets.laneData[1].revision = 2
                fakeApi.eventReceived("lanes.changed",{laneId:"transit",revision:2,modelId:"preset-7"})
                tryCompare(targets,"singleReads",before+1)
                verify(first.toolOffers(first.rowOf("transit")).some(o => o.type === "pad"))
                tab.closeMap()
                tryVerify(() => !laneView())
                tab.openCircuit("preset-8","vst3","Copie")
                verify(tab.objectEditor)
                const switchToMap2 = child(tab, "circuit-view-toggle")
                waitForPolish(tab)
                tryVerify(() => switchToMap2?.visible && switchToMap2.enabled && switchToMap2.width > 0 && switchToMap2.height > 0)
                mouseClick(switchToMap2)
                compare(tab.objectEditor, false)
                tryVerify(() => laneView()?.loaded === true)
                compare(laneView().modelId,"preset-8")
                compare(targets.lastModel,"preset-8")
                tab.closeMap()
                tab.showSession()
                tryVerify(() => laneView()?.loaded === true)
                compare(laneView().modelId,"")
                compare(targets.lastModel,"")
            } finally {
                tab.closeMap()
                tab.showSession()
                tab.presetsResource = null
            }
        }

        function test_nestedCanvasKeepsParentOutsideChildren() {
            const row = {owner:{id:"root"},steps:[{id:"split",type:"splitter",bands:[{laneId:"low"},{laneId:"high"}]},{id:"sum",type:"sum",splitterId:"split"}]}
            const rows = [row,{owner:{id:"low"},steps:[{id:"eq",type:"processing"}]},{owner:{id:"high"},steps:[]}]
            const card = {width:200,height:132,gap:24,chrome:220,padding:8}
            const scene = LanePresentation.scene(row,rows,1000,card)
            compare(scene.bands.length,2)
            for (const box of scene.bands) {
                verify(box.x >= 0 && box.x+box.width <= 1000)
                verify(box.y >= 0 && box.y+box.height <= scene.height)
                for (const point of Object.values(scene.nodes)) verify(!LanePresentation.intersects(point,card,box))
            }
        }

        function test_freeCardGeometryStaysInsideOwner() {
            const frame = {width:800,height:400}, card = {width:200,height:140,gap:24}
            compare(LanePresentation.cardPosition(0,frame,card,{x:-20,y:900}),{x:0,y:260})
            compare(LanePresentation.cardPosition(1,frame,card,null),{x:224,y:0})
            compare(LanePresentation.cardPosition(3,frame,card,null),{x:0,y:164})
        }
        function test_splitConnectionsFollowEachBandAndSum() {
            const lanes = [
                {id:"root",kind:"bus",steps:[
                    {id:"before",type:"processing"},
                    {id:"split",type:"splitter",bands:[{laneId:"low"},{laneId:"high"}]},
                    {id:"sum",type:"sum",splitterId:"split"},
                    {id:"plugin",type:"vst3"}
                ]},
                {id:"low",kind:"band",steps:[{id:"low-eq",type:"processing"}]},
                {id:"high",kind:"band",steps:[]}
            ]
            const edges = LanePresentation.connections(lanes)
            compare(edges.filter(e => e.to.id === "sum").length,2)
            verify(!edges.some(e => e.from.id === "split" && e.to.id === "sum"))
            for (const id of ["low","high"]) {
                verify(edges.some(e => e.from.id === "split" && e.to.owner === id && e.to.id === "#entry"))
                verify(edges.some(e => e.from.owner === id && e.from.id === "#exit" && e.to.id === "sum"))
            }
            verify(edges.some(e => e.from.id === "sum" && e.to.id === "plugin"))
            for (const edge of edges.filter(e => !e.structural)) {
                compare(edge.from.owner,edge.owner)
                compare(edge.to.owner,edge.owner)
            }
        }


        // Glisser une carte sur la carte place le bloc, sans commande moteur ni changement d'ordre.
        function test_freeCardMovesOnlyInsideItsBand() {
            const step = {id:"free-eq",stage:"eq",type:"processing",custom:true,model:"eq"}
            const split = {id:"free-split",type:"splitter",bands:[{laneId:"free-low",fromHz:0,toHz:1000},{laneId:"free-high",fromHz:1000,toHz:24000}]}
            targets.laneData = [
                {id:"free-root",kind:"bus",name:"Bus test",width:2,revision:1,steps:[split,{id:"free-sum",type:"sum",splitterId:split.id}]},
                {id:"free-low",kind:"band",splitterId:split.id,parentLaneId:"free-root",width:2,revision:1,steps:[step]},
                {id:"free-high",kind:"band",splitterId:split.id,parentLaneId:"free-root",width:2,revision:1,steps:[]}
            ]
            targets.change = null
            const count = targets.moveCount
            openMap()
            tryVerify(() => !!laneView())
            const view = laneView()
            try {
                view.resetPlacements("free-root")
                view.openLane("free-root")
                tryVerify(() => !!child(view,"lane-node-free-eq"))
                waitForPolish(view); waitForRendering(view)
                const node = child(view,"lane-node-free-eq"), card = child(view,"lane-step-free-eq")
                const x = node.x, y = node.y
                mouseDrag(card,card.width/2,card.height/2,60,30)
                tryVerify(() => node.x !== x || node.y !== y)
                compare(targets.moveCount,count)
                compare(targets.change,null)
                compare(view.lanes.find(l => l.id === "free-low").steps[0].id,step.id)
                compare(view.lanes.find(l => l.id === "free-root").steps[0].id,split.id)
                verify(testBridge.captureMeasures(root.Window.window,"couloirs-libres"))
            } finally {
                view.resetPlacements("free-root")
                root.standalone = true
            }
        }

        function test_mapZoomAndExistingPanels() {
            targets.laneData=[{id:"zoom-panel",kind:"bus",name:"Bus",width:2,revision:1,
                steps:[{id:"zoom-card",stage:"eq",type:"processing",model:"eq",custom:true}]}]
            targets.change=null
            const moves=targets.moveCount
            openMap()
            const view=laneView()
            view.openLane("zoom-panel")
            view.libraryOpen=true; view.inspectorOpen=true
            waitForPolish(view); waitForRendering(view)
            tryVerify(()=>!!child(view,"lane-node-zoom-card"))
            const left=child(view,"lane-library-panel"), right=child(view,"lane-inspector-panel")
            const panes=child(view,"lane-panes"), node=child(view,"lane-node-zoom-card")
            const canvas=child(view,"lane-map-canvas")
            const x=node.x, y=node.y, width=left.width
            mouseDrag(panes,left.x+left.width+4,panes.height/2,80,0)
            tryVerify(()=>left.width>width+30)
            const rightWidth=right.width
            mouseDrag(panes,right.x-4,panes.height/2,-60,0)
            tryVerify(()=>right.width>rightWidth+20)
            // Le zoom est optique : il ne déplace aucun bloc et n'envoie aucune commande.
            mouseClick(child(view,"lane-map-zoom-out"))
            verify(canvas.zoom<1)
            compare(node.x,x); compare(node.y,y)
            compare(targets.change,null); compare(targets.moveCount,moves)
            mouseClick(child(view,"lane-map-zoom-reset")); compare(canvas.zoom,1)
            const pan=child(view,"lane-map-pan")
            mouseWheel(pan,pan.width/2,pan.height/2,0,120,Qt.NoButton,Qt.ControlModifier)
            tryVerify(()=>canvas.zoom>1)
            mouseClick(child(view,"lane-map-zoom-reset")); compare(canvas.zoom,1)
            mouseClick(child(view,"lane-map-zoom-in")); verify(canvas.zoom>1)
            left.ouvert=false
            tryCompare(view,"libraryOpen",false)
            mouseClick(child(view,"lane-library-drawer"))
            tryCompare(left,"ouvert",true)
            left.flottant=true; tryCompare(left.fenetreFlottante,"visible",true)
            left.flottant=false
            root.Window.window.requestActivate()
            view.forceActiveFocus()
            compare(targets.change,null); compare(targets.moveCount,moves)
            canvas.zoomAt(1)
            waitForPolish(view); waitForRendering(view)
            verify(testBridge.captureMeasures(root.Window.window,"couloirs-panneaux-zoom"))
            root.standalone = true
        }

        function test_masterRender() {
            const id = stateFixture.sources[0].id
            targets.laneData = [{id:"music",name:"Piano",kind:"source",sourceId:id,sourceFile:"C:/musique.wav",width:2,revision:1,
                                steps:[{id:"transpose",stage:"pitch",type:"processing",model:"pitch"}]}]
            openMap()
            const view = laneView()
            try {
                view.openLane("music")
                const button = child(view,"lane-render-master")
                verify(button.enabled)
                waitForPolish(view); waitForRendering(view)
                verify(testBridge.captureMeasures(root.Window.window,"bouton"))
                button.clicked()
                const dialog = findChild(view,"master-render-dialog")
                tryCompare(dialog,"visible",true)
                const interpolation = findChild(dialog,"render-interpolation")
                const precision = findChild(dialog,"render-precision")
                const start = findChild(dialog,"start-master-render")
                compare(interpolation.currentIndex,-1)
                compare(precision.currentIndex,-1)
                verify(!start.enabled)
                compare(dialog.missing, "Choisissez le WAV de sortie.")
                dialog.outputPath = "C:/piano-master.wav"
                compare(dialog.missing, "Choisissez l’interpolation.")
                interpolation.currentIndex = 2
                compare(dialog.missing, "Choisissez la précision du WAV.")
                dialog.outputPath = ""
                precision.currentIndex = 1
                verify(!start.enabled)
                compare(dialog.inputPath,"C:/musique.wav")
                dialog.outputPath = dialog.inputPath
                verify(!start.enabled)
                dialog.outputPath = "C:/piano-master.wav"
                tryCompare(start,"enabled",true)
                tryVerify(() => dialog.height > 200 && dialog.height <= root.height)
                waitForPolish(view); waitForRendering(view)
                verify(testBridge.captureMeasures(root.Window.window,"dialog"))
                view.lanes = [{id:"music",kind:"source",sourceId:id,name:"Entrée",steps:[]}]
                tryCompare(dialog,"inputPath","")
                compare(dialog.outputPath,"")
                verify(!start.enabled)
                dialog.close()
            } finally { root.standalone = true }
        }

        function test_singleStereoProbe() {
            const sourceId = stateFixture.sources[0].id
            targets.laneData = [{id:"solo-pair",kind:"source",sourceId,name:"Platine",width:2,steps:[],revision:1}]
            openMap()
            const view = laneView()
            const point = "solo-pair@entry"
            try {
                view.sourceModel = {indexOf: id => id === sourceId ? 0 : -1,
                                    get: i => ({ inputs:[{first:15,width:2}] })}
                view.openLane("solo-pair")
                view.setSpectrumPoint(point,true)
                tryVerify(() => !!inMap(view,"lane-spectrum-point-"+point))
                const probe = inMap(view,"lane-spectrum-point-"+point)
                verify(probe.caption.includes("Entrées 15–16"))
                fakeApi.eventReceived("laneSpectrum",{point,bands:Array(31).fill(-30),stereoRms:[0.1,0.01],peakDb:-6})
                tryCompare(probe,"levels",[-20,-40])
                compare(probe.channelName(0),"15 G")
                compare(probe.channelName(1),"16 D")
                probe.measurements.open()
                const choice = findChild(probe.measurements.contentItem,"lane-measure-channels")
                compare(choice.choices.length,3)
                probe.measurements.close()
            } finally {
                view.setSpectrumPoint(point,false)
                root.standalone = true
            }
        }

        // Les éléments de la maquette portable se trouvent aussi dans la bibliothèque des couloirs.
        function test_inlineProcessors_data() {
            return [{tag:"stéréo", width:2}, {tag:"paire 3–4 sur huit canaux", width:8}]
        }
        function test_inlineProcessors(data) {
            const effects = Object.values(parametersFixture.source.lp.scDsp)
            const steps = ["volume","digitalFilter","maximizer"].map(id => {
                const effect = effects.find(e => e.id === "scmixer." + id)
                return {id,stage:"lp",type:"processing",custom:true,model:"LPF",settings:{},effectId:effect.id,
                    variant:{name:effect.label,def:effect.def,id:effect.variantId,controls:effect.parameters}}
            })
            if (data.width === 8)
                for (const step of steps) {
                    step.routedWidth = data.width
                    step.channels = {first:3,width:2}
                }
            targets.laneData = [{id:"rack",kind:"bus",width:data.width,name:"Bus",revision:1,library:[],steps}]
            targets.change = null
            openMap()
            const view = laneView()
            try {
                view.openLane("rack")
                const control = key => inMap(view,"lane-"+key)
                tryVerify(() => !!control("digitalFilter-hz"))
                for (const step of steps) {
                    const summary = control("inline-channels-" + step.id)
                    compare(summary.visible, data.width === 8)
                    if (summary.visible) {
                        compare(summary.text, "Partiel · 2/8 · Canaux 3–4")
                        verify(!summary.truncated)
                    }
                }
                const filter = control("digitalFilter-hz")
                fuzzyCompare(filter.actual,3010,0.01)
                compare(control("digitalFilter-inertiaMs").actual,0)
                fuzzyCompare(control("digitalFilter-rippleDb").actual,0.01,0.00001)
                compare(control("maximizer-thresholdDb").actual,-0.02)
                verify(filter.width > 40)
                verify(control("step-digitalFilter").height >= 190)
                const gain = control("volume-volume")
                compare(gain.value,1)
                gain.value = 0.4
                gain.moved()
                compare(targets.change.fields.values,{volume:0.4})
                targets.change.done({lane:targets.laneData[0]},"")
            } finally { targets.change = null; root.standalone = true }
        }

        function test_libraryMeterAndPad() {
            const effect = (id,values) => ({id,stage:"lp",type:"processing",custom:true,model:"fx",settings:{},
                variant:{id:"fx-"+id,name:"Effet",controls:[{name:"cutoff",min:20,max:20000,default:1000,scale:"log"},
                                                           {name:"drive",min:0,max:10,default:2}],values}})
            const lane = {id:"elements",kind:"bus",width:2,name:"Bus",revision:1,library:[],
                          steps:[effect("one",{cutoff:200,drive:5})]}
            targets.laneData = [lane]; targets.change = null
            openMap()
            const view = laneView(), point = "elements@one"
            try {
                view.openLane("elements")
                const row = view.rowOf("elements"), offers = view.toolOffers(row)
                view.insert(row, offers.find(o => o.type === "stereoMeter"), "one")
                tryVerify(() => !!inMap(view,"lane-meter-"+point))
                const meter = inMap(view,"lane-meter-"+point)
                verify(meter.visible)
                compare(tab.modelProbes(),[{point,mode:"meter"}])
                fakeApi.eventReceived("laneSpectrum",{point,bands:Array(31).fill(-30),stereoRms:[0.1,0.01],peakDb:-6})
                tryCompare(meter,"levels",[-20,-40])
                compare(meter.heldPeakDb,-6)
                compare(inMap(view,"lane-meter-bar-0").rmsDb,-20)
                // Une barre par canal, côte à côte, sur toute la hauteur de la carte.
                tryVerify(() => inMap(view,"lane-meter-bar-0").height > 50)
                verify(inMap(view,"lane-meter-bar-1").parent.x >= inMap(view,"lane-meter-bar-0").parent.x + inMap(view,"lane-meter-bar-0").width)
                fakeApi.eventReceived("laneSpectrum",{point,bands:Array(31).fill(-30),stereoRms:[0.1,0.01],peakDb:-30})
                compare(meter.heldPeakDb,-6)

                view.setSpectrumPoint(point,"history")
                tryVerify(() => inMap(view,"lane-spectrogram-"+point)?.visible)
                verify(!inMap(view,"lane-meter-"+point).visible)
                view.insert(row, offers.find(o => o.type === "stereoMeter"), "one")
                compare(tab.modelProbes(),[{point,mode:"history"}])
                view.setSpectrumPoint(point,"meter")
                tryVerify(() => inMap(view,"lane-meter-"+point)?.visible)
                verify(!inMap(view,"lane-spectrogram-"+point).visible)

                view.insert(row, offers.find(o => o.type === "pad"), "one")
                tryVerify(() => !!inMap(view,"lane-pad-"+point))
                const pad = inMap(view,"lane-pad-"+point), surface = inMap(view,"lane-pad-surface-"+point)
                compare(pad.across.key,"cutoff"); compare(pad.up.key,"drive")
                fuzzyCompare(surface.px,1/3,0.001); fuzzyCompare(surface.py,0.5,0.001)
                tryVerify(() => surface.width > 50 && surface.height > 20)
                waitForPolish(view); waitForRendering(view)
                view.laneMapCanvas.fit(); wait(300)
                waitForPolish(view); waitForRendering(view)
                testBridge.captureMeasures(root.Window.window,"elements")
                // Un geste règle les deux axes en une demande, et survit à la confirmation du moteur.
                mousePress(surface,surface.width-1,1)
                compare(targets.change.step,"one")
                compare(targets.change.fields.values,{cutoff:20000,drive:10})
                const confirmed = Object.assign({},lane,{revision:2,steps:[effect("one",{cutoff:20000,drive:10})]})
                targets.laneData = [confirmed]
                targets.change.done({lane:confirmed},"")
                tryVerify(() => pad.across.value === 20000)
                verify(inMap(view,"lane-pad-"+point) === pad)
                targets.change = null
                mouseMove(surface,1,surface.height-1)
                tryVerify(() => !!targets.change)
                compare(targets.change.fields.values,{cutoff:20,drive:0})
                // Le retour à la valeur confirmée avant la réponse du moteur n'est pas perdu.
                mouseMove(surface,surface.width-1,1)
                compare(view.editQueue["elements/one/values"].fields.values,{cutoff:20000,drive:10})
                mouseRelease(surface,surface.width-1,1)
                // Un réglage à pas entier avance d'un pas à chaque flèche.
                compare(pad.nudge({source:{},position:0.5,confirmedValue:0,stepSize:1,positionToValue:p => Math.round((p-0.5)*24),
                                   clampValue:v => v},1),1)
                const sheet = child(pad,"lane-pad-sheet-x")
                compare(sheet.stage,"lp"); compare(sheet.appliedVariant.id,"fx-one")
                view.setPad(point,null)
                tryVerify(() => !inMap(view,"lane-pad-"+point))
            } finally {
                view.setPad(point,null)
                view.setSpectrumPoint(point,false)
                root.standalone = true
            }
        }

        function test_modelProbesWithoutMap() {
            const before = tab.modelProbes()
            const rows = [{point:"pair-9@entry", mode:"history", channels:"all", fields:["peakDb"]},
                {point:"pair-11@entry", mode:"spectrum", channels:{first:1,width:2}, fields:[]}]
            try {
                tab.visible = false
                tab.restoreProbes(rows)
                compare(tab.modelProbes(), rows)
                openMap()
                const view = laneView()
                compare(view.spectrumPoints["pair-9@entry"],"history")
                compare(view.spectrumChannels["pair-11@entry"],{first:1,width:2})
                compare(view.visibleFields("pair-11@entry"),[])
                view.setSpectrumPoint("pair-11@entry",false)
                tab.visible = false
                compare(tab.modelProbes(),[rows[0]])
                tab.restoreProbes([])
                compare(tab.modelProbes(),[])
            } finally {
                tab.restoreProbes(before)
                root.standalone = true
                tab.visible = true
            }
        }

        function test_pairProbes() {
            const pairs = [9,11,13,15]
            const split = {id:"sep",type:"splitter",mode:"pairs",bands:pairs.map(n => ({laneId:"pair-"+n}))}
            const source = {id:"four",kind:"source",sourceId:stateFixture.sources[0].id,name:"Mixxx",width:8,inputPairs:pairs,revision:1,
                steps:[{id:"input4",stage:"input",type:"processing",model:"input"},split,{id:"sum4",type:"sum",splitterId:"sep"}]}
            targets.laneData = [source].concat(split.bands.map(b => ({id:b.laneId,kind:"band",parentLaneId:"four",splitterId:"sep",width:8,revision:1,steps:[]})))
            openMap()
            const view = laneView()
            const points = pairs.map(n => "pair-"+n+"@entry")
            try {
                view.openLane("four")
                view.compactCards = false
                compare(view.spectrumKey("four@input4"),"four@input4")
                compare(view.bandName({pair:11}),"Entrées 11–12")
                compare(view.channelLabels(source,2,"four@sum4")[0],"1–2 · somme stéréo")
                for (const point of points.concat(["four@sum4"])) {
                    view.setSpectrumPoint(point,true)
                    const key = point+"#1:2"
                    tryVerify(() => view.spectrumWanted.includes(key))
                    tryVerify(() => !!inMap(view,"lane-spectrum-point-"+point))
                    const probe = inMap(view,"lane-spectrum-point-"+point)
                    const first = pairs[points.indexOf(point)]
                    verify(probe.caption.includes(first ? "Entrées "+first+"–"+(first+1) : "Sortie de somme"))
                    fakeApi.eventReceived("laneSpectrum",{point:key,bands:Array(31).fill(-30),stereoRms:[0.1,0.01],peakDb:-6,momentaryLufs:-14})
                    tryCompare(probe,"levels",[-20,-40])
                    compare(probe.channelName(0),(first || 1)+" G")
                    compare(probe.channelName(1),(first || 1)+1+" D")
                }
                view.setMeasuredChannels(points[0],null)
                compare(view.spectrumKey(points[0]),points[0])
                view.setMeasuredChannels(points[0],{first:3,width:2})
                compare(view.spectrumKey(points[0]),points[0]+"#3:2")
            } finally {
                view.setMeasuredChannels(points[0],{first:1,width:2})
                points.concat(["four@sum4"]).forEach(p => view.setSpectrumPoint(p,false))
                root.standalone = true
            }
        }

        function test_inputPairRouting() {
            const step = {id:"pair-entry",stage:"input",type:"processing",model:"input"}
            targets.laneData = [{id:"pairs",kind:"source",sourceId:stateFixture.sources[0].id,
                name:"Renoise",width:16,inputPairs:[3,1,5,7,9,11,13,15],steps:[step],revision:2}]
            targets.change = null
            openMap()
            const view = laneView()
            try {
                view.openLane("pairs")
                view.inspectorOpen = true
                view.select(view.rows[0],step)
                tryVerify(() => !!child(view,"lane-pair-gain"))
                const gain = child(view,"lane-pair-gain")
                const split = child(view,"lane-pair-split")
                verify(!split.enabled)
                verify(!child(view,"lane-pair-sum").enabled)
                gain.currentIndex = 1
                tryVerify(() => split.enabled)
                split.clicked()
                tryVerify(() => !!targets.change)
                compare(targets.change.fields.pairRouting.mode,"separate")
                compare(targets.change.fields.pairRouting.gain,"average")
            } finally { root.standalone = true }
        }

        function test_libraryManualGroup() {
            targets.laneData = [{id:"vst-lib",kind:"bus",name:"Bus",width:2,steps:[],revision:1,
                library:[{type:"vst3",after:[null]}]}]
            openMap()
            const view = laneView()
            const saved = view.vstCatalog
            function catalog(path, categories) {
                return {document:{effects:[{cid:"test-class",path,name:"Test FX",categories}]},refresh:()=>{}}
            }
            try {
                view.vstCatalog = catalog("old.vst3", [])
                view.openLane("vst-lib")
                view.libraryOpen = true
                const search = child(view,"lane-library-search")
                search.text = "Test FX"
                tryVerify(() => !!child(view,"lane-classify-old.vst3"))
                mouseClick(child(view,"lane-classify-old.vst3"))
                const dialog = findChild(view,"vst-classification")
                tryVerify(() => dialog.visible)
                const theme = findChild(dialog,"vst-theme")
                const sub = findChild(dialog,"vst-subgroup")
                const save = findChild(dialog,"vst-save-group")
                theme.editText = " "
                verify(!save.enabled)
                theme.editText = " Studio "
                sub.editText = " Voix "
                mouseClick(save)
                tryVerify(() => !dialog.visible)
                search.text = ""
                view.vstCatalog = catalog("new.vst3", ["delay"])
                const nested = "lane-library-section-" + JSON.stringify(["VST3 · Studio","Voix"])
                tryVerify(() => !!child(view,nested) && !!child(view,"lane-library-new.vst3"))
                mouseClick(child(view,nested))
                tryVerify(() => !child(view,"lane-library-new.vst3"))
                search.text = "voix"
                tryVerify(() => !!child(view,"lane-classify-new.vst3"))
                tryVerify(() => child(view,nested)?.text.includes("Studio › Voix"))
                search.text = ""
                tryVerify(() => !!child(view,"lane-library-new.vst3"))
                search.text = "voix"
                tryVerify(() => !!child(view,"lane-classify-new.vst3"))
                mouseClick(child(view,"lane-classify-new.vst3"))
                tryVerify(() => dialog.visible)
                compare(theme.editText,"Studio")
                compare(sub.editText,"Voix")
                mouseClick(findChild(dialog,"vst-automatic"))
                search.text = ""
                tryVerify(() => !!child(view,"lane-library-section-VST3 · Délais") && !!child(view,"lane-library-new.vst3"))
                verify(!child(view,nested))
            } finally { view.vstCatalog = saved; root.standalone = true }
        }

        function test_libraryVstSections() {
            targets.laneData = [{id:"vst-lib",kind:"bus",name:"Bus",width:2,steps:[],revision:1,
                library:[{type:"vst3",after:[null]}]}]
            openMap()
            const view = laneView()
            const saved = view.vstCatalog
            try {
                view.vstCatalog = {document:{effects:[{path:"test.vst3",name:"Test EQ",categories:["eq"]}]},refresh:()=>{}}
                view.openLane("vst-lib")
                view.libraryOpen = true
                const header = "lane-library-section-VST3 · Égalisation"
                tryVerify(() => !!child(view,header))
                verify(!child(view,"lane-library-test.vst3"))
                mouseClick(child(view,header))
                tryVerify(() => !!child(view,"lane-library-test.vst3"))
                view.libraryOpen = false
                view.libraryOpen = true
                tryVerify(() => !!child(view,"lane-library-test.vst3"))
                mouseClick(child(view,header))
                tryVerify(() => !child(view,"lane-library-test.vst3"))
            } finally { view.vstCatalog = saved; root.standalone = true }
        }

        function test_libraryCategories() {
            const offer = {type:"processing",stage:"lp",label:"GFX RLPF",category:"Filters",after:["eq"]}
            targets.laneData = [{id:"lib",kind:"bus",width:2,name:"Bus",revision:1,
                steps:[{id:"eq",stage:"eq",type:"processing",custom:true}],library:[offer]}]
            openMap()
            const view = laneView()
            try {
                view.openLane("lib")
                view.libraryOpen = true
                view.inspectorOpen = false
                const search = child(view,"lane-library-search")
                const data = {id:"source.lp",variantId:"mine",category:"Filters",label:"Mon filtre"}
                fakeApi.eventReceived("dspVariants.changed",data)
                compare(view.lanes[0].library.length,2)
                const original = view.lanes
                fakeApi.eventReceived("dspVariants.changed",data)
                verify(original === view.lanes)
                fakeApi.eventReceived("dspVariants.changed",Object.assign({},data,{removed:true}))
                compare(view.lanes[0].library.length,1)
                search.text = "filtres"
                tryVerify(() => !!child(view,"lane-library-section-SC-DSP · Filtres"))
                tryVerify(() => !!child(view,"lane-library-lp"))
                mouseClick(child(view,"lane-library-lp"))
                tryVerify(() => findChild(root.Window.window.contentItem,"lane-confirm-processing")?.visible === true)
                keyClick(Qt.Key_Escape)
            } finally { root.standalone = true }
        }

        function test_libraryNoUnavailableMessageDuringMute() {
            const offer={type:"processing",stage:"lp",label:"GFX RLPF",category:"Filters",after:["eq"]}
            const lane={id:"lib-mute",kind:"bus",width:2,name:"Bus",revision:1,canMute:true,
                steps:[{id:"eq",stage:"eq",type:"processing",custom:true}],library:[offer]}
            targets.laneData=[lane]; targets.change=null
            openMap()
            const view=laneView()
            try {
                view.openLane(lane.id)
                view.libraryOpen=true; view.inspectorOpen=false
                child(view,"lane-library-search").text="filtres"
                tryVerify(() => !!child(view,"lane-library-lp") && view.editable)
                const tile=child(view,"lane-library-lp"), entry=tile.parent.parent
                compare(entry.reason,""); verify(tile.enabled)
                waitForPolish(entry)
                const height=entry.implicitHeight

                view.monitor(view.rows[0],{mute:true},false)
                const mute=targets.change
                compare(mute.fields,{mute:true})
                verify(!view.editable && view.adjustable)
                verify(!tile.enabled) // Une mutation reste interdite jusqu'à la fin de la précédente.
                compare(entry.reason,"")
                waitForPolish(entry)
                compare(entry.implicitHeight,height)

                const changed=Object.assign({},lane,{revision:2,mute:true})
                targets.laneData=[changed]
                mute.done({lane:changed},"")
                tryVerify(() => view.editable && view.lanes[0].revision===2 && child(view,"lane-library-lp")?.enabled)
                compare(child(view,"lane-library-lp").parent.parent.reason,"")
            } finally { root.standalone = true }
        }

        // Bibliothèque : une tuile lâchée sur une carte n'insère rien ; lâchée sur un lien, elle insère à cet endroit.
        function test_libraryOnlyAcceptsExplicitConnection() {
            const offer={type:"processing",stage:"eq",label:"Égaliseur",after:["slot-eq"]}
            const lane={id:"slot-owner",kind:"bus",width:2,name:"Bus",revision:1,destinations:[],
                steps:[{id:"slot-eq",stage:"eq",type:"processing",model:"eq",custom:true}],library:[offer]}
            targets.laneData=[lane]; targets.change=null
            openMap()
            const view=laneView()
            try {
                view.openLane("slot-owner")
                view.libraryOpen=true; view.inspectorOpen=false
                waitForPolish(view); waitForRendering(view)
                tryVerify(() => !!child(view,"lane-library-section-Traitements"))
                if (!child(view,"lane-library-eq")) mouseClick(child(view,"lane-library-section-Traitements"))
                tryVerify(()=>!!child(view,"lane-library-eq") && !!child(view,"lane-step-slot-eq"))
                const tile=child(view,"lane-library-eq"), card=child(view,"lane-step-slot-eq")
                const invalid=tile.mapFromItem(card,card.width/2,card.height/2)
                mouseDrag(tile,tile.width/2,tile.height/2,invalid.x-tile.width/2,invalid.y-tile.height/2)
                compare(targets.change,null)
                const spot=child(view,"lane-spot-slot-eq:out→slot-owner#disconnected:in")
                verify(spot)
                const valid=tile.mapFromItem(spot,spot.width/2,spot.height/2)
                mousePress(tile,tile.width/2,tile.height/2)
                mouseMove(tile,tile.width/2+20,tile.height/2,20)
                mouseMove(tile,valid.x,valid.y,20)
                mouseRelease(tile,valid.x,valid.y)
                tryVerify(()=>!!targets.change)
                compare(targets.change.body,{type:"processing",stage:"eq",after:"slot-eq"})
                compare(view.lanes[0].steps.length,1)
                targets.change.done(null,"Refus de test")
            } finally { root.standalone = true }
        }

        function test_wetDry() {
            const step = {id:"mix",type:"selector",pointB:"entry",selectedB:false,wetPct:25,bypass:false,canBypass:true}
            const offers = ["wetDry",undefined].map(mode=>({type:"selector",mode,after:["a","b","mix"],pointsAfter:{mix:["entry","a","b","mix"]}}))
            targets.laneData = [{id:"music",kind:"bus",name:"Musique",width:2,steps:[{id:"a",type:"processing",stage:"hp",custom:true},{id:"b",type:"processing",stage:"eq",custom:true},step],revision:1,library:offers,moveTargets:{mix:["a","b"]}}]
            targets.change = null
            openMap()
            const view = laneView()
            try {
                tryVerify(() => view.editable && view.lanes.length === 1)
                view.openLane("music")
                view.inspectorOpen = true
                view.select(view.rowOf("music"),step)
                tryVerify(() => !!child(view,"lane-wet-dry")?.visible)
                const wet = child(view,"lane-wet-dry")
                verify(wet.enabled)
                compare(wet.to,100)
                compare(wet.value,25)
                wet.value = 75
                wet.moved()
                tryVerify(() => !!targets.change)
                compare(targets.change.fields,{settings:{wetPct:75}})
                targets.change.done(null,"Refus de test")
                tryCompare(wet,"value",25)
                view.select(view.rowOf("music"),view.rowOf("music").steps[0])
                tryVerify(() => !child(view,"lane-wet-dry")?.visible)
                view.select(view.rowOf("music"),step)
                tryVerify(() => !!child(view,"lane-wet-dry")?.visible)
                compare(child(view,"lane-wet-dry").value,25)
                const dry = child(view,"lane-dry-before")
                const after = child(view,"lane-wet-after")
                tryCompare(dry,"currentIndex",0)
                compare(after.currentIndex,1)
                dry.activated(1)
                tryVerify(() => targets.change?.fields?.pointB === "a")
                targets.change.done(null,"Refus")
                tryVerify(() => view.editable)
                after.activated(0)
                compare(targets.moveRequest.after,"a")
                targets.moveRequest.done(null,"Refus")
                tryVerify(() => view.editable)
                view.insert(view.rowOf("music"),offers[0],"mix",null,"entry")
                compare(targets.change.body,{type:"selector",mode:"wetDry",after:"mix",pointB:"entry"})
                targets.change.done(null,"Refus")
            } finally { targets.change=null; root.standalone = true }
        }

        function test_laneToneSwitches() {
            const step = {id:"tone", stage:"laneTone", model:"laneTone", type:"processing", custom:true,
                bypass:true, canBypass:true, settings:{frequency:1000, replace:false, fade:false, emitting:false}}
            targets.laneData = [{id:"music",kind:"source",sourceId:"src-1",name:"Musique",width:2,steps:[step],revision:1}]
            targets.change = null
            openMap()
            tryVerify(() => !!laneView())
            const view = laneView()
            try {
                tryVerify(() => view.editable && view.lanes.length === 1)
                view.openLane("music")
                view.inspectorOpen = true
                view.select(view.rowOf("music"),step)
                tryVerify(() => !!child(view,"lane-custom-controls"))
                const controls = child(view,"lane-custom-controls")
                const active = child(view,"lane-tone-active")
                compare(controls.shownCount,4)
                verify(!active.checked && active.enabled)
                verify(!controls.control("emitting").enabled)
                verify(controls.control("frequency").enabled && controls.control("fade").enabled && controls.control("replace").enabled)
                active.toggled(true)
                tryVerify(() => !!targets.change)
                compare(targets.change.fields,{bypass:false})
                targets.change.done(null,"Refus de test")
                verify(!active.checked && !controls.control("emitting").enabled)
            } finally { targets.change=null; root.standalone = true }
        }

        function test_insertedEqualizerUsesTheGraph() {
            const settings = {};
            parametersFixture.source.eq.fields.forEach(field => settings[field.key] = field["default"]);
            const step = {id:"inserted-eq",stage:"eq",type:"processing",custom:true,bypass:false,
                settings:Object.assign(settings,{inserted:true})};
            targets.laneData = [{id:"music",kind:"source",sourceId:"src-1",name:"Musique",width:2,steps:[step],revision:1}];
            targets.change = null;
            openMap();
            const view = laneView();
            try {
                tryVerify(() => view.editable && view.lanes.length === 1);
                view.runtime = {sampleRateActual:48000};
                view.openLane("music");
                view.openSheet(view.rowOf("music"), step);
                tryVerify(() => !!child(view,"lane-equalizer-controls")?.visible);
                const eq = child(view,"lane-equalizer-controls");
                const graph = child(eq,"graph-eq");
                tryVerify(() => graph.series[3]?.points.length === 160);
                verify(!child(view,"lane-custom-controls"));
                verify(!child(eq,"stage-reset-all").visible);
                verify(!child(eq,"stage-activation").visible);
                const area = child(graph,"graph-eq-add-point");
                tryVerify(() => area.visible && area.enabled && area.width > 0);
                waitForRendering(area);
                mouseClick(area, area.width * .6, area.height * .25, Qt.RightButton);
                const menu = eq.addPointMenu;
                tryVerify(() => menu.opened);
                compare(targets.change,null);
                menu.itemAt(3).triggered();
                menu.close();
                tryVerify(() => !!targets.change);
                compare(targets.change.step, step.id);
                compare(targets.change.fields.settings.band1Enabled, true);
                compare(targets.change.fields.settings.band1HighPass, true);
                compare(targets.change.fields.settings.band1LowPass, false);
                targets.change.done(null,"Refus de test");
            } finally { targets.change = null; root.standalone = true; }
        }

        function test_customMultibandInStereoBranch() {
            const split = {id:"pair-split",type:"splitter",mode:"pairs",pairGain:"unity",bands:[
                {laneId:"pair-a",fromHz:0,toHz:24000}, {laneId:"pair-b",fromHz:0,toHz:24000}]}
            const band = {thresholdDb:-20,slopeBelow:1,slopeAbove:0.25,attackMs:10,releaseMs:100,mul:1,add:0,bypass:false}
            const step = {id:"comp-pair",stage:"bandCompressor",model:"bandCompressor",type:"processing",
                custom:true,bypass:false,canBypass:true,canRouteChannels:true,routedWidth:2,
                settings:{low:band,mid:band,high:band,crossover:{lowMidFreq:250,midHighFreq:4000}}}
            targets.laneData = [
                {id:"pair-root",kind:"source",sourceId:"src-1",name:"Musique",width:4,inputPairs:[9,11],revision:1,
                    steps:[split,{id:"pair-sum",type:"sum",splitterId:split.id}]},
                {id:"pair-a",kind:"band",parentLaneId:"pair-root",splitterId:split.id,name:"9–10",width:2,revision:1,steps:[]},
                {id:"pair-b",kind:"band",parentLaneId:"pair-root",splitterId:split.id,name:"11–12",width:2,revision:1,steps:[step]}
            ]
            targets.change = null
            openMap()
            const view = laneView()
            try {
                tryVerify(() => view.editable && view.lanes.length === 3)
                view.runtime = {sampleRateActual:48000}
                view.openLane("pair-root")
                view.openSheet(view.rowOf("pair-b"),step)
                tryVerify(() => !!child(view,"lane-multiband-controls")?.visible)
                const multiband = child(view,"lane-multiband-controls")
                const splitControls = child(multiband,"panel-crossover")
                const low = child(multiband,"band-low").controls
                verify(splitControls.control("lowMidFreq").visible)
                verify(low.control("thresholdDb").visible)
                verify(child(multiband,"band-mid") && child(multiband,"band-high"))
                compare(child(multiband,"graph-crossover").series[0].points.length,160)
                verify(!child(multiband,"stage-reset-all").visible)
                splitControls.send("lowMidFreq",350)
                tryVerify(() => !!targets.change)
                compare(targets.change.lane,"pair-b")
                compare(targets.change.step,"comp-pair")
                compare(targets.change.fields,{settings:{crossover:{lowMidFreq:350}}})
                low.send("thresholdDb",-30)
                low.send("attackMs",18)
                targets.change.done({lane:Object.assign({},targets.laneData[2],{revision:2})}, "")
                tryVerify(() => targets.change.fields.settings.low !== undefined)
                compare(targets.change.fields,{settings:{low:{thresholdDb:-30,attackMs:18}}})
                targets.change.done(null,"Refus de test")
            } finally { targets.change = null; root.standalone = true }
        }

        function test_customCompressorCurve() {
            const step = {id:"comp",stage:"inputCompressor",model:"Compander",type:"processing",custom:true,
                bypass:false,canBypass:true,settings:{thresholdDb:-18,slopeAbove:0.5,slopeBelow:1,mul:1,bypass:false}}
            targets.laneData = [{id:"voice",kind:"bus",name:"Voix",width:2,steps:[step],revision:1}]
            openMap()
            const view = laneView()
            try {
                tryVerify(() => view.editable && view.lanes.length === 1)
                view.openLane("voice")
                view.openSheet(view.rowOf("voice"),step)
                tryVerify(() => !!child(view,"lane-compressor-graph")?.visible)
                const graph = child(view,"lane-compressor-graph")
                compare(graph.series[0].points.length,97)
                compare(graph.thresholds[0].value,-18)
                verify(graph.height > 0)
                waitForPolish(view); waitForRendering(view)
                verify(testBridge.captureMeasures(root.Window.window,"compresseur"))
            } finally { root.standalone = true }
        }

        function test_laneClip() {
            const step = {id:"clip",stage:"laneClip",model:"laneClip",type:"processing",custom:true,
                bypass:true,canBypass:true,settings:{thresholdDb:0,soft:false,startPct:80,oversample:false}}
            targets.laneData = [{id:"music",kind:"source",sourceId:"src-1",name:"Musique",width:2,steps:[step],revision:1}]
            targets.change = null
            openMap()
            tryVerify(() => !!laneView())
            const view = laneView()
            try {
                tryVerify(() => view.editable && view.lanes.length === 1)
                view.openLane("music")
                view.inspectorOpen = true
                view.select(view.rowOf("music"),step)
                tryVerify(() => !!findChild(view,"lane-custom-controls"))
                const controls = child(view,"lane-custom-controls")
                compare(controls.title,"Écrêteur")
                const guide = child(view,"lane-step-guide")
                verify(guide.visible && guide.text.includes("début de saturation"))
                compare(controls.shownCount,4)
                compare(controls.descriptors.implementation.synthDef,"mx_laneClip_{width}")
                const twice = Object.assign({},step,{settings:{thresholdDb:0,soft:false,oversample:true}})
                compare(view.stepDescriptor(view.lanes[0],twice).implementation.synthDef,"mx_laneClip2x_{width}")
                controls.send("soft",true)
                tryVerify(() => !!targets.change)
                compare(targets.change.fields,{settings:{soft:true}})
                targets.change.done(null,"Refus de test")
                compare(controls.value.soft,false)
            } finally { root.standalone = true }
        }

        function test_effectAndProbeChannels() {
            const step = {id:"clip",type:"processing",custom:true,stage:"laneClip",settings:{thresholdDb:0},canRouteChannels:true}
            targets.laneData = [{id:"trace",kind:"bus",width:4,name:"Trace",steps:[step],revision:1}]
            targets.change = null
            openMap()
            const view = laneView()
            const point = "trace@clip"
            try {
                tryVerify(() => view.editable && view.lanes.length === 1)
                view.openSheet(view.rowOf("trace"),step)
                const points = view.logPoints(["trace@clip#3:2","trace@entry#3:2"])
                compare(points["trace@entry#3:2"].order,0)
                compare(points["trace@clip#3:2"].order,1)
                compare(points["trace@clip#3:2"].measuredWidth,2)
                const output = {kind:"output",width:2,destinations:[{kind:"physical",firstChannel:7,width:2}]}
                verify(view.probeRouting(output,"entry","").io.includes("sorties 7–8"))
                const src = {kind:"source",width:8,inputPairs:[9,11,13,15],steps:[{id:"gain",inputFold:"unity"}]}
                verify(view.probeRouting(src,"entry","5:2").io.includes("entrées 13–14"))
                verify(view.probeRouting(src,"gain","1:2").io.includes("somme stéréo"))
                const choice = child(view,"lane-effect-channels")
                compare(choice.model[3],"3–4")
                tryVerify(() => !!choice.dsp)
                choice.dsp.sheet.hoveredRow = {keys:["channels"]}
                verify(choice.highlightedBySheet)
                choice.dsp.sheet.hoveredRow = null
                verify(!choice.highlightedBySheet)
                waitForPolish(view); waitForRendering(view)
                mouseMove(choice,choice.width/2,choice.height/2)
                tryCompare(choice.dsp,"hoveredControl","channels")
                choice.activated(3)
                tryVerify(() => !!targets.change)
                compare(targets.change.fields,{channels:{first:3,width:2}})
                targets.change.done(null,"Refus de test")
                view.setSpectrumPoint(point,true)
                tryVerify(() => !!inMap(view,"lane-spectrum-point-" + point))
                const probe = inMap(view,"lane-spectrum-point-" + point)
                probe.measurements.open()
                verify(!!findChild(probe.measurements.contentItem,"probe-quality"))
                const range = findChild(probe.measurements.contentItem,"lane-measure-channels")
                range.activated(3)
                tryVerify(() => view.spectrumWanted.includes(point + "#3:2"))
                probe.measurements.close()
            } finally {
                view.setMeasuredChannels(point,null)
                view.setSpectrumPoint(point,false)
                root.standalone = true
            }
        }

        function test_vstChannelChoice() {
            const step = {id:"rack",type:"vst3",plugin:{name:"Rack"},status:"active",pluginWidth:2}
            const sourceId = stateFixture.sources[0].id
            targets.laneData = [{id:"music",kind:"source",sourceId,name:"Paires",width:4,steps:[step],revision:2}]
            targets.change = null
            openMap()
            const view = laneView()
            tryVerify(() => view.editable && view.lanes.length === 1)
            view.sourceModel = {indexOf: id => id === sourceId ? 0 : -1,
                                get: i => ({inputs:[{first:3,width:2},{first:1,width:2}]})}
            view.openSheet(view.rowOf("music"),step)
            const combo = child(view,"lane-vst-channels")
            verify(combo && combo.visible && combo.enabled)
            compare(combo.model,["1–2 · entrées 3–4","2–3 · entrées 4, 1","3–4 · entrées 1–2"])
            compare(view.channelLabels({kind:"bus",width:66},2)[64],"65–66")
            compare(view.channelLabels({kind:"bus",width:4},2),["1–2","2–3","3–4"])
            compare(view.channelLabels({kind:"bus",width:2},2),[])
            compare(combo.currentIndex,0)
            combo.activated(2)
            tryVerify(() => !!targets.change)
            compare(targets.change.fields,{firstChannel:3})
            compare(targets.change.step,"rack")
            targets.change.done(null,"Refus de test")
            compare(combo.currentIndex,0)
        }

        function test_askVstPair() {
            targets.laneData = [{id:"music",kind:"source",width:8,inputPairs:[9,11,13,15],name:"Paires",steps:[],revision:1}]
            openMap()
            const view = laneView()
            tryVerify(() => view.editable && view.lanes.length === 1)
            view.vstCatalog = {document:{effects:[{path:"test.vst3",layout:{inputs:[2],outputs:[2]}}]},refresh:()=>{}}
            const body = {type:"vst3",pluginPath:"test.vst3"}
            let sent = false
            view.withVstPair(view.rowOf("music"),body,()=>{sent=true})
            const dialog = findChild(view,"lane-vst-pair")
            tryCompare(dialog,"opened",true)
            const list = findChild(dialog.contentItem,"lane-vst-pair-list")
            compare(list.currentIndex,-1)
            compare(dialog.options.map(o=>o.first),[1,3,5,7])
            compare(dialog.options[2].label,"Entrées 13–14")
            verify(!sent)
            list.currentIndex = 2
            dialog.accept()
            verify(sent)
            compare(body.firstChannel,5)
        }

        function test_routedEffectChannels() {
            const step = {id:"clip",type:"processing",custom:true,stage:"laneClip",settings:{thresholdDb:0},canRouteChannels:true,routedWidth:2}
            targets.laneData = [{id:"music",kind:"source",width:8,name:"Paires",steps:[{stage:"input",id:"in",type:"processing",inputFold:"unity"},step],revision:1}]
            openMap()
            const view = laneView()
            tryVerify(() => view.editable && view.lanes.length === 1)
            view.openSheet(view.rowOf("music"),step)
            const choice = child(view,"lane-effect-channels")
            compare(choice.model.length,3)
            compare(choice.choices[2].range,{first:2,width:1})
        }

        function test_laneSidechain() {
            const step = {id:"comp",stage:"inputCompressor",model:"inputCompressor",type:"processing"}
            targets.laneData = [
                {id:"music",kind:"source",sourceId:"src-1",name:"Musique",width:2,steps:[step],revision:1},
                {id:"mic",kind:"source",sourceId:"src-2",name:"Micro",width:1,steps:[],revision:1}]
            targets.change = null
            openMap()
            tryVerify(() => !!laneView())
            const view = laneView()
            try {
                tryVerify(() => view.editable && view.lanes.length === 2)
                view.openLane("music")
                view.inspectorOpen = true
                view.select(view.rowOf("music"),step)
                tryVerify(() => !!findChild(view,"lane-sidechain"))
                const combo = child(view,"lane-sidechain")
                tryVerify(() => combo.visible && tab.settingsVisible)
                const sheet = child(view,"lane-sidechain-sheet")
                sheet.sheet.hoveredRow = {keys:["sidechainSourceId"]}
                verify(combo.highlightedBySheet)
                sheet.sheet.hoveredRow = null
                verify(!combo.highlightedBySheet)
                compare(combo.count,2)
                compare(combo.currentIndex,0)
                combo.activated(1)
                tryVerify(() => !!targets.change)
                compare(targets.change.fields,{sidechainSourceId:"src-2"})
                targets.change.done(null,"Refus de test")
                compare(combo.currentIndex,0)
            } finally { root.standalone = true }
        }

        function test_laneInspectorWalksSteps() {
            const steps = Array.from({length:6}, (_,i) => ({id:"walk-"+i,stage:"eq",type:"processing",model:"eq",custom:true}))
            targets.laneData = [{id:"walk-lane",kind:"bus",name:"Long",width:2,steps,revision:1}]
            openMap()
            tryVerify(() => !!laneView())
            const view = laneView()
            try {
                tryVerify(() => view.lanes.length === 1)
                view.openLane("walk-lane")
                view.inspectorOpen = true
                tryVerify(() => !!child(view,"lane-step-walk-0"))
                view.select(view.rows[0], steps[0])
                waitForPolish(view); waitForRendering(view)
                const next = child(view,"lane-next-step")
                verify(next.visible && next.enabled)
                for (let i=1;i<steps.length;i++) {
                    mouseClick(next)
                    compare(view.selectedStep,steps[i].id)
                }
                verify(!next.enabled)
                const last = child(view,"lane-step-walk-5")
                last.forceActiveFocus()
                keyClick(Qt.Key_Left)
                compare(view.selectedStep,"walk-4")
                keyClick(Qt.Key_Right)
                compare(view.selectedStep,"walk-5")
            } finally { root.standalone = true }
        }

        // Réordonner au clavier (Alt + flèche) sur la carte : refus du moteur, réponse sans effet sur la vue,
        // annulation confirmée.
        function test_laneKeyboardMoveRefusalAndUndo() {
            const steps = ["input","smoothing","inputCompressor","eq","mix"].map((stage, i) =>
                ({id:"s" + i, stage, type:"processing", model:stage}))
            const initial = {id:"l1", sourceId:stateFixture.sources[0].id, kind:"source", name:"Source A",
                revision:10, steps, moveTargets:{s1:["s0","s2","s3"],s2:["s0","s1","s3"]}}
            targets.laneData = [initial]
            targets.moveRequest = null
            openMap()
            const view = laneView()
            tryVerify(() => view && view.editable && view.lanes.length === 1)
            view.openLane("l1")
            view.inspectorOpen=false
            tryVerify(() => !!findChild(view, "lane-step-s4"))
            waitForPolish(view)
            waitForRendering(view)
            const previousCount = targets.moveCount
            findChild(view, "lane-step-s1").forceActiveFocus()
            keyClick(Qt.Key_Right, Qt.AltModifier)
            tryVerify(() => targets.moveRequest !== null)
            compare(targets.moveCount, previousCount + 1)
            compare(targets.moveRequest.after, "s2")
            compare(targets.moveRequest.step, "s1")
            compare(targets.moveRequest.revision, 10)
            compare(view.lanes[0].steps[1].id, "s1")
            verify(!view.editable)
            targets.moveRequest.done(null, "Refus audio")
            compare(view.message, "Refus audio")
            compare(view.lanes[0].revision, 10)
            targets.moveRequest = null
            findChild(view, "lane-step-s1").forceActiveFocus()
            keyClick(Qt.Key_Right, Qt.AltModifier)
            compare(targets.moveRequest.after, "s2")
            const changed = Object.assign({}, initial, {revision:11, steps:[steps[0],steps[2],steps[1],steps[3],steps[4]]})
            targets.laneData = [changed]
            targets.moveRequest.done({lane:changed, inverse:{after:"s0"}}, "")
            // La réponse ne modifie pas la vue : le couloir change à l'arrivée de lanes.changed.
            tryVerify(() => view.lanes[0].steps[1].id === "s2")
            mouseClick(findChild(view, "lane-undo"))
            compare(targets.moveRequest.after, "s0")
            compare(targets.moveRequest.revision, 11)
            const restored = Object.assign({}, initial, {revision:12})
            targets.laneData = [restored]
            targets.moveRequest.done({lane:restored, inverse:{after:"s2"}}, "")
            tryVerify(() => view.lanes[0].steps[1].id === "s1")
            verify(!findChild(view, "lane-undo").enabled)
            findChild(view, "lane-step-s1").forceActiveFocus()
            keyClick(Qt.Key_Right, Qt.AltModifier)
            fakeApi.connected = false
            targets.moveRequest.done({lane:initial, inverse:{after:"s2"}}, "")
            compare(view.lanes.length, 0)
            fakeApi.connected = true
            root.standalone = true
        }

        function test_splitterCutSeparators_data() {
            return [
                {tag:"spaces",text:"180 3200",valid:true,cuts:[180,3200]},
                {tag:"semicolons",text:"180;3200",valid:true,cuts:[180,3200]},
                {tag:"decimal comma",text:"1,5k ; 3200",valid:true,cuts:[1500,3200]},
                {tag:"comma separator",text:"180, 3200",valid:false},
                {tag:"unordered",text:"3200 180",valid:false},
                {tag:"below floor",text:"15 ; 3200",valid:false},
                {tag:"missing",text:"180;;3200",valid:false},
                {tag:"unfinished",text:"180;",valid:false}
            ]
        }
        function test_splitterCutSeparators(data) {
            targets.laneData = [{id:"cuts-bus",kind:"bus",name:"Bus",width:2,revision:1,steps:[],
                library:[{type:"splitter",label:"Répartiteur",after:[null]}]}]
            openMap()
            tryVerify(() => !!laneView())
            const view = laneView()
            tryVerify(() => view.editable && view.rows.length === 1)
            view.libraryOpen = true
            tryVerify(() => !!child(view,"lane-library-section-Routage"))
            if (!child(view,"lane-library-splitter")) mouseClick(child(view,"lane-library-section-Routage"))
            tryVerify(() => !!child(view,"lane-library-splitter"))
            waitForPolish(view); waitForRendering(view)
            mouseClick(child(view,"lane-library-splitter"))
            const field = findChild(root.Window.window.contentItem,"lane-cuts-splitter")
            const insert = findChild(root.Window.window.contentItem,"lane-confirm-splitter")
            verify(field); verify(insert)
            field.text = data.text
            tryCompare(insert,"enabled",data.valid)
            if (data.valid) {
                mouseClick(insert)
                compare(targets.change.body.cuts,data.cuts)
                compare(targets.change.body.bands,3)
            }
            root.standalone = true
        }
        function test_laneInsertionCutsAndConfirmedUndo() {
            const offers=[{type:"splitter",label:"Répartiteur",after:[null]},
                          {type:"processing",stage:"eq",label:"Égaliseur",after:[null]},
                          {type:"processing",stage:"eq",variantId:"eq-copy",label:"Égaliseur personnel",after:[null]},
                          {type:"selector",label:"Sélecteur A/B",after:["sum"],pointsAfter:{sum:["entry"]}}]
            const lane={id:"bus",kind:"bus",width:2,name:"Bus A",revision:4,steps:[],library:offers,canSolo:true}
            targets.laneData=[lane]; targets.change=null
            openMap()
            try {
                const view=laneView()
                tryVerify(()=>view.editable && view.rows.length===1)
                waitForPolish(view); waitForRendering(view)
                view.openLane("bus")
                view.inspectorOpen=false
                view.insert(view.rows[0],offers[1],null)
                tryVerify(()=>!!targets.change)
                compare(targets.change.body,{type:"processing",stage:"eq"})
                compare(view.rows[0].steps.length,0)
                verify(!("after" in targets.change.body))
                targets.change.done(null,"Refus du moteur")
                compare(view.rows[0].steps.length,0); compare(view.message,"Refus du moteur")
                view.insert(view.rows[0],offers[0],null,[450])
                compare(targets.change.body,{type:"splitter",bands:2,cuts:[450]})
                const split={id:"split",type:"splitter",canEditCuts:true,bands:[
                    {laneId:"low",fromHz:0,toHz:450},{laneId:"high",fromHz:450,toHz:24000}]}
                // Chaque bande est un couloir de nature band, adressé par son propre identifiant et sa révision.
                const band=(id)=>({id,kind:"band",splitterId:"split",parentLaneId:"bus",name:id,revision:1,width:2,steps:[],destinations:[],library:offers,canSolo:true,canMute:true,instrumented:{event:"laneMeter",target:id}})
                const changed=Object.assign({},lane,{revision:5,steps:[split,{id:"sum",type:"sum",splitterId:"split"}]})
                targets.laneData=[changed,band("low"),band("high")]
                targets.change.done({lane:changed,inverse:{token:"history",revision:5}},"")
                tryVerify(()=>view.rows.length===3)
                compare(view.rows.map(r=>r.role),["","bandLow","bandHigh"])
                compare(view.rows.map(r=>r.lane.id),["bus","low","high"])
                compare(view.rows.map(r=>r.root.id),["bus","bus","bus"])
                compare(view.rows[0].columns,[0,2])
                compare(view.rows[1].firstColumn,1)
                compare(view.rows[1].joinColumn,2)
                view.reverse(); compare(targets.change.token,"history"); compare(targets.change.revision,5)
                targets.change.done(null,"Annulation refusée"); compare(view.rows.length,3)
                view.cut(view.rows[0],split,true,700); compare(targets.change.hz,700); verify(targets.change.add)
                targets.change.done(null,"Coupure refusée")
                view.insert(view.rows[1],offers[1],null)
                compare(targets.change.lane,"low"); compare(targets.change.revision,1)
                compare(targets.change.body,{type:"processing",stage:"eq"})
                targets.change.done(null,"Refus")
                view.insert(view.rows[1],offers[2],null)
                compare(targets.change.body,{type:"processing",stage:"eq",variantId:"eq-copy"})
                targets.change.done(null,"Refus")
                view.monitor(view.rows[2],{mute:true},false)
                compare(targets.change.lane,"high"); compare(targets.change.fields,{mute:true})
                targets.change.done(null,"Refus")
                targets.change=null
                view.insert(view.rows[0],offers[3],"sum",null,"absent")
                compare(targets.change,null)
                view.insert(view.rows[0],offers[3],"sum",null,"entry")
                compare(targets.change.body,{type:"selector",after:"sum",pointB:"entry"})
                targets.change.done(null,"Refus")
                view.monitor(view.rows[0],{solo:true},false); compare(targets.change.fields,{solo:true})
                targets.change.done(null,"Refus")
                fakeApi.eventReceived("laneMeter",{target:"low",channel:-1,peakDb:-36,rmsDb:-48})
                compare(view.readings["low/-1"].peakDb,-36)
                targets.laneData=[Object.assign({},changed,{revision:6}),band("low"),band("high")]; view.refresh()
                verify(!view.undo)
            } finally { root.standalone = true }
        }

        function test_laneCardsStateSettingsAndSheet() {
            const lane={id:"card-lane",kind:"source",sourceId:stateFixture.sources[0].id,name:"Source A",width:2,revision:2,
                steps:[{id:"c1",type:"processing",stage:"eq",model:"mx_eq_2",bypass:false,canBypass:true,settings:{low:0.75,mid:0.5,high:0.5,rangeDb:12}},
                       {id:"c2",type:"processing",stage:"smoothing",model:"mx_smooth_2",bypass:true,canBypass:true,settings:{amount:0.5,controlLag:0.1}}]}
            targets.laneData=[lane]; targets.change=null
            openMap()
            try {
                const view=laneView()
                tryVerify(()=>view.editable && view.rows.length===1)
                waitForPolish(view); waitForRendering(view)
                view.hideBypassed=false
                view.inspectorOpen=false
                view.openLane("card-lane")
                tryVerify(()=>!!child(view,"lane-step-c1") && !!child(view,"lane-pill-c2"))
                // Carte active : deux réglages clés, aucun nom de SynthDef ; l'étape contournée est une gélule.
                const eq=child(view,"lane-step-c1")
                compare(eq.rows.map(r=>r[0]),["Grave","Médium"])
                verify(eq.rows[0][1].endsWith("dB"))
                compare(eq.synthDef,"mx_eq_2")
                function texts(item) {
                    let all = item.visible && typeof item.text === "string" ? [item.text] : []
                    for (let i=0;i<item.children.length;++i) all = all.concat(texts(item.children[i]))
                    return all
                }
                verify(!texts(view).some(t=>t.includes("mx_")))
                waitForPolish(view); waitForRendering(view)
                mouseClick(child(view,"lane-card-bypass-c1"))
                compare(targets.change.step,"c1"); compare(targets.change.fields,{bypass:true}); compare(targets.change.revision,2)
                targets.change.done(null,"Refus")
                mouseClick(child(view,"lane-step-c1"))
                verify(view.inspectorOpen)
                tryCompare(tab.workspace,"pickedStage","eq")
                verify(tab.settingsVisible && view.enabled)
                waitForPolish(view)
                mouseClick(child(view,"lane-pill-c2"))
                tryCompare(tab.workspace,"pickedStage","smoothing")
                verify(tab.settingsVisible && view.enabled)
            } finally { root.standalone = true }
        }

        // Potentiomètre glissé pendant une commande : le réglage reste actif, les valeurs intermédiaires sont
        // fusionnées et partent en une commande à la révision suivante.
        function test_laneSettingsCoalescedWhileCommandPending() {
            const steps=[{id:"d1",type:"processing",stage:"eq",model:"mx_eq_2",bypass:false,canBypass:true,custom:true,settings:{low:0.5,mid:0.5,high:0.5,rangeDb:12}},
                         {id:"d2",type:"processing",stage:"smoothing",model:"mx_smoothing_2",bypass:false,canBypass:true,custom:true,settings:{amount:0.5,controlLag:0}}]
            const lane={id:"drag-lane",kind:"source",sourceId:stateFixture.sources[0].id,name:"Source A",width:2,revision:2,steps}
            targets.laneData=[lane]; targets.change=null
            openMap()
            try {
                const view=laneView()
                tryVerify(()=>view.editable && view.rows.length===1 && view.rows[0].lane.id==="drag-lane")
                const row=view.rows[0], d1=row.steps.find(s=>s.id==="d1"), d2=row.steps.find(s=>s.id==="d2")
                view.edit(row,d1,{settings:{low:0.6}},false)
                compare(targets.change.fields,{settings:{low:0.6}}); compare(targets.change.revision,2)
                const first=targets.change
                verify(!view.editable); verify(view.adjustable)
                // Glissement pendant la commande : valeurs fusionnées par étape, aucune ne remplace l'autre.
                view.edit(row,d1,{settings:{low:0.7}},false)
                view.edit(row,d1,{settings:{mid:0.4}},false)
                view.edit(row,d2,{settings:{amount:0.8}},false)
                compare(targets.change,first)
                // Réponse avant l'événement lanes.changed : la révision rendue sert de base.
                targets.laneData=[Object.assign({},lane,{revision:3})]
                first.done({lane:{id:"drag-lane",revision:3}},"")
                tryVerify(()=>targets.change!==first)
                compare(targets.change.step,"d1"); compare(targets.change.fields,{settings:{low:0.7,mid:0.4}}); compare(targets.change.revision,3)
                const second=targets.change
                targets.laneData=[Object.assign({},lane,{revision:4})]
                second.done({lane:{id:"drag-lane",revision:4}},"")
                tryVerify(()=>targets.change!==second)
                compare(targets.change.step,"d2"); compare(targets.change.fields,{settings:{amount:0.8}}); compare(targets.change.revision,4)
                // Refus : les valeurs en attente du couloir sont abandonnées, rien n'est rejoué ensuite.
                const third=targets.change
                view.edit(row,d1,{settings:{low:0.2}},false)
                compare(targets.change,third)
                third.done(null,"Refus")
                compare(Object.keys(view.editQueue).length,0)
                compare(targets.change,third)
            } finally { root.standalone = true }
        }

        // « Copier les réglages de Master » : menu du couloir Cue sur la carte.
        function test_laneCopyMasterToCue() {
            targets.laneData=[{id:"cue-lane",kind:"output",outputId:"cue",name:"Cue",width:2,steps:[],revision:3}]
            openMap()
            try {
                tryVerify(() => !!laneView())
                const view=laneView()
                tryVerify(() => view.editable && view.lanes.length===1)
                view.openLane("cue-lane")
                waitForPolish(view); waitForRendering(view)
                view.menuHost.openLane("cue-lane", view, Qt.point(10, 10))
                const menu=view.menuHost.laneMenu
                tryVerify(() => menu.opened)
                let item=null
                for (let i=0;i<menu.count;i++)
                    if (menu.itemAt(i)?.objectName === "lane-menu-copy-master") item=menu.itemAt(i)
                verify(item && item.visible && item.enabled)
                item.triggered()
                compare(fakeApi.calls[fakeApi.calls.length-1]?.path,"/api/outputs/cue/copy-master")
                menu.close()
            } finally { root.standalone = true }
        }

        function test_busDeletionCanRestoreTheAbsentIdentity() {
            const bus={id:"stable-bus",kind:"bus",name:"Aux",width:4,revision:7,steps:[],canRemove:true}
            targets.laneData=[bus]
            openMap()
            try {
                const view=laneView()
                tryVerify(()=>view.rows.length===1)
                verify(!view.canDeleteLane(Object.assign({},bus,{canRemove:false})))
                view.confirmRemoval(bus)
                const dialog = findChild(view,"lane-removal")
                tryCompare(dialog,"visible",true)
                mouseClick(findChild(dialog,"confirm-lane-removal"))
                compare(targets.change.lane, bus.id)
                targets.laneData=[]
                targets.change.done({lane:bus,inverse:{token:"restore-bus",revision:8}},"")
                tryVerify(()=>view.rows.length===0); verify(view.undo)
                view.reverse()
                compare(targets.change.lane,"stable-bus"); compare(targets.change.token,"restore-bus"); compare(targets.change.revision,8)
                targets.laneData=[Object.assign({},bus,{revision:9})]
                targets.change.done({lane:targets.laneData[0]},"")
                tryVerify(()=>view.rows.length===1); compare(view.rows[0].lane.id,bus.id); verify(!view.undo)
            } finally { root.standalone = true }
        }

        // Cartes des couloirs (Couloirs § 10) : carte commune, renvois, étapes contournées cachées par
        // défaut, masquage sans commande moteur, placement libre, zoom optique, menus et envois.
        function mapLanes() {
            const split={id:"map-split",type:"splitter",bands:[{laneId:"map-low",fromHz:0,toHz:250},{laneId:"map-high",fromHz:250,toHz:24000}]}
            return [
                {id:"map-src",kind:"source",name:"vlc",width:2,revision:1,canMute:true,canSolo:true,
                    steps:[{id:"map-in",stage:"input",type:"processing",model:"input"}],destinations:[{kind:"lane",laneId:"map-master"}]},
                {id:"map-master",kind:"output",outputId:"master",name:"Master",width:2,revision:1,canMute:true,
                    steps:[{id:"map-eq",stage:"eq",type:"processing",model:"eq",canBypass:true},
                           {id:"map-hp",stage:"hp",type:"processing",model:"hp",bypass:true,canBypass:true},
                           split,{id:"map-sum",type:"sum",splitterId:split.id}],
                    destinations:[{kind:"physical",firstChannel:1,width:2}]},
                {id:"map-low",kind:"band",parentLaneId:"map-master",splitterId:split.id,width:2,revision:1,canMute:true,canSolo:true,
                    steps:[{id:"map-comp",stage:"compressor",type:"processing",model:"compressor",custom:true,canRemove:true}]},
                {id:"map-high",kind:"band",parentLaneId:"map-master",splitterId:split.id,width:2,revision:1,steps:[]}
            ]
        }
        function inMap(view, name) {
            return child(child(view, "lane-map-canvas"), name) || child(child(view, "lane-map-tools"), name)
        }
        function mapView(lane) {
            openMap()
            tryVerify(() => !!child(tab,"lane-view"))
            const view=child(tab,"lane-view")
            view.hideBypassed=true
            view.compactCards=false
            view.clearStepChoices()
            view.resetPlacements("map-master")
            tryVerify(() => view.lanes.length===4)
            view.openLane(lane || "map-master")
            return view
        }

        function test_bandSelectionKeepsRootLane() {
            const lanes = mapLanes()
            lanes[0].sourceId = stateFixture.sources[0].id
            targets.laneData = lanes
            const view = mapView("map-src")
            const band = view.rows.find(row => row.lane.id === "map-low")
            view.select(band, band.steps[0])
            compare(view.currentLane, "map-master")
            compare(view.selectedLane, "map-low")
            compare(view.selectedOwner, "map-low")
            compare(view.currentStep.id, "map-comp")
            compare(tab.scope, "output")
            compare(tab.output, "master")
            view.stepLane(-1)
            compare(view.currentLane, "map-src")
            compare(tab.scope, "source")
            compare(tab.sourceId, lanes[0].sourceId)
            view.selectLaneOnly("map-master")
            compare(tab.scope, "output")
            verify(!tab.settingsVisible)
        }

        function test_routingBlock() {
            const lanes = mapLanes().slice(0,2)
            lanes[0].name = "Renoise"
            lanes[0].width = 4
            lanes[0].destinations = [{kind:"lane",laneId:"voice",levelDb:-3,channelMap:[{from:3,to:1},{from:4,to:2}]}]
            lanes[0].destinationTargets = [{kind:"lane",laneId:"voice",width:2}]
            lanes[1].steps = lanes[1].steps.slice(0,1)
            lanes.push({id:"voice",name:"Voix",kind:"bus",width:2,revision:1,steps:[],
                        destinations:[{kind:"lane",laneId:"map-master",channelMap:[{from:1,to:1},{from:2,to:2}]}]})
            targets.laneData = lanes
            openMap()
            const view = laneView()
            try {
                view.openLane("map-src")
                const canvas = child(view,"lane-map-canvas")
                canvas.fit()
                waitForPolish(view); waitForRendering(view)
                const send = inMap(view,"lane-portal-map-src#to#voice")
                compare(send.subtitle,"Avant Mix · 3:1, 4:2")
                compare(inMap(view,"lane-portal-voice#from#map-src").subtitle,"3:1, 4:2")
                compare(inMap(view,"lane-portal-voice#to#map-master").subtitle,"1:1, 2:2")
                compare(inMap(view,"lane-backdrop-map-src").color,Theme.laneSourceTint)
                compare(inMap(view,"lane-backdrop-voice").color,Theme.laneBusTint)
                compare(inMap(view,"lane-backdrop-map-master").color,Theme.laneOutputTint)
                verify(inMap(view,"lane-routing-voice").visible)
                verify(!inMap(view,"lane-routing-map-master").visible)
                verify(testBridge.captureMeasures(root.Window.window,"transit"))
                const arrival = inMap(view,"lane-portal-voice#from#map-src")
                arrival.forceActiveFocus()
                tryVerify(() => send.lit && arrival.lit)
                mouseClick(arrival)
                tryVerify(() => !!findChild(root.Window.window.contentItem,"lane-map-lane/voice")?.visible)
                const overlay = root.Window.window.contentItem
                compare(findChild(overlay,"lane-map-lane/voice").text,"3:1, 4:2")
                const gain = findChild(overlay,"lane-level-lane/voice")
                const apply = findChild(overlay,"lane-save-destinations")
                verify(!apply.enabled)
                targets.change = null
                gain.forceActiveFocus()
                gain.selectAll()
                keyClick("-")
                keyClick("6")
                tryVerify(() => apply.enabled)
                mouseClick(apply)
                tryVerify(() => !!targets.change)
                compare(targets.change.values[0].levelDb,-6)
                compare(targets.change.values[0].channelMap,[{from:3,to:1},{from:4,to:2}])
                targets.change.done(null,"Refus de test")
            } finally { root.standalone = true }
        }

        function test_lanePortalDirection() {
            const lanes = mapLanes().slice(0,2)
            lanes[0].name = "rerenoise"
            lanes[0].destinations.push({kind:"lane",laneId:"cue",mute:true})
            lanes[1].steps = lanes[1].steps.slice(0,1)
            lanes.push({id:"cue",name:"Cue",kind:"output",outputId:"cue",width:2,revision:1,
                        steps:[],destinations:[{kind:"physical",firstChannel:3,width:2}]})
            targets.laneData = lanes
            openMap()
            const view = laneView()
            view.openLane("map-src")
            try {
                waitForPolish(view); waitForRendering(view)
                const send = inMap(view,"lane-portal-map-src#to#map-master")
                const incoming = inMap(view,"lane-portal-map-master#from#map-src")
                const muted = inMap(view,"lane-portal-map-src#to#cue")
                child(view,"lane-map-canvas").fit()
                waitForPolish(view); waitForRendering(view)
                compare(send.pathLabel,"Mix stéréo · 1:1, 2:2")
                compare(muted.level,"Muet")
                compare(send.direction,"Vers")
                compare(incoming.direction,"Depuis")
                verify(send.linkLine !== incoming.linkLine)
                verify(muted.node.mute && muted.navigable)
                compare(muted.contentItem.opacity,1)
                verify(!inMap(view,"lane-portal-map-master#phys").navigable)
                verify(testBridge.captureMeasures(root.Window.window,"renvois"))
                const group = inMap(view,"lane-routing-map-src")
                const before = group.y
                mouseDrag(group,group.width / 4,Theme.laneMapNodeHeaderHeight / 2,0,45)
                tryVerify(() => group.y > before + 10)
                const placed = inMap(view,"lane-map-lane-map-src").layout.positions
                compare(placed[muted.node.id].y - placed[send.node.id].y,Theme.laneMapPortalHeight)
                view.resetPlacements("map-src")
            } finally { root.standalone = true }
        }

        function test_laneMapFocusKeepsOtherFrames() {
            targets.laneData=mapLanes(); targets.change=null
            const view=mapView("map-master")
            try {
                waitForPolish(view); waitForRendering(view)
                // Le Master et ses bandes restent sur la même carte que la source.
                tryVerify(() => !!inMap(view,"lane-map-lane-map-master"))
                verify(!!inMap(view,"lane-map-lane-map-src"))
                compare(view.currentLane,"map-master")
                verify(!!inMap(view,"lane-band-map-low") && !!inMap(view,"lane-band-map-high"))
                verify(!!inMap(view,"lane-handle-map-split-1") && !!inMap(view,"lane-handle-map-split-2"))
                verify(!!inMap(view,"lane-handle-map-sum-2"))
                verify(!!inMap(view,"lane-step-map-comp"))
                verify(!!inMap(view,"lane-portal-map-master#from#map-src"))
                verify(!!inMap(view,"lane-portal-map-master#phys"))
                // L'étape fixe contournée est cachée par défaut, avec sa trace sur le lien et dans l'en-tête.
                verify(!inMap(view,"lane-pill-map-hp"))
                verify(inMap(view,"lane-map-hidden").visible)
                verify(!!inMap(view,"lane-hidden-map-eq:out→map-split:in"))
                // La faire apparaître n'envoie aucune commande au moteur ; elle reste contournée.
                view.showStep("map-master",view.lanes[1].steps[1],false)
                tryVerify(() => !!inMap(view,"lane-pill-map-hp"))
                compare(targets.change,null)
                view.setHidden("map-master",view.lanes[1].steps[1],true)
                tryVerify(() => !inMap(view,"lane-pill-map-hp"))
                compare(targets.change,null)
                verify(view.hiddenSteps["map-master/map-hp"])
                // Une étape active ne se cache pas.
                view.setHidden("map-master",view.lanes[1].steps[0],true)
                verify(!view.hiddenSteps["map-master/map-eq"])
                // « Afficher » montre les étapes cachées, atténuées, le temps de la consultation.
                mouseClick(inMap(view,"lane-map-hidden"))
                tryVerify(() => !!inMap(view,"lane-pill-map-hp"))
                verify(inMap(view,"lane-pill-map-hp").opacity < 1)
                mouseClick(inMap(view,"lane-map-hidden"))
                tryVerify(() => !inMap(view,"lane-pill-map-hp"))
                // Contourner une étape ne la cache pas : seule la commande moteur part.
                waitForPolish(view); waitForRendering(view)
                mouseClick(inMap(view,"lane-card-bypass-map-eq"))
                compare(targets.change.step,"map-eq"); compare(targets.change.fields,{bypass:true})
                verify(!view.hiddenSteps["map-master/map-eq"])
                // Un transit retiré puis recréé : les destinations proposées aux autres couloirs suivent, sans l'ancien.
                const targeted = (bus) => mapLanes().map(l => l.kind === "source" ? Object.assign({}, l, {destinationTargets:
                    (bus ? [{kind:"lane",laneId:bus}] : []).concat([{kind:"lane",laneId:"map-master"}])}) : l)
                    .concat(bus ? [{id:bus,kind:"bus",name:"aaa",revision:1,width:2,steps:[],destinations:[]}] : [])
                const offered = () => view.lanes.find(l => l.kind === "source").destinationTargets?.map(d => d.laneId).join()
                for (const bus of ["bus-old", "", "bus-new"]) {
                    const gone = view.lanes.find(l => l.kind === "bus")?.id
                    targets.laneData = targeted(bus)
                    fakeApi.eventReceived("lanes.changed", {laneId: bus || gone, revision: bus ? 1 : 1e9})
                    tryVerify(() => offered() === (bus ? bus + "," : "") + "map-master")
                }
                targets.laneData = mapLanes()
                view.refresh()
                tryVerify(() => !view.lanes.some(l => l.kind === "bus"))
                // Réactivée ailleurs (preset, API), l'étape cachée réapparaît et son masquage est oublié.
                const lanes=mapLanes()
                lanes[1]=Object.assign({},lanes[1],{revision:2,steps:lanes[1].steps.map(s=>s.id==="map-hp"?Object.assign({},s,{bypass:false}):s)})
                targets.laneData=lanes
                fakeApi.eventReceived("lanes.changed",{laneId:"map-master",revision:2})
                tryVerify(() => !!inMap(view,"lane-step-map-hp"))
                verify(!view.hiddenSteps["map-master/map-hp"])
                // Placement libre : la position est gardée ; le zoom ne change pas la disposition.
                view.savePlacement("map-master","map-eq",{x:900,y:300})
                tryCompare(inMap(view,"lane-node-map-eq"),"x",900)
                mouseClick(inMap(view,"lane-map-zoom-out"))
                compare(inMap(view,"lane-node-map-eq").x,900)
                mouseClick(inMap(view,"lane-map-zoom-reset"))
                view.resetPlacements("map-master")
                tryVerify(() => inMap(view,"lane-node-map-eq").x !== 900)
                view.openLane("map-master")
                waitForPolish(view)
                // Menu contextuel d'une étape.
                mouseClick(inMap(view,"lane-step-map-eq"),10,10,Qt.RightButton)
                tryVerify(() => view.menuHost.stepMenu.opened)
                view.menuHost.stepMenu.close()
                // Le renvoi d'un couloir qui arrive ouvre sa carte.
                mouseClick(inMap(view,"lane-go-map-master#from#map-src"))
                tryCompare(view,"currentLane","map-src")
                tryVerify(() => !!inMap(view,"lane-map-lane-map-src") && !!inMap(view,"lane-map-lane-map-master"))
            } finally {
                targets.change=null; root.standalone = true
            }
        }

        // Spectre posé sur un lien (13 décembre 2026) : nœud traversé sur la carte, points des couloirs affichés
        // envoyés au moteur, mesure reçue par l'événement laneSpectrum ; aucune commande audio.
        function test_laneEmptyBandTools() {
            targets.laneData=mapLanes(); targets.change=null; targets.spectrumRequests=[]
            const view=mapView("map-master")
            const point="map-high@entry"
            try {
                const edge="map-split:band-2→map-sum:band-2"
                tryVerify(() => !!inMap(view,"lane-plus-"+edge)?.visible)
                const spot=inMap(view,"lane-spot-"+edge)
                verify(spot.Accessible.name.includes("Insérer entre"))
                const mapCanvas = child(view,"lane-map-canvas")
                mapCanvas.zoom = 0.3
                spot.open()
                verify(spot.width * mapCanvas.zoom >= 24)
                tryVerify(() => view.menuHost.linkMenu.opened)
                const library=view.menuHost.linkMenu.itemAt(0)
                compare(library.objectName,"lane-menu-library")
                verify(library.enabled)
                library.triggered()
                view.menuHost.linkMenu.close()
                compare(view.libraryTarget.owner,"map-high")
                compare(JSON.stringify(view.libraryTarget.candidates),"[null]")
                const row=view.rowOf("map-high")
                const offers=view.toolOffers(row)
                verify(offers.some(t => t.type==="note"))
                verify(offers.some(t => t.type==="spectrum"))
                view.insert(row,offers.find(t => t.type==="spectrogram"),null)
                tryVerify(() => targets.spectrumRequests.some(ids => ids.includes(point)))
                fakeApi.eventReceived("laneSpectrum",{point:point,bands:Array(31).fill(-20),peakDb:-5})
                tryVerify(() => !!inMap(view,"lane-spectrogram-"+point)?.visible)
                fakeApi.eventReceived("laneSpectrum",{point:point,bands:Array(31).fill(-40),peakDb:-8})
                tryVerify(() => inMap(view,"lane-spectrogram-"+point).count===2)
                compare(targets.change,null)
            } finally {
                view.menuHost.linkMenu.close()
                view.libraryTarget=null
                view.libraryOpen=false
                view.setSpectrumPoint(point,false)
                targets.change=null; root.standalone = true
            }
        }

        function test_beatWithoutMidi() {
            targets.laneData = mapLanes()
            const view = mapView("map-master")
            try {
                view.openBeat("map-master@map-eq")
                const hint = findChild(view,"beat-progress")
                findChild(view,"beat-mode").currentIndex = 0
                findChild(view,"beat-port").currentIndex = 0
                findChild(view,"beat-range").currentIndex = 1
                findChild(view,"beat-loss").currentIndex = 1
                findChild(view,"beat-start").click()
                const start = targets.beatConfig
                compare(start.port,-1)
                compare(start.mode,"audio")
                verify(!view.beatActive)
                targets.beatWatches = []
                fakeApi.eventReceived("laneBeat",start)
                verify(findChild(view,"beat-stop").visible)
                // Inspecteur ouvert sur une horloge active : le détail est demandé au moteur ; replié, il est rendu.
                compare(targets.beatWatches,[true])
                view.inspectorOpen = false
                compare(targets.beatWatches,[true,false])
                view.inspectorOpen = true
                compare(targets.beatWatches,[true,false,true])
                tryVerify(() => hint.text.includes("Aucune mesure"),4000)
                const frame = data => fakeApi.eventReceived("laneBeat", Object.assign({},start,{time:3000,mark:-1,bpm:0},data))
                frame({wave:[3000,0]})
                verify(hint.text.includes("Silence"))
                frame({wave:[3000,0.2]})
                verify(hint.text.includes("Signal présent"))
                frame({mark:2900})
                verify(hint.text.includes("Attaques"))
                frame({bpm:128,locked:true})
                verify(view.beatLabel.includes("128"))
                tryVerify(() => hint.text.includes("interrompues"),4000)
                verify(view.beatWarning.length > 0)
                frame({bpm:128,locked:true})
                compare(view.beatWarning,"")
                view.beatPending = true
                tryVerify(() => view.commandDelayed,4000)
                frame({bpm:128,locked:true})
                verify(hint.text.includes("tarde"))
                view.beatPending = false
                findChild(view,"beat-stop").click()
                fakeApi.eventReceived("laneBeat", {mode:"off", error:"point de mesure indisponible"})
                compare(hint.text,"point de mesure indisponible")
                compare(view.beatLabel,"Erreur")
                verify(!view.beatActive)
                // Horloge arrêtée : la demande de détail est retirée, aucune surveillance de délai.
                compare(targets.beatWatches,[true,false,true,false])
                verify(!view.beatDelayed)
            } finally { view.beatSelected=false; view.beatPoint=""; root.standalone=true }
        }
        function test_beatClock() {
            targets.laneData = mapLanes()
            targets.beatConfig = null
            const view = mapView("map-master")
            try {
                const row = view.rowOf("map-master")
                view.insert(row,view.toolOffers(row).find(t => t.type === "beat"),"map-eq")
                tryVerify(() => !!inMap(view,"lane-beat-map-master@map-eq"))
                const start = findChild(view,"beat-start")
                compare(targets.beatConfig,null)
                findChild(view,"beat-mode").currentIndex = 1
                findChild(view,"beat-range").currentIndex = 1
                findChild(view,"beat-loss").currentIndex = 1
                findChild(view,"beat-click").currentIndex = 1
                const clickSheet = findChild(view,"beat-click-sheet")
                verify(clickSheet.available)
                for (const key of ["level","meter","accent"]) {
                    const editor = findChild(view,"beat-"+key)
                    compare(editor.sheet,clickSheet)
                    compare(editor.key,key)
                }
                findChild(view,"beat-link").text = "-12"
                verify(start.enabled)
                start.click()
                compare(targets.beatConfig.point,"map-master@map-eq#1:2")
                compare(targets.beatConfig.mode,"publish")
                compare(targets.beatConfig.loss,"pause")
                compare(targets.beatConfig.linkMs,-12)
                compare(targets.beatConfig.cue.level,-24)
                verify(!view.beatActive)
                fakeApi.eventReceived("laneBeat",targets.beatConfig)
                verify(view.beatActive)
                const sheet = findChild(view,"beat-sheet")
                verify(sheet.available)
                compare(sheet.stage,"mx_laneBeat_{width}")
                sheet.click()
                tryVerify(() => !!sheet.popup?.visible)
                sheet.popup.close()
                fakeApi.eventReceived("laneBeat",Object.assign({},targets.beatConfig,{bpm:110,lost:true,sending:false}))
                verify(view.beatLabel.includes("perdu"))
                const grid = findChild(view,"beat-grid")
                for (const mark of [100,600,1100,1600,2100])
                    fakeApi.eventReceived("laneBeat",Object.assign({},targets.beatConfig,{bpm:120,time:mark+20,mark,anchor:100}))
                fakeApi.eventReceived("laneBeat",Object.assign({},targets.beatConfig,
                    {bpm:120,time:2300,attacks:[2150,2220],wave:[2200,0.5],anchor:100,confidence:92,locked:true}))
                compare(grid.attacks.length,7)
                compare(grid.wave.length,2)
                grid.tap(1000)
                grid.tap(1500)
                compare(grid.tapped,120)
                grid.tapped=0
                grid.taps=[]
                grid.choose(100)
                grid.choose(2100)
                compare(grid.beats,4)
                compare(grid.period,500)
                grid.factor=0.5
                compare(grid.period,1000)
                grid.factor=1
                grid.offset=5
                compare(grid.first,105)
                fakeApi.eventReceived("laneBeat",Object.assign({},targets.beatConfig,
                    {bpm:120,time:2800,anchor:2750,locked:true}))
                compare(grid.first,105)
                grid.keepPhase=true
                compare(grid.first,2750)
                grid.keepPhase=false
                grid.zoom=2
                compare(grid.span,4000)
                waitForPolish(view); waitForRendering(view)
                verify(testBridge.captureMeasures(root.Window.window,"tempo"))
                findChild(view,"beat-confirm").click()
                compare(targets.beatConfig.mode,"grid")
                compare(targets.beatConfig.count,4)
                compare(targets.beatConfig.offset,5)
                compare(targets.beatConfig.bpm,120)
                findChild(view,"beat-stop").click()
                compare(targets.beatConfig.mode,"off")
                verify(view.beatActive)
                fakeApi.eventReceived("laneBeat",{mode:"off"})
                verify(!view.beatActive)
                findChild(view,"beat-mode").currentIndex=3
                const manual = findChild(view,"beat-manual")
                compare(manual.parent.sheet,clickSheet)
                compare(manual.parent.key,"bpm")
                manual.text="96"
                start.click()
                compare(targets.beatConfig.mode,"metronome")
                compare(targets.beatConfig.bpm,96)
                compare(targets.beatConfig.port,undefined)
                fakeApi.eventReceived("laneBeat",targets.beatConfig)
                // Vue recréée sur la même connexion : elle part du dernier état retenu par le client.
                view.beatFrame = null
                verify(!view.beatActive)
                view.restoreBeat()
                verify(view.beatActive)
                compare(view.beatFrame.mode,"metronome")
                verify(!grid.visible)
                verify(!findChild(view,"beat-toggle-click").visible)
                findChild(view,"beat-stop").click()
                compare(targets.beatConfig.mode,"off")
                fakeApi.eventReceived("laneBeat",{mode:"off"})
            } finally { view.beatSelected=false; view.beatPoint=""; root.standalone=true }
        }

        function test_fixedConsole() {
            const stage=(stage,settings={})=>({id:stage,type:"processing",stage,settings,bypass:false})
            const dj=(id,names)=>({id:id,type:"processing",custom:true,stage:"lp",variant:{
                controls:names.map(name=>({name,min:0,max:10,default:1}))},settings:{},bypass:id==="vcf"})
            const lanes=[1,2,3,4].map(i=>({id:"deck"+i,kind:"source",sourceId:"src"+i,name:"D"+i,width:2,revision:1,canMute:true,
                steps:[stage("input",{gain:1}),dj("dj",["airDb","presenceDb","bodyDb","bassDb"]),
                       dj("vcf",["centerHz","filterQ"]),stage("mix",{volume:1})],
                destinations:[{kind:"lane",laneId:"main"},{kind:"lane",laneId:"phones",mute:true}]}))
            for(const output of ["master","cue"])lanes.push({kind:"output",outputId:output,id:output==="master"?"main":"phones",
                name:output,width:2,revision:1,steps:[stage("eq",{low:0.5,mid:0.5,high:0.5,rangeDb:12}),stage("mix",{volume:1})],
                destinations:[{kind:"physical",firstChannel:output==="master"?1:3,width:2}]})
            targets.laneData=lanes
            targets.change=null
            openMap()
            const view=child(tab,"lane-view")
            tryVerify(()=>view.lanes.length===6)
            view.openFixed()
            tryVerify(()=>!!child(view,"fixed-console"))
            verify(!child(view,"lane-map-canvas"))
            compare(view.spectrumWanted,["deck1@entry","deck2@entry","deck3@entry","deck4@entry","main","phones"])
            const strip=child(view,"fixed-deck2")
            fakeApi.eventReceived("laneSpectrum",{point:"deck2@entry",bands:Array(31).fill(-20),stereoRms:[0.5,0.25],peakDb:1})
            compare(strip.clips,1)
            compare(strip.levels[1],0.25)
            compare(child(view,"fixed-deck1").clips,0)
            child(strip,"fixed-airDb").moved(2)
            compare(targets.change.lane,"deck2")
            compare(targets.change.step,"dj")
            compare(targets.change.fields.values.airDb,2)
            targets.change.done(null,"Réglage refusé")
            tryVerify(()=>view.message.includes("refusé"))
            const sheet=child(strip,"fixed-eq-sheet")
            compare(sheet.appliedVariant.controls[0].name,"airDb")
            sheet.sheet.hoveredRow={keys:["airDb"]}
            verify(child(strip,"fixed-airDb").dspHighlighted)
            for(const id of ["deck2","main","phones"]) {
                const field=child(child(view,"fixed-"+id),"fixed-volume")
                field.forceActiveFocus()
                field.text="-6"
                keyClick(Qt.Key_Return)
                tryVerify(()=>targets.change.step==="mix" && targets.change.lane===id)
                compare(targets.change.step,"mix")
                verify(targets.change.fields.settings.volume>0)
                targets.change.done(null,"Réglage refusé")
            }
            lanes[0].steps[1].channels={first:2,width:1}
            view.lanes=root.clone(lanes)
            tryVerify(()=>!view.fixedMode)
            verify(view.message.includes("stéréo"))
            lanes[0].steps[1].channels={first:1,width:2}
            view.lanes=root.clone(lanes)
            view.openFixed()
            verify(view.fixedMode)
            lanes[0].steps.push({id:"plugin",type:"vst3",bypass:true})
            view.lanes=root.clone(lanes)
            tryVerify(()=>!view.fixedMode)
            verify(view.message.includes("VST3"))
            tryVerify(()=>!!child(view,"lane-map-canvas"))
            tab.visible=false
        }
        function test_laneMapSpectrumPoint() {
            targets.laneData=mapLanes(); targets.change=null; targets.spectrumRequests=[]
            const view=mapView("map-master")
            const points=["map-master@map-eq","map-low@map-comp"]
            try {
                points.forEach(p => view.setSpectrumPoint(p, true))
                waitForPolish(view); waitForRendering(view)
                tryVerify(() => !!inMap(view,"lane-spectrum-point-map-master@map-eq"))
                verify(!!inMap(view,"lane-spectrum-point-map-low@map-comp"))
                tryVerify(() => JSON.stringify(targets.spectrumRequests[targets.spectrumRequests.length-1])===JSON.stringify(["map-low@map-comp","map-master@map-eq"]))
                compare(targets.change,null)
                fakeApi.eventReceived("laneSpectrum",{laneId:"map-master",after:"map-eq",point:"map-master@map-eq",bands:Array(31).fill(-30),peakDb:-6,momentaryLufs:-14,dcOffset:0.4,shortLufs:-15,invalidSignal:true,stereoRms:[0.2,0.2],correlation:-1})
                tryVerify(() => inMap(view,"lane-spectrum-point-map-master@map-eq").bands.length===31)
                fakeApi.eventReceived("laneSpectrumPlacement",{unplaced:targets.sequence([]),bandsHz:targets.sequence(Array(31).fill(1000))})
                tryVerify(() => inMap(view,"lane-spectrum-levels-map-master@map-eq").text.includes("LUFS M"))
                const probe=inMap(view,"lane-spectrum-point-map-master@map-eq")
                compare(probe.frame.invalidSignal,true)
                compare(probe.frame.shortLufs,-15)
                probe.measurements.open()
                tryVerify(() => probe.measurements.opened)
                tryVerify(() => findChild(probe.measurements.contentItem,"lane-measure-dcOffset")?.text.includes("40"))
                tryVerify(() => findChild(probe.measurements.contentItem,"lane-measure-phase")?.visible)
                const requests=targets.spectrumRequests.length
                const pinned=key => findChild(probe.measurements.contentItem,"lane-pin-"+key)
                const levels=inMap(view,"lane-spectrum-levels-map-master@map-eq")
                verify(pinned("peakDb").checked)
                const initialHeight=probe.height
                pinned("shortLufs").click()
                tryVerify(() => levels.text.includes("LUFS S") && probe.height > initialHeight)
                pinned("peakDb").click()
                tryVerify(() => !levels.text.includes("dBFS"))
                compare(view.visibleFields("map-low@map-comp"),["peakDb","momentaryLufs"])
                compare(targets.spectrumRequests.length,requests)
                compare(targets.change,null)
                probe.measurements.close()
                for (const peakDb of [0,1,-1,0])
                    fakeApi.eventReceived("laneSpectrum",{point:points[0],bands:Array(31).fill(-30),peakDb:peakDb})
                compare(probe.stats.clips,3)
                compare(probe.stats.episodes,2)
                fakeApi.eventReceived("laneSpectrum",{point:points[1],bands:Array(31).fill(-50),peakDb:-3})
                const panel = view.compareProbes(points[0])
                panel.second = points[1]
                tryVerify(() => panel.opened)
                verify(panel.comparison.percent > 99.99)
                panel.close()
                verify(inMap(view,"probe-clip-"+points[0]).text.includes("CLIP 3"))
                view.resetProbe(points[0])
                verify(!probe.stats)
                compare(view.spectrumBandsHz.length,31)
                compare(view.spectrumBandsHz[0],1000)
                verify(!inMap(view,"lane-spectrum-unplaced-map-master@map-eq").visible)
                // Changer le cadrage conserve les sondes de la carte.
                const beforeFocus = targets.spectrumRequests.length
                view.openLane("map-src")
                compare(view.spectrumWanted.length, 2)
                view.openLane("map-master")
                compare(targets.spectrumRequests.length, beforeFocus)
                compare(view.visibleFields("map-master@map-eq"),["momentaryLufs","shortLufs"])
                // Point refusé par scsynth (étape sans nœud actif) : signalé sur sa carte.
                targets.spectrumUnplaced=["map-low@map-comp"]
                view.setSpectrumPoint("map-master@map-eq", false)
                tryVerify(() => !inMap(view,"lane-spectrum-point-map-master@map-eq"))
                tryVerify(() => JSON.stringify(targets.spectrumRequests[targets.spectrumRequests.length-1])===JSON.stringify(["map-low@map-comp"]))
                // La réponse seule ne change ni l’alerte ni les fréquences.
                compare(view.spectrumUnplaced.length,0)
                compare(view.spectrumBandsHz[0],1000)
                fakeApi.eventReceived("laneSpectrumPlacement",{unplaced:targets.sequence(targets.spectrumUnplaced)})
                tryVerify(() => inMap(view,"lane-spectrum-unplaced-map-low@map-comp")?.visible === true)
                fakeApi.eventReceived("laneSpectrumPlacement",{unplaced:targets.sequence([])})
                tryVerify(() => !inMap(view,"lane-spectrum-unplaced-map-low@map-comp").visible)
                // Un refus pendant le repositionnement arrête la mesure, pas la sélection.
                fakeApi.eventReceived("laneSpectrum",{point:points[1],bands:Array(31).fill(-50),peakDb:-3})
                tryVerify(() => !!view.spectra[points[1]])
                const beforeRefusal = targets.spectrumRequests.length
                const reason = "Analyse de couloir non chargée"
                fakeApi.eventReceived("laneSpectrumPlacement",{unplaced:targets.sequence([]),error:reason})
                tryCompare(view,"spectrumError",reason)
                verify(!view.spectra[points[1]])
                verify(!view.probeStats[points[1]])
                compare(view.spectrumWanted,[points[1]])
                wait(150)
                compare(targets.spectrumRequests.length,beforeRefusal)
            } finally {
                view.setVisibleFields("map-master@map-eq",null)
                points.forEach(p => view.setSpectrumPoint(p, false))
                targets.spectrumUnplaced=[]
                targets.change=null; root.standalone = true
            }
        }

        function test_laneActions() {
            const lanes = mapLanes()
            lanes[0].sourceId = stateFixture.sources[0].id
            lanes[0].mute = true
            targets.laneData = lanes
            const removed = []
            tab.sourceCommands = {remove:(id, owner, done) => {removed.push(id); done(false,"Refus simulé")}}
            const view = mapView("map-src")
            try {
                const canvas = child(view,"lane-map-canvas")
                canvas.fit()
                const mute = inMap(view,"lane-frame-mute-map-src")
                tryVerify(() => mute.checked && canvas.chainLinks.some(link => link.mute))
                verify(!inMap(view,"lane-frame-remove-map-master"))
                waitForPolish(view); waitForRendering(view)
                verify(testBridge.captureMeasures(root.Window.window,"muet"))
                mouseClick(mute)
                tryVerify(() => targets.change?.fields?.mute === false)
                compare(targets.change.lane,"map-src")
                targets.change.done(null,"Refus")
                verify(mute.checked)
                function removeSource() {
                    canvas.menus.openLane("map-src", canvas, Qt.point(30, 30))
                    const menu = canvas.menus.laneMenu
                    tryCompare(menu, "opened", true)
                    for (let i = 0; i < menu.count; ++i) {
                        if (menu.itemAt(i)?.objectName === "lane-menu-remove-bus") {
                            const item = menu.itemAt(i)
                            // Le menu peut être ouvert avant la mise en page de sa dernière entrée.
                            tryVerify(() => item.visible && item.enabled && item.height > 0
                                && item.y + item.height <= menu.contentItem.height)
                            mouseClick(item)
                            return
                        }
                    }
                    fail("Commande de suppression absente")
                }
                removeSource()
                const dialog = findChild(view,"lane-removal")
                tryCompare(dialog,"visible",true)
                dialog.reject()
                compare(removed.length,0)
                removeSource()
                tryCompare(dialog,"visible",true)
                waitForPolish(view); waitForRendering(view)
                verify(testBridge.captureMeasures(root.Window.window,"suppression"))
                mouseClick(findChild(dialog,"confirm-lane-removal"))
                tryCompare(dialog,"visible",false)
                compare(removed,[lanes[0].sourceId])
                compare(view.message,"Refus simulé")
                view.confirmRemoval(lanes[0])
                tryCompare(dialog,"visible",true)
                const next = lanes.slice()
                next[0] = Object.assign({}, lanes[0], {revision:2, name:"Renommée"})
                view.lanes = next
                tryCompare(findChild(dialog,"confirm-lane-removal"),"enabled",false)
                dialog.reject()
                compare(removed.length,1)
            } finally { tab.sourceCommands = null; root.standalone = true }
        }

        function test_laneChangedReadsOnlyThatLane() {
            targets.laneData=mapLanes(); targets.change=null
            const view=mapView("map-master")
            try {
                const reads=targets.laneReads, singles=targets.singleReads
                // Révision déjà connue : rien n'est relu.
                fakeApi.eventReceived("lanes.changed",{laneId:"map-master",revision:1})
                wait(20)
                compare(targets.singleReads,singles)
                // Nouvelle révision : ce couloir seul est relu, les autres restent les mêmes objets.
                const source=view.lanes[0]
                const lanes=mapLanes()
                lanes[1]=Object.assign({},lanes[1],{revision:3,mute:true})
                targets.laneData=lanes
                fakeApi.eventReceived("lanes.changed",{laneId:"map-master",revision:3})
                tryVerify(() => view.lanes[1].mute === true)
                compare(targets.singleReads,singles+1)
                compare(targets.laneReads,reads)
                verify(view.lanes[0]===source)
                tryVerify(() => inMap(view,"lane-map-mute").checked)
                // Couloir retiré : l'événement le désigne, la relecture répond « inconnu ».
                targets.laneData=lanes.filter(l => l.id!=="map-src")
                fakeApi.eventReceived("lanes.changed",{laneId:"map-src",revision:2})
                tryVerify(() => !view.lanes.some(l => l.id==="map-src"))
                compare(targets.laneReads,reads)
            } finally {
                root.standalone = true
            }
        }

        function test_mapMultipleSendsAndZoomOut() {
            const lanes = mapLanes()
            lanes.push({id:"map-cue",kind:"output",outputId:"cue",name:"Cue",width:2,revision:1,steps:[],
                        destinations:[{kind:"physical",firstChannel:3,width:2}]})
            lanes[0].destinations.push({kind:"lane",laneId:"map-cue",mute:true})
            targets.laneData=lanes
            targets.change=null
            openMap()
            const view=laneView()
            const canvas=child(view,"lane-map-canvas")
            tryVerify(() => canvas.chainLinks.length===2)
            verify(canvas.chainLinks.some(link => link.id==="map-src→map-cue" && link.mute))
            compare(canvas.laneIds.length,3)
            view.openLane("map-cue")
            waitForPolish(view)
            const frame=inMap(view,"lane-map-lane-map-cue")
            const pan=inMap(view,"lane-map-pan")
            tryVerify(() => {
                const center=frame.mapToItem(pan,frame.width/2,frame.height/2)
                return Math.abs(center.x-pan.width/2)<2 && Math.abs(center.y-pan.height/2)<2
            })
            canvas.zoomAt(2)
            canvas.zoomAt(0.01)
            compare(canvas.zoom,canvas.sessionZoom)
            compare(canvas.focusId,"")
            compare(targets.change,null)
        }

        function test_frameAboveOrigin() {
            targets.laneData=mapLanes(); targets.change=null
            const view=mapView("map-src")
            const canvas=child(view,"lane-map-canvas"), pan=inMap(view,"lane-map-pan")
            const frame=inMap(view,"lane-map-lane-map-src"), other=inMap(view,"lane-map-lane-map-master")
            view.arrangeAll()
            tryVerify(() => pan.width>0 && pan.height>0)
            const start=Qt.point(frame.x,frame.y), otherY=other.y
            mouseClick(inMap(view,"lane-map-fit"))
            const shift=pan.contentY
            canvas.moveFrame("map-src",Qt.point(-200*canvas.zoom,-start.y*canvas.zoom-300*canvas.zoom))
            fuzzyCompare(pan.contentY,shift,1)
            canvas.releaseFrame("map-src")
            tryCompare(frame,"y",-300)
            fuzzyCompare(frame.x,start.x-200,1)
            compare(other.y,otherY)
            // « Tout voir » montre aussi le cadre posé au-dessus de l'origine.
            mouseClick(inMap(view,"lane-map-fit"))
            const top=frame.mapToItem(pan,0,0)
            verify(top.y>=0 && top.x>=0)
            view.arrangeAll()
            tryCompare(frame,"y",start.y)
            // Carte réduite : la prise garde une hauteur saisissable et le geste déplace le couloir, pas la carte.
            canvas.automatic=false
            canvas.zoom=0.25
            pan.contentX=(frame.x+frame.width/2)*canvas.zoom; pan.contentY=(frame.y+frame.height/2)*canvas.zoom
            const at=frame.mapToItem(pan,frame.width/2,0), panY=pan.contentY
            mouseDrag(pan,at.x,at.y+Theme.laneMapGroupHeaderHeight*canvas.zoom+4,0,-40)
            verify(frame.y<start.y-50)
            fuzzyCompare(pan.contentY,panY,1)
            compare(targets.change,null)
            view.arrangeAll()
        }

        function test_sessionMapZoomAndReturn() {
            targets.laneData=mapLanes(); targets.change=null
            const view=mapView("map-src")
            const canvas=child(view,"lane-map-canvas")
            tryVerify(() => !!inMap(view,"lane-chain-link-map-src→map-master"))
            compare(canvas.laneIds, ["map-src","map-master"])
            verify(!child(view,"lane-list-table") && !child(tab,"pick-overview"))
            const frame=inMap(view,"lane-map-lane-map-master")
            view.openLane("map-master")
            compare(canvas.focusId,"map-master")
            const detail=canvas.zoom
            mouseClick(inMap(view,"lane-map-fit"))
            compare(canvas.zoom,canvas.sessionZoom)
            verify(canvas.zoom<=detail)
            compare(inMap(view,"lane-map-lane-map-master"),frame)
            mouseClick(inMap(view,"lane-map-zoom-reset"))
            compare(canvas.zoom, 1)
            const pan = inMap(view, "lane-map-pan")
            fuzzyCompare(pan.contentX, frame.x + frame.width / 2, 1)
            fuzzyCompare(pan.contentY, frame.y + frame.height / 2, 1)
            compare(targets.change,null)
        }

        function test_lanePresentationAndChannelMaps() {
            // Corps de boucle dans une fonction : aucune fermeture ne reprend la variable de boucle (QV4-CLONEBLOCK).
            function check(count) {
                const band=(id,steps)=>({id,kind:"band",steps:steps||[]})
                const bands=Array.from({length:count},(_,i)=>({laneId:"band"+i,fromHz:i*100,toHz:(i+1)*100}))
                const lanes=bands.map(b=>band(b.laneId))
                lanes[1].steps=[{type:"splitter",bands:[{laneId:"b1"},{laneId:"b2"}]}]
                lanes.push(band("b1"),band("b2"))
                const rows=LanePresentation.rows([{id:"lane",steps:[{type:"splitter",bands}]}].concat(lanes))
                compare(rows.filter(r=>!r.depth).length,1)
                verify(rows.every(r=>r.root.id==="lane"))
                compare(rows.filter(r=>r.depth===1).map(r=>r.role),LanePresentation.bandRoles[count])
                compare(rows.filter(r=>r.depth===2).map(r=>r.role),[LanePresentation.bandRoles[count][1],LanePresentation.bandRoles[count][1]])
            }
            for (let count=2;count<=6;++count) check(count)
            const map=LanePresentation.parsePairs("2→1, 1→2",2,4)
            compare(map,[{from:2,to:1},{from:1,to:2}]); compare(LanePresentation.formatPairs(map),"2:1, 1:2")
            for (const input of ["2->1, 1->2", "2 -> 1, 1 -> 2", "2:1, 1:2", "2>1; 1>2"])
                compare(LanePresentation.parsePairs(input,2,4),map)
            for (const bad of ["","1->","1->1, 1:1","1->3","2→3","0→1","1→1, 1→1","3→1"]) compare(LanePresentation.parsePairs(bad,2,2),null)
            compare(LanePresentation.formatPairs(LanePresentation.defaultPairs(2,2)),"1:1, 2:2")
            compare(LanePresentation.formatPairs(LanePresentation.defaultPairs(1,2)),"1:1, 1:2")
            compare(LanePresentation.formatPairs(LanePresentation.defaultPairs(4,2)),"1:1, 2:2")
            compare(LanePresentation.defaultPairs(0,2),[])
            for (const [w,t] of [[2,2],[1,2],[4,2],[2,6]]) verify(LanePresentation.parsePairs(LanePresentation.formatPairs(LanePresentation.defaultPairs(w,t)),w,t) !== null)
            compare(LanePresentation.destination({kind:"lane",laneId:"a",width:6,allowed:true,levelDb:-3,mute:true,channelMap:map}),
                {kind:"lane",laneId:"a",levelDb:-3,mute:true,channelMap:map})
        }



        function test_processingSheetResize() {
            tab.workspace.page = "eq"
            const origin = child(page(),"toggle-dsp-implementation")
            tab.workspace.openSheet({origin, sheet:origin.sheet})
            const editor = child(tab, "processing-editor-split"), sheet = child(tab, "processing-sheet")
            waitForRendering(sheet)
            const before = sheet.width
            const edge = sheet.mapToItem(editor, -4, sheet.height / 2)
            mouseDrag(editor, edge.x, edge.y, -40, 0)
            tryVerify(() => sheet.width > before + 20)
            compare(tab.workspace.page, "eq")
            compare(puts().length + patches().length, 0)
            tab.workspace.closeSheet()
        }


        function test_pitchFromMixerAndCard() {
            const id = stateFixture.sources[0].id
            targets.laneData = [{id:"music",kind:"source",sourceId:id,width:2,revision:1,
                                steps:[{id:"transpose",stage:"pitch",type:"processing",model:"pitch"}]}]
            openMap()
            tab.focusTarget(id, false, "pitch")
            tryVerify(() => tab.settingsVisible && tab.workspace.page === "pitch")
            const view = laneView()
            const controls = child(page(),"stage-controls")
            compare(view.selectedStep,"transpose")
            for (const shift of [5,-3]) {
                if (shift < 0) {
                    tab.closeInspector()
                    waitForPolish(view); waitForRendering(view)
                    mouseClick(child(view,"lane-step-transpose"))
                    tryVerify(() => tab.settingsVisible)
                    compare(child(page(),"stage-controls"),controls)
                }
                const field = controls.control("semitones")
                verify(field && field.visible && field.enabled)
                field.edited(shift)
                compare(patches()[patches().length-1].path, "/api/sources/" + id + "/processing/pitch")
                compare(patches()[patches().length-1].body,{semitones:shift})
            }
            compare(patches().length,2)
        }

        function test_masterFilterFromMap() {
            var state = clone(stateFixture);
            state.outputs.master.sideHpf.enabled = false;
            testBridge.applyState(state);
            targets.laneData = [{id:"main",kind:"output",outputId:"master",width:2,revision:1,
                                steps:[{id:"side",type:"processing",stage:"sideHpf"}]}]
            openMap()
            tab.focusTarget("master", true, "sideHpf")
            tryVerify(() => tab.settingsVisible)
            compare(tab.output, "master")
            compare(tab.workspace.page, "sideHpf")
            // Lot 5 (V-18) : l'état de l'étape est l'interrupteur unique de l'en-tête de page.
            var toggle = child(page(), "stage-activation");
            compare(toggle.checked, false);
            compare(toggle.stateText, "Contourné");
            state.outputs.master.sideHpf.enabled = true;
            testBridge.applyState(state);
            compare(toggle.checked, true);
            compare(toggle.stateText, "Actif");
        }

        function test_firstSourceShownByDefault() {
            compare(tab.sourceId, stateFixture.sources[0].id);
            compare(tab.source.id, stateFixture.sources[0].id);
        }

        function test_chainFromApiInSignalOrder() {
            var chain = graphsFixture.sources[tab.sourceId];
            compare(tab.workspace.chain.length, chain.length);
            const cards = tab.workspace.chainCards;
            const stages = []
            for (const card of cards) {
                verify(!child(tab.workspace,"block-"+card.stage));
                stages.push(card.stage, ...(card.members || []).map(member => member.stage))
            }
            compare(stages, chain.map(entry => entry.stage));
            compare(tab.workspace.page, "input", "première page = premier étage");
        }

        function test_detachedCurveInspector() {
            const id = stateFixture.sources[0].id
            const stages = ["eq","hp","lp"]
            const state = clone(stateFixture)
            const source = state.sources[0]
            for (const stage of stages) {
                source.processing[stage].inserted = true
                if (stage === "eq") source.processing.eq.bypass = false
                else source.processing[stage].enabled = true
            }
            testBridge.applyState(state)
            targets.laneData = [{id:"music",name:source.name,kind:"source",sourceId:id,width:source.width,revision:1,
                steps:stages.map(stage => ({id:"curve-"+stage,stage,type:"processing",model:stage,inserted:true,bypass:false}))}]
            openMap()
            tab.focusTarget(id,false,"eq")
            tryVerify(() => tab.settingsVisible && tab.workspace.page === "eq")
            const view = laneView()
            const inspector = child(view,"lane-inspector-panel")
            try {
                waitForPolish(view); waitForRendering(view)
                const eq = page()
                const graph = child(eq,"graph-eq")
                tryVerify(() => graph.visible && graph.height > 0)
                verify(child(eq,"stage-activation").checked)
                verify(testBridge.captureMeasures(root.Window.window,"eq-ancre"))
                mouseClick(child(eq,"graph-handle-mid"))
                tryVerify(() => child(eq,"eq-mid").expanded)
                inspector.flottant = true
                const win = inspector.fenetreFlottante
                tryCompare(win,"visible",true)
                win.width = 1200
                win.height = 760
                tryVerify(() => eq.width > 840)
                waitForPolish(eq); waitForRendering(eq)
                verify(child(eq,"eq-mid").expanded)
                verify(testBridge.captureMeasures(win,"eq-detache"))
                for (const stage of ["hp","lp"]) {
                    view.select(view.rows[0],view.rows[0].steps.find(s => s.stage === stage))
                    tryVerify(() => tab.workspace.page === stage && !!child(page(),"graph-filter")?.visible)
                    tryVerify(() => child(page(),"stage-activation")?.checked)
                }
                inspector.flottant = false
                tryVerify(() => !!child(page(),"graph-filter")?.visible)
                tryVerify(() => !!inMap(view,"lane-step-curve-lp")?.activeFocus)
                compare(puts().length + patches().length,0)
            } finally { inspector.flottant = false; root.Window.window.requestActivate(); view.forceActiveFocus(); root.standalone = true }
        }

        function test_curveFirstInInspector() {
            const original = root.width
            tab.workspace.pick("eq")
            waitForPolish(tab.workspace); waitForRendering(tab.workspace)
            root.width -= page().width - 550
            try {
                for (const stage of ["hp","lp","inputCompressor","eq"]) {
                    tab.workspace.pick(stage)
                    waitForPolish(tab.workspace); waitForRendering(tab.workspace)
                    const graph = child(page(),stage === "eq" ? "graph-eq" : stage === "inputCompressor" ? "graph-transfer" : "graph-filter")
                    const panel = child(page(),"stage-panel")
                    tryVerify(() => graph.visible && graph.height > 0 && graph.mapToItem(page(),0,graph.height).y <= panel.mapToItem(page(),0,0).y, 2000,stage)
                }
                const eq = page()
                const mid = child(eq,"eq-mid"), low = child(eq,"eq-low")
                verify(!mid.expanded && !low.expanded && !child(eq,"eq-common").expanded)
                const handle = child(eq,"graph-handle-mid")
                mouseClick(handle)
                tryVerify(() => mid.expanded && !low.expanded)
                const bass = child(eq,"graph-handle-low")
                const idleBorder = String(bass.border.color)
                bass.forceActiveFocus()
                tryVerify(() => bass.activeFocus && String(bass.border.color) !== idleBorder)
                verify(mid.expanded)
                keyClick(Qt.Key_Space)
                tryVerify(() => !mid.expanded && low.expanded)
                compare(puts().length + patches().length,0)
                root.width = original
                waitForPolish(tab.workspace); waitForRendering(tab.workspace)
                const graph = child(eq,"graph-eq"), panel = child(eq,"stage-panel")
                tryVerify(() => graph.mapToItem(eq,graph.width,0).x <= panel.mapToItem(eq,0,0).x)
                verify(low.expanded)
                const toggle = child(mid,"toggle-stage-controls")
                verify(toggle.visible)
                toggle.clicked()
                verify(mid.expanded && !low.expanded)
            } finally {root.width = original}
        }

        function test_eqHandleAdjustsFrequencyAndGainTogether() {
            tab.workspace.page = "eq";
            const handle = child(page(),"graph-handle-mid");
            tryVerify(() => handle.visible && handle.width > 0);
            const before = page().value;
            waitForRendering(handle);
            mouseDrag(handle,9,9,20,-10);
            compare(patches().length,1);
            const fields = patches()[0].body;
            compare(Object.keys(fields).sort(), ["mid","midFreq"]);
            verify(fields.mid > before.mid && fields.midFreq > before.midFreq);
        }

        function test_sheetBesideEditorUsesSameContextAndEscReturnsFocus() {
            tab.workspace.page = "eq";
            const shortcut = child(page(),"toggle-dsp-implementation");
            tab.workspace.openSheet({origin:shortcut, sheet:shortcut.sheet});
            const pane = child(tab,"processing-sheet");
            tryVerify(() => pane.visible);
            verify(child(pane,"dsp-notes-tab") !== null);
            waitForRendering(pane);
            keyClick(Qt.Key_Escape);
            tryVerify(() => !pane.visible);
            tryVerify(() => shortcut.activeFocus);
            compare(patches().length,0);
        }

        function test_eqHpAndLpHaveSeparateEditors() {
            waitForRendering(tab.workspace);
            waitForPolish(tab.workspace);
            for (const stage of ["lp", "hp"]) {
                tab.workspace.pick(stage);
                compare(tab.workspace.page, stage);
                verify(!!child(page(), "panel-" + stage));
                compare(child(page(), stage === "hp" ? "panel-lp" : "panel-hp"), null);
                compare(child(page(), "graph-eq"), null);
            }
            tab.workspace.pick("eq");
            compare(child(page(), "panel-hp"), null);
            compare(child(page(), "panel-lp"), null);
            const graph = child(page(), "graph-eq");
            const state = clone(stateFixture);
            Object.assign(state.sources[0].processing.hp, {enabled:true, inserted:true, freq:0.5});
            state.sources[0].processing.eq.low = 0.75;
            testBridge.applyState(state);
            tryVerify(() => graph.series.some(line => line.width > 2 && line.key === "mid"
                                                 && line.points[0]?.mid === -18));
            verify(graph.series.some(line => line.key === "low" && line.points[0]?.low === 2));
            compare(puts().length + patches().length, 0);
        }

        function test_everyPageHasItsGraph() {
            var expected = { inputCompressor: "graph-transfer", eq: "graph-eq",
                             bandCompressor: "graph-crossover" };
            for (var p in expected) {
                tab.workspace.page = p;
                verify(child(page(), expected[p]) !== null, p);
            }
            tab.workspace.page = "mix";
            verify(child(page(), "indicator-stereo").visible);
            tab.workspace.page = "pitch";
            compare(child(page(), "indicator-pitch"), null);
            verify(child(page(), "stage-controls").visible);
        }

        function test_smoothingShowsActualCodeAndControlMapping() {
            tab.workspace.page = "smoothing";
            var panel = child(page(), "stage-controls");
            var disclosure = child(panel, "toggle-dsp-implementation");
            disclosure.notesLocation = testDspNotesLocation;
            verify(disclosure.visible);
            verify(!disclosure.popup || !disclosure.popup.visible);
            waitForPolish(disclosure.parent);
            mouseClick(disclosure);
            tryVerify(function () { return disclosure.popup.visible; });
            var popupContent = disclosure.popup.contentItem;
            const notesTab = child(popupContent, "dsp-notes-tab");
            const helpTab = child(popupContent, "dsp-help-tab");
            verify(!child(popupContent, "dsp-variants-tab").visible);
            tryVerify(() => Math.abs(notesTab.x + notesTab.width - helpTab.x) <= 1);
            var doc = child(popupContent, "doc-SOS");
            mouseClick(child(popupContent, "dsp-help-tab"));
            verify(doc.visible && doc.enabled);
            mouseClick(child(popupContent, "dsp-parameters-tab"));
            compare(doc.url, fakeApi.baseUrl + "/api/supercollider/help/SOS");
            var signature = child(popupContent, "dsp-signature-SOS.ar");
            verify(signature.visible);
            compare(signature.text, "SOS.ar(in, a0, a1, a2, b1, b2, mul, add)");
            var amount = panel.control("amount").editor;
            var amountRow = child(popupContent, "dsp-control-amount");
            var windowRow = child(popupContent, "dsp-argument-Fenêtre");
            compare(windowRow.access, "fixed");
            verify(windowRow.constraint.project.includes("5 échantillons"));
            compare(child(popupContent, "dsp-argument-Retard").access, "derived");
            mouseMove(amountRow, 20, 20);
            tryCompare(amount, "dspHighlighted", true);
            mouseMove(amount, amount.width / 2, amount.height / 2);
            tryCompare(disclosure, "hoveredControl", "amount");
            verify(amountRow.emphasized);
            var codeTab = child(popupContent, "dsp-code-tab");
            verify(codeTab.visible && codeTab.enabled);
            waitForPolish(codeTab.parent);
            waitForRendering(popupContent);
            mouseClick(codeTab);
            tryCompare(codeTab, "checked", true);
            var code = child(popupContent, "dsp-source-code");
            tryCompare(code, "visible", true);
            verify(code.code.includes("~mxSmoothWave"));
            verify(code.colored("~mxSmoothWave").includes("<span"));
            mouseClick(child(popupContent, "dsp-notes-tab"));
            var editor = child(popupContent, "dsp-note-editor");
            verify(editor.visible);
            editor.text = "Comparer plusieurs fenêtres";
            disclosure.popup.close();
            tryCompare(disclosure.popup, "visible", false);

            mouseClick(disclosure);
            tryVerify(function () { return disclosure.popup.visible; });
            mouseClick(child(popupContent, "dsp-notes-tab"));
            compare(child(popupContent, "dsp-note-editor").text, "Comparer plusieurs fenêtres");
            disclosure.popup.close();
            tryCompare(disclosure.popup, "visible", false);
            compare(puts().length, 0);
        }

        function test_cutoffSwitchesOnlyChangeTheirOwnStage() {
            for (const stage of ["hp", "lp"]) {
                tab.workspace.pick(stage);
                const control = child(page(), "stage-activation");
                const before = patches().length;
                control.toggled(!control.checked);
                compare(patches().length, before + 1);
                const patch = patches()[before];
                compare(patch.path, "/api/sources/" + stateFixture.sources[0].id + "/processing/" + stage);
                compare(patch.body.enabled, !control.checked);
            }
        }

        function test_filterPagesExposeOnlyTheirOwnCurve() {
            for (const stage of ["hp", "lp"]) {
                tab.workspace.pick(stage);
                const panel = child(page(), "panel-" + stage);
                verify(!child(panel, "toggle-stage-controls").visible);
                verify(panel.control("freq").visible);
                const graph = child(page(), "graph-filter");
                tryVerify(() => graph.series.length === 1 && graph.series[0].key === stage + "Db");
                verify(child(page(),"filter-curve-state").text.length > 0)
            }
            compare(puts().length, 0);
        }

        function test_duplicateSymbolCopiesCurrentStage() {
            tab.workspace.pick("hp");
            var panel = child(page(), "panel-hp");
            var button = child(panel, "duplicate-synthdef");
            verify(button.visible);
            waitForPolish(button.parent.parent);
            mouseClick(button);
            var path = "/api/processing-variants?scope=source&stage=hp";
            tryVerify(() => testBridge.lastCall().path === path);
            testBridge.reply(200, []);
            var call = testBridge.lastCall();
            compare(call.method, "POST");
            compare(call.body.stage, "hp");
            compare(call.path, "/api/processing-variants");
            child(panel, "toggle-dsp-implementation").popup.close();
        }

        function test_dspVariantsFollowConfirmedReplies() {
            tab.workspace.pick("hp");
            var parameters = clone(parametersFixture);
            parameters.source.hp.variants = true;
            testBridge.applyParameters(parameters);
            var panel = child(page(), "panel-hp");
            var disclosure = child(panel, "toggle-dsp-implementation");
            disclosure.notesLocation = testDspNotesLocation;
            waitForPolish(disclosure.parent);
            mouseClick(disclosure);
            tryCompare(disclosure.popup, "visible", true);
            var content = disclosure.popup.contentItem;
            var tabButton = child(content, "dsp-variants-tab");
            verify(disclosure.popup.transientParent !== null);
            disclosure.popup.width = 750;
            tryCompare(disclosure.popup.contentItem, "width", 750);
            verify(tabButton !== null);
            mouseClick(tabButton);
            var collection = "/api/processing-variants";
            var listPath = collection + "?scope=source&stage=hp";
            tryVerify(() => testBridge.lastCall().method === "GET" && testBridge.lastCall().path === listPath);
            var original = { id: "original", scope: "source", stage: "hp", name: "Original", note: "", formula: "in", native: true, model: "BHiPass4" };
            testBridge.reply(200, [original]);
            var picker = child(content, "dsp-variant-picker");
            compare(child(content, "dsp-variant-apply").text, "Appliquer à " + stateFixture.sources[0].name);
            compare(picker.count, 1);
            verify(!child(content, "dsp-variant-delete").enabled);
            verify(!child(content, "dsp-variant-save").enabled);
            child(content, "dsp-variant-copy-native").clicked();
            var call = testBridge.lastCall();
            compare(call.method, "POST");
            compare(call.path, collection);
            compare(call.body.variantId, original.id);
            compare(picker.count, 1);

            var copy = { id: "variant-test", scope: "source", stage: "hp", name: "Copie", note: "", formula: "in", native: false, model: "BHiPass4" };
            testBridge.reply(200, copy);
            compare(picker.count, 2);
            verify(picker.itemAt(1).checked);
            child(content, "dsp-variant-note").text = "Note qui accompagne la copie";
            var formula = child(content, "dsp-variant-formula");
            compare(formula.text, original.formula);
            formula.text = "in * 0.5";
            disclosure.popup.close();
            tryCompare(disclosure.popup, "visible", false);
            tryVerify(() => !child(content, "dsp-variants-tab"));
            disclosure.openDspSheet(false);
            tryCompare(disclosure.popup, "visible", true);
            const reopenedTab = child(content, "dsp-variants-tab");
            waitForPolish(reopenedTab);
            tryVerify(() => reopenedTab.mapToItem(content, 0, 0).x >= 2 * reopenedTab.width);
            mouseClick(reopenedTab);
            tryVerify(() => !!child(content, "dsp-variant-picker"));
            testBridge.reply(200, [original, copy]);
            picker = child(content, "dsp-variant-picker");
            picker.itemAt(1).clicked();
            formula = child(content, "dsp-variant-formula");
            compare(formula.text, "in * 0.5");
            picker.itemAt(0).clicked();
            compare(formula.text, original.formula);
            picker.itemAt(1).clicked();
            compare(formula.text, "in * 0.5");
            compare(child(content, "dsp-variant-note").text, "Note qui accompagne la copie");
            verify(!child(content, "dsp-variant-apply").enabled);
            child(content, "dsp-variant-validate").clicked();
            call = testBridge.lastCall();
            compare(call.path, collection + "/" + copy.id + "/validate");
            compare(call.body.formula, "in * 0.5");
            testBridge.reply(200, { valid: true });
            compare(formula.text, "in * 0.5");
            child(content, "dsp-variant-save").clicked();
            call = testBridge.lastCall();
            compare(call.method, "PATCH");
            compare(call.path, collection + "/" + copy.id);
            compare(call.body.note, "Note qui accompagne la copie");
            compare(call.body.formula, "in * 0.5");
            testBridge.reply(400, {error:{code:"REFUSED", message:"Formule refusée"}});
            compare(formula.text, "in * 0.5");
            compare(child(content, "dsp-variant-error").text, "Formule refusée");
            child(content, "dsp-variant-save").clicked();
            copy = Object.assign({}, copy, { note: call.body.note, formula: call.body.formula });
            testBridge.reply(200, copy);
            child(content, "dsp-variant-reset-formula").clicked();
            call = testBridge.lastCall();
            compare(call.body.formula, original.formula);
            verify(call.body.note === undefined);
            compare(formula.text, copy.formula);
            copy = Object.assign({}, copy, { formula: original.formula });
            testBridge.reply(200, copy);
            compare(formula.text, original.formula);
            compare(child(content, "dsp-variant-note").text, copy.note);

            var checkedFrequency = panel.value.freq;
            child(content, "dsp-variant-apply").clicked();
            call = testBridge.lastCall();
            compare(call.path, collection + "/" + copy.id + "/apply");
            compare(call.body.target, stateFixture.sources[0].id);
            compare(panel.value.freq, checkedFrequency);
            testBridge.reply(400, {error:{code:"REFUSED", message:"Application refusée"}});
            compare(child(content, "dsp-variant-error").text, "Application refusée");

            var deleteButton = child(content, "dsp-variant-delete");
            verify(deleteButton.enabled);
            deleteButton.toggled(true);
            deleteButton.toggled(true);
            call = testBridge.lastCall();
            compare(call.method, "DELETE");
            compare(call.path, collection + "/" + copy.id);
            compare(picker.count, 2);
            testBridge.reply(200, null);
            compare(picker.count, 1);
            child(content, "dsp-variant-copy-current").clicked();
            call = testBridge.lastCall();
            compare(call.path, collection);
            compare(call.body.scope, "source");
            compare(call.body.stage, "hp");
            compare(call.body.target, stateFixture.sources[0].id);
            disclosure.popup.close();
            tryCompare(disclosure.popup, "visible", false);
        }

        function test_appliedFilterVariantSuppressesNativeCurves() {
            tab.workspace.pick("hp");
            var state = clone(stateFixture);
            state.sources[0].processing.hp.enabled = true;
            state.sources[0].processing.hp.inserted = true;
            testBridge.applyState(state);
            var filters = child(page(), "graph-filter");
            tryVerify(() => filters.series.some(function (line) { return line.key === "hpDb"; }));
            state.sources[0].variants = { hp: { id: "variant-test", name: "Filtre personnel",
                                               formula: "in * 0.5", formulaModified: true } };
            testBridge.applyState(state);
            tryVerify(() => filters.series.length === 0);
            tryVerify(() => child(page(), "filters-response-notice").text.includes("Filtre personnel"));
            tryVerify(() => child(tab.workspace, "panel-chain-response").points.length === 2);
            verify(child(child(page(), "panel-hp"), "active-dsp-variant").text.includes("Filtre personnel"));
        }

        function test_appliedOutputVariantSuppressesNativeTransferCurve() {
            tab.showOutput("master");
            tab.workspace.page = "limiter";
            var graph = child(page(), "graph-limiter");
            verify(graph.series.length > 0);
            var state = clone(stateFixture);
            state.outputs.master.variants = { limiter: { id: "variant-limiter", name: "Limiteur personnel" } };
            testBridge.applyState(state);
            compare(graph.series.length, 0);
            verify(graph.emptyText.includes("Limiteur personnel"));
            verify(child(child(page(), "stage-controls"), "active-dsp-variant").visible);
        }

        function test_chainCurveFoldsFromItsOwnHeader() {
            var panel = child(tab.workspace, "panel-chain-response");
            var toggle = child(panel, "button-chain-response");
            verify(toggle !== null);
            verify(toggle.text.includes("Réponse en fréquence"));
            verify(child(panel, "graph-chain-response").visible);
            mouseClick(toggle);
            verify(!child(panel, "graph-chain-response").visible);
            verify(toggle.visible);
            mouseClick(toggle);
            verify(child(panel, "graph-chain-response").visible);
        }

        function test_multibandExpandsWithoutOverlappingAndFoldsIndependently() {
            tab.workspace.page = "bandCompressor";
            var view = page();
            var crossover = child(view, "panel-crossover");
            var section = child(view, "crossover-section");
            var bands = child(view, "compressor-sections");
            var low = child(view, "band-low");
            var mid = child(view, "band-mid");
            crossover.advancedOpen = true;
            tryVerify(function () { return crossover.height > 260; });
            tryVerify(function () {
                return bands.mapToItem(view, 0, 0).y >= crossover.mapToItem(view, 0, crossover.height).y;
            });
            mouseClick(child(view, "toggle-crossover"));
            tryCompare(section, "visible", false);
            var bandButton = child(view, "toggle-band-low");
            tryVerify(function () { return bandButton.mapToItem(root, 0, bandButton.height).y < root.height; });
            mouseClick(bandButton);
            tryCompare(low, "visible", false);
            verify(mid.visible);
            mouseClick(child(view, "toggle-crossover"));
            tryCompare(section, "visible", true);
            verify(crossover.advancedOpen);
        }

        function test_waveformWaitsForConfirmationAndUnloadsWhenHidden() {
            var button = child(tab.workspace, "button-waveform");
            var loader = child(tab.workspace, "waveform-loader");
            waitForPolish(button.parent);
            verify(button.visible && button.enabled && button.width > 0 && button.height > 0);
            verify(!button.checked);
            compare(loader.item, null);
            button.forceActiveFocus(Qt.TabFocusReason);
            tryVerify(() => button.activeFocus);
            keyClick(Qt.Key_Space);
            compare(puts().length, 1);
            compare(puts()[0].path, "/api/sources/" + stateFixture.sources[0].id + "/viz");
            compare(puts()[0].body.enabled, true);
            verify(!button.checked);
            compare(loader.item, null);

            var state = clone(stateFixture);
            state.sources[0].vizEnabled = true;
            state.sources[0].vizIndex = 0;
            testBridge.applyState(state);
            tryCompare(button, "checked", true);
            tryVerify(function () { return loader.item !== null; });
            const freeze = child(loader.item, "wave-freeze");
            verify(!freeze.enabled, "Attendre les premières trames avant de figer");
            const rate = child(loader.item, "wave-display-rate");
            compare(rate.currentIndex, 1);
            const count = fakeApi.calls.length;
            rate.currentIndex = 0;
            compare(fakeApi.calls.length, count, "La cadence de lecture reste locale");

            root.standalone = false;
            tryCompare(loader, "item", null);
            root.standalone = true;
            tab.show(state.sources[0].id);
            tryVerify(function () { return loader.item !== null; });
            state.sources[0].vizEnabled = false;
            state.sources[0].vizIndex = null;
            testBridge.applyState(state);
            tryCompare(button, "checked", false);
            tryCompare(loader, "item", null);
        }

        function test_stagePageHeaderFilterAndSheetTab() {
            tab.showOutput("master")
            tryVerify(() => tab.workspace.chain.length > 0)
            tab.workspace.page = "limiter"
            compare(child(page(), "stage-title").text, "Limiteur")
            verify(child(page(), "stage-context").text.startsWith("Master · étape "))
            const count = child(page(), "stage-count"), filter = child(page(), "stage-filter")
            const all = count.text
            filter.text = "plafond"
            compare(count.text, "1 réglage")
            verify(child(page(), "stage-controls").control("ceilingDb") !== null)
            compare(child(page(), "stage-controls").control("durMs"), null)
            filter.text = ""
            compare(count.text, all)
            const tabs = child(page(), "stage-tabs")
            verify(child(page(), "stage-tab-sheet").visible)
            tabs.activated(1)
            const sheet = child(page(), "stage-sheet")
            tryVerify(() => sheet.item !== null)
            tryVerify(() => child(sheet.item, "dsp-parameters-tab").checked)
            tabs.activated(0)
            tryCompare(sheet, "item", null)
            compare(puts().length + patches().length, 0)
        }

        function test_eqGlobalBypassSourceAndOutput() {
            for (const output of [false,true]) {
                if (output) tab.showOutput("master")
                tab.workspace.pick("eq")
                compare(child(page(),"eq-common").control("bypass"), null, "état dans l'en-tête seulement (V-18)")
                const control={editor: child(page(),"stage-activation")}
                verify(control.editor)
                // Source neuve (couloir vide) : l'égaliseur est absent ; l'activer l'insère dans le graphe.
                // Master : l'égaliseur est présent et actif ; le désactiver le contourne.
                compare(control.editor.checked, output)
                control.editor.toggled(!output)
                const change=patches()[patches().length-1]
                compare(change.path,output ? "/api/outputs/master/eq" : "/api/sources/"+stateFixture.sources[0].id+"/processing/eq")
                compare(change.body,output ? {bypass:true} : {bypass:false, inserted:true})
                compare(control.editor.checked, output, "l'état affiché reste celui confirmé par l'API")
            }
        }

        function test_eqSearchAfterFixedBandSelection() {
            tab.workspace.page = "eq"
            const state = clone(stateFixture)
            state.sources[0].processing.eq.band1Enabled = true
            state.sources[0].processing.eq.band2Enabled = true
            testBridge.applyState(state)
            const panel = child(page(), "eq-extra-band")
            const filter = child(page(), "stage-filter")
            page().selectedBand = "low"
            verify(!panel.visible)
            for (const key of ["band1Freq", "band2Freq"]) {
                filter.text = key
                tryVerify(() => panel.visible && !!panel.control(key))
            }
            filter.text = ""
            verify(!panel.visible && child(page(), "eq-low").expanded)
        }

        function test_eqAddsEditsAndRemovesExtraNotch() {
            tab.workspace.page = "eq";
            var state = clone(stateFixture);
            var eq = state.sources[0].processing.eq;
            child(page(), "eq-add-band").clicked();
            compare(patches()[0].body.band1Enabled, true);
            eq.band1Enabled = true;
            testBridge.applyState(state);

            var panel = child(page(), "eq-extra-band");
            verify(panel.visible);
            compare(child(panel, "eq-band-shape").currentText, "Cloche (bell)");
            child(panel, "eq-band-shape").activated(1);
            compare(patches()[1].body.band1Notch, true);
            eq.band1Notch = true;
            testBridge.applyState(state);
            compare(panel.control("band1Gain"), null);
            verify(panel.control("band1Freq") !== null);
            const name = panel.control("band1Name").editor;
            name.forceActiveFocus();
            keyClick(Qt.Key_R);
            keyClick(Qt.Key_Return);
            compare(patches()[2].body.band1Name.toLowerCase(), "r");
            eq.band1Name = "Résonance";
            testBridge.applyState(state);
            compare(panel.title, "Résonance");
            child(panel, "eq-remove-band").clicked();
            compare(patches()[3].body.band1Enabled, false);
        }

        function test_eqBandPassShapeWaitsForConfirmation() {
            tab.workspace.page = "eq";
            const state = clone(stateFixture);
            const eq = state.sources[0].processing.eq;
            eq.band1Enabled = true;
            eq.band1Notch = true;
            eq.band1BandPass = false;
            testBridge.applyState(state);
            const panel = child(page(), "eq-extra-band");
            const picker = child(panel, "eq-band-shape");
            compare(picker.count, 7);
            picker.activated(2);
            compare(patches().length, 1);
            const only = shape => ({band1Notch: shape === "Notch", band1BandPass: shape === "BandPass",
                                    band1HighPass: shape === "HighPass", band1LowPass: shape === "LowPass",
                                    band1LowShelf: shape === "LowShelf", band1HighShelf: shape === "HighShelf"});
            compare(patches()[0].body, only("BandPass"));
            compare(picker.currentIndex, 1);
            eq.band1Notch = false;
            eq.band1BandPass = true;
            testBridge.applyState(state);
            compare(picker.currentText, "Passe-bande (BPF)");
            verify(!!panel.control("band1Freq") && !!panel.control("band1Bandwidth"));
            compare(panel.control("band1Gain"), null);
            verify(child(page(), "eq-bandpass-description").visible);
            picker.activated(0);
            compare(patches()[1].body, only(""));
        }

        function test_eqPointPlacedOnCurveAndEditedFromContextMenu() {
            tab.workspace.page = "eq";
            const state = clone(stateFixture);
            const eq = state.sources[0].processing.eq;
            const area = child(page(), "graph-eq-add-point");
            tryVerify(() => area.visible && area.enabled && area.width > 0);
            waitForRendering(area);
            mouseDoubleClickSequence(area, area.width / 2, area.height / 4);
            compare(patches().length, 1);
            const added = patches()[0].body;
            compare(added.band1Enabled, true);
            verify(added.band1Freq > 20 && added.band1Freq < 20000);
            verify(added.band1Gain > 0, "point posé au-dessus de 0 dB");
            Object.assign(eq, added);
            testBridge.applyState(state);

            const point = child(page(), "graph-point-band1");
            tryVerify(() => point.visible && point.width > 0);
            waitForRendering(point);
            mouseClick(point, point.width / 2, point.height / 2, Qt.RightButton);
            const menu = page().pointMenu;
            tryVerify(() => menu.opened);
            const editor = child(menu.contentItem, "eq-point-menu-editor");
            verify(editor !== null);
            verify(!!editor.control("band1Gain") && !!editor.control("band1Bandwidth"));
            compare(editor.control("band1Q"), null);
            child(editor, "eq-band-shape").activated(3);
            compare(patches()[1].body.band1HighPass, true);
            eq.band1HighPass = true;
            testBridge.applyState(state);
            tryVerify(() => !!editor.control("band1Q"));
            compare(editor.control("band1Gain"), null, "un passe-haut n'a pas de gain");
            const slope = child(editor, "eq-band-slope");
            verify(slope.visible);
            slope.activated(1);
            compare(patches()[2].body, {band1Steep: true});
            keyClick(Qt.Key_Escape);
            tryVerify(() => !menu.opened);

            mouseWheel(point, point.width / 2, point.height / 2, 0, 120);
            compare(Object.keys(patches()[3].body), ["band1Q"]);
            verify(patches()[3].body.band1Q > eq.band1Q);
            point.forceActiveFocus();
            keyClick(Qt.Key_Delete);
            compare(patches()[4].body, {band1Enabled: false});
        }

        function test_balanceDirectionAndSpreadAreIndependent() {
            var state = clone(stateFixture);
            var source = state.sources[0];
            source.width = 8;
            source.processing.mix.balance = 0;
            source.processing.mix.center = 0.5;
            source.processing.mix.useSplay = true;
            source.processing.mix.spread = 1;
            testBridge.applyState(state);
            tab.workspace.page = "mix";
            var graph = child(page(), "indicator-stereo");
            tryVerify(function () { return graph.width > 0; });
            var marker = child(graph, "stereo-marker");
            var spread = child(graph, "stereo-spread");
            var knob = child(page(), "param-balance").editor;
            compare(knob.valueText, "Gauche 100 %");
            compare(marker.x, 0);
            verify(spread !== null);
            compare(spread.x, graph.width / 4);
            compare(spread.x + spread.width, graph.width);

            source.processing.mix.balance = 1;
            testBridge.applyState(state);
            compare(knob.valueText, "Droite 100 %");
            compare(marker.x + marker.width, graph.width);
            compare(spread.x, graph.width / 4);
            compare(spread.x + spread.width, graph.width);
        }

        function test_dragShowsPreviewThenConfirmedOnly() {
            tab.show("src-2");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.pick("lp");
            var lp = child(page(), "panel-lp");
            var graph = child(page(), "graph-filter");
            tryVerify(() => graph.series.some(line => line.key === "lpDb"));
            var before = graph.series.length;
            lp.control("freq").previewChanged("freq", true, 0.3);
            tryVerify(() => graph.series.length === before + 1, 1500, "courbe d’aperçu reçue");
            verify(graph.series[graph.series.length - 1].dashed);
            compare(patches().length, 0, "l\x27aperçu n\x27envoie rien");
            lp.control("freq").edited(0.3);
            compare(patches().length, 1);
            compare(patches()[0].path, "/api/sources/src-2/processing/lp");
            compare(patches()[0].body.freq, 0.3);
            compare(lp.value.freq, stateFixture.sources[1].processing.lp.freq, "affichage = état confirmé");
            lp.control("freq").previewChanged("freq", false, 0.3);
            compare(graph.series.length, before);
        }

        function test_filterResponseUsesPublishedMetadataAndDisclosesUnknownModel() {
            var state = clone(stateFixture);
            var parameters = clone(parametersFixture);
            var model = parameters.source.hp.synthDefs.find(function (entry) { return entry.id === "BHiPass4"; });
            verify(model && model.response);
            model.id = "Renamed";
            var source = state.sources[1];
            source.processing.hp.model = model.id;
            source.processing.hp.inserted = true;
            source.processing.hp.enabled = true;
            testBridge.applyParameters(parameters);
            testBridge.applyState(state);
            tab.show(source.id);
            tab.workspace.pick("hp");
            var filters = child(page(), "graph-filter");
            var chain = child(tab.workspace, "graph-chain-response");
            tryVerify(() => filters.series.some(line => line.key === "hpDb"));
            tryVerify(() => chain.series.length > 0);

            source.processing.hp.model = "Unknown4";
            testBridge.applyState(state);
            // L’invalidation vide la courbe avant le retour asynchrone du moteur.
            tryVerify(() => child(page(), "filters-response-notice").text.includes("Unknown4"));
            compare(filters.series.length, 0);
            tryVerify(() => chain.series.length > 0, 1500, "La mesure du moteur reste visible pour un modèle inconnu du client.");

            source.processing.hp.inserted = false;
            testBridge.applyState(state);
            tryVerify(() => filters.series.some(line => line.key === "hpDb"));
            tryVerify(() => chain.series.length > 0);
        }

        function test_nativePassModelsUseCatalogKnobsAndSignatures() {
            const state = clone(stateFixture);
            const source = state.sources[1];
            source.processing.hp.model = "HPF";
            source.processing.lp.model = "LPF";
            testBridge.applyState(state);
            tab.show(source.id);
            for (const stage of ["hp", "lp"]) {
                tab.workspace.pick(stage);
                const controls = child(page(), "panel-" + stage);
                verify(!!controls.control("freq"));
                compare(controls.control("q"), null);
                compare(controls.control("gain"), null);
                const sheet = controls.dspView;
                compare(sheet.implementationKey, source.processing[stage].model);
                verify(sheet.signatures.some(call => call.name === sheet.implementationKey + ".ar"
                    && call.arguments.length === 4));
            }
            tryVerify(() => child(page(), "graph-filter").series.some(line => line.key === "lpDb"));
        }

        function test_moogShowsGainNotQ() {
            var state = clone(stateFixture);
            state.sources[1].processing.lp.model = "MoogFF";
            testBridge.applyState(state);
            tab.show("src-2");
            tab.workspace.pick("lp");
            var lp = child(page(), "panel-lp");
            tryVerify(function () { return lp.control("gain") !== null; });
            compare(lp.control("q"), null);
        }

        function test_mixFieldsFollowSourceWidth() {
            tab.workspace.page = "mix";
            var controls = child(page(), "stage-controls");
            verify(controls.control("panLevel") !== null, "largeur 1 : panLevel");
            compare(controls.control("spread"), null);
            tab.show("src-3");
            tab.workspace.page = "mix";
            controls = child(page(), "stage-controls");
            verify(controls.control("useSplay") !== null);
            compare(controls.control("spread"), null);
            const editor = controls.control("useSplay").editor;
            const mix = page();
            waitForRendering(mix);
            const originalWidth = root.width;
            root.width -= mix.width - 355;
            try {
                const indicator = child(mix, "indicator-stereo");
                tryVerify(() => indicator.mapToItem(mix,0,0).y >= controls.mapToItem(mix,0,controls.height).y);
                verify(indicator.mapToItem(mix,indicator.width,0).x <= mix.width);
                compare(editor.Accessible.role, Accessible.CheckBox);
                compare(editor.Accessible.name, controls.control("useSplay").descriptor.label);
                editor.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Space);
                compare(patches().length, 1);
                compare(patches()[0].body, {useSplay:true});
                verify(!editor.checked);
                compare(child(mix,"stereo-mode-label").text, "Sommation stéréo");
                mix.dspTarget.failed("mix", "Changement refusé");
                compare(controls.errorText, "Changement refusé");
                verify(!editor.Accessible.checked);
                mouseClick(editor);
                compare(patches().length, 2);
                compare(patches()[1].body, {useSplay:true});
            } finally { root.width = originalWidth; }
            const state = clone(stateFixture);
            state.sources[2].processing.mix.useSplay = true;
            testBridge.applyState(state);
            tryVerify(() => controls.control("spread") !== null);
            verify(editor.Accessible.checked);
            compare(child(mix,"stereo-mode-label").text, "Spatialisation Splay");
            compare(controls.control("panLevel"), null);
        }

        function test_settingsChangeRefreshesChain() {
            var state = clone(stateFixture);
            state.sources[0].processing.hp.enabled = !state.sources[0].processing.hp.enabled;
            testBridge.applyState(state);
            tryVerify(function () {
                return fakeApi.calls.some(function (c) { return c.method === "GET" && c.path === "/api/sources/" + tab.sourceId + "/processing-graph"; });
            });
        }

        function test_meterDoesNotReplaceSource() {
            var before = tab.source;
            testBridge.applyEvent("sourceMeter", { sourceId: tab.sourceId, peakDb: -6, rmsDb: -12 });
            verify(tab.source === before, "un vumètre ne doit pas réaffecter la source affichée");
            compare(child(tab.workspace, "meter-source").rmsDb, -12);
        }

        function test_removedSourceFallsBackWithNotice() {
            tab.show("src-2");
            var state = clone(stateFixture);
            state.sources.splice(1, 1);
            testBridge.applyState(state);
            compare(tab.sourceId, state.sources[0].id);
            verify(tab.notice.indexOf("src-2") >= 0, tab.notice);
        }

        function test_outputWorkspace() {
            tab.showOutput("master");
            tryVerify(function () { return tab.workspace.chain.length === graphsFixture.outputs.master.length; });
            compare(tab.workspace.page, "infraHpf");
            verify(child(page(), "graph-highpass") !== null);
            var expected = { eq: "graph-eq", clipper: "graph-clipper", limiter: "graph-limiter", compressor: "graph-transfer" };
            for (var p in expected) {
                tab.workspace.page = p;
                verify(child(page(), expected[p]) !== null, p);
            }
        }

        function test_cueLimiterEnable() {
            tab.showOutput("cue");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.page = "limiter";
            child(page(), "stage-activation").toggled(true);
            compare(patches().length, 1);
            compare(patches()[0].path, "/api/outputs/cue/limiter");
            var expected = { enabled: true, inserted: true };
            compare(JSON.stringify(patches()[0].body), JSON.stringify(expected));
        }

        function test_compressorActivationUsesTheSameButton() {
            var state = clone(stateFixture);
            state.outputs.cue.compressor.inserted = false;
            state.outputs.cue.compressor.bypass = true;
            testBridge.applyState(state);
            tab.showOutput("cue");
            tab.workspace.page = "compressor";
            var editor = child(page(), "stage-activation");
            tryVerify(function () { return editor.width > 0; });
            compare(child(page(), "param-inserted"), null);
            compare(editor.stateText, "Non inséré");
            mouseClick(editor);
            compare(patches().length, 1);
            compare(patches()[0].body.bypass, false);
            compare(patches()[0].body.inserted, true);
            compare(editor.stateText, "Non inséré", "état affiché avant confirmation");
            Object.assign(state.outputs.cue.compressor, patches()[0].body);
            testBridge.applyState(state);
            compare(editor.stateText, "Actif");
            mouseClick(editor);
            compare(patches().length, 2);
            compare(patches()[1].body.bypass, true);
            compare(patches()[1].body.inserted, undefined);
        }

        function test_unavailableModelIsHidden() {
            const state = clone(stateFixture);
            state.engine.models.FaustRMS = false;
            testBridge.applyState(state);
            tab.showOutput("master");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.page = "compressor";
            var option = child(page(), "option-FaustRMS");
            verify(!option, "FaustRMS absent du sélecteur");
            verify(child(page(), "option-Compander").enabled);
        }

        function test_outputMetersInGutter() {
            tab.showOutput("cue");
            testBridge.applyEvent("outputMeter", { output: "cue", channel: "right", peakDb: -3, rmsDb: -9 });
            compare(child(tab.workspace, "meter-right").rmsDb, -9);
            compare(child(tab.workspace, "meter-left").rmsDb, -120);
        }

        function test_everyStageHasItsReset() {
            tab.workspace.page = "eq";
            compare(child(page(), "eq-low").resettable, false, "colonne d'une bande : pas de RAZ partielle");
            child(child(page(), "eq-common"), "button-reset").clicked();
            tab.workspace.page = "bandCompressor";
            child(child(page(), "panel-crossover"), "button-reset").clicked();
            tab.workspace.pick("lp");
            child(child(page(), "panel-lp"), "button-reset").clicked();
            tab.showOutput("master");
            tryVerify(function () { return tab.workspace.chain.length > 0; });
            tab.workspace.page = "limiter";
            child(child(page(), "stage-controls"), "button-reset").clicked();
            var base = "/api/sources/" + stateFixture.sources[0].id + "/processing/";
            compare(JSON.stringify(fakeApi.calls.filter(function (c) { return c.method === "POST"; }).map(function (c) { return c.path; })),
                    JSON.stringify([base + "eq/reset", base + "bandCompressor/crossover/reset", base + "lp/reset", "/api/outputs/master/limiter/reset"]));
        }

        function test_waitingForGraphKeepsTheSharedStage() {
            tab.workspace.page = "mix";
            const target = tab.workspace.dspTarget;
            const saved = target.graph;
            target.graph = [];
            compare(page(), null);
            target.graph = saved;
            compare(tab.workspace.page, "mix");
            verify(page());
        }

        function test_catalogPage_data() {
            return [{ tag: "compacte", type: "compact" }, { tag: "type inconnu", type: "futurePage" }];
        }

        function test_catalogPage(data) {
            const id = "nouvelEtage";
            const catalog = clone(parametersFixture);
            catalog.source[id] = Object.assign({}, catalog.source.input, {label: "Étage de test", ui: {page: data.type}});
            const state = clone(stateFixture);
            state.sources[0].processing[id] = {gain: 0.8};
            testBridge.applyParameters(catalog);
            testBridge.applyState(state);
            const resource = tab.workspace.dspTarget;
            const original = resource.graph;
            try {
                resource.graph = original.concat([{stage: id, label: "Étage de test", enabled: true}]);
                tab.workspace.pick(id);
                const controls = child(page(), "stage-controls");
                compare(child(page(), "stage-title").text, "Étage de test");
                const knob = controls.control("gain");
                verify(knob !== null);
                knob.edited(0.5);
                compare(fakeApi.calls[fakeApi.calls.length - 1].path, resource.base + id);
                compare(fakeApi.calls[fakeApi.calls.length - 1].body.gain, 0.5);
                compare(controls.value.gain, 0.8);
            } finally {
                resource.graph = original;
                testBridge.reset();
            }
        }

        function test_mixerShortcutKeepsMapInteractive() {
            targets.laneData=mapLanes(); targets.change=null
            const view=mapView("map-master")
            const canvas=child(view,"lane-map-canvas")
            const zoom=canvas.zoom
            tab.focusTarget("master",true,"eq")
            tryVerify(() => tab.settingsVisible && tab.workspace.page==="eq")
            tryVerify(() => view.inspectorOpen && canvas.visible && canvas.enabled && canvas.width > 0)
            compare(view.selectedStep,"map-eq")
            compare(tab.workspace.parent,view.settingsHost)
            keyClick(Qt.Key_Escape)
            tryCompare(tab,"settingsVisible",false)
            compare(laneView(),view)
            compare(canvas.zoom,zoom)
            view.inspectorOpen = true
            tryVerify(() => tab.settingsVisible)
            view.openLane("map-src")
            verify(!tab.settingsVisible)
            compare(targets.change,null)
        }

        function test_targetResetNeedsConfirmation() {
            var reset = child(tab.workspace, "button-reset-target");
            reset.toggled(true);
            compare(fakeApi.calls.filter(function (c) { return c.method === "POST"; }).length, 0);
            reset.toggled(true);
            compare(fakeApi.calls[fakeApi.calls.length - 1].path, "/api/sources/" + stateFixture.sources[0].id + "/processing/reset");
            tab.showOutput("cue");
            reset.toggled(true);
            reset.toggled(true);
            compare(fakeApi.calls[fakeApi.calls.length - 1].path, "/api/outputs/cue/reset");
        }
    }
}
