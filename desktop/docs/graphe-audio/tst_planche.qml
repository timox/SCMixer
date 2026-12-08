import QtQuick
import QtQuick.Layouts
import QtTest
import SCMixer.Theme
import "../../qml/panels"

TestCase {
    id: test
    name: "PlancheDesPastilles"
    when: windowShown
    readonly property var kinds: ["input", "synth", "selector", "vst", "output", "bus", "group"]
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
            columns: test.kinds.length + 1
            rowSpacing: Theme.graphSectionGap

            Item { Layout.minimumWidth: 42 }
            Repeater {
                model: test.kinds
                Text {
                    required property var modelData
                    Layout.alignment: Qt.AlignCenter
                    text: Theme.graphBadgeKinds[modelData].label
                    color: Theme.textTitle
                    font.pixelSize: Theme.fontNormal
                }
            }

            Repeater {
                model: {
                    const cells = []
                    for (const size of [28, 20, 16])
                        for (const kind of ["", ...test.kinds])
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
        compare(test.kinds.slice().sort(), Object.keys(Theme.graphBadgeKinds).sort())
        const capture = grabImage(sheet)
        const destination = Qt.resolvedUrl("pastilles-couleur.png")
        capture.save(destination.toString().slice(Qt.platform.os === "windows" ? 8 : 7))
    }
}
