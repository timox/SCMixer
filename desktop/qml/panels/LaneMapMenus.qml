pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"
import "LaneMap.js" as LaneMap

// Menus contextuels de la carte des couloirs (design system, Couloirs § 10.6), un par objet : étape,
// lien (« Insérer ici »), renvoi, couloir, bande, fond de carte. L'action la plus courante est en tête ;
// une action impossible reste visible, grisée, avec sa raison.
Item {
    id: menus
    required property var view
    required property var canvas
    signal used
    readonly property alias stepMenu: stepMenu
    readonly property alias linkMenu: linkMenu
    readonly property alias portalMenu: portalMenu
    readonly property alias laneMenu: laneMenu
    readonly property alias backgroundMenu: backgroundMenu
    // ---- état du menu ouvert ---------------------------------------------------------------------------
    property var stepNode: null
    property var stepRow: null
    readonly property var step: stepNode?.step ?? null
    readonly property var stepOwner: view.lanes.find(l => l.id === stepNode?.owner) ?? null
    property var link: null
    readonly property var choices: link ? LaneMap.insertionChoices(view.lanes, link, view.mapOptions(link.owner)) : ({here: [], elsewhere: [], insertHere: [], insertElsewhere: [], library: [], spectrumPoint: null, spectrumReason: ""})
    property var portal: null
    property string portalLane: ""
    property string laneId: ""
    readonly property var laneObject: view.lanes.find(l => l.id === laneId) ?? null
    property var band: null
    property var bandRow: null

    // Rang d'un élément dans un menu (les Instantiator insèrent leurs entrées après un titre donné).
    function indexIn(menu, item) {
        for (let i = 0; i < menu.count; ++i)
            if (menu.itemAt(i) === item)
                return i;
        return menu.count - 1;
    }
    function title(stepValue, ownerId) {
        const owner = view.lanes.find(l => l.id === ownerId)
        return owner ? view.title(owner, stepValue) : stepValue?.stage || ""
    }
    // Entrées de bibliothèque insérables après « after » dans le couloir owner (null : en tête).
    function libraryAt(owner, after) {
        const seen = new Set()
        return (owner?.library || []).filter(e => {
            const key = (e.label || e.type) + "/" + (e.variantId || "")
            if (seen.has(key) || e.type === "vst3") return false
            seen.add(key)
            return true
        }).map(e => ({entry: e, after, reason: e.reason || ((e.after || []).includes(after) ? "" : "notHere")}))
    }
    function reasonText(reason) {
        return reason === "notHere" ? qsTr("pas à cet endroit") : reason
    }
    function previousOf(owner, stepId) {
        const steps = owner?.steps || []
        const i = steps.findIndex(s => s.id === stepId)
        return i > 0 ? steps[i - 1].id : null
    }

    // Moment du dernier menu ouvert sur un élément : le menu du fond ne s'ouvre pas pour le même clic.
    property double lastItemMenu: 0
    function recent(time) {
        return Date.now() - time < Theme.laneMapClickWindow
    }
    function show(menu, item, position) {
        lastItemMenu = Date.now()
        backgroundMenu.close()
        used()
        if (position) menu.popup(item, position.x, position.y)
        else menu.popup(item)
    }
    function openStep(node, row, item, position) {
        stepNode = node
        stepRow = row
        if (row && node?.step) view.select(row, node.step)
        show(stepMenu, item, position)
    }
    property string linkLane: ""
    readonly property var linkPorts: (view.placementsFor(linkLane)["#ports"] || {})[link?.key ?? ""] || ({})
    readonly property var portSides: [{side: "", label: qsTr("Automatique")}, {side: "right", label: qsTr("Droite")},
                                      {side: "bottom", label: qsTr("Bas")}, {side: "top", label: qsTr("Haut")},
                                      {side: "left", label: qsTr("Gauche")}]
    function openLink(value, item, position, laneId) {
        link = value
        linkLane = laneId ?? view.currentLane
        show(linkMenu, item, position)
    }
    function openPortal(node, ownerLane, item, position) {
        portal = node
        portalLane = ownerLane
        if (node.kind === "source" || node.kind === "entry") {
            openLane(ownerLane, item, position)
            return
        }
        show(portalMenu, item, position)
    }
    function openLane(id, item, position) {
        laneId = id
        show(laneMenu, item, position)
    }
    function openBand(value, row, item, position) {
        band = value
        bandRow = row
        show(bandMenu, item, position)
    }
    function openBackground(item, position) {
        Qt.callLater(() => {
            if (recent(lastItemMenu)) return
            used()
            backgroundMenu.popup(item, position.x, position.y)
        })
    }

    // ---- Étape ----------------------------------------------------------------------------------------
    LaneMapMenu {
        id: stepMenu
        objectName: "lane-menu-step"
        LaneMapMenuTitle { text: menus.step ? menus.title(menus.step, menus.stepNode.owner) : "" }
        LaneMapMenuItem {
            objectName: "lane-menu-settings"
            text: qsTr("Réglages…")
            detail: qsTr("double-clic")
            enabled: menus.view.settingsAvailable(menus.stepRow, menus.step)
            onTriggered: menus.view.stageSelected(menus.stepRow.lane, menus.step)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-sheet"
            text: qsTr("Fiche DSP")
            enabled: menus.step?.type !== "vst3"
            onTriggered: menus.view.openSheet(menus.stepRow, menus.step)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-bypass"
            text: menus.step?.bypass ? qsTr("Réactiver") : qsTr("Contourner")
            enabled: menus.view.editable && menus.step?.canBypass === true
            note: menus.step?.canBypass === true ? "" : qsTr("ne se contourne pas")
            onTriggered: menus.view.edit(menus.stepRow, menus.step, {bypass: !menus.step.bypass}, false)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-hide"
            visible: menus.step?.bypass === true
            text: menus.stepNode?.hidden ? qsTr("Cacher à nouveau") : qsTr("Masquer")
            onTriggered: menus.view.setHidden(menus.stepNode.owner, menus.step, true)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-hide-all"
            text: qsTr("Masquer toutes les contournées de ce couloir")
            onTriggered: menus.view.hideAllBypassed(LaneMap.rootId(menus.view.lanes, menus.stepNode.owner))
        }
        MenuSeparator {}
        LaneMapMenu {
            id: beforeMenu
            title: qsTr("Insérer avant")
            enabled: menus.view.editable && menus.step?.type === "processing" && !(menus.stepOwner?.kind === "source" && menus.step?.stage === "input")
            Instantiator {
                model: menus.step && beforeMenu.enabled ? menus.libraryAt(menus.stepOwner, menus.previousOf(menus.stepOwner, menus.step.id)) : []
                delegate: LaneMapMenuItem {
                    required property var modelData
                    text: modelData.entry.label || modelData.entry.type
                    enabled: !modelData.reason
                    note: modelData.reason ? menus.reasonText(modelData.reason) : ""
                    onTriggered: menus.view.insertAt(menus.stepOwner.id, modelData.entry, modelData.after)
                }
                onObjectAdded: (index, object) => beforeMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => beforeMenu.removeItem(object)
            }
        }
        LaneMapMenu {
            id: afterMenu
            title: qsTr("Insérer après")
            enabled: menus.view.editable && !!menus.step && !(menus.stepOwner?.kind === "source" && menus.step?.stage === "mix")
            Instantiator {
                model: menus.step && afterMenu.enabled ? menus.libraryAt(menus.stepOwner, menus.step.id) : []
                delegate: LaneMapMenuItem {
                    required property var modelData
                    text: modelData.entry.label || modelData.entry.type
                    enabled: !modelData.reason
                    note: modelData.reason ? menus.reasonText(modelData.reason) : ""
                    onTriggered: menus.view.insertAt(menus.stepOwner.id, modelData.entry, modelData.after)
                }
                onObjectAdded: (index, object) => afterMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => afterMenu.removeItem(object)
            }
        }
        LaneMapMenu {
            id: moveMenu
            title: qsTr("Déplacer")
            enabled: menus.view.editable && (menus.stepOwner?.moveTargets?.[menus.step?.id] || []).length > 0
            Instantiator {
                model: moveMenu.enabled ? menus.stepOwner.moveTargets[menus.step.id] : []
                delegate: LaneMapMenuItem {
                    required property var modelData
                    readonly property var anchor: menus.stepOwner?.steps.find(s => s.id === modelData)
                    text: anchor ? qsTr("après %1").arg(menus.title(anchor, menus.stepOwner.id)) : qsTr("en tête")
                    onTriggered: menus.view.move(menus.stepOwner, menus.step, modelData, false)
                }
                onObjectAdded: (index, object) => moveMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => moveMenu.removeItem(object)
            }
        }
        LaneMapMenu {
            id: replaceMenu
            title: qsTr("Remplacer par")
            enabled: menus.view.editable && (menus.step?.custom === true || menus.step?.type === "vst3")
            Instantiator {
                model: replaceMenu.enabled ? menus.libraryAt(menus.stepOwner, menus.previousOf(menus.stepOwner, menus.step.id))
                    .filter(c => c.entry.type === "processing" && !(c.entry.stage === menus.step.stage && c.entry.variantId === menus.step.variantId)) : []
                delegate: LaneMapMenuItem {
                    required property var modelData
                    text: modelData.entry.label || modelData.entry.stage
                    onTriggered: menus.view.replaceStep(menus.stepRow, menus.step, modelData.entry)
                }
                onObjectAdded: (index, object) => replaceMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => replaceMenu.removeItem(object)
            }
        }
        LaneMapMenu {
            id: duplicateMenu
            objectName: "lane-menu-duplicate"
            title: qsTr("Dupliquer vers un autre couloir")
            enabled: menus.view.editable && duplicateMenu.targets.length > 0
            // Couloirs dont la bibliothèque accepte ce type ; insertion à la dernière place acceptée.
            readonly property var targets: !menus.step ? [] : menus.view.lanes.filter(l => l.id !== menus.stepOwner?.id).flatMap(l => {
                const entry = (l.library || []).find(e => menus.step.type === "vst3" ? e.type === "vst3"
                    : e.type === "processing" && e.stage === menus.step.stage && (e.variantId ?? "") === (menus.step.variantId ?? ""))
                return entry && (entry.after || []).length ? [{lane: l, entry, after: entry.after[entry.after.length - 1]}] : []
            })
            Instantiator {
                model: duplicateMenu.targets
                delegate: LaneMapMenuItem {
                    required property var modelData
                    text: modelData.lane.name || modelData.lane.id
                    onTriggered: menus.view.duplicateTo(modelData.lane.id, menus.step, modelData.entry, modelData.after)
                }
                onObjectAdded: (index, object) => duplicateMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => duplicateMenu.removeItem(object)
            }
        }
        MenuSeparator {}
        LaneMapMenuItem {
            objectName: "lane-menu-remove"
            text: qsTr("Retirer l’étape…")
            danger: true
            enabled: menus.view.editable && menus.step?.canRemove === true
            note: menus.step?.canRemove === true ? "" : ["input", "mix"].includes(menus.step?.stage) ? qsTr("toujours présente") : qsTr("étape fixe : se contourne")
            onTriggered: removeDialog.open()
        }
    }
    Styled.Dialog {
        id: renameDialog
        objectName: "lane-rename-dialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: qsTr("Renommer le couloir")
        standardButtons: Dialog.Ok | Dialog.Cancel
        Styled.TextField {
            id: nameField
            objectName: "lane-rename-field"
            width: Theme.laneMapMenuWidth
            Accessible.name: qsTr("Nom du couloir")
        }
        onAccepted: menus.view.renameLane(menus.laneId, nameField.text)
    }
    Styled.Dialog {
        id: levelDialog
        objectName: "lane-send-level-dialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: qsTr("Niveau d’envoi (dB)")
        standardButtons: Dialog.Ok | Dialog.Cancel
        Styled.TextField {
            id: levelField
            objectName: "lane-send-level-field"
            width: Theme.laneMapMenuWidth
            Accessible.name: qsTr("Niveau d’envoi en dB")
        }
        onAccepted: menus.view.setSendLevel(menus.portalLane, menus.portal.target, Number(levelField.text.trim().replace(",", ".")))
    }
    DspSheetButton {
        id: sendSheet
        visible: false
        stage: "mx_lane_send"
        descriptors: menus.view.parameters?.internalSynthDefs?.[stage] || ({})
        dspLibrary: menus.view.dspLibrary
        dspTarget: ({scope: "synthdef", targetId: ""})
        context: ({width: 1, targetLabel: menus.portal?.name ?? ""})
    }
    Styled.Dialog {
        id: removeDialog
        objectName: "lane-remove-dialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        title: qsTr("Retirer %1 ?").arg(menus.step ? menus.title(menus.step, menus.stepNode?.owner) : "")
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton {
                text: qsTr("Retirer")
                variant: "primary"
                DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole
            }
        }
        Label {
            text: qsTr("L’étape et ses réglages quittent la chaîne. « Annuler » dans la barre la rétablit.")
            color: Theme.textPrimary
            wrapMode: Text.Wrap
        }
        onAccepted: menus.view.removeStep(menus.stepRow, menus.step)
    }

    // ---- Lien : « Insérer ici » -----------------------------------------------------------------------
    LaneMapMenu {
        id: linkMenu
        objectName: "lane-menu-link"
        // Étages de la chaîne absents du moteur (couloir vide) : les insérer les crée dans scsynth.
        LaneMapMenuTitle {
            visible: menus.choices.insertHere.length > 0
            text: qsTr("Insérer ici")
        }
        Instantiator {
            model: menus.choices.insertHere
            delegate: LaneMapMenuItem {
                required property var modelData
                objectName: "lane-menu-insert-" + modelData.id
                text: menus.title(modelData, menus.choices.owner)
                enabled: menus.view.editable
                onTriggered: menus.view.insertStage(menus.choices.owner, modelData)
            }
            onObjectAdded: (index, object) => linkMenu.insertItem(index + 1, object)
            onObjectRemoved: (index, object) => linkMenu.removeItem(object)
        }
        LaneMapMenu {
            id: absentMenu
            title: qsTr("Étages de la chaîne, à leur place")
            enabled: menus.view.editable && menus.choices.insertElsewhere.length > 0
            visible: menus.choices.insertElsewhere.length > 0
            Instantiator {
                model: menus.choices.insertElsewhere
                delegate: LaneMapMenuItem {
                    required property var modelData
                    objectName: "lane-menu-insert-" + modelData.id
                    text: menus.title(modelData, menus.choices.owner)
                    onTriggered: menus.view.insertStage(menus.choices.owner, modelData)
                }
                onObjectAdded: (index, object) => absentMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => absentMenu.removeItem(object)
            }
        }
        LaneMapMenuTitle {
            id: hiddenTitle
            visible: menus.choices.here.length > 0 || menus.choices.insertHere.length === 0
            text: menus.choices.here.length ? qsTr("Étapes cachées ici") : qsTr("Insérer ici")
        }
        Instantiator {
            model: menus.choices.here
            delegate: LaneMapMenu {
                id: hiddenStep
                required property var modelData
                title: menus.title(modelData, menus.choices.owner)
                LaneMapMenuItem {
                    objectName: "lane-menu-show-" + hiddenStep.modelData.id
                    text: qsTr("Afficher (reste contournée)")
                    onTriggered: menus.view.showStep(menus.choices.owner, hiddenStep.modelData, false)
                }
                LaneMapMenuItem {
                    objectName: "lane-menu-show-on-" + hiddenStep.modelData.id
                    text: qsTr("Afficher et réactiver")
                    enabled: menus.view.editable && hiddenStep.modelData.canBypass === true
                    onTriggered: menus.view.showStep(menus.choices.owner, hiddenStep.modelData, true)
                }
            }
            onObjectAdded: (index, object) => linkMenu.insertMenu(menus.indexIn(linkMenu, hiddenTitle) + 1 + index, object)
            onObjectRemoved: (index, object) => linkMenu.removeMenu(object)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-show-here"
            visible: menus.choices.here.length > 1
            text: qsTr("Afficher les %1 étapes cachées ici").arg(menus.choices.here.length)
            onTriggered: menus.choices.here.forEach(s => menus.view.showStep(menus.choices.owner, s, false))
        }
        LaneMapMenu {
            id: elsewhereMenu
            title: qsTr("Cachées ailleurs, à leur place")
            enabled: menus.choices.elsewhere.length > 0
            Instantiator {
                model: menus.choices.elsewhere
                delegate: LaneMapMenuItem {
                    required property var modelData
                    readonly property var next: menus.view.lanes.find(l => l.id === menus.choices.owner)?.steps.find(s => s.id === modelData.before)
                    text: menus.title(modelData.step, menus.choices.owner)
                    note: next ? qsTr("avant %1").arg(menus.title(next, menus.choices.owner)) : qsTr("en fin de chaîne")
                    onTriggered: menus.view.showStep(menus.choices.owner, modelData.step, false)
                }
                onObjectAdded: (index, object) => elsewhereMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => elsewhereMenu.removeItem(object)
            }
        }
        MenuSeparator {}
        // Mesure du spectre juste après l'étape d'où part ce lien : aucun effet sur le son.
        LaneMapMenuItem {
            objectName: "lane-menu-spectrum-here"
            text: qsTr("Mesurer le spectre ici")
            enabled: !!menus.choices.spectrumPoint && menus.view.spectrumPoints[menus.choices.spectrumPoint] !== true
            note: !menus.choices.spectrumPoint ? (menus.choices.spectrumReason === "inBand" ? qsTr("dans une bande") : qsTr("après une étape"))
                  : menus.view.spectrumPoints[menus.choices.spectrumPoint] === true ? qsTr("déjà mesuré") : qsTr("sans effet sur le son")
            onTriggered: menus.view.setSpectrumPoint(menus.choices.spectrumPoint, true)
        }
        LaneMapMenu {
            id: libraryMenu
            objectName: "lane-menu-library"
            title: qsTr("Depuis la bibliothèque")
            enabled: menus.view.editable
            Instantiator {
                model: menus.choices.library.filter(c => c.entry.type !== "vst3")
                delegate: LaneMapMenuItem {
                    required property var modelData
                    text: modelData.entry.label || modelData.entry.type
                    enabled: !modelData.reason
                    note: modelData.reason ? menus.reasonText(modelData.reason) : ""
                    onTriggered: menus.view.insertAt(menus.choices.owner, modelData.entry, modelData.after)
                }
                onObjectAdded: (index, object) => libraryMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => libraryMenu.removeItem(object)
            }
        }
        LaneMapMenuItem {
            text: qsTr("Rechercher dans la bibliothèque…")
            onTriggered: menus.view.libraryOpen = true
        }
        MenuSeparator {}
        // Points d'attache : côté choisi à la main pour chaque bout du lien (enregistré avec les positions).
        LaneMapMenu {
            id: fromSideMenu
            objectName: "lane-menu-link-from"
            title: qsTr("Départ du lien")
            Instantiator {
                model: menus.portSides
                delegate: LaneMapMenuItem {
                    required property var modelData
                    objectName: "lane-menu-link-from-" + (modelData.side || "auto")
                    text: modelData.label
                    checkable: true
                    checked: (menus.linkPorts.from || "") === modelData.side
                    onTriggered: menus.view.savePortSide(menus.linkLane, menus.link.key, "from", modelData.side)
                }
                onObjectAdded: (index, object) => fromSideMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => fromSideMenu.removeItem(object)
            }
        }
        LaneMapMenu {
            id: toSideMenu
            objectName: "lane-menu-link-to"
            title: qsTr("Arrivée du lien")
            Instantiator {
                model: menus.portSides
                delegate: LaneMapMenuItem {
                    required property var modelData
                    objectName: "lane-menu-link-to-" + (modelData.side || "auto")
                    text: modelData.label
                    checkable: true
                    checked: (menus.linkPorts.to || "") === modelData.side
                    onTriggered: menus.view.savePortSide(menus.linkLane, menus.link.key, "to", modelData.side)
                }
                onObjectAdded: (index, object) => toSideMenu.insertItem(index, object)
                onObjectRemoved: (index, object) => toSideMenu.removeItem(object)
            }
        }
    }

    // ---- Renvoi (envoi, couloir qui arrive, sorties physiques) -----------------------------------------
    LaneMapMenu {
        id: portalMenu
        objectName: "lane-menu-portal"
        readonly property string target: menus.portal?.kind === "send" ? menus.portal.target : menus.portal?.kind === "arrival" ? menus.portal.lane : ""
        LaneMapMenuTitle {
            text: menus.portal?.kind === "send" ? qsTr("Envoi vers %1").arg(menus.portal.name)
                : menus.portal?.kind === "arrival" ? qsTr("Arrivée de %1").arg(menus.portal.name) : qsTr("Sorties physiques")
        }
        LaneMapMenuItem {
            objectName: "lane-menu-goto"
            visible: portalMenu.target !== ""
            text: qsTr("Aller à « %1 »").arg(menus.portal?.name ?? "")
            detail: "↗"
            onTriggered: menus.view.openLane(portalMenu.target)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-chain"
            visible: portalMenu.target !== ""
            text: menus.portal?.kind === "send" ? qsTr("Ouvrir l’enchaînement jusqu’à %1").arg(menus.portal?.name ?? "")
                                                 : qsTr("Ouvrir l’enchaînement depuis %1").arg(menus.portal?.name ?? "")
            onTriggered: menus.portal.kind === "send" ? menus.view.openChain(LaneMap.chainFrom(menus.view.lanes, menus.portalLane, portalMenu.target))
                                                      : menus.view.openChain(LaneMap.chainFrom(menus.view.lanes, portalMenu.target, menus.portalLane))
        }
        MenuSeparator {}
        LaneMapMenuItem {
            objectName: "lane-menu-mute-send"
            visible: menus.portal?.kind === "send"
            text: menus.portal?.mute ? qsTr("Rétablir l’envoi") : qsTr("Couper l’envoi")
            enabled: menus.view.editable
            onTriggered: menus.view.toggleSend(menus.portalLane, menus.portal.target)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-send-level"
            visible: menus.portal?.kind === "send"
            text: qsTr("Niveau d’envoi…")
            detail: menus.portal ? Theme.formatValue(menus.portal.levelDb ?? 0, "dB", 0.1) : ""
            enabled: menus.view.editable
            onTriggered: { levelField.text = Theme.formatValue(menus.portal.levelDb ?? 0, "", 0.1); levelDialog.open() }
        }
        LaneMapMenuItem {
            objectName: "lane-menu-send-sheet"
            visible: menus.portal?.kind === "send"
            text: qsTr("Fiche DSP de l’envoi")
            enabled: !!sendSheet.descriptors?.implementation
            onTriggered: sendSheet.openDetached()
        }
        LaneMapMenuItem {
            text: menus.portal?.kind === "arrival" ? qsTr("Régler les envois de %1…").arg(menus.portal?.name ?? "") : qsTr("Régler les envois…")
            enabled: menus.view.editable
            onTriggered: menus.view.editDestinations(menus.portal.kind === "arrival" ? menus.portal.lane : menus.portalLane)
        }
    }

    // ---- Couloir --------------------------------------------------------------------------------------
    LaneMapMenu {
        id: laneMenu
        objectName: "lane-menu-lane"
        LaneMapMenuTitle { text: menus.laneObject?.name ?? "" }
        LaneMapMenuItem {
            objectName: "lane-menu-open"
            text: qsTr("Ouvrir la carte")
            enabled: menus.view.currentLane !== menus.laneId || !!menus.view.chain
            onTriggered: menus.view.openLane(menus.laneId)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-open-chain"
            text: qsTr("Ouvrir l’enchaînement")
            onTriggered: menus.view.openChain(LaneMap.chainFrom(menus.view.lanes, menus.laneId))
        }
        LaneMapMenuItem {
            visible: !!menus.view.chain && !menus.view.chain.lanes.includes(menus.laneId)
            text: qsTr("Ajouter à l’enchaînement ouvert")
            onTriggered: menus.view.addToChain(menus.laneId)
        }
        MenuSeparator {}
        LaneMapMenuItem {
            objectName: "lane-menu-mute"
            text: qsTr("Muet")
            checkable: true
            checked: menus.laneObject?.mute === true
            enabled: menus.view.editable && menus.laneObject?.canMute === true
            detail: qsTr("M")
            onTriggered: menus.view.monitor(menus.view.rowOf(menus.laneId), {mute: !menus.laneObject.mute}, false)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-solo"
            text: qsTr("Solo")
            checkable: true
            checked: menus.laneObject?.solo === true
            enabled: menus.view.editable && menus.laneObject?.canSolo === true
            detail: qsTr("S")
            onTriggered: menus.view.monitor(menus.view.rowOf(menus.laneId), {solo: !menus.laneObject.solo}, false)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-rename"
            text: qsTr("Renommer…")
            enabled: menus.view.editable && ["bus", "source"].includes(menus.laneObject?.kind)
            note: ["bus", "source"].includes(menus.laneObject?.kind) ? "" : qsTr("nom fixe")
            onTriggered: { nameField.text = menus.laneObject.name || ""; renameDialog.open() }
        }
        LaneMapMenuItem {
            objectName: "lane-menu-copy-master"
            visible: menus.laneObject?.kind === "output" && menus.laneObject?.outputId === "cue"
            text: qsTr("Copier les réglages de Master")
            enabled: menus.view.editable && !!menus.view.resources?.output
            onTriggered: menus.view.resources.output(menus.laneObject.outputId).copyMasterToCue()
        }
        LaneMapMenuItem {
            text: qsTr("Régler les envois…")
            enabled: menus.view.editable
            onTriggered: menus.view.editDestinations(menus.laneId)
        }
        LaneMapMenuItem {
            objectName: "lane-menu-list-hide"
            text: menus.view.listHidden[menus.laneId] ? qsTr("Remettre dans la liste") : qsTr("Masquer de la liste")
            onTriggered: menus.view.setListHidden(menus.laneId, !menus.view.listHidden[menus.laneId])
        }
        LaneMapMenuItem {
            text: qsTr("Ranger automatiquement")
            onTriggered: menus.canvas.arrange(menus.laneId)
        }
        MenuSeparator { visible: menus.laneObject?.kind === "bus"; height: visible ? implicitHeight : 0 }
        LaneMapMenuItem {
            objectName: "lane-menu-remove-bus"
            visible: menus.laneObject?.kind === "bus"
            danger: true
            text: qsTr("Supprimer le bus")
            enabled: menus.view.editable && menus.laneObject?.canRemove === true
            note: menus.laneObject?.canRemove === true ? "" : qsTr("des couloirs y arrivent encore")
            onTriggered: menus.view.removeBus(menus.laneObject)
        }
    }

    // ---- Bande ----------------------------------------------------------------------------------------
    LaneMapMenu {
        id: bandMenu
        objectName: "lane-menu-band"
        LaneMapMenuTitle { text: menus.band ? menus.view.bandName(menus.band) + " · " + menus.view.bandRange(menus.band) : "" }
        LaneMapMenuItem {
            text: qsTr("Muet")
            checkable: true
            checked: menus.band?.mute === true
            enabled: menus.view.editable && menus.band?.canMute === true
            onTriggered: menus.view.monitor(menus.bandRow, {mute: !menus.band.mute}, false)
        }
        LaneMapMenuItem {
            text: qsTr("Solo")
            checkable: true
            checked: menus.band?.solo === true
            enabled: menus.view.editable && menus.band?.canSolo === true
            onTriggered: menus.view.monitor(menus.bandRow, {solo: !menus.band.solo}, false)
        }
        LaneMapMenu {
            id: bandInsert
            title: qsTr("Insérer dans la bande")
            enabled: menus.view.editable && !!menus.band?.lane
            Instantiator {
                model: bandInsert.enabled ? menus.libraryAt(menus.band.lane, (menus.band.lane.steps || []).at(-1)?.id ?? null) : []
                delegate: LaneMapMenuItem {
                    required property var modelData
                    text: modelData.entry.label || modelData.entry.type
                    enabled: !modelData.reason
                    note: modelData.reason ? menus.reasonText(modelData.reason) : ""
                    onTriggered: menus.view.insertAt(menus.band.id, modelData.entry, modelData.after)
                }
                onObjectAdded: (index, object) => bandInsert.insertItem(index, object)
                onObjectRemoved: (index, object) => bandInsert.removeItem(object)
            }
        }
    }

    // ---- Fond de carte --------------------------------------------------------------------------------
    LaneMapMenu {
        id: backgroundMenu
        objectName: "lane-menu-background"
        LaneMapMenuItem {
            text: qsTr("Ajouter une étape…")
            onTriggered: menus.view.libraryOpen = true
        }
        MenuSeparator {}
        LaneMapMenuItem {
            objectName: "lane-menu-hide-bypassed"
            text: qsTr("Cacher les étapes contournées")
            checkable: true
            checked: menus.view.hideBypassed
            onTriggered: menus.view.hideBypassed = !menus.view.hideBypassed
        }
        LaneMapMenuItem {
            objectName: "lane-menu-default-steps"
            text: qsTr("Rétablir l’affichage par défaut des étapes")
            enabled: Object.keys(menus.view.hiddenSteps).length + Object.keys(menus.view.shownSteps).length > 0
            onTriggered: menus.view.clearStepChoices()
        }
        LaneMapMenuItem {
            text: qsTr("Cartes compactes")
            checkable: true
            checked: menus.view.compactCards
            onTriggered: menus.view.compactCards = !menus.view.compactCards
        }
        LaneMapMenuItem {
            text: qsTr("Ranger automatiquement")
            enabled: !menus.view.chain
            onTriggered: menus.canvas.arrange(menus.view.currentLane)
        }
        MenuSeparator {}
        LaneMapMenuItem {
            text: qsTr("Ajuster à la fenêtre")
            onTriggered: menus.canvas.fit()
        }
        LaneMapMenuItem {
            text: qsTr("Zoom 100 %")
            onTriggered: menus.canvas.zoomAt(1)
        }
    }
}
