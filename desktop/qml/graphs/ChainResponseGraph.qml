import QtQuick
import QtQuick.Layouts
import "../controls"
import "ChainResponse.js" as ChainResponse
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

    implicitHeight: expanded ? 260 : disclosure.implicitHeight

    ColumnLayout {
        width: parent.width
        height: view.expanded ? parent.height : implicitHeight
        spacing: 4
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
                Rectangle { Layout.preferredWidth: 18; Layout.preferredHeight: 1; color: Theme.dim }
                Text { text: qsTr("0 dB"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
                Rectangle { Layout.preferredWidth: 18; Layout.preferredHeight: 2; color: Theme.accent }
                Text { text: view.isSource ? qsTr("Chaîne") : qsTr("Centre (M)"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
                Rectangle { visible: !view.isSource; Layout.preferredWidth: 18; Layout.preferredHeight: 2; color: Theme.bandHigh }
                Text { visible: !view.isSource; text: qsTr("Côtés (S)"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
                Rectangle { visible: view.preview.mid.length > 0; Layout.preferredWidth: 18; Layout.preferredHeight: 2; color: Theme.preview }
                Text { visible: view.preview.mid.length > 0; text: qsTr("Aperçu"); color: Theme.dim; font.pixelSize: Theme.fontSmall }
            }
        }
        Rectangle {
            visible: view.expanded
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
            FrequencyGraph {
                objectName: "graph-chain-response"
                anchors.fill: parent
                anchors.margins: 6
                topDb: 6
                bottomDb: -60
                emptyText: view.sampleRate <= 0 ? qsTr("Démarrer le moteur pour calculer la réponse")
                    : (view.confirmed.mid.length === 0 ? view.confirmed.notice : "")
                series: {
                    if (view.confirmed.mid.length === 0)
                        return [];
                    var lines = [
                        { points: view.confirmed.mid.map(function (point) { return { hz: point.hz, db: 0 }; }), key: "db", color: Theme.dim, width: 1, dashed: true },
                        { points: view.confirmed.mid, key: "db", color: Theme.accent, width: 2.5 }
                    ];
                    if (!view.isSource)
                        lines.push({ points: view.confirmed.side, key: "db", color: Theme.bandHigh, width: 2 });
                    if (view.hasPreview && view.preview.mid.length > 0) {
                        lines.push({ points: view.preview.mid, key: "db", color: Theme.preview, width: 1.5, dashed: true });
                        if (!view.isSource)
                            lines.push({ points: view.preview.side, key: "db", color: Theme.preview, width: 1, dashed: true });
                    }
                    return lines;
                }
            }
        }
    }
}
