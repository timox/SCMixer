import QtQuick
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import SCMixer.Viz
import "../controls"

ColumnLayout {
    id: panel
    required property var source
    required property var dspTarget
    required property var waveformStream
    required property bool canAcquire
    property bool stretch: false
    readonly property bool vizEnabled: canAcquire && !!source && source.vizEnabled === true
    readonly property string subtitle: {
        const name = source?.displayName || source?.name || ""
        return loader.item ? name + " · " + loader.item.status : name
    }
    function toggleEnabled(value) {
        waveformError.text = ""
        dspTarget?.setVizEnabled(value)
    }
    onDspTargetChanged: if (waveformError) waveformError.text = ""
    Connections {
        target: panel.dspTarget || null
        function onFailed(stage, message) {
            if (stage === "viz") waveformError.text = message;
        }
    }
    Rectangle {
        Layout.fillWidth: true
        Layout.fillHeight: panel.stretch
        implicitHeight: stoppedControls.implicitHeight
        visible: !!panel.source && !panel.vizEnabled
        color: panel.stretch ? Theme.bgCanvas : "transparent"
        Column {
            id: stoppedControls
            anchors.centerIn: parent
            spacing: Theme.graphControlGap
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                color: Theme.textSecondary
                text: panel.canAcquire ? qsTr("L’onde de %1 n’est pas collectée").arg(panel.source?.displayName || panel.source?.name || "") : qsTr("Disponible quand le moteur tourne")
            }
            ToggleSwitch {
                objectName: "button-waveform"
                anchors.horizontalCenter: parent.horizontalCenter
                visible: panel.canAcquire
                enabled: panel.canAcquire
                label: qsTr("Afficher l’onde")
                checked: panel.vizEnabled
                onToggled: value => panel.toggleEnabled(value)
            }
        }
    }
    ErrorBanner {
        id: waveformError
        Layout.fillWidth: true
        onDismissed: text = ""
    }

    RowLayout {
        Layout.fillWidth: true
        visible: loader.active && !!panel.waveformStream?.error
        Text {
            Layout.fillWidth: true
            text: panel.waveformStream?.error ?? ""
            wrapMode: Text.Wrap
            color: Theme.stateDangerText
        }
        ActionButton {
            objectName: "reconnect-waveform"
            label: qsTr("Reconnecter l’onde")
            enabled: panel.waveformStream?.canOpen === true
            onClicked: panel.waveformStream.open()
        }
    }

    Loader {
        id: loader
        objectName: "waveform-loader"
        Layout.fillWidth: true
        Layout.preferredHeight: active ? 144 : 0
        Layout.fillHeight: panel.stretch
        active: panel.visible && panel.vizEnabled && Number.isInteger(panel.source.vizIndex) && panel.source.vizIndex >= 0
        visible: active
        sourceComponent: Rectangle {
            color: Theme.bgSurface
            border.color: Theme.borderStrong
            radius: Theme.radiusCard
            property string frozenAt: ""
            readonly property string status: wave.frozen ? qsTr("figée à %1").arg(frozenAt)
                : panel.waveformStream?.error ? qsTr("flux interrompu")
                : !panel.waveformStream?.connected || !wave.hasFrame ? qsTr("en attente de l’onde")
                : [qsTr("direct, 1 image/s"), qsTr("direct, 4 images/s"), qsTr("direct, cadence du flux")][rate.currentIndex]
            id: tracePanel
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4
                GridLayout {
                    Layout.fillWidth: true
                    columns: width < Theme.sidePanelWidth ? 3 : 6
                    columnSpacing: Theme.graphControlGap
                    Rectangle {
                        implicitWidth: liveLabel.implicitWidth + 14
                        implicitHeight: 24
                        color: Theme.bgSurface
                        border.color: wave.frozen || !wave.hasFrame ? Theme.borderStrong : Theme.accent
                        radius: Theme.radiusSmall
                        Text {
                            id: liveLabel
                            anchors.centerIn: parent
                            text: wave.frozen ? qsTr("Figée") : panel.waveformStream?.error ? qsTr("Interrompue")
                                : !panel.waveformStream?.connected || !wave.hasFrame ? qsTr("En attente") : qsTr("Direct ●")
                            color: wave.frozen || !wave.hasFrame ? Theme.textSecondary : Theme.accent
                            font.pixelSize: Theme.fontSmall
                        }
                    }
                    ActionButton {
                        objectName: "wave-freeze"
                        label: wave.frozen ? qsTr("Reprendre le direct") : qsTr("Figer l’image")
                        enabled: wave.hasFrame
                        onClicked: {
                            if (!wave.frozen) tracePanel.frozenAt = Qt.formatTime(new Date(), "HH:mm:ss")
                            wave.frozen = !wave.frozen
                        }
                    }
                    Row {
                        id: rate
                        objectName: "wave-display-rate"
                        property int currentIndex: 1
                        Repeater {
                            model: ["1 /s", "4 /s", qsTr("flux")]
                            ActionButton {
                                required property int index
                                required property string modelData
                                label: modelData
                                checked: rate.currentIndex === index
                                onClicked: rate.currentIndex = index
                            }
                        }
                    }
                    Text { text: qsTr("┄ Avant les effets"); color: Theme.textSecondary; font.pixelSize: Theme.fontSmall }
                    Text { Layout.fillWidth: true; text: qsTr("━ Après les effets"); color: Theme.accent; font.pixelSize: Theme.fontSmall }
                    ActionButton {
                        objectName: "wave-stop"
                        Layout.alignment: Qt.AlignRight
                        label: qsTr("Arrêter l’onde")
                        enabled: panel.canAcquire
                        onClicked: panel.toggleEnabled(false)
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Rectangle { anchors.fill: parent; color: Theme.bgCanvas }
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: Theme.borderStrong }
                    WaveformView {
                        id: wave
                        displayInterval: [1000, 250, 0][rate.currentIndex] ?? 250
                        anchors.fill: parent
                        stream: panel.waveformStream
                        sourceId: panel.source?.id || ""
                        sourceIndex: panel.source ? (panel.source.vizIndex ?? -1) : -1
                        preColor: Theme.textSecondary
                        postColor: Theme.accent
                        preStroke: Theme.wavePreStroke
                        postStroke: Theme.wavePostStroke
                    }
                }
            }
        }
    }
}
