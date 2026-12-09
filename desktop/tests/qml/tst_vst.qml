import QtQuick
import QtTest
import "../../qml/panels"
import "../../qml/tabs"

Item {
    id: root
    width: 900
    height: 750
    QtObject {
        id: catalog
        property var document: ({directories:[], defaultDirectories:["C:/Common/VST3"], blacklist:[], effects:[], issues:[]})
        property bool loading: false
        property string error: ""
        property var submitted: null
        function refresh() {}
        function save(dirs, blocked) { submitted = {dirs,blocked} }
        function scan() { submitted = "scan" }
    }
    QtObject {
        id: api
        property bool connected: true
    }
    QtObject {
        id: vst
        property var document: ({available:false})
        property string beforeStage: "mix"
        property var catalog: root.library
        property bool loading: false
        property string error: ""
        property var call: null
        property var ack: null
        property var read: null
        function refresh() {}
        function add(source, path, owner, done) { call = [source,path]; ack = done }
        function eject(source, id, gen, owner, done) { call = [source,id,gen]; ack = done }
        function remove(source, id, owner, done) { call = [source,id]; ack = done }
        function controls(source, id, gen, owner, done) { read = done }
        function setControl(source, id, gen, index, value, owner, done) { call = [source,id,gen,index,value]; ack = done }
        function editor(source, id, gen, open, owner, done) { call = [source,id,gen,open]; ack = done }
    }
    property var library: catalog
    Component { id: libraryView; VstCatalogTab { width: 420; height: 560; client: api; catalog: root.library } }
    Component { id: sourceView; SourceInserts { width: 700; client: api; resource: vst; engineStatus: "running"; source: null } }
    TestCase {
        name: "EffetsVst3"
        when: windowShown
        function init() {
            catalog.document = {directories:[],defaultDirectories:["C:/Common/VST3"],blacklist:[],effects:[],issues:[]}
            catalog.submitted = null
            vst.read = null
            vst.call = null
            vst.document = {available:false}
        }
        function test_excludeBeforeScanAndAllowAgain() {
            const panel = createTemporaryObject(libraryView, root)
            mouseClick(findChild(panel, "vst-section-2"))
            const path = "D:/VST3/Unstable.vst3"
            findChild(panel, "vst-path-entry").text = path
            mouseClick(findChild(panel, "vst-path-add"))
            compare(catalog.submitted.blocked, [path])
            const rows = findChild(panel, "vst-catalog-rows")
            compare(rows.count, 0)
            catalog.document = Object.assign({}, catalog.document, {blacklist:[path]})
            tryCompare(rows, "count", 1)
            tryVerify(() => !!rows.itemAtIndex(0))
            const allow = findChild(rows.itemAtIndex(0), "vst-row-action")
            mouseClick(allow)
            compare(catalog.submitted.blocked.length, 0)
            compare(rows.count, 1)
        }
        function test_insertionEjectionAndRemoval() {
            const source = {id:"src-1",name:"Test",width:2,inserts:[]}
            const path = "C:/Common/VST3/Delay.vst3"
            catalog.document = Object.assign({}, catalog.document, {effects:[{name:"Delay",path,cid:"ABC"}]})
            const panel = createTemporaryObject(sourceView, root, {source})
            panel.chooseEffect(path)
            const add = findChild(panel, "vst-insert-add")
            verify(!add.enabled)
            vst.document = {available:true}
            mouseClick(add)
            compare(vst.call, ["src-1",path])
            verify(!findChild(panel, "vst-status-one"))
            vst.ack(true, "")
            const opening = {instanceId:"one",name:"Delay",generation:7,status:"opening"}
            panel.source = Object.assign({}, source, {inserts:[opening]})
            tryVerify(() => !!findChild(panel,"vst-eject-one"))
            waitForRendering(panel)
            mouseClick(findChild(panel,"vst-eject-one"))
            compare(vst.call, ["src-1","one",7])
            verify(findChild(panel,"vst-status-one").text.includes("Ouverture"))
            vst.ack(true,"")
            panel.source = Object.assign({}, source, {inserts:[Object.assign({},opening,{status:"ejected"})]})
            waitForRendering(panel)
            const remove = findChild(panel,"vst-remove-one")
            mouseClick(remove)
            compare(vst.call.length,3)
            mouseClick(remove)
            compare(vst.call, ["src-1","one"])
        }
        function test_largeParameterListIsVirtualizedAndFilterable() {
            const active = {instanceId:"fx",name:"Synthèse granulaire",generation:1,status:"active"}
            const source = {id:"src-4",name:"Source",width:2,inserts:[active]}
            const panel = createTemporaryObject(sourceView, root, {source})
            panel.open("fx")
            tryVerify(() => typeof vst.read === "function")
            const params = Array.from({length:2000}, (_,i) => ({index:i,name:"Paramètre " + i,value:0,display:"0",unit:""}))
            vst.read({generation:1,parameters:params},"")
            const list = findChild(panel,"vst-parameter-list")
            tryCompare(list, "count", 2000)
            verify(!list.itemAtIndex(1999))
            findChild(panel,"vst-parameter-filter").text = "1999"
            tryCompare(list, "count", 1)
            tryVerify(() => !!findChild(panel,"vst-value-1999"))
        }
        function test_parameterPrecisionAndOldGeneration() {
            const active = {instanceId:"one",name:"Delay",generation:7,status:"active"}
            const source = {id:"src-2",name:"Input",width:2,inserts:[active]}
            const panel = createTemporaryObject(sourceView, root, {source})
            panel.open("one")
            tryVerify(() => typeof vst.read === "function")
            const previous = vst.read
            panel.source = Object.assign({},source,{inserts:[Object.assign({},active,{generation:8})]})
            tryVerify(() => vst.read !== previous)
            const parameter = {index:3,name:"Feedback",value:0.25,display:"25",unit:"%"}
            previous({generation:7,parameters:[parameter]},"")
            verify(!findChild(panel,"vst-value-3"))
            vst.read({generation:8,parameters:[parameter]},"")
            tryVerify(() => !!findChild(panel,"vst-value-3"))
            const exact = findChild(panel,"vst-value-3")
            exact.text = "0,1234567"
            exact.editingFinished()
            compare(vst.call,["src-2","one",8,3,0.1234567])
        }
    }
}
