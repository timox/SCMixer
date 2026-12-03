import QtQuick
import QtQuick.Controls
import SCMixer.Theme

// Chaîne de traitement (GET …/processing-graph) : un bloc par étage, reliés dans l'ordre du signal.
// Voyant plein = étage actif, anneau = inactif ou contourné. Le modèle chargé s'affiche en 2e ligne ;
// s'il diffère du modèle demandé, une pastille d'alerte et une info-bulle le signalent.
// Un clic sur un bloc émet picked(stage) ; le bloc de la page courante (`currentPage`, via pageOf) est
// encadré.
Item {
    id: strip
    property var chain: []
    property string currentPage: ""
    property var pageOf: function (stage) { return stage; }
    property var canBypass: stage => false
    signal bypassToggled(string stage, bool on)
    signal picked(string stage)

    implicitHeight: 64
    implicitWidth: row.implicitWidth

    Flickable {
        id: viewport
        anchors.fill: parent
        contentWidth: row.implicitWidth
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Row {
            id: row
            height: parent.height
            spacing: 0
            Repeater {
                id: stages
                model: strip.chain
                delegate: Row {
                    id: cell
                    required property var modelData
                    required property int index
                    height: row.height
                    Text {
                        visible: cell.index > 0
                        anchors.verticalCenter: parent.verticalCenter
                        width: 22
                        horizontalAlignment: Text.AlignHCenter
                        text: "→"
                        color: Theme.dim
                        font.pixelSize: Theme.fontTab
                    }
                    ChainStage {
                        id: block
                        anchors.verticalCenter: parent.verticalCenter
                        stage: cell.modelData
                        current: strip.pageOf(stage.stage) === strip.currentPage
                        bypassable: strip.canBypass(stage.stage)
                        onPicked: strip.picked(stage.stage)
                        onBypassToggled: on => { if (bypassable) strip.bypassToggled(stage.stage, on) }
                        onSelectOffset: function (offset) {
                            const next = stages.itemAt(cell.index + offset)
                            if (next) {
                                next.focusBlock()
                                strip.picked(next.modelData.stage)
                            }
                        }
                        onActiveFocusChanged: if (activeFocus) {
                            const left = mapToItem(row, 0, 0).x
                            if (left < viewport.contentX)
                                viewport.contentX = left
                            else if (left + width > viewport.contentX + viewport.width)
                                viewport.contentX = Math.max(0, left + width - viewport.width)
                        }
                    }
                    function focusBlock() { block.forceActiveFocus(Qt.TabFocusReason) }
                }
            }
        }
    }
}
