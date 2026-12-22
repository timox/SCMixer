import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic as Basic
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
ColumnLayout {
    id: page
    DspSheetContext { id: own }
    property var sheet: own
    property var store: null
    property var startEngineAction: null
    property alias dspLibrary: own.dspLibrary
    property alias descriptors: own.descriptors
    property alias value: own.value
    property alias context: own.context
    property alias docs: own.docs
    property alias openOnGraph: own.openOnGraph
    property alias graphName: own.graphName
    property alias appliedVariant: own.appliedVariant
    property alias dspTarget: own.dspTarget
    property alias stage: own.stage
    property alias highlightedField: own.hoveredControl
    property alias notesLocation: own.notesLocation
    readonly property int activeSection: sections.currentIndex
    property bool embedded: false
    function showCode() { sections.currentIndex = 1 }
    // Onglets Fiche DSP et Variantes de la page d'étape (lot 5).
    function showParameters() { sections.currentIndex = 0 }
    function showVariants() { sections.currentIndex = 2 }
    function createVariant() {
        saveDraft()
        variantEditor.active = false
        loadVariants(true)
        sections.currentIndex = 2
    }
    spacing: Theme.space5
    readonly property string stageIdentity: JSON.stringify(sheet?.stageRef || {})
    function saveDraft() { if (variantEditor?.item) variantEditor.item.keepDraft() }
    function selectStage() {
        saveDraft()
        if (codeTab) codeTab.selectedRange = null
        variantEditor.active = false
        sections.currentIndex = sheet?.copyRequested && sheet.hasVariants ? 2 : sheet?.openOnGraph && sheet.graphName ? 5 : 0
        if (sections.currentIndex === 2) loadVariants()
    }
    function loadVariants(copyRequested = false) {
        if (!sheet?.hasVariants || variantEditor.active) return
        const current = sheet
        variantEditor.setSource("DspVariantsTab.qml", {
            drafts: current.variantDrafts, copyOnOpen: copyRequested || current.copyRequested, library: current.dspLibrary,
            descriptors: Qt.binding(() => current.descriptors),
            scope: current.descriptors.effect ? "source" : current.stageRef.scope,
            originLabel: current.targetLabel, store: Qt.binding(() => current.descriptors.effect ? null : page.store),
            originTarget: current.descriptors.effect ? "" : current.stageRef.target,
            stage: current.descriptors.effect ? "lp" : current.stageRef.stage.split("/").join("."),
            modelId: current.stageRef.model, originSnapshot: Qt.binding(() => current.appliedVariant)
        })
        variantEditor.active = true
    }
    onStageIdentityChanged: if (variantEditor) selectStage()
    onSheetChanged: if (variantEditor) selectStage()
    Component.onCompleted: selectStage()
    Component.onDestruction: saveDraft()
    Text {
        visible: !page.embedded
        Layout.fillWidth: true
        text: {
            var info = page.sheet.implementation || {};
            var name = info.name || info.ugen || "";
            var def = page.sheet.graphName || info.synthDef || info.def || "";
            return name + "  ·  " + def;
        }
        font.weight: Font.Medium
        font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
        color: Theme.accent
        wrapMode: Text.Wrap
    }
    component SectionTab: Basic.TabButton {
        id: tab
        property int badge: 0
        width: implicitWidth
        leftPadding: Theme.graphSectionGap
        rightPadding: Theme.graphSectionGap
        topPadding: Theme.graphControlGap
        bottomPadding: Theme.graphControlGap
        enabled: visible
        Accessible.name: badge ? qsTr("%1, %2").arg(text).arg(badge) : text
        contentItem: Row {
            spacing: Theme.graphControlGap
            Text {
                id: title
                anchors.verticalCenter: parent.verticalCenter
                text: tab.text
                font.pixelSize: Theme.fontNormal
                font.weight: tab.checked ? Font.DemiBold : Font.Normal
                color: tab.checked || tab.hovered ? Theme.textPrimary : Theme.textSecondary
            }
            Rectangle {
                visible: tab.badge > 0
                anchors.verticalCenter: parent.verticalCenter
                width: badgeLabel.implicitWidth + Theme.graphSectionGap
                height: badgeLabel.implicitHeight
                radius: height / 2
                color: Theme.bgRaised
                Text { id: badgeLabel; anchors.centerIn: parent; text: tab.badge; color: Theme.textPrimary; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall }
            }
        }
        background: Rectangle {
            color: "transparent"
            border.width: tab.visualFocus ? Theme.radiusHair : 0
            border.color: Theme.focusRing
            Rectangle {
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.leftMargin: tab.leftPadding
                width: tab.availableWidth
                height: Theme.markerWidth
                visible: tab.checked
                color: Theme.accent
            }
        }
    }
    Basic.TabBar {
        id: sections
        implicitWidth: 0
        spacing: 0
        clip: true
        Layout.fillWidth: true
        background: Item {
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.radiusHair; color: Theme.borderStrong }
        }
        onCurrentIndexChanged: if (currentIndex === 2) page.loadVariants()
        SectionTab { objectName: "dsp-parameters-tab"; text: qsTr("Réglages et fonctions") }
        SectionTab { objectName: "dsp-code-tab"; text: qsTr("Code"); enabled: !!page.sheet.implementation?.code }
        SectionTab {
            objectName: "dsp-variants-tab"
            visible: page.sheet.hasVariants
            width: visible ? implicitWidth : 0
            text: qsTr("Variantes")
            badge: variantEditor.item?.variants?.filter(v => !v.native).length || 0
        }
        SectionTab { objectName: "dsp-notes-tab"; text: qsTr("Notes"); badge: notes.hasNote ? 1 : 0 }
        SectionTab { objectName: "dsp-help-tab"; text: qsTr("Aide"); enabled: page.sheet.localDocs.length > 0 }
        SectionTab { objectName: "dsp-graph-tab"; text: qsTr("Graphe"); enabled: !!page.sheet.dspLibrary && !!page.sheet.graphName }
    }
    StackLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        currentIndex: sections.currentIndex
        DspParamsTab { sheet: page.sheet }
        DspCodeTab { id: codeTab; sheet: page.sheet; onCreateVariant: page.createVariant() }
        Loader {
            id: variantEditor
            active: false
        }
        DspNotesTab { id: notes; sheet: page.sheet }
        DspHelpTab { id: helpTab; sheet: page.sheet }
        Loader {
            active: sections.currentIndex === 5
            sourceComponent: DspGraphTab {
                sheet: page.sheet
                startAction: page.startEngineAction
                engineStatus: page.store?.engine?.status || ""
                onCodeRequested: location => { page.showCode(); codeTab.showRange(location) }
                onHelpRequested: name => { sections.currentIndex = 4; helpTab.loadClass(name) }
            }
        }
    }
}
