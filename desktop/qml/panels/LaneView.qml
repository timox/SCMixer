pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import QtQuick.Dialogs as Dialogs
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../espace"
import "LanePresentation.js" as Presentation
import "ProbeAnalysis.js" as ProbeAnalysis
import "FixedConsole.js" as Plan
import "LaneMap.js" as LaneMap
import "../tabs/DspDictionary.js" as Dictionary
import "../controls/Contract.js" as Contract

ColumnLayout {
    id: view
    objectName: "lane-view"
    required property var resources
    required property var client
    required property bool running
    required property var parameters
    // Set on creation of this editor instance; never retarget an outstanding request.
    property string modelId: ""
    property string deliveryTarget: ""
    readonly property bool circuitMode: modelId !== ""
    signal rootSelected(var lane)
    signal returnToCard()
    readonly property alias settingsHost: settingsHost
    readonly property string settingsStage: settingsAvailable(currentRow, currentStep) ? currentStep.stage : ""
    property var stageDsp: null
    property alias libraryOpen: libraryPanel.ouvert
    property alias inspectorOpen: inspectorPanel.ouvert
    property var lanes: []
    property var runtime: null
    property var mixerCheck: null
    property bool fixedMode: false
    readonly property string fixedProblem: Plan.problem(lanes)
    onFixedProblemChanged: if (fixedProblem && fixedMode) {
        fixedMode = false
        message = fixedProblem
    }
    function openFixed() {
        if (fixedProblem) { message = fixedProblem; return }
        inspectorOpen = false
        libraryOpen = false
        fixedMode = true
    }
    property var insertion: null
    property string pending: ""
    property string message: ""
    property var undo: null
    property int readId: 0
    property bool loaded: false
    property int epoch: 0
    property bool completed: false
    property string readError: ""
    readonly property bool connected: client?.connected === true
    readonly property bool editable: connected && (running || circuitMode) && !pending && !readError
    // Réglages (potentiomètres) : jamais désactivés par une commande en cours, sinon le glissement est coupé
    // au premier envoi. Les valeurs reçues pendant la commande sont fusionnées par étape et partent dès la fin de
    // la commande, à la révision rendue par le moteur.
    readonly property bool adjustable: connected && (running || circuitMode) && !readError
    // File des réglages : {"couloir/étape": {laneId, stepId, fields}}.
    property var editQueue: ({})
    // Dernière révision rendue par une réponse du moteur, par couloir (peut précéder lanes.changed).
    property var knownRevisions: ({})
    function laneRevision(laneId) {
        const lane = lanes.find(l => l.id === laneId);
        return Math.max(lane ? lane.revision : -1, knownRevisions[laneId] ?? -1);
    }

    // Couloirs relus un par un depuis le départ de la lecture complète en cours : sa réponse peut les précéder.
    property var reread: ({})
    function refresh() {
        const read = ++readId;
        if (!resources?.readLanes || !connected)
            return;
        reread = ({});
        resources.readLanes(view, (data, error) => {
            if (read !== readId || !connected)
                return;
            loaded = true;
            readError = error || "";
            if (error)
                return;
            const latest = LaneMap.keepReread(data, lanes, Object.keys(reread));
            if (JSON.stringify(lanes) !== JSON.stringify(latest.lanes))
                lanes = latest.lanes;
            forgetActiveHidden(null);
            checkUndo();
            if (!latest.ordered)
                refresh();
        });
    }
    function updateOffer(data) {
        if (!data?.variantId || (!data.removed && !data.label)) return
        // Model offers are target-specific. Ask the same scoped catalogue that supplied
        // the initial library; a variant notification alone cannot certify VST3 admission.
        if (circuitMode) {
            refresh();
            return;
        }
        const [scope,stage] = data.id.split(".")
        let changed = false
        const next = lanes.map(lane => {
            if (!lane.library || (scope === "output" && lane.width !== 2)) return lane
            const offers = lane.library.slice()
            const index = offers.findIndex(o => o.variantId === data.variantId)
            if (data.removed) {
                if (index < 0) return lane
                offers.splice(index,1)
            } else {
                if (index >= 0 && offers[index].label === data.label) return lane
                const after = offers.find(o => o.type === "processing")?.after
                if (!after) return lane
                const offer = {type:"processing",stage,after,variantId:data.variantId,label:data.label,category:data.category}
                if (index < 0) offers.push(offer)
                else offers[index] = offer
            }
            changed = true
            return Object.assign({},lane,{library:offers})
        })
        if (changed) lanes = next
    }
    function checkUndo() {
        if (!undo)
            return;
        const lane = lanes.find(l => l.id === undo.lane);
        if (undo.kind === "removedBus" ? !!lane : (!lane || lane.revision !== undo.revision || (undo.kind === "createdBus" && !lane.canRemove)))
            undo = null;
    }
    // Pilotage par les événements (consigne pilotage-evenements-agent.md) : lanes.changed désigne un couloir
    // et sa révision. Seul ce couloir est relu (GET /api/lanes/:id), une révision connue est ignorée,
    // et seule la carte de ce couloir se redessine. Les événements rapprochés sont regroupés.
    property var laneQueue: ({})
    function laneChanged(laneId, revision) {
        if (!laneId)
            return;
        const known = lanes.find(l => l.id === laneId);
        if (known && Number.isFinite(revision) && known.revision >= revision)
            return;
        laneQueue[laneId] = true;
        laneFlush.restart();
    }
    Timer {
        id: laneFlush
        interval: 0
        onTriggered: {
            const ids = Object.keys(view.laneQueue);
            view.laneQueue = ({});
            if (!view.resources?.readLane) {
                view.refresh();
                return;
            }
            for (const id of ids)
                view.readOne(id, 0);
        }
    }
    function readOne(laneId, depth) {
        const connection = epoch;
        resources.readLane(laneId, view, (data, error, code) => {
            if (connection !== epoch || !connected)
                return;
            const previous = lanes.find(l => l.id === laneId);
            let result;
            if (code === "NOT_FOUND")
                result = LaneMap.removeLane(lanes, laneId);
            else if (error) {
                readError = error;
                return;
            } else
                result = LaneMap.mergeLane(lanes, data);
            readError = "";
            reread[laneId] = true;
            if (!result.changed)
                return;
            lanes = result.lanes;
            // Une étape masquée redevenue active réapparaît : son masquage est oublié.
            forgetActiveHidden(lanes.find(l => l.id === laneId) || null);
            checkUndo();
            // Les champs calculés des destinations (envois reçus, suppression possible) dépendent de ce couloir.
            const after = code === "NOT_FOUND" ? null : data;
            if (depth === 0 && LaneMap.targetsChanged(previous, after))
                refresh();
            else if (depth === 0)
                for (const related of LaneMap.relatedLanes(previous, after))
                    if (related !== laneId && lanes.some(l => l.id === related))
                        readOne(related, 1);
        });
    }
    property var vstCatalog: null
    property var vstInserts: null
    property var sourceModel:null
    property var sourceCommands: null
    property var curves: null
    property var dspLibrary: null
    property string limitsError: ""
    property var limits: ({})
    property string selectedLane: ""
    property string selectedOwner: ""
    property string selectedStep: ""
    property string refused: ""
    property var readings: ({})
    property var reductions: ({})
    // Spectre : points posés sur les cartes affichées, envoyés au moteur ; mesures reçues par laneSpectrum.
    property var spectra: ({})
    property var probeStats: ({})
    function resetProbe(point) {
        const kept = Object.assign({}, probeStats);
        delete kept[point];
        probeStats = kept;
    }
    property var spectrumBandsHz: []
    property string spectrumSent: "[]"
    property string spectrumError: ""
    // Points que scsynth n'a pas pu poser (étape sans nœud actif) : signalés sur leur carte de mesure.
    property var spectrumUnplaced: []
    // Points mesurés : mesures posées sur les cartes affichées (« couloir@étape », couloirs racines affichés
    // et leurs bandes, étape présente dans le moteur).
    readonly property var displayedLanes: listedLanes.map(l => l.id)
    readonly property var spectrumWanted: {
        if (circuitMode || !(visible && running && connected && resources?.setLaneSpectrum)) return []
        if (fixedMode && !fixedProblem) return lanes.map(Plan.point).sort()
        return Object.keys(spectrumPoints).filter(point => {
            const at = point.indexOf("@"), lane = lanes.find(l => l.id === point.slice(0, at))
            return at > 0 && !!lane && displayedLanes.includes(LaneMap.rootId(lanes, lane.id))
                && (point.slice(at + 1) === "entry" || (lane.steps || []).some(st => st.id === point.slice(at + 1) && st.type !== "splitter" && !LaneMap.isAbsent(st)))
        }).map(point => spectrumKey(point)).sort()
    }
    onSpectrumWantedChanged: {
        if (JSON.stringify(spectrumWanted) !== spectrumSent) cancelCpu()
        if (loggedPoints?.some(point => !spectrumWanted.includes(point)))
            stopCapture(qsTr("Abonnement interrompu"))
        if (!spectrumWanted.length) { spectrumUpdate.stop(); sendSpectrum() }
        else spectrumUpdate.restart()
    }
    Timer { id:spectrumUpdate; interval:100; onTriggered:view.sendSpectrum() }
    function pruneSpectra(ids) {
        const kept = {};
        for (const point of ids)
            if (spectra[point] && !spectrumUnplaced.includes(point))
                kept[point] = spectra[point];
        spectra = kept;
        const stats = {};
        for (const point of Object.keys(kept))
            if (probeStats[point]) stats[point] = probeStats[point];
        probeStats = stats;
    }
    function sendSpectrum() {
        const ids = spectrumWanted, key = JSON.stringify(ids);
        if (circuitMode || key === spectrumSent || !connected || !resources?.setLaneSpectrum)
            return;
        const connection = epoch;
        spectrumSent = key;
        pruneSpectra(ids);
        resources.setLaneSpectrum(ids, view, (data, error) => {
            if (connection !== epoch)
                return;
            spectrumError = error || "";
            if (error)
                spectrumSent = "";
        });
    }
    onRunningChanged: if (!running) {
        resetBeat()
        readings = ({});
        reductions = ({});
    }
    readonly property var rows: Presentation.rows(lanes)
    readonly property var currentRow: rows.find(row => row.owner.id === selectedOwner) || rows.find(row => row.owner.id === currentLane) || rows[0]
    readonly property var currentStep: currentRow?.steps.find(s => s.id === selectedStep)

    // ---- Cartes des couloirs (design system, Couloirs § 10) -------------------------------------------
    // Réglages locaux de la vue, sans effet sur le son :
    // - hidden / shown : étapes contournées cachées ou montrées explicitement {"couloir/étape": true},
    //   distinctes de l'état audio « contourné » (step.bypass), lu dans le moteur (§ 9.2 bis) ;
    // - hideBypassed : « Cacher les étapes contournées » (étapes fixes), coché par défaut (§ 10.4) ;
    // - placements : position des blocs {couloir: {nœud: {x, y}}} (§ 10.1) ;
    // - sessionFrames : positions des cadres sur la carte commune.
    Settings {
        id: mapSettings
        category: view.circuitMode ? "LaneMap/" + view.modelId : "LaneMap"
        property bool compactCards: false
        property bool hideBypassed: true
        property string hidden: "{}"
        property string shown: "{}"
        property string placements: "{}"
        property string currentLane: ""
        property string sessionFrames: "{}"
        property string circuitNotes: "{}"
        property string padPoints: "{}"
    }
    function mapPreference(key) { return mapSettings[key] }
    function resetModelProbes() {
        spectra = ({})
        probeStats = ({})
        spectrumSent = ""
        spectrumUpdate.restart()
    }
    property QtObject probeSettings: QtObject {
        property string spectrumPoints: "{}"
        property string spectrumChannels: "{}"
        property string spectrumFields: "{}"
    }
    property alias compactCards: mapSettings.compactCards
    property alias hideBypassed: mapSettings.hideBypassed
    property bool revealHidden: false
    function readJson(text) {
        try {
            const parsed = JSON.parse(text);
            return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : ({});
        } catch (error) {
            return ({});
        }
    }
    readonly property var hiddenSteps: readJson(mapSettings.hidden)
    readonly property var shownSteps: readJson(mapSettings.shown)
    readonly property var placements: readJson(mapSettings.placements)
    readonly property var sessionFrames: readJson(mapSettings.sessionFrames)
    readonly property var listedLanes: lanes.filter(l => l.kind !== "band")
    readonly property var defaultLane: circuitMode ? listedLanes.find(l => l.kind === "bus") ?? listedLanes[0] : listedLanes[0]
    readonly property string currentLane: lanes.some(l => l.id === mapSettings.currentLane && l.kind !== "band")
        ? mapSettings.currentLane : (defaultLane?.id ?? "")
    readonly property alias toolsHost: mapTools
    readonly property var laneMapCanvas: mapLoader.item
    property var menuHost: laneMapCanvas?.menus ?? null
    function mapOptions(laneId) {
        return {hidden: hiddenSteps, shown: shownSteps, hideBypassedFixed: hideBypassed, showHidden: revealHidden,
                spectrumPoints: spectrumPoints, notes: notes, pads: pads, beatPoint: beatPoint};
    }
    readonly property var notes: readJson(mapSettings.circuitNotes)
    // Surfaces X/Y posées sur la carte : {point: {x, y}}, chaque axe désigne un réglage par « étape/champ ».
    readonly property var pads: readJson(mapSettings.padPoints)
    signal localEdit()
    function setPad(point, axes) {
        const next = Object.assign({}, pads);
        if (axes) next[point] = {x: axes.x || "", y: axes.y || ""};
        else delete next[point];
        mapSettings.padPoints = JSON.stringify(next);
        localEdit()
    }
    // Réglages continus des traitements ajoutés d'un couloir, avec leur valeur confirmée.
    function padChoices(row) {
        const list = [];
        for (const step of row?.owner.steps || []) {
            if (!step.custom || !["processing", "faust"].includes(step.type) || step.stage === "bandCompressor") continue;
            const descriptor = stepDescriptor(row.lane, step), settings = step.type === "faust" ? step.values : step.settings || {};
            const fields = (step.variant?.controls || []).map(c => Object.assign({}, c, {key: c.name, label: c.name, type: "number", variable: true,
                    unit: descriptor?.implementation?.parameters?.find(p => p.name === c.name)?.unit || c.unit || ""}))
                .concat((descriptor?.fields || []).filter(f => Contract.applies(f, settings, {width: row.lane.width})));
            for (const field of fields) {
                const value = field.variable ? step.variant.values?.[field.key] ?? field["default"] : settings[field.key];
                if (!["number", "integer"].includes(field.type) || !(field.max > field.min) || !Number.isFinite(value)) continue;
                const name = field.label || field.key;
                list.push({id: step.id + "/" + field.key, step, key: field.key, variable: field.variable === true, field, value, name,
                           label: title(row.lane, step) + " · " + name});
            }
        }
        return list;
    }
    readonly property var spectrumPoints: readJson(probeSettings.spectrumPoints)
    // Préférences locales indépendantes des abonnements audio et de l’historique.
    readonly property var spectrumFields: readJson(probeSettings.spectrumFields)
    function visibleFields(point) {
        const saved = spectrumFields[point];
        return Array.isArray(saved) ? saved : ["peakDb", "momentaryLufs"];
    }
    function setVisibleFields(point, fields) {
        const next = Object.assign({}, spectrumFields);
        if (fields === null) delete next[point];
        else next[point] = fields;
        probeSettings.spectrumFields = JSON.stringify(next);
    }
    readonly property var spectrumChannels: readJson(probeSettings.spectrumChannels)
    // La largeur du bus reste inchangée. Seule la topologie détermine la paire utile.
    function probePair(point) {
        const [id, after] = point.split("@")
        let lane = lanes.find(l => l.id === id)
        if (!lane || lane.width <= 2) return null
        for (let depth = 0; lane?.kind === "band" && depth < 16; ++depth) {
            const parent = lanes.find(l => l.id === lane.parentLaneId)
            const split = parent?.steps?.find(s => s.id === lane.splitterId)
            if (split?.mode === "pairs") {
                const index = split.bands.findIndex(b => b.laneId === lane.id)
                return index < 0 ? null : {first: parent.inputPairs?.[index]}
            }
            lane = parent
        }
        if (lane?.kind !== "source") return null
        const steps = lane.steps || []
        const end = lane.id === id ? steps.findIndex(s => s.id === after) : steps.length
        const split = steps.find(s => s.mode === "pairs")
        const sum = split ? LaneMap.sumAfter(steps, steps.indexOf(split), split.id) : -1
        return end >= 0 && (steps[0]?.inputFold || (sum >= 0 && end >= sum)) ? {sum:true} : null
    }
    function measuredChannels(point) {
        const range = spectrumChannels[point]
        if (range === "all") return null
        const width = lanes.find(l => l.id === point.split("@")[0])?.width
        if (range && range.first + range.width - 1 <= width) return range
        return probePair(point) ? {first:1, width:2} : null
    }
    function spectrumKey(point) {
        const range = measuredChannels(point)
        return range ? point + "#" + range.first + ":" + range.width : point
    }
    function setMeasuredChannels(point, range) {
        const next = Object.assign({}, spectrumChannels)
        if (range) next[point] = range
        else if (probePair(point)) next[point] = "all"
        else delete next[point]
        probeSettings.spectrumChannels = JSON.stringify(next)
    }
    function setSpectrumPoint(point, on) {
        if (circuitMode) return;
        const next = Object.assign({}, spectrumPoints);
        if (on)
            next[point] = on;
        else
            delete next[point];
        probeSettings.spectrumPoints = JSON.stringify(next);
    }
    function openLane(id) {
        if (!lanes.some(l => l.id === id))
            return;
        selectLaneOnly(id);
        laneMapCanvas?.focusLane(id);
    }
    function fitSession() { laneMapCanvas?.fit() }
    function selectRoot(id) {
        const root = LaneMap.rootId(lanes, id);
        mapSettings.currentLane = root;
        const lane = lanes.find(l => l.id === root);
        if (lane) rootSelected(lane);
    }
    function selectLaneOnly(id) {
        const row = rows.find(r => !r.depth && r.lane.id === id);
        if (row && selectedLane !== id)
            select(row, null);
        else
            selectRoot(id);
    }
    // ◂ ▸ : couloir précédent ou suivant dans l’ordre du sélecteur.
    function stepLane(offset) {
        const ids = listedLanes.map(l => l.id);
        const i = ids.indexOf(currentLane);
        if (ids.length)
            openLane(ids[(i + offset + ids.length) % ids.length]);
    }
    function saveFrame(id, point) {
        const next = Object.assign({}, sessionFrames);
        next[id] = Object.assign({}, next[id], {x: Math.round(point.x), y: Math.round(point.y)});
        mapSettings.sessionFrames = JSON.stringify(next);
    }

    function resizeFrame(id, size) {
        const next = Object.assign({}, sessionFrames);
        next[id] = Object.assign({}, next[id], {w: Math.round(size.w), h: Math.round(size.h)});
        mapSettings.sessionFrames = JSON.stringify(next);
    }
    function resetFrameSize(id) {
        const next = Object.assign({}, sessionFrames)
        if (!next[id]) return
        if (Number.isFinite(next[id].x)) next[id] = {x: next[id].x, y: next[id].y}
        else delete next[id]
        mapSettings.sessionFrames = JSON.stringify(next)
    }
    function arrangeAll() {
        mapSettings.placements = "{}"
        mapSettings.sessionFrames = "{}"
    }

    function placementsFor(id) {
        return placements[id] || ({});
    }
    function savePlacement(laneId, nodeId, point) {
        const next = Object.assign({}, placements);
        next[laneId] = Object.assign({}, next[laneId], {[nodeId]: {x: Math.round(point.x), y: Math.round(point.y)}});
        mapSettings.placements = JSON.stringify(next);
    }
    // Côté d'attache choisi à la main pour un bout de lien (end : "from" ou "to") ; side vide : automatique.
    function savePortSide(laneId, key, end, side, at) {
        const next = Object.assign({}, placements);
        const own = Object.assign({}, next[laneId]);
        const ports = Object.assign({}, own["#ports"]);
        const entry = Object.assign({}, ports[key]);
        if (side) entry[end] = side; else delete entry[end];
        if (side && Number.isFinite(at)) entry[end + "At"] = at; else delete entry[end + "At"];
        if (Object.keys(entry).length) ports[key] = entry; else delete ports[key];
        own["#ports"] = ports;
        next[laneId] = own;
        mapSettings.placements = JSON.stringify(next);
    }
    function resetPlacements(laneId) {
        const next = Object.assign({}, placements);
        delete next[laneId];
        mapSettings.placements = JSON.stringify(next);
    }
    // « Masquer » n'existe que sur une étape contournée. Aucune commande moteur.
    function setHidden(owner, step, hide) {
        if (hide && step?.bypass !== true)
            return;
        const key = LaneMap.hiddenKey(owner, step.id);
        const hidden = Object.assign({}, hiddenSteps), shown = Object.assign({}, shownSteps);
        if (hide) {
            hidden[key] = true;
            delete shown[key];
        } else
            delete hidden[key];
        mapSettings.hidden = JSON.stringify(hidden);
        mapSettings.shown = JSON.stringify(shown);
    }
    // Faire apparaître une étape cachée (§ 10.5) ; reactivate la réactive aussi (commande moteur).
    function showStep(owner, step, reactivate) {
        const key = LaneMap.hiddenKey(owner, step.id);
        const hidden = Object.assign({}, hiddenSteps), shown = Object.assign({}, shownSteps);
        delete hidden[key];
        shown[key] = true;
        mapSettings.hidden = JSON.stringify(hidden);
        mapSettings.shown = JSON.stringify(shown);
        if (reactivate && step.canBypass === true) {
            const row = rowOf(owner);
            if (row) edit(row, step, {bypass: false}, false);
        }
    }
    // Étage fixe absent du moteur (couloir vide) : l'insérer le crée dans scsynth, actif (commande moteur).
    function insertStage(owner, step) {
        const row = rowOf(owner);
        if (row && step && LaneMap.isAbsent(step))
            edit(row, step, {bypass: false}, false);
    }
    // « Masquer toutes les contournées de ce couloir » : toutes ses étapes contournées, bandes comprises.
    function hideAllBypassed(rootLane) {
        const hidden = Object.assign({}, hiddenSteps), shown = Object.assign({}, shownSteps);
        for (const lane of lanes.filter(l => LaneMap.rootId(lanes, l.id) === rootLane))
            for (const step of lane.steps || [])
                if (step.bypass === true) {
                    const key = LaneMap.hiddenKey(lane.id, step.id);
                    delete shown[key];
                    hidden[key] = true;
                }
        mapSettings.hidden = JSON.stringify(hidden);
        mapSettings.shown = JSON.stringify(shown);
        revealHidden = false;
    }
    // « Rétablir l'affichage par défaut » : oublie les étapes montrées ou cachées une à une.
    function clearStepChoices() {
        mapSettings.hidden = "{}";
        mapSettings.shown = "{}";
        revealHidden = false;
    }
    // Le choix d'une étape redevenue active, ou retirée de son couloir, est oublié : elle réapparaît, et
    // redeviendra cachée par défaut si on la contourne à nouveau. Seuls les couloirs lus sont examinés.
    function forgetActiveHidden(lane) {
        for (const name of ["hidden", "shown"]) {
            const next = readJson(mapSettings[name]);
            let changed = false;
            for (const key of Object.keys(next)) {
                const slash = key.indexOf("/");
                const owner = lanes.find(l => l.id === key.slice(0, slash));
                if (!owner || (lane && owner.id !== lane.id))
                    continue;
                const step = (owner.steps || []).find(s => s.id === key.slice(slash + 1));
                if (step?.bypass !== true) {
                    delete next[key];
                    changed = true;
                }
            }
            if (changed)
                mapSettings[name] = JSON.stringify(next);
        }
    }
    function toggleSend(laneId, target) {
        const lane = lanes.find(l => l.id === laneId);
        if (!lane) return;
        setDestinations(lane, (lane.destinations || []).map(d => d.kind === "lane" && d.laneId === target ? Object.assign({}, d, {mute: !d.mute}) : d), false);
    }
    Component {
        id: destinationsEditor
        LaneDestinations {}
    }
    function editDestinations(laneId, targetId = "") {
        const lane = lanes.find(l => l.id === laneId);
        if (!lane) return;
        const dialog = destinationsEditor.createObject(view, {controller: view, lane, targetId});
        dialog.closed.connect(() => dialog.destroy());
        dialog.open();
    }
    // Bibliothèque ouverte depuis un lien de la carte : couloir et emplacements possibles à cet endroit.
    property var libraryTarget: null
    function openLibraryAt(ownerId, candidates, replacing) {
        libraryTarget = {owner: ownerId, candidates: candidates, replacing: replacing || null};
        libraryOpen = true;
    }
    property string beatPoint: ""
    property bool beatSelected: false
    property bool beatPending: false
    property var beatFrame: null
    // Le détail du tempo (attaques, crêtes, temps) n'est demandé au moteur que pendant que l'inspecteur Tempo
    // l'affiche (inspecteur ouvert, vue visible) ; sinon seuls les changements d'état arrivent.
    readonly property bool beatWatched: beatSelected && inspectorOpen && visible && beatActive && connected && running
    property bool beatWatchSent: false
    onBeatWatchedChanged: {
        // Détail demandé : il doit arriver dans les deux secondes ; rendu : plus rien à attendre.
        if (beatWatched)
            measurementDelay.restart()
        else {
            measurementDelay.stop()
            beatDelayed = false
        }
        syncBeatWatch()
    }
    function syncBeatWatch() {
        if (circuitMode || !connected || !running) {
            beatWatchSent = false
            return
        }
        if (beatWatchSent === beatWatched) return
        const wanted = beatWatched
        beatWatchSent = wanted
        resources.setBeatWatch(wanted, view, (_, error) => {
            if (error) {
                beatWatchSent = !wanted
                beatError = error
            }
        })
    }
    property bool beatDelayed: false
    property bool commandDelayed: false
    Timer {
        interval: 2000
        running: view.beatPending
        onTriggered: view.commandDelayed = true
    }
    Timer {
        interval: 2000
        id: measurementDelay
        onTriggered: view.beatDelayed = true
    }
    property string beatError: ""
    readonly property bool beatActive: !!beatFrame && beatFrame.mode !== "off"
    readonly property string beatWarning: beatError ? qsTr("Erreur") : commandDelayed ? qsTr("Réponse lente")
        : beatDelayed ? qsTr("Sans mesure") : ""
    readonly property string beatLabel: beatWarning || (!beatActive ? qsTr("Régler") : beatFrame.lost ? qsTr("Signal perdu")
        : beatFrame.bpm ? Theme.decimal(beatFrame.bpm, 1) + " BPM" : qsTr("Recherche…"))
    function resetBeat() {
        measurementDelay.stop()
        commandDelayed = false
        beatDelayed = false
        beatPending = false
        beatFrame = null
        beatError = ""
    }
    function openBeat(point) {
        if (circuitMode || (beatPending && point !== beatPoint)) return
        if (beatActive && point !== beatPoint) {
            message = qsTr("Arrêtez l’horloge active avant de déplacer le bloc.")
            point = beatPoint
        }
        const row = rowOf(point.split("@")[0])
        if (!row) return
        select(row, null)
        beatPoint = point
        beatSelected = true
        inspectorOpen = true
    }
    // Vue recréée (retour sur l'onglet) : l'état du tempo arrive seulement à ses changements, le dernier reçu
    // par le client sert de départ.
    function restoreBeat() {
        if (circuitMode) return
        const retained = client && client.retained ? client.retained("laneBeat") : null
        if (retained && retained.mode && retained.mode !== "off" && connected && running) receiveBeat(retained)
    }
    function receiveBeat(data) {
        if (data.mode === "off" || data.time === undefined) beatError = data.error || ""
        beatDelayed = false
        if (data.mode !== "off") beatPoint = data.point.split("#")[0]
        beatFrame = data.mode === "off" ? null : data
        // Sans détail demandé, rien n'arrive entre deux changements d'état : pas de délai à surveiller.
        if (beatWatched) measurementDelay.restart()
        else measurementDelay.stop()
    }
    function applyBeat(config, confirmed) {
        if (circuitMode || beatPending || !connected || !running) return
        const connection = epoch
        beatPending = true
        beatError = ""
        resources.setBeat(config, view, (_,error) => {
            if (connection !== epoch || !running) return
            beatPending = false
            commandDelayed = false
            if (error) beatError = error
            if (!error && confirmed) confirmed()
        })
    }
    function toolOffers(row) {
        if (!row) return [];
        const steps = row.owner.steps || [];
        const after = [null].concat(steps.filter(s => s.type !== "splitter" && !LaneMap.isAbsent(s)).map(s => s.id));
        const tools = [
            {type:"beat", label:qsTr("Détection de tempo · MIDI Clock et Link")},
            {type:"note", label:qsTr("Note sur le circuit")},
            {type:"stereoMeter", label:qsTr("Vumètre stéréo · deux canaux"),
             reason: row.owner.width >= 2 ? "" : qsTr("Deux canaux nécessaires · utilisez le vumètre par canal")},
            {type:"meter", label:qsTr("Vumètre · RMS et crête par canal")},
            {type:"pad", label:qsTr("Pad X/Y · deux réglages d’un geste")},
            {type:"spectrum", label:qsTr("Spectre et mesures · crête, RMS, LUFS…")},
            {type:"spectrogram", label:qsTr("Spectrogramme · évolution du spectre")}
        ].map(t => Object.assign(t, {tool:true, after}));
        if (circuitMode) return tools.filter(t => t.type === "note" || (t.type === "pad" && ["bus","band"].includes(row.owner.kind)));
        for (const tool of tools) {
            if (!["stereoMeter","meter","spectrum","spectrogram"].includes(tool.type)) continue
            tool.after = after.filter(id => !spectrumPoints[row.owner.id + "@" + (id ?? "entry")])
            if (!tool.after.length) tool.reason = qsTr("Toutes les liaisons sont mesurées · modifiez la sonde existante")
        }
        for (const step of steps.filter(LaneMap.isAbsent))
            tools.push({type:"fixed", tool:true, stage:step.stage, step, after:[step.id],
                        label:qsTr("%1 · à sa place fixe").arg(title(row.lane,step))});
        return tools;
    }
    function editNote(point) {
        noteDialog.point = point;
        noteField.text = notes[point] || "";
        noteDialog.open();
        noteField.forceActiveFocus();
    }
    Styled.Dialog {
        id: noteDialog
        property string point: ""
        title: qsTr("Note sur le circuit")
        help: qsTr("Note locale. Effacez le texte et enregistrez pour retirer la note.")
        parent: Overlay.overlay
        anchors.centerIn: parent
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton { text: qsTr("Enregistrer"); DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole }
        }
        Styled.TextField {
            id: noteField
            implicitWidth: Theme.laneCardWidth * 2
            Accessible.name: noteDialog.title
        }
        onAccepted: {
            const next = Object.assign({}, view.notes);
            if (noteField.text.trim()) next[point] = noteField.text.trim();
            else delete next[point];
            mapSettings.circuitNotes = JSON.stringify(next);
            localEdit()
        }
    }
    function openSheet(row, step) {
        if (!row || !step) return;
        select(row, step);
        inspectorOpen = true;
    }
    function removeStep(row, step) {
        if (!row || !step?.canRemove) return;
        mutate(row, step.id, qsTr("Retrait demandé…"), done => resources.removeLaneStep(row.lane.id, step.id, row.lane.revision, view, done), "structural", false);
    }
    // « Remplacer par » : entrée de la bibliothèque à la place d'une étape ajoutée (une révision).
    function replaceStep(row, step, entry) {
        if (!row || !step || !entry) return;
        const body = {type: entry.type};
        if (entry.stage) body.stage = entry.stage;
        if (entry.variantId) body.variantId = entry.variantId;
        if (entry.pluginPath) body.pluginPath = entry.pluginPath;
        if (entry.selection) body.selection = entry.selection;
        withVstPair(row, body, () => mutate(row, step.id, qsTr("Remplacement demandé…"), done => resources.replaceLaneStep(row.lane.id, step.id, body, row.lane.revision, view, done), "structural", false));
    }
    // « Dupliquer vers un autre couloir » : le type est instancié en fin de couloir, avec les réglages copiés.
    function duplicateTo(laneId, step, entry, after) {
        const row = rowOf(laneId);
        if (!row || !step || !entry) return;
        const body = {type: entry.type, after: after ?? undefined};
        if (entry.stage) body.stage = entry.stage;
        if (entry.variantId) body.variantId = entry.variantId;
        if (entry.type === "processing" && step.settings) body.settings = step.settings;
        if (entry.type === "vst3") body.pluginPath = step.plugin?.path;
        if (body.after === undefined) delete body.after;
        withVstPair(row, body, () => mutate(row, "dup-" + step.id, qsTr("Copie demandée…"), done => resources.insertLaneStep(laneId, body, row.lane.revision, view, done), "structural", false));
    }
    function renameLane(laneId, name) {
        const lane = lanes.find(l => l.id === laneId);
        if (!lane || !name.trim()) return;
        mutate(rowOf(laneId), laneId, qsTr("Renommage demandé…"), done => resources.renameLane(laneId, name.trim(), lane.revision, view, done), "rename", false);
    }
    // « Niveau d'envoi… » : niveau en dB d'une destination de couloir.
    function setSendLevel(laneId, target, levelDb) {
        const lane = lanes.find(l => l.id === laneId);
        if (!lane || !Number.isFinite(levelDb)) return;
        setDestinations(lane, (lane.destinations || []).map(d => d.kind === "lane" && d.laneId === target ? Object.assign({}, d, {levelDb}) : d), false);
    }
    function canDeleteLane(lane) {
        return editable && (lane?.kind === "source" ? !!lane.sourceId && !!sourceCommands
                                                       : lane?.kind === "bus" && !!lane.canRemove)
    }
    function confirmRemoval(lane) {
        if (!canDeleteLane(lane)) return
        removal.connection = epoch
        removal.target = lane
        removal.open()
    }
    Styled.Dialog {
        id: removal
        objectName: "lane-removal"
        property int connection: -1
        property var target: null
        readonly property bool source: target?.kind === "source"
        readonly property var current: view.lanes.find(l => l.id === target?.id)
        readonly property bool valid: connection === view.epoch && view.canDeleteLane(current) && current.kind === target.kind
            && current.sourceId === target.sourceId && current.revision === target.revision && current.name === target.name
        title: source ? qsTr("Supprimer la source et son couloir ?") : qsTr("Supprimer le transit ?")
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        width: Math.min(Theme.dialogWidth, parent.width - Theme.space6)
        contentItem: Label {
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.textPrimary
            text: !removal.valid ? qsTr("Le couloir a changé ou est indisponible. Fermez puis vérifiez la carte.")
                : removal.source ? qsTr("« %1 » (%2) disparaîtra aussi de Mixage. Ses traitements et ses envois seront supprimés. Cette action est irréversible.").arg(removal.target.name).arg(removal.target.sourceId)
                : qsTr("Le transit « %1 », ses traitements et ses envois seront supprimés.").arg(removal.target.name)
        }
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton {
                objectName: "confirm-lane-removal"
                text: removal.source ? qsTr("Supprimer la source") : qsTr("Supprimer le transit")
                variant: "danger"
                enabled: removal.valid
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            }
        }
        onAccepted: {
            if (!valid) return
            const lane = current
            if (source) {
                view.mutate(view.rowOf(lane.id), lane.id, qsTr("Suppression demandée…"), done =>
                    view.sourceCommands.remove(lane.sourceId, view, (ok, error) => {
                        done(null, ok ? "" : error || qsTr("Suppression refusée."))
                    }), "source", false)
            } else {
                view.mutate(view.rowOf(lane.id), lane.id, qsTr("Retrait demandé…"), done =>
                    view.resources.removeBus(lane.id, lane.revision, view, done), "removedBus", false)
            }
        }
    }
    // Textes des cadres et du sélecteur.
    function stepCounts(id) {
        return LaneMap.stepCounts(lanes, id);
    }
    function receivedCount(id) {
        return lanes.filter(l => l.kind !== "band" && (l.destinations || []).some(d => d.kind === "lane" && d.laneId === id)).length;
    }
    function receivedText(id) {
        const lane = lanes.find(l => l.id === id);
        if (["source", "entry"].includes(lane?.kind)) return qsTr("source");
        const n = receivedCount(id);
        return n === 1 ? qsTr("reçoit 1 couloir") : qsTr("reçoit %1 couloirs").arg(n);
    }
    // Entrées d'une source (« 1–2 »), ou null si la liste des sources ne les donne pas.
    function channelRange(first, count) {
        return count === 1 ? String(first) : first + "–" + (first + count - 1);
    }
    function channelLabels(lane, count, point) {
        if (!count || !lane || count >= lane.width) return [];
        const root = lane.kind === "band" ? lanes.find(l => l.id === LaneMap.rootId(lanes, lane.id)) : lane;
        const split = root?.steps?.find(s => s.mode === "pairs")
        const pair = point ? probePair(point) : null
        if (point ? pair : (split || root?.steps?.[0]?.inputFold)) {
            const branch = split?.bands?.findIndex(b => b.laneId === lane.id) ?? -1
            const first = pair?.first ?? (branch >= 0 ? root.inputPairs?.[branch] : null)
            return Array.from({length: lane.width - count + 1}, (_,i) => {
                const local = channelRange(i + 1, count)
                if (i + count > 2) return local + qsTr(" · hors de la paire stéréo")
                return local + (first ? qsTr(" · entrées %1").arg(channelRange(first + i,count)) : qsTr(" · somme stéréo"))
            })
        }
        const index = sourceModel && root?.kind === "source" ? sourceModel.indexOf(root.sourceId) : -1;
        const inputs = index >= 0 ? sourceModel.get(index)?.inputs : null;
        const physical = [];
        for (const input of inputs || [])
            for (let i = 0; i < input.width; ++i) physical.push(input.first + i);
        const choices = [];
        for (let first = 1; first + count - 1 <= lane.width; ++first) {
            let label = channelRange(first, count);
            const ports = physical.slice(first - 1, first - 1 + count);
            if (ports.length === count) {
                const contiguous = ports.every((p, i) => p === ports[0] + i);
                const names = contiguous ? channelRange(ports[0], count) : ports.join(", ");
                label += count === 1 ? qsTr(" · entrée %1").arg(names) : qsTr(" · entrées %1").arg(names);
            }
            choices.push(label);
        }
        return choices;
    }
    function sourceInputs(lane) {
        const index = sourceModel && lane?.sourceId ? sourceModel.indexOf(lane.sourceId) : -1;
        const inputs = index >= 0 ? sourceModel.get(index)?.inputs : null;
        return inputs?.length ? inputs.map(p => p.width === 1 ? p.first : p.first + "–" + (p.first + p.width - 1)).join(", ") : null;
    }
    function inputsText(id) {
        const lane = lanes.find(l => l.id === id);
        if (!lane) return "";
        if (!["source", "entry"].includes(lane.kind)) return qsTr("reçoit %1").arg(receivedCount(id));
        return sourceInputs(lane) ?? qsTr("%1 canaux").arg(lane.width ?? "—");
    }
    function laneCount(id) {
        const lane = lanes.find(l => l.id === id);
        if (lane?.kind !== "source") return qsTr("reçoit %1").arg(receivedCount(id));
        const c = stepCounts(id);
        return c.active === 1 ? qsTr("1 active") : qsTr("%1 actives").arg(c.active);
    }
    function laneMeta(id) {
        const lane = lanes.find(l => l.id === id);
        if (!lane) return "";
        const c = stepCounts(id);
        const inputs = ["source", "entry"].includes(lane.kind) ? sourceInputs(lane) : null;
        const io = !["source", "entry"].includes(lane.kind) ? receivedText(id) : inputs ? qsTr("Entrées %1").arg(inputs) : qsTr("%1 canaux").arg(lane.width ?? "—");
        return [io, c.active === 1 ? qsTr("1 active") : qsTr("%1 actives").arg(c.active)].join(" · ");
    }
    // Ligne de la présentation (Presentation.rows) d'un couloir donné : cible des commandes existantes.
    function rowOf(ownerId) {
        return rows.find(r => r.owner.id === ownerId) || null;
    }
    onCurrentStepChanged: if (!currentStep && !beatSelected && inspectorOpen) Qt.callLater(closeEmptyInspector)
    function closeEmptyInspector() {
        if (!currentStep && !beatSelected) inspectorOpen = false
    }
    function clearSelection() {
        selectedLane = "";
        selectedOwner = "";
        selectedStep = "";
    }
    readonly property var bandNames: ({bandLow: qsTr("Grave"), bandLowMid: qsTr("Bas-médium"), bandMid: qsTr("Médium"),
        bandHighMid: qsTr("Haut-médium"), bandHigh: qsTr("Aigu"), bandAir: qsTr("Air")})
    function bandName(band) {
        if (band.pair) return qsTr("Entrées %1").arg(channelRange(band.pair,2))
        if (band.copy)
            return qsTr("Branche %1").arg(band.number);
        return band.depth > 1 ? qsTr("Bande %1").arg(band.number) : bandNames[band.role] || qsTr("Bande %1").arg(band.number);
    }
    function bandRange(band) {
        if (band.pair) return Theme.formatValue(band.levelDb ?? 0, "dB", 0.5)
        if (band.copy)
            return qsTr("copie · %1").arg(Theme.formatValue(band.levelDb ?? 0, "dB", 0.5));
        if (band.fromHz === null || band.toHz === null)
            return qsTr("Plage inconnue");
        return Theme.formatValue(band.fromHz, "Hz", 1) + " – " + Theme.formatValue(band.toHz, "Hz", 1);
    }
    function destinationsText(destinations) {
        const list = (destinations || []).map(d => d.kind === "physical"
            ? (d.width === 1 ? qsTr("canal %1").arg(d.firstChannel) : qsTr("canaux %1–%2").arg(d.firstChannel).arg(d.firstChannel + d.width - 1))
            : Presentation.destinationName(d, lanes));
        return list.length ? list.join(" · ") : qsTr("aucune destination");
    }
    // Glisser une tuile de la bibliothèque sur un lien de la carte (§ 10.5).
    property var libraryDragOffer: null
    property var dropHint: null
    function matchingOffer(row, offer) {
        if (offer.tool) return toolOffers(row).find(t => t.type === offer.type && t.stage === offer.stage);
        return row?.owner.library?.find(e => LaneMap.sameOffer(e, offer));
    }
    function locateOffer(entry, pointer, x, y) {
        dropHint = laneMapCanvas?.offerAt(entry.offer, pointer, x, y);
        return dropHint;
    }
    // Étapes de tous les couloirs dans l'ordre d'exécution : « Précédente » / « Suivante » de l'inspecteur.
    readonly property var stops: {
        const items = [];
        for (const row of rows)
            row.steps.forEach((step,i) => items.push({row,step,column:row.columns[i]}));
        return items.sort((a,b) => a.column - b.column);
    }
    readonly property int stopIndex: stops.findIndex(item => item.row.owner.id === selectedOwner && item.step.id === selectedStep)
    function advance(offset) {
        const next = stops[stopIndex + offset];
        if (next)
            select(next.row,next.step);
    }
    function settingsAvailable(row, step) {
        return !!row?.lane && !!step && !step.custom && !row.depth && (row.lane.kind === "source" || row.lane.kind === "output")
               && !!step.stage && row.lane.steps?.find(s => !s.custom && s.stage === step.stage)?.id === step.id;
    }
    property double lastPick: 0
    function select(row, step) {
        beatSelected = false
        lastPick = Date.now();
        selectRoot(row.lane.id);
        selectedLane = row.lane.id;
        selectedOwner = row.owner.id;
        selectedStep = step?.id || "";
    }
    function mutate(row, key, label, action, inverseKind, reversing, preview) {
        if (!editable || (row && !lanes.some(l => l.id === row.lane.id && l.revision === row.lane.revision)))
            return;
        const connection = epoch;
        insertion = preview || null;
        pending = key;
        refused = "";
        message = label;
        action((reply, error) => {
            if (connection !== epoch)
                return;
            // Révision rendue avant la fin de `pending` : la file en attente part sur cette base.
            if (!error && reply?.lane?.id && Number.isFinite(reply.lane.revision))
                knownRevisions = Object.assign({}, knownRevisions, {[reply.lane.id]: reply.lane.revision});
            pending = "";
            message = error || "";
            refused = error ? key : "";
            // La réponse ne modifie pas l'affichage : la carte change à l'arrivée de lanes.changed. Elle sert
            // seulement à afficher un refus et à préparer l'annulation.
            if (!error) {
                insertion = null;
                const created = key === "new-bus" && reply?.kind === "bus" ? reply : null;
                const updated = reply?.lane || created;
                if (inverseKind === "removedBus" && reply?.inverse?.token) {
                    undo = reversing ? null : {
                        lane: key,
                        step: key,
                        kind: inverseKind,
                        revision: reply.inverse.revision,
                        inverse: reply.inverse
                    };
                } else if (updated) {
                    undo = created ? {
                        lane: created.id,
                        revision: created.revision,
                        step: created.id,
                        kind: "createdBus",
                        inverse: {
                            remove: true
                        }
                    } : reversing || !reply.inverse ? null : {
                        lane: updated.id,
                        revision: updated.revision,
                        step: key,
                        kind: inverseKind,
                        inverse: reply.inverse
                    };
                } else
                    undo = null;
            }
            // La commande est terminée et les liaisons de pending sont à jour.
            flushEdit();
        });
    }
    function move(lane, step, after, reversing) {
        const row = rows.find(r => r.lane.id === lane.id && r.steps.some(s => s.id === step.id));
        if (!row?.owner.moveTargets?.[step.id]?.includes(after))
            return;
        mutate({
            lane
        }, step.id, qsTr("Déplacement demandé…"), done => resources.moveStep(lane.id, step.id, after, lane.revision, view, done), "step", reversing);
    }
    function setDestinations(lane, values, reversing) {
        mutate({
            lane
        }, lane.id, qsTr("Destinations demandées…"), done => resources.setDestinations(lane.id, values, lane.revision, view, done), "destinations", reversing);
    }
    function withVstPair(row, body, commit) {
        if (body.type !== "vst3") return commit()
        const root = lanes.find(l => l.id === LaneMap.rootId(lanes, row.owner.id))
        const width = root?.width ?? row.owner.width
        if (!(width > 2) || root?.steps?.[0]?.inputFold || root?.steps?.[1]?.mode === "pairs") return commit()
        const n = vstCatalog?.document?.effects?.find(e => e.path === body.pluginPath)?.layout?.inputs?.[0]
        if (n && n !== 2) return commit()
        const options = n ? [] : [{first:0,label:qsTr("Bus entier · vérifier le format du VST3")}]
        const labels = channelLabels(root ?? row.owner, 2)
        for (let i = 0; i < labels.length; i += root?.inputPairs?.length ? 2 : 1)
            options.push({first:i + 1,label:root?.inputPairs?.length
                          ? qsTr("Entrées %1").arg(channelRange(root.inputPairs[i / 2], 2)) : labels[i]})
        vstPair.options = options
        vstPair.target = row.owner
        vstPair.connection = epoch
        vstPair.applyChoice = first => {
            if (first) body.firstChannel = first
            commit()
        }
        pairList.currentIndex = -1
        vstPair.open()
    }
    Styled.Dialog {
        id: vstPair
        objectName: "lane-vst-pair"
        property var options: []
        property var target
        property int connection
        property var applyChoice
        title: qsTr("Canaux du VST3")
        modal: true
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(Theme.dialogWidth, parent.width - Theme.space6)
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: Theme.textPrimary
                text: qsTr("Choisissez la paire à traiter. Les autres passent sans cet effet. Pour traiter chaque paire séparément, annulez et choisissez « Séparer puis sommer » dans Entrée.")
            }
            Styled.ComboBox {
                id: pairList
                objectName: "lane-vst-pair-list"
                Layout.fillWidth: true
                Accessible.name: vstPair.title
                model: vstPair.options
                textRole: "label"
            }
        }
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton {
                text: qsTr("Insérer")
                enabled: pairList.currentIndex >= 0 && view.editable && view.epoch === vstPair.connection
                    && view.rowOf(vstPair.target?.id)?.owner.revision === vstPair.target?.revision
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            }
        }
        onAccepted: applyChoice(options[pairList.currentIndex].first)
    }
    function stereoMeter(point) {
        if (circuitMode) return;
        const lane = lanes.find(l => l.id === point.split("@")[0])
        if (!lane || lane.width < 2) return
        if (lane.width === 2 || probePair(point)) {
            setMeasuredChannels(point, lane.width === 2 ? null : {first:1,width:2})
            setSpectrumPoint(point, "meter")
            return
        }
        stereoChoice.point = point
        stereoChoice.owner = lane
        stereoChoice.range = null
        stereoChoice.open()
    }
    Styled.Dialog {
        id: stereoChoice
        objectName: "lane-stereo-choice"
        property string point: ""
        property var owner: null
        property var range: null
        title: qsTr("Vumètre stéréo")
        modal: true
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(Theme.dialogWidth, parent.width - Theme.space6)
        contentItem: LaneChannelChoice {
            objectName: "lane-stereo-channels"
            controller: view
            lane: stereoChoice.owner
            probePoint: stereoChoice.point
            fixedWidth: 2
            channels: stereoChoice.range
            Accessible.name: qsTr("Paire à mesurer")
            onChosen: range => stereoChoice.range = range
        }
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton {
                text: qsTr("Ajouter")
                enabled: !!stereoChoice.range && view.rowOf(stereoChoice.owner?.id)?.owner.revision === stereoChoice.owner?.revision
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            }
        }
        onAccepted: {
            view.setMeasuredChannels(point, range)
            view.setSpectrumPoint(point, "meter")
        }
    }
    function insert(row, offer, after, cuts, pointB) {
        const entry = matchingOffer(row, offer);
        if (!entry || entry.reason || !entry.after?.includes(after))
            return;
        if (entry.tool) {
            const point = row.owner.id + "@" + (after ?? "entry");
            if (entry.type === "fixed") insertStage(row.owner.id, entry.step);
            else if (entry.type === "stereoMeter") stereoMeter(point);
            else if (entry.type === "beat") openBeat(point);
            else if (entry.type === "note") editNote(point);
            else if (entry.type === "pad") {
                // Les deux premiers réglages de la suite du couloir, à changer d'un double clic sur le titre.
                const choices = padChoices(row);
                setPad(point, {x: choices[0]?.id, y: choices[1]?.id});
            }
            else setSpectrumPoint(point, entry.type === "spectrogram" ? "history" : entry.type === "meter" ? "meter" : true);
            return;
        }
        const body = {
            type: entry.type
        };
        if (entry.type === "effect") body.selection = entry.selection;
        if (entry.type === "selector") {
            if (!entry.pointsAfter?.[after ?? ""]?.includes(pointB))
                return;
            body.pointB = pointB;
        }
        if (entry.stage)
            body.stage = entry.stage;
        if (entry.mode)
            body.mode = entry.mode;
        if (entry.variantId)
            body.variantId = entry.variantId;
        if (entry.type === "vst3") {
            if (!(vstCatalog?.document?.effects || []).some(e => e.path === offer.pluginPath && (!e.status || e.status === "ready")))
                return;
            body.pluginPath = offer.pluginPath;
        }
        if (cuts?.length) {
            body.cuts = cuts;
            body.bands = cuts.length + 1;
        }
        if (after != null)
            body.after = after;
        withVstPair(row, body, () => mutate(row, row.owner.id, qsTr("Insertion demandée…"), done => resources.insertLaneStep(row.lane.id, body, row.lane.revision, view, done), "structural", false, {owner:row.owner.id, after, label:offer.label || offer.type}));
    }
    function monitor(row, fields, reversing) {
        const patch = Object.assign({}, fields);
        mutate(row, row.owner.id, qsTr("Écoute demandée…"), done => resources.monitorLane(row.lane.id, patch, row.lane.revision, view, done), "monitor", reversing);
    }
    function flushEdit() {
        if (!editable)
            return;
        const key = Object.keys(editQueue)[0];
        if (!key)
            return;
        const q = editQueue[key], rest = Object.assign({}, editQueue);
        delete rest[key];
        editQueue = rest;
        if (lanes.some(l => l.id === q.laneId && (l.steps || []).some(s => s.id === q.stepId)))
            sendEdit(q.laneId, q.stepId, q.fields);
        else
            flushEdit();
    }
    function sendEdit(laneId, stepId, fields) {
        const connection = epoch;
        const revision = laneRevision(laneId);
        mutate(null, stepId, qsTr("Modification demandée…"), done => resources.editLaneStep(laneId, stepId, fields, revision, view, (reply, error) => {
            // Refus : les valeurs en attente pour ce couloir partaient de la même base ; elles sont abandonnées.
            if (connection !== epoch)
                return;
            if (error) {
                const kept = {};
                for (const k in editQueue)
                    if (editQueue[k].laneId !== laneId)
                        kept[k] = editQueue[k];
                editQueue = kept;
            }
            done(reply, error);
        }), "step", false);
    }
    function edit(row, step, fields, reversing) {
        if (reversing) {
            mutate(row, step.id, qsTr("Modification demandée…"), done => resources.editLaneStep(row.lane.id, step.id, fields, row.lane.revision, view, done), "step", true);
            return;
        }
        const part = ["values", "channels", "profile", "modulation", "parameterLinks", "pointB"].find(name => Object.prototype.hasOwnProperty.call(fields, name));
        const key = row.lane.id + "/" + step.id + (part ? "/" + part : ""), previous = editQueue[key];
        const merged = Object.assign({}, previous ? previous.fields : {}, fields);
        if (previous?.fields.values && fields.values)
            merged.values = Object.assign({}, previous.fields.values, fields.values);
        if (previous?.fields.settings && fields.settings) {
            merged.settings = Object.assign({}, previous.fields.settings, fields.settings);
            if (step.stage === "bandCompressor")
                for (const group of Object.keys(fields.settings))
                    merged.settings[group] = Object.assign({}, previous.fields.settings[group], fields.settings[group]);
        }
        editQueue = Object.assign({}, editQueue, {
            [key]: {
                laneId: row.lane.id,
                stepId: step.id,
                fields: merged
            }
        });
        flushEdit();
    }
    function cut(row, step, add, hz) {
        if (!step.canEditCuts || !Number.isFinite(hz))
            return;
        mutate(row, step.id, qsTr("Modification des coupures demandée…"), done => resources.editLaneCut(row.lane.id, step.id, add, hz, row.lane.revision, view, done), "structural", false);
    }
    function reverse() {
        const u = undo, row = rows.find(r => r.lane.id === u?.lane && r.lane.revision === u.revision);
        if (u?.kind === "removedBus") {
            mutate(null, u.step, qsTr("Rétablissement du transit demandé…"), done => resources.undoLane(u.lane, u.inverse.token, u.revision, view, done), "structural", true);
            return;
        }
        if (!row)
            return;
        if (u.inverse.token)
            mutate(row, u.step, qsTr("Annulation demandée…"), done => resources.undoLane(u.lane, u.inverse.token, u.revision, view, done), "structural", true);
        else if (u.kind === "createdBus" && row.lane.canRemove)
            mutate(row, u.lane, qsTr("Annulation demandée…"), done => resources.removeBus(u.lane, u.revision, view, done), "structural", true);
        else if (u.kind === "monitor")
            monitor(rows.find(r => r.owner.id === u.step) || row, u.inverse, true);
        else if (u.kind === "destinations")
            setDestinations(row.lane, u.inverse, true);
        else if (Object.prototype.hasOwnProperty.call(u.inverse, 'after'))
            move(row.lane, {
                id: u.step
            }, u.inverse.after, true);
        else if (u.kind === "step")
            edit(row, {
                id: u.step
            }, u.inverse, true);
    }
    function stepDescriptor(lane, step) {
        if (step?.type === "faust") {
            const effect = parameters?.source?.lp?.scDsp?.[step.effect];
            if (!effect) return;
            return Object.assign(Dictionary.effectDescriptor(effect), {
                fields: (effect.parameters || []).map(p => Object.assign({}, p, {
                    key: p.name, label: p.name, type: "number", description: p.help || ""
                }))
            });
        }
        if (step?.stage === "laneTone") return parameters?.internalSynthDefs?.["mx_laneTone_{width}"];
        if (step?.stage === "laneFile") return parameters?.internalSynthDefs?.["mx_laneFile_{width}"];
        if (step?.stage === "laneRecord") return parameters?.internalSynthDefs?.["mx_laneRecord_{width}"];
        if (step?.stage === "laneClip")
            return parameters?.internalSynthDefs?.[step.settings?.oversample ? "mx_laneClip2x_{width}" : "mx_laneClip_{width}"];
        const base = parameters?.[step?.custom ? step.scope || "source" : lane?.kind]?.[step?.stage];
        const effect = base?.scDsp?.[step?.variant?.def];
        if (effect) return Dictionary.effectDescriptor(effect);
        if (step?.variant?.originEffectId) {
            const origin = Object.values(base?.scDsp || {}).find(e => e.variantId === step.variant.originEffectId);
            return Dictionary.personalDescriptor(step.variant, origin);
        }
        return base;
    }
    function setPairs(row, step, mode, gain) {
        const pairRouting = mode === "all" ? {mode} : {mode, gain}
        mutate(row, step.id, qsTr("Routage des paires…"), done =>
            resources.editLaneStep(row.lane.id, step.id, {pairRouting}, row.lane.revision, view, done), "structural", false)
    }
    function title(lane, step) {
        if (step.wetPct !== undefined) return qsTr("Wet/Dry")
        if (step.mode === "pairs") return qsTr("Séparateur de voies")
        return stepDescriptor(lane, step)?.label || step.plugin?.name || (step.stage === "bandCompressor" ? qsTr("Compresseur multibande") : "") || ({
                processing: qsTr("Traitement"),
                splitter: qsTr("Répartiteur"),
                sum: qsTr("Somme"),
                selector: qsTr("Sélecteur A/B")
            })[step.type] || step.type;
    }
    // Deux réglages clés d'une étape pour sa carte, dans l'ordre du catalogue : valeurs numériques confirmées,
    // hors champs de référence (bornes, plage) et hors champs dont la conversion d'affichage n'est pas rendue ici.
    // shortcut: « clé » = les deux premiers champs retenus ; à remplacer si l'API publie les réglages clés d'une étape.
    function keySettings(lane, step) {
        const descriptor = stepDescriptor(lane, step);
        const settings = step.type === "faust" ? step.values : step.settings;
        const params = descriptor?.implementation?.parameters;
        if (step.variant && params)
            return params.slice(0, 2).map(p => [p.name, Theme.formatValue(step.variant.values?.[p.name] ?? p["default"], p.unit, 0)]);
        if (!descriptor?.fields || !settings)
            return [];
        const fields = Array.from(descriptor.fields);
        const references = [];
        for (const f of fields)
            references.push(f.display?.minField, f.display?.maxField, f.display?.rangeField);
        return fields.filter(f => (f.type === "number" || f.type === "integer") && !references.includes(f.key)
                && Contract.applies(f, settings, {width: lane.width}) && (!f.display || f.display.format === "balance" || Contract.played(f, settings, 0)))
            .slice(0, 2).map(f => {
                const v = settings[f.key];
                if (typeof v !== "number")
                    return [f.label || f.key, "—"];
                const played = Contract.played(f, settings, v);
                return [f.label || f.key, f.display?.format === "balance" ? Theme.formatBalance(v) : played ? Theme.formatValue(played.value, played.unit, 0) : Theme.formatValue(v, f.unit, f.step)];
            });
    }
    function readLimits() {
        const connection = epoch;
        if (connected && !circuitMode)
            vstCatalog?.refresh();
        if (connected)
            resources?.readLaneLimits?.(view, (data, error) => {
                if (connection !== epoch)
                    return;
                limitsError = error || "";
                if (!error)
                    limits = data || {};
            });
    }
    Component.onCompleted: {
        // Detach the construction binding; this owner must never switch API scope.
        const initialModel = modelId, initialTarget = deliveryTarget;
        modelId = initialModel;
        deliveryTarget = initialTarget;
        completed = true;
        readLimits();
        refresh();
        restoreBeat();
    }
    onConnectedChanged: {
        resetBeat()
        ++epoch;
        ++readId;
        loaded = false;
        pending = "";
        editQueue = ({});
        knownRevisions = ({});
        insertion = null;
        undo = null;
        lanes = [];
        laneQueue = ({});
        message = "";
        readError = "";
        limits = {};
        limitsError = "";
        readings = {};
        reductions = {};
        refused = "";
        spectra = {};
        probeStats = {};
        spectrumError = "";
        spectrumUnplaced = [];
        // Après une reconnexion, la colonne repart d'un ensemble vide : rien n'est envoyé tant qu'elle reste fermée.
        spectrumSent = "[]";
        if (completed && connected) {
            readLimits();
            refresh();
            sendSpectrum();
        }
    }
    Connections {
        target: view.client
        function onEventReceived(type, data) {
            if (type === "dspVariants.changed") view.updateOffer(data);
            if (type === "lanes.changed") {
                if ((data?.modelId || "") !== view.modelId) return;
                view.laneChanged(data?.laneId, Number(data?.revision));
                return;
            }
            if (view.circuitMode) return;
            // Enregistreur de couloir démarré ou arrêté (sans nouvelle révision) : le couloir est relu.
            if (type === "laneRecordingChanged") {
                if (data?.stepId === "master-render-" + data?.laneId && data.state === "stopped")
                    view.message = data.error || (data.file ? qsTr("Rendu terminé · %1").arg(data.file) : qsTr("Rendu annulé"))
                if (data?.laneId) {
                    view.laneQueue[data.laneId] = true;
                    laneFlush.restart();
                }
                return;
            }
            if (type === "laneGainReduction" && view.connected && view.running && Number.isFinite(data?.reductionDb))
                view.reductions = Object.assign({}, view.reductions, {
                    [data.target]: Object.assign({}, view.reductions[data.target], {
                        [data.band]: data.reductionDb
                    })
                });
            if (type === "laneBeat" && view.connected && view.running) {
                view.receiveBeat(data)
                return
            }
            if (type === "laneSpectrumPlacement") {
                if (data?.bandsHz)
                    view.spectrumBandsHz = Array.from(data.bandsHz);
                view.spectrumUnplaced = data?.unplaced ? Array.from(data.unplaced) : [];
                view.spectrumError = data?.error || "";
                if (view.spectrumError) {
                    view.pruneSpectra([]);
                    view.stopCapture(view.spectrumError);
                    view.cancelCpu();
                } else {
                    view.pruneSpectra(view.spectrumWanted);
                }
                return;
            }
            if (type === "laneSpectrum") {
                // Les bandes arrivent en séquence Qt (QVariantList) : Array.isArray ne les reconnaît pas.
                const bands = typeof data?.bands === "object" && data.bands !== null ? Array.from(data.bands) : [];
                // Clé : le point mesuré (« couloir » en fin de couloir, « couloir@étape » sur la carte).
                const point = data?.point || data?.laneId;
                if (view.connected && view.running && view.spectrumWanted.includes(point) && !view.spectrumUnplaced.includes(point) && bands.length === 31 && bands.every(Number.isFinite)) {
                    const stats = ProbeAnalysis.accumulate(view.probeStats[point], data);
                    view.probeStats = Object.assign({}, view.probeStats, {[point]: stats});
                    const frame = Object.assign({}, data, {bands, clip: stats.clip, over: stats.over, receivedAt: Date.now()});
                    Object.assign(frame, ProbeAnalysis.bandFeatures(bands,view.spectrumBandsHz,view.spectra[point]?.bands) || {});
                    view.spectra = Object.assign({}, view.spectra, {[point]: frame});
                }
                return;
            }
            if (!view.connected || !view.running || !Number.isFinite(data?.peakDb)) return;
            if (type === "laneMeter")
                view.recordLevels(data.target, data.channel, data);
            if (type === "sourceMeter" || type === "outputMeter") {
                const lane = view.lanes.find(l => l.instrumented?.event === type && l.instrumented.target === (data.sourceId || data.output));
                if (!lane) return;
                if (type === "sourceMeter") view.recordLevels(lane.id, -1, data);
                else if (data.channel === "left" || data.channel === "right")
                    view.recordLevels(lane.id, data.channel === "left" ? 0 : 1, data);
            }
        }
    }

    function recordLevels(target, channel, data) {
        const key = target + "/-1";
        if (channel === -1) {
            readings = Object.assign({}, readings, {[key]:data});
            return;
        }
        const channels = (readings[key]?.channels || []).slice();
        channels[channel] = data;
        readings = Object.assign({}, readings, {[key]:{
            peakDb:channels.reduce((peak,c)=>Math.max(peak,c.peakDb),-Infinity),
            rmsDb:channels.reduce((rms,c)=>Math.max(rms,c.rmsDb),-Infinity),
            channels
        }});
    }

    RowLayout {
        visible: view.fixedMode
        Label {
            text: qsTr("Console fixe · %1 sondes stéréo").arg(view.lanes.length)
            color: Theme.accent
            Layout.fillWidth: true
        }
        ActionButton { text: view.measureStart ? qsTr("Mesure CPU…") : qsTr("Comparer"); onClicked: compareCpu.open() }
        ActionButton { text: qsTr("Retour à la carte"); onClicked: view.fixedMode = false }
    }
    property var measureStart: null
    property string mapSample: "—"
    property string fixedSample: "—"
    function cancelCpu() {
        if (!measureStart) return
        cpuWindow.stop()
        measureStart = null
        message = qsTr("Comparaison interrompue, la vue ou les sondes ont changé.")
    }
    onFixedModeChanged: cancelCpu()
    Timer {
        id: cpuWindow
        interval: 10000
        onTriggered: {
            const start = view.measureStart
            view.measureStart = null
            const end = view.resources.processTimes()
            if (!start || !(end.elapsed > start.elapsed) || !Number.isFinite(end.cpu)) {
                view.message = qsTr("Mesure du CPU Qt indisponible.")
                return
            }
            const value = 100*(end.cpu-start.cpu)/(end.elapsed-start.elapsed)
            const label = qsTr("Qt %1 % · scsynth %2 % · %3 sondes")
                .arg(value.toFixed(2)).arg(view.runtime?.cpuAvg?.toFixed(2) ?? "—").arg(view.spectrumWanted.length)
            if (view.fixedMode) view.fixedSample = label
            else view.mapSample = label
            compareCpu.open()
        }
    }
    Styled.Dialog {
        id: compareCpu
        title: qsTr("Comparer la charge CPU")
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(540, parent.width - 24)
        standardButtons: Dialog.Close
        ColumnLayout {
            anchors.fill: parent
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("Rejouez le même passage sans changer les réglages. Qt mesure le temps CPU sur 10 s (100 % = un cœur). scsynth indique sa dernière moyenne publiée. Vérifiez les mêmes points de mesure dans les deux vues.")
            }
            Label { text: qsTr("Carte · %1").arg(view.mapSample) }
            Label { text: qsTr("Console fixe · %1").arg(view.fixedSample) }
            ActionButton {
                text: qsTr("Mesurer cette vue pendant 10 s")
                enabled: view.running && !view.measureStart && !!view.resources?.processTimes
                onClicked: {
                    const start = view.resources.processTimes()
                    compareCpu.close()
                    if (!Number.isFinite(start.cpu)) {
                        view.message = qsTr("Mesure du CPU Qt indisponible.")
                        return
                    }
                    view.measureStart = start
                    cpuWindow.start()
                }
            }
        }
    }
    RowLayout {
        visible: !view.fixedMode
        // La barre tient dans la largeur de la vue : sa largeur propre ne l'élargit pas.
        Layout.fillWidth: true
        Layout.preferredWidth: 0
        clip: true
        LaneSelector {
            view: view
        }
        ActionButton {
            objectName: "lane-previous"
            text: "◂"
            Accessible.name: qsTr("Couloir précédent")
            enabled: view.listedLanes.length > 1
            onClicked: view.stepLane(-1)
        }
        ActionButton {
            objectName: "lane-next"
            text: "▸"
            Accessible.name: qsTr("Couloir suivant")
            enabled: view.listedLanes.length > 1
            onClicked: view.stepLane(1)
        }
        Item {
            id: mapTools
            objectName: "lane-map-tools"
            readonly property bool inlineTools: view.width >= (view.circuitMode ? 1040 : 1280)
            Layout.fillWidth: true
            Layout.minimumWidth: inlineTools ? 320 : 0
            Layout.preferredHeight: Theme.controlHeight
        }
        ActionButton {
            objectName: "open-fixed"
            visible: !view.circuitMode
            text: qsTr("Console fixe")
            enabled: !view.fixedProblem && !view.pending && !view.probeLog?.active
            onClicked: view.openFixed()
        }
        Label {
            visible: !view.circuitMode && !!view.fixedProblem
            Layout.maximumWidth: Math.min(190, Math.max(50, view.width - 1020))
            elide: Text.ElideRight
            text: view.fixedProblem || ""
            color: Theme.textSecondary
            HoverHandler { id: reasonHover }
            Styled.ToolTip.visible: reasonHover.hovered
            Styled.ToolTip.text: text
        }
        ActionButton { visible: !view.circuitMode && !view.fixedProblem; text: view.measureStart ? qsTr("Mesure CPU…") : qsTr("Comparer"); onClicked: compareCpu.open() }
        ActionButton {
            objectName: "lane-render-master"
            visible: !view.circuitMode
            text: view.width < 850 ? qsTr("Rendu…") : qsTr("Rendu hors ligne…")
            Accessible.name: qsTr("Rendu hors ligne")
            Styled.ToolTip.visible: hovered || visualFocus
            Styled.ToolTip.text: enabled ? qsTr("Rendre une source fichier avec les traitements du Master.") : qsTr("Démarrez le moteur et ajoutez une source pour le rendu.")
            enabled: view.editable
            onClicked: view.openRender()
        }
        ActionButton {
            text: view.width < 850 ? qsTr("Transit…") : view.width < 1100 ? qsTr("Nouveau transit…") : qsTr("Nouveau couloir de transit…")
            Styled.ToolTip.visible: hovered || visualFocus
            Styled.ToolTip.text: qsTr("Créer un couloir vide, sans source. Reliez ensuite les entrées depuis leur bloc Routage.")
            objectName: "lane-new-bus"
            enabled: view.editable && !!view.resources?.createBus
            onClicked: newBus.open()
        }
        ActionButton {
            text: qsTr("Annuler")
            Accessible.name: qsTr("Annuler la dernière modification")
            objectName: "lane-undo"
            Styled.ToolTip.visible: hovered || visualFocus
            Styled.ToolTip.text: {
                const lane = view.lanes.find(l => l.id === view.undo?.lane)
                const step = lane?.steps?.find(s => s.id === view.undo?.step)
                return qsTr("Annuler la dernière modification") + (view.undo ? " · " + (lane?.name || view.undo.lane) + (step ? " · " + view.title(lane,step) : "") : "")
            }
            enabled: view.editable && !!view.undo
            onClicked: view.reverse()
        }
    }
    Label {
        Layout.fillWidth: true
        // Erreurs seulement : une commande en cours est signalée sur sa carte (contour pointillé). Un message de
        // progression ici décalait toute la carte à chaque réglage d'un potentiomètre.
        text: !view.connected ? qsTr("Moteur déconnecté") : view.readError || view.spectrumError || (view.pending ? "" : view.message) || view.limitsError || (!view.running && !view.circuitMode ? qsTr("Démarrez le moteur pour le rendu hors ligne.") : "")
        visible: text.length > 0
        color: Theme.warn
        wrapMode: Text.Wrap
    }

    ActionButton {
        visible: view.connected && (!!view.readError || !!view.limitsError)
        text: qsTr("Relire les couloirs")
        onClicked: {
            view.readLimits();
            view.refresh();
        }
    }

    function openRender() {
        renderDialog.sourceId = renderDialog.sources.find(l => l.id === currentLane)?.id ?? ""
        renderDialog.outputPath = ""
        renderDialog.failure = ""
        renderDialog.open()
    }
    property real renderRate: 0
    readonly property var parentView: view
    ProbeCompare { id: comparisonPanel; view: parentView }
    function compareProbes(point) { comparisonPanel.showFor(point); return comparisonPanel }
    readonly property var probeLog: resources?.probeLog ?? null
    ProbeHistory { id: historyDialog; journal: view.probeLog }
    property url lastProbeFile
    function openHistory() {
        if (!probeLog?.active && lastProbeFile.toString()) historyDialog.path = lastProbeFile
        historyDialog.open()
    }
    function probeRouting(lane, after, selection) {
        const [first, count] = selection ? selection.split(":").map(Number) : [1, lane.width]
        const local = qsTr("Canaux locaux %1").arg(channelRange(first, count))
        let root = lane, at = after, pair = null
        const parents = []
        for (let depth = 0; root?.kind === "band" && depth < 16; ++depth) {
            const parent = lanes.find(l => l.id === root.parentLaneId)
            const splitter = parent?.steps.find(s => s.id === root.splitterId)
            if (!splitter) break
            if (splitter.mode === "pairs")
                pair = parent.inputPairs?.[splitter.bands.findIndex(b => b.laneId === root.id)]
            parents.push(parent.id)
            root = parent
            at = splitter.id
        }
        let io = local
        if (root.kind === "output") {
            const ports = (root.destinations || []).filter(d => d.kind === "physical")
                .map(d => channelRange(d.firstChannel, d.width))
            if (ports.length) io += qsTr(" · vers sorties %1").arg(ports.join(", "))
        }
        if (root.kind === "source") {
            const steps = root.steps
            const stop = steps.findIndex(s => s.id === at)
            const sum = steps.slice(0, stop + 1).some(s => s.inputFold ||
                (s.type === "sum" && steps.some(t => t.id === s.splitterId && t.mode === "pairs")))
            if (sum) io += qsTr(" · sortie de somme stéréo")
            else if (pair) io += qsTr(" · branche des entrées %1").arg(channelRange(pair, 2))
            else {
                const index = sourceModel ? sourceModel.indexOf(root.sourceId) : -1
                const inputs = index >= 0 ? sourceModel.get(index)?.inputs : null
                const ports = []
                for (const p of inputs || (root.inputPairs || []).map(n => ({first:n,width:2})))
                    for (let i=0; i<p.width; ++i) ports.push(p.first+i)
                const selected = ports.slice(first-1, first-1+count)
                if (selected.length === count)
                    io += qsTr(" · entrées %1").arg(selected.every((n,i) => n === selected[0]+i)
                        ? channelRange(selected[0],count) : selected.join(", "))
            }
            if ((pair || sum) && first + count - 1 > 2) io += qsTr(" · inclut des canaux hors paire")
        }
        return {io, parents, measuredWidth: count}
    }
    function logPoints(ids) {
        const points = {}
        for (const id of ids) {
            const [laneId, after] = id.split("#")[0].split("@")
            const lane = lanes.find(l => l.id === laneId)
            if (!lane) continue
            const steps = lane.steps.filter(s => !LaneMap.isAbsent(s))
            const index = steps.findIndex(s => s.id === after)
            if (index < 0 && after !== "entry") continue
            const step = steps[index]
            points[id] = Object.assign(probeRouting(lane, after, id.split("#")[1]),
                          {lane: lane.name, width: lane.width, order: index + 1,
                          position: step ? title(lane,step) : qsTr("Entrée du couloir")})
        }
        return points
    }
    ProbeWaveDialog { id: waveDialog; journal: view.probeLog }
    function openWave() { waveDialog.open() }
    property var loggedPoints: []
    function prepareLog(point) {
        logDialog.point = point
        allPoints.checked = false
        logDialog.open()
    }
    function stopCapture(reason) {
        if (loggedPoints.length && probeLog?.active) probeLog.finish(reason)
        loggedPoints = []
    }
    Component.onDestruction: stopCapture(qsTr("Carte fermée"))
    Styled.Dialog {
        id: logDialog
        property string point: ""
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: qsTr("Enregistrer les mesures")
        help: qsTr("Nouveau fichier JSONL, sans audio. Gardez la carte ouverte. Retirer une sonde enregistrée ou changer ses canaux arrête la prise.")
        contentItem: ColumnLayout {
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WrapAnywhere
                color: Theme.textPrimary
                text: logDialog.point
            }
            Styled.CheckBox {
                id: allPoints
                text: qsTr("Toutes les sondes visibles (%1)").arg(view.spectrumWanted.length)
            }
            Styled.TextField {
                id: durationField
                maximumLength: 7
                Layout.fillWidth: true
                placeholderText: qsTr("Durée en secondes · vide pour arrêt manuel")
                validator: RegularExpressionValidator { regularExpression: /[1-9][0-9]{0,6}/ }
                Accessible.name: placeholderText
            }
            Styled.Button {
                text: qsTr("Choisir le fichier et démarrer…")
                enabled: !view.probeLog?.active && view.spectrumWanted.includes(logDialog.point) && (!durationField.text || (durationField.acceptableInput && Number(durationField.text) <= 2147483))
                onClicked: logFile.open()
            }
        }
    }
    Dialogs.FileDialog {
        id: logFile
        title: qsTr("Créer un nouveau journal de mesures")
        fileMode: Dialogs.FileDialog.SaveFile
        defaultSuffix: "jsonl"
        nameFilters: [qsTr("Mesures SCMixer (*.jsonl)")]
        options: Dialogs.FileDialog.DontConfirmOverwrite
        onAccepted: {
            const ids = allPoints.checked ? view.spectrumWanted.slice() : [logDialog.point]
            const points = view.logPoints(ids.filter(id => view.spectrumWanted.includes(id)))
            logDialog.close()
            if (view.probeLog.start(selectedFile, parseInt(durationField.text,10) || 0, points, view.spectrumBandsHz)) {
                view.lastProbeFile = selectedFile
                view.loggedPoints = Object.keys(points)
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: !!view.probeLog?.status && !dismissed
        property bool dismissed: false
        Connections {
            target: view.probeLog
            function onChanged() { logBar.dismissed = false; if (!view.probeLog?.active) view.loggedPoints = [] }
        }
        id: logBar
        Label {
            Layout.fillWidth: true
            elide: Text.ElideMiddle
            text: view.probeLog?.status ?? ""
            textFormat: Text.PlainText
            color: Theme.textPrimary
        }
        ActionButton {
            text: view.probeLog?.active ? qsTr("Arrêter l’enregistrement") : qsTr("Fermer")
            onClicked: {
                if (view.probeLog?.active) view.probeLog.finish(qsTr("Arrêt manuel"))
                else logBar.dismissed = true
            }
        }
    }
    Dialogs.FileDialog {
        id: renderFile
        title: qsTr("Créer un nouveau WAV")
        fileMode: Dialogs.FileDialog.SaveFile
        defaultSuffix: "wav"
        nameFilters: [qsTr("Audio WAV (*.wav)")]
        options: Dialogs.FileDialog.DontConfirmOverwrite
        onAccepted: {
            renderDialog.failure = ""
            renderDialog.outputPath = view.client.localPath(selectedFile)
        }
    }
    Styled.Dialog {
        id: renderDialog
        objectName: "master-render-dialog"
        title: qsTr("Rendu hors ligne")
        anchors.centerIn: Overlay.overlay
        readonly property var sources: view.lanes.filter(l => l.kind === "source" && !!l.sourceFile)
        property string sourceId: ""
        readonly property string missing: !view.running ? qsTr("Démarrez le moteur.") :
            !sources.length ? qsTr("Ajoutez une source fichier dans Mixage.") :
            !inputPath ? qsTr("Sélectionnez la source fichier.") :
            !outputPath ? qsTr("Choisissez le WAV de sortie.") :
            outputPath === inputPath ? qsTr("Le WAV de sortie doit différer du fichier source.") :
            interpolation.currentIndex < 0 ? qsTr("Choisissez l’interpolation.") :
            precision.currentIndex < 0 ? qsTr("Choisissez la précision du WAV.") : ""
        readonly property string inputPath: selected?.sourceFile ?? ""
        property string outputPath: ""
        onInputPathChanged: { outputPath = ""; failure = "" }
        property string failure: ""
        property bool submitting: false
        readonly property var selected: sources.find(l => l.id === sourceId)
        readonly property var modes: ["nearest","linear","cubic","lanczos","sinc","sincHigh"]
        readonly property var formats: ["int16","int24","float"]
        height: Math.min(renderBody.implicitHeight + topPadding + bottomPadding + header.implicitHeight + footer.implicitHeight, (Overlay.overlay?.height ?? 720) - Theme.space6)
        contentItem: ScrollView {
            id: renderScroll
            implicitHeight: renderBody.implicitHeight
            contentWidth: availableWidth
            clip: true
            ColumnLayout {
                id: renderBody
                width: renderScroll.availableWidth
                spacing: Theme.space2
                Label {
                    Layout.fillWidth: true
                    color: Theme.textPrimary
                    wrapMode: Text.Wrap
                    text: renderDialog.sources.length ? qsTr("Source fichier") :
                          qsTr("Dans Mixage, choisissez Ajouter une source puis Fichier audio. La lecture peut rester arrêtée.")
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: renderDialog.sources.length > 0
                    spacing: Theme.space2
                    Styled.ComboBox {
                        Layout.fillWidth: true
                        Accessible.name: qsTr("Source fichier")
                        model: renderDialog.sources.map(l => l.name + " · " + l.sourceId)
                        displayText: currentIndex < 0 ? qsTr("Choisir une source fichier…") : currentText
                        currentIndex: renderDialog.sources.findIndex(l => l.id === renderDialog.sourceId)
                        onActivated: index => renderDialog.sourceId = renderDialog.sources[index].id
                    }
                    Label {
                        visible: !!text
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        wrapMode: Text.WrapAnywhere
                        text: renderDialog.inputPath
                        color: Theme.textPrimary
                    }
                    ActionButton {
                        text: qsTr("Choisir le WAV de sortie…")
                        enabled: !!renderDialog.inputPath
                        onClicked: renderFile.open()
                    }
                    Label {
                        visible: !!text
                        Layout.fillWidth: true
                        wrapMode: Text.WrapAnywhere
                        textFormat: Text.PlainText
                        text: renderDialog.outputPath
                        color: Theme.accent
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: Theme.textStrong
                        text: qsTr("Fichier › Source › Mix › Master traité › WAV")
                        font.weight: Font.DemiBold
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: Theme.textSecondary
                        text: qsTr("Fichier entier, WAV stéréo à %1 Hz. Envoi direct à 0 dB, sans autres sources, lecteurs, transits ni Cue.").arg(view.renderRate)
                    }
                    Label { text: qsTr("Interpolation si la fréquence diffère"); color: Theme.textPrimary }
                    Styled.ComboBox {
                        id: interpolation
                        objectName: "render-interpolation"
                        Layout.fillWidth: true
                        Accessible.name: qsTr("Interpolation")
                        model: [qsTr("Au plus proche"), qsTr("Linéaire"), qsTr("Cubique"), qsTr("Lanczos · 3 lobes"), qsTr("Sinc · 16 lobes"), qsTr("Sinc · 64 lobes")]
                        currentIndex: -1
                        displayText: currentIndex < 0 ? qsTr("Choisir l’interpolation…") : currentText
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        color: Theme.textSecondary
                        text: interpolation.currentIndex < 0 ? qsTr("À fréquence identique, aucune conversion.") : [
                            qsTr("Au plus proche reprend un seul échantillon. Très rapide, avec un risque de distorsion audible."),
                            qsTr("Linéaire relie deux échantillons. Rapide, avec une atténuation possible des aigus."),
                            qsTr("Cubique utilise quatre échantillons pour une courbe plus lisse. Des dépassements de crête sont possibles."),
                            qsTr("Lanczos filtre sur 3 lobes. Calcul court, filtrage moins sélectif que Sinc."),
                            qsTr("Sinc à 16 lobes sépare plus finement les hautes fréquences, avec un calcul plus long."),
                            qsTr("Sinc à 64 lobes offre la transition la plus étroite et demande le plus de calcul.")
                        ][interpolation.currentIndex] + " " + (interpolation.currentIndex < 3 ?
                            qsTr("Sans filtre anti-repliement.") : qsTr("Filtre anti-repliement en réduction de fréquence."))
                    }
                    Styled.ComboBox {
                        id: precision
                        objectName: "render-precision"
                        Layout.fillWidth: true
                        Accessible.name: qsTr("Précision du WAV")
                        model: [qsTr("WAV · 16 bits"),qsTr("WAV · 24 bits"),qsTr("WAV · 32 bits flottants")]
                        currentIndex: -1
                        displayText: currentIndex < 0 ? qsTr("Choisir la précision du WAV…") : currentText
                    }
                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: renderDialog.failure || renderDialog.missing || qsTr("Pendant le rendu, l’écoute est coupée et les réglages sont verrouillés.")
                        color: renderDialog.failure ? Theme.mute : Theme.textSecondary
                    }
                }
            }
        }
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Fermer"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton {
                objectName: "start-master-render"
                text: qsTr("Lancer le rendu")
                variant: "primary"
                enabled: view.editable && !renderDialog.submitting && !renderDialog.missing
                onClicked: {
                    renderDialog.submitting = true
                    view.resources.renderMaster(renderDialog.sourceId, true, {
                        path: renderDialog.inputPath, outputPath: renderDialog.outputPath, interpolation: renderDialog.modes[interpolation.currentIndex],
                        sampleFormat: renderDialog.formats[precision.currentIndex]
                    }, view, (body, error) => {
                        renderDialog.submitting = false
                        renderDialog.failure = error || ""
                        if (!error) renderDialog.close()
                    })
                }
            }
        }
    }

    readonly property var busTargets: lanes.filter(l => ["output", "bus", "exit"].includes(l.kind)).map(l => ({
                kind: "lane",
                laneId: l.id,
                width: l.width,
                levelDb: 0,
                mute: false
            }))
    Styled.Dialog {
        id: newBus
        title: qsTr("Nouveau couloir de transit")
        anchors.centerIn: Overlay.overlay
        width: Math.min(440, (Overlay.overlay?.width ?? 464) - 24)
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton {
                id: createBus
                DialogButtonBox.buttonRole: DialogButtonBox.ActionRole
                readonly property var pairs: busMap.pairs
                variant: "primary"
                text: qsTr("Créer le transit")
                enabled: view.editable && !!busName.text.trim() && busWidth.acceptableInput && (busDestination.currentIndex === 0 || !!pairs)
                onClicked: {
                    const destinations = [];
                    if (busDestination.currentIndex > 0) {
                        const destination = Presentation.destination(view.busTargets[busDestination.currentIndex - 1]);
                        destination.channelMap = pairs;
                        destinations.push(destination);
                    }
                    view.mutate(null, "new-bus", qsTr("Création demandée…"), done => view.resources.createBus(busName.text.trim(), Number(busWidth.text), destinations, view, done), "structural", false);
                    newBus.close();
                }
            }
        }
        contentItem: ColumnLayout {
            Label { text: qsTr("Nom du transit"); color: Theme.textSecondary }
            Styled.TextField {
                id: busName
                Layout.fillWidth: true
                placeholderText: qsTr("Ex. Voix")
                Accessible.name: qsTr("Nom du transit")
            }
            Label { text: qsTr("Largeur du transit en canaux"); color: Theme.textSecondary }
            Styled.TextField {
                id: busWidth
                Layout.fillWidth: true
                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                placeholderText: qsTr("2 pour la stéréo")
                Accessible.name: qsTr("Largeur du transit en canaux")
                validator: IntValidator {
                    bottom: 1
                }
            }
            Label { text: qsTr("Première destination"); color: Theme.textSecondary }
            Styled.ComboBox {
                id: busDestination
                Layout.fillWidth: true
                model: [qsTr("Aucune destination")].concat(view.busTargets.map(d => Presentation.destinationName(d, view.lanes)))
                Accessible.name: qsTr("Première destination")
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: busDestination.currentIndex > 0 ? qsTr("Canaux du transit vers la destination")
                    : qsTr("Ce transit ne sera pas entendu tant qu’il n’est pas raccordé.")
                color: Theme.textSecondary
            }
            LaneChannelField {
                id: busMap
                Layout.fillWidth: true
                objectName: "new-bus-map"
                // Tant que l'utilisateur n'a pas écrit dans le champ, il suit la largeur et la destination choisies.
                property bool edited: false
                sourceWidth: Number(busWidth.text) || 0
                visible: busDestination.currentIndex > 0
                targetWidth: view.busTargets[busDestination.currentIndex - 1]?.width ?? 0
                onSuggestedChanged: if (!edited) text = suggested
                onTextEdited: edited = true
            }
            Label {
                objectName: "new-bus-hint"
                readonly property string reason: !busName.text.trim() ? qsTr("Donnez un nom au transit.")
                    : !busWidth.acceptableInput ? qsTr("Indiquez le nombre de canaux du transit (2 pour un transit stéréo).")
                    : busDestination.currentIndex > 0 ? busMap.hint : ""
                visible: reason !== ""
                text: reason
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.maximumWidth: busMap.implicitWidth * 1.5
                color: Theme.textSecondary
            }

        }
        onOpened: {
            busName.clear();
            busWidth.clear();
            busDestination.currentIndex = 0;
            busMap.edited = false;
            busMap.text = busMap.suggested;
            busName.forceActiveFocus();
        }
    }
    component DrawerButton: DisclosureButton {
        required property string title
        required property bool expanded
        property bool rightSide: false
        Layout.fillHeight: true
        Layout.preferredWidth: Theme.graphDrawerWidth
        Accessible.name: title
        panelOpen: expanded
        contentItem: Label {
            text: (parent.expanded ? "▾  " : "▸  ")+parent.title
            rotation: parent.rightSide ? 90 : -90
            color: Theme.textSecondary
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: view.fixedMode
        visible: active
        sourceComponent: FixedConsole { controller: view }
    }
    RowLayout {
        visible: !view.fixedMode
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Theme.graphControlGap
        DrawerButton {
            objectName: "lane-library-drawer"
            title: qsTr("Bibliothèque")
            expanded: view.libraryOpen
            onClicked: view.libraryOpen=!view.libraryOpen
        }
        Zone {
            id: lanePanes
            objectName: "lane-panes"
            Layout.fillWidth: true
            Layout.fillHeight: true
            orientation: view.width < 850 ? Qt.Vertical : Qt.Horizontal
            Panneau {
                id: libraryPanel
                objectName: "lane-library-panel"
                titre: qsTr("Bibliothèque")
                ouvert: false
                echangeable: false
                SplitView.minimumWidth: Math.min(140,lanePanes.width/4)
                SplitView.preferredWidth: 216
                SplitView.maximumWidth: Math.max(SplitView.minimumWidth,lanePanes.width/2)
                SplitView.preferredHeight: Math.min(196,lanePanes.height/3)
                Loader {
                    anchors.fill: parent
                    anchors.margins: Theme.graphControlGap
                    active: !view.fixedMode
                    sourceComponent: LaneLibrary { controller: view }
                }
            }
            Loader {
                id: mapLoader
                active: !view.fixedMode
                sourceComponent: LaneMapCanvas { view: view }
                SplitView.fillWidth: true
                SplitView.fillHeight: true
                SplitView.minimumWidth: Math.min(240,lanePanes.width/3)
                SplitView.minimumHeight: Math.min(180,lanePanes.height/3)
            }
            Panneau {
                id: inspectorPanel
                objectName: "lane-inspector-panel"
                titre: qsTr("Inspecteur")
                function restoreFocus() {
                    if (!view.visible || flottant) return
                    view.Window.window?.requestActivate()
                    laneMapCanvas?.forceActiveFocus(Qt.TabFocusReason)
                    view.returnToCard()
                }
                onFlottantChanged: if (!flottant) Qt.callLater(restoreFocus)
                onOuvertChanged: if (!ouvert) Qt.callLater(restoreFocus)
                ouvert: false
                echangeable: false
                SplitView.minimumWidth: Math.min(160,lanePanes.width/4)
                SplitView.preferredWidth: ["eq", "hp", "lp", "inputCompressor", "bandCompressor", "compressor", "limiter"].includes(view.settingsStage) ? Math.min(760,lanePanes.width/2) : Math.min(360,lanePanes.width*0.3)
                SplitView.maximumWidth: Math.max(SplitView.minimumWidth,lanePanes.width/2)
                SplitView.preferredHeight: Math.min(196,lanePanes.height/3)
                // Les pages DSP gardent leurs commandes et leur défilement vertical.
                Flickable {
                    anchors.top: inspectorScroll.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: Theme.space2
                    visible: !!view.settingsStage
                    clip: true
                    contentWidth: Math.max(width, 620)
                    contentHeight: height
                    ScrollBar.horizontal: ScrollBar {}
                    Item {
                        id: settingsHost
                        width: parent.width
                        height: parent.height
                    }
                }
                ScrollView {
                    id: inspectorScroll
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: Theme.space2
                    height: view.settingsStage ? Math.min(inspectorBody.implicitHeight, parent.height * 0.3)
                                               : Math.max(0, parent.height - 2 * Theme.space2)
                    clip: true
                    contentWidth: availableWidth
                    Column {
                        id: inspectorBody
                        width: inspectorScroll.availableWidth
                        spacing: 8
                        Label {
                            objectName: "lane-inspector-title"
                            visible: !view.settingsStage && !view.beatSelected
                            width: parent.width
                            text: view.currentStep ? view.title(view.currentRow.lane,view.currentStep) : qsTr("Choisissez une carte pour régler le traitement.")
                            color: Theme.textPrimary
                            font.pixelSize: Theme.fontTitle
                            wrapMode: Text.Wrap
                        }
                        ActionButton {
                            visible: !view.currentStep && !view.beatSelected
                            text: qsTr("Replier l’inspecteur")
                            onClicked: view.inspectorOpen = false
                        }
                        Label {
                            width: parent.width
                            visible: !!view.currentStep && !view.settingsStage
                            text: view.currentRow?.title + " · " + qsTr("Étape %1 sur %2")
                                .arg(view.stopIndex + 1).arg(view.stops.length)
                            color: Theme.textSecondary
                            wrapMode: Text.Wrap
                        }
                        Label {
                            width: parent.width
                            text: [view.currentStep?.plugin?.path,
                                   view.currentStep?.bypass ? qsTr("Contourné") : "",view.currentStep?.reason].filter(Boolean).join("\n")
                            visible: text.length > 0
                            color: Theme.textPrimary
                            wrapMode: Text.WrapAnywhere
                        }
                        BeatInspector {
                            width: parent.width
                            visible: view.beatSelected
                            controller: view
                        }
                        Row {
                            visible: !view.beatSelected
                            spacing: 5
                            ActionButton {
                                text: qsTr("Précédente")
                                enabled: view.stopIndex > 0
                                onClicked: view.advance(-1)
                            }
                            ActionButton {
                                objectName: "lane-next-step"
                                text: qsTr("Suivante")
                                enabled: view.stopIndex < view.stops.length - 1
                                onClicked: view.advance(1)
                            }
                        }
                        Label {
                            objectName: "lane-mixer-check"
                            width: parent.width
                            visible: !!view.mixerCheck && !view.beatSelected
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: view.mixerCheck?.problems?.length ? Theme.warn : Theme.textSecondary
                            text: view.mixerCheck ? qsTr("Portable · %1 tranche(s) stéréo").arg(view.mixerCheck.strips)
                                  + (view.mixerCheck.problems?.length ? "\n" + (view.currentStep ? view.mixerCheck.problems[0] : view.mixerCheck.problems.join("\n")) : qsTr(" · Profil compilable")) : ""
                        }
                        Loader {
                            width: parent.width
                            active: !!view.currentStep
                            sourceComponent: LaneStepInspector { controller: view }
                        }
                    }
                }
            }
        }
        DrawerButton {
            objectName: "lane-inspector-drawer"
            title: qsTr("Inspecteur")
            expanded: view.inspectorOpen
            rightSide: true
            enabled: view.inspectorOpen || !!view.currentStep || view.beatSelected
            onClicked: view.inspectorOpen=!view.inspectorOpen
        }
    }
}
