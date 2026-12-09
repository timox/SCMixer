pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"

ColumnLayout {
    id: tools
    // Les ressources des outils seront publiées après validation du contrat moteur.
    property var resources: ({})
    property int currentIndex: 0
    readonly property var tabs: [
        {key:"ugens", label:qsTr("Graphe UGen"), source:qsTr("SynthDef.dumpUGens · unités de génération, entrées et sorties")},
        {key:"controls", label:qsTr("Contrôles"), source:qsTr("SynthDescLib / SynthDesc · noms, plages et valeurs par défaut")},
        {key:"values", label:qsTr("Valeurs"), source:qsTr("/n_query ou Node.trace · valeurs courantes du nœud")}
    ]
    readonly property var resource: resources?.[tabs[currentIndex].key]
    readonly property string stateLabel: resource?.error ? qsTr("Erreur · %1").arg(resource.error)
        : resource?.loading ? qsTr("Chargement…") : qsTr("Pas encore disponible")
    spacing: Theme.graphControlGap
    Label {
        text: qsTr("Détail du traitement · outils SC")
        color: Theme.textSecondary
        font.pixelSize: Theme.fontCaption
    }
    Flow {
        Layout.fillWidth: true
        spacing: Theme.graphControlGap
        Repeater {
            model: tools.tabs
            delegate: ActionButton {
                required property var modelData
                required property int index
                label: modelData.label
                highlighted: tools.currentIndex === index
                flat: true
                Accessible.selected: highlighted
                background: Rectangle {
                    color: parent.highlighted ? Theme.bgRaised : "transparent"
                    radius: Theme.radiusSmall
                    border.color: parent.visualFocus ? Theme.focusRing : "transparent"
                }
                onClicked: tools.currentIndex = index
            }
        }
    }
    Pane {
        Layout.fillWidth: true
        padding: Theme.graphSectionGap
        background: Rectangle {
            color: Theme.bgSurface
            radius: Theme.radiusSmall
            border.color: Theme.controlBorder
        }
        contentItem: ColumnLayout {
            spacing: Theme.graphControlGap
            Label {
                objectName: "graph-tool-status"
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: tools.stateLabel
                color: tools.resource?.error ? Theme.warn : Theme.textPrimary
                font.pixelSize: Theme.fontSmall
                font.weight: Font.DemiBold
            }
            Repeater {
                model: tools.tabs
                delegate: Label {
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: "•  " + modelData.source
                    color: index === tools.currentIndex ? Theme.textPrimary : Theme.textSecondary
                    font.pixelSize: Theme.fontCaption
                }
            }
        }
    }
}
