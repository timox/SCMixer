pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
import "GraphNavigation.js" as Nav

ColumnLayout {
    id: header
    required property bool compact
    required property bool compactBusList
    required property bool inspectorOpen
    required property bool drawerOpen
    required property bool running
    required property string status
    required property string statusLabel
    required property string error
    required property bool circuitsActive
    required property int detailLevel
    required property var trail
    required property string selectedId
    signal backRequested()
    signal drawerToggled()
    signal inspectorToggled()
    signal busListToggled(bool value)
    signal refreshRequested()
    signal picked(string id)
    signal levelPicked(int level)
    signal circuitsToggled(bool value)
    spacing: Theme.graphSectionGap

    Flow {
        id: toolbar
        Layout.fillWidth: true
        spacing: Theme.graphSectionGap
        ActionButton {
            visible: header.compact
            objectName: "graph-compact-drawer"
            label: qsTr("Arbre SC")
            Accessible.expanded: header.drawerOpen
            onClicked: header.drawerToggled()
        }
        ActionButton {
            visible: header.compact
            objectName: "graph-compact-inspector"
            label: qsTr("Inspecteur")
            Accessible.expanded: header.inspectorOpen
            onClicked: header.inspectorToggled()
        }
        ToggleSwitch {
            visible: header.compact
            objectName: "graph-compact-bus-list"
            label: qsTr("Liste des bus")
            checked: header.compactBusList
            onToggled: value => header.busListToggled(value)
        }
        SegmentedControl {
            id: mode
            accessibleName: qsTr("Vue")
            model: [qsTr("Réglages"), qsTr("Graphe audio")]
            segmentNames: ["signal-graph-back"]
            currentIndex: 1
            onActivated: index => { if (index === 0) header.backRequested() }
        }
        SegmentedControl {
            id: levels
            accessibleName: qsTr("Niveau de détail")
            model: [qsTr("Groupes"), qsTr("Nœuds"), qsTr("Détail")]
            segmentNames: ["graph-level-0", "graph-level-1", "graph-level-2"]
            currentIndex: header.detailLevel
            onActivated: index => header.levelPicked(index)
        }
        ToggleSwitch {
            id: activeToggle
            objectName: "route-active-circuits"
            label: qsTr("Circuits actifs")
            checked: header.circuitsActive
            onToggled: value => header.circuitsToggled(value)
        }
        Item {
            visible: !header.compact && width > 0
            width: Math.max(0, toolbar.width - mode.width - levels.width - activeToggle.width - stamp.width - refresh.width - toolbar.spacing * 5)
            height: activeToggle.height
        }
        Label {
            id: stamp
            objectName: "graph-snapshot-status"
            text: header.statusLabel
            color: header.status === "running" ? Theme.textSecondary : Theme.warn
            font.pixelSize: Theme.fontSmall
            verticalAlignment: Text.AlignVCenter
            height: implicitHeight + Theme.graphSectionGap
        }
        ActionButton {
            id: refresh
            objectName: "signal-graph-refresh"
            label: qsTr("Actualiser")
            enabled: header.running
            onClicked: header.refreshRequested()
        }
    }
    Label {
        Layout.fillWidth: true
        visible: !!header.error
        text: header.error || ""
        color: Theme.warn
        font.pixelSize: Theme.fontSmall
        wrapMode: Text.Wrap
    }
    Flow {
        Layout.fillWidth: true
        spacing: Theme.graphControlGap
        Repeater {
            model: header.trail
            delegate: RowLayout {
                id: segment
                required property var modelData
                required property int index
                spacing: Theme.graphControlGap
                Label { visible: segment.index > 0; text: "›"; color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
                ActionButton {
                    id: crumb
                    objectName: "graph-crumb-" + segment.modelData.item.id
                    label: segment.modelData.category === "node" ? qsTr("Nœud #%1 · %2").arg(segment.modelData.item.nodeId).arg(segment.modelData.label) : segment.modelData.label
                    onClicked: header.picked(segment.modelData.item.id)
                    background: Rectangle {
                        color: Nav.zone(segment.modelData, header.trail, Theme)
                        radius: Theme.radiusSmall
                        border.color: crumb.visualFocus || header.selectedId === segment.modelData.item.id ? Theme.accent : Theme.controlBorder
                    }
                }
            }
        }
    }
}
