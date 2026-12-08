import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import SCMixer.Theme
import "Contract.js" as Contract

// Contrôle d'un paramètre, construit depuis son descripteur (GET /api/parameters) :
// nombre ou entier -> potentiomètre, booléen -> bouton, liste -> sélecteur de modèle.
// La valeur affichée est la grandeur jouée par le moteur lorsque le descripteur publie une conversion
// (display) ; stageValue fournit les champs de référence (minHz, maxHz, rangeDb).
// previewChanged(key, active, value) suit le glissement d'un potentiomètre (aperçu des graphes).
// row (page d'étape, lot 5) : nombre -> ligne de réglage (SettingRow), booléen -> libellé à gauche,
// état écrit et interrupteur à droite ; la largeur est celle donnée par le parent.
Item {
    id: control
    property var descriptor: ({})
    property var confirmedValue
    property var stageValue: ({})
    property var activation: null
    property var unavailable: []
    property var dspView: null
    property bool row: false
    readonly property bool dspHighlighted: !!dspView && dspView.highlightedKeys.includes(key)
    signal edited(var value)
    signal previewChanged(string key, bool active, var value)

    readonly property string key: descriptor.key || ""
    readonly property bool isActivation: !!activation && key === activation.field
    objectName: "param-" + key
    implicitWidth: loader.item ? loader.item.implicitWidth : 0
    implicitHeight: loader.item ? loader.item.implicitHeight : 0

    Loader {
        id: loader
        sourceComponent: control.descriptor.type === "boolean" ? (control.row ? toggleRow : toggle)
                       : control.descriptor.type === "string" ? textEditor
                       : control.descriptor.type === "enum" ? selector
                       : control.row ? settingRow : knob
    }

    Component {
        id: textEditor
        Styled.TextField {
            id: field
            font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
            implicitWidth: 144
            Accessible.name: control.descriptor.label
            placeholderText: control.descriptor.label
            property var pending: null
            Binding on text { value: String(control.confirmedValue || ""); when: !field.activeFocus }
            onTextEdited: pending = text.trim()
            onEditingFinished: {
                if (pending !== null && pending !== control.confirmedValue) control.edited(pending)
                pending = null
            }
            onHoveredChanged: if (control.dspView) control.dspView.highlightControl(control.key, hovered)
        }
    }

    Component {
        id: knob
        Knob {
            enabled: control.enabled
            label: control.descriptor.label || control.key
            hint: control.descriptor.description || ""
            dspHighlighted: control.dspHighlighted
            from: control.descriptor.min
            to: control.descriptor.max
            stepSize: control.descriptor.step || 0
            defaultValue: control.descriptor["default"]
            unit: control.descriptor.unit || ""
            scale: control.descriptor.scale || "linear"
            descriptor: control.descriptor
            stageValue: control.stageValue
            confirmedValue: Number(control.confirmedValue)
            onMoved: function (value) { control.edited(value) }
            onHoveredChanged: if (control.dspView) control.dspView.highlightControl(control.key, hovered)
            onDraggingChanged: control.previewChanged(control.key, dragging, dragValue)
            onDragValueChanged: if (dragging) control.previewChanged(control.key, true, dragValue)
        }
    }
    Component {
        id: settingRow
        SettingRow {
            width: control.width
            enabled: control.enabled
            label: control.descriptor.label || control.key
            hint: control.descriptor.description || ""
            dspHighlighted: control.dspHighlighted
            from: control.descriptor.min
            to: control.descriptor.max
            stepSize: control.descriptor.step || 0
            defaultValue: control.descriptor["default"]
            unit: control.descriptor.unit || ""
            scale: control.descriptor.scale || "linear"
            descriptor: control.descriptor
            stageValue: control.stageValue
            confirmedValue: Number(control.confirmedValue)
            onMoved: function (value) { control.edited(value) }
            onHoveredChanged: if (control.dspView) control.dspView.highlightControl(control.key, hovered)
            onDraggingChanged: control.previewChanged(control.key, dragging, dragValue)
            onDragValueChanged: if (dragging) control.previewChanged(control.key, true, dragValue)
        }
    }
    Component {
        id: toggleRow
        Item {
            readonly property alias editor: rowSwitch
            readonly property string title: control.isActivation ? qsTr("État de l’étape") : control.descriptor.label || control.key
            width: control.width
            implicitHeight: Theme.controlHeight + Theme.space2
            Text {
                anchors.left: parent.left
                anchors.right: rowSwitch.left
                anchors.rightMargin: Theme.space2
                anchors.verticalCenter: parent.verticalCenter
                text: parent.title
                elide: Text.ElideRight
                color: control.enabled ? Theme.textPrimary : Theme.textSecondary
                font.pixelSize: Theme.fontNormal
                font.weight: Font.Medium
            }
            ToggleSwitch {
                id: rowSwitch
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                enabled: control.enabled
                emphasized: control.dspHighlighted
                label: ""
                Accessible.name: parent.title
                hint: control.descriptor.description || ""
                checked: control.isActivation ? Contract.active({ state: control.activation }, control.stageValue, control.unavailable)
                       : control.confirmedValue === true
                onToggled: function (value) { control.edited(control.isActivation ? value === control.activation.active : value) }
                HoverHandler {
                    onHoveredChanged: if (control.dspView) control.dspView.highlightControl(control.key, hovered)
                }
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.borderHairline }
        }
    }
    Component {
        id: toggle
        ToggleSwitch {
            enabled: control.enabled
            emphasized: control.dspHighlighted
            HoverHandler {
                onHoveredChanged: if (control.dspView) control.dspView.highlightControl(control.key, hovered)
            }
            label: control.isActivation ? Contract.activationLabel(checked)
                 : control.descriptor.label || control.key
            stateText: control.isActivation ? "" : checked ? qsTr("Active") : qsTr("Désactivée")
            hint: control.descriptor.description || ""
            checked: control.isActivation ? Contract.active({ state: control.activation }, control.stageValue, control.unavailable)
                   : control.confirmedValue === true
            onToggled: function (value) { control.edited(control.isActivation ? value === control.activation.active : value) }
        }
    }
    Component {
        id: selector
        ModelSelector {
            enabled: control.enabled
            label: control.descriptor.label || control.key
            options: control.descriptor.options || []
            optionInfo: control.descriptor.optionInfo || []
            unavailable: control.unavailable
            confirmedValue: String(control.confirmedValue)
            onSelected: function (value) { control.edited(value) }
        }
    }

    // Accès pour les tests et les panneaux : contrôle effectivement créé.
    readonly property Item editor: loader.item ? (loader.item.editor || loader.item) : null
}
