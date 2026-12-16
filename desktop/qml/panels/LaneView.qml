pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../espace"
import "LanePresentation.js" as Presentation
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
    signal backRequested
    signal stageSelected(var lane, var step)
    property alias libraryOpen: libraryPanel.ouvert
    property alias inspectorOpen: inspectorPanel.ouvert
    property var lanes: []
    property var insertion: null
    property string pending: ""
    property string message: ""
    property var undo: null
    property int readId: 0
    property int epoch: 0
    property bool completed: false
    property string readError: ""
    readonly property bool connected: client?.connected === true
    readonly property bool editable: connected && running && !pending && !readError
    // Réglages (potentiomètres) : jamais désactivés par une commande en cours, sinon le glissement est coupé
    // au premier envoi. Les valeurs reçues pendant la commande sont fusionnées par étape et partent dès la fin de
    // la commande, à la révision rendue par le moteur.
    readonly property bool adjustable: connected && running && !readError
    // File des réglages : {"couloir/étape": {laneId, stepId, fields}}.
    property var editQueue: ({})
    // Dernière révision rendue par une réponse du moteur, par couloir (peut précéder lanes.changed).
    property var knownRevisions: ({})
    function laneRevision(laneId) {
        const lane = lanes.find(l => l.id === laneId);
        return Math.max(lane ? lane.revision : -1, knownRevisions[laneId] ?? -1);
    }

    function refresh() {
        const read = ++readId;
        if (!resources || !connected)
            return;
        resources.readLanes(view, (data, error) => {
            if (read !== readId || !connected)
                return;
            readError = error || "";
            if (error)
                return;
            if (JSON.stringify(lanes) !== JSON.stringify(data))
                lanes = data;
            forgetActiveHidden(null);
            checkUndo();
        });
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
            if (!result.changed)
                return;
            lanes = result.lanes;
            // Une étape masquée redevenue active réapparaît : son masquage est oublié.
            forgetActiveHidden(lanes.find(l => l.id === laneId) || null);
            checkUndo();
            // Les champs calculés des destinations (envois reçus, suppression possible) dépendent de ce couloir.
            if (depth === 0)
                for (const related of LaneMap.relatedLanes(previous, code === "NOT_FOUND" ? null : data))
                    if (related !== laneId && lanes.some(l => l.id === related))
                        readOne(related, 1);
        });
    }
    property var vstCatalog: null
    property var vstInserts: null
    property var sourceModel:null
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
    property var spectrumBandsHz: []
    property string spectrumSent: "[]"
    property string spectrumError: ""
    // Points que scsynth n'a pas pu poser (étape sans nœud actif) : signalés sur leur carte de mesure.
    property var spectrumUnplaced: []
    // Points mesurés : mesures posées sur les cartes affichées (« couloir@étape », couloirs racines affichés
    // et leurs bandes, étape présente dans le moteur).
    readonly property var displayedLanes: !mapMode ? [] : chain ? chain.lanes : currentLane ? [currentLane] : []
    readonly property var spectrumWanted: {
        if (!(visible && running && connected && resources?.setLaneSpectrum)) return []
        return Object.keys(spectrumPoints).filter(point => {
            const at = point.indexOf("@"), lane = lanes.find(l => l.id === point.slice(0, at))
            return at > 0 && !!lane && displayedLanes.includes(LaneMap.rootId(lanes, lane.id))
                && (point.slice(at + 1) === "entry" || (lane.steps || []).some(st => st.id === point.slice(at + 1) && st.type !== "splitter" && !LaneMap.isAbsent(st)))
        }).sort()
    }
    onSpectrumWantedChanged: {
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
    }
    function sendSpectrum() {
        const ids = spectrumWanted, key = JSON.stringify(ids);
        if (key === spectrumSent || !connected || !resources?.setLaneSpectrum)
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
        readings = ({});
        reductions = ({});
    }
    readonly property var rows: Presentation.rows(lanes)
    readonly property var currentRow: rows.find(row => row.owner.id === selectedOwner) || rows[0]
    readonly property var currentStep: currentRow?.steps.find(s => s.id === selectedStep)

    // ---- Cartes des couloirs (design system, Couloirs § 10) -------------------------------------------
    // Réglages locaux de la vue, sans effet sur le son :
    // - presentation : « map » (une carte par couloir) ou « list » (tableau) ;
    // - hidden / shown : étapes contournées cachées ou montrées explicitement {"couloir/étape": true},
    //   distinctes de l'état audio « contourné » (step.bypass), lu dans le moteur (§ 9.2 bis) ;
    // - hideBypassed : « Cacher les étapes contournées » (étapes fixes), coché par défaut (§ 10.4) ;
    // - placements : position des blocs {couloir: {nœud: {x, y}}} (§ 10.1) ;
    // - chains, chainFrames : enchaînements enregistrés et position de leurs cadres ;
    // - listHidden : couloirs masqués de la liste (§ 10.7) ; currentLane, chainId : carte ouverte.
    Settings {
        id: mapSettings
        category: "LaneMap"
        property string presentation: "map"
        property bool compactCards: false
        property bool hideBypassed: true
        property string hidden: "{}"
        property string shown: "{}"
        property string placements: "{}"
        property string chains: "[]"
        property string chainFrames: "{}"
        property string listHidden: "{}"
        property string currentLane: ""
        property string chainId: ""
        // Mesures du spectre posées sur la carte : {"couloir@étape": true}. Présentation seule : le moteur
        // ne mesure que les points des couloirs affichés.
        property string circuitNotes: "{}"
        property string spectrumPoints: "{}"
        property string spectrumFields: "{}"
    }
    property alias presentation: mapSettings.presentation
    // Une ancienne valeur « rows » (présentation Rangées retirée) ouvre les cartes.
    readonly property bool tableMode: presentation === "list"
    readonly property bool mapMode: !tableMode
    property alias compactCards: mapSettings.compactCards
    property alias hideBypassed: mapSettings.hideBypassed
    property bool revealHidden: false
    property bool showListHidden: false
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
    readonly property var chainFrames: readJson(mapSettings.chainFrames)
    readonly property var listHidden: readJson(mapSettings.listHidden)
    readonly property var chains: {
        try {
            const value = JSON.parse(mapSettings.chains);
            return Array.isArray(value) ? value.filter(c => c && c.id && Array.isArray(c.lanes)) : [];
        } catch (error) {
            return [];
        }
    }
    readonly property var chain: mapSettings.chainId ? chains.find(c => c.id === mapSettings.chainId) || null : null
    readonly property var listedLanes: lanes.filter(l => l.kind !== "band" && (showListHidden || !listHidden[l.id]))
    // Carte ouverte : le couloir choisi s'il existe encore, sinon le premier couloir de la liste.
    readonly property string currentLane: lanes.some(l => l.id === mapSettings.currentLane && l.kind !== "band")
        ? mapSettings.currentLane : (listedLanes[0]?.id ?? "")
    property var menuHost: laneMapCanvas.menus
    function mapOptions(laneId) {
        return {hidden: hiddenSteps, shown: shownSteps, hideBypassedFixed: hideBypassed, showHidden: revealHidden,
                spectrumPoints: spectrumPoints, notes: notes};
    }
    readonly property var notes: readJson(mapSettings.circuitNotes)
    readonly property var spectrumPoints: readJson(mapSettings.spectrumPoints)
    // Préférences locales indépendantes des abonnements audio et de l’historique.
    readonly property var spectrumFields: readJson(mapSettings.spectrumFields)
    function visibleFields(point) {
        const saved = spectrumFields[point];
        return Array.isArray(saved) ? saved : ["peakDb", "momentaryLufs"];
    }
    function setVisibleFields(point, fields) {
        const next = Object.assign({}, spectrumFields);
        if (fields === null) delete next[point];
        else next[point] = fields;
        mapSettings.spectrumFields = JSON.stringify(next);
    }
    function setSpectrumPoint(point, on) {
        const next = Object.assign({}, spectrumPoints);
        if (on)
            next[point] = on;
        else
            delete next[point];
        mapSettings.spectrumPoints = JSON.stringify(next);
    }
    function openLane(id) {
        if (!lanes.some(l => l.id === id))
            return;
        mapSettings.currentLane = id;
        mapSettings.chainId = "";
        presentation = "map";
        selectLaneOnly(id);
    }
    function selectLaneOnly(id) {
        mapSettings.currentLane = id;
        const row = rows.find(r => !r.depth && r.lane.id === id);
        if (row && selectedLane !== id)
            select(row, null);
    }
    // ◂ ▸ : couloir précédent ou suivant dans l'ordre de la liste.
    function stepLane(offset) {
        const ids = listedLanes.map(l => l.id);
        const i = ids.indexOf(currentLane);
        if (ids.length)
            openLane(ids[(i + offset + ids.length) % ids.length]);
    }
    function openChain(ids) {
        const lanesOfChain = ids.filter((id, i) => lanes.some(l => l.id === id) && ids.indexOf(id) === i);
        if (lanesOfChain.length < 2) {
            if (lanesOfChain.length) openLane(lanesOfChain[0]);
            return;
        }
        const key = lanesOfChain.join("|");
        let existing = chains.find(c => c.lanes.join("|") === key);
        if (!existing) {
            existing = {id: "chain-" + Date.now(), name: lanesOfChain.map(id => lanes.find(l => l.id === id)?.name || id).join(" → "), lanes: lanesOfChain};
            mapSettings.chains = JSON.stringify(chains.concat([existing]).slice(-20));
        }
        mapSettings.chainId = existing.id;
        presentation = "map";
    }
    function openChainFrom(id) {
        openChain(LaneMap.chainFrom(lanes, id));
    }
    function addToChain(id) {
        if (!chain || chain.lanes.includes(id)) return;
        const next = chains.map(c => c.id === chain.id ? Object.assign({}, c, {lanes: c.lanes.concat([id]),
            name: c.lanes.concat([id]).map(l => lanes.find(x => x.id === l)?.name || l).join(" → ")}) : c);
        mapSettings.chains = JSON.stringify(next);
    }
    function closeChain() {
        mapSettings.chainId = "";
    }
    function removeChain(id) {
        mapSettings.chains = JSON.stringify(chains.filter(c => c.id !== id));
        const frames = Object.assign({}, chainFrames);
        delete frames[id];
        mapSettings.chainFrames = JSON.stringify(frames);
        if (mapSettings.chainId === id) mapSettings.chainId = "";
    }
    function chainFramesFor(id) {
        return chainFrames[id] || ({});
    }
    function saveChainFrame(chainId, laneId, point) {
        const next = Object.assign({}, chainFrames);
        next[chainId] = Object.assign({}, next[chainId], {[laneId]: {x: Math.round(point.x), y: Math.round(point.y)}});
        mapSettings.chainFrames = JSON.stringify(next);
    }
    function placementsFor(id) {
        return placements[id] || ({});
    }
    function savePlacement(laneId, nodeId, point) {
        const next = Object.assign({}, placements);
        next[laneId] = Object.assign({}, next[laneId], {[nodeId]: {x: Math.round(point.x), y: Math.round(point.y)}});
        mapSettings.placements = JSON.stringify(next);
    }
    // « Ranger automatiquement » : positions recalculées à la largeur visible, enregistrées comme placements.
    function arrangePlacements(laneId, positions) {
        const next = Object.assign({}, placements);
        const own = {};
        for (const id in positions)
            own[id] = {x: Math.round(positions[id].x), y: Math.round(positions[id].y)};
        next[laneId] = own;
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
    function setListHidden(id, hide) {
        const next = Object.assign({}, listHidden);
        if (hide) next[id] = true;
        else delete next[id];
        mapSettings.listHidden = JSON.stringify(next);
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
    function editDestinations(laneId) {
        const lane = lanes.find(l => l.id === laneId);
        if (!lane) return;
        const dialog = destinationsEditor.createObject(view, {controller: view, lane});
        dialog.closed.connect(() => dialog.destroy());
        dialog.open();
    }
    // Bibliothèque ouverte depuis un lien de la carte : couloir et emplacements possibles à cet endroit.
    property var libraryTarget: null
    function openLibraryAt(ownerId, candidates, replacing) {
        libraryTarget = {owner: ownerId, candidates: candidates, replacing: replacing || null};
        libraryOpen = true;
    }
    function toolOffers(row) {
        if (!row) return [];
        const steps = row.owner.steps || [];
        const after = [null].concat(steps.filter(s => s.type !== "splitter" && !LaneMap.isAbsent(s)).map(s => s.id));
        const tools = [
            {type:"note", label:qsTr("Note sur le circuit")},
            {type:"spectrum", label:qsTr("Spectre et mesures · crête, RMS, LUFS…")},
            {type:"spectrogram", label:qsTr("Spectrogramme · évolution du spectre")}
        ].map(t => Object.assign(t, {tool:true, after}));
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
        }
    }
    function openSheet(row, step) {
        if (!row || !step) return;
        select(row, step);
        if (settingsAvailable(row, step))
            stageSelected(row.lane, step);
        else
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
        mutate(row, step.id, qsTr("Remplacement demandé…"), done => resources.replaceLaneStep(row.lane.id, step.id, body, row.lane.revision, view, done), "structural", false);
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
        mutate(row, "dup-" + step.id, qsTr("Copie demandée…"), done => resources.insertLaneStep(laneId, body, row.lane.revision, view, done), "structural", false);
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
    function removeBus(lane) {
        if (!lane?.canRemove) return;
        mutate(rowOf(lane.id), lane.id, qsTr("Retrait demandé…"), done => resources.removeBus(lane.id, lane.revision, view, done), "removedBus", false);
    }
    // Textes des cartes et de la liste.
    function stepCounts(id) {
        return LaneMap.stepCounts(lanes, id);
    }
    function receivedCount(id) {
        return lanes.filter(l => l.kind !== "band" && (l.destinations || []).some(d => d.kind === "lane" && d.laneId === id)).length;
    }
    function receivedText(id) {
        const lane = lanes.find(l => l.id === id);
        if (lane?.kind === "source") return qsTr("source");
        const n = receivedCount(id);
        return n === 1 ? qsTr("reçoit 1 couloir") : qsTr("reçoit %1 couloirs").arg(n);
    }
    // Entrées d'une source (« 1–2 »), ou null si la liste des sources ne les donne pas.
    function sourceInputs(lane) {
        const index = sourceModel && lane?.sourceId ? sourceModel.indexOf(lane.sourceId) : -1;
        const inputs = index >= 0 ? sourceModel.get(index)?.inputs : null;
        return inputs?.length ? inputs.map(p => p.width === 1 ? p.first : p.first + "–" + (p.first + p.width - 1)).join(", ") : null;
    }
    function inputsText(id) {
        const lane = lanes.find(l => l.id === id);
        if (!lane) return "";
        if (lane.kind !== "source") return qsTr("reçoit %1").arg(receivedCount(id));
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
        const kind = ({source: qsTr("source"), bus: qsTr("bus"), output: qsTr("sortie")})[lane.kind] || lane.kind;
        const c = stepCounts(id);
        const inputs = lane.kind === "source" ? sourceInputs(lane) : null;
        const io = lane.kind !== "source" ? receivedText(id) : inputs ? qsTr("Entrées %1").arg(inputs) : qsTr("%1 canaux").arg(lane.width ?? "—");
        return [kind, io, c.active === 1 ? qsTr("1 active") : qsTr("%1 actives").arg(c.active)].join(" · ");
    }
    // Ligne de la présentation (Presentation.rows) d'un couloir donné : cible des commandes existantes.
    function rowOf(ownerId) {
        return rows.find(r => r.owner.id === ownerId) || null;
    }
    function clearSelection() {
        selectedLane = "";
        selectedOwner = "";
        selectedStep = "";
    }
    readonly property var bandNames: ({bandLow: qsTr("Grave"), bandLowMid: qsTr("Bas-médium"), bandMid: qsTr("Médium"),
        bandHighMid: qsTr("Haut-médium"), bandHigh: qsTr("Aigu"), bandAir: qsTr("Air")})
    function bandName(band) {
        if (band.copy)
            return qsTr("Branche %1").arg(band.number);
        return band.depth > 1 ? qsTr("Bande %1").arg(band.number) : bandNames[band.role] || qsTr("Bande %1").arg(band.number);
    }
    function bandRange(band) {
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
        return row?.owner.library?.find(e => e.type === offer.type && e.stage === offer.stage && e.variantId === offer.variantId && e.mode === offer.mode);
    }
    function locateOffer(entry, pointer, x, y) {
        dropHint = mapMode ? laneMapCanvas.offerAt(entry.offer, pointer, x, y) : null;
        return dropHint;
    }
    function openLibrary() {
        libraryOpen = true;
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
        lastPick = Date.now();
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
    function insert(row, offer, after, cuts, pointB) {
        const entry = matchingOffer(row, offer);
        if (!entry || entry.reason || !entry.after?.includes(after))
            return;
        if (entry.tool) {
            const point = row.owner.id + "@" + (after ?? "entry");
            if (entry.type === "fixed") insertStage(row.owner.id, entry.step);
            else if (entry.type === "note") editNote(point);
            else setSpectrumPoint(point, entry.type === "spectrogram" ? "history" : true);
            return;
        }
        const body = {
            type: entry.type
        };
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
        mutate(row, row.owner.id, qsTr("Insertion demandée…"), done => resources.insertLaneStep(row.lane.id, body, row.lane.revision, view, done), "structural", false, {owner:row.owner.id, after, label:offer.label || offer.type});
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
        const key = row.lane.id + "/" + step.id + (fields.values ? "/values" : ""), previous = editQueue[key];
        const merged = Object.assign({}, previous ? previous.fields : {}, fields);
        if (previous?.fields.values && fields.values)
            merged.values = Object.assign({}, previous.fields.values, fields.values);
        if (previous?.fields.settings && fields.settings)
            merged.settings = Object.assign({}, previous.fields.settings, fields.settings);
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
            mutate(null, u.step, qsTr("Rétablissement du bus demandé…"), done => resources.undoLane(u.lane, u.inverse.token, u.revision, view, done), "structural", true);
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
        if (step?.stage === "laneTone") return parameters?.internalSynthDefs?.["mx_laneTone_{width}"];
        if (step?.stage === "laneFile") return parameters?.internalSynthDefs?.["mx_laneFile_{width}"];
        if (step?.stage === "laneRecord") return parameters?.internalSynthDefs?.["mx_laneRecord_{width}"];
        if (step?.stage === "laneClip")
            return parameters?.internalSynthDefs?.[step.settings?.oversample ? "mx_laneClip2x_{width}" : "mx_laneClip_{width}"];
        const base = parameters?.[step?.custom ? step.scope || "source" : lane?.kind]?.[step?.stage];
        const effect = base?.scDsp?.[step?.variant?.def];
        return effect ? Dictionary.effectDescriptor(effect) : base;
    }
    function title(lane, step) {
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
        const settings = step.settings;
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
        if (connected)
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
        completed = true;
        readLimits();
        refresh();
    }
    onConnectedChanged: {
        ++epoch;
        ++readId;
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
            if (type === "lanes.changed") {
                view.laneChanged(data?.laneId, Number(data?.revision));
                return;
            }
            // Enregistreur de couloir démarré ou arrêté (sans nouvelle révision) : le couloir est relu.
            if (type === "laneRecordingChanged") {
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
            if (type === "laneSpectrumPlacement") {
                if (data?.bandsHz)
                    view.spectrumBandsHz = Array.from(data.bandsHz);
                view.spectrumUnplaced = data?.unplaced ? Array.from(data.unplaced) : [];
                view.pruneSpectra(view.spectrumWanted);
                return;
            }
            if (type === "laneSpectrum") {
                // Les bandes arrivent en séquence Qt (QVariantList) : Array.isArray ne les reconnaît pas.
                const bands = typeof data?.bands === "object" && data.bands !== null ? Array.from(data.bands) : [];
                // Clé : le point mesuré (« couloir » en fin de couloir, « couloir@étape » sur la carte).
                const point = data?.point || data?.laneId;
                if (view.connected && view.running && view.spectrumWanted.includes(point) && !view.spectrumUnplaced.includes(point) && bands.length === 31 && bands.every(Number.isFinite))
                    view.spectra = Object.assign({}, view.spectra, {[point]: Object.assign({}, data, {bands})});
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
        // La barre tient dans la largeur de la vue : sa largeur propre ne l'élargit pas.
        Layout.fillWidth: true
        Layout.preferredWidth: 0
        clip: true
        ActionButton {
            id: back
            objectName: "lane-back"
            text: qsTr("Retour")
            onClicked: view.backRequested()
        }
        Label {
            text: qsTr("Couloirs")
            elide: Text.ElideRight
            color: Theme.textPrimary
            font.weight: Font.DemiBold
        }
        // Présentation (§ 10.7) : une carte par couloir ou la liste en tableau.
        SegmentedControl {
            objectName: "lane-mode"
            model: [qsTr("Cartes"), qsTr("Liste")]
            segmentNames: ["lane-mode-map", "lane-mode-list"]
            accessibleName: qsTr("Présentation des couloirs")
            currentIndex: view.mapMode ? 0 : 1
            onActivated: index => view.presentation = ["map", "list"][index]
        }
        // Navigation (§ 10.2) : sélecteur de couloir et couloir précédent / suivant.
        LaneSelector {
            visible: view.mapMode
            view: view
        }
        ActionButton {
            objectName: "lane-previous"
            visible: view.mapMode && !view.chain
            text: "◂"
            Accessible.name: qsTr("Couloir précédent")
            enabled: view.listedLanes.length > 1
            onClicked: view.stepLane(-1)
        }
        ActionButton {
            objectName: "lane-next"
            visible: view.mapMode && !view.chain
            text: "▸"
            Accessible.name: qsTr("Couloir suivant")
            enabled: view.listedLanes.length > 1
            onClicked: view.stepLane(1)
        }
        ActionButton {
            objectName: "lane-close-chain"
            visible: view.mapMode && !!view.chain
            text: qsTr("Fermer l’enchaînement")
            onClicked: view.closeChain()
        }
        Item { Layout.fillWidth: true }
        ActionButton {
            text: qsTr("Nouveau bus…")
            Styled.ToolTip.visible: hovered || visualFocus
            Styled.ToolTip.text: qsTr("Crée un couloir de bus. Les couloirs de source naissent avec chaque source, ceux des sorties existent déjà.")
            objectName: "lane-new-bus"
            enabled: view.editable && !!view.resources?.createBus && view.busTargets.length > 0
            onClicked: newBus.open()
        }
        ActionButton {
            objectName: "lane-map-library"
            text: qsTr("Bibliothèque")
            checkable: true
            checked: view.libraryOpen
            Accessible.checkable: true
            Accessible.checked: checked
            onClicked: view.libraryOpen = checked
        }
        ActionButton {
            objectName: "lane-map-inspector"
            text: qsTr("Inspecteur")
            checkable: true
            checked: view.inspectorOpen
            Accessible.checkable: true
            Accessible.checked: checked
            onClicked: view.inspectorOpen = checked
        }
        ActionButton {
            text: qsTr("Annuler")
            objectName: "lane-undo"
            enabled: view.editable && !!view.undo
            onClicked: view.reverse()
        }
    }
    Label {
        Layout.fillWidth: true
        // Erreurs seulement : une commande en cours est signalée sur sa carte (contour pointillé). Un message de
        // progression ici décalait toute la carte à chaque réglage d'un potentiomètre.
        text: !view.connected ? qsTr("Moteur déconnecté") : view.readError || (view.pending ? "" : view.message) || view.limitsError || view.spectrumError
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

    function manageChains() {
        chainsDialog.open();
    }
    // « Gérer les enchaînements… » (§ 10.1) : ouvrir ou supprimer un enchaînement enregistré.
    Styled.Dialog {
        id: chainsDialog
        objectName: "lane-chains-dialog"
        title: qsTr("Enchaînements")
        anchors.centerIn: Overlay.overlay
        width: Math.min(Theme.laneListColumnDestinations * 2, Overlay.overlay ? Overlay.overlay.width - Theme.space6 : Theme.laneListColumnDestinations * 2)
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Fermer"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
        }
        ColumnLayout {
            width: parent.width
            spacing: Theme.space1
            Label {
                visible: view.chains.length === 0
                text: qsTr("Aucun enchaînement. Sur une carte, clic droit sur un envoi : « Ouvrir l’enchaînement jusqu’à … ».")
                color: Theme.textMuted
                wrapMode: Text.Wrap
                Layout.fillWidth: true
            }
            Repeater {
                model: view.chains
                delegate: RowLayout {
                    id: chainRow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: Theme.space2
                    Label {
                        Layout.fillWidth: true
                        text: chainRow.modelData.name
                        elide: Text.ElideRight
                        color: Theme.textPrimary
                    }
                    ActionButton {
                        text: qsTr("Ouvrir")
                        onClicked: {
                            view.openChain(chainRow.modelData.lanes);
                            chainsDialog.close();
                        }
                    }
                    ActionButton {
                        text: qsTr("Supprimer")
                        onClicked: view.removeChain(chainRow.modelData.id)
                    }
                }
            }
        }
    }
    readonly property var busTargets: lanes.filter(l => l.kind === "output" || l.kind === "bus").map(l => ({
                kind: "lane",
                laneId: l.id,
                width: l.width,
                levelDb: 0,
                mute: false
            }))
    Styled.Dialog {
        id: newBus
        title: qsTr("Nouveau couloir de bus")
        anchors.centerIn: Overlay.overlay
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
        }
        ColumnLayout {
            Styled.TextField {
                id: busName
                placeholderText: qsTr("Nom du bus")
                Accessible.name: placeholderText
            }
            Styled.TextField {
                id: busWidth
                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                placeholderText: qsTr("Largeur du bus en canaux")
                Accessible.name: placeholderText
                validator: IntValidator {
                    bottom: 1
                }
            }
            Styled.ComboBox {
                id: busDestination
                model: view.busTargets.map(d => Presentation.destinationName(d, view.lanes))
                Accessible.name: qsTr("Première destination")
            }
            Label {
                text: qsTr("Canaux du bus → canaux de la destination")
                color: Theme.textSecondary
            }
            Styled.TextField {
                id: busMap
                objectName: "new-bus-map"
                // Tant que l'utilisateur n'a pas écrit dans le champ, il suit la largeur et la destination choisies.
                property bool edited: false
                readonly property string suggested: Presentation.formatPairs(Presentation.defaultPairs(Number(busWidth.text), view.busTargets[busDestination.currentIndex]?.width))
                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                placeholderText: qsTr("Exemple stéréo : 1→1, 2→2")
                Accessible.name: qsTr("Canaux du bus vers la destination")
                onSuggestedChanged: if (!edited) text = suggested
                onTextEdited: edited = true
            }
            Label {
                objectName: "new-bus-hint"
                readonly property string reason: !busName.text.trim() ? qsTr("Donnez un nom au bus.")
                    : !busWidth.acceptableInput ? qsTr("Indiquez le nombre de canaux du bus (2 pour un bus stéréo).")
                    : !createBus.pairs ? qsTr("Écrivez une paire par canal, séparées par des virgules : 1→1, 2→2. Chaque numéro doit exister dans le bus et dans la destination.")
                    : ""
                visible: reason !== ""
                text: reason
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                Layout.maximumWidth: busMap.implicitWidth * 1.5
                color: Theme.textSecondary
            }
            ActionButton {
                id: createBus
                readonly property var pairs: Presentation.parsePairs(busMap.text, Number(busWidth.text), view.busTargets[busDestination.currentIndex]?.width)
                variant: "primary"
                text: qsTr("Créer le bus")
                enabled: view.editable && !!busName.text.trim() && busWidth.acceptableInput && !!pairs && busDestination.currentIndex >= 0
                onClicked: {
                    const destination = Presentation.destination(view.busTargets[busDestination.currentIndex]);
                    destination.channelMap = pairs;
                    view.mutate(null, "new-bus", qsTr("Création demandée…"), done => view.resources.createBus(busName.text.trim(), Number(busWidth.text), [destination], view, done), "structural", false);
                    newBus.close();
                }
            }
        }
        onOpened: {
            busName.clear();
            busWidth.clear();
            busMap.edited = false;
            busMap.text = busMap.suggested;
            busName.forceActiveFocus();
        }
    }
    component DrawerButton: ActionButton {
        required property string title
        required property bool expanded
        property bool rightSide: false
        Layout.fillHeight: true
        Layout.preferredWidth: Theme.graphDrawerWidth
        Accessible.name: title
        Accessible.expanded: expanded
        contentItem: Label {
            text: (parent.expanded ? "▾  " : "▸  ")+parent.title
            rotation: parent.rightSide ? 90 : -90
            color: Theme.textSecondary
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    RowLayout {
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
                LaneLibrary {
                    anchors.fill: parent
                    anchors.margins: Theme.graphControlGap
                    controller: view
                }
            }
            LaneMapCanvas {
                id: laneMapCanvas
                visible: view.mapMode
                view: view
                SplitView.fillWidth: true
                SplitView.fillHeight: true
                SplitView.minimumWidth: Math.min(240,lanePanes.width/3)
                SplitView.minimumHeight: Math.min(180,lanePanes.height/3)
            }
            LaneListTable {
                id: laneTable
                visible: view.tableMode
                view: view
                SplitView.fillWidth: true
                SplitView.fillHeight: true
                SplitView.minimumWidth: Math.min(240,lanePanes.width/3)
                SplitView.minimumHeight: Math.min(180,lanePanes.height/3)
            }
            Panneau {
                id: inspectorPanel
                objectName: "lane-inspector-panel"
                titre: qsTr("Inspecteur")
                ouvert: false
                echangeable: false
                SplitView.minimumWidth: Math.min(160,lanePanes.width/4)
                SplitView.preferredWidth: Math.min(360,lanePanes.width*0.3)
                SplitView.maximumWidth: Math.max(SplitView.minimumWidth,lanePanes.width/2)
                SplitView.preferredHeight: Math.min(196,lanePanes.height/3)
                ScrollView {
                    id: inspectorScroll
                    anchors.fill: parent
                    anchors.margins: 10
                    clip: true
                    contentWidth: availableWidth
                    Column {
                        width: inspectorScroll.availableWidth
                        spacing: 8
                        Label {
                            objectName: "lane-inspector-title"
                            width: parent.width
                            text: view.currentStep ? view.title(view.currentRow.lane,view.currentStep) : qsTr("Aucune étape sélectionnée")
                            color: Theme.textPrimary
                            font.pixelSize: Theme.fontTitle
                            wrapMode: Text.Wrap
                        }
                        Label {
                            width: parent.width
                            visible: !!view.currentStep
                            text: view.currentRow?.title + " · " + qsTr("Étape %1 sur %2")
                                .arg(view.stopIndex + 1).arg(view.stops.length)
                            color: Theme.textSecondary
                            wrapMode: Text.Wrap
                        }
                        Label {
                            width: parent.width
                            text: [view.currentStep?.plugin?.path,
                                   view.currentStep?.bypass ? qsTr("Contournée") : "",view.currentStep?.reason].filter(Boolean).join("\n")
                            visible: text.length > 0
                            color: Theme.textPrimary
                            wrapMode: Text.WrapAnywhere
                        }
                        ActionButton {
                            text: qsTr("Réglages et fiche DSP")
                            visible: view.settingsAvailable(view.currentRow,view.currentStep)
                            onClicked: view.stageSelected(view.currentRow.lane,view.currentStep)
                        }
                        Row {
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
            onClicked: view.inspectorOpen=!view.inspectorOpen
        }
    }
}
