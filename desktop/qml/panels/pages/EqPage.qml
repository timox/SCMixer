import "../../dsp"
import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import SCMixer.Theme

// EQ 3 bandes (source ou sortie) : réponse totale (trait épais) et réponse de chaque bande (couleur de
// bande), repère par bande avec fréquence et gain en dB ; une colonne de réglages par bande sous le
// graphe, puis les réglages communs. Les colonnes envoient les modifications de leur bande sur le même chemin.
Item {
    id: page
    StageResponse {
        id: confirmedCurve
        target: page.dspTarget
        stage: page.stage
        count: 160
        settings: [page.value, page.sampleRate]
        active: page.visible
    }
    required property string stage
    property var dspLibrary: null
    property var dspTarget: null
    property var client: null
    property var curves: null
    property var descriptors: ({ fields: [] })
    property var value: ({})
    property real sampleRate: 0
    property var docs: []
    property var context: ({})
    property string selectedBand: ""
    readonly property var extraBands: descriptors.extraBands || []
    readonly property var activeBands: extraBands.filter(function (band) { return page.value[band + "Enabled"] === true; })
    readonly property string editedBand: activeBands.indexOf(selectedBand) >= 0 ? selectedBand : (activeBands[0] || "")

    readonly property var columns: [
        { band: "low", color: Theme.bandLow, keys: ["low", "lowMute", "lowSolo", "lowFreq", "lowRs", "lowMul", "lowAdd"] },
        { band: "mid", color: Theme.bandMid, keys: ["mid", "midMute", "midSolo", "midFreq", "midRq", "midMul", "midAdd"] },
        { band: "high", color: Theme.bandHigh, keys: ["high", "highMute", "highSolo", "highFreq", "highRs", "highMul", "highAdd"] }
    ]
    // Aperçu : réglages confirmés avec la position en cours de la colonne qui glisse.
    readonly property var dragging: {
        for (var i = 0; i < bandRepeater.count; ++i) {
            var c = bandRepeater.itemAt(i);
            if (c && c.dragging)
                return c;
        }
        return extra.dragging ? extra : (common.dragging ? common : null);
    }
    readonly property var chainPreviewOverrides: dragging ? ({ [stage]: dragging.preview }) : ({})
    function response(v) { return curves && sampleRate > 0 ? curves.evaluate("eqResponse", [v, sampleRate, 160]) : []; }
    function field(key) { return descriptors.fields?.find(entry => entry.key === key); }
    function bandLabel(v, band) {
        return (field(band)?.label || band) + " " + Theme.formatValue(v[band + "Freq"], "Hz", 0) + ", "
               + (curves.evaluate("eqBandDb", [v, band]) >= 0 ? "+" : "") + curves.evaluate("eqBandDb", [v, band]).toFixed(1) + " dB";
    }
    function bandName(band) { return value[band + "Name"] || qsTr("Bande %1").arg(extraBands.indexOf(band) + 4); }
    function shapeIndex(band) {
        if (value[band + "BandPass"]) return 2;
        return value[band + "Notch"] ? 1 : 0;
    }
    readonly property var bandPassField: field(editedBand + "BandPass")
    function setBand(band, enabled) {
        var next = {};
        if (enabled) {
            descriptors.fields.filter(function (field) { return field.key.indexOf(band) === 0; })
                .forEach(function (field) { next[field.key] = field["default"]; });
            selectedBand = band;
        }
        next[band + "Enabled"] = enabled;
        dspTarget?.setFields(stage, next);
    }
    readonly property real span: Math.max(12, Math.ceil((Number(value.rangeDb) + 3) / 6) * 6)

    implicitHeight: eqLayout.implicitHeight

    ColumnLayout {
        id: eqLayout
        anchors.fill: parent
        spacing: 10
        DspSheetButton {
            dspLibrary: page.dspLibrary
            id: eqDsp
            descriptors: page.descriptors
            value: page.value
            context: page.context
            dspTarget: page.dspTarget
            stage: page.stage
            docs: page.docs
            visible: available
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: 220
            color: Theme.panel; radius: Theme.radiusXl; border.color: Theme.line
            FrequencyGraph {
                objectName: "graph-eq"
                anchors.fill: parent
                anchors.margins: 8
                topDb: page.span
                bottomDb: page.activeBands.some(function (band) { return page.shapeIndex(band) !== 0; })
                          ? Math.min(-48, -page.span) : -page.span
                gridDb: page.span > 12 ? 6 : 3
                emptyText: page.sampleRate > 0 ? "" : "Fréquence d'échantillonnage inconnue (moteur arrêté)"
                series: {
                    var confirmed = confirmedCurve.rows;
                    var list = [
                        { points: confirmed, key: "low", color: Theme.bandLow, width: 1 },
                        { points: confirmed, key: "mid", color: Theme.bandMid, width: 1 },
                        { points: confirmed, key: "high", color: Theme.bandHigh, width: 1 },
                        { points: confirmed, key: "db", color: Theme.accent, width: 2.5 }
                    ];
                    page.activeBands.forEach(function (band) {
                        list.push({ points: confirmed, key: band, color: Theme.warn, width: 1 });
                    });
                    if (page.dragging)
                        list.push({ points: page.response(page.dragging.preview), key: "db", color: Theme.preview, width: 1.5, dashed: true });
                    return list;
                }
                markers: {
                    if (!page.curves || page.value.lowFreq === undefined)
                        return [];
                    var v = page.dragging ? page.dragging.preview : page.value;
                    var list = page.columns.map(function (c) {
                        return { hz: v[c.band + "Freq"], label: page.bandLabel(v, c.band), color: c.color };
                    });
                    page.activeBands.forEach(function (band) {
                        var hz = Math.min(v[band + "Freq"], page.sampleRate * 0.45);
                        var label = page.bandName(band);
                        list.push({ hz: hz, label: label + " " + Theme.formatValue(hz, "Hz", 0), color: Theme.warn });
                    });
                    return list;
                }
            }
        }
        Flow {
            Layout.fillWidth: true
            visible: page.extraBands.length > 0
            spacing: 6
            Text {
                height: 22
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Bandes supplémentaires")
                color: Theme.text
                font.bold: true
                font.pixelSize: Theme.fontNormal
            }
            Repeater {
                model: page.activeBands
                delegate: Toggle {
                    required property string modelData
                    label: page.bandName(modelData)
                    checked: page.editedBand === modelData
                    onToggled: page.selectedBand = modelData
                }
            }
            ActionButton {
                objectName: "eq-add-band"
                label: qsTr("Ajouter une bande")
                enabled: !!page.client && page.activeBands.length < page.extraBands.length
                onClicked: page.setBand(page.extraBands.find(function (band) { return !page.value[band + "Enabled"]; }), true)
            }
        }
        StageControls {
            dspLibrary: page.dspLibrary
            id: extra
            objectName: "eq-extra-band"
            collapsible: true
            Layout.fillWidth: true
            visible: page.editedBand !== ""
            client: page.client
            dspTarget: page.dspTarget
            stage: page.stage
            value: page.value
            descriptors: page.descriptors
            dspView: eqDsp
            title: page.bandName(page.editedBand)
            keys: ["Name", "Freq", "Bandwidth"].concat(page.shapeIndex(page.editedBand) === 0 ? ["Gain"] : [])
                .map(function (field) { return page.editedBand + field; })
            Styled.ComboBox {
                objectName: "eq-band-shape"
                Accessible.name: qsTr("Forme de la bande")
                model: [qsTr("Cloche (bell)"), qsTr("Coupe-bande")].concat(page.bandPassField ? [qsTr("Passe-bande (BPF)")] : [])
                currentIndex: page.shapeIndex(page.editedBand)
                onActivated: index => {
                    const band = page.editedBand;
                    const change = { [band + "Notch"]: index === 1 };
                    if (page.bandPassField) change[band + "BandPass"] = index === 2;
                    currentIndex = Qt.binding(() => page.shapeIndex(page.editedBand));
                    page.dspTarget?.setFields(page.stage, change);
                }
            }
            ActionButton {
                objectName: "eq-remove-band"
                label: qsTr("Retirer la bande")
                onClicked: page.setBand(page.editedBand, false)
            }
        }
        Text {
            objectName: "eq-bandpass-description"
            visible: extra.visible && page.shapeIndex(page.editedBand) === 2
            Layout.fillWidth: true
            color: Theme.dim
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.Wrap
            text: page.bandPassField?.description || ""
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Repeater {
                id: bandRepeater
                model: page.columns
                delegate: StageControls {
                    dspLibrary: page.dspLibrary
                    required property var modelData
                    objectName: "eq-" + modelData.band
                    collapsible: true
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    client: page.client
                    title: page.field(modelData.band)?.label || modelData.band
                    titleColor: modelData.color
                    dspTarget: page.dspTarget
                    stage: page.stage
                    value: page.value
                    descriptors: page.descriptors
                    dspView: eqDsp
                    keys: modelData.keys
                }
            }
            StageControls {
                dspLibrary: page.dspLibrary
                id: common
                objectName: "eq-common"
                collapsible: true
                Layout.preferredWidth: 1
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                client: page.client
                title: qsTr("Réglages communs")
                dspTarget: page.dspTarget
                stage: page.stage
                value: page.value
                descriptors: page.descriptors
                dspView: eqDsp
                keys: ["rangeDb", "lowMidFreq", "midHighFreq", "controlLag"]
                resettable: true
                resetHint: qsTr("Réinitialiser tout l’égaliseur")
                docs: page.docs
            }
        }
    }
}
