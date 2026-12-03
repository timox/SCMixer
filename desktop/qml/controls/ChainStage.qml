import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import SCMixer.Theme
import "Contract.js" as Contract

Rectangle {
    id: block
    required property var stage
    property bool current: false
    property bool bypassable: false
    readonly property bool mismatch: !!stage.requestedModel && stage.inserted !== false && stage.loadedModel !== stage.requestedModel
    signal picked()
    signal selectOffset(int offset)
    signal bypassToggled(bool on)
    objectName: "block-" + block.stage.stage
    activeFocusOnTab: true
    Accessible.role: Accessible.PageTab
    Accessible.name: block.stage.label + ", " + status.text
    Accessible.selected: block.current
    Accessible.onPressAction: block.picked()
    Keys.onReturnPressed: block.picked()
    Keys.onSpacePressed: block.picked()
    Keys.onRightPressed: selectOffset(1)
    Keys.onLeftPressed: selectOffset(-1)
    width: Math.max(104, caption.implicitWidth + 30, status.implicitWidth + 30)
    height: 54
    radius: Theme.radiusLg
    color: block.current ? Theme.panel2 : Theme.panel
    border.color: activeFocus ? Theme.text : block.current ? Theme.accent : Theme.line
    border.width: activeFocus || block.current ? 2 : 1
    Rectangle {
        objectName: "led"
        x: 8; y: 9
        width: 9; height: 9; radius: width / 2
        color: block.stage.enabled ? Theme.ok : "transparent"
        border.color: block.stage.enabled ? Theme.ok : Theme.dim
        border.width: 1.5
    }
    Text {
        id: caption
        x: 22; y: 5
        text: block.stage.label
        color: Theme.text
        font.pixelSize: Theme.fontNormal
        font.bold: block.current
    }
    Text {
        id: status
        x: 22; y: 26
        text: block.stage.loadedModel
              ? (block.stage.variantName && !block.mismatch ? block.stage.variantName : block.stage.loadedModel)
                + " · " + Contract.activationLabel(block.stage.enabled)
              : Contract.activationLabel(block.stage.enabled)
        color: block.mismatch ? Theme.warn : Theme.dim
        font.pixelSize: Theme.fontSmall
    }
    Rectangle {
        objectName: "mismatch"
        visible: block.mismatch
        anchors.right: parent.right; anchors.top: parent.top
        anchors.margins: 5
        width: 8; height: 8; radius: Theme.radiusMd
        color: Theme.warn
    }
    HoverHandler { id: hover }
    Styled.ToolTip.visible: block.mismatch && hover.hovered
    Styled.ToolTip.text: block.stage.loadedModel
                  ? qsTr("Modèle demandé %1, modèle chargé %2").arg(block.stage.requestedModel).arg(block.stage.loadedModel)
                  : qsTr("Chargement de %1 non confirmé").arg(block.stage.requestedModel)
    MouseArea { anchors.fill: parent; onClicked: { block.forceActiveFocus(Qt.MouseFocusReason); block.picked() } }
}
