import QtQuick
import SCMixer.Style as Styled
import "../graphs"
import "../graphs/ResponseScale.js" as ResponseScale
import QtQuick.Layouts
import "../controls"
import "../graphs/ChainResponse.js" as ChainResponse
import SCMixer.Theme

Item {
    id: view
    property var target: null
    StageResponse {
        id: response
        target: view.target
        stage: ""
        wholeChain: true
        count: 160
        settings: [view.processing, view.variants, view.parameters, view.sampleRate]
        active: view.visible && view.expanded
    }
    property var processing: ({})
    property var variants: ({})
    property var parameters: ({})
    property var curves: null
    property real sampleRate: 0
    property bool isSource: true
    property var previewOverrides: ({})
    property bool expanded: true

    readonly property bool hasPreview: Object.keys(previewOverrides).length > 0
    readonly property var emptyCurve: ({ mid: [], side: [], notice: "" })
    readonly property var confirmed: expanded ? ChainResponse.frequencyResponse(processing, parameters, isSource, curves, sampleRate, 160, ({}), variants, response.rows) : emptyCurve
    readonly property var preview: expanded && hasPreview
        ? ChainResponse.frequencyResponse(processing, parameters, isSource, curves, sampleRate, 160, previewOverrides, variants) : emptyCurve

    implicitHeight: expanded ? Theme.responseHeight : disclosure.implicitHeight

    ColumnLayout {
        width: parent.width
        height: view.expanded ? parent.height : implicitHeight
        spacing: Theme.graphControlGap
        RowLayout {
            Layout.fillWidth: true
            SectionButton {
                id: disclosure
                objectName: "button-chain-response"
                title: qsTr("Courbe des filtres et de l’égaliseur")
                expanded: view.expanded
                onClicked: view.expanded = !view.expanded
            }
            Item { Layout.fillWidth: true }
            Text {
                visible: view.expanded && view.confirmed.mid.length > 0 && text !== ""
                text: view.confirmed.notice
                color: Theme.dim
                font.pixelSize: Theme.fontSmall
            }
            RowLayout {
                visible: view.expanded && view.confirmed.mid.length > 0
                Rectangle { Layout.preferredWidth: Theme.responseLegendWidth; Layout.preferredHeight: Theme.graphFocusStroke; color: Theme.dim }
                Text { text: qsTr("0 dB"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
                Rectangle { Layout.preferredWidth: Theme.responseLegendWidth; Layout.preferredHeight: Theme.graphStroke; color: Theme.accent }
                Text { text: view.isSource ? qsTr("Chaîne") : qsTr("Centre (M)"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
                Rectangle { visible: !view.isSource; Layout.preferredWidth: Theme.responseLegendWidth; Layout.preferredHeight: Theme.graphStroke; color: Theme.bandHigh }
                Text { visible: !view.isSource; text: qsTr("Côtés (S)"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
                Rectangle { visible: view.preview.mid.length > 0; Layout.preferredWidth: Theme.responseLegendWidth; Layout.preferredHeight: Theme.graphStroke; color: Theme.preview }
                Text { visible: view.preview.mid.length > 0; text: qsTr("Aperçu"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
            }
        }
        Styled.ComboBox {
            id: scaleChoice
            visible: view.expanded
            Layout.alignment: Qt.AlignRight
            Accessible.name: qsTr("Échelle de la réponse en fréquence")
            model: [qsTr("Ajustée"), qsTr("±12 dB"), qsTr("±24 dB"), qsTr("+6 / −60 dB")]
        }
        Rectangle {
            visible: view.expanded
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
            FrequencyGraph {
                objectName: "graph-chain-response"
                anchors.fill: parent
                anchors.margins: Theme.responseInset
                readonly property var limits: ResponseScale.bounds(series, ["auto", "12", "24", "wide"][scaleChoice.currentIndex])
                topDb: limits.top
                bottomDb: limits.bottom
                emptyText: view.sampleRate <= 0 ? qsTr("Démarrer le moteur pour calculer la réponse")
                    : (view.confirmed.mid.length === 0 ? view.confirmed.notice : "")
                series: {
                    if (view.confirmed.mid.length === 0)
                        return [];
                    var lines = [
                        { points: view.confirmed.mid.map(function (point) { return { hz: point.hz, db: 0 }; }), key: "db", color: Theme.controlBorder, width: Theme.graphFocusStroke },
                        { points: view.confirmed.mid, key: "db", color: Theme.accent, width: Theme.responseChainStroke }
                    ];
                    if (!view.isSource)
                        lines.push({ points: view.confirmed.side, key: "db", color: Theme.bandHigh, width: Theme.graphStroke });
                    if (view.hasPreview && view.preview.mid.length > 0) {
                        lines.push({ points: view.preview.mid, key: "db", color: Theme.preview, width: Theme.graphFocusStroke, dashed: true });
                        if (!view.isSource)
                            lines.push({ points: view.preview.side, key: "db", color: Theme.preview, width: Theme.graphFrameStroke, dashed: true });
                    }
                    return lines;
                }
            }
        }
    }
}
