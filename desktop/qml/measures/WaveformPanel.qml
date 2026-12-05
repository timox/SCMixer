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
    readonly property bool vizEnabled: !!source && source.vizEnabled === true
    onDspTargetChanged: if (waveformError) waveformError.text = ""
    Connections {
        target: panel.dspTarget || null
        function onFailed(stage, message) {
            if (stage === "viz") waveformError.text = message;
        }
    }
    Toggle {
        objectName: "button-waveform"
        visible: !!panel.source
        enabled: panel.canAcquire
        label: panel.vizEnabled ? qsTr("Arrêter l’onde en direct") : qsTr("Afficher l’onde en direct")
        hint: qsTr("Comparer le signal de cette source avant et après ses effets.")
        checked: panel.vizEnabled
        onToggled: function (enabled) {
            waveformError.text = "";
            panel.dspTarget?.setVizEnabled(enabled);
        }
    }

    ErrorBanner {
        id: waveformError
        Layout.fillWidth: true
        onDismissed: text = ""
    }

    Loader {
        objectName: "waveform-loader"
        Layout.fillWidth: true
        Layout.preferredHeight: active ? 144 : 0
        Layout.fillHeight: panel.stretch
        active: panel.visible && panel.vizEnabled && panel.source.vizIndex !== null
        visible: active
        sourceComponent: Rectangle {
            color: Theme.panel
            border.color: Theme.line
            radius: Theme.radiusXl
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 8
                spacing: 4
                Flow {
                    Layout.fillWidth: true
                    spacing: 8
                    ActionButton {
                        objectName: "wave-freeze"
                        label: wave.frozen ? qsTr("Reprendre le direct") : qsTr("Figer l’image")
                        enabled: wave.hasFrame
                        onClicked: wave.frozen = !wave.frozen
                    }
                    Styled.ComboBox {
                        id: rate
                        objectName: "wave-display-rate"
                        Accessible.name: qsTr("Cadence d’affichage de l’onde")
                        model: [qsTr("1 image/s"), qsTr("4 images/s"), qsTr("Cadence du flux")]
                        currentIndex: 1
                    }
                    Text { text: qsTr("Avant les effets"); color: Theme.signalPre; font.pixelSize: Theme.fontSmall }
                    Text { text: qsTr("Après les effets"); color: Theme.signalPost; font.pixelSize: Theme.fontSmall }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 1; color: Theme.line }
                    WaveformView {
                        id: wave
                        displayInterval: [1000, 250, 0][rate.currentIndex] ?? 250
                        anchors.fill: parent
                        stream: panel.waveformStream
                        sourceId: panel.source?.id || ""
                        sourceIndex: panel.source ? (panel.source.vizIndex ?? -1) : -1
                        preColor: Theme.signalPre
                        postColor: Theme.signalPost
                        preStroke: Theme.wavePreStroke
                        postStroke: Theme.wavePostStroke
                    }
                }
            }
        }
    }
}
