pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "LanePresentation.js" as Presentation

ColumnLayout {
    id: library
    required property var controller
    readonly property var target: controller.libraryTarget
    readonly property var row: target ? (controller.rowOf(target.owner) || controller.currentRow) : controller.currentRow
    // Emplacement retenu pour une entrée quand la bibliothèque vise un lien : dernier emplacement permis.
    function targetAfter(offer) {
        if (!target) return undefined;
        let after;
        for (const c of target.candidates) if ((offer.after || []).includes(c)) after = c;
        return after;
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
                            pluginPath: e.path
                        }));
        }
        if (row?.depth === controller.limits.maxDepth && !choices.some(e => e.type === "splitter"))
            choices.push({
                type: "splitter",
                label: qsTr("Répartiteur de bandes"),
                reason: qsTr("Deux niveaux de découpage au maximum"),
                after: []
            });
        return choices;
    }
    spacing: 4
    RowLayout {
        Layout.fillWidth: true
        visible: !!library.target
        Label {
            Layout.fillWidth: true
            text: library.target?.replacing ? qsTr("Remplacement de l’étape choisie sur la carte") : qsTr("Insertion à l’endroit choisi sur la carte")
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
        text: qsTr("Aucune insertion disponible")
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
    }
    Styled.TextField {
        id: filter
        Layout.fillWidth: true
        placeholderText: qsTr("Rechercher…")
        Accessible.name: qsTr("Rechercher dans la bibliothèque")
    }
    ListView {
        Layout.fillHeight: true
        Layout.fillWidth: true
        clip: true
        spacing: 4
        ScrollBar.vertical: ScrollBar {}
        model: library.offers.filter(e => (e.label || e.type).toLocaleLowerCase().includes(filter.text.trim().toLocaleLowerCase()))
        delegate: ColumnLayout {
            id: entry
            width: ListView.view.width
            required property var modelData
            readonly property var offer: modelData
            // Remplacement : seuls un traitement ou un effet VST3 remplacent une étape (pas de répartiteur, de
            // sélecteur ni de somme), et seulement à la place de l'étape visée.
            readonly property bool replaceable: ["processing", "vst3"].includes(offer.type) && library.targetAfter(offer) !== undefined
            readonly property bool allowed: library.controller.editable && !offer.reason && !!offer.after?.length
                                            && (!library.target?.replacing || replaceable)
            property var dropRow: null
            readonly property var targetRow: dropRow || library.row
            readonly property var targetOffer: library.controller.matchingOffer(targetRow, offer)
            // Clic (souris ou clavier) : à l'endroit visé depuis la carte s'il y en a un, sinon choix de la position.
            // En remplacement, seuls traitements et effets VST3 sont proposés (allowed) ; jamais de repli sur
            // une insertion.
            function activate() {
                const after = library.targetAfter(offer);
                if (library.target?.replacing) {
                    if (replaceable && after !== undefined) {
                        library.controller.replaceStep(library.row, library.target.replacing, offer);
                        library.controller.libraryTarget = null;
                    }
                    return;
                }
                if (library.target && after !== undefined && offer.type !== "selector" && !(offer.type === "splitter" && library.row?.depth)) {
                    library.controller.insert(library.row, offer, after);
                    library.controller.libraryTarget = null;
                } else
                    openPlacement();
            }
            function openPlacement() {
                dropRow = null;
                placement.open();
            }
            function deposit(after, row) {
                if (!row)
                    return;
                if (offer.type === "selector" || (offer.type === "splitter" && row.depth)) {
                    dropRow = row;
                    anchor.currentIndex = targetOffer.after.indexOf(after);
                    placement.open();
                } else
                    library.controller.insert(row, offer, after);
            }
            HoverHandler { id: reasonHover }
            ToolTip.visible: reasonHover.hovered && !!entry.offer.reason
            ToolTip.text: entry.offer.reason || ""
            Layout.fillWidth: true
            ActionButton {
                id: tile
                Layout.fillWidth: true
                objectName: "lane-library-" + (entry.offer.variantId || entry.offer.pluginPath || entry.offer.stage || entry.offer.type)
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
                    color: Theme.textPrimary
                    font.pixelSize: Theme.fontSmall
                }
                background: Rectangle {
                    color: tile.hovered ? Theme.bgRaised : Theme.bgSurface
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
                        if (!pressed || (!dragging && Math.hypot(mouse.x - start.x, mouse.y - start.y) < Qt.styleHints.startDragDistance))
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
                        text: tile.text + (entry.offer.type === "splitter" ? "\n" + qsTr("Crée une somme") : "")
                        color: Theme.textPrimary
                    }
                }
            }
            Label {
                visible: !!entry.offer.reason
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: entry.offer.reason || ""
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
                onClosed: entry.dropRow = null
                ColumnLayout {
                    Styled.ComboBox {
                        id: anchor
                        Accessible.name: qsTr("Position dans le couloir")
                        model: (entry.targetOffer?.after || []).map(id => {
                            const step = entry.targetRow?.steps.find(s => s.id === id);
                            return step ? qsTr("Après %1").arg(library.controller.title(entry.targetRow.lane, step)) : qsTr("Au début");
                        })
                    }
                    Styled.ComboBox {
                        id: point
                        visible: entry.offer.type === "selector"
                        Accessible.name: qsTr("Point B")
                        readonly property var points: entry.targetOffer?.pointsAfter?.[entry.targetOffer?.after?.[anchor.currentIndex] ?? ""] || []
                        model: points.map(id => {
                            const step = entry.targetRow?.steps.find(s => s.id === id);
                            return step ? library.controller.title(entry.targetRow.lane, step) : qsTr("Entrée");
                        })
                    }
                    Styled.TextField {
                        id: cuts
                        objectName: "lane-cuts-" + entry.offer.type
                        visible: entry.offer.type === "splitter"
                        placeholderText: qsTr("Coupures en Hz : 180 ; 1,5k (ou espaces)")
                        Accessible.name: placeholderText
                    }
                    ActionButton {
                        objectName: "lane-confirm-" + entry.offer.type
                        // Virgule décimale, « ; » ou espace entre coupures, suffixe k ; plancher publié par le moteur.
                        readonly property var hz: Theme.parseCuts(cuts.text)
                        readonly property real floor: library.controller.limits.minCutHz ?? 20
                        text: qsTr("Insérer")
                        enabled: entry.allowed && anchor.currentIndex >= 0 && hz.every((v, i) => Number.isFinite(v) && v >= floor && v > (i ? hz[i - 1] : entry.targetRow?.owner.fromHz || 0) && (!entry.targetRow?.depth || v < entry.targetRow.owner.toHz)) && (!hz.length || hz.length < library.controller.limits.maxBands)
                        onClicked: {
                            library.controller.insert(entry.targetRow, entry.offer, entry.targetOffer.after[anchor.currentIndex], hz, point.points[point.currentIndex]);
                            placement.close();
                        }
                    }
                }
            }
        }
    }
}
