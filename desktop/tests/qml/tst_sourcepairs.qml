import QtQuick
import QtQuick.Controls.Basic
import QtTest
import "../../qml/panels"
import SCMixer.Theme

TestCase {
    id: suite
    name: "DialoguePaires"
    when: windowShown
    property var samples: [
        { id:"src-1", displayName:"VLC", inputs:[{id:"src-1.in1",first:1,width:2,displayName:"VLC"}] },
        { id:"src-7", displayName:"firefoxwasapi", inputs:[{id:"src-7.in1", first:13,width:2,displayName:"firefoxwasapi"}] },
        { id:"src-8", displayName:"mixxx", inputs:[{id:"src-8.in2",first:19,width:2,displayName:"Batterie"}] }
    ]
    property var example: { return {id:"src-10",name:"renoise910",displayName:"renoise910",inputs:[
        {id:"src-10.in1", first:9,width:2,name:"Master"}, {id:"src-10.in2", first:11,width:2,name:"Batterie"},
        {id:"src-10.in3", first:13,width:2}
    ]} }
    QtObject {
        id: library
        property int count: suite.samples.length
        function get(i) { return suite.samples[i] }
        signal rowsInserted()
        signal rowsRemoved()
        signal modelReset()
        signal dataChanged(var a,var b,var roles)
    }
    QtObject {
        id: commands
        property var previews: []
        property bool deferPreview: false
        property var saved
        property var reply
        function save(id, body, owner, done) { saved = body; reply = done }
        function remove(id, owner, done) { saved = id; reply = done }
        function preview(id, body, owner, done) {
            if (deferPreview) { previews = previews.concat([done]); return }
            const inputs = body.inputs.map(p => Object.assign({},p,{defaultName:"Entrées " + p.first + "–" + (p.first+1),
                displayName:p.name || "Entrées " + p.first + "–" + (p.first+1),
                sameNameAs:p.name === "Batterie" ? ["src-8.in2"] : []}))
            done({inputs:inputs,defaultName:"Renoise",displayName:body.name || "Renoise"}, "")
        }
    }
    Component {
        id: window
        ApplicationWindow {
            width: 1280; height: 800; visible: true; color: Theme.surfaceBase
            property alias dialog: editor
            SourceDialog {
                id: editor; resource: commands; sources: library
                device: ({inputChannelCount:32,pairAlignment:"any"})
            }
        }
    }
    function init() { commands.saved = null; commands.reply = null; commands.deferPreview = false; commands.previews = [] }
    function openEditor(s, width = 1280, count = 32) {
        const win = createTemporaryObject(window,null,{width:width})
        verify(win)
        const d = win.dialog
        d.device = {inputChannelCount:count,pairAlignment:"any"}
        d.openFor(s)
        tryVerify(() => d.opened)
        return win
    }
    function test_draftAndConfirmation() {
        const d = openEditor(example).dialog
        tryVerify(() => d.duplicates(1).includes("mixxx · 19–20"))
        verify(d.owners(d.inputs[2]).length === 1)
        compare(d.nextInput(2).first, 3)
        const better = d.nearestFree(2)
        verify(better && !d.owners(better).length)
        d.change(2,{first:better.first})
        const handle = findChild(d.contentItem,"pair-handle-2")
        handle.forceActiveFocus()
        keyClick(Qt.Key_Up, Qt.AltModifier)
        compare(d.inputs[1].id,"src-10.in3")
        compare(d.inputs[1].first,better.first)
        d.change(0,{first:d.inputs[1].first})
        verify(d.invalid.length > 0)
        d.submit()
        compare(commands.saved,null)
        d.change(0,{first:13})
        verify(!d.invalid)
        d.submit()
        verify(d.opened && d.pending)
        compare(commands.saved.inputs[1].id,"src-10.in3")
        commands.reply(false,"Refus de test")
        compare(d.errorText,"Refus de test")
        verify(d.opened && !d.pending)
        d.submit()
        commands.reply(true,"")
        tryVerify(() => !d.opened)
    }
    function test_stalePreviewPreservesTyping() {
        commands.deferPreview = true
        const d = openEditor(example).dialog
        tryVerify(() => commands.previews.length === 1)
        const field = findChild(d.contentItem, "pair-name-0")
        field.forceActiveFocus()
        field.selectAll()
        keyClick(Qt.Key_K)
        tryVerify(() => commands.previews.length === 2)
        commands.previews[1]({displayName:"Dernier", inputs:[]}, "")
        commands.previews[0]({displayName:"Périmé", inputs:[]}, "Refus obsolète")
        compare(d.previewSource.displayName, "Dernier")
        compare(field.text, "k")
        compare(d.inputs[0].name, "k")
        compare(d.previewError, "")
    }
    function test_dragHandle() {
        const d = openEditor(example).dialog
        const top = findChild(d.contentItem,"pair-handle-0")
        const bottom = findChild(d.contentItem,"pair-handle-2")
        waitForRendering(top)
        const dest = bottom.mapToItem(top,bottom.width / 2,bottom.height / 2)
        mouseDrag(top, top.width / 2, top.height / 2, 0, dest.y - top.height / 2)
        compare(d.inputs[2].id,"src-10.in1")
    }
    function test_map_data() {
        return [8,16,32].map(n => ({tag:String(n),n:n}))
    }
    function test_map(data) {
        const d = openEditor(null,355,data.n).dialog
        compare(d.inputs[0].first,3)
        const cell = findChild(d.contentItem,"channel-cell-" + (data.n-1))
        verify(cell)
        verify(!findChild(d.contentItem,"channel-cell-" + (data.n+1)))
        waitForRendering(cell)
        mouseClick(cell)
        compare(d.inputs[1].first,data.n-1)
        verify(!d.inputs[1].id)
        d.removeAt(1)
        compare(d.inputs.length,1)
        const list = d.choices(2,0)
        verify(list.findIndex(p => p.first === 2) > list.findIndex(p => p.divider))
        verify(list.findIndex(p => p.first === 3) < list.findIndex(p => p.divider))
    }
    function test_unknownCapacity() {
        const d = openEditor(null,355,null).dialog
        compare(d.inputs.length,0)
        verify(d.invalid.length > 0)
        verify(!d.proposed)
    }
}

