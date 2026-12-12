import QtQuick
import QtQuick.Window
import QtQuick.Controls.Basic
import SCMixer.Theme
import "../../qml/panels"

Window {
    id: win
    width: 1440; height: 900; visible: true
    color: Theme.bgCanvas
    property alias view: lanes
    QtObject {
        id: fakeClient
        property bool connected: true
        signal eventReceived(string type, var data)
    }
    FakeResources { id: res; base: demoBase; client: fakeClient }
    LaneView {
        id: lanes
        anchors.fill: parent
        anchors.margins: 8
        resources: res
        client: fakeClient
        running: true
        parameters: demoParameters
    }
    function find(item, name) {
        if (!item) return null
        if (item.objectName === name) return item
        const kids = item.children || []
        for (let i = 0; i < kids.length; i++) { const f = find(kids[i], name); if (f) return f }
        if (item.contentItem && item.contentItem !== item) { const f = find(item.contentItem, name); if (f) return f }
        return null
    }
}
