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
    property Component filtersComponent: null
    readonly property var filters: filterControls.item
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
    readonly property var chainPreviewOverrides: Object.assign({}, filters?.chainPreviewOverrides || {}, dragging ? ({ [stage]: dragging.preview }) : {})
    StageResponse {
        id: measured
        target: page.dspTarget
        stage: ""
        count: 160
        settings: [page.value, page.sampleRate, page.filters?.hp, page.filters?.lp]
        active: page.visible && page.sampleRate > 0
        wholeChain: true
    }
    StageResponse {
        id: measuredPreview
        target: page.dspTarget
        stage: ""
        count: 160
        settings: page.sampleRate
        active: page.visible && page.sampleRate > 0 && Object.keys(page.chainPreviewOverrides).length > 0
        wholeChain: true
        previewOverrides: page.chainPreviewOverrides
    }
    StageResponse {
        id: bandPreview
        target: page.dspTarget
        stage: page.stage
        count: 160
        settings: page.sampleRate
        active: page.visible && !!page.dragging
        previewOverrides: page.chainPreviewOverrides
    }
    function field(key) { return descriptors.fields?.find(entry => entry.key === key); }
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
                bottomDb: page.filters || page.activeBands.some(function (band) { return page.shapeIndex(band) !== 0; })
                          ? Math.min(-48, -page.span) : -page.span
                gridDb: page.span > 12 ? 6 : 3
                emptyText: page.sampleRate > 0 ? "" : "Fréquence d'échantillonnage inconnue (moteur arrêté)"
                series: {
                    var confirmed = confirmedCurve.rows;
                    var list = [
                        { points: confirmed, key: "low", color: Theme.bandLow, width: 1 },
                        { points: confirmed, key: "mid", color: Theme.bandMid, width: 1 },
                        { points: confirmed, key: "high", color: Theme.bandHigh, width: 1 },
                        { points: measured.rows, key: "mid", color: Theme.accent, width: 2.5 }
                    ];
                    page.activeBands.forEach(function (band) {
                        list.push({ points: confirmed, key: band, color: Theme.warn, width: 1 });
                    });
                    if (page.filters) {
                        const cuts = page.filters.rows;
                        for (const [key, color] of [["hpDb", Theme.bandLow], ["lpDb", Theme.bandHigh]]) {
                            if (Number.isFinite(cuts[0]?.[key])) list.push({points:cuts, key, color, width:1, dashed:true});
                        }
                    }
                    if (Number.isFinite(measured.rows[0]?.side))
                        list.push({points: measured.rows, key: "side", color: Theme.bandHigh, width: 2.5});
                    for (const key of ["mid", "side"]) {
                        if (Number.isFinite(measuredPreview.rows[0]?.[key]))
                            list.push({points: measuredPreview.rows, key, color: Theme.preview, width: 1.5, dashed: true});
                    }
                    return list;
                }
                markers: {
                    const marks = page.dragging && bandPreview.markers.length ? bandPreview.markers : confirmedCurve.markers;
                    const list = marks.map(mark => {
                        const column = page.columns.find(c => c.band === mark.key);
                        const name = column ? (page.field(mark.key)?.label || mark.key) : page.bandName(mark.key);
                        const gain = Number.isFinite(mark.db) ? ", " + (mark.db >= 0 ? "+" : "") + mark.db.toFixed(1) + " dB" : "";
                        return {hz: mark.hz, label: name + " " + Theme.formatValue(mark.hz, "Hz", 0) + gain,
                                color: column?.color || Theme.warn};
                    });
                    return list.concat(page.filters?.markers || []);
                }
            }
        }
        Text {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: measured.error || measuredPreview.error || (page.filters
                  ? qsTr("Trait épais · chaîne mesurée. Traits fins · contributions théoriques des bandes et des coupures.")
                  : qsTr("Traits épais · centre et côtés mesurés. Traits fins · contributions théoriques des bandes."))
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
        }
        Loader {
            id: filterControls
            Layout.fillWidth: true
            visible: !!sourceComponent
            sourceComponent: page.filtersComponent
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
        GridLayout {
            Layout.fillWidth: true
            columns: Math.max(1, Math.min(4, Math.floor(width / 230)))
            columnSpacing: 10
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
                resetHint: qsTr("Réinitialiser les bandes et les réglages communs de l’égaliseur")
                docs: page.docs
            }
        }
    }
}
