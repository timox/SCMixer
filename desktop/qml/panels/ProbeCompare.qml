pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "ProbeAnalysis.js" as Analysis

Styled.Dialog {
    id: panel
    required property var view
    property string first: ""
    property string second: ""
    property var snapshot: null
    readonly property var choices: visible ? view.spectrumWanted.filter(k => k !== first) : []
    readonly property var a: snapshot ? snapshot.a : visible && view.spectrumWanted.includes(first) ? view.spectra[first] : null
    readonly property var b: snapshot ? snapshot.b : visible && choices.includes(second) ? view.spectra[second] : null
    readonly property var comparison: Analysis.compareBands(a?.bands,b?.bands)
    readonly property var frequencies: snapshot ? snapshot.hz : view.spectrumBandsHz
    function showFor(point) {
        first = point
        second = ""
        snapshot = null
        open()
    }
    function describe(key) {
        const parts = key.split("@")
        const lane = view.lanes.find(l => l.id === parts[0])
        const step = lane?.steps.find(s => s.id === parts[1]?.split("#")[0])
        return (lane?.name || parts[0]) + " · " + (step ? view.title(lane,step) : qsTr("Entrée")) + " · " + key
    }
    function value(n) { return Number.isFinite(n) ? n.toLocaleString(Qt.locale(),"f",2) : "—" }
    function delta(x,y) { return Number.isFinite(x) && Number.isFinite(y) ? value(y-x) : "—" }
    parent: Overlay.overlay
    anchors.centerIn: parent
    title: qsTr("Comparer deux sondes")
    help: qsTr("Dernières fenêtres reçues, sans alignement audio. Le recouvrement décrit la répartition des énergies du signal moyen. Il ne prouve pas un masquage.")
    onClosed: snapshot = null
    contentItem: ColumnLayout {
        Label {
            Layout.fillWidth: true
            color: Theme.accent
            text: "A · " + panel.describe(panel.first)
            textFormat: Text.PlainText
            wrapMode: Text.WrapAnywhere
        }
        Styled.ComboBox {
            id: selector
            Layout.fillWidth: true
            enabled: panel.choices.length > 0 && !panel.snapshot
            model: panel.choices.map(k => panel.describe(k))
            currentIndex: panel.choices.indexOf(panel.second)
            displayText: currentIndex < 0 ? qsTr("B · Choisir une autre sonde…") : "B · " + currentText
            onActivated: index => panel.second = panel.choices[index]
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            textFormat: Text.PlainText
            color: Theme.textPrimary
            text: !panel.choices.length && !panel.snapshot ? qsTr("Ajoutez une seconde mesure sur un lien.")
                : !panel.a || !panel.b ? qsTr("En attente des deux mesures")
                : qsTr("Réception B − A · %1 ms").arg(panel.b.receivedAt-panel.a.receivedAt)
                  + (panel.a.invalidSignal || panel.b.invalidSignal ? qsTr(" · Signal invalide détecté") : "")
        }
        RowLayout {
            visible: !!panel.a && !!panel.b
            Label { Layout.fillWidth: true; text: qsTr("Mesure"); color: Theme.textSecondary }
            Repeater {
                model: ["A","B","B − A"]
                delegate: Label { required property string modelData; Layout.preferredWidth: 68; horizontalAlignment: Text.AlignRight; text: modelData; color: Theme.accent }
            }
        }
        Repeater {
            model: panel.a && panel.b ? [["Crête dBFS","peakDb"],["TP dBTP","truePeakDbtp"],["RMS dBFS","rmsDb"],["Crête/RMS dB","crestDb"],
                ["LUFS M","momentaryLufs"],["Corrélation","correlation"],["Centre Hz","centroid"],["Dominante Hz","dominant"],["Variation %","change"]] : []
            delegate: RowLayout {
                id: metric
                required property var modelData
                readonly property var leftValue: panel.a?.[modelData[1]]
                readonly property var rightValue: panel.b?.[modelData[1]]
                Label { Layout.fillWidth: true; text: metric.modelData[0]; elide: Text.ElideRight; color: Theme.textPrimary }
                Repeater {
                    model: [panel.value(metric.leftValue),panel.value(metric.rightValue),panel.delta(metric.leftValue,metric.rightValue)]
                    delegate: Label { required property string modelData; Layout.preferredWidth: 68; horizontalAlignment: Text.AlignRight; text: modelData; color: Theme.textPrimary }
                }
            }
        }
        Label {
            Layout.fillWidth: true
            color: Theme.accent
            wrapMode: Text.Wrap
            text: !panel.comparison ? qsTr("Recouvrement indisponible")
                : qsTr("Recouvrement spectral · %1 %").arg(panel.value(panel.comparison.percent))
                + (panel.comparison.strongest >= 0 && panel.frequencies.length === 31 ? qsTr(" · bande principale %1 Hz").arg(panel.frequencies[panel.comparison.strongest]) : "")
        }
        RowLayout {
            Layout.fillWidth: true
            Label { text: qsTr("Bande"); color: Theme.textSecondary }
            Styled.ComboBox {
                id: band
                Layout.fillWidth: true
                model: Array.from(panel.frequencies).map(hz => hz + " Hz")
                enabled: !!panel.a && !!panel.b
            }
            Label {
                color: Theme.textPrimary
                text: "A " + panel.value(panel.a?.bands[band.currentIndex]) + "   B " + panel.value(panel.b?.bands[band.currentIndex]) + " dB"
            }
        }
        Styled.Button {
            enabled: !!panel.snapshot || (!!panel.a && !!panel.b)
            text: panel.snapshot ? qsTr("Reprendre") : qsTr("Figer les deux fenêtres")
            onClicked: panel.snapshot = panel.snapshot ? null : {a:panel.a,b:panel.b,hz:panel.frequencies}
        }
    }
}
