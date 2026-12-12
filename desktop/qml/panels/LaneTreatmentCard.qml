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
    property bool mapped: false
    property bool headerOnly: false
    signal menuRequested(var item, point position)
    signal dragMoved(point delta)
    signal dragEnded(bool commit)
    readonly property var lane: card.row.lane
    readonly property var anchorsAfter: card.row.owner.moveTargets?.[modelData.id] || []
    objectName: "lane-step-" + modelData.id
    readonly property var dimensions: card.canvas?.sceneCard || ({width:Theme.laneCardWidth,height:Theme.laneCardHeight,gap:Theme.laneCardGap})
    readonly property var bounds: ({width:card.canvas?.cardAreaWidth || Theme.laneCardWidth,height:card.canvas?.height || Theme.laneCardHeight})
    readonly property var placement: Presentation.cardPosition(index,bounds,dimensions,card.controller?.cardPositions?.[card.row.owner.id + "/" + modelData.id],card.canvas?.scene?.nodes?.[modelData.id],(card.canvas?.scene?.bands || []))
    x: placement.x
    y: placement.y
    onXChanged: if (card.controller && !card.mapped) ++card.controller.wireRevision
    onYChanged: if (card.controller && !card.mapped) ++card.controller.wireRevision
    Component.onCompleted: if (controller && !mapped) ++controller.wireRevision
    width: card.canvas?.cardWidth || Theme.laneCardWidth
    height: card.headerOnly ? Theme.laneMapNodeHeaderHeight : Theme.laneCardHeight
    padding: 0
    text: card.controller?.title(lane, modelData) || ""
    readonly property bool chosen: card.controller?.selectedStep === modelData.id
    readonly property bool requested: card.controller?.pending === modelData.id
    readonly property bool refused: card.controller?.refused === modelData.id
    readonly property bool mismatch: ["missing", "mismatch", "failed", "unavailable"].includes(modelData.status) || (!!modelData.requestedModel && modelData.loadedModel !== modelData.requestedModel)
    readonly property bool bypassed: modelData.bypass === true
    readonly property string kind: Presentation.badges[modelData.type] || "synth"
    readonly property bool plugin: modelData.type === "vst3"
    readonly property var reduction: card.controller?.reductions?.[modelData.id]
    readonly property bool dynamicStep: ["compressor", "bandCompressor", "inputCompressor", "limiter", "clipper"].includes(modelData.stage) || plugin
    readonly property string gainText: reduction ? Object.entries(reduction).sort((a, b) => Number(a[0]) - Number(b[0])).map(e => Theme.formatValue(e[1], "", 0.1)).join(" / ") + " dB" : qsTr("non mesurée")
    // Message prioritaire du moteur (demande, refus, écart) ; sinon les deux réglages clés.
    readonly property string alert: refused || requested ? card.controller.message : mismatch ? modelData.reason || (modelData.status === "missing" ? qsTr("Module introuvable") : modelData.status === "failed" || modelData.status === "unavailable" ? qsTr("Module indisponible") : qsTr("Modèle non confirmé")) : ""
    readonly property var rows: {
        let result = card.controller?.keySettings(lane, modelData) || []
        if (modelData.type === "sum") {
            const split=card.row?.steps?.find(step => step.id === modelData.splitterId)
            result=[[qsTr("Bandes"),String(split?.bands?.length || 0)],[qsTr("Sortie"),qsTr("%1 canaux").arg(card.row?.lane?.width || 2)]]
        }
        if (modelData.type === "splitter")
            result.push([qsTr("Bandes"), String(modelData.bands?.length ?? "—")], [qsTr("Coupures"), (modelData.bands || []).slice(0, -1).map(b => Theme.formatValue(b.toHz, "Hz", 1)).join(" · ") || "—"])
        if (modelData.type === "selector")
            result.push([qsTr("Écoute"), modelData.selectedB ? qsTr("Point B") : qsTr("Point A")])
        if (dynamicStep)
            result.splice(1, 1, [qsTr("Réduction"), gainText])
        return result.slice(0, 2)
    }
    // Vocabulaire du design system (Couloirs § 1 et § 9.2 bis) : une étape est active ou contournée.
    readonly property string stateText: alert || (bypassed ? qsTr("Contournée") : qsTr("Actif"))
    readonly property bool sheetAvailable: card.controller?.settingsAvailable(card.row, modelData) === true
    function openSheet() {
        choose();
        if (sheetAvailable)
            card.controller.stageSelected(lane, modelData);
        else
            card.controller.inspectorOpen = true;
    }
    Accessible.name: text + " · " + stateText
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
                ToolTip.text: qsTr("Glisser vers un emplacement + pour changer l’ordre du traitement")
                Keys.onReturnPressed: card.pick()
                Keys.onSpacePressed: card.pick()
                MouseArea {
                    anchors.fill: parent
                    enabled: !card.mapped && card.controller.editable && card.anchorsAfter.length > 0
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    property point start
                    property bool dragging: false
                    onPressed: mouse => {
                        start = Qt.point(mouse.x,mouse.y)
                        card.choose()
                        card.forceActiveFocus()
                    }
                    onPositionChanged: mouse => {
                        if (!pressed || (!dragging && Math.hypot(mouse.x-start.x,mouse.y-start.y) < Qt.styleHints.startDragDistance)) return
                        dragging = true
                        card.controller.movingStep = {owner:card.row.owner.id,step:card.modelData}
                        card.controller.locateMove(this,mouse.x,mouse.y)
                    }
                    onReleased: mouse => {
                        const hit = dragging ? card.controller.locateMove(this,mouse.x,mouse.y) : null
                        dragging = false
                        card.controller.movingStep = null
                        card.controller.dropHint = null
                        if (hit) card.controller.move(card.lane,card.modelData,hit.after,false)
                        else if (containsMouse) card.pick()
                    }
                    onCanceled: {
                        dragging = false
                        card.controller.movingStep = null
                        card.controller.dropHint = null
                    }
                }
            }
            Label {
                Layout.fillWidth: true
                text: card.text
                elide: Text.ElideRight
                color: Theme.textStrong
                font.weight: Font.DemiBold
                font.pixelSize: Theme.fontCaption
            }
            Badge {
                visible: card.kind === "synth" || card.plugin
                text: card.plugin ? qsTr("VST3") : qsTr("SC")
                tone: card.plugin ? "plugin" : "stage"
            }
        }
        Rectangle { visible: !card.headerOnly; Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
        Column {
            visible: !card.headerOnly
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
            visible: !card.headerOnly
            Layout.margins: Theme.space2
            spacing: Theme.space1
            Badge {
                objectName: "lane-state-" + card.modelData.id
                text: "● " + (card.bypassed ? qsTr("Contournée") : qsTr("Actif"))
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
                text: qsTr("Fiche")
                Accessible.name: qsTr("Fiche DSP de %1").arg(card.text)
                onClicked: card.openSheet()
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
        choose();
        card.controller.inspectorOpen = true;
    }
    onClicked: pick()
    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: eventPoint => card.mapped ? card.menuRequested(card, eventPoint.position) : card.openSheet()
    }
    Keys.onMenuPressed: if (card.mapped) card.menuRequested(card, Qt.point(card.width / 2, card.height / 2))
    DragHandler {
        enabled: card.mapped
        target: null
        onActiveChanged: if (!active) card.dragEnded(true)
        onActiveTranslationChanged: if (active) card.dragMoved(Qt.point(centroid.scenePosition.x - centroid.scenePressPosition.x,
                                                                       centroid.scenePosition.y - centroid.scenePressPosition.y))
    }
    onDoubleClicked: if (card.controller?.settingsAvailable(card.row, modelData) === true)
        card.controller.stageSelected(lane, modelData)
    Keys.onPressed: event => {
        if (event.modifiers & Qt.ControlModifier && [Qt.Key_Left,Qt.Key_Right,Qt.Key_Up,Qt.Key_Down].includes(event.key)) {
            const dx = event.key === Qt.Key_Left ? -Theme.gridStep : event.key === Qt.Key_Right ? Theme.gridStep : 0
            const dy = event.key === Qt.Key_Up ? -Theme.gridStep : event.key === Qt.Key_Down ? Theme.gridStep : 0
            card.controller.placeCard(card.row,modelData.id,{x:x+dx,y:y+dy},bounds,dimensions,(card.canvas?.scene?.bands || []))
            event.accepted = true
            return
        }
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
    Repeater {
        model: card.mapped ? [] : card.modelData.type === "splitter" ? ["in","branch-out"] : card.modelData.type === "sum" ? ["branch-in","out"] : ["in","out"]
        delegate: Rectangle {
            required property string modelData
            x: modelData.startsWith("branch-") ? (card.width-width)/2 : modelData === "in" ? -width/2 : card.width-width/2
            y: modelData === "branch-in" ? -height/2 : modelData === "branch-out" ? card.height-height/2 : (card.height-height)/2
            width: Theme.graphPinSize
            height: width
            radius: width/2
            color: Theme.sigAudio
            border.color: Theme.bgCanvas
        }
    }
    MouseArea {
        enabled: !card.mapped
        anchors.fill: parent
        anchors.bottomMargin: card.height - footer.y + Theme.space2
        preventStealing: true
        property point startPointer
        property point startCard
        property bool dragging: false
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        onPressed: mouse => {
            dragging = false
            card.choose()
            card.forceActiveFocus()
            startPointer = mapToItem(card.canvas.contentItem,mouse.x,mouse.y)
            startCard = Qt.point(card.x,card.y)
        }
        onPositionChanged: mouse => {
            if (!pressed) return
            const p = mapToItem(card.canvas.contentItem,mouse.x,mouse.y)
            if (!dragging && Math.hypot(p.x-startPointer.x,p.y-startPointer.y) < Qt.styleHints.startDragDistance) return
            dragging = true
            card.controller.placeCard(card.row,card.modelData.id,
                {x:startCard.x+p.x-startPointer.x,y:startCard.y+p.y-startPointer.y},card.bounds,card.dimensions,(card.canvas?.scene?.bands || []))
        }
        onReleased: mouse => {
            if (!dragging && containsMouse) card.pick()
            dragging = false
        }
        onDoubleClicked: if (card.controller.settingsAvailable(card.row,card.modelData))
            card.controller.stageSelected(card.lane,card.modelData)
        onCanceled: {
            if (dragging) card.controller.placeCard(card.row,card.modelData.id,startCard,card.bounds,card.dimensions,(card.canvas?.scene?.bands || []))
            dragging = false
        }
    }
}
