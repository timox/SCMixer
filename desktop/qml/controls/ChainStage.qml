import SCMixer.Style as Styled
import QtQuick
import "../graphs"
import QtQuick.Controls
import SCMixer.Theme
import "Contract.js" as Contract

Rectangle {
    id: block
    required property var stage
    property bool current: false
    property bool bypassable: false
    property var summary: null
    property real gain: NaN
    readonly property var mismatchStage: [stage,...(stage.members || [])].find(s => s.requestedModel && s.inserted !== false && s.loadedModel !== s.requestedModel)
    readonly property bool mismatch: !!mismatchStage
    signal picked()
    signal selectOffset(int offset)
    signal bypassToggled(bool on)
    objectName: "block-" + block.stage.stage
    activeFocusOnTab: true
    Accessible.role: Accessible.PageTab
    Accessible.name: [...new Set([block.stage.label, Contract.activationLabel(block.stage.enabled, block.stage.inserted), status.text].filter(Boolean))].join(", ")
    Accessible.selected: block.current
    Accessible.onPressAction: block.picked()
    Keys.onReturnPressed: block.picked()
    Keys.onSpacePressed: block.picked()
    Keys.onRightPressed: selectOffset(1)
    Keys.onLeftPressed: selectOffset(-1)
    width: Math.max(104, caption.implicitWidth + 30, status.implicitWidth + 30)
    height: Theme.chainStageHeight + (summary !== null ? 40 : Theme.density === "compact" ? 0 : Theme.graphSectionGap)
    radius: summary !== null ? Theme.radiusCard : Theme.radiusCard
    color: block.current ? Theme.bgRaised : block.summary !== null ? Theme.bgPanel : Theme.bgSurface
    border.color: activeFocus ? Theme.focusRing : block.current ? Theme.accent : Theme.borderStrong
    border.width: activeFocus || block.current ? 2 : 1
    Rectangle {
        objectName: "led"
        x: 8; y: block.summary !== null ? parent.height - 16 : 9
        width: 9; height: 9; radius: width / 2
        color: block.stage.enabled ? Theme.ok : "transparent"
        border.color: block.stage.enabled ? Theme.ok : Theme.textSecondary
        border.width: 1.5
    }
    Text {
        id: caption
        x: block.summary !== null ? 8 : 22; y: 5; width: Math.max(0, parent.width - x - 5); elide: Text.ElideRight
        text: block.stage.label
        color: Theme.textPrimary
        font.pixelSize: Theme.fontNormal
        font.weight: block.current ? Font.DemiBold : Font.Normal
    }
    Text {
        id: status
        x: 6; y: 23; width: Math.max(0, parent.width - 12); elide: Text.ElideRight
        text: block.mismatch ? (block.mismatchStage.loadedModel || "…") + " ≠ " + block.mismatchStage.requestedModel
              : block.stage.members?.length ? block.stage.members.map(s => s.label).join(" · ")
              : block.summary ?? (block.stage.variantName || block.stage.loadedModel || Contract.activationLabel(block.stage.enabled, block.stage.inserted))
        color: block.mismatch ? Theme.warn : Theme.textSecondary
        font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
    }
    Text {
        visible: block.summary !== null
        x: 22; y: parent.height - height - 4
        text: Contract.activationLabel(block.stage.enabled, block.stage.inserted)
        color: Theme.textSecondary
        font.pixelSize: Theme.fontCaption
    }
    Rectangle {
        objectName: "mismatch"
        visible: block.mismatch
        anchors.right: parent.right; anchors.top: parent.top
        anchors.margins: 5
        width: 8; height: 8; radius: Theme.radiusTag
        color: Theme.warn
    }
    HoverHandler { id: hover }
    Styled.ToolTip.visible: block.mismatch && hover.hovered
    Styled.ToolTip.text: block.mismatchStage?.loadedModel
                  ? qsTr("Modèle demandé %1, modèle chargé %2").arg(block.mismatchStage.requestedModel).arg(block.mismatchStage.loadedModel)
                  : qsTr("Chargement de %1 non confirmé").arg(block.mismatchStage?.requestedModel || "")
    MouseArea { anchors.fill: parent; onClicked: { block.forceActiveFocus(Qt.MouseFocusReason); block.picked() } }
    property var processingTarget: null
    property var curveSettings: null
    StageResponse {
        id: thumbnail
        target: block.processingTarget
        stage: block.stage.stage
        settings: block.curveSettings
        count: 40
        active: !!settings && block.visible
    }
    ThemeCanvas {
        x: 6; anchors.bottom: parent.bottom; anchors.bottomMargin: block.summary !== null ? 25 : 5
        width: Math.max(0, Math.min(block.summary !== null ? 60 : Theme.stageThumbnailWidth, parent.width - 16 - (block.bypassable ? 22 : 0)))
        height: block.summary !== null ? 28 : Theme.stageThumbnailHeight
        readonly property var points: thumbnail.rows
        property real mixGain: block.gain
        onMixGainChanged: requestPaint()
        onPointsChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.reset()
            ctx.lineWidth = 1.5
            ctx.strokeStyle = Theme.accent
            ctx.beginPath()
            if (Number.isFinite(mixGain)) {
                const y = mixGain > 0 ? height/2 : height-1
                ctx.moveTo(0,y)
                ctx.lineTo(width,y)
                ctx.stroke()
                return
            }
            let started = false
            const sample = points[0] || {}
            const key = ["db","sum","outDb","out","hpDb","lpDb"].find(k => Number.isFinite(sample[k]))
            if (!key) return
            const values = points.map(point => point[key]).filter(Number.isFinite)
            const bottom = Math.min(0,...values), top = Math.max(0,...values)
            for (let i = 0; i < points.length; ++i) {
                const db = points[i][key]
                if (!Number.isFinite(db)) { started = false; continue }
                const x = i * width / (points.length - 1)
                const y = top === bottom ? height/2 : 1 + (height-2)*(top-db)/(top-bottom)
                if (started) ctx.lineTo(x,y)
                else ctx.moveTo(x,y)
                started = true
            }
            ctx.stroke()
        }
    }
    AbstractButton {
        id: bypass
        objectName: "bypass-" + block.stage.stage
        visible: block.bypassable
        anchors.right: parent.right; anchors.bottom: parent.bottom
        anchors.margins: 4; width: 30; height: 22
        Accessible.role: Accessible.Switch ?? Accessible.CheckBox
        Accessible.name: qsTr("Activer %1").arg(block.stage.label)
        Accessible.checkable: true
        Accessible.checked: block.stage.enabled
        onClicked: block.bypassToggled(block.stage.enabled)
        background: Rectangle {
            anchors.centerIn: parent; width: 24; height: 12; radius: height/2
            color: block.stage.enabled ? Theme.ok : Theme.borderStrong
            border.color: bypass.visualFocus ? Theme.focusRing : Theme.controlBorder
            Rectangle {
                x: block.stage.enabled ? parent.width - width - 2 : 2
                anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: height / 2
                color: block.stage.enabled ? Theme.onAccent : Theme.textSecondary
            }
        }
    }
}
