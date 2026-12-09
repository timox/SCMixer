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

Column {
    id: laneRow
    required property var controller
    required property var row
    readonly property var source: {
        const sources=controller.sourceModel
        const index=lane.kind==="source" && sources ? sources.indexOf(lane.sourceId) : -1
        return index>=0 ? sources.get(index) : null
    }
    readonly property var measurement: controller.readings[row.owner.id + "/-1"]
    property string sectionTitle
    readonly property var lane: row.lane
    readonly property var step: controller.selectedOwner === row.owner.id ? controller.currentStep : null
    readonly property var feeders: row.depth || lane.kind === "source" ? [] : controller.lanes.filter(l => l.destinations?.some(d => d.laneId === lane.id))
    spacing: 4
    function accepts(source, after) {
        return controller.editable && !!source?.offer && !source.offer.reason && controller.matchingOffer(row, source.offer)?.after?.includes(after);
    }
    function offerAt(entry, pointer, x, y) {
        function inside(item) {
            const p = pointer.mapToItem(item, x, y);
            return p.x >= 0 && p.x <= item.width && p.y >= 0 && p.y <= item.height;
        }
        if (!row.steps.length && accepts(entry, null) && (inside(empty) || inside(strip)))
            return {
                owner: row.owner.id,
                after: null
            };
        if (inside(strip))
            for (let i = 0; i < items.count; ++i) {
                const card = items.itemAt(i);
                if (inside(card) && accepts(entry, card.modelData.id))
                    return {
                        owner: row.owner.id,
                        after: card.modelData.id
                    };
            }
        return null;
    }
    function revealStep(id,focusCard) {
        const index = row.steps.findIndex(s => s.id === id);
        if (index < 0) return;
        const x = (strip.compact ? index : row.columns[index]) * strip.pitch;
        const offset = Math.min(x, Math.max(strip.contentX, x + strip.cardWidth - strip.width));
        strip.contentX = Math.max(0, Math.min(offset, strip.contentWidth - strip.width));
        controller.scrollByLane = Object.assign({},controller.scrollByLane,{[lane.id]:strip.contentX});
        if (focusCard) items.itemAt(index)?.forceActiveFocus();
    }
    Label {
        visible: !!laneRow.sectionTitle
        text: laneRow.sectionTitle
        color: Theme.textStrong
        font.weight: Font.DemiBold
        font.pixelSize: Theme.fontTitle
    }
    Column {
        width: Math.max(0, laneRow.width - laneRow.leftPadding)
        LaneDestinations {
            id: destinations
            controller: laneRow.controller
            lane: laneRow.lane
        }
        Label {
            width: parent.width
            wrapMode: Text.Wrap
            visible: laneRow.controller.pending === laneRow.row.owner.id || laneRow.controller.refused === laneRow.row.owner.id
            text: laneRow.controller.message
            color: laneRow.controller.refused === laneRow.row.owner.id ? Theme.stateDangerText : Theme.focusRing
        }
        GridLayout {
            width: parent.width
            columns: width >= 420 ? 2 + Number(laneRow.controller.destinationsOpen) + Number(laneRow.controller.spectrumOpen === true) : 1
            columnSpacing: 6
            rowSpacing: 2
            Rectangle {
                id: header
                Layout.preferredWidth: Math.min(176, laneRow.width)
                Layout.fillWidth: parent.columns === 1
                Layout.fillHeight: true
                Layout.preferredHeight: headerContents.implicitHeight + 10
                color: Theme.bgSurface
                radius: Theme.radiusCard
                border.color: Theme.borderStrong
                Rectangle {
                    objectName: "lane-stripe-" + laneRow.row.owner.id
                    x: laneRow.row.depth * Theme.laneIndent
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.margins: 5
                    width: 3
                    radius: Theme.radiusTag
                    visible: !!laneRow.row.role || laneRow.lane.kind !== "source"
                    color: laneRow.row.role ? Theme[laneRow.row.role] : laneRow.lane.kind === "bus" ? Theme.catBusLine : Theme.catOutLine
                }
                Column {
                    id: headerContents
                    x: 8 + laneRow.row.depth * Theme.laneIndent
                    width: parent.width - x - 4
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Button {
                        objectName: "lane-select-" + laneRow.row.owner.id
                        width: parent.width
                        implicitHeight: 20
                        padding: 0
                        flat: true
                        text: laneRow.row.title
                        contentItem: Text {
                            text: parent.text
                            elide: Text.ElideRight
                            color: Theme.textStrong
                            font.weight: Font.DemiBold
                            font.pixelSize: Theme.fontSmall
                        }
                        onClicked: laneRow.controller.select(laneRow.row, null)
                    }
                    Label {
                        objectName: "lane-subtitle-" + laneRow.row.owner.id
                        width: parent.width
                        elide: Text.ElideRight
                        color: Theme.textMuted
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoSmall
                        text: laneRow.row.depth ? laneRow.row.caption :
                            laneRow.lane.kind === "bus" ? qsTr("Bus · %1 %2").arg(laneRow.feeders.length).arg(laneRow.feeders.length === 1 ? qsTr("couloir") : qsTr("couloirs")) :
                            laneRow.source?.inputs?.length ? qsTr("Entrées %1").arg(laneRow.source.inputs.map(p=>p.width===1 ? p.first : p.first+"–"+(p.first+p.width-1)).join(", ")) : qsTr("%1 canaux").arg(laneRow.lane.width ?? "—")
                        ToolTip.visible: subtitleHover.hovered
                        ToolTip.text: text
                        HoverHandler { id: subtitleHover }
                    }
                    Row {
                        width: parent.width
                        spacing: 4
                        Column {
                            id: meters
                            width: Math.max(26, parent.width - switches.width - 4)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 1
                            Repeater {
                                model: laneRow.measurement?.channels?.length || (laneRow.measurement ? 1 : laneRow.lane.width || 0)
                                delegate: Item {
                                    id: track
                                    required property int index
                                    readonly property var level: laneRow.measurement?.channels ? laneRow.measurement.channels[index] : laneRow.measurement
                                    width: meters.width
                                    height: 3
                                    Meter {
                                        objectName: "lane-meter-" + laneRow.row.owner.id + "-" + track.index
                                        width: track.height
                                        height: track.width
                                        anchors.centerIn: parent
                                        rotation: 90
                                        meterModel: ({levels:{source:track.level}})
                                        Accessible.name: qsTr("Canal %1").arg(track.index + 1)
                                    }
                                }
                            }
                            Label {
                                visible: !laneRow.measurement
                                text: qsTr("Non mesuré")
                                font.pixelSize: Theme.fontSmall
                                color: Theme.textSecondary
                            }
                        }
                        Row {
                            id: switches
                            spacing: 3
                            Toggle {
                                visible: laneRow.row.owner.canMute === true
                                width: 23
                                hint: qsTr("Muet")
                                label: qsTr("M")
                                Accessible.name: qsTr("Muet")
                                checked: laneRow.row.owner.mute === true
                                enabled: laneRow.controller.editable
                                onToggled: on => laneRow.controller.monitor(laneRow.row, {mute:on}, false)
                            }
                            Toggle {
                                visible: laneRow.row.owner.canSolo === true
                                width: 23
                                hint: qsTr("Solo")
                                label: qsTr("S")
                                Accessible.name: qsTr("Solo")
                                checked: laneRow.row.owner.solo === true
                                enabled: laneRow.controller.editable
                                onToggled: on => laneRow.controller.monitor(laneRow.row, {solo:on}, false)
                            }
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: 3
                        visible: laneRow.feeders.length > 0
                        Repeater {
                            model: laneRow.feeders
                            delegate: ActionButton {
                                required property var modelData
                                label: modelData.name
                                Accessible.name: qsTr("Depuis %1").arg(modelData.name)
                                flat: true
                                onClicked: laneRow.controller.revealLane(modelData.id)
                            }
                        }
                    }
                }
            }
            Flickable {
                id: strip
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.preferredHeight: Theme.laneCardHeight + 14
                readonly property bool compact: parent.columns === 1
                readonly property real cardWidth: Theme.laneCardWidth
                readonly property real pitch: cardWidth + Theme.laneCardGap
                readonly property var insertion: laneRow.controller.insertion?.owner === laneRow.row.owner.id ? laneRow.controller.insertion : null
                readonly property int insertionColumn: {
                    const index = laneRow.row.steps.findIndex(s => s.id === insertion?.after)
                    if (index < 0) return compact ? 0 : laneRow.row.firstColumn
                    return (compact ? index : laneRow.row.columns[index]) + 1
                }
                contentWidth: Math.max(width, Math.max(compact ? laneRow.row.steps.length : laneRow.row.totalColumns, insertion ? insertionColumn + 1 : 0) * pitch - Theme.laneCardGap)
                readonly property real sharedX: laneRow.controller.scrollByLane[laneRow.row.root.id] || 0
                onSharedXChanged: if (!moving && !compact) contentX = Math.min(sharedX, contentWidth - width)
                onContentXChanged: if (!compact && (moving || horizontalBar.pressed || gesture))
                    laneRow.controller.scrollByLane = Object.assign({}, laneRow.controller.scrollByLane, {[laneRow.row.root.id]:contentX})
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                ScrollBar.horizontal: ScrollBar { id: horizontalBar; policy: strip.contentWidth > strip.width ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
                property string anchorId: ""
                property var gesture: null
                property real pointerX: 0
                property real pointerY: 0

                function point(card, x, y) {
                    const p = card.mapToItem(strip, x, y);
                    pointerX = p.x;
                    pointerY = p.y;
                    locate();
                }
                function locate() {
                    anchorId = "";
                    if (!gesture || pointerX < 0 || pointerX > width || pointerY < 0 || pointerY > cards.height)
                        return;
                    const x = pointerX + contentX;
                    for (let i = 0; i < items.count; ++i) {
                        const card = items.itemAt(i);
                        if (card && x >= card.x && x < card.x + card.width + Theme.laneCardGap) {
                            if (gesture.anchors.includes(card.modelData.id))
                                anchorId = card.modelData.id;
                            break;
                        }
                    }
                }
                Timer {
                    interval: 35
                    repeat: true
                    running: !!strip.gesture && strip.pointerY >= 0 && strip.pointerY <= cards.height && strip.pointerX >= 0 && strip.pointerX <= strip.width && (strip.pointerX < 24 || strip.pointerX > strip.width - 24)
                    onTriggered: {
                        strip.contentX = Math.max(0, Math.min(strip.contentWidth - strip.width, strip.contentX + (strip.pointerX < 24 ? -12 : 12)));
                        strip.locate();
                    }
                }
                Shape {
                    width: strip.contentWidth
                    height: Theme.laneCardHeight
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        readonly property var reading: laneRow.measurement
                        strokeWidth: reading && reading.peakDb > -120 ? 3 : 1
                        strokeColor: laneRow.row.role ? Theme[laneRow.row.role] : strokeWidth === 3 ? Theme.sigAudio : Theme.borderStrong
                        strokeStyle: reading ? ShapePath.SolidLine : ShapePath.DashLine
                        startX: !strip.compact && laneRow.row.depth ? laneRow.row.firstColumn * strip.pitch - Theme.laneCardGap / 2 : 0
                        startY: Theme.laneCardHeight / 2
                        PathLine {
                            x: !strip.compact && laneRow.row.depth ? laneRow.row.joinColumn * strip.pitch - Theme.laneCardGap / 2 : strip.contentWidth
                            y: Theme.laneCardHeight / 2
                        }
                    }
                }
                // Étape contournée : le fil qui l'entoure passe en tirets `bypass` (maquette 02-couloirs).
                Repeater {
                    model: laneRow.row.steps.map((s, i) => s.bypass === true ? (strip.compact ? i : laneRow.row.columns[i]) : -1).filter(c => c >= 0)
                    delegate: Repeater {
                        id: bypassWire
                        required property int modelData
                        model: [bypassWire.modelData * strip.pitch - Theme.laneCardGap, (bypassWire.modelData + 1) * strip.pitch - Theme.laneCardGap]
                        delegate: Rectangle {
                            required property real modelData
                            x: modelData
                            y: Theme.laneCardHeight / 2 - height / 2
                            width: Theme.laneCardGap
                            height: Theme.space1
                            color: Theme.bgCanvas
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    strokeColor: Theme.bypass
                                    strokeWidth: 2
                                    strokeStyle: ShapePath.DashLine
                                    dashPattern: [2, 2]
                                    startX: 0
                                    startY: Theme.space1 / 2
                                    PathLine { x: Theme.laneCardGap; y: Theme.space1 / 2 }
                                }
                            }
                        }
                    }
                }
                Repeater {
                    model: strip.compact ? [] : laneRow.row.branches
                    delegate: Rectangle {
                        required property var modelData
                        x: modelData.first * strip.pitch - Theme.laneCardGap / 2
                        y: Theme.laneCardHeight / 2 - 2
                        width: (modelData.end - modelData.first) * strip.pitch
                        height: 4
                        color: Theme.bgCanvas
                        Repeater {
                            model: [0,parent.width]
                            delegate: Rectangle {
                                required property real modelData
                                x: modelData
                                width: 2
                                height: strip.height - Theme.laneCardHeight / 2
                                color: Theme.catBusLine
                            }
                        }
                    }
                }
                Repeater {
                    model: !strip.compact && laneRow.row.depth ? [laneRow.row.firstColumn, laneRow.row.joinColumn] : []
                    delegate: Rectangle {
                        required property int modelData
                        x: modelData * strip.pitch - Theme.laneCardGap / 2
                        width: 2
                        height: laneRow.row.lastBand ? Theme.laneCardHeight / 2 : strip.height
                        color: Theme[laneRow.row.role]
                    }
                }
                DropArea {
                    id: empty
                    objectName: "lane-empty-" + laneRow.row.owner.id
                    width: strip.width
                    height: strip.height
                    visible: laneRow.row.steps.length === 0
                    keys: ["lane-library"]
                    onEntered: drag => drag.accepted = laneRow.accepts(drag.source, null)
                    onDropped: drop => {
                        if (laneRow.accepts(drop.source, null)) {
                            drop.source.deposit(null, laneRow.row);
                            drop.acceptProposedAction();
                        }
                    }
                    Label {
                        x: strip.compact ? 0 : laneRow.row.firstColumn * strip.pitch
                        anchors.top: parent.top
                        text: qsTr("Aucune étape")
                        color: parent.containsDrag || laneRow.controller.dropHint?.owner === laneRow.row.owner.id ? Theme.accent : Theme.textSecondary
                    }
                }
                Item {
                    id: cards
                    width: strip.contentWidth
                    height: Theme.laneCardHeight
                    Repeater {
                        id: items
                        model: laneRow.row.steps
                        delegate: Button {
                            id: card
                            required property var modelData
                            required property int index
                            readonly property var lane: laneRow.row.lane
                            readonly property var anchorsAfter: laneRow.row.owner.moveTargets?.[modelData.id] || []
                            objectName: "lane-step-" + modelData.id
                            x: (strip.compact ? index : laneRow.row.columns[index]) * strip.pitch
                            width: strip.cardWidth
                            height: Theme.laneCardHeight
                            opacity: x + width > strip.contentX && x < strip.contentX + strip.width ? 1 : 0
                            padding: 0
                            text: laneRow.controller.title(lane, modelData)
                            readonly property bool chosen: laneRow.controller.selectedStep === modelData.id
                            readonly property bool requested: laneRow.controller.pending === modelData.id
                            readonly property bool refused: laneRow.controller.refused === modelData.id
                            readonly property bool mismatch: ["missing", "mismatch", "failed", "unavailable"].includes(modelData.status) || (!!modelData.requestedModel && modelData.loadedModel !== modelData.requestedModel)
                            readonly property bool bypassed: modelData.bypass === true
                            readonly property string kind: Presentation.badges[modelData.type] || "synth"
                            readonly property bool plugin: modelData.type === "vst3"
                            readonly property var reduction: laneRow.controller.reductions[modelData.id]
                            readonly property bool dynamicStep: ["compressor", "bandCompressor", "inputCompressor", "limiter", "clipper"].includes(modelData.stage) || plugin
                            readonly property string gainText: reduction ? Object.entries(reduction).sort((a, b) => Number(a[0]) - Number(b[0])).map(e => Theme.formatValue(e[1], "", 0.1)).join(" / ") + " dB" : qsTr("non mesurée")
                            // Message prioritaire du moteur (demande, refus, écart) ; sinon les deux réglages clés.
                            readonly property string alert: refused || requested ? laneRow.controller.message : mismatch ? modelData.reason || (modelData.status === "missing" ? qsTr("Module introuvable") : modelData.status === "failed" || modelData.status === "unavailable" ? qsTr("Module indisponible") : qsTr("Modèle non confirmé")) : ""
                            readonly property var rows: {
                                const result = laneRow.controller.keySettings(lane, modelData)
                                if (modelData.type === "splitter")
                                    result.push([qsTr("Bandes"), String(modelData.bands?.length ?? "—")], [qsTr("Coupures"), (modelData.bands || []).slice(0, -1).map(b => Theme.formatValue(b.toHz, "Hz", 1)).join(" · ") || "—"])
                                if (modelData.type === "selector")
                                    result.push([qsTr("Écoute"), modelData.selectedB ? qsTr("Point B") : qsTr("Point A")])
                                if (dynamicStep)
                                    result.splice(1, 1, [qsTr("Réduction"), gainText])
                                return result.slice(0, 2)
                            }
                            readonly property string stateText: alert || (bypassed ? qsTr("Inactif") : qsTr("Actif"))
                            readonly property bool sheetAvailable: laneRow.controller.settingsAvailable(laneRow.row, modelData)
                            function openSheet() {
                                choose();
                                if (sheetAvailable)
                                    laneRow.controller.stageSelected(lane, modelData);
                                else
                                    laneRow.controller.inspectorOpen = true;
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
                                spacing: 0
                                // Étape contournée : contenu atténué, fond opaque pour masquer le fil.
                                opacity: card.bypassed ? Theme.bypassedOpacity : 1
                                RowLayout {
                                    Layout.margins: Theme.space2
                                    Layout.leftMargin: Theme.space3
                                    Layout.rightMargin: Theme.space3
                                    spacing: Theme.space2
                                    GraphBadge {
                                        kind: card.kind
                                        size: Theme.graphBadgeSize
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
                                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
                                Column {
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
                                        model: card.alert ? [] : card.rows.length ? card.rows : [[qsTr("Réglages"), "—"]]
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
                                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
                                RowLayout {
                                    id: footer
                                    Layout.margins: Theme.space2
                                    spacing: Theme.space1
                                    Badge {
                                        objectName: "lane-state-" + card.modelData.id
                                        text: "● " + (card.bypassed ? qsTr("Inactif") : qsTr("Actif"))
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
                                        enabled: laneRow.controller.editable
                                        text: card.bypassed ? qsTr("Activer") : qsTr("Contourner")
                                        Accessible.name: (card.bypassed ? qsTr("Activer %1") : qsTr("Contourner %1")).arg(card.text)
                                        onClicked: laneRow.controller.edit(laneRow.row, card.modelData, {bypass: !card.bypassed}, false)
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
                            highlighted: laneRow.controller.pending === modelData.id || strip.gesture?.step === modelData.id
                            Accessible.description: anchorsAfter.length ? qsTr("Déplacer par glissement ou avec Alt et les flèches gauche et droite.") : ""
                            ToolTip.visible: hovered
                            // Le nom interne (SynthDef) n'apparaît que dans l'infobulle et la fiche DSP (audit G-05).
                            readonly property string synthDef: modelData.loadedModel || modelData.model || ""
                            ToolTip.text: Accessible.name + (synthDef ? "\n" + qsTr("SynthDef %1 · fiche DSP").arg(synthDef) : "") + (Accessible.description ? "\n" + Accessible.description : "")
                            function choose() {
                                laneRow.controller.select(laneRow.row, modelData);
                            }
                            // Audit V-08 : l'inspecteur, replié par défaut, s'ouvre au clic sur une carte.
                            function pick() {
                                choose();
                                laneRow.controller.inspectorOpen = true;
                            }
                            onClicked: pick()
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: card.openSheet()
                            }
                            onDoubleClicked: if (laneRow.controller.settingsAvailable(laneRow.row, modelData))
                                laneRow.controller.stageSelected(lane, modelData)
                            DropArea {
                                anchors.fill: parent
                                keys: ["lane-library"]
                                onEntered: drag => drag.accepted = laneRow.accepts(drag.source, card.modelData.id)
                                onDropped: drop => {
                                    if (!laneRow.accepts(drop.source, card.modelData.id))
                                        return;
                                    drop.source.deposit(card.modelData.id, laneRow.row);
                                    drop.acceptProposedAction();
                                }
                                Rectangle {
                                    anchors.right: parent.right
                                    height: parent.height
                                    width: 3
                                    color: Theme.accent
                                    visible: parent.containsDrag
                                }
                            }
                            Keys.onPressed: event => {
                                if (event.modifiers === Qt.NoModifier && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) {
                                    choose();
                                    laneRow.controller.advance(event.key === Qt.Key_Left ? -1 : 1,true);
                                    event.accepted = true;
                                    return;
                                }
                                if (!laneRow.controller.editable || !(event.modifiers & Qt.AltModifier))
                                    return;
                                const target = event.key === Qt.Key_Left ? index - 2 : event.key === Qt.Key_Right ? index + 1 : -1;
                                const after = laneRow.row.steps[target]?.id;
                                if (after && anchorsAfter.includes(after)) {
                                    event.accepted = true;
                                    laneRow.controller.move(lane, modelData, after, false);
                                }
                            }
                            Rectangle {
                                anchors.right: parent.right
                                height: parent.height
                                width: 3
                                color: Theme.accent
                                visible: strip.anchorId === card.modelData.id || laneRow.controller.dropHint?.after === card.modelData.id
                            }
                            MouseArea {
                                anchors.fill: parent
                                anchors.bottomMargin: card.height - footer.y + Theme.space2
                                enabled: laneRow.controller.editable && card.anchorsAfter.length > 0
                                preventStealing: true
                                property real startX
                                property real startY
                                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                onPressed: mouse => {
                                    startX = mouse.x;
                                    startY = mouse.y;
                                    card.forceActiveFocus();
                                }
                                onPositionChanged: mouse => {
                                    if (!pressed)
                                        return;
                                    if (!strip.gesture && Math.hypot(mouse.x - startX, mouse.y - startY) >= Qt.styleHints.startDragDistance)
                                        strip.gesture = {
                                            step: card.modelData.id,
                                            anchors: card.anchorsAfter.filter(id => id !== laneRow.row.steps[card.index - 1]?.id)
                                        };
                                    if (strip.gesture)
                                        strip.point(card, mouse.x, mouse.y);
                                }
                                onReleased: mouse => {
                                    if (strip.gesture) {
                                        strip.point(card, mouse.x, mouse.y);
                                        const after = strip.anchorId;
                                        strip.gesture = null;
                                        strip.anchorId = "";
                                        if (after)
                                            laneRow.controller.move(card.lane, card.modelData, after, false);
                                    } else if (containsMouse)
                                        card.pick();
                                }
                                onDoubleClicked: if (laneRow.controller.settingsAvailable(laneRow.row, card.modelData))
                                    laneRow.controller.stageSelected(card.lane, card.modelData)
                                onCanceled: {
                                    strip.gesture = null;
                                    strip.anchorId = "";
                                }
                            }
                        }
                    }
                }
                Shape {
                    objectName: "lane-insertion-" + laneRow.row.owner.id
                    visible: !!strip.insertion
                    x: strip.insertionColumn * strip.pitch
                    width: strip.cardWidth
                    height: Theme.laneCardHeight
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        readonly property bool refused: laneRow.controller.refused === laneRow.row.owner.id
                        strokeColor: refused ? Theme.mute : Theme.accent
                        strokeWidth: 2
                        strokeStyle: refused ? ShapePath.SolidLine : ShapePath.DashLine
                        fillColor: Theme.bgRaised
                        PathRectangle { x:1; y:1; width:strip.cardWidth-2; height:Theme.laneCardHeight-2; radius:Theme.radiusCard }
                    }
                    Label {
                        anchors.fill: parent
                        anchors.margins: 6
                        text: (strip.insertion?.label || "") + "\n" + laneRow.controller.message
                        wrapMode: Text.Wrap
                        elide: Text.ElideRight
                        font.pixelSize: Theme.fontCaption
                        color: Theme.textPrimary
                    }
                }
            }

            LaneSpectrum {
                objectName: "lane-spectrum-" + laneRow.row.owner.id
                visible: laneRow.controller.spectrumOpen === true && parent.columns > 1
                Layout.preferredWidth: Theme.laneSpectrumWidth
                Layout.preferredHeight: Theme.laneCardHeight
                Layout.alignment: Qt.AlignTop
                bands: laneRow.controller.spectra?.[laneRow.row.owner.id] || []
                bandsHz: laneRow.controller.spectrumBandsHz || []
                range: laneRow.row.range
                barColor: laneRow.row.role ? Theme[laneRow.row.role] : Theme.accent
                muted: laneRow.row.owner.mute === true
            }

            Rectangle {
                id: destPanel
                visible: laneRow.controller.destinationsOpen && (!laneRow.row.depth || parent.columns > 1)
                color: Theme.bgCanvas
                z: 1
                Layout.preferredWidth: Math.min(laneRow.width, 96)
                Layout.preferredHeight: laneRow.row.depth ? 0 : destColumn.implicitHeight
                Layout.fillHeight: true
                Column {
                    id: destColumn
                    visible: !laneRow.row.depth
                    width: parent.width
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Repeater {
                        model: (laneRow.lane.destinations || []).slice(0, 2)
                        delegate: Button {
                            required property var modelData
                            required property int index
                            width: destColumn.width
                            id: pill
                            readonly property bool busTarget: laneRow.controller.lanes.find(l => l.id === modelData.laneId)?.kind === "bus"
                            padding: 4
                            implicitHeight: 24
                            flat: true
                            background: Rectangle {
                                Rectangle {
                                    visible: pill.busTarget && !strip.compact
                                    width: 6
                                    height: 2
                                    x: -width
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Theme.catBusLine
                                }
                                radius: height / 2
                                color: parent.busTarget ? Theme.catBusBg : Theme.catOutBg
                                border.color: parent.busTarget ? Theme.catBusLine : Theme.catOutLine
                            }
                            readonly property var reading: laneRow.controller.readings[laneRow.lane.destinationMeters?.[index]?.target + "/-1"]
                            // Audit V-12 : pastille en lecture seule ; une destination muette est barrée, pas colorée en rouge.
                            Accessible.name: Presentation.destinationName(modelData, laneRow.controller.lanes) + (modelData.mute ? qsTr(" · Muet") : "")
                            contentItem: Text {
                                text: Presentation.destinationName(pill.modelData, laneRow.controller.lanes)
                                elide: Text.ElideRight
                                color: pill.modelData.mute ? Theme.textMuted : Theme.textPrimary
                                font.strikeout: pill.modelData.mute === true
                                font.pixelSize: Theme.fontSmall
                            }
                            ToolTip.visible: hovered
                            ToolTip.text: reading ? reading.peakDb.toFixed(1) + " dBFS" : qsTr("Non mesuré")
                            onClicked: if (modelData.kind === "lane")
                                laneRow.controller.revealLane(modelData.laneId)
                        }
                    }
                    ActionButton {
                        visible: !!laneRow.lane.destinationTargets?.length
                        width: parent.width
                        objectName: "lane-destinations-" + laneRow.lane.id
                        label: laneRow.lane.destinations?.length > 2 ? "+" + (laneRow.lane.destinations.length - 2) : qsTr("Destinations…")
                        onClicked: destinations.open()
                    }
                    ActionButton {
                        objectName: "lane-copy-master-" + laneRow.lane.id
                        visible: laneRow.lane.kind === "output" && laneRow.lane.outputId === "cue"
                        enabled: laneRow.controller.editable && !!laneRow.controller.resources?.output
                        width: parent.width
                        label: qsTr("Copier Master")
                        Accessible.description: qsTr("Copier les réglages de Master vers Cue")
                        ToolTip.visible: hovered
                        ToolTip.text: Accessible.description
                        onClicked: laneRow.controller.resources.output(laneRow.lane.outputId).copyMasterToCue()
                    }
                    ConfirmButton {
                        visible: laneRow.lane.kind === "bus"
                        text: qsTr("Retirer")
                        enabled: laneRow.controller.editable && laneRow.lane.canRemove === true
                        HoverHandler {
                            id: removeHover
                        }
                        ToolTip.visible: removeHover.hovered && !!laneRow.lane.removeReason
                        ToolTip.text: laneRow.lane.removeReason || ""
                        onConfirmed: laneRow.controller.mutate(laneRow.row, laneRow.lane.id, qsTr("Retrait demandé…"), done => laneRow.controller.resources.removeBus(laneRow.lane.id, laneRow.lane.revision, laneRow.controller, done), "removedBus", false)
                    }
                }
            }
        }
    }
}
