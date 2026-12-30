import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import SCMixer.Theme

// Choix d'un modèle parmi les options actuellement chargées par le moteur.
Row {
    id: selector
    property var options: []
    property string confirmedValue: ""
    property var unavailable: []
    property var optionInfo: []
    property string label: ""
    readonly property var availableOptions: options.filter(function (value) { return unavailable.indexOf(value) < 0; })
    signal selected(string value)

    spacing: 6
    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: selector.label
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
        visible: selector.label !== ""
    }
    Row {
        spacing: 0
        Repeater {
            model: selector.availableOptions
            delegate: Rectangle {
                id: option
                required property string modelData
                required property int index
                readonly property bool current: modelData === selector.confirmedValue
                readonly property var info: selector.optionInfo.find(function (entry) { return entry.value === modelData; }) || ({})
                objectName: "option-" + modelData
                width: optionText.implicitWidth + 16
                height: 24
                color: current ? Theme.accent : Theme.bgRaised
                activeFocusOnTab: true
                Accessible.role: Accessible.RadioButton
                Accessible.name: (selector.label + " " + modelData).trim()
                Accessible.checked: current
                Accessible.onPressAction: choose()
                function choose() { if (enabled && !current) selector.selected(modelData) }
                Keys.onSpacePressed: choose()
                Keys.onReturnPressed: choose()
                Keys.onEnterPressed: choose()
                border.color: activeFocus ? Theme.focusRing : Theme.borderStrong
                opacity: !selector.enabled ? 0.45 : 1
                Text {
                    id: optionText
                    anchors.centerIn: parent
                    text: option.modelData
                    color: option.current ? Theme.onAccent : Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: option.enabled && selector.enabled
                    onClicked: option.choose()
                }
                HoverHandler { id: optionHover }
                Styled.ToolTip.visible: (optionHover.hovered || activeFocus) && option.info.ugen !== undefined
                Styled.ToolTip.text: option.info.ugen + " — SynthDef " + option.info.synthDef
                              + "\n" + qsTr("Voir la correspondance des paramètres dans Fonction SuperCollider.")
                              + (option.info.availability ? "\n" + option.info.availability : "")
                Styled.ToolTip.delay: 500
            }
        }
    }
    Text {
        anchors.verticalCenter: parent.verticalCenter
        visible: selector.unavailable.indexOf(selector.confirmedValue) >= 0
        text: selector.confirmedValue + " indisponible (réglage enregistré)"
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
    }
}
