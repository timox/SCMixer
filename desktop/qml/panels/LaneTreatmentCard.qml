pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Shapes
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"
import "LanePresentation.js" as Presentation

Button {
    id: card
    required property var controller
    required property var row
    required property var canvas
    required property var modelData
    required property int index
    // Carte d'un couloir (Couloirs § 10) : la position vient de LaneMap.js et se règle en glissant la
    // carte (dragMoved / dragEnded) ; le clic droit ouvre le menu de l'étape (menuRequested). headerOnly :
    // cartes « Compactes », choisies dans l'en-tête de la carte, jamais par le zoom.
    // Toujours sur une carte de couloir depuis le retrait de la présentation Rangées.
    property bool mapped: true
    property bool headerOnly: false
    signal menuRequested(var item, point position)
    signal dragMoved(point delta)
    signal dragEnded(bool commit)
    readonly property var lane: card.row?.lane
    readonly property var anchorsAfter: card.row?.owner?.moveTargets?.[modelData.id] || []
    objectName: "lane-step-" + modelData.id
    width: card.canvas?.cardWidth || Theme.laneCardWidth
    height: card.headerOnly ? Theme.laneMapNodeHeaderHeight : Theme.laneCardHeight
    padding: 0
    readonly property string effectId: modelData.effectId || ""
    readonly property bool volumeOnly: effectId === "scmixer.volume"
    readonly property bool rack: ["scmixer.digitalFilter","scmixer.maximizer"].includes(effectId)
    text: rack ? card.controller.stepDescriptor(lane,modelData)?.effect?.name || modelData.variant.name : volumeOnly ? qsTr("Volume") : card.controller?.title(lane, modelData) || ""
    readonly property bool chosen: card.controller?.selectedStep === modelData.id
    readonly property bool requested: card.controller?.pending === modelData.id
    readonly property bool refused: card.controller?.refused === modelData.id
    readonly property bool mismatch: ["missing", "mismatch", "failed", "unavailable"].includes(modelData.status) || (!!modelData.requestedModel && modelData.loadedModel !== modelData.requestedModel)
    readonly property bool bypassed: modelData.bypass === true
    readonly property string kind: Presentation.badges[modelData.type] || "synth"
    readonly property bool plugin: modelData.type === "vst3"
    readonly property var reduction: card.controller?.reductions?.[modelData.id]
    readonly property bool dynamicStep: ["compressor", "bandCompressor", "inputCompressor", "limiter", "clipper", "laneClip"].includes(modelData.stage) || plugin
    readonly property string gainText: modelData.bypass ? "—" : reduction ? Object.entries(reduction).sort((a, b) => Number(a[0]) - Number(b[0])).map(e => Theme.formatValue(e[1], "", 0.1)).join(" / ") + " dB" : qsTr("non mesurée")
    // Message prioritaire du moteur (demande, refus, écart) ; sinon les deux réglages clés.
    // Une demande en cours ne remplace pas les réglages (contour pointillé seulement) : seul un refus s'affiche.
    readonly property bool outside: !!modelData.channels && modelData.channels.first - 1 + modelData.channels.width > (modelData.routedWidth ?? lane.width)
    readonly property string alert: refused ? card.controller.message : outside ? qsTr("Canaux hors routage · modifier la sélection") : mismatch ? modelData.reason || (modelData.status === "missing" ? qsTr("Module introuvable") : modelData.status === "failed" || modelData.status === "unavailable" ? qsTr("Module indisponible") : qsTr("Modèle non confirmé")) : ""
    readonly property var rows: {
        let result = card.controller?.keySettings(lane, modelData) || []
        if (modelData.stage === "input" && lane?.inputPairs?.length)
            result.unshift([lane.inputPairs.map(p => card.controller.channelRange(p, 2)).join(qsTr(" puis ")),
                modelData.inputFold ? qsTr("Somme") : lane.steps[1]?.mode === "pairs" ? qsTr("Séparées") : qsTr("Indépendantes")])
        if (modelData.stage === "laneFile") {
            const f = modelData.settings
            return [[qsTr("Lecture"), !f.path ? qsTr("Aucun fichier") : f.playing && !bypassed ? (f.replace ? qsTr("Remplacement") : qsTr("Mélange")) : qsTr("Pause")],
                    [qsTr("Fichier"), f.path ? f.path.split(/[\\/]/).pop() : "—"]]
        }
        if (modelData.stage === "laneRecord") {
            const r = modelData.recording
            return [[qsTr("Enregistrement"), r?.offline ? qsTr("Rendu…") : r?.state === "recording" ? qsTr("En cours") : qsTr("Arrêt")],
                    [qsTr("Fichier"), r?.file ? r.file.split(/[\\/]/).pop() : "—"]]
        }
        if (modelData.stage === "laneTone") {
            const s = modelData.settings
            return [[qsTr("Émission"), !s.emitting || bypassed ? qsTr("Arrêt") : s.replace ? qsTr("Remplacement") : qsTr("Mélange")],
                    [qsTr("Fréquence"), Theme.formatValue(s.frequency, "Hz", 1)]]
        }
        if (modelData.type === "sum") {
            const split=card.row?.steps?.find(step => step.id === modelData.splitterId)
            result=[[split?.mode === "pairs" ? qsTr("Paires") : split?.mode === "copy" ? qsTr("Branches") : qsTr("Bandes"),String(split?.bands?.length || 0)],[qsTr("Sortie"),split?.mode === "pairs" ? qsTr("Stéréo · 1–2") : qsTr("%1 canaux").arg(card.row?.lane?.width || 2)]]
        }
        if (modelData.mode === "pairs")
            result.push([qsTr("Paires"), String(modelData.bands.length)], [qsTr("Somme"), modelData.pairGain === "average" ? qsTr("Moyenne") : qsTr("Unitaire")])
        else if (modelData.type === "splitter" && modelData.mode === "copy")
            result.push([qsTr("Branches"), String(modelData.bands?.length ?? "—")], [qsTr("Mode"), qsTr("Copie, sans coupure")])
        else if (modelData.type === "splitter")
            result.push([qsTr("Bandes"), String(modelData.bands?.length ?? "—")], [qsTr("Coupures"), (modelData.bands || []).slice(0, -1).map(b => Theme.formatValue(b.toHz, "Hz", 1)).join(" · ") || "—"])
        if (modelData.wetPct !== undefined)
            result.push([qsTr("Wet"), modelData.wetPct + " %"])
        else if (modelData.type === "selector")
            result.push([qsTr("Écoute"), modelData.selectedB ? qsTr("Point B") : qsTr("Point A")])
        if (modelData.channels || (plugin && modelData.pluginWidth)) {
            const range = modelData.channels ?? {first: modelData.firstChannel ?? 1, width: modelData.pluginWidth}
            const total = modelData.routedWidth ?? lane.width
            result.unshift([range.width < total ? qsTr("Partiel · %1/%2").arg(range.width).arg(total) : qsTr("Canaux traités"),
                            card.controller.channelRange(range.first, range.width)])
        }
        if (dynamicStep)
            result.splice(1, 1, [qsTr("Réduction"), gainText])
        return result.slice(0, 2)
    }
    // Vocabulaire du design system (Couloirs § 1 et § 9.2 bis) : une étape est active ou contournée.
    readonly property string stateText: alert || (bypassed ? qsTr("Contourné") : qsTr("Actif"))
    readonly property string channelSummary: {
        if (!volumeOnly && !rack) return ""
        const total = modelData.routedWidth ?? lane.width
        const range = modelData.channels ?? {first:1, width:total}
        if (!modelData.channels && total <= 2) return ""
        const span = controller.channelRange(range.first, range.width)
        return range.width < total ? qsTr("Partiel · %1/%2 · Canaux %3").arg(range.width).arg(total).arg(span)
                                   : qsTr("Canaux traités · %1").arg(span)
    }
    Accessible.name: [text, channelSummary, stateText].filter(Boolean).join(" · ")
    background: Shape {
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeStyle: card.requested ? ShapePath.DashLine : ShapePath.SolidLine
            strokeWidth: card.visualFocus || card.chosen ? 2 : 1
            strokeColor: card.refused ? Theme.mute : card.mismatch ? Theme.warn : card.requested || card.chosen || card.visualFocus ? Theme.focusRing : Theme.borderStrong
            fillColor: card.chosen ? Theme.bgRaised : Theme.bgSurface
            PathRectangle {
                x: 1
                y: 1
                width: card.width - 2
                height: card.height - 2
                radius: Theme.radiusCard
            }
        }
    }
    contentItem: ColumnLayout {
        z: 1
        spacing: 0
        // Étape contournée : contenu atténué, fond opaque pour masquer le fil.
        opacity: card.bypassed ? Theme.bypassedOpacity : 1
        RowLayout {
            id: heading
            Layout.margins: Theme.space2
            Layout.leftMargin: Theme.space3
            Layout.rightMargin: Theme.space3
            spacing: Theme.space2
            GraphBadge {
                objectName: "lane-reorder-" + card.modelData.id
                kind: card.kind
                size: Theme.graphBadgeSize
                activeFocusOnTab: card.anchorsAfter.length > 0
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Déplacer %1 dans la chaîne").arg(card.text)
                HoverHandler { id: moveHover }
                ToolTip.visible: moveHover.hovered
                ToolTip.text: qsTr("Alt + flèche ou menu « Déplacer » pour changer l’ordre du traitement")
                Keys.onReturnPressed: card.pick()
                Keys.onSpacePressed: card.pick()
            }
            Label {
                Layout.fillWidth: true
                text: card.text
                elide: Text.ElideRight
                color: Theme.textStrong
                font.weight: Font.DemiBold
                font.pixelSize: Theme.fontSmall
            }
            Label {
                visible: card.volumeOnly
                color: Theme.textPrimary
                font.pixelSize: Theme.fontCaption
                text: volume.value > 0 ? Theme.decimal(20*Math.log10(volume.value),1)+" dB" : "−∞ dB"
            }
            Badge {
                visible: !card.volumeOnly && (card.kind === "synth" || card.plugin)
                text: card.plugin ? qsTr("VST3") : qsTr("SC")
                tone: card.plugin ? "plugin" : "stage"
            }
        }
        Rectangle { visible: !card.headerOnly; Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
        Label {
            objectName: "lane-inline-channels-" + card.modelData.id
            visible: !card.headerOnly && !card.alert && (card.volumeOnly || processor.active) && text.length > 0
            Layout.fillWidth: true
            Layout.leftMargin: Theme.space3
            Layout.rightMargin: Theme.space3
            Layout.topMargin: Theme.space1
            color: Theme.textPrimary
            font.pixelSize: Theme.fontCaption
            text: card.channelSummary
        }
        Styled.Slider {
            id: volume
            objectName: "lane-volume-" + card.modelData.id
            visible: card.volumeOnly && !card.headerOnly && !card.alert
            enabled: visible && card.controller.adjustable && !card.bypassed
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.leftMargin: Theme.space3
            Layout.rightMargin: Theme.space3
            readonly property var field: card.volumeOnly ? card.modelData.variant.controls[0] : null
            from: field?.min ?? 0
            to: field?.max ?? 1
            Accessible.name: qsTr("Volume")
            Binding on value {
                when: !volume.pressed
                value: card.modelData.variant?.values?.volume ?? volume.field?.["default"] ?? 1
                restoreMode: Binding.RestoreNone
            }
            onMoved: card.controller.edit(card.row,card.modelData,{values:{volume:value}},false)
        }
        Loader {
            id: processor
            active: card.rack && !card.headerOnly && !card.alert && !card.bypassed
            visible: active
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Theme.space2
            sourceComponent: LaneSimpleControls {
                step: card.modelData
                isFilter: card.effectId === "scmixer.digitalFilter"
                sampleRate: card.controller.runtime?.sampleRateActual || 0
                enabled: card.controller.adjustable
                onChange: (key, value) => card.controller.edit(card.row,card.modelData,{values:{[key]:value}},false)
            }
        }
        Column {
            visible: !processor.active && !card.headerOnly && (!card.volumeOnly || !!card.alert)
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Theme.space2
            Layout.leftMargin: Theme.space3
            Layout.rightMargin: Theme.space3
            spacing: Theme.space1
            Label {
                visible: !!card.alert
                width: parent.width
                text: card.alert
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: card.refused ? Theme.stateDangerText : card.mismatch ? Theme.warn : Theme.focusRing
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoNormal
            }
            Repeater {
                model: card.alert ? [] : card.rows?.length ? card.rows : [[qsTr("Réglages"), "—"]]
                delegate: RowLayout {
                    required property var modelData
                    width: parent?.width ?? 0
                    spacing: Theme.space1
                    Label {
                        Layout.fillWidth: true
                        text: modelData[0]
                        ToolTip.visible: keyHover.hovered && truncated
                        ToolTip.text: text
                        HoverHandler { id: keyHover }
                        elide: Text.ElideRight
                        color: Theme.textSecondary
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoNormal
                    }
                    Label {
                        text: modelData[1]
                        color: Theme.textPrimary
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoNormal
                    }
                }
            }
        }
        Rectangle { visible: !card.headerOnly; Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
        RowLayout {
            id: footer
            visible: !processor.active && !card.headerOnly && (!card.volumeOnly || card.bypassed)
            Layout.margins: Theme.space2
            spacing: Theme.space1
            Badge {
                objectName: "lane-state-" + card.modelData.id
                text: "● " + (card.bypassed ? qsTr("Contourné") : qsTr("Actif"))
                tone: card.bypassed ? "bypass" : "ok"
            }
            ActionButton {
                objectName: "lane-card-bypass-" + card.modelData.id
                Layout.fillWidth: true
                variant: "subtle"
                font.pixelSize: Theme.fontCaption
                leftPadding: Theme.space1
                rightPadding: Theme.space1
                visible: card.modelData.canBypass === true
                enabled: card.controller.editable
                text: card.bypassed ? qsTr("Réactiver") : qsTr("Contourner")
                Accessible.name: (card.bypassed ? qsTr("Réactiver %1") : qsTr("Contourner %1")).arg(card.text)
                onClicked: card.controller.edit(card.row, card.modelData, {bypass: !card.bypassed}, false)
            }
            ActionButton {
                objectName: "lane-card-sheet-" + card.modelData.id
                Layout.fillWidth: true
                variant: "subtle"
                font.pixelSize: Theme.fontCaption
                leftPadding: Theme.space1
                rightPadding: Theme.space1
                enabled: !card.plugin
                text: qsTr("Régler")
                Accessible.name: qsTr("Régler %1").arg(card.text)
                onClicked: card.pick()
            }
        }
    }
    flat: !anchorsAfter.length
    highlighted: card.controller?.pending === modelData.id || card.canvas?.gesture?.step === modelData.id
    Accessible.description: anchorsAfter.length ? qsTr("Déplacer par glissement ou avec Alt et les flèches gauche et droite.") : ""
    ToolTip.visible: hovered
    // Le nom interne (SynthDef) n'apparaît que dans l'infobulle et la fiche DSP (audit G-05).
    readonly property string synthDef: modelData.loadedModel || modelData.model || ""
    ToolTip.text: Accessible.name + (synthDef ? "\n" + qsTr("SynthDef %1 · fiche DSP").arg(synthDef) : "") + (Accessible.description ? "\n" + Accessible.description : "")
    function choose() {
        card.controller.select(card.row, modelData);
    }
    // Audit V-08 : l'inspecteur, replié par défaut, s'ouvre au clic sur une carte.
    function pick() {
        card.controller.openSheet(card.row, modelData);
    }
    onClicked: pick()
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => card.menuRequested(card, eventPoint.position)
    }
    Keys.onMenuPressed: card.menuRequested(card, Qt.point(card.width / 2, card.height / 2))
    DragHandler {
        parent: processor.active ? heading : card
        enabled: !volume.pressed
        target: null
        onActiveChanged: if (!active) card.dragEnded(true)
        onActiveTranslationChanged: if (active) card.dragMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                       centroid.scenePosition.y - centroid.scenePressPosition.y))
    }
    Keys.onPressed: event => {
        if (event.modifiers === Qt.NoModifier && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
            choose();
            card.controller.advance(event.key === Qt.Key_Left ? -1 : 1,true);
            event.accepted = true;
            return;
        }
        if (!card.controller.editable || !(event.modifiers & Qt.AltModifier))
            return;
        const target = event.key === Qt.Key_Left ? index - 2 : event.key === Qt.Key_Right ? index + 1 : -1;
        const after = card.row.steps[target]?.id;
        if (after && anchorsAfter.includes(after)) {
            event.accepted = true;
            card.controller.move(lane, modelData, after, false);
        }
    }
}
