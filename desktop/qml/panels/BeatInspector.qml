pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"

ColumnLayout {
    id: panel
    required property var controller
    readonly property var frame: controller.beatFrame
    readonly property bool locked: controller.beatActive || controller.beatPending
    readonly property bool standalone: mode.currentIndex === 3
    readonly property bool localClick: frame?.mode === "metronome"
    readonly property bool analyzes: frame?.mode === "publish" || frame?.mode === "audio"
    readonly property bool cueValid: level.valid && meter.valid && accent.valid && level.value + accent.value <= 0
    readonly property var cueSettings: ({level:level.value, meter:meter.value, accent:accent.value})
    readonly property string point: controller.beatPoint
    readonly property var owner: controller.rowOf(point.split("@")[0])?.owner
    readonly property int channels: owner?.width ?? 0
    readonly property var ranges: {
        const choices = []
        for (let i = 1; i <= channels; ++i) {
            choices.push({label:String(i), key:i + ":1"})
            if (i < channels) choices.push({label:i + "–" + (i+1), key:i + ":2"})
        }
        return choices
    }
    component NumberField: RowLayout {
        id: editor
        property var sheet: null
        property string key: ""
        readonly property bool highlighted: !!sheet?.highlightedKeys.includes(key)
        HoverHandler { onHoveredChanged: editor.sheet?.highlightControl(editor.key, hovered) }
        required property string title
        required property int initial
        property int low: -1000
        property int high: 1000
        readonly property int value: Number(field.text)
        readonly property bool valid: field.acceptableInput
        property alias input: field
        Layout.fillWidth: true
        Label { text: editor.title; Layout.fillWidth: true; color: editor.highlighted ? Theme.focusRing : Theme.textPrimary; wrapMode: Text.Wrap }
        Styled.TextField {
            id: field
            Layout.preferredWidth: 84
            Accessible.name: parent.title
            text: String(parent.initial)
            validator: IntValidator { bottom: field.parent.low; top: field.parent.high; locale: "C" }
            color: acceptableInput ? Theme.textPrimary : Theme.warn
        }
    }
    function reading(value) { return Number.isFinite(value) ? Theme.decimal(value, 2) : "—" }
    readonly property string progress: {
        if (!controller.connected) return qsTr("Connexion au service interrompue.")
        if (!controller.running) return qsTr("Démarrez le moteur audio pour mesurer le tempo.")
        if (controller.beatError) return controller.beatError
        if (controller.beatPending) return controller.commandDelayed ? qsTr("Le moteur tarde à répondre. Voir Diagnostic → Journal.") : qsTr("Commande en cours…")
        if (!frame || !controller.beatActive) {
            if (mode.currentIndex < 2 && range.currentIndex < 0) return qsTr("Choisissez les canaux à analyser.")
            if (mode.currentIndex < 2 && loss.currentIndex < 0) return qsTr("Choisissez le comportement en cas de perte du rythme.")
            return ""
        }
        if (frame.time === undefined) return controller.beatDelayed ? qsTr("Aucune mesure reçue. Voir Diagnostic → Journal.") : qsTr("En attente de la première mesure…")
        if (controller.beatDelayed) return qsTr("Mesures interrompues. Dernières valeurs reçues affichées. Voir Diagnostic → Journal.")
        if (!analyzes || frame.lost) return ""
        if (frame.locked) return frame.manual ? qsTr("Grille confirmée") : qsTr("Tempo fixe actif")
        if (frame.detectedBpm > 0) return frame.review ? qsTr("Placez A et B puis confirmez la grille.") : qsTr("Tempo estimé, stabilisation en cours.")
        if (frame.mark >= 0) return qsTr("Attaques reçues, recherche d’un rythme régulier.")
        const samples = frame.wave || []
        if (!samples.length) return qsTr("En attente du niveau audio…")
        for (let i = 1; i < samples.length; i += 2)
            if (samples[i] > 0) return qsTr("Signal présent, aucune attaque détectée.")
        return qsTr("Silence. Vérifiez le point de mesure et les canaux.")
    }
    property var ports: []
    property string portError: ""
    onPointChanged: range.currentIndex = -1
    function channelText(point) {
        const parts = point.split("#")[1].split(":")
        return controller.channelRange(Number(parts[0]),Number(parts[1]))
    }
    function refreshPorts() {
        const connection = controller.epoch
        ports = []
        portError = ""
        controller.resources.beatPorts(panel, (data,error) => {
            if (controller.epoch !== connection) return
            portError = error || ""
            ports = Array.from(data?.ports || [])
            output.currentIndex = 0
        })
    }
    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: panel.localClick ? qsTr("Métronome") : qsTr("Détection de tempo")
            font.pixelSize: Theme.fontTitle
            color: Theme.textPrimary
            wrapMode: Text.Wrap
        }
        DspSheetButton {
            id: beatSheet
            value: ({lowHz: panel.controller.beatActive ? (panel.frame?.lowHz ?? 0) : (filterMode.currentIndex ? cutoff.value : 0)})
            objectName: "beat-sheet"
            stage: "mx_laneBeat_{width}"
            descriptors: panel.controller.parameters?.internalSynthDefs?.[stage] || ({})
            visible: available
            dspLibrary: panel.controller.dspLibrary
            dspTarget: ({scope:"synthdef", targetId:""})
            context: ({width:Number((panel.frame?.point?.split("#")[1] || panel.ranges[range.currentIndex]?.key || "").split(":")[1]) || undefined,
                       targetLabel:panel.owner?.name || ""})
        }
    }
    Label {
        Layout.fillWidth: true
        text: panel.controller.beatLabel + (panel.frame?.lost ? (panel.frame.sending ? qsTr(" · maintien") : qsTr(" · pause")) : panel.frame?.mode === "follow" && panel.frame?.peers > 0 ? qsTr(" · synchronisé") : "")
        color: panel.frame?.lost ? Theme.warn : Theme.textPrimary
        wrapMode: Text.Wrap
    }
    Label {
        objectName: "beat-progress"
        Layout.fillWidth: true
        visible: text.length > 0
        wrapMode: Text.Wrap
        color: panel.controller.beatWarning || !panel.controller.running || !panel.controller.connected ? Theme.warn : Theme.textPrimary
        text: panel.progress
    }
    Label {
        objectName: "beat-diagnostics"
        Layout.fillWidth: true
        visible: panel.controller.beatActive
        wrapMode: Text.Wrap
        color: Theme.textSecondary
        text: !panel.frame ? "" : [
            !panel.analyzes ? "" : qsTr("Détection %1 BPM · Phase %2 ms · Dérive %3 ms/min").arg(panel.reading(panel.frame.detectedBpm)).arg(panel.reading(panel.frame.phaseMs)).arg(panel.reading(panel.frame.driftMsMin)),
            !panel.analyzes ? "" : qsTr("Confiance %1 % · %2").arg(panel.frame.confidence ?? 0).arg(panel.frame.locked ? qsTr("Tempo verrouillé") : qsTr("En attente")),
            panel.frame.port >= 0 ? qsTr("Gigue logicielle max. %1 ms").arg(panel.reading(panel.frame.jitterMs)) : "",
            panel.frame.port >= 0 ? qsTr("MIDI %1 ms · Retard logiciel max. %2 ms").arg(panel.frame.midiMs ?? 0).arg(panel.reading(panel.frame.midiLateMs)) : "",
            panel.frame.mode === "publish" ? qsTr("Link %1 ms").arg(panel.frame.linkMs ?? 0) : "",
            panel.frame.cue ? qsTr("Clic Cue %1 dB · %2 temps").arg(panel.frame.cue.level).arg(panel.frame.cue.meter) : ""
        ].filter(Boolean).join("\n")
    }
    BeatGrid {
        controller: panel.controller
        visible: panel.controller.beatActive && panel.analyzes
        Layout.fillWidth: true
    }
    Label {
        visible: panel.controller.beatActive
        text: !panel.frame ? "" : [
            panel.localClick ? qsTr("Métronome · Cue seul") : panel.frame.mode === "audio" ? qsTr("Autonome") : (panel.frame.mode === "publish" ? qsTr("Pilotage Link") : qsTr("Suivi Link")) + qsTr(" · %1 pair(s)").arg(panel.frame.peers ?? 0),
            !panel.analyzes ? "" : qsTr("Canaux %1").arg(panel.channelText(panel.frame.point)),
            panel.localClick || panel.frame.port < 0 ? qsTr("Sans MIDI") : qsTr("MIDI Clock · %1").arg(panel.ports[panel.frame.port] || (panel.frame.port + 1))
        ].filter(Boolean).join(" · ")
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Theme.textPrimary
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: !panel.controller.beatActive
        enabled: !panel.locked
        Label { text: qsTr("Source du tempo"); color: Theme.textPrimary }
        Styled.ComboBox {
            id: mode
            objectName: "beat-mode"
            Layout.fillWidth: true
            model: [qsTr("Audio · autonome"), qsTr("Audio · piloter Link"), qsTr("Suivre Link"),qsTr("Métronome seul sur Cue")]
        }
        Label {
            visible: mode.currentIndex < 2
            text: qsTr("Canaux à analyser")
            color: Theme.textPrimary
        }
        Styled.ComboBox {
            id: range
            objectName: "beat-range"
            visible: mode.currentIndex < 2
            Layout.fillWidth: true
            model: panel.ranges
            textRole: "label"
            currentIndex: -1
            displayText: currentIndex < 0 ? qsTr("Choisir un canal ou une paire…") : currentText
        }
        Styled.ComboBox {
            id: filterMode
            HoverHandler { onHoveredChanged: beatSheet.highlightControl("lowHz", hovered) }
            visible: mode.currentIndex < 2
            Layout.fillWidth: true
            model: [qsTr("Analyser tout le spectre"),qsTr("Isoler le grave pour la détection")]
        }
        NumberField { id: cutoff; sheet: beatSheet; key: "lowHz"; visible: mode.currentIndex < 2 && filterMode.currentIndex === 1; title: qsTr("Passe-bas (Hz)"); initial: 150; low: 20; high: 20000 }
        Label { visible: mode.currentIndex < 2; text: qsTr("Si les attaques disparaissent"); color: Theme.textPrimary }
        Styled.ComboBox {
            id: loss
            objectName: "beat-loss"
            Layout.fillWidth: true
            visible: mode.currentIndex < 2
            model: [qsTr("Garder le dernier tempo"), qsTr("Suspendre les impulsions et le clic")]
            currentIndex: -1
            displayText: currentIndex < 0 ? qsTr("Choisir le comportement…") : currentText
        }
        Styled.ComboBox {
            id: review
            objectName: "beat-review"
            visible: mode.currentIndex < 2
            Layout.fillWidth: true
            model: [qsTr("Tempo fixe automatique"), qsTr("Attendre la confirmation A et B")]
        }
        NumberField { id: manual; sheet: clickSheet; key: "bpm"; input.objectName: "beat-manual"; visible: panel.standalone; title: qsTr("Tempo (BPM)"); initial: 120; low: 1; high: 600 }
        RowLayout {
            visible: !panel.standalone
            Label { text: qsTr("MIDI Clock"); color: Theme.textPrimary }
            ActionButton {
                text: qsTr("Lister les sorties")
                enabled: panel.controller.running && panel.controller.connected
                onClicked: panel.refreshPorts()
            }
        }
        Styled.ComboBox {
            id: output
            visible: !panel.standalone
            objectName: "beat-port"
            Layout.fillWidth: true
            model: [qsTr("Sans sortie MIDI")].concat(panel.ports)
        }
        Label {
            Layout.fillWidth: true
            visible: text.length > 0
            text: panel.standalone ? "" : panel.portError
            color: Theme.warn
            wrapMode: Text.Wrap
        }
        Label {
            visible: mode.currentIndex === 1
            text: qsTr("La grille fixe pilotera le tempo de la session Link. En cas de perte, Link continue sans nouvel envoi de tempo.")
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.warn
        }
        Label {
            visible: midi.visible || link.visible
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: qsTr("Compensation en ms · négatif pour avancer, positif pour retarder")
            color: Theme.textSecondary
        }
        NumberField { id: midi; visible: !panel.standalone && output.currentIndex > 0; title: qsTr("Sortie MIDI"); initial: 0 }
        NumberField { id: link; visible: mode.currentIndex === 1; title: qsTr("Publication Link"); initial: 0; input.objectName: "beat-link" }
        RowLayout {
            Styled.ComboBox {
                id: clickMode
                visible: !panel.standalone
                objectName: "beat-click"
                Layout.fillWidth: true
                model: [qsTr("Sans métronome"),qsTr("Métronome sur Cue")]
            }
            DspSheetButton {
                id: clickSheet
                objectName: "beat-click-sheet"
                value: panel.standalone ? Object.assign({bpm:manual.value},panel.cueSettings) : panel.cueSettings
                stage: "mx_beatClick"
                descriptors: panel.controller.parameters?.internalSynthDefs?.[stage] || ({})
                visible: available && (panel.standalone || clickMode.currentIndex === 1)
                dspLibrary: panel.controller.dspLibrary
                dspTarget: ({scope:"synthdef", targetId:""})
                context: ({targetLabel:"Cue"})
            }
        }
        ColumnLayout {
            visible: panel.standalone || clickMode.currentIndex === 1
            Layout.fillWidth: true
            NumberField { id: level; objectName: "beat-level"; sheet: clickSheet; key: "level"; title: qsTr("Niveau (dB)"); initial: -24; low: -90; high: 0 }
            NumberField { id: meter; objectName: "beat-meter"; sheet: clickSheet; key: "meter"; title: qsTr("Temps par mesure"); initial: 4; low: 1; high: 64 }
            NumberField { id: accent; objectName: "beat-accent"; sheet: clickSheet; key: "accent"; title: qsTr("Accent du premier temps (dB)"); initial: 0; low: 0; high: 90 }
            Label { visible: level.value + accent.value > 0; text: qsTr("Niveau + accent limité à 0 dB"); color: Theme.warn }
        }
        ActionButton {
            objectName: "beat-start"
            text: panel.standalone ? qsTr("Démarrer les bips sur Cue") : mode.currentIndex === 1 ? qsTr("Activer le pilotage Link") : mode.currentIndex === 2 ? qsTr("Rejoindre Link") : qsTr("Démarrer la détection")
            enabled: panel.controller.editable && !!panel.owner && (mode.currentIndex >= 2 || (range.currentIndex >= 0 && loss.currentIndex >= 0))
                && (mode.currentIndex >= 2 || !filterMode.currentIndex || cutoff.valid)
                && (panel.standalone || output.currentIndex <= 0 || midi.valid) && (mode.currentIndex !== 1 || link.valid)
                && (panel.standalone ? manual.valid && panel.cueValid : !clickMode.currentIndex || panel.cueValid)
            onClicked: panel.controller.applyBeat(panel.standalone
                ? {mode:"metronome", point:panel.point+"#1:1", bpm:manual.value, cue:panel.cueSettings}
                : Object.assign({
                midiMs: output.currentIndex > 0 ? midi.value : 0,
                linkMs: mode.currentIndex === 1 ? link.value : 0,
                mode: ["audio","publish","follow"][mode.currentIndex],
                point: panel.point + "#" + (mode.currentIndex === 2 ? "1:1" : panel.ranges[range.currentIndex].key),
                review: mode.currentIndex < 2 && review.currentIndex === 1, port: output.currentIndex - 1, loss: loss.currentIndex === 0 ? "hold" : "pause"
            }, mode.currentIndex < 2 && filterMode.currentIndex ? {lowHz:cutoff.value} : {},
               clickMode.currentIndex ? {cue:panel.cueSettings} : {}))
        }
    }
    ActionButton {
        objectName: "beat-toggle-click"
        visible: panel.controller.beatActive && !panel.localClick
        enabled: !panel.controller.beatPending && (!!panel.frame?.cue || panel.cueValid)
        text: panel.frame?.cue ? qsTr("Couper les bips sur Cue") : qsTr("Bips sur Cue · %1 dB").arg(level.value)
        onClicked: panel.controller.applyBeat({mode:"click",cue:panel.frame.cue ? null : panel.cueSettings})
    }
    ActionButton {
        objectName: "beat-stop"
        visible: panel.controller.beatActive
        enabled: !panel.controller.beatPending
        text: panel.localClick ? qsTr("Arrêter le métronome") : qsTr("Arrêter et déconnecter")
        onClicked: panel.controller.applyBeat({mode:"off"})
    }
    ActionButton {
        enabled: !panel.locked
        text: qsTr("Retirer le bloc")
        onClicked: {
            panel.controller.resetBeat()
            panel.controller.beatSelected = false
            panel.controller.beatPoint = ""
        }
    }
}
