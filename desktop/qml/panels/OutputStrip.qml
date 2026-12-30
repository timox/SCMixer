import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../dsp"
import "../controls"
import SCMixer.Theme
import "../controls/Contract.js" as Contract

// Tranche d'une sortie (Master ou Cue) en carte : en-tête, paire de sortie en lecture seule, mini-chaîne,
// fader et vumètres L/R, champs gain et crête, accès aux traitements ; « Copier Master → Cue » sur la tranche Cue.
// La paire de sortie est déclarée à TimoxVasio comme sortie de scsynth (audit V-05) : le routage se fait
// dans TimoxVasio, elle n'est donc pas modifiable ici. L'affichage suit l'état confirmé.
Rectangle {
    id: strip
    property var dspLibrary: null
    required property var resource
    property var store: null
    property string output: "master"
    signal processingRequested(string stage)
    signal routingRequested()

    readonly property var value: store ? (output === "master" ? store.master : store.cue) : ({})
    readonly property var meterModel: store?.meterModel(output) ?? null
    readonly property string mixStage: Contract.mixStage(store?.parameters.output)
    readonly property var volume: Contract.field(store ? store.parameters : ({}), "output", mixStage, "volume") || ({})
    readonly property int firstChannel: store?.outputChannels[output] ?? 0
    readonly property var peaks: ["left","right"].map(c => meterModel?.levels[c]?.peakDb).filter(Number.isFinite)

    objectName: "output-strip-" + output
    implicitWidth: Theme.outputStripWidth
    implicitHeight: contentLayout.implicitHeight + 2 * contentLayout.anchors.margins
    readonly property real minimumContentHeight: contentLayout.Layout.minimumHeight + 2 * contentLayout.anchors.margins
    color: Theme.bgSurface
    radius: Theme.radiusCard
    border.color: Theme.borderStrong

    ColumnLayout {
        id: contentLayout
        anchors.fill: parent
        anchors.margins: Theme.space3
        spacing: Theme.space2
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space2
            GraphBadge { kind: "output" }
            Text {
                Layout.fillWidth: true
                text: strip.output === "master" ? "Master" : "Cue"
                color: Theme.textStrong; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            ClipIndicator { store: strip.store; output: strip.output }
            Badge { tone: "out"; text: qsTr("2 ch"); Accessible.name: qsTr("2 canaux") }
        }
        // Paire de sortie en lecture seule : cadenas, « Sorties 1–2 », lien vers le routage.
        RowLayout {
            objectName: "output-channel-pair-" + strip.output
            Layout.fillWidth: true
            spacing: Theme.space1
            Item {
                id: lock
                implicitWidth: Theme.fontMonoSmall; implicitHeight: Theme.fontMonoSmall
                Accessible.ignored: true
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width * 0.6; height: parent.height * 0.7
                    radius: width / 2
                    color: "transparent"; border.color: Theme.textMuted
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    width: parent.width; height: parent.height * 0.55
                    radius: Theme.radiusHair
                    color: Theme.textMuted
                }
            }
            Text {
                Layout.fillWidth: true
                readonly property string only: strip.store?.engine?.audioSelection?.only || ""
                text: only ? (only === strip.output ? qsTr("Sorties 1–2") : qsTr("Sans sortie ASIO")) : strip.firstChannel ? qsTr("Sorties %1–%2").arg(strip.firstChannel).arg(strip.firstChannel + 1) : "—"
                elide: Text.ElideRight
                color: Theme.textMuted
                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                Accessible.name: text + qsTr(", lecture seule")
            }
        }
        AbstractButton {
            id: routingLink
            objectName: "output-routing-link"
            Layout.fillWidth: true
            implicitHeight: linkText.implicitHeight
            hoverEnabled: true
            Accessible.name: qsTr("Sorties physiques")
            Accessible.description: ["asio", "wasapi"].includes(strip.store?.engine?.audioBackend) ? qsTr("Routage direct") : strip.store?.engine?.audioBackend === "pipewire" ? qsTr("Reliez les ports de sortie dans PipeWire.") : qsTr("La paire de sortie se règle dans le routage TimoxVasio. Ouvre le panneau Routage, en lecture seule.")
            Styled.ToolTip.visible: hovered || visualFocus
            Styled.ToolTip.text: Accessible.description
            onClicked: strip.routingRequested()
            contentItem: Text {
                id: linkText
                text: routingLink.Accessible.name
                elide: Text.ElideRight
                color: Theme.accent
                font.pixelSize: Theme.fontCaption
                font.underline: routingLink.hovered || routingLink.visualFocus
            }
            background: Rectangle {
                color: "transparent"; radius: Theme.radiusTag
                border.width: routingLink.visualFocus ? Theme.focusRingWidth : 0
                border.color: Theme.focusRing
            }
        }
        StripChainMap {
            Layout.fillWidth: true; resource: strip.resource; settings: strip.value
            onPicked: stage => strip.processingRequested(stage)
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
        StripLevels {
            dspView: mixSheet
            Layout.fillWidth: true; Layout.fillHeight: true
            faderName: "fader-output-volume"
            descriptor: strip.volume; value: strip.value[strip.mixStage]; meterModel: strip.meterModel
            peakDb: strip.peaks.length ? Math.max(...strip.peaks) : undefined
            channels: [{id:"left",displayName:qsTr("Gauche")},{id:"right",displayName:qsTr("Droite")}]
            onMoved: v => strip.resource?.setField(strip.mixStage,"volume",v)
        }
        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.space1
            ActionButton {
                objectName: "button-processing"; Layout.fillWidth: true
                variant: "subtle"
                label: qsTr("Couloirs")
                Accessible.name: qsTr("Ouvrir les traitements de %1").arg(strip.output === "master" ? "Master" : "Cue")
                onClicked: strip.processingRequested("")
            }
            DspSheetButton {
                id: mixSheet
                dspLibrary: strip.dspLibrary; descriptors: strip.store?.parameters.output?.[strip.mixStage] || ({})
                value: strip.value[strip.mixStage] || ({}); stage: strip.mixStage; dspTarget: strip.resource
                context: ({width:2,targetLabel:strip.output}); visible: available
            }
        }
        Item {
            Layout.fillWidth: true
            implicitHeight: copyMaster.implicitHeight
            ActionButton {
                id: copyMaster
                objectName: "button-copy-master"
                width: parent.width
                variant: "subtle"
                visible: strip.output === "cue"
                label: qsTr("Copier Master → Cue")
                onClicked: strip.resource?.copyMasterToCue()
            }
        }
    }
}
