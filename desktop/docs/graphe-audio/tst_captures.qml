import QtQuick
import QtTest
import SCMixer.Theme
import "../../qml/panels"

Rectangle {
    id: screen
    width: 1280
    height: 800
    color: Theme.surfaceDeep

    QtObject {
        id: resource
        property var snapshot: topologyFixture
        property string status: "running"
        property string error: ""
        function refresh() {}
    }
    QtObject {
        id: events
        property bool connected: true
        signal eventReceived(string type, var data)
    }
    SignalGraphView {
        id: view
        anchors.fill: parent
        anchors.margins: Theme.graphFramePadding
        topology: resource
        client: events
        store: testStore
        running: true
        dspLibrary: null
    }
    TestCase {
        name: "CapturesDeTopologie"
        when: windowShown
        function test_vues_data() {
            return [
                {tag:"noeuds-1280", w:1280, h:800, level:1},
                {tag:"groupes-1920", w:1920, h:1080, level:0, selection:"audio/264/2"},
                {tag:"groupes-1280", w:1280, h:800, level:0, selection:"audio/264/2"},
                {tag:"detail-1920", w:1920, h:1080, level:2},
                {tag:"bus-355", w:355, h:800, level:1, selection:"audio/264/2"},
                {tag:"bus-insert-1280", w:1280, h:800, level:1, selection:"audio/286/2"}
            ]
        }
        function test_vues(row) {
            screen.width = row.w
            screen.height = row.h
            view.detailLevel = row.level
            view.folded = {firefoxwasapi:true, renoise910:true}
            const selected = row.selection || "mixxx/1"
            view.pick(selected)
            compare(view.selectedId,selected)
            const inspector = findChild(view,"graph-inspector-pane")
            compare(inspector.sections.length, 2)
            verify(inspector.sections.every(section => section.rows.length > 0))
            waitForRendering(view)
            const capture = grabImage(screen)
            compare(capture.width, row.w)
            compare(capture.height, row.h)
            const path = Qt.resolvedUrl(row.tag + ".png").toString()
            capture.save(decodeURIComponent(path.slice(Qt.platform.os === "windows" ? 8 : 7)))
        }
    }
}
