import QtQuick
import QtQuick.Controls.Basic
import QtTest
import "../../qml/panels"
import "fixtures/TraktorInputs.js" as Traktor
import SCMixer.Theme

TestCase {
    id: suite
    name: "DialoguePaires"
    when: windowShown
    readonly property var defaultSamples: [
        { id:"src-1", displayName:"VLC", inputs:[{id:"src-1.in1",first:1,width:2,displayName:"VLC"}] },
        { id:"src-7", displayName:"firefoxwasapi", inputs:[{id:"src-7.in1", first:13,width:2,displayName:"firefoxwasapi"}] },
        { id:"src-8", displayName:"mixxx", inputs:[{id:"src-8.in2",first:19,width:2,displayName:"Batterie"}] }
    ]
    property var samples: defaultSamples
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
        property var apps: []
        function applications(owner, done) { done(apps, "") }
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
            width: 1280; height: 800; visible: true; color: Theme.bgPanel
            property alias dialog: editor
            SourceDialog {
                id: editor; resource: commands; sources: library
                device: ({inputChannelCount:32,pairAlignment:"any"})
            }
        }
    }
    function init() { samples = defaultSamples; commands.apps = []; commands.saved = null; commands.reply = null; commands.deferPreview = false; commands.previews = [] }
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
        verify(!d.delayed)
        verify(findChild(d.contentItem, "button-close-source").enabled)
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
    function expandGrid(d) {
        const toggle = findChild(d.contentItem, "source-toggle-grid")
        verify(!toggle.checked)
        waitForRendering(toggle)
        mouseClick(toggle)
        tryVerify(() => findChild(d.contentItem,"input-channel-grid").visible)
        waitForPolish(d.contentItem)
    }
    function test_map(data) {
        const d = openEditor(null,355,data.n).dialog
        expandGrid(d)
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
    function test_fileSource() {
        const d = openEditor(null).dialog
        const modeButton = findChild(d.contentItem, "source-mode-file")
        verify(modeButton && modeButton.visible)
        modeButton.clicked()
        verify(d.fileMode)
        verify(findChild(d.contentItem, "source-file").visible)
        compare(d.invalid, "Choisissez un fichier audio (WAV, AIFF ou FLAC).")
        d.filePath = "C:/Musique/boucle.wav"
        compare(d.invalid, "")
        compare(d.fields(), {name: "", width: 2, file: {loop: true, link: false, path: "C:/Musique/boucle.wav"}})
        d.submit()
        compare(commands.saved, {name: "", width: 2, file: {loop: true, link: false, path: "C:/Musique/boucle.wav"}})
        commands.reply(true, "")
        // Modification : le mode n'est plus proposé et un chemin inchangé n'est pas renvoyé.
        const e = openEditor({id: "src-3", width: 1, inputs: [], file: {path: "C:/Musique/boucle.wav", playing: true, loop: false, link: true}}).dialog
        verify(e.fileMode)
        verify(!findChild(e.contentItem, "source-mode-file").visible)
        verify(e.fileLink)
        compare(e.fields(), {name: "", width: 1, file: {loop: false, link: true}})
        e.fileLink = false
        compare(e.fields(), {name: "", width: 1, file: {loop: false, link: false}})
    }
    function test_applicationFeed() {
        commands.apps = [{application:"reaper.exe", pid:515, outputChannels:[1, 2, 3]}]
        const d = openEditor(null).dialog
        tryCompare(d.applications, "length", 1)
        const choices = d.feedChoices(2, null)
        compare(choices.map(c => c.text), ["Aucune · route faite dans TimoxVasio", "reaper · sorties 1–2"])
        compare(d.feedChoices(1, null).length, 4)
        const selector = findChild(d.contentItem, "pair-feed-0")
        verify(selector && selector.visible)
        selector.activated(1)
        compare(d.fields().inputs[0].feed, {application:"reaper.exe", channel:1})
        selector.activated(0)
        compare(d.fields().inputs[0].feed, undefined)
        // Une alimentation enregistrée dont l'application est fermée reste proposée.
        const absent = {application:"bitwig.exe", channel:3}
        const withAbsent = d.feedChoices(2, absent)
        compare(withAbsent[withAbsent.length - 1].feed, absent)
    }
    function test_unknownCapacity() {
        // Capacité TimoxVasio non lue : la source se crée quand même, dans la borne du moteur (256 canaux).
        const d = openEditor(null,355,null).dialog
        compare(d.announcedCapacity,0)
        compare(d.capacity,256)
        verify(d.inputs.length > 0)
        verify(!!d.proposed)
        verify(!!d.nextInput(1))
    }
    function test_traktorMap() {
        samples = Traktor.sources()
        const d = openEditor(samples[4], 1280, 256).dialog
        expandGrid(d)
        const grid = findChild(d.contentItem, "input-channel-grid")
        verify(grid)
        waitForRendering(grid)
        const part = name => findChild(d.contentItem, name)
        function click(name) {
            const item = part(name)
            verify(item && item.enabled && item.visible, name)
            waitForRendering(item)
            mouseClick(item)
        }
        function position(item) { return item.mapToItem(grid, 0, 0) }
        for (const first of [1,33,65,97,129,161,193,225]) verify(part("channel-row-" + first))
        verify(!part("channel-row-257"))
        const lastRow = part("channel-row-225")
        compare(grid.Accessible.role, Accessible.Table)
        compare(lastRow.Accessible.role, Accessible.Row)
        compare(part("channel-cell-11").Accessible.role, Accessible.Cell)
        verify(part("channel-cell-11").Accessible.name.includes("11–12"))
        verify(lastRow.mapToItem(d.contentItem, 0, lastRow.height).y <= d.contentItem.height)
        for (const first of [20,22]) {
            const bar = part("channel-bar-" + first)
            const left = part("channel-cell-" + first), right = part("channel-cell-" + (first+1))
            verify(bar && left && right)
            verify(bar.width > 0 && left.width > 0 && right.width > 0)
            fuzzyCompare(position(bar).x, position(left).x, 2)
            fuzzyCompare(position(bar).x + bar.width, position(right).x + right.width, 2)
        }
        click("free-range-11")
        compare(d.inputs[2].first, 11)
        compare(d.inputs[2].width, 2)
        click("channel-cell-24")
        compare(d.inputs[3].first, 24)
        compare(d.inputs[3].width, 2)
        click("free-range-19")
        compare(d.inputs[4].first, 19)
        compare(d.inputs[4].width, 1)
        click("channel-cell-4")
        compare(d.inputs[5].first, 3)
        compare(d.owners(d.inputs[5])[0].sourceName, "mixxx")
        verify(!d.invalid)
        grid.forceActiveFocus()
        const start = grid.currentChannel
        keyClick(Qt.Key_Down)
        compare(grid.currentChannel, start + 32)
        keyClick(Qt.Key_Right)
        compare(grid.currentChannel, start + 33)
        keyClick(Qt.Key_Return)
        compare(d.inputs[6].first, start + 33)
        compare(commands.saved, null)
    }
    function test_traktorMapNarrow() {
        samples = Traktor.sources()
        const d = openEditor(samples[4], 355, 256).dialog
        expandGrid(d)
        const grid = findChild(d.contentItem, "input-channel-grid")
        waitForRendering(grid)
        const first = findChild(grid, "channel-cell-1")
        const last = findChild(grid, "channel-cell-256")
        verify(first.mapToItem(d.contentItem, 0, 0).x >= 0)
        verify(last.mapToItem(d.contentItem, last.width, 0).x <= d.contentItem.width)
        grid.forceActiveFocus()
        keyClick(Qt.Key_Down)
        compare(grid.currentChannel, 33)
        keyClick(Qt.Key_Return)
        compare(d.inputs[2].first, 33)
        compare(d.inputs[2].width, 2)
        compare(commands.saved, null)
    }
}

