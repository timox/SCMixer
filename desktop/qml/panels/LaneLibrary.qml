pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../tabs/DspDictionary.js" as Dictionary
import "LanePresentation.js" as Presentation

ColumnLayout {
    id: library
    required property var controller
    function searchKey(value) {
        return value.toLocaleLowerCase().replace(/[éèêë]/g, "e").replace(/[àâä]/g, "a")
            .replace(/[îï]/g, "i").replace(/[ôö]/g, "o").replace(/[ùûü]/g, "u")
            .replace(/ç/g, "c").replace(/[\s/·_‐‑–—-]+/g, "").replace(/deesseur/g, "deesser")
    }
    readonly property var target: controller.libraryTarget
    readonly property var row: target ? controller.rowOf(target.owner) : controller.currentRow
    readonly property bool targeted: Array.isArray(target?.candidates)
    // Les mesures et notes suivent le départ du lien, y compris devant des étapes masquées.
    function targetAfter(offer) {
        if (!targeted || !target) return undefined;
        const positions = target.candidates.filter(c => offer.after?.includes(c));
        return offer.tool ? positions[0] : positions[positions.length - 1];
    }
    function references(owner, offer, after) {
        if (!owner || after == null) return [];
        // Sur une source, le moteur prélève « entry » au même endroit que l’étape Entrée.
        const input = owner.kind === "source" ? owner.steps.find(s => !s.custom && s.stage === "input")?.id : null;
        return (offer?.pointsAfter?.[after] || []).filter(id => id !== after && (id !== "entry" || !input));
    }
    function location(row, id) {
        if (id == null || id === "entry") return row?.depth ? qsTr("Entrée de la bande") : qsTr("Entrée du couloir");
        const index = row?.steps.findIndex(s => s.id === id) ?? -1;
        if (index < 0) return qsTr("Emplacement indisponible");
        return qsTr("Après %1 · %2").arg(index + 1).arg(controller.title(row.lane, row.steps[index]));
    }
    readonly property var offers: {
        const choices = [];
        for (const offer of row?.owner.library || []) {
            if (offer.type !== "vst3")
                choices.push(offer);
            else
                for (const e of controller.vstCatalog?.document?.effects || [])
                    if (e.path && (!e.status || e.status === "ready"))
                        choices.push(Object.assign({}, offer, {
                            label: e.name,
                            pluginPath: e.path, categories: e.categories, pluginId: e.cid || e.path
                        }));
        }
        if (row?.depth === controller.limits.maxDepth && !choices.some(e => e.type === "splitter"))
            choices.push({
                type: "splitter",
                label: qsTr("Répartiteur de bandes"),
                reason: qsTr("Deux niveaux de découpage au maximum"),
                after: []
            });
        return choices.concat(controller.toolOffers(row));
    }
    spacing: 4
    RowLayout {
        Layout.fillWidth: true
        visible: !!library.target
        Label {
            Layout.fillWidth: true
            text: library.target?.replacing ? qsTr("Remplacement de l’étape choisie sur la carte")
                  : library.targeted ? qsTr("Insertion à l’endroit choisi sur la carte") : qsTr("Choisissez une étape puis sa position")
            color: Theme.accent
            elide: Text.ElideRight
        }
        ActionButton {
            objectName: "lane-library-target-clear"
            text: qsTr("Annuler la cible")
            onClicked: library.controller.libraryTarget = null
        }
    }
    Label {
        Layout.fillWidth: true
        text: library.row?.title || ""
        elide: Text.ElideRight
        color: Theme.textSecondary
        font.pixelSize: Theme.fontCaption
    }
    Label {
        visible: !library.offers.length
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: library.target && !library.row ? qsTr("Couloir indisponible. Annulez la cible.") : qsTr("Aucune insertion disponible")
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
    }
    ColumnLayout {
        Layout.fillWidth: true
        visible: library.controller.circuitMode && ["entry", "exit"].includes(library.row?.owner.kind)
        readonly property var buses: (library.controller.lanes ?? []).filter(l => l.kind === "bus")
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Theme.textSecondary
            text: parent.buses.length ? qsTr("Pour ajouter un traitement, sélectionnez un transit.")
                : qsTr("Les ports ne reçoivent pas de traitements. Créez un transit et reliez-le entre l’entrée et la sortie.")
        }
        Styled.ComboBox {
            Layout.fillWidth: true
            visible: count > 0
            model: parent.buses
            textRole: "name"
            currentIndex: -1
            displayText: qsTr("Afficher les DSP d’un transit…")
            onActivated: index => {
                const id = model[index].id
                library.controller.libraryTarget = null
                library.controller.openLane(id)
                currentIndex = -1
            }
        }
    }
    Styled.TextField {
        id: filter
        readonly property bool searching: !!text.trim()
        onSearchingChanged: if (!searching && memory.lastChoice)
            library.opened = Array.from(new Set(library.opened.concat(library.lastPath())))
        objectName: "lane-library-search"
        Layout.fillWidth: true
        placeholderText: qsTr("Rechercher…")
        Accessible.name: qsTr("Rechercher dans la bibliothèque")
    }
    Settings {
        id: memory
        category: "LaneLibrary"
        property string lastChoice: ""
        property string lastSection: ""
        property string lastSubgroup: ""
        property string vstGroups: "{}"
    }
    readonly property var assignments: {
        try { return JSON.parse(memory.vstGroups) || {} }
        catch (error) { return {} }
    }
    readonly property var themes: ({
        eq:"Égalisation", dynamics:"Dynamique", delay:"Délais", reverb:"Réverbération",
        distortion:"Saturation", filter:"Filtres", modulation:"Modulation", spatial:"Spatialisation",
        pitch:"Hauteur", tools:"Outils", analyzer:"Analyse", restoration:"Restauration",
        mastering:"Mastering", guitar:"Guitare", surround:"Spatialisation", generator:"Générateurs"
    })
    function automaticTheme(e) {
        const tag = (e.categories || []).find(c => typeof themes[c] === "string")
        return tag ? themes[tag] : qsTr("Autres")
    }
    function sectionOf(e) {
        if (e.type === "vst3")
            return "VST3 · " + (assignments[e.pluginId]?.theme || automaticTheme(e))
        if (e.category) return Dictionary.sectionName(e.category)
        if (["splitter","selector"].includes(e.type)) return qsTr("Routage")
        if (e.type === "pad") return qsTr("Commandes")
        if (e.type === "beat") return qsTr("Mesures et synchronisation")
        if (e.tool && e.type !== "fixed") return qsTr("Mesures et notes")
        return qsTr("Traitements")
    }
    function keyOf(e) {
        return JSON.stringify([e.type,e.pluginId || e.pluginPath || e.variantId || e.selection || e.stage || e.mode || e.label])
    }
    function remember(e) {
        memory.lastChoice = keyOf(e)
        memory.lastSection = e.section
        memory.lastSubgroup = e.subgroup || ""
        opened = Array.from(new Set(opened.concat(lastPath())))
    }
    function lastPath() {
        const path = memory.lastSection ? [memory.lastSection] : []
        if (memory.lastSubgroup) path.push(JSON.stringify([memory.lastSection, memory.lastSubgroup]))
        return path
    }
    property var opened: []
    Component.onCompleted: opened = lastPath()

    component GroupChoice: Styled.ComboBox {
        Layout.fillWidth: true
        editable: true
        currentIndex: -1
        palette.base: Theme.bgInset
        palette.text: Theme.textPrimary
        palette.highlight: Theme.selection
        palette.highlightedText: Theme.onAccent
    }
    Styled.Dialog {
        id: classify
        objectName: "vst-classification"
        anchors.centerIn: Overlay.overlay
        property var effect: null
        title: qsTr("Classer · %1").arg(effect?.label || "")
        help: effect ? qsTr("Thème automatique · %1. Choisissez un thème ou saisissez un nouveau nom.").arg(library.automaticTheme(effect)) : ""
        function edit(e) {
            effect = e
            const saved = library.assignments[e.pluginId]
            theme.currentIndex = -1
            subgroup.currentIndex = -1
            theme.editText = saved?.theme || library.automaticTheme(e)
            subgroup.editText = saved?.subgroup || ""
            open()
        }
        function save(automatic) {
            const e = effect
            const next = Object.assign({}, library.assignments)
            if (automatic) delete next[e.pluginId]
            else next[e.pluginId] = {theme:theme.editText.trim(), subgroup:subgroup.editText.trim()}
            const group = next[e.pluginId]
            close()
            memory.vstGroups = JSON.stringify(next)
            library.remember(Object.assign({}, e, {section:library.sectionOf(e), subgroup:group?.subgroup || ""}))
        }
        ColumnLayout {
            anchors.fill: parent
            Label { text: qsTr("Thème"); color: Theme.textPrimary }
            GroupChoice {
                id: theme
                objectName: "vst-theme"
                Accessible.name: qsTr("Thème")
                model: Array.from(new Set([...Object.values(library.themes), qsTr("Autres"),
                    ...Object.values(library.assignments).map(g => g.theme)])).sort((a,b) => a.localeCompare(b))
            }
            Label { text: qsTr("Sous-thème facultatif"); color: Theme.textPrimary }
            GroupChoice {
                id: subgroup
                objectName: "vst-subgroup"
                Accessible.name: qsTr("Sous-thème facultatif")
                model: Array.from(new Set(["", ...Object.values(library.assignments).map(g => g.subgroup)]))
                    .sort((a,b) => a.localeCompare(b))
            }
        }
        footer: Styled.DialogButtonBox {
            ActionButton {
                text: qsTr("Automatique")
                objectName: "vst-automatic"
                Accessible.description: qsTr("Reprendre le thème de l’éditeur")
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: Accessible.description
                enabled: !!library.assignments[classify.effect?.pluginId]
                onClicked: classify.save(true)
            }
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton {
                objectName: "vst-save-group"
                text: qsTr("Enregistrer")
                variant: "primary"
                enabled: theme.editText.trim() !== ""
                onClicked: classify.save(false)
            }
        }
    }
    ListView {
        id: results
        Layout.fillHeight: true
        Layout.fillWidth: true
        clip: true
        spacing: 4
        ScrollBar.vertical: ScrollBar {}
        model: {
            const query = library.searchKey(filter.text)
            const groups = new Map()
            for (const e of library.offers) {
                const section = library.sectionOf(e)
                const subgroup = e.type === "vst3" ? library.assignments[e.pluginId]?.subgroup || "" : ""
                if (![e.label || e.type, section, subgroup, e.category || ""].some(s => library.searchKey(s).includes(query))) continue
                if (!groups.has(section)) groups.set(section, [])
                groups.get(section).push(Object.assign({}, e, {section, subgroup}))
            }
            const rows = []
            for (const section of Array.from(groups.keys()).sort((a,b) => a.localeCompare(b))) {
                const items = groups.get(section)
                const expanded = !!query || library.opened.includes(section)
                rows.push({header:true, section, expanded, count:items.length})
                if (!expanded) continue
                const children = new Map()
                for (const item of items) {
                    if (!item.subgroup) continue
                    if (!children.has(item.subgroup)) children.set(item.subgroup, [])
                    children.get(item.subgroup).push(item)
                }
                for (const subgroup of Array.from(children.keys()).sort((a,b) => a.localeCompare(b))) {
                    const key = JSON.stringify([section, subgroup])
                    const nested = children.get(subgroup)
                    const open = !!query || library.opened.includes(key)
                    rows.push({header:true, section:key, parentSection:section, subgroup, expanded:open, count:nested.length})
                    if (open) rows.push(...nested)
                }
                rows.push(...items.filter(item => !item.subgroup))
            }
            return rows
        }
        function restore() {
            if (filter.text.trim()) { positionViewAtBeginning(); return }
            const index = model.findIndex(e => !e.header && library.keyOf(e) === memory.lastChoice)
            if (index >= 0) positionViewAtIndex(index, ListView.Contain)
        }
        property bool toggling: false
        onModelChanged: if (!toggling) Qt.callLater(restore)
        onVisibleChanged: if (visible) Qt.callLater(restore)
        delegate: ColumnLayout {
            id: entry
            width: ListView.view.width
            required property var modelData
            readonly property var offer: modelData
            readonly property string sectionName: "lane-library-section-" + offer.section
            Label {
                visible: !!entry.offer.header && filter.searching
                objectName: visible ? entry.sectionName : ""
                Layout.fillWidth: true
                Layout.leftMargin: entry.offer.subgroup ? Theme.space3 : 0
                text: (entry.offer.subgroup ? entry.offer.parentSection + " › " + entry.offer.subgroup : entry.offer.section) + " · " + entry.offer.count
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.weight: Font.DemiBold
                color: Theme.textStrong
            }
            ActionButton {
                visible: !!entry.offer.header && !filter.searching
                Layout.fillWidth: true
                Layout.leftMargin: entry.offer.subgroup ? Theme.space3 : 0
                objectName: visible ? entry.sectionName : ""
                text: (entry.offer.expanded ? "▾ " : "▸ ") + (entry.offer.subgroup || entry.offer.section) + " · " + entry.offer.count
                onClicked: {
                    const name = entry.offer.section
                    const index = results.model.findIndex(e => e.header && e.section === name)
                    results.toggling = true
                    library.opened = entry.offer.expanded ? library.opened.filter(s => s !== name) : library.opened.concat(name)
                    results.toggling = false
                    Qt.callLater(() => results.positionViewAtIndex(index, ListView.Contain))
                }
            }
            // Remplacement : seuls un traitement ou un effet VST3 remplacent une étape (pas de répartiteur, de
            // sélecteur ni de somme), et seulement à la place de l'étape visée.
            readonly property bool replaceable: ["processing", "vst3", "effect"].includes(offer.type) && library.targetAfter(offer) !== undefined
            readonly property bool wetDry: offer.mode === "wetDry"
            readonly property bool selector: offer.type === "selector"
            readonly property string reason: {
                if (offer.header) return "";
                if (offer.reason) return offer.reason;
                if (library.target?.replacing && !replaceable) return qsTr("Remplacement impossible");
                const after = library.targetAfter(offer);
                if (!offer.after?.length || (library.targeted && after === undefined)) return qsTr("Indisponible à cet endroit");
                if (selector && !(library.targeted ? [after] : offer.after).some(id =>
                        library.references(library.row?.owner, offer, id).length))
                    return wetDry ? qsTr("Placez Wet/Dry après un traitement.") : qsTr("Placez A/B après un traitement pour le comparer à son entrée.");
                if ((!offer.tool || offer.type === "fixed") && !library.controller.adjustable) return qsTr("Modification indisponible");
                return "";
            }
            // Une commande en cours interdit une nouvelle mutation, sans rendre l'offre indisponible.
            readonly property bool allowed: !reason && (offer.header || (offer.tool && offer.type !== "fixed") || library.controller.editable)
            property var dropRow: null
            readonly property var targetRow: dropRow || library.row
            readonly property var targetOffer: library.controller.matchingOffer(targetRow, offer)
            property var lockedAfter: undefined
            readonly property var positions: {
                const positions = targetOffer?.after || [];
                return positions.filter(id => (lockedAfter === undefined || lockedAfter === id)
                        && (!selector || library.references(targetRow?.owner, targetOffer, id).length));
            }
            function activate() {
                if (!allowed) return;
                if (library.target?.replacing) {
                    library.remember(offer);
                    library.controller.replaceStep(library.row, library.target.replacing, offer);
                    library.controller.libraryTarget = null;
                    return;
                }
                if (library.targeted)
                    deposit(library.targetAfter(offer), library.row);
                else if (offer.type === "fixed")
                    deposit(offer.after[0], library.row);
                else
                    openPlacement(undefined, library.row);
            }
            function openPlacement(after, row) {
                dropRow = row;
                lockedAfter = after;
                anchor.currentIndex = positions.length - 1;
                point.currentIndex = point.points.length - 1;
                placement.open();
            }
            function deposit(after, row) {
                if (!row || after === undefined || library.target?.replacing) return;
                if (selector || (offer.type === "splitter" && offer.mode !== "copy" && row.depth)) {
                    openPlacement(after, row);
                    return;
                }
                library.remember(offer);
                library.controller.insert(row, offer, after);
                library.controller.libraryTarget = null;
            }
            HoverHandler { id: reasonHover }
            ToolTip.visible: !entry.offer.header && reasonHover.hovered && !!entry.reason
            ToolTip.text: entry.reason
            Layout.fillWidth: true
            RowLayout {
                visible: !entry.offer.header
                Layout.fillWidth: true
                Layout.leftMargin: entry.offer.subgroup ? Theme.space3 : 0
                spacing: Theme.space1
                ActionButton {
                    id: tile
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: 1
                    highlighted: !entry.offer.header && library.keyOf(entry.offer) === memory.lastChoice
                    visible: !entry.offer.header
                    Layout.fillWidth: true
                    objectName: "lane-library-" + (entry.offer.type === "fixed" ? "fixed-" : "") + (entry.offer.variantId || entry.offer.selection || entry.offer.pluginPath || entry.offer.stage || entry.offer.type) + (entry.offer.mode ? "-" + entry.offer.mode : "")
                    text: entry.offer.label || entry.offer.type
                    implicitHeight: 32
                    leftPadding: 8
                    rightPadding: 6
                    contentItem: Text {
                        leftPadding: Theme.graphBadgeSize + 6
                        GraphBadge {
                            anchors.verticalCenter: parent.verticalCenter
                            kind: Presentation.badges[entry.offer.type] || "synth"
                            size: Theme.graphBadgeSize
                        }
                        text: tile.text
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        color: tile.enabled ? Theme.textPrimary : Theme.textDisabled
                        font.pixelSize: Theme.fontSmall
                    }
                    background: Rectangle {
                        color: tile.hovered || tile.highlighted ? Theme.bgRaised : Theme.bgSurface
                        radius: Theme.radiusSmall
                        border.color: tile.visualFocus ? Theme.focusRing : "transparent"
                    }
                    enabled: entry.allowed
                    onClicked: entry.activate()
                    MouseArea {
                        id: pointer
                        anchors.fill: parent
                        preventStealing: true
                        property point start
                        property bool dragging: false
                        onDraggingChanged: library.controller.libraryDragOffer = dragging ? entry.offer : null
                        onPressed: mouse => {
                            start = Qt.point(mouse.x, mouse.y);
                            tile.forceActiveFocus();
                        }
                        onPositionChanged: mouse => {
                            if (library.target?.replacing || !pressed || (!dragging && Math.hypot(mouse.x - start.x, mouse.y - start.y) < Qt.styleHints.startDragDistance))
                                return;
                            const pos = mapToItem(ghost.parent, mouse.x, mouse.y);
                            ghost.x = pos.x - ghost.width / 2;
                            ghost.y = pos.y - ghost.height / 2;
                            dragging = true;
                            library.controller.locateOffer(entry, pointer, mouse.x, mouse.y);
                        }
                        onReleased: mouse => {
                            if (dragging) {
                                const hit = library.controller.locateOffer(entry, pointer, mouse.x, mouse.y);
                                if (hit)
                                    entry.deposit(hit.after, library.controller.rows.find(r => r.owner.id === hit.owner));
                                library.controller.dropHint = null;
                            } else if (containsMouse)
                                entry.activate();
                            dragging = false;
                        }
                        onCanceled: {
                            dragging = false;
                            library.controller.dropHint = null;
                        }
                    }
                    Rectangle {
                        id: ghost
                        parent: Overlay.overlay
                        width: Math.max(Theme.laneCardWidth, ghostLabel.implicitWidth + 12)
                        height: ghostLabel.implicitHeight + 10
                        visible: pointer.dragging
                        color: Theme.bgRaised
                        border.color: Theme.accent
                        radius: Theme.radiusSmall
                        Drag.active: pointer.dragging
                        Drag.keys: ["lane-library"]
                        Drag.source: entry
                        Drag.hotSpot.x: width / 2
                        Drag.hotSpot.y: height / 2
                        Label {
                            id: ghostLabel
                            anchors.centerIn: parent
                            text: tile.text + (entry.offer.type === "splitter" ? "\n" + (entry.offer.mode === "copy" ? qsTr("Copie le signal vers deux branches, puis les additionne") : qsTr("Crée une somme")) : "")
                            color: Theme.textPrimary
                        }
                    }
                }
                ActionButton {
                    visible: entry.offer.type === "vst3"
                    objectName: "lane-classify-" + (entry.offer.pluginPath || "")
                    text: qsTr("Classer")
                    Accessible.name: qsTr("Classer %1").arg(entry.offer.label || "")
                    variant: "ghost"
                    size: "small"
                    onClicked: classify.edit(entry.offer)
                }
            }
            Label {
                visible: !!entry.reason
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: entry.reason
                color: Theme.warn
                font.pixelSize: Theme.fontCaption
            }
            Styled.Dialog {
                id: placement
                title: tile.text
                anchors.centerIn: Overlay.overlay
                footer: Styled.DialogButtonBox {
                    ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
                }
                onClosed: {
                    entry.dropRow = null;
                    entry.lockedAfter = undefined;
                }
                ColumnLayout {
                    Label {
                        visible: entry.selector
                        Layout.preferredWidth: Theme.laneCardWidth * 2
                        wrapMode: Text.Wrap
                        color: Theme.textPrimary
                        text: entry.wetDry ? qsTr("Placez Wet après le dernier effet et Dry juste avant le premier. Le dosage démarre à 100 % Wet.") : qsTr("A reçoit le son au point choisi. Pour B, choisissez un point en amont. Pour comparer un effet, placez A après l’effet et B juste avant. Le sélecteur démarre sur A.")
                    }
                    Label {
                        visible: entry.selector
                        color: Theme.accent
                        text: entry.wetDry ? qsTr("Wet · après les effets") : qsTr("A · signal à écouter")
                    }
                    Styled.ComboBox {
                        id: anchor
                        Layout.fillWidth: true
                        enabled: entry.lockedAfter === undefined && entry.positions.length > 1
                        Accessible.name: entry.selector ? entry.wetDry ? qsTr("Wet") : qsTr("Point A") : qsTr("Position dans le couloir")
                        model: entry.positions.map(id => library.location(entry.targetRow, id))
                    }
                    Label {
                        visible: entry.selector
                        color: Theme.accent
                        text: entry.wetDry ? qsTr("Dry · avant les effets") : qsTr("B · référence en amont")
                    }
                    Styled.ComboBox {
                        id: point
                        Layout.fillWidth: true
                        visible: entry.selector
                        Accessible.name: entry.wetDry ? qsTr("Dry") : qsTr("Point B")
                        readonly property var points: entry.selector ? library.references(entry.targetRow?.owner, entry.targetOffer, entry.positions[anchor.currentIndex]) : []
                        model: points.map(id => library.location(entry.targetRow, id))
                        onModelChanged: currentIndex = points.length - 1
                    }
                    Label {
                        visible: entry.selector && !point.points.length
                        text: qsTr("Aucune référence distincte ici. Choisissez un point après un traitement.")
                        color: Theme.warn
                        wrapMode: Text.Wrap
                        Layout.preferredWidth: Theme.laneCardWidth * 2
                    }
                    Styled.TextField {
                        id: cuts
                        objectName: "lane-cuts-" + entry.offer.type
                        visible: entry.offer.type === "splitter" && entry.offer.mode !== "copy"
                        placeholderText: qsTr("Coupures en Hz : 180 ; 1.5k (ou espaces)")
                        Accessible.name: placeholderText
                    }
                    ActionButton {
                        objectName: "lane-confirm-" + entry.offer.type
                        // Point décimal, « ; » ou espace entre coupures, suffixe k ; plancher publié par le moteur.
                        readonly property var hz: Theme.parseCuts(cuts.text)
                        readonly property real floor: library.controller.limits.minCutHz ?? 20
                        text: qsTr("Insérer")
                        enabled: entry.allowed && entry.positions[anchor.currentIndex] !== undefined
                                 && (!entry.selector || point.points[point.currentIndex] !== undefined)
                                 && hz.every((v, i) => Number.isFinite(v) && v >= floor && v > (i ? hz[i - 1] : entry.targetRow?.owner.fromHz || 0) && (!entry.targetRow?.depth || v < entry.targetRow.owner.toHz)) && (!hz.length || hz.length < library.controller.limits.maxBands)
                        onClicked: {
                            library.remember(entry.offer);
                            library.controller.insert(entry.targetRow, entry.offer, entry.positions[anchor.currentIndex], hz, point.points[point.currentIndex]);
                            placement.close();
                            library.controller.libraryTarget = null;
                        }
                    }
                }
            }
        }
    }
}
