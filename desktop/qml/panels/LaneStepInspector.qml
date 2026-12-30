pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs as Dialogs
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"
import "../graphs"
import "pages"

Column {
    id: inspector
    required property var controller
    readonly property var row: controller.currentRow
    readonly property var lane: row?.lane
    readonly property var step: controller.currentStep
    readonly property bool insertedMultiband: step?.custom === true && step.stage === "bandCompressor"
    readonly property bool insertedEqualizer: step?.custom === true && !step.variant && step.stage === "eq"
        && controller.stepDescriptor(lane, step)?.ui?.graph === "eqResponse"
    QtObject {
        id: insertedDsp
        readonly property string scope: "lane"
        readonly property string targetId: inspector.row?.owner.id ?? ""
        signal failed(string stage, string message)
        function setVariantValues(stage, id, def, values) {
            inspector.controller.edit(inspector.row, inspector.step, {values}, false);
        }
        function setFields(stage, settings) {
            inspector.controller.edit(inspector.row, inspector.step,
                inspector.step?.type === "faust" ? {values:settings} : {settings}, false);
        }
    }
    spacing: 6
    ColumnLayout {
        id: pairControls
        readonly property int maxPairs: inspector.controller.limits.maxPairs ?? inspector.controller.limits.maxBands ?? 0
        width: parent.width
        visible: inspector.step?.stage === "input" && !!inspector.lane?.inputPairs?.length
        readonly property var pairs: inspector.lane?.inputPairs || []
        readonly property var split: inspector.lane?.steps?.find(s => s.mode === "pairs")
        readonly property string gain: split?.pairGain || inspector.step?.inputFold || ""
        DspSheetButton {
            id: pairSheet
            objectName: "lane-pair-sheet"
            stage: "mx_laneTap_{width}"
            visible: !!inspector.controller.parameters?.internalSynthDefs?.[stage]
            descriptors: inspector.controller.parameters?.internalSynthDefs?.[stage] || ({})
            dspLibrary: inspector.controller.dspLibrary
            dspTarget: ({scope:"synthdef",targetId:""})
            context: ({width:inspector.lane?.width, targetLabel:inspector.row?.title})
            onClicked: openDetached()
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: pairSheet.highlightedKeys.includes("mode") ? Theme.focusRing : Theme.textPrimary
            text: qsTr("Entrées %1 · %2").arg(pairControls.pairs.map(p => inspector.controller.channelRange(p, 2)).join(", "))
                .arg(pairControls.split ? qsTr("une branche par paire") : inspector.step?.inputFold ? qsTr("somme immédiate") : qsTr("tous les canaux indépendants"))
        }
        Label {
            text: qsTr("Gain de sommation")
            color: pairSheet.highlightedKeys.includes("gain") ? Theme.focusRing : Theme.textSecondary
        }
        Styled.ComboBox {
            id: pairLevel
            HoverHandler { onHoveredChanged: pairSheet.highlightControl("gain", hovered) }
            objectName: "lane-pair-gain"
            Layout.fillWidth: true
            Accessible.name: qsTr("Gain de sommation")
            model: [qsTr("Choisir le gain de la somme…"),qsTr("Moyenne · 1/%1 par paire").arg(pairControls.pairs.length),qsTr("Somme · 0 dB par paire")]
            currentIndex: pairControls.gain === "average" ? 1 : pairControls.gain === "unity" ? 2 : 0
            readonly property string gain: currentIndex === 1 ? "average" : "unity"
        }
        Flow {
            Layout.fillWidth: true
            spacing: Theme.space1
            HoverHandler { onHoveredChanged: pairSheet.highlightControl("mode", hovered) }
            ActionButton {
                objectName: "lane-pair-sum"
                text: qsTr("Sommer dès l’entrée")
                enabled: inspector.controller.editable && pairLevel.currentIndex > 0
                onClicked: inspector.controller.setPairs(inspector.row, inspector.step, "sum", pairLevel.gain)
            }
            ActionButton {
                objectName: "lane-pair-split"
                text: qsTr("Séparer puis sommer")
                enabled: inspector.controller.editable && pairLevel.currentIndex > 0 && pairControls.pairs.length <= pairControls.maxPairs
                onClicked: inspector.controller.setPairs(inspector.row, inspector.step, "separate", pairLevel.gain)
            }
            ActionButton {
                objectName: "lane-pair-all"
                text: qsTr("Rétablir les canaux indépendants")
                visible: !!pairControls.gain
                enabled: inspector.controller.editable
                onClicked: inspector.controller.setPairs(inspector.row, inspector.step, "all")
            }
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            text: (pairLevel.currentIndex === 0 ? qsTr("Choisissez le gain pour sommer ou séparer. ") : "") + qsTr("Après la somme, traitez les voies 1–2. À 0 dB par paire, la somme peut saturer. Séparation limitée à %1 paires.").arg(pairControls.maxPairs || "…")
        }
    }
    Label {
        width: parent.width
        objectName: "lane-step-guide"
        visible: inspector.step?.type === "selector" || ["copy","pairs"].includes(inspector.step?.mode) || ["laneTone", "laneClip", "laneFile", "laneRecord"].includes(inspector.step?.stage)
        wrapMode: Text.Wrap
        color: Theme.textSecondary
        text: {
            const step = inspector.step;
            if (step?.stage === "laneClip")
                return qsTr("En mode doux, le début de saturation se règle en % du plafond en amplitude. À 0 %, le tanh agit dès les faibles niveaux. À 100 %, l’écrêtage est franc. Un départ plus tardif préserve les faibles niveaux mais peut accentuer la distorsion en forte surcharge. En mode franc, ce réglage est sans effet. Le ×2 ajoute 7 échantillons de retard sans compensation.")
            if (step?.stage === "laneFile")
                return qsTr("Choisissez un fichier WAV, AIFF ou FLAC, puis lancez la lecture. Le fichier est lu en continu depuis le disque et rééchantillonné si sa fréquence diffère de celle du moteur. Décochez Remplacer pour l’ajouter au son du couloir. Pour en faire une source, placez le lecteur dans un couloir de transit vide envoyé vers le Master. Ajouter, retirer ou déplacer un traitement de ce couloir relance la lecture au début.");
            if (step?.stage === "laneRecord")
                return qsTr("Enregistre le son à cet endroit du couloir dans un fichier WAV, sans le modifier. Chaque démarrage crée un nouveau fichier dans le dossier des enregistrements. Modifier le couloir n’interrompt pas l’enregistrement ; le retirer, le contourner, reconstruire la source ou arrêter le moteur ferme le fichier.");
            if (step?.stage === "laneTone")
                return qsTr("Passez l’étape à Actif puis cochez Émettre. Sans émission, le son passe intact. Le mélange additionne les niveaux sans protection. Le contournement et le rechargement arrêtent l’émission.");
            if (step?.mode === "pairs")
                return qsTr("Chaque branche reçoit sa paire sur les voies locales 1–2. La somme rejoint la chaîne commune sur 1–2.")
            if (step?.mode === "copy")
                return qsTr("Traitement parallèle : chaque branche reçoit le signal entier. Laissez une branche sans traitement, traitez l’autre franchement, puis dosez leur mélange avec les niveaux ci-dessous. Les retards ne sont pas compensés entre branches : un effet à latence (VST3 à anticipation, écrêteur ×2) peut creuser le son.");
            if (step?.type !== "selector") return "";
            const b = inspector.row.steps.find(s => s.id === step.pointB);
            if (step.wetPct !== undefined)
                return qsTr("Les retards des effets entre Dry et Wet ne sont pas compensés.")
            return qsTr("A · son à l’entrée du sélecteur. B · %1. Vous écoutez %2.")
                .arg(b ? qsTr("après %1").arg(inspector.controller.title(inspector.lane,b)) : qsTr("entrée du couloir"))
                .arg(step.selectedB && !step.bypass ? "B" : "A");
        }
    }
    Flow {
        width: parent.width
        spacing: 4
        visible: !!inspector.step
        ActionButton {
            visible: inspector.step?.type === "selector" && inspector.step.wetPct === undefined && typeof inspector.step?.selectedB === "boolean"
            enabled: inspector.controller.editable
            HoverHandler {
                onHoveredChanged: stepSheets.itemAt(0)?.highlightControl("selectedB", hovered)
            }
            checked: stepSheets.itemAt(0)?.highlightedKeys.includes("selectedB") || false
            label: inspector.step?.selectedB ? qsTr("Écouter A") : qsTr("Écouter B")
            onClicked: inspector.controller.edit(inspector.row, inspector.step, {
                settings: {
                    selectedB: !inspector.step.selectedB
                }
            }, false)
        }
        Repeater {
            id: stepSheets
            model: ["copy","pairs"].includes(inspector.step?.mode) ? ["mx_laneTap_{width}", "mx_laneSum_{width}"] : inspector.step?.type === "splitter" ? ["mx_laneSplit_{width}", "mx_lanePhase_{width}"] : inspector.step?.type === "sum" ? ["mx_laneSum_{width}"] : inspector.step?.type === "selector" ? [inspector.step.wetPct !== undefined ? "mx_laneSum_{width}" : "mx_laneSelect_{width}", "mx_laneTap_{width}"] : []
            delegate: DspSheetButton {
                required property string modelData
                visible: !!inspector.controller.parameters?.internalSynthDefs?.[modelData]
                descriptors: inspector.controller.parameters?.internalSynthDefs?.[modelData] || ({})
                dspLibrary: inspector.controller.dspLibrary
                stage: modelData
                onClicked: openDetached()
                dspTarget: ({
                        scope: "synthdef",
                        targetId: ""
                    })
                context: ({
                        width: inspector.lane.width,
                        targetLabel: inspector.row.title
                    })
            }
        }
        ToggleSwitch {
            objectName: "lane-tone-active"
            visible: inspector.step?.stage === "laneTone"
            enabled: inspector.controller.editable && inspector.step?.canBypass === true
            checked: inspector.step?.bypass === false
            label: qsTr("État de l’étape")
            stateText: checked ? qsTr("Actif") : qsTr("Contourné")
            onToggled: value => inspector.controller.edit(inspector.row, inspector.step, {bypass: !value}, false)
        }
        ActionButton {
            objectName: "lane-bypass-" + (inspector.step?.id || "")
            visible: inspector.step?.canBypass === true && inspector.step?.stage !== "laneTone"
            enabled: inspector.controller.editable
            label: inspector.step?.bypass ? qsTr("Réactiver") : qsTr("Contourner")
            onClicked: inspector.controller.edit(inspector.row, inspector.step, {
                bypass: !inspector.step.bypass
            }, false)
        }
        ActionButton {
            objectName: "lane-file-choose"
            visible: inspector.step?.stage === "laneFile"
            enabled: inspector.controller.editable
            label: qsTr("Choisir un fichier…")
            onClicked: audioFile.open()
        }
        ActionButton {
            objectName: "lane-file-play"
            visible: inspector.step?.stage === "laneFile"
            enabled: inspector.controller.editable && !!inspector.step?.settings?.path && inspector.step?.bypass === false
            label: inspector.step?.settings?.playing ? qsTr("Pause") : qsTr("Lecture")
            onClicked: inspector.controller.edit(inspector.row, inspector.step, {
                settings: {
                    playing: !inspector.step.settings.playing
                }
            }, false)
        }
        ActionButton {
            objectName: "lane-file-restart"
            visible: inspector.step?.stage === "laneFile"
            enabled: inspector.controller.editable && !!inspector.step?.settings?.path && inspector.step?.bypass === false
            label: qsTr("Revenir au début")
            onClicked: {
                const controller = inspector.controller;
                controller.message = qsTr("Retour au début demandé…");
                // Un refus (fichier supprimé, lecteur non confirmé par scsynth) s'affiche dans le message du couloir.
                controller.resources.restartLaneFile(inspector.lane.id, inspector.step.id, controller, (body, error) => {
                    controller.message = error || "";
                });
            }
        }
        ActionButton {
            objectName: "lane-record-toggle"
            readonly property bool recording: inspector.step?.recording?.state === "recording"
            visible: inspector.step?.stage === "laneRecord"
            enabled: inspector.controller.editable && (recording || inspector.step?.bypass === false)
            readonly property bool rendering: inspector.step?.recording?.offline === true
            label: rendering ? qsTr("Annuler le rendu") : recording ? qsTr("Arrêter l’enregistrement") : qsTr("Enregistrer")
            onClicked: {
                const controller = inspector.controller;
                controller.message = recording ? qsTr("Arrêt de l’enregistrement demandé…") : qsTr("Enregistrement demandé…");
                // L'état affiché vient du couloir relu après laneRecordingChanged ; un refus s'affiche ici.
                controller.resources.recordLaneStep(inspector.lane.id, inspector.step.id, !recording, false, controller, (body, error) => {
                    controller.message = error || "";
                });
            }
        }
        ConfirmButton {
            visible: inspector.step?.canRemove === true
            enabled: inspector.controller.editable
            text: qsTr("Retirer l’étape")
            onConfirmed: inspector.controller.mutate(inspector.row, inspector.step.id, qsTr("Retrait demandé…"), done => inspector.controller.resources.removeLaneStep(inspector.lane.id, inspector.step.id, inspector.lane.revision, inspector.controller, done), "structural", false)
        }
        ActionButton {
            visible: inspector.step?.canEditCuts === true
            enabled: inspector.controller.editable
            label: qsTr("Coupures…")
            onClicked: cuts.open()
        }
    }
    GridLayout {
        id: taps
        columns: 2
        width: parent.width
        visible: inspector.step?.wetPct !== undefined
        enabled: inspector.controller.editable
        readonly property var owner: inspector.row?.owner
        readonly property var offer: visible ? owner?.library?.find(o => o.mode === "wetDry") : null
        // Le dernier point proposé est le sélecteur lui-même. Les étapes masquées restent dans le trajet.
        readonly property var path: (offer?.pointsAfter?.[inspector.step?.id] ?? []).slice(0, -1)
        readonly property string lastPoint: path[path.length - 1] ?? ""
        readonly property bool sourceInput: !!owner && owner.kind === "source" && owner.steps.some(s => s.stage === "input" && !s.custom)
        readonly property var dryPoints: path.slice(0, -1).filter(id => !sourceInput || id !== "entry")
        readonly property string direct: sourceInput && inspector.step?.pointB === "entry" ? (path[1] ?? "") : (inspector.step?.pointB ?? "")
        readonly property var wetPoints: (owner?.moveTargets?.[inspector.step?.id] ?? []).filter(id => id && id !== direct)
        function label(id) {
            const index = owner.steps.findIndex(s => s.id === id)
            return index < 0 ? qsTr("Point indisponible") : qsTr("%1 · %2").arg(index + 1).arg(inspector.controller.title(inspector.lane, owner.steps[index]))
        }
        Label { text: qsTr("Dry · avant"); color: Theme.textSecondary }
        Styled.ComboBox {
            objectName: "lane-dry-before"
            Accessible.name: qsTr("Dry avant le premier effet")
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            model: taps.dryPoints.map(id => taps.label(taps.path[taps.path.indexOf(id) + 1]))
            Binding on currentIndex { value: taps.dryPoints.indexOf(taps.direct); when: !inspector.controller.pending }
            onActivated: index => inspector.controller.edit(inspector.row, inspector.step, {pointB:taps.dryPoints[index]}, false)
        }
        Label { text: qsTr("Wet · après"); color: Theme.textSecondary }
        Styled.ComboBox {
            objectName: "lane-wet-after"
            Accessible.name: qsTr("Wet après le dernier effet")
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            model: taps.wetPoints.map(id => taps.label(id))
            Binding on currentIndex { value: taps.wetPoints.indexOf(taps.lastPoint); when: !inspector.controller.pending }
            onActivated: index => inspector.controller.move(taps.owner, inspector.step, taps.wetPoints[index], false)
        }
    }
    RowLayout {
        width: parent.width
        visible: inspector.step?.wetPct !== undefined
        Label { text: qsTr("Dry %1 %").arg(wet.to - wet.value); color: Theme.textSecondary }
        Styled.Slider {
            id: wet
            objectName: "lane-wet-dry"
            Layout.fillWidth: true
            Accessible.name: qsTr("Signal traité (%)")
            readonly property var field: inspector.controller.parameters?.internalSynthDefs?.["mx_laneSum_{width}"]?.fields?.find(f => f.key === "wetPct")
            enabled: !!field && (inspector.controller.editable || pressed) && !inspector.step?.bypass
            from: field?.min ?? 0
            to: field?.max ?? from
            stepSize: field?.step ?? 0
            Binding on value {
                when: !wet.pressed && !inspector.controller.pending
                value: inspector.step?.wetPct ?? wet.field?.default ?? wet.from
                restoreMode: Binding.RestoreNone
            }
            onMoved: inspector.controller.edit(inspector.row, inspector.step, {settings: {wetPct: value}}, false)
            HoverHandler {
                onHoveredChanged: stepSheets.itemAt(0)?.highlightControl("wetPct", hovered)
            }
        }
        Label { text: qsTr("Wet %1 %").arg(wet.value); color: stepSheets.itemAt(0)?.highlightedKeys.includes("wetPct") ? Theme.focusRing : Theme.textPrimary }
    }
    // Répartiteur parallèle : niveau de chaque branche dans la somme, réglé en place sur le sommateur.
    GridLayout {
        id: branchLevels
        objectName: "lane-copy-levels"
        width: parent.width
        visible: inspector.step?.type === "splitter" && ["copy","pairs"].includes(inspector.step?.mode)
        columns: 3
        columnSpacing: Theme.space1
        readonly property var limits: inspector.controller.limits || ({})
        Repeater {
            model: branchLevels.visible ? inspector.step.bands : []
            delegate: RowLayout {
                id: branch
                required property var modelData
                required property int index
                readonly property var bandRow: inspector.controller.rowOf(modelData.laneId)
                readonly property real confirmed: bandRow?.lane?.levelDb ?? 0
                Layout.columnSpan: 3
                Layout.fillWidth: true
                Label {
                    text: qsTr("Branche %1").arg(branch.index + 1)
                    color: Theme.textPrimary
                }
                Styled.Slider {
                    id: level
                    objectName: "lane-copy-level-" + branch.modelData.laneId
                    Layout.fillWidth: true
                    enabled: inspector.controller.editable && !!branch.bandRow
                    from: branchLevels.limits.minBandLevelDb ?? -60
                    to: branchLevels.limits.maxBandLevelDb ?? 12
                    stepSize: branchLevels.limits.bandLevelStepDb ?? 0
                    Accessible.name: qsTr("Niveau de la branche %1").arg(branch.index + 1)
                    // Hors geste, le curseur affiche le niveau confirmé par le moteur ; au relâchement, la demande
                    // part et l'affichage reprend la valeur confirmée (refus ou coupure : retour à l'état réel).
                    property real requested: branch.confirmed
                    Binding on value {
                        when: !level.pressed
                        value: branch.confirmed
                        restoreMode: Binding.RestoreNone
                    }
                    onMoved: requested = value
                    // Chaque geste part de la valeur confirmée : un clic sans déplacement n'envoie rien.
                    onPressedChanged: {
                        if (pressed)
                            requested = branch.confirmed;
                        else if (requested !== branch.confirmed)
                            inspector.controller.monitor(branch.bandRow, {levelDb: requested}, false);
                    }
                    HoverHandler {
                        onHoveredChanged: stepSheets.itemAt(1)?.highlightControl("levelDb", hovered)
                    }
                }
                Label {
                    text: Theme.formatValue(level.value, "dB", 0.5)
                    color: Theme.textSecondary
                    font.family: Theme.fontMono
                }
            }
        }
    }
    Loader {
        width: parent.width
        active: inspector.lane?.kind === "source" && inspector.step?.stage === "inputCompressor" && !inspector.step.custom
        sourceComponent: ColumnLayout {
            spacing: Theme.space1
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Commande du compresseur · avant fader")
                    color: sidechain.highlightedBySheet ? Theme.focusRing : Theme.textPrimary
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                }
                DspSheetButton {
                    id: keySheet
                    objectName: "lane-sidechain-sheet"
                    stage: "inputCompressor"
                    readonly property var compressor: inspector.controller.parameters?.source?.inputCompressor || ({})
                    descriptors: Object.assign({}, compressor, {fields: (compressor.fields || []).concat(compressor.laneFields || [])})
                    value: Object.assign({}, inspector.step?.settings || {}, {sidechainSourceId: inspector.lane?.sidechainSourceId ?? null})
                    dspLibrary: inspector.controller.dspLibrary
                    dspTarget: ({scope: "source", targetId: inspector.lane?.sourceId || ""})
                    context: ({width: inspector.lane?.width, targetLabel: inspector.row?.title})
                    onClicked: openDetached()
                }
            }
            Styled.ComboBox {
                id: sidechain
                objectName: "lane-sidechain"
                readonly property bool highlightedBySheet: keySheet.highlightedKeys.includes("sidechainSourceId")
                palette.buttonText: highlightedBySheet ? Theme.focusRing : Theme.textPrimary
                HoverHandler {
                    onHoveredChanged: keySheet.highlightControl("sidechainSourceId", hovered)
                }
                Layout.fillWidth: true
                enabled: inspector.controller.editable
                Accessible.name: qsTr("Source de commande avant fader")
                readonly property var sources: inspector.controller.lanes.filter(l => l.kind === "source" && l.id !== inspector.lane?.id)
                model: [qsTr("Détection interne")].concat(sources.map(l => l.name + " · " + l.sourceId))
                readonly property int confirmed: 1 + sources.findIndex(l => l.sourceId === inspector.lane?.sidechainSourceId)
                currentIndex: confirmed
                onActivated: index => {
                    currentIndex = Qt.binding(() => confirmed);
                    inspector.controller.monitor(inspector.row, {sidechainSourceId: index ? sources[index - 1].sourceId : null}, false);
                }
            }
        }
    }
    Loader {
        width: parent.width
        active: inspector.step?.canRouteChannels === true ||
                (inspector.step?.type === "vst3" && inspector.step.status === "active"
                && inspector.step.pluginWidth > 0 && inspector.step.pluginWidth < (inspector.step.routedWidth ?? inspector.lane.width))
        sourceComponent: ColumnLayout {
            spacing: Theme.space1
            Label {
                id: channelTitle
                text: channelChoice.fixedWidth ? qsTr("Canaux traités par le VST3") : qsTr("Canaux traités")
                color: channelChoice.highlightedBySheet ? Theme.focusRing : Theme.textPrimary
            }
            LaneChannelChoice {
                id: channelChoice
                readonly property var dsp: fixedWidth ? null : inspector.step?.custom
                    ? (multibandControls.item?.stageDsp || equalizerControls.item?.stageDsp || customControls.item?.dspView) : inspector.controller.stageDsp
                readonly property bool highlightedBySheet: dsp?.highlightedKeys.includes("channels") ?? false
                palette.buttonText: highlightedBySheet ? Theme.focusRing : Theme.textPrimary
                HoverHandler {
                    onHoveredChanged: channelChoice.dsp?.highlightControl("channels", hovered)
                }
                objectName: fixedWidth ? "lane-vst-channels" : "lane-effect-channels"
                Layout.fillWidth: true
                Accessible.name: channelTitle.text
                controller: inspector.controller
                lane: inspector.step?.routedWidth && inspector.step.routedWidth < inspector.lane.width
                    ? Object.assign({}, inspector.lane, {width: inspector.step.routedWidth}) : inspector.lane
                fixedWidth: inspector.step?.pluginWidth ?? 0
                channels: fixedWidth ? {first: inspector.step?.firstChannel ?? 1, width: fixedWidth}
                    : inspector.step?.channels?.first === 1 && inspector.step.channels.width === lane.width ? null : inspector.step?.channels
                enabled: controller.editable
                onChosen: range => controller.edit(inspector.row, inspector.step,
                    fixedWidth ? {firstChannel: range.first} : {channels: range}, false)
            }
            Label {
                Layout.fillWidth: true
                visible: !!channelChoice.channels && (channelChoice.confirmed < 0 || channelChoice.channels.width < channelChoice.lane.width)
                text: channelChoice.confirmed < 0 ? qsTr("Sélection hors routage. Choisissez les canaux à traiter.")
                      : qsTr("%1 canaux traités sur %2. Les autres passent sans cet effet.").arg(channelChoice.channels?.width ?? 0).arg(channelChoice.lane?.width ?? 0)
                color: Theme.warn
                wrapMode: Text.Wrap
            }
        }
    }
    // Étape VST3 : paramètres de l'effet et interface du plug-in, comme dans Inserts par source.
    Loader {
        width: parent.width
        active: inspector.step?.type === "vst3" && !!inspector.controller.vstInserts
        sourceComponent: ColumnLayout {
            spacing: Theme.space2
            readonly property var current: inspector.step
            readonly property bool open: current?.status === "active" && Number.isFinite(current?.generation)
            Label {
                visible: !parent.open
                Layout.fillWidth: true
                text: parent.current?.reason || qsTr("Effet non ouvert dans le moteur.")
                color: Theme.warning
                wrapMode: Text.Wrap
            }
            ActionButton {
                objectName: "lane-inspector-vst-editor"
                visible: parent.open
                text: qsTr("Ouvrir l’interface du plug-in")
                onClicked: inspector.controller.vstInserts.editor(parent.current.insertOwner, parent.current.id,
                    parent.current.generation, true, inspector, () => {})
            }
            VstControls {
                Layout.fillWidth: true
                visible: parent.open
                resource: inspector.controller.vstInserts
                sourceId: parent.current?.insertOwner || ""
                instance: parent.open ? ({instanceId: parent.current.id, generation: parent.current.generation, status: "active"}) : null
            }
        }
    }
    Label {
        objectName: "lane-render-info"
        width: parent.width
        visible: inspector.step?.stage === "laneRecord" && (inspector.step?.recording?.state === "stopped" || inspector.step?.recording?.offline === true)
        wrapMode: Text.Wrap
        color: inspector.step?.recording?.error ? Theme.mute : Theme.textSecondary
        text: {
            const take = inspector.step?.recording;
            if (take?.error)
                return take.error;
            if (take?.offline)
                return qsTr("Rendu hors ligne en cours… Le WAV sera disponible à la fin du calcul.");
            return qsTr("Pour exporter un fichier avec le Master, ouvrez Rendu hors ligne… dans la barre des couloirs. Aucun bloc de lecture ou d’enregistrement à placer.");
        }
    }
    Label {
        objectName: "lane-record-file"
        width: parent.width
        visible: inspector.step?.stage === "laneRecord" && !!inspector.step?.recording?.file
        wrapMode: Text.WrapAnywhere
        color: Theme.textSecondary
        text: (inspector.step?.recording?.state === "recording" ? qsTr("En cours : %1") : qsTr("Dernier fichier : %1")).arg(inspector.step?.recording?.file ?? "")
    }
    Loader {
        width: parent.width
        active: customControls.active && customControls.item?.descriptors?.ui?.graph === "compressorCurve"
        sourceComponent: CompressorGraph {
            objectName: "lane-compressor-graph"
            height: Theme.eqGraphHeight
            active: !inspector.step?.bypass && !!customControls.item?.active
            editor: customControls.item
            curves: inspector.controller.curves
        }
    }
    Loader {
        id: multibandControls
        width: parent.width
        active: inspector.insertedMultiband
        sourceComponent: MultibandPage {
            objectName: "lane-multiband-controls"
            insertedStep: true
            stage: "bandCompressor"
            stageTitle: qsTr("Compresseur multibande")
            stageContext: inspector.row?.title ?? ""
            enabled: inspector.controller.adjustable
            client: inspector.controller.client
            curves: inspector.controller.curves
            dspLibrary: inspector.controller.dspLibrary
            parameters: inspector.controller.parameters
            sampleRate: inspector.controller.runtime?.sampleRateActual ?? 0
            processing: ({bandCompressor: inspector.step?.settings ?? {}})
            dspTarget: QtObject {
                readonly property string scope: "lane"
                readonly property string targetId: inspector.row?.owner.id ?? ""
                signal failed(string stage, string message)
                function setFields(stage, fields) {
                    const group = stage.split("/")[1];
                    inspector.controller.edit(inspector.row, inspector.step, {settings: {[group]: fields}}, false);
                }
            }
        }
    }
    Loader {
        id: equalizerControls
        width: parent.width
        active: inspector.insertedEqualizer
        sourceComponent: EqPage {
            objectName: "lane-equalizer-controls"
            enabled: inspector.controller.adjustable
            insertedStep: true
            stepBypass: inspector.step.bypass
            stage: inspector.step.stage
            stageContext: inspector.row?.title ?? ""
            client: inspector.controller.client
            curves: inspector.controller.curves
            dspLibrary: inspector.controller.dspLibrary
            sampleRate: inspector.controller.runtime?.sampleRateActual ?? 0
            descriptors: inspector.controller.stepDescriptor(inspector.lane, inspector.step)
            value: inspector.step.settings
            context: ({width: inspector.step.routedWidth ?? inspector.lane.width, targetLabel: inspector.row.title})
            dspTarget: insertedDsp
        }
    }
    Loader {
        width: parent.width
        id: customControls
        active: inspector.step?.custom === true && ["processing", "faust"].includes(inspector.step.type) && !inspector.insertedMultiband && !inspector.insertedEqualizer
        sourceComponent: StageControls {
            objectName: "lane-custom-controls"
            readonly property var current: inspector.step
            rows: false
            blockedFields: current?.stage === "laneTone" && current.bypass ? ["emitting"] : []
            stage: current?.stage || current?.effect || ""
            value: current?.type === "faust" ? current.values : current?.settings || ({})
            descriptors: inspector.controller.stepDescriptor(inspector.lane, current) || ({})
            title: descriptors.label || stage
            context: ({
                    width: inspector.lane.width,
                    targetLabel: inspector.row.title
                })
            dspLibrary: inspector.controller.dspLibrary
            appliedVariant:current?.variant || null
            resettable: false
            enabled: inspector.controller.adjustable
            dspTarget: insertedDsp
        }
    }
    Loader {
        width: parent.width
        active: inspector.controller.deliveryTarget === "vst3" && !!inspector.step?.hostParameters?.controls.length
        sourceComponent: ParameterLinks {
            enabled: inspector.controller.editable
            lanes: inspector.controller.lanes
            target: inspector.step
            onEdited: links => inspector.controller.edit(inspector.row, inspector.step,
                {parameterLinks:links.length ? links : null}, false)
        }
    }
    Loader {
        width: parent.width
        active: inspector.step?.type === "faust"
        sourceComponent: ColumnLayout {
            id: nativeSettings
            readonly property var effect: inspector.controller.stepDescriptor(inspector.lane, inspector.step)?.effect
            readonly property var profiles: effect?.profiles || []
            RowLayout {
                Layout.fillWidth: true
                visible: nativeSettings.profiles.length > 0
                Styled.ComboBox {
                    id: profile
                    objectName: "lane-faust-profile"
                    Layout.fillWidth: true
                    Accessible.name: qsTr("Profil DSP")
                    model: [qsTr("Défaut")].concat(nativeSettings.profiles)
                    currentIndex: inspector.step?.profile ? nativeSettings.profiles.indexOf(inspector.step.profile)+1 : 0
                }
                ActionButton {
                    objectName: "lane-apply-profile"
                    text: qsTr("Appliquer le profil")
                    enabled: inspector.controller.editable && profile.currentIndex >= 0
                    onClicked: inspector.controller.edit(inspector.row, inspector.step,
                        {profile:profile.currentIndex ? nativeSettings.profiles[profile.currentIndex-1] : null}, false)
                }
            }
            NativeModulationEditor {
                Layout.fillWidth: true
                enabled: inspector.controller.editable
                effect: nativeSettings.effect
                ownerKey: inspector.controller.modelId + "/" + inspector.row?.owner.id + "/" + inspector.step?.id
                modulations: inspector.step?.modulation || []
                allowEnvelope: inspector.controller.deliveryTarget === "vst3"
                context: ({width:inspector.lane.width, targetLabel:inspector.row.title})
                dspLibrary: inspector.controller.dspLibrary
                onEdited: values => inspector.controller.edit(inspector.row, inspector.step,
                    {modulation:values.length ? values : null}, false)
            }
        }
    }
    Dialogs.FileDialog {
        id: audioFile
        title: qsTr("Fichier audio à lire")
        nameFilters: [qsTr("Fichiers audio (*.wav *.wave *.aif *.aiff *.flac)")]
        onAccepted: inspector.controller.edit(inspector.row, inspector.step, {
            settings: {
                path: inspector.controller.client.localPath(selectedFile)
            }
        }, false)
    }
    Styled.Dialog {
        id: cuts
        title: qsTr("Coupures")
        anchors.centerIn: Overlay.overlay
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Fermer"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
        }
        ColumnLayout {
            Repeater {
                model: (inspector.step?.bands || []).slice(0, -1)
                delegate: RowLayout {
                    required property var modelData
                    Label {
                        text: Theme.formatValue(modelData.toHz, "Hz", 1)
                        color: Theme.textPrimary
                    }
                    ActionButton {
                        variant: "danger"
                        text: qsTr("Retirer")
                        enabled: inspector.controller.editable && inspector.step.bands.length > inspector.controller.limits.minBands
                        onClicked: {
                            inspector.controller.cut(inspector.row, inspector.step, false, modelData.toHz);
                            cuts.close();
                        }
                    }
                }
            }
            DspSheetButton {
                id: cutSheet
                stage: "mx_laneSplit_{width}"
                visible: !!inspector.controller.parameters?.internalSynthDefs?.[stage]
                descriptors: inspector.controller.parameters?.internalSynthDefs?.[stage] || ({})
                dspLibrary: inspector.controller.dspLibrary
                dspTarget: ({
                        scope: "synthdef",
                        targetId: ""
                    })
                context: ({
                        width: inspector.lane.width,
                        targetLabel: inspector.row.title
                    })
                onClicked: openDetached()
            }
            ValueField {
                id: frequency
                unit: "Hz"
                color: cutSheet.highlightedKeys.includes("hz") ? Theme.focusRing : Theme.textPrimary
                HoverHandler {
                    onHoveredChanged: cutSheet.highlightControl("hz", hovered)
                }
                placeholderText: qsTr("Fréquence en Hz (1.5k accepté)")
                Accessible.name: placeholderText
            }
            ActionButton {
                text: qsTr("Ajouter la coupure")
                readonly property real hz: Theme.parseHz(frequency.text)
                enabled: inspector.controller.editable && inspector.step?.bands?.length < inspector.controller.limits.maxBands && !!frequency.text.trim() && Number.isFinite(hz) && hz >= inspector.step?.cutLimits?.min && hz > inspector.step?.bands?.[0]?.fromHz && hz < inspector.step?.cutLimits?.max && !inspector.step?.bands?.some(b => b.toHz === hz)
                onClicked: {
                    inspector.controller.cut(inspector.row, inspector.step, true, hz);
                    cuts.close();
                }
            }
        }
    }
}
