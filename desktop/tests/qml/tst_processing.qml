import QtQuick
import QtQuick.Controls.Basic
import QtTest
import "../../qml/tabs"
import "../../qml/panels/LanePresentation.js" as LanePresentation

Item {
    id: root
    width: 1800
    height: 900

    // Faux client : enregistre les appels ; GET processing-graph répond avec les chaînes produites par l'API.
    QtObject {
        id: fakeApi
        property string baseUrl: "http://127.0.0.1:3100"
        property var calls: []
        property var overview: ({})
        property bool connected: true
        signal requestFailed(string method, string path, string code, string message)
        signal responseReceived(string method, string path, var body)
        signal eventReceived(string type, var data)
        function newInsertId() { return "2d0b7087-a5e2-4934-9485-176d894f341c"; }
        function put(path, body) { calls.push({ method: "PUT", path: path, body: body }); }
        function patchStage(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function post(path, body) { calls.push({ method: "POST", path: path, body: body }); }
        function patch(path, body) { calls.push({ method: "PATCH", path: path, body: body }); }
        function del(path) { calls.push({ method: "DELETE", path: path }); }
        function getLatest(path) { get(path); }
        function get(path) {
            calls.push({ method: "GET", path: path });
            if (path === "/api/processing/overview") {
                responseReceived("GET", path, overview);
                return;
            }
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
        function readLaneLimits(owner,done) { done({minBands:2,maxBands:6,maxDepth:2,minDestinations:1},"") }
        function insertLaneStep(lane,body,revision,owner,done) { change={lane,body,revision,done} }
        function undoLane(lane,token,revision,owner,done) { change={lane,token,revision,done} }
        function setDestinations(lane,values,revision,owner,done) { change={lane,values,revision,done} }
        function editLaneCut(lane,step,add,hz,revision,owner,done) { change={lane,step,add,hz,revision,done} }
        function createBus(name,width,values,owner,done) { change={name,width,values,done} }
        function removeBus(lane,revision,owner,done) { change={lane,revision,done} }
        function monitorLane(lane,fields,revision,owner,done) { change={lane,fields,revision,done} }
        function editLaneStep(lane,step,fields,revision,owner,done) { change={lane,step,fields,revision,done} }
        function readLanes(owner, done) { done(root.clone(laneData), "") }
        property var spectrumRequests: []
        function setLaneSpectrum(ids, owner, done) {
            spectrumRequests = spectrumRequests.concat([ids])
            done({laneIds:ids, unplaced:[], bandsHz:Array.from({length:31}, (_, i) => 1000 * Math.pow(2, (i - 17) / 3)), rateHz:15}, "")
        }
        function moveStep(lane, step, after, revision, owner, done) {
            ++moveCount
            moveRequest = {lane, step, after, revision, done}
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
        id: overviewDoc
        property var document: ({})
        property string error: ""
        property bool loading: false
        function refresh() { document = JSON.parse(JSON.stringify(fakeApi.overview)) }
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
        overviewResource: overviewDoc
        processingResources: targets
        signalTopology: topology
        id: tab
        anchors.fill: parent
        client: fakeApi
        store: testStore
        curves: testCurves
    }

    function clone(v) { return JSON.parse(JSON.stringify(v)); }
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
            tab.show(stateFixture.sources[0].id);
            waitForPolish(tab); waitForRendering(tab);
            fakeApi.calls = [];
            tab.notice = "";
            tryVerify(function () { return tab.workspace.chain.length > 0; });
        }

        function cleanup() { tab.workspace.page = "input"; }

        function test_laneAllChainsFromMockup() {
            const step = id => ({id,stage:"eq",type:"processing",model:"eq"})
            targets.laneData = [
                {id:"global-a",kind:"source",name:"Source A",revision:1,steps:[step("eq-a")]},
                {id:"global-b",kind:"bus",name:"Bus B",revision:1,steps:[step("eq-b")]}
            ]
            mouseClick(child(tab,"pick-lanes"))
            tryVerify(() => !!child(tab,"lane-view"))
            const view = child(tab,"lane-view")
            tryCompare(view,"allLanes",true)
            tryCompare(view,"inDetail",true)
            compare(view.detailRows.length,2)
            tryVerify(() => !!child(view,"lane-step-eq-a") && child(view,"lane-step-eq-a").visible)
            tryVerify(() => !!child(view,"lane-step-eq-b") && child(view,"lane-step-eq-b").visible)
            mouseClick(child(view,"lane-back"))
            tryVerify(() => child(view,"lanes-overview").visible)
            waitForPolish(view); waitForRendering(view)
            mouseClick(child(view,"open-lane-global-a"))
            tryCompare(view,"focusedLane","global-a")
            compare(view.detailRows.length,1)
            mouseClick(child(view,"lane-show-all"))
            tryCompare(view,"allLanes",true)
            compare(view.detailRows.length,2)
            tab.showLanes=false
        }
        function test_lanePanelsReopenAndKeepSelection() {
            const step = {id:"read-eq",stage:"eq",type:"processing",model:"eq"}
            targets.laneData = [{id:"read-lane",kind:"source",name:"Source A",revision:1,steps:[step]}]
            mouseClick(child(tab, "pick-lanes"))
            const view = child(tab, "lane-view")
            tryVerify(() => view.rows.length === 1)
            view.showOverview()
            verify(child(view,"lanes-overview").visible)
            view.showOverview()
            mouseClick(child(view,"open-lane-read-lane"))
            tryCompare(view,"focusedLane","read-lane")
            compare(view.selectedStep,step.id)
            view.libraryOpen = true
            const library = child(view,"lane-toggle-library")
            const destinations = child(view,"lane-toggle-destinations")
            const list = child(view,"lane-scroll")
            waitForPolish(view)
            const width = list.width
            mouseClick(library)
            tryVerify(() => !view.libraryOpen && list.width > width)
            destinations.forceActiveFocus()
            keyClick(Qt.Key_Space)
            tryCompare(view,"destinationsOpen",false)
            mouseClick(library)
            compare(view.libraryOpen,true)
            mouseClick(destinations)
            compare(view.destinationsOpen,true)
            compare(view.selectedStep,step.id)
            mouseClick(child(view,"lane-back"))
            tryVerify(() => child(view,"lanes-overview").visible)
            compare(view.selectedLane,"read-lane")
            tab.workspace.page = "input"
        }

        function test_laneOverviewZoomAndScroll() {
            const steps = Array.from({length:16}, (_,i) => ({id:"zoom-"+i,stage:"eq",type:"processing",model:"eq"}))
            targets.laneData = [{id:"long", kind:"source", name:"Long",steps,revision:1},
                                {id:"other",kind:"bus",name:"Autre",steps:[],revision:1}]
            mouseClick(child(tab,"pick-lanes"))
            tryVerify(() => !!child(tab,"lane-view"))
            const view = child(tab,"lane-view")
            tryVerify(() => !!child(view,"open-lane-other"))
            view.showOverview()
            mouseClick(child(view,"open-lane-long"))
            tryCompare(view,"focusedLane","long")
            compare(view.detailRows.length,1)
            view.inspectorOpen = true // replié par défaut (audit V-08)
            waitForPolish(view); waitForRendering(view)
            const next = child(view,"lane-next-step")
            verify(next.visible && next.enabled)
            for (let i=1;i<steps.length;i++) {
                mouseClick(next)
                compare(view.selectedStep,steps[i].id)
            }
            verify(view.scrollByLane.long > 0)
            verify(!next.enabled)
            const last = child(view,"lane-step-zoom-15")
            last.forceActiveFocus()
            keyClick(Qt.Key_Left)
            compare(view.selectedStep,"zoom-14")
            keyClick(Qt.Key_Right)
            compare(view.selectedStep,"zoom-15")
            mouseClick(child(view,"lane-back"))
            tryVerify(() => child(view,"lanes-overview").visible)
            waitForPolish(view); waitForRendering(view)
            view.showOverview()
            mouseClick(child(view,"open-lane-long"))
            tryCompare(view,"focusedLane","long")
            compare(view.selectedStep,"zoom-15")
            tab.showLanes=false
        }

        function test_laneDragKeyboardRefusalAndUndo() {
            const steps = ["input","smoothing","inputCompressor","eq","mix"].map((stage, i) =>
                ({id:"s" + i, stage, type:"processing", model:stage}))
            const initial = {id:"l1", sourceId:stateFixture.sources[0].id, kind:"source", name:"Source A",
                revision:10, steps, moveTargets:{s1:["s0","s2","s3"],s2:["s0","s1","s3"]}}
            targets.laneData = [initial]
            targets.moveRequest = null
            mouseClick(child(tab, "pick-lanes"))
            const view = findChild(tab, "lane-view")
            tryVerify(() => view && view.editable && view.lanes.length === 1)
            view.showOverview()
            mouseClick(child(view,"open-lane-l1"))
            view.inspectorOpen=false
            tryVerify(() => !!findChild(view, "lane-step-s4"))
            const a = findChild(view, "lane-step-s1"), b = findChild(view, "lane-step-s3")
            waitForPolish(view)
            waitForRendering(view)
            const terminal = findChild(view, "lane-step-s4")
            const previousCount = targets.moveCount
            const invalid = a.mapFromItem(terminal, terminal.width / 2, terminal.height / 2).x - a.width / 2
            mouseDrag(a, a.width / 2, a.height / 2, invalid, 0)
            compare(targets.moveCount, previousCount)
            const dx = a.mapFromItem(b, b.width / 2, b.height / 2).x - a.width / 2
            mouseDrag(a, a.width / 2, a.height / 2, dx, 0)
            tryVerify(() => targets.moveRequest !== null)
            compare(targets.moveCount, previousCount + 1)
            compare(targets.moveRequest.after, "s3")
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
            compare(view.lanes[0].steps[1].id, "s2")
            mouseClick(findChild(view, "lane-undo"))
            compare(targets.moveRequest.after, "s0")
            compare(targets.moveRequest.revision, 11)
            const restored = Object.assign({}, initial, {revision:12})
            targets.laneData = [restored]
            targets.moveRequest.done({lane:restored, inverse:{after:"s2"}}, "")
            compare(view.lanes[0].steps[1].id, "s1")
            verify(!findChild(view, "lane-undo").enabled)
            findChild(view, "lane-step-s1").forceActiveFocus()
            keyClick(Qt.Key_Right, Qt.AltModifier)
            fakeApi.connected = false
            targets.moveRequest.done({lane:initial, inverse:{after:"s2"}}, "")
            compare(view.lanes.length, 0)
            fakeApi.connected = true
            tab.showLanes = false
        }

        function test_splitterCutSeparators_data() {
            return [
                {tag:"commas",text:"180, 3200",valid:true},
                {tag:"spaces",text:"180 3200",valid:true},
                {tag:"semicolons",text:"180;3200",valid:true},
                {tag:"unordered",text:"3200,180",valid:false},
                {tag:"missing",text:"180,,3200",valid:false},
                {tag:"unfinished",text:"180,",valid:false}
            ]
        }
        function test_splitterCutSeparators(data) {
            targets.laneData = [{id:"cuts-bus",kind:"bus",name:"Bus",width:2,revision:1,steps:[],
                library:[{type:"splitter",label:"Répartiteur",after:[null]}]}]
            mouseClick(child(tab,"pick-lanes"))
            tryVerify(() => !!child(tab,"lane-view"))
            const view = child(tab,"lane-view")
            tryVerify(() => view.editable && view.rows.length === 1)
            view.libraryOpen = true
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
                compare(targets.change.body.cuts,[180,3200])
                compare(targets.change.body.bands,3)
            }
            tab.showLanes=false
        }
        function test_laneInsertionCutsAndConfirmedUndo() {
            const offers=[{type:"splitter",label:"Répartiteur",after:[null]},
                          {type:"processing",stage:"eq",label:"Égaliseur",after:[null]},
                          {type:"processing",stage:"eq",variantId:"eq-copy",label:"Égaliseur personnel",after:[null]},
                          {type:"selector",label:"Sélecteur A/B",after:["sum"],pointsAfter:{sum:["entry"]}}]
            const lane={id:"bus",kind:"bus",width:2,name:"Bus A",revision:4,steps:[],library:offers,canSolo:true}
            targets.laneData=[lane]; targets.change=null
            mouseClick(child(tab,"pick-lanes"))
            try {
                const view=child(tab,"lane-view")
                tryVerify(()=>view.editable && view.rows.length===1)
                waitForPolish(view); waitForRendering(view)
                view.showOverview()
                mouseClick(child(view,"open-lane-bus"))
                view.libraryOpen=true
                view.inspectorOpen=false
                tryVerify(()=>!!child(view,"lane-library-eq") && !!child(view,"lane-empty-bus"))
                const tile=child(view,"lane-library-eq"), empty=child(view,"lane-empty-bus")
                const p=tile.mapFromItem(empty,empty.width/2,empty.height/2)
                mouseDrag(tile,tile.width/2,tile.height/2,p.x-tile.width/2,p.y-tile.height/2)
                tryVerify(()=>!!targets.change)
                compare(targets.change.body,{type:"processing",stage:"eq"})
                verify(child(view,"lane-insertion-bus").visible)
                compare(view.rows[0].steps.length,0)
                verify(!("after" in targets.change.body))
                targets.change.done(null,"Refus du moteur")
                compare(view.rows[0].steps.length,0); compare(view.message,"Refus du moteur")
                verify(child(view,"lane-insertion-bus").visible)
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
                compare(child(tab,"lanes-overview").count,1)
                verify(!child(view,"lane-insertion-bus").visible)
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
            } finally { tab.showLanes=false }
        }

        // Colonne Spectre : couloirs affichés envoyés au moteur, plage et couleur de bande, hachure d'un couloir muet.
        function test_laneSpectrumColumn() {
            const split={id:"split",type:"splitter",bands:[{laneId:"sp-low",fromHz:0,toHz:180},{laneId:"sp-high",fromHz:180,toHz:20000}]}
            const lane={id:"sp-bus",kind:"bus",width:2,name:"Bus S",revision:1,steps:[split,{id:"sum",type:"sum",splitterId:"split"}],destinations:[]}
            const band=(id,mute)=>({id,kind:"band",splitterId:"split",name:id,revision:1,width:2,steps:[],destinations:[],mute})
            targets.laneData=[lane,band("sp-low",false),band("sp-high",true)]
            targets.spectrumRequests=[]
            mouseClick(child(tab,"pick-lanes"))
            try {
                const view=child(tab,"lane-view")
                tryVerify(()=>view.editable && view.lanes.length===3)
                view.showOverview()
                mouseClick(child(view,"open-lane-sp-bus"))
                view.inspectorOpen=false
                tryVerify(()=>view.inDetail)
                compare(targets.spectrumRequests.length,0)
                const toggle=child(view,"lane-toggle-spectrum")
                mouseClick(toggle)
                tryVerify(()=>targets.spectrumRequests.length===1)
                compare(targets.spectrumRequests[0],["sp-bus","sp-low","sp-high"])
                compare(view.spectrumBandsHz.length,31)
                tryVerify(()=>!!child(view,"lane-spectrum-sp-low") && child(view,"lane-spectrum-sp-low").visible)
                const top=child(view,"lane-spectrum-sp-bus"), low=child(view,"lane-spectrum-sp-low"), high=child(view,"lane-spectrum-sp-high")
                compare(low.range,{fromHz:0,toHz:180})
                compare(top.range,null)
                verify(String(low.barColor)!==String(top.barColor) && String(low.barColor)!==String(high.barColor))
                verify(high.muted && !low.muted && !top.muted)
                verify(!low.measured)
                fakeApi.eventReceived("laneSpectrum",{laneId:"sp-low",bands:Array(31).fill(-30)})
                fakeApi.eventReceived("laneSpectrum",{laneId:"sp-high",bands:"invalide"})
                verify(low.measured)
                compare(low.bandsHz.length,31)
                verify(!high.measured)
                mouseClick(toggle)
                tryVerify(()=>targets.spectrumRequests.length===2)
                compare(targets.spectrumRequests[1],[])
                compare(Object.keys(view.spectra).length,0)
                fakeApi.eventReceived("laneSpectrum",{laneId:"sp-low",bands:Array(31).fill(-30)})
                compare(Object.keys(view.spectra).length,0)
                verify(!low.visible)
            } finally { tab.showLanes=false }
        }

        // Maquette 02-couloirs : en-tête, deux réglages clés, pied Actif / Contourner / Fiche ; aucun SynthDef affiché (G-05).
        function test_laneCardsStateSettingsAndSheet() {
            const lane={id:"card-lane",kind:"source",sourceId:stateFixture.sources[0].id,name:"Source A",width:2,revision:2,
                steps:[{id:"c1",type:"processing",stage:"eq",model:"mx_eq_2",bypass:false,canBypass:true,settings:{low:0.75,mid:0.5,high:0.5,rangeDb:12}},
                       {id:"c2",type:"processing",stage:"smoothing",model:"mx_smooth_2",bypass:true,canBypass:true,settings:{amount:0.5,controlLag:0.1}}]}
            targets.laneData=[lane]; targets.change=null
            mouseClick(child(tab,"pick-lanes"))
            try {
                const view=child(tab,"lane-view")
                tryVerify(()=>view.editable && view.rows.length===1)
                waitForPolish(view); waitForRendering(view)
                view.showOverview()
                mouseClick(child(view,"open-lane-card-lane"))
                tryVerify(()=>!!child(view,"lane-step-c2"))
                verify(!view.inspectorOpen)
                const eq=child(view,"lane-step-c1"), smooth=child(view,"lane-step-c2")
                compare(eq.rows.map(r=>r[0]),["Grave","Médium"])
                verify(eq.rows[0][1].endsWith("dB"))
                compare(eq.synthDef,"mx_eq_2")
                function texts(item) {
                    let all = item.visible && typeof item.text === "string" ? [item.text] : []
                    for (let i=0;i<item.children.length;++i) all = all.concat(texts(item.children[i]))
                    return all
                }
                verify(!texts(view).some(t=>t.includes("mx_")))
                verify(smooth.contentItem.opacity < 1)
                verify(child(view,"lane-state-c2").text.includes("Inactif"))
                waitForPolish(view); waitForRendering(view)
                mouseClick(child(view,"lane-card-bypass-c2"))
                compare(targets.change.step,"c2"); compare(targets.change.fields,{bypass:false}); compare(targets.change.revision,2)
                targets.change.done(null,"Refus")
                mouseClick(child(view,"lane-step-c1"))
                verify(view.inspectorOpen)
                mouseClick(child(view,"lane-card-sheet-c1"))
                tryCompare(tab.workspace,"pickedStage","eq")
            } finally { tab.showLanes=false }
        }

        function test_laneCopyMasterToCue() {
            targets.laneData=[{id:"cue-lane",kind:"output",outputId:"cue",name:"Cue",width:2,steps:[],revision:3}]
            mouseClick(child(tab,"pick-lanes"))
            try {
                tryVerify(() => !!child(tab,"open-lane-cue-lane"))
                const view=child(tab,"lane-view")
                waitForPolish(view); waitForRendering(view)
                view.showOverview()
                mouseClick(child(view,"open-lane-cue-lane"))
                tryCompare(child(tab,"lane-view"),"focusedLane","cue-lane")
                tryVerify(() => !!child(tab,"lane-copy-master-cue-lane"))
                const button=child(tab,"lane-copy-master-cue-lane")
                verify(button.visible && button.enabled)
                waitForPolish(view); waitForRendering(view)
                mouseClick(child(view,"lane-copy-master-cue-lane"))
                compare(fakeApi.calls[fakeApi.calls.length-1]?.path,"/api/outputs/cue/copy-master")
            } finally { tab.showLanes=false }
        }

        function test_busDeletionCanRestoreTheAbsentIdentity() {
            const bus={id:"stable-bus",kind:"bus",name:"Aux",width:4,revision:7,steps:[],canRemove:true}
            targets.laneData=[bus]
            mouseClick(child(tab,"pick-lanes"))
            try {
                const view=child(tab,"lane-view")
                tryVerify(()=>view.rows.length===1)
                view.mutate(view.rows[0],bus.id,"Retrait",done=>targets.removeBus(bus.id,bus.revision,view,done),"removedBus",false)
                targets.laneData=[]
                targets.change.done({lane:bus,inverse:{token:"restore-bus",revision:8}},"")
                compare(view.rows.length,0); verify(view.undo)
                view.reverse()
                compare(targets.change.lane,"stable-bus"); compare(targets.change.token,"restore-bus"); compare(targets.change.revision,8)
                targets.laneData=[Object.assign({},bus,{revision:9})]
                targets.change.done({lane:targets.laneData[0]},"")
                compare(view.rows[0].lane.id,bus.id); verify(!view.undo)
            } finally { tab.showLanes=false }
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
            compare(map,[{from:2,to:1},{from:1,to:2}]); compare(LanePresentation.formatPairs(map),"2→1, 1→2")
            for (const bad of ["","2→3","0→1","1→1, 1→1","3→1"]) compare(LanePresentation.parsePairs(bad,2,2),null)
            compare(LanePresentation.destination({kind:"lane",laneId:"a",width:6,allowed:true,levelDb:-3,mute:true,channelMap:map}),
                {kind:"lane",laneId:"a",levelDb:-3,mute:true,channelMap:map})
        }

        function test_graphBusFromInspectorAndProcessingIndicators() {
            const snapshot = clone(topologyFixture)
            const active = snapshot.nodes.find(n=>n.id === "mixxx/1")
            const bypassed = snapshot.nodes.find(n=>n.id === "mixxx/2")
            active.hints.processingActive = true
            bypassed.hints.processingActive = false
            topology.snapshot = snapshot
            mouseClick(child(tab, "pick-signal-graph"))
            try {
                const graph = child(tab, "signal-graph-view")
                graph.pick(active.id)
                const map = child(graph, "graph-map-pane")
                verify(child(map, "route-active-" + active.id).visible)
                verify(!child(map, "route-active-" + bypassed.id).visible)
                verify(child(map, "route-port-" + bypassed.id).opacity < child(map, "route-port-" + active.id).opacity)
                const inspector = child(graph, "graph-inspector-pane")
                const bus = inspector.sections[0].rows[0].id
                child(inspector, "graph-Bus lus-" + bus).clicked()
                compare(graph.selectedId, bus)
                verify(child(map, "route-bus-" + bus).highlighted)
                verify(map.paths.accent.length > 0)
                verify(map.endpoints.has(active.id))
            } finally { tab.showSignalGraph = false }
        }

        function test_graphVstLinkKeepsStageAndRequestsDedicatedView() {
            const snapshot = clone(topologyFixture)
            const selected = snapshot.nodes.find(n => n.id === "mixxx/1")
            selected.hints.settingsLink = {scope:"insert",target:"src-1",stage:"vst",instanceId:"delay-one"}
            topology.snapshot = snapshot
            let destination = null
            function receive(source, instance) { destination = [source, instance] }
            tab.insertRequested.connect(receive)
            try {
                mouseClick(child(tab, "pick-signal-graph"))
                const graph = child(tab,"signal-graph-view")
                graph.pick(selected.id)
                const stage = tab.workspace.page
                child(tab,"graph-settings-" + selected.id).clicked()
                compare(destination, ["src-1","delay-one"])
                compare(tab.workspace.page, stage)
            } finally { tab.insertRequested.disconnect(receive); tab.showSignalGraph = false }
        }

        function test_serverTreePreservesParentAndOrder() {
            const snapshot = clone(topologyFixture)
            const selected = snapshot.nodes.find(n => n.id === "mixxx/1")
            const source = stateFixture.sources.find(s => s.width === 2)
            selected.synthDef = "mx_in_2"
            selected.hints.sheets = [{scope:"source",target:source.id,stage:"input"}]
            topology.snapshot = snapshot
            const reads = topology.reads
            mouseClick(child(tab, "pick-signal-graph"))
            const graph = child(tab, "signal-graph-view"), inspector = child(tab,"graph-inspector-pane")
            tryCompare(topology,"reads",reads + 1)
            waitForPolish(graph)
            waitForRendering(graph)
            tryCompare(graph,"drawerOpen",true)
            const tree = child(tab,"graph-tree-pane")
            compare(tree.rows.filter(r=>r.entry.item.parent === "mixxx").map(r=>r.entry.item.id).join(","),snapshot.groups.find(g=>g.id === "mixxx").children.join(","))
            const beforeFold = tree.rows.filter(row => row.entry.item.parent === "mixxx")
            verify(beforeFold.every(row => row.branches.length === 4))
            verify(beforeFold[0].branches[3])
            const buses = graph.modelIndex.busesByGroup.get("mixxx")
            const last = tree.rows.find(row => row.entry.item.id === buses[buses.length - 1])
            verify(last && !last.branches[3])
            graph.fold("mixxx")
            verify(!tree.rows.some(row => row.entry.item.id === selected.id))
            graph.fold("mixxx")
            tree.reveal(selected.id)
            tryVerify(() => !!findChild(tree,"sc-tree-node-" + selected.id))
            waitForRendering(tree)
            tree.reveal(selected.id)
            waitForRendering(tree)
            const clicked = findChild(tree,"sc-tree-node-" + selected.id)
            mouseClick(clicked)
            compare(inspector.selectedId,selected.id)
            verify(clicked.chosen)
            compare(clicked.Accessible.selected, true)
            const parentIndex = tree.rows.findIndex(row => row.entry.item.id === selected.parent)
            tryVerify(() => {
                const parentRow = tree.itemAtIndex(parentIndex)
                return parentRow && parentRow.mapToItem(tree,0,0).y >= -1
                    && clicked.mapToItem(tree,0,clicked.height).y <= tree.height + 1
            })
            compare(graph.trail.map(e=>e.item.id).join("/"),"root/session/sources/mixxx/mixxx/1")
            mouseClick(child(tab,"graph-drawer-toggle"))
            for (const link of selected.hints.sheets) verify(!!child(inspector,"graph-sheet-" + link.stage))
            const graphPath = "/api/synthdefs/mx_in_2/graph"
            verify(!fakeApi.calls.some(call=>call.path === graphPath))
            child(inspector,"graph-sheet-input").clicked()
            tryVerify(()=>fakeApi.calls.some(call=>call.method === "GET" && call.path === graphPath))
            const sheet = child(inspector,"toggle-dsp-implementation")
            tryVerify(()=>sheet.popup && sheet.popup.visible)
            sheet.popup.close()
            tryVerify(()=>!sheet.popup.visible)
            waitForRendering(graph)
            mouseClick(child(graph,"graph-crumb-mixxx"))
            compare(inspector.selectedId,"mixxx")
            graph.fold("mixxx")
            verify(graph.folded["mixxx"])
            compare(topology.reads,reads + 1)
            mouseClick(child(tab,"signal-graph-back"))
        }
        function test_graphPanesResizeDetachAndKeepSharedSelection() {
            topology.snapshot = topologyFixture
            mouseClick(child(tab, "pick-signal-graph"))
            const graph = child(tab, "signal-graph-view")
            const split = child(graph, "graph-split")
            const tree = child(graph, "graph-tree-panel"), inspector = child(graph, "graph-inspector-panel")
            const treeView = child(tree, "graph-tree-pane"), inspectorView = child(inspector, "graph-inspector-pane")
            graph.pick("mixxx/1")
            waitForPolish(split)
            for (const pane of [tree, inspector]) {
                const before = pane.width, left = pane === tree
                const edge = pane.mapToItem(split, left ? pane.width : 0, pane.height / 2)
                mouseDrag(split, edge.x + (left ? 4 : -4), edge.y, left ? 40 : -40, 0)
                tryVerify(() => pane.width > before + 20)
            }
            mouseClick(child(tree, "detachButton"))
            tryVerify(() => tree.fenetreFlottante.visible && inspector.visible)
            mouseClick(child(inspector, "detachButton"))
            tryVerify(() => inspector.fenetreFlottante.visible && tree.fenetreFlottante.visible)
            compare(treeView.Window.window, tree.fenetreFlottante)
            compare(inspectorView.Window.window, inspector.fenetreFlottante)
            tryVerify(() => inspectorView.width > inspector.fenetreFlottante.width * 0.9 && treeView.width > tree.fenetreFlottante.width * 0.9)
            const treeWidth = treeView.width, inspectorWidth = inspectorView.width
            tree.fenetreFlottante.width += 75
            tryVerify(() => treeView.width >= treeWidth + 70)
            compare(inspectorView.width, inspectorWidth)
            treeView.picked("audio/264/2")
            tryCompare(inspectorView, "selectedId", "audio/264/2")
            mouseClick(child(graph, "signal-graph-back"))
            tryVerify(() => !tab.showSignalGraph && tree.fenetreFlottante.visible && inspector.fenetreFlottante.visible)
            mouseClick(child(tab, "pick-signal-graph"))
            compare(child(tab, "signal-graph-view"), graph)
            tree.fenetreFlottante.close()
            tryVerify(() => tree.visible && !tree.fenetreFlottante.visible && inspector.fenetreFlottante.visible)
            inspector.fenetreFlottante.close()
            tryVerify(() => inspector.visible && inspectorView.Window.window === graph.Window.window)
            compare(graph.selectedId, "audio/264/2")
            mouseClick(child(inspector, "detachButton"))
            mouseClick(child(graph, "signal-graph-back"))
            inspector.fenetreFlottante.close()
            tryVerify(() => !child(tab, "signal-graph-view"))
            mouseClick(child(tab, "pick-signal-graph"))
            const reopened = child(tab, "signal-graph-view")
            tryCompare(reopened, "selectedId", "audio/264/2")
            mouseClick(child(reopened, "signal-graph-back"))
            compare(puts().length + patches().length, 0)
        }
        function test_processingRailAndSheetResize() {
            const rail = child(tab, "processing-target-rail"), split = child(tab, "processing-target-split")
            const original = rail.width
            let edge = rail.mapToItem(split, rail.width + 4, rail.height / 2)
            mouseDrag(split, edge.x, edge.y, 36, 0)
            tryVerify(() => rail.width > original + 20)
            tab.workspace.page = "eq"
            const origin = child(page(),"toggle-dsp-implementation")
            tab.workspace.openSheet({origin, sheet:origin.sheet})
            const editor = child(tab, "processing-editor-split"), sheet = child(tab, "processing-sheet")
            waitForRendering(sheet)
            const before = sheet.width
            edge = sheet.mapToItem(editor, -4, sheet.height / 2)
            mouseDrag(editor, edge.x, edge.y, -40, 0)
            tryVerify(() => sheet.width > before + 20)
            compare(tab.workspace.page, "eq")
            compare(puts().length + patches().length, 0)
            tab.workspace.closeSheet()
            rail.SplitView.preferredWidth = original
        }

        function test_graphSidePanelsReserveSpaceAndMapPans() {
            topology.snapshot = topologyFixture
            mouseClick(child(tab, "pick-signal-graph"))
            const graph = child(tab, "signal-graph-view"), map = child(graph,"graph-map-pane")
            const treeToggle = child(graph,"graph-drawer-toggle"), inspectorToggle = child(graph,"graph-inspector-toggle")
            const oldWidth = root.width
            root.width = 1000
            graph.drawerOpen = false
            graph.inspectorOpen = true
            try {
                waitForRendering(graph)
                const withInspector = map.width
                mouseClick(inspectorToggle)
                tryVerify(() => map.width > withInspector)
                const fullWidth = map.width, left = map.mapToItem(graph,0,0).x
                mouseClick(treeToggle)
                const tree = child(graph,"graph-tree-pane")
                tryVerify(() => map.width < fullWidth && map.mapToItem(graph,0,0).x > left)
                verify(tree.mapToItem(graph,tree.width,0).x <= map.mapToItem(graph,0,0).x)
                mouseClick(inspectorToggle)
                const inspector = child(graph,"graph-inspector-pane")
                tryVerify(() => map.mapToItem(graph,map.width,0).x <= inspector.mapToItem(graph,0,0).x)
                graph.detailLevel = 2
                waitForRendering(graph)
                verify(map.contentWidth > map.width)
                map.contentX = 0
                const selection = graph.selectedId
                mouseDrag(map, map.width / 2, map.height / 2, -100, 0, Qt.MiddleButton)
                tryVerify(() => map.contentX > 0)
                compare(graph.selectedId, selection)
                map.cancelFlick()
                const offset = map.contentX
                const geometry = () => JSON.stringify(map.diagram.tiles.map(t => [t.id,t.x,t.y,t.w,t.h]))
                const tiles = geometry(), rails = JSON.stringify(map.paths)
                verify(map.diagram.tiles.length > 0 && map.diagram.strokes.length > 0)
                for (let i = 0; i < 5; ++i) {
                    const snapshot = clone(topology.snapshot)
                    snapshot.capturedAt = new Date(Date.UTC(2026,11,5,12,0,i)).toISOString()
                    topology.snapshot = snapshot
                    waitForPolish(graph)
                    compare(graph.selectedId, selection)
                    compare(map.contentX, offset)
                    compare(geometry(), tiles)
                    compare(JSON.stringify(map.paths), rails)
                }
            } finally {
                graph.drawerOpen = false
                graph.inspectorOpen = true
                root.width = oldWidth
                tab.showSignalGraph = false
            }
        }
        function test_graphMoveRequiresPreviewAndConfirmation() {
            topology.snapshot = Object.assign({},topologyFixture,{moveSupported:true})
            topology.status = "running"; topology.moves = []
            tab.showSignalGraph = true
            const graph = child(tab,"signal-graph-view"), move = child(graph,"graph-move-panel")
            tryVerify(() => graph.canMoveBlocks)
            const block = "mixxx/1", anchor = "mixxx/2"
            const target = {kind:"future-kind",anchor,label:"Après le filtre"}
            const inverse = {block,target:{kind:"before",anchor,label:"Ordre initial"}}
            const preview = {order:[anchor,block],consequences:[{code:"futur",severity:"warning",text:"Avertissement du moteur"}],inverse}
            try {
                graph.pick(block)
                compare(topology.moves.length,0)
                const request = () => topology.moves[topology.moves.length-1]
                keyClick(Qt.Key_Right,Qt.ControlModifier | Qt.ShiftModifier)
                tryVerify(() => request()?.step === "targets")
                request().done({targets:[target]},"","")
                compare(request().step,"preview"); compare(request().fields.target,target)
                request().done(preview,"",""); compare(move.warnings,1)
                keyClick(Qt.Key_Return); tryCompare(move,"phase","confirm")
                compare(topology.moves.length,2)
                keyClick(Qt.Key_Return)
                compare(request().step,"apply"); compare(move.phase,"pending")
                compare(graph.snapshot.revision,topologyFixture.revision)
                topology.snapshot = Object.assign({},topology.snapshot,{revision:"suivante"})
                request().done({topology:topology.snapshot,inverse},"","")
                compare(move.phase,"done"); move.undo()
                compare(request().fields.target,inverse.target); compare(request().fields.revision,"suivante")
                request().done(preview,"",""); compare(move.phase,"confirm")
                keyClick(Qt.Key_Escape); compare(move.phase,"")
                move.begin(block,1); request().done({targets:[target]},"","")
                request().done({consequences:[{severity:"blocking",text:"Bloqué"}]},"","")
                move.confirm(); compare(move.phase,"")
                move.begin(block,1); const late = request()
                fakeApi.connected = false; late.done({targets:[target]},"",""); compare(move.phase,"")
                fakeApi.connected = true
                move.begin(block,1); const reads = topology.reads
                request().done({},"Conflit","LANE_CHANGED"); compare(move.phase,"error"); compare(topology.reads,reads+1)
                move.clear()
                const source = child(graph,"route-port-"+block), destination = child(graph,"route-port-"+anchor)
                graph.pick(block); waitForPolish(graph)
                mouseMove(source,source.width-2,source.height/2)
                const handle = child(source,"graph-move-handle-"+block)
                tryCompare(handle,"visible",true)
                mousePress(handle,handle.width/2,handle.height/2)
                compare(request().step,"targets")
                request().done({targets:[{kind:"after",anchor,label:"Après"}]},"","")
                mouseMove(destination,destination.width-2,destination.height/2)
                tryVerify(() => request().step === "preview")
                request().done(preview,"","")
                mouseRelease(destination,destination.width-2,destination.height/2)
                tryCompare(move,"phase","confirm"); compare(request().step,"preview")
            } finally { fakeApi.connected = true; tab.showSignalGraph = false; topology.snapshot = topologyFixture }
        }
        function test_signalGraphReadOnlyAndFailure() {
            topology.snapshot = topologyFixture
            topology.status = "running"
            const previousReads = topology.reads, beforeSource = tab.sourceId, beforePage = tab.workspace.page
            mouseClick(child(tab,"pick-signal-graph"))
            const graph = child(tab,"signal-graph-view")
            tryCompare(topology,"reads",previousReads + 1)
            graph.pick("mixxx/1")
            const published = child(tab,"graph-inspector-pane")
            compare(child(published,"graph-section-Bus lus").text,"Bus lus")
            compare(child(published,"graph-section-Bus écrits").text,"Bus écrits")
            compare(published.sections[0].rows[0].label,"Bus 274–281 · 8 canaux")
            graph.pick("audio/264/2")
            verify(published.sections[0].rows.some(row => row.label.includes("mixxx")))
            compare(published.sections[0].rows[0].label,"1. vlc")
            verify(published.sections[0].rows[0].detail.includes("Groupe #1028 · rang 6/6"))
            compare(published.sections[1].rows[0].label,"1. Master")
            const masterNode = topologyFixture.nodes.find(n=>n.id === "outputs/0")
            verify(published.sections[1].rows[0].detail.includes("écrit " + masterNode.writes[0].first + "–"))
            compare(published.busSummary,"Stéréo · 4 écrivains · 1 lecteur")
            compare(published.settingsLinks.length,0)
            const withLink = clone(topologyFixture), settingsLink = {scope:"output",target:"master",stage:"eq"}
            withLink.nodes.find(n=>n.id === masterNode.id).hints.settingsLink = settingsLink
            topology.snapshot = withLink
            compare(published.settingsLinks.length,1)
            compare(published.settingsLinks[0].link,settingsLink)
            verify(!!child(published,"graph-settings-outputs/0"))
            graph.pick("mixxx/1")
            mouseClick(child(tab,"graph-level-0"))
            compare(graph.detailLevel,0)
            tryCompare(child(tab,"graph-legend"),"passages",0)
            mouseClick(child(tab,"graph-level-2"))
            verify(graph.circuitsActive)
            mouseClick(child(tab,"route-active-circuits"))
            verify(!graph.circuitsActive)
            mouseClick(child(tab,"route-active-circuits"))
            verify(graph.circuitsActive)
            verify(!graph.canMoveBlocks)
            const reboot = clone(topology.snapshot)
            reboot.revision = "suivante"
            reboot.nodes.find(n=>n.id === graph.selectedId).nodeId = 9876
            topology.snapshot = reboot
            compare(graph.selectedId,"mixxx/1")
            tryVerify(()=>child(tab,"graph-crumb-mixxx/1").text.includes("9876"))
            fakeApi.connected = false
            tryVerify(()=>graph.statusLabel.includes("Déconnecté") && graph.statusLabel.includes("dernier relevé"))
            compare(graph.selectedId,"mixxx/1")
            fakeApi.connected = true
            topology.status = "stale"
            tryVerify(()=>graph.statusLabel.includes("ancien"))
            topology.status = "running"
            const oldWidth = root.width
            root.width = 355
            try {
                const list = child(graph,"graph-bus-list"), inspector = child(graph,"graph-inspector-pane")
                tryCompare(graph,"compact",true)
                waitForRendering(graph)
                tryVerify(()=>child(graph,"graph-map-pane").visible && !list.visible)
                mouseClick(child(graph,"graph-compact-bus-list"))
                tryVerify(()=>list.visible && list.count === reboot.buses.length)
                compare(list.model.map(b=>b.first).join(","),reboot.buses.map(b=>b.first).sort((a,b)=>a-b).join(","))
                verify(inspector.mapToItem(graph,0,0).y >= list.mapToItem(graph,0,list.height).y)
                mouseClick(findChild(list,"graph-bus-audio/0/2"))
                compare(inspector.selectedId,"audio/0/2")
            } finally { root.width = oldWidth }
            const n = topology.reads
            mouseClick(child(tab,"signal-graph-refresh"))
            compare(topology.reads,n+1)
            mouseClick(child(tab,"signal-graph-back"))
            compare(tab.sourceId,beforeSource)
            compare(tab.workspace.page,beforePage)
            verify(fakeApi.calls.every(c=>c.method === "GET"))
        }

        function test_overviewShowsConfirmedFilterStateAndOpensMaster() {
            var state = clone(stateFixture);
            state.outputs.master.sideHpf.enabled = true;
            state.outputs.cue.sideHpf.enabled = false;
            testBridge.applyState(state);
            var master = clone(graphsFixture.outputs.master);
            var cue = clone(graphsFixture.outputs.cue);
            master.find(function (stage) { return stage.stage === "sideHpf"; }).enabled = true;
            cue.find(function (stage) { return stage.stage === "sideHpf"; }).enabled = false;
            fakeApi.overview = { engineStatus: "running", targets: [
                { scope: "output", id: "master", label: "Master", firstChannel: 1, width: 2, stages: master },
                { scope: "output", id: "cue", label: "Cue", firstChannel: 3, width: 2, stages: cue }
            ] };
            mouseClick(child(tab, "pick-overview"));
            tryVerify(function () { return child(tab, "overview-master-sideHpf") !== null; });
            verify(child(tab, "overview-master-sideHpf").text.indexOf("Actif") >= 0);
            verify(child(tab, "overview-cue-sideHpf").text.indexOf("Inactif") >= 0);
            master.find(function (stage) { return stage.stage === "sideHpf"; }).enabled = false;
            state.outputs.master.sideHpf.enabled = false;
            testBridge.applyState(state);
            fakeApi.eventReceived("stateChanged", state);
            tryVerify(function () { return child(tab, "overview-master-sideHpf").text.indexOf("Inactif") >= 0; });
            mouseClick(child(tab, "overview-master-sideHpf"));
            compare(tab.output, "master");
            compare(tab.workspace.page, "sideHpf");
            // Lot 5 (V-18) : l'état de l'étape est l'interrupteur unique de l'en-tête de page.
            var toggle = child(page(), "stage-activation");
            compare(toggle.checked, false);
            compare(toggle.stateText, "Inactif");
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
                verify(child(tab.workspace,"block-"+card.stage) !== null);
                stages.push(card.stage, ...(card.members || []).map(member => member.stage))
            }
            compare(stages, chain.map(entry => entry.stage));
            compare(tab.workspace.page, "input", "première page = premier étage");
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

        function test_eqHpAndLpShareEditor() {
            waitForRendering(tab.workspace);
            waitForPolish(tab.workspace);
            mouseClick(child(tab.workspace, "block-eq"));
            const editor = page();
            tab.workspace.pick("lp");
            compare(page(), editor);
            compare(tab.workspace.page, "eq");
            tab.workspace.pick("hp");
            compare(tab.workspace.page, "eq");
            verify(child(page(), "graph-eq") !== null, "graphe à côté des réglages");
            verify(child(page(), "panel-hp") !== null);
            verify(child(page(), "panel-lp") !== null);
            const graph = child(editor, "graph-eq");
            const ws = tab.workspace;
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

        function test_filterGroupsUseSectionLabels() {
            tab.workspace.pick("hp");
            var hp = child(page(), "panel-hp");
            var lp = child(page(), "panel-lp");
            // Page d'étape : groupes en SectionLabel (lot 3), sans bouton de repli.
            verify(!child(hp, "toggle-stage-controls").visible);
            verify(hp.control("freq").visible);
            verify(lp.control("freq").visible);
            verify(child(page(), "graph-eq").visible);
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
            var filters = child(page(), "graph-eq");
            tryVerify(() => filters.series.some(function (line) { return line.key === "hpDb"; }));
            state.sources[0].variants = { hp: { id: "variant-test", name: "Filtre personnel",
                                               formula: "in * 0.5", formulaModified: true } };
            testBridge.applyState(state);
            tryVerify(() => filters.series.length > 0 && !filters.series.some(function (line) { return line.key === "hpDb" || (line.key === "db" && line.points.length); }));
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
            mouseClick(button);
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

            tab.showOverview = true;
            tryCompare(loader, "item", null);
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
                verify(control.editor && control.editor.checked)
                control.editor.toggled(false)
                const change=patches()[patches().length-1]
                compare(change.path,output ? "/api/outputs/master/eq" : "/api/sources/"+stateFixture.sources[0].id+"/processing/eq")
                compare(change.body,{bypass:true})
                verify(control.editor.checked)
            }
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
            compare(picker.count, 3);
            picker.activated(2);
            compare(patches().length, 1);
            compare(patches()[0].body, {band1Notch: false, band1BandPass: true});
            compare(picker.currentIndex, 1);
            eq.band1Notch = false;
            eq.band1BandPass = true;
            testBridge.applyState(state);
            compare(picker.currentText, "Passe-bande (BPF)");
            verify(!!panel.control("band1Freq") && !!panel.control("band1Bandwidth"));
            compare(panel.control("band1Gain"), null);
            verify(child(page(), "eq-bandpass-description").visible);
            picker.activated(0);
            compare(patches()[1].body, {band1Notch: false, band1BandPass: false});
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
            tab.workspace.pick("hp");
            var lp = child(page(), "panel-lp");
            var graph = child(page(), "graph-eq");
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
            var filters = child(page(), "graph-eq");
            var chain = child(tab.workspace, "graph-chain-response");
            tryVerify(() => filters.series.some(line => line.key === "hpDb") && filters.series.some(line => line.key === "lpDb"));
            tryVerify(() => chain.series.length > 0);

            source.processing.hp.model = "Unknown4";
            testBridge.applyState(state);
            tryVerify(() => !filters.series.some(line => line.key === "hpDb"));
            tryVerify(() => filters.series.some(line => line.key === "lpDb"));
            verify(child(page(), "filters-response-notice").text.indexOf("Unknown4") >= 0);
            verify(chain.series.length > 0, "La mesure du moteur reste visible pour un modèle inconnu du client.");

            source.processing.hp.inserted = false;
            testBridge.applyState(state);
            tryVerify(() => filters.series.some(line => line.key === "hpDb") && filters.series.some(line => line.key === "lpDb"));
            tryVerify(() => chain.series.length > 0);
        }

        function test_nativePassModelsUseCatalogKnobsAndSignatures() {
            const state = clone(stateFixture);
            const source = state.sources[1];
            source.processing.hp.model = "HPF";
            source.processing.lp.model = "LPF";
            testBridge.applyState(state);
            tab.show(source.id);
            tab.workspace.pick("hp");
            for (const stage of ["hp", "lp"]) {
                const controls = child(page(), "panel-" + stage);
                verify(!!controls.control("freq"));
                compare(controls.control("q"), null);
                compare(controls.control("gain"), null);
                const sheet = controls.dspView;
                compare(sheet.implementationKey, source.processing[stage].model);
                verify(sheet.signatures.some(call => call.name === sheet.implementationKey + ".ar"
                    && call.arguments.length === 4));
            }
            tryVerify(() => child(page(), "graph-eq").series.some(line => line.key === "hpDb"));
        }

        function test_moogShowsGainNotQ() {
            var state = clone(stateFixture);
            state.sources[1].processing.lp.model = "MoogFF";
            testBridge.applyState(state);
            tab.show("src-2");
            tab.workspace.pick("hp");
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
            compare(editor.stateText, "Inactif");
            mouseClick(editor);
            compare(patches().length, 1);
            compare(patches()[0].body.bypass, false);
            compare(patches()[0].body.inserted, true);
            compare(editor.stateText, "Inactif", "état affiché avant confirmation");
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
            tab.workspace.pick("hp");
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

        function test_chainBypassUsesConfirmedStage() {
            const filter = child(tab, "block-eq");
            compare(filter.stage.members.map(s=>s.stage),["hp","lp"]);
            const input = child(tab, "block-input");
            verify(filter.bypassable);
            verify(!input.bypassable);
            input.bypassToggled(true);
            compare(patches().length, 0);
            const before = filter.stage.enabled;
            mouseClick(child(filter, "bypass-eq"));
            compare(patches().length, 1);
            compare(patches()[0].body.bypass, before);
            compare(filter.stage.enabled, before);
            const compressor = child(tab,"block-inputCompressor");
            mouseClick(child(compressor,"bypass-inputCompressor"));
            compare(patches().length,2);
            compare(patches()[1].body,{bypass:compressor.stage.enabled});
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
