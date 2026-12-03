import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import SCMixer.Theme
import "Contract.js" as Contract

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
                    readonly property bool mismatch: !!modelData.requestedModel && modelData.inserted !== false && modelData.loadedModel !== modelData.requestedModel
                    readonly property bool current: strip.pageOf(modelData.stage) === strip.currentPage
                    readonly property bool stageActive: modelData.enabled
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
                    Rectangle {
                        id: block
                        objectName: "block-" + cell.modelData.stage
                        activeFocusOnTab: true
                        Accessible.role: Accessible.PageTab
                        Accessible.name: cell.modelData.label + ", " + status.text
                        Accessible.selected: cell.current
                        Accessible.onPressAction: strip.picked(cell.modelData.stage)
                        Keys.onReturnPressed: strip.picked(cell.modelData.stage)
                        Keys.onSpacePressed: strip.picked(cell.modelData.stage)
                        Keys.onRightPressed: selectOffset(1)
                        Keys.onLeftPressed: selectOffset(-1)
                        function selectOffset(offset) {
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
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(104, caption.implicitWidth + 30, status.implicitWidth + 30)
                        height: 54
                        radius: Theme.radiusLg
                        color: cell.current ? Theme.panel2 : Theme.panel
                        border.color: activeFocus ? Theme.text : cell.current ? Theme.accent : Theme.line
                        border.width: activeFocus || cell.current ? 2 : 1
                        Rectangle {
                            objectName: "led"
                            x: 8; y: 9
                            width: 9; height: 9; radius: width / 2
                            color: cell.stageActive ? Theme.ok : "transparent"
                            border.color: cell.stageActive ? Theme.ok : Theme.dim
                            border.width: 1.5
                        }
                        Text {
                            id: caption
                            x: 22; y: 5
                            text: cell.modelData.label
                            color: Theme.text
                            font.pixelSize: Theme.fontNormal
                            font.bold: cell.current
                        }
                        Text {
                            id: status
                            x: 22; y: 26
                            text: cell.modelData.loadedModel
                                  ? (cell.modelData.variantName && !cell.mismatch ? cell.modelData.variantName : cell.modelData.loadedModel)
                                    + " · " + Contract.activationLabel(cell.stageActive)
                                  : Contract.activationLabel(cell.stageActive)
                            color: cell.mismatch ? Theme.warn : Theme.dim
                            font.pixelSize: Theme.fontSmall
                        }
                        Rectangle {
                            objectName: "mismatch"
                            visible: cell.mismatch
                            anchors.right: parent.right; anchors.top: parent.top
                            anchors.margins: 5
                            width: 8; height: 8; radius: Theme.radiusMd
                            color: Theme.warn
                        }
                        HoverHandler { id: hover }
                        Styled.ToolTip.visible: cell.mismatch && hover.hovered
                        Styled.ToolTip.text: cell.modelData.loadedModel
                                      ? qsTr("Modèle demandé %1, modèle chargé %2").arg(cell.modelData.requestedModel).arg(cell.modelData.loadedModel)
                                      : qsTr("Chargement de %1 non confirmé").arg(cell.modelData.requestedModel)
                        MouseArea { anchors.fill: parent; onClicked: { block.forceActiveFocus(Qt.MouseFocusReason); strip.picked(cell.modelData.stage) } }
                    }
                    function focusBlock() { block.forceActiveFocus(Qt.TabFocusReason) }
                }
            }
        }
    }
}
