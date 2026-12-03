import QtQuick
import QtQuick.Layouts
import QtTest
import SCMixer.Theme
import "../../qml/panels"

TestCase {
    id: test
    name: "PlancheDesPastilles"
    when: windowShown
    width: 800
    height: 194
    visible: true

    Rectangle {
        id: sheet
        anchors.fill: parent
        color: Theme.surfacePanel

        GridLayout {
            anchors.fill: parent
            anchors.margins: Theme.graphFramePadding
            columns: Object.keys(Theme.graphBadgeKinds).length + 1
            rowSpacing: Theme.graphSectionGap

            Item { Layout.minimumWidth: 42 }
            Repeater {
                model: Object.values(Theme.graphBadgeKinds)
                Text {
                    required property var modelData
                    Layout.alignment: Qt.AlignCenter
                    text: modelData.label
                    color: Theme.textTitle
                    font.pixelSize: Theme.fontNormal
                }
            }

            Repeater {
                model: {
                    const cells = []
                    for (const size of [28, 20, 16])
                        for (const kind of ["", ...Object.keys(Theme.graphBadgeKinds)])
                            cells.push({size, kind})
                    return cells
                }
                Item {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Text {
                        anchors.centerIn: parent
                        visible: !parent.modelData.kind
                        text: parent.modelData.size + " px"
                        color: Theme.textSecondary
                        font.pixelSize: Theme.fontSmall
                    }
                    GraphBadge {
                        anchors.centerIn: parent
                        visible: !!parent.modelData.kind
                        size: parent.modelData.size
                        kind: parent.modelData.kind
                    }
                }
            }
        }
    }

    function test_capture() {
        const capture = grabImage(sheet)
        const destination = Qt.resolvedUrl("pastilles-couleur.png")
        capture.save(destination.toString().slice(Qt.platform.os === "windows" ? 8 : 7))
    }
}
