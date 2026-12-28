import "../../dsp"
import SCMixer.Style as Styled
import QtQuick
import "../../controls/Contract.js" as Contract
import QtQuick.Controls
import QtQuick.Layouts
import "../../controls"
import "../../graphs"
import ".."
import SCMixer.Theme

// EQ 3 bandes (source ou sortie) et points (une bande par point, nombre fixé par le moteur) : réponse totale
// (trait épais) et réponse de chaque bande, repère par bande avec fréquence et gain en dB ; page d'étape à deux
// colonnes (StagePage) : la courbe à gauche, à droite un groupe de réglages par bande, puis les réglages communs.
// Sur la courbe : double-clic pour poser un point, glisser pour le déplacer, molette pour sa largeur ou son Q,
// clic droit pour ajouter un point ou ouvrir les réglages de celui qui est déjà placé.
Item {
    id: page
    StageResponse {
        id: confirmedCurve
        target: page.dspTarget
        stage: page.stage
        count: 160
        settings: [page.value, page.sampleRate]
        active: page.visible && !page.insertedStep
    }
    property var chainSettings: ({})
    property bool insertedStep: false
    property bool stepBypass: false
    readonly property var insertedResponse: insertedStep && visible && curves && sampleRate > 0
        ? curves.evaluate("eqResponse", [Object.assign({}, value, {bypass: stepBypass || value.bypass}), sampleRate, confirmedCurve.count])
        : []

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
    property string stageContext: ""
    property var store: null
    property string selectedBand: ""
    // Menu contextuel du point sélectionné (clic droit, touche Menu ou Maj+F10 sur un point).
    readonly property alias pointMenu: pointMenu
    readonly property alias addPointMenu: addPointMenu
    readonly property var extraBands: descriptors.extraBands || []
    readonly property var activeBands: extraBands.filter(function (band) { return page.value[band + "Enabled"] === true; })
    readonly property string editedBand: {
        const current = activeBands.includes(selectedBand) ? selectedBand : ""
        const query = body.filterText.trim().toLowerCase()
        if (query) {
            const matches = band => pointKeys(band, true).some(key =>
                ((field(key)?.label || "") + " " + key).toLowerCase().includes(query))
            if (current && matches(current)) return current
            return activeBands.find(matches) || ""
        }
        if (columns.some(c => c.band === selectedBand)) return ""
        return current || activeBands[0] || ""
    }
    property bool commonOpen: false
    onDspTargetChanged: { selectedBand = ""; commonOpen = false }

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
    StageResponse {
        id: measured
        target: page.dspTarget
        stage: ""
        count: 160
        settings: [page.value, page.sampleRate, page.chainSettings]
        active: page.visible && !page.insertedStep && page.sampleRate > 0
        wholeChain: true
    }
    StageResponse {
        id: measuredPreview
        target: page.dspTarget
        stage: ""
        count: 160
        settings: page.sampleRate
        active: page.visible && !page.insertedStep && page.sampleRate > 0 && Object.keys(page.chainPreviewOverrides).length > 0
        wholeChain: true
        previewOverrides: page.chainPreviewOverrides
    }
    StageResponse {
        id: bandPreview
        target: page.dspTarget
        stage: page.stage
        count: 160
        settings: page.sampleRate
        active: page.visible && !page.insertedStep && !!page.dragging
        previewOverrides: page.chainPreviewOverrides
    }
    function reveal(item) { return body.reveal(item) }
    function field(key) { return descriptors.fields?.find(entry => entry.key === key); }
    function bandName(band) { return value[band + "Name"] || qsTr("Point %1").arg(extraBands.indexOf(band) + 1); }
    // Formes d'un point, limitées à celles que le moteur publie. « key » vide : cloche (aucun sélecteur actif).
    readonly property var shapes: [
        { key: "", label: qsTr("Cloche (bell)"), gain: true, width: "Bandwidth" },
        { key: "Notch", label: qsTr("Coupe-bande"), gain: false, width: "Bandwidth" },
        { key: "BandPass", label: qsTr("Passe-bande (BPF)"), gain: false, width: "Bandwidth" },
        { key: "HighPass", label: qsTr("Passe-haut"), gain: false, width: "Q", slope: true },
        { key: "LowPass", label: qsTr("Passe-bas"), gain: false, width: "Q", slope: true },
        { key: "LowShelf", label: qsTr("Plateau grave"), gain: true, width: "Q" },
        { key: "HighShelf", label: qsTr("Plateau aigu"), gain: true, width: "Q" }
    ].filter(shape => shape.key === "" || !!field((extraBands[0] || "") + shape.key))
    function shapeIndex(band) {
        const index = shapes.findIndex(shape => shape.key !== "" && value[band + shape.key] === true);
        return Math.max(0, index);
    }
    function shapeOf(band) { return shapes[shapeIndex(band)] || shapes[0]; }
    // Réglages qui agissent sur la forme du point, dans l'ordre du menu.
    // La pente (Steep) a son propre sélecteur 12 / 24 dB/oct dans EqPointEditor.
    function pointKeys(band, withName) {
        const shape = shapeOf(band);
        return (withName ? ["Name"] : []).concat(["Freq", shape.width], shape.gain ? ["Gain"] : [])
            .map(key => band + key);
    }
    // Une forme à la fois : tous les sélecteurs partent ensemble, celui de la forme choisie à true.
    function setShapeFields(change, band, index) {
        shapes.forEach((shape, i) => { if (shape.key !== "") change[band + shape.key] = i === index; });
    }
    function setShape(band, index) {
        const change = {};
        setShapeFields(change, band, index);
        dspTarget?.setFields(stage, change);
    }
    function clampTo(descriptor, number) {
        return descriptor ? Math.max(descriptor.min, Math.min(descriptor.max, number)) : number;
    }
    function setBand(band, enabled, place) {
        var next = {};
        if (enabled) {
            descriptors.fields.filter(function (field) { return field.key.indexOf(band) === 0; })
                .forEach(function (field) { next[field.key] = field["default"]; });
            if (place) {
                next[band + "Freq"] = clampTo(field(band + "Freq"), place.hz);
                next[band + "Gain"] = clampTo(field(band + "Gain"), place.db);
                setShapeFields(next, band, place.shape);
            }
            selectedBand = band;
        }
        next[band + "Enabled"] = enabled;
        dspTarget?.setFields(stage, next);
    }
    readonly property string freeBand: extraBands.find(band => !value[band + "Enabled"]) || ""
    function addPointAt(hz, db, shape = 0) {
        if (freeBand !== "") setBand(freeBand, true, { hz, db, shape });
    }
    // Molette : largeur (octaves) ou Q multipliés par 2^(1/8) par cran, dans la plage du moteur.
    function nudgeWidth(band, steps) {
        const key = band + shapeOf(band).width;
        const descriptor = field(key);
        const current = Number(value[key] ?? descriptor?.["default"]);
        if (!descriptor || !Number.isFinite(current)) return;
        dspTarget?.setFields(stage, { [key]: clampTo(descriptor, current * Math.pow(2, steps / 8)) });
    }
    function openPointMenu(band, item) {
        selectedBand = band;
        pointMenu.band = band;
        const at = item.mapToItem(page, item.width, item.height / 2);
        pointMenu.x = Math.max(0, Math.min(page.width - pointMenu.width, at.x + Theme.space1));
        pointMenu.y = Math.max(0, Math.min(page.height - pointMenu.implicitHeight, at.y));
        pointMenu.open();
    }
    readonly property real span: Math.max(12, Math.ceil((Number(value.rangeDb) + 3) / 6) * 6)
    readonly property var sections: {
        const list = [];
        for (let i = 0; i < bandRepeater.count; ++i)
            list.push(bandRepeater.itemAt(i));
        return list.concat([extra, common]);
    }
    implicitHeight: body.implicitHeight

    readonly property alias stageDsp: body.dsp
    StagePage {
        id: body
        anchors.fill: parent
        title: page.descriptors.label || ""
        context: page.stageContext
        descriptors: page.insertedStep ? Object.assign({}, page.descriptors, {state: null}) : page.descriptors
        value: page.value
        dspTarget: page.dspTarget
        stage: page.stage
        dsp: eqDsp
        resettable: !page.insertedStep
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
                    bottomDb: page.chainSettings.hp?.enabled || page.chainSettings.lp?.enabled || page.activeBands.some(function (band) { return page.shapeIndex(band) !== 0; })
                              ? Math.min(-48, -page.span) : -page.span
                    gridDb: page.span > 12 ? 6 : 3
                    emptyText: page.sampleRate > 0 ? "" : "Fréquence d'échantillonnage inconnue (moteur arrêté)"
                    series: {
                        const confirmed = page.insertedStep ? page.insertedResponse : confirmedCurve.rows;
                        var list = [
                            { points: confirmed, key: "low", color: Theme.bandLow, width: 1.5, dashed: true },
                            { points: confirmed, key: "mid", color: Theme.bandMid, width: 1.5, dashed: true },
                            { points: confirmed, key: "high", color: Theme.bandHigh, width: 1.5, dashed: true },
                            { points: page.insertedStep ? confirmed : measured.rows, key: page.insertedStep ? "db" : "mid", color: Theme.textPrimary, width: 2.5 }
                        ];
                        page.activeBands.forEach(function (band) {
                            list.push({ points: confirmed, key: band, color: Theme.warn, width: 1 });
                        });
                        if (Number.isFinite(measured.rows[0]?.side))
                            list.push({points: measured.rows, key: "side", color: Theme.bandHigh, width: 2.5});
                        for (const key of ["mid", "side"]) {
                            if (Number.isFinite(measuredPreview.rows[0]?.[key]))
                                list.push({points: measuredPreview.rows, key, color: Theme.preview, width: 1.5, dashed: true});
                        }
                        return list;
                    }
                    MouseArea {
                        objectName: "graph-eq-add-point"
                        x: responseGraph.padLeft; y: 8
                        width: responseGraph.plotW; height: responseGraph.plotH
                        enabled: !!page.client && page.freeBand !== "" && page.sampleRate > 0
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: event => {
                            if (event.button !== Qt.RightButton) return;
                            addPointMenu.hz = responseGraph.frequencyAt(x + event.x);
                            addPointMenu.db = responseGraph.dbAt(y + event.y);
                            addPointMenu.popup(responseGraph, x + event.x, y + event.y);
                        }
                        onDoubleClicked: event => {
                            if (event.button === Qt.LeftButton)
                                page.addPointAt(responseGraph.frequencyAt(x + event.x), responseGraph.dbAt(y + event.y));
                        }
                    }
                    Repeater {
                        model: page.activeBands
                        delegate: Rectangle {
                            id: point
                            required property string modelData
                            required property int index
                            readonly property string band: modelData
                            readonly property var shape: page.shapeOf(band)
                            readonly property var gain: page.field(band + "Gain")
                            readonly property var frequency: page.field(band + "Freq")
                            readonly property bool selected: page.editedBand === band
                            property point preview
                            visible: !!frequency && page.sampleRate > 0
                            objectName: "graph-point-" + band
                            // Au-dessus des poignées des bandes fixes : un point posé sur l'une d'elles reste saisissable.
                            z: 1
                            width: Theme.eqHandleSize; height: width; radius: width / 2
                            x: (pointDrag.dragging ? preview.x : responseGraph.xOf(page.value[band + "Freq"] ?? frequency?.["default"] ?? 1000)) - width / 2
                            y: (pointDrag.dragging ? preview.y : responseGraph.yOf(shape.gain ? Number(page.value[band + "Gain"] ?? 0) : 0)) - height / 2
                            color: Theme.warn
                            border.color: selected || activeFocus ? Theme.textStrong : Theme.bgInset
                            border.width: 2
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("%1, %2 : menu contextuel avec la touche Menu").arg(page.bandName(band)).arg(shape.label)
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && (event.modifiers & Qt.ShiftModifier))) {
                                    page.openPointMenu(band, point); event.accepted = true;
                                } else if (event.key === Qt.Key_Delete) {
                                    page.setBand(band, false); event.accepted = true;
                                }
                            }
                            Text {
                                anchors.centerIn: parent
                                text: String(page.extraBands.indexOf(point.band) + 1)
                                color: Theme.onAccent; font.weight: Font.DemiBold; font.pixelSize: Theme.fontCaption
                            }
                            MouseArea {
                                id: pointDrag
                                anchors.fill: parent; preventStealing: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                property bool dragging: false
                                onPressed: event => {
                                    page.selectedBand = point.band;
                                    if (event.button === Qt.RightButton) page.openPointMenu(point.band, point);
                                }
                                onPositionChanged: event => {
                                    if (!(pressedButtons & Qt.LeftButton)) return;
                                    const pt = mapToItem(responseGraph, event.x, event.y);
                                    point.preview = Qt.point(Math.max(responseGraph.padLeft, Math.min(responseGraph.padLeft + responseGraph.plotW, pt.x)),
                                                             point.shape.gain ? Math.max(8, Math.min(8 + responseGraph.plotH, pt.y)) : responseGraph.yOf(0));
                                    dragging = true;
                                }
                                onReleased: {
                                    if (!dragging) return;
                                    const change = { [point.band + "Freq"]: page.clampTo(point.frequency, responseGraph.frequencyAt(point.preview.x)) };
                                    if (point.shape.gain && point.gain) change[point.band + "Gain"] = page.clampTo(point.gain, responseGraph.dbAt(point.preview.y));
                                    page.dspTarget?.setFields(page.stage, change);
                                    dragging = false;
                                }
                                onCanceled: dragging = false
                                onWheel: wheel => { page.nudgeWidth(point.band, wheel.angleDelta.y / 120); wheel.accepted = true; }
                            }
                        }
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
                            color: modelData.color; border.color: activeFocus || page.selectedBand === band ? Theme.textStrong : Theme.bgInset; border.width: 2
                            activeFocusOnTab: true
                            Accessible.role: Accessible.Button
                            Accessible.name: page.field(band)?.label || band
                            Accessible.onPressAction: page.selectedBand = band
                            Keys.onSpacePressed: page.selectedBand = band
                            Keys.onReturnPressed: page.selectedBand = band
                            objectName: "graph-handle-" + band
                            Text { anchors.centerIn: parent; text: handle.band === "low" ? "G" : handle.band === "mid" ? "M" : "A"; color: Theme.onAccent; font.weight: Font.DemiBold; font.pixelSize: Theme.fontCaption }
                            MouseArea {
                                id: drag
                                onPressed: page.selectedBand = handle.band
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
                        return list;
                    }
                }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: page.insertedStep
                        ? qsTr("Trait épais · réponse de l’égaliseur. Traits fins · réponse des bandes.")
                        : measured.error || measuredPreview.error || qsTr("Traits épais · chaîne mesurée, centre et côtés. Traits fins · contributions théoriques des bandes de l’égaliseur.")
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
            columns: 1
            columnSpacing: Theme.space3
            Repeater {
                id: bandRepeater
                model: page.columns
                delegate: StageControls {
                    dspLibrary: page.dspLibrary
                    required property var modelData
                    objectName: "eq-" + modelData.band
                    expanded: page.selectedBand === modelData.band || body.filterText.trim() !== ""
                    toggleSection: () => { page.selectedBand = page.selectedBand === modelData.band ? "" : modelData.band }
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
        Flow {
            Layout.fillWidth: true
            visible: page.extraBands.length > 0
            spacing: Theme.space2
            Text {
                height: Theme.subtleHeight
                verticalAlignment: Text.AlignVCenter
                text: qsTr("Points (%1 au plus) · double-clic sur la courbe pour en poser un").arg(page.extraBands.length)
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
                label: qsTr("Ajouter un point")
                enabled: !!page.client && page.freeBand !== ""
                onClicked: page.setBand(page.freeBand, true)
            }
        }
        EqPointEditor {
            id: extra
            objectName: "eq-extra-band"
            eqPage: page
            band: page.editedBand
            dspLibrary: page.dspLibrary
            Layout.fillWidth: true
            visible: page.editedBand !== ""
            client: page.client
            dspTarget: page.dspTarget
            stage: page.stage
            value: page.value
            descriptors: page.descriptors
            dspView: eqDsp
            filter: body.filterText
        }
        Text {
            objectName: "eq-bandpass-description"
            visible: extra.visible && page.shapeOf(page.editedBand).key === "BandPass"
            Layout.fillWidth: true
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.Wrap
            text: page.field(page.editedBand + "BandPass")?.description || ""
        }
        StageControls {
            dspLibrary: page.dspLibrary
            id: common
            objectName: "eq-common"
            expanded: page.commonOpen || body.filterText.trim() !== ""
            toggleSection: () => { page.commonOpen = !page.commonOpen }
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
            readonly property var commonKeys: ["rangeDb", "lowMidFreq", "midHighFreq", "controlLag"]
            keys: page.insertedStep ? commonKeys : ["bypass"].concat(commonKeys)
            hideState: true
            filter: body.filterText
            resettable: !page.insertedStep
            resetHint: qsTr("Réinitialiser les bandes et les réglages communs de l’égaliseur")
            docs: page.docs
        }
    }
    LaneMapMenu {
        id: addPointMenu
        objectName: "eq-add-point-menu"
        property real hz: 0
        property real db: 0
        Instantiator {
            model: page.shapes
            delegate: LaneMapMenuItem {
                required property int index
                required property var modelData
                text: modelData.label
                onTriggered: page.addPointAt(addPointMenu.hz, addPointMenu.db, index)
            }
            onObjectAdded: (index, object) => addPointMenu.insertItem(index, object)
            onObjectRemoved: (index, object) => addPointMenu.removeItem(object)
        }
    }
    Popup {
        id: pointMenu
        objectName: "eq-point-menu"
        property string band: ""
        width: Math.min(page.width, Theme.eqPointMenuWidth)
        padding: Theme.space2
        modal: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        // Le point a pu être retiré (menu, clavier ou autre vue) : le menu se ferme.
        readonly property bool alive: band !== "" && page.value[band + "Enabled"] === true
        onAliveChanged: if (!alive) close()
        background: Rectangle {
            radius: Theme.radiusSmall
            color: Theme.bgRaised
            border.color: Theme.borderStrong
        }
        contentItem: Loader {
            active: pointMenu.visible && pointMenu.alive
            sourceComponent: EqPointEditor {
                objectName: "eq-point-menu-editor"
                eqPage: page
                showName: false
                band: pointMenu.band
                collapsible: false
                dspLibrary: page.dspLibrary
                client: page.client
                dspTarget: page.dspTarget
                stage: page.stage
                value: page.value
                descriptors: page.descriptors
                dspView: eqDsp
            }
        }
    }
}
