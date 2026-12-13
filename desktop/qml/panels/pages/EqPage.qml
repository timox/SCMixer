import "../../dsp"
import SCMixer.Style as Styled
import QtQuick
import "../../controls/Contract.js" as Contract
import QtQuick.Controls
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import SCMixer.Theme

// EQ 3 bandes (source ou sortie) : réponse totale (trait épais) et réponse de chaque bande (couleur de
// bande), repère par bande avec fréquence et gain en dB ; page d'étape à deux colonnes (StagePage) :
// la courbe à gauche, à droite un groupe de réglages par bande, les coupures, puis les réglages communs.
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
    property string stageContext: ""
    property var store: null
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
    function settingsForStage(stage) { return filters?.settingsForStage(stage) || null }
    function reveal(item) { return body.reveal(item) }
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
    readonly property var sections: {
        const list = [];
        for (let i = 0; i < bandRepeater.count; ++i)
            list.push(bandRepeater.itemAt(i));
        return list.concat(filters?.sections || [], [extra, common]);
    }
    Binding { target: page.filters; property: "filter"; value: body.filterText; when: !!page.filters }

    implicitHeight: body.implicitHeight

    StagePage {
        id: body
        anchors.fill: parent
        title: page.descriptors.label || ""
        context: page.stageContext
        descriptors: page.descriptors
        value: page.value
        dspTarget: page.dspTarget
        stage: page.stage
        dsp: eqDsp
        store: page.store
        sections: page.sections
        graph: Rectangle {
            anchors.fill: parent
            color: Theme.bgSurface; radius: Theme.radiusCard; border.color: Theme.borderStrong
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.space3
                spacing: Theme.space2
                RowLayout {
                    spacing: Theme.space2
                    Text { text: qsTr("Réponse en fréquence"); color: Theme.textStrong; font.pixelSize: Theme.fontTitle; font.weight: Font.DemiBold }
                    Badge { visible: measured.rows.length > 0; text: qsTr("mesurée") }
                }
                FrequencyGraph {
                    id: responseGraph
                    objectName: "graph-eq"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    topDb: page.span
                    bottomDb: page.filters || page.activeBands.some(function (band) { return page.shapeIndex(band) !== 0; })
                              ? Math.min(-48, -page.span) : -page.span
                    gridDb: page.span > 12 ? 6 : 3
                    emptyText: page.sampleRate > 0 ? "" : "Fréquence d'échantillonnage inconnue (moteur arrêté)"
                    series: {
                        var confirmed = confirmedCurve.rows;
                        var list = [
                            { points: confirmed, key: "low", color: Theme.bandLow, width: 1.5, dashed: true },
                            { points: confirmed, key: "mid", color: Theme.bandMid, width: 1.5, dashed: true },
                            { points: confirmed, key: "high", color: Theme.bandHigh, width: 1.5, dashed: true },
                            { points: measured.rows, key: "mid", color: Theme.textPrimary, width: 2.5 }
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
                    Repeater {
                        model: page.columns
                        delegate: Rectangle {
                            id: handle
                            required property var modelData
                            readonly property string band: modelData.band
                            readonly property var gain: page.field(band)
                            readonly property var frequency: page.field(band + "Freq")
                            visible: !!gain && !!frequency && page.sampleRate > 0
                            property point preview
                            width: Theme.eqHandleSize; height: width; radius: width/2
                            x: (drag.dragging ? preview.x : responseGraph.xOf(page.value[band+"Freq"] ?? frequency?.min ?? 20)) - width/2
                            y: (drag.dragging ? preview.y : responseGraph.yOf(Contract.played(gain,page.value,page.value[band])?.value ?? 0)) - height/2
                            color: modelData.color; border.color: Theme.bgInset; border.width: 2
                            objectName: "graph-handle-" + band
                            Text { anchors.centerIn: parent; text: handle.band === "low" ? "G" : handle.band === "mid" ? "M" : "A"; color: Theme.onAccent; font.weight: Font.DemiBold; font.pixelSize: Theme.fontCaption }
                            MouseArea {
                                id: drag
                                anchors.fill: parent; preventStealing: true
                                property bool dragging: false
                                onPositionChanged: event => {
                                    if (!pressed) return
                                    const pt = mapToItem(responseGraph,event.x,event.y)
                                    handle.preview = Qt.point(Math.max(responseGraph.padLeft,Math.min(responseGraph.padLeft+responseGraph.plotW,pt.x)),
                                                              Math.max(8,Math.min(8+responseGraph.plotH,pt.y)))
                                    dragging = true
                                }
                                onReleased: {
                                    if (!dragging) return
                                    const hz = responseGraph.frequencyAt(handle.preview.x)
                                    const value = Contract.stored(handle.gain,page.value,responseGraph.dbAt(handle.preview.y))
                                    if (Number.isFinite(value)) page.dspTarget?.setFields(page.stage,{
                                        [handle.band]:Math.max(handle.gain.min,Math.min(handle.gain.max,value)),
                                        [handle.band+"Freq"]:Math.max(handle.frequency.min,Math.min(handle.frequency.max,hz))})
                                    dragging = false
                                }
                                onCanceled: dragging = false
                            }
                        }
                    }
                    markers: {
                        const marks = page.dragging && bandPreview.markers.length ? bandPreview.markers : confirmedCurve.markers;
                        const list = marks.map(mark => {
                            const column = page.columns.find(c => c.band === mark.key);
                            const name = column ? (page.field(mark.key)?.label || mark.key) : page.bandName(mark.key);
                            const gain = Number.isFinite(mark.db) ? ", " + (mark.db >= 0 ? "+" : "") + Theme.decimal(mark.db, 1) + " dB" : "";
                            return {hz: mark.hz, label: name + " " + Theme.formatValue(mark.hz, "Hz", 0) + gain,
                                    color: column?.color || Theme.warn};
                        });
                        return list.concat(page.filters?.markers || []);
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
            }
        }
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
        GridLayout {
            Layout.fillWidth: true
            columns: Math.max(1, Math.min(3, Math.floor(width / 230)))
            columnSpacing: Theme.space3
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
                    filter: body.filterText
                }
            }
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
            spacing: Theme.space2
            Text {
                height: Theme.subtleHeight
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Bandes supplémentaires")
                color: Theme.textPrimary
                font.weight: Font.DemiBold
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
            filter: body.filterText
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
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.Wrap
            text: page.bandPassField?.description || ""
        }
        StageControls {
            dspLibrary: page.dspLibrary
            id: common
            objectName: "eq-common"
            collapsible: true
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignTop
            client: page.client
            title: qsTr("Réglages communs")
            dspTarget: page.dspTarget
            stage: page.stage
            value: page.value
            descriptors: page.descriptors
            dspView: eqDsp
            keys: ["bypass", "rangeDb", "lowMidFreq", "midHighFreq", "controlLag"]
            hideState: true
            filter: body.filterText
            resettable: true
            resetHint: qsTr("Réinitialiser les bandes et les réglages communs de l’égaliseur")
            docs: page.docs
        }
    }
}
