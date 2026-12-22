import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"
import "DspDictionary.js" as Dictionary

Item {
    id: page
    objectName: "dictionary-workspace"
    property var parameters: ({})
    property var dspLibrary: null
    property var store: null
    property var startEngineAction: null
    property string selectedKey: ""
    property var requested: null
    property var toggledSections: []
    readonly property bool wideContext: width >= Theme.dictionaryStageWidth + Theme.sidePanelWidth + Theme.dictionaryContextWidth
    readonly property bool wideStages: width >= Theme.dictionaryStageWidth + Theme.sidePanelWidth
    property bool stagesExpanded: true
    property bool contextExpanded: true
    property string compactPanel: ""
    readonly property bool stagesVisible: wideStages ? stagesExpanded && (wideContext || !contextVisible) : compactPanel === "stages"
    readonly property bool contextAvailable: !!body.item && [0, 1, 3, 4].includes(body.item.activeSection)
    readonly property bool contextVisible: contextAvailable && (wideContext ? contextExpanded : compactPanel === "context")
    onWideContextChanged: compactPanel = ""
    onWideStagesChanged: compactPanel = ""
    // Les ressources suivent aussi les publications et retraits depuis une autre fiche.
    property var catalogs: []
    function loadCatalogs() {
        if (!visible || !dspLibrary?.variants || catalogs.length) return
        const stages = [["source","hp"], ["source","lp"], ["output","compressor"], ["output","limiter"]]
        catalogs = stages.map(([scope,stage]) => dspLibrary.variants(scope, stage, page))
        for (const catalog of catalogs) if (catalog.connected) catalog.refresh()
    }
    Component.onCompleted: loadCatalogs()
    onVisibleChanged: loadCatalogs()
    onDspLibraryChanged: { catalogs = []; loadCatalogs() }
    Instantiator {
        model: page.catalogs
        delegate: Connections {
            required property var modelData
            target: modelData
            function onConnectedChanged() { if (target.connected) target.refresh() }
        }
    }
    readonly property var published: catalogs.reduce((all,c) => all.concat(c.entries || []), [])
    readonly property var rows: Dictionary.rows(parameters || {}, filter.text, published)
    readonly property var currentRow: rows.find(row => row.key === selectedKey) || rows[0] || null
    readonly property var descriptor: requested?.descriptors || currentRow?.descriptor || {}
    readonly property var models: descriptor.synthDefs || []
    function sectionOpen(name) {
        const scope = parameters.sections?.find(section => section.label === name)?.scope
        const initiallyOpen = scope !== "bench" && scope !== "synthdef"
        return filter.text.length > 0 || initiallyOpen !== toggledSections.includes(name)
    }
    function toggleSection(name) {
        toggledSections = toggledSections.includes(name) ? toggledSections.filter(section => section !== name)
                                                          : toggledSections.concat([name])
    }
    onSelectedKeyChanged: if (currentRow && !sectionOpen(currentRow.section)) toggleSection(currentRow.section)

    function openStage(payload) {
        filter.clear()
        const ref = payload.stageRef || {}
        const matches = rows.filter(row => row.scope === ref.scope && row.stage === ref.stage)
        const match = rows.find(row => row.descriptor.personalId && row.descriptor.personalId === payload.appliedVariant?.id)
            || rows.find(row => row.descriptor.implementation?.id === ref.model && row.scope === "lane")
            || matches.find(row => !row.descriptor.personalId)
            || rows.find(row => row.descriptor.implementation?.synthDef === ref.def)
        selectedKey = match?.key || ""
        requested = payload
        compactPanel = ""
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Theme.space5
        spacing: Theme.space5
        RowLayout {
            Layout.fillWidth: true
            DisclosureButton {
                id: stagesToggle
                objectName: "dictionary-toggle-stages"
                label: page.stagesVisible ? qsTr("Replier les étages") : qsTr("Afficher les étages")
                panelOpen: page.stagesVisible
                onClicked: {
                    if (page.wideStages) {
                        const opening = !page.stagesVisible
                        page.compactPanel = ""
                        page.stagesExpanded = opening
                    }
                    else page.compactPanel = page.stagesVisible ? "" : "stages"
                }
            }
            Item { Layout.fillWidth: true }
            DisclosureButton {
                objectName: "dictionary-toggle-context"
                visible: page.contextAvailable
                label: page.contextVisible ? qsTr("Replier le contexte") : qsTr("Afficher le contexte")
                panelOpen: page.contextVisible
                onClicked: {
                    if (page.wideContext) page.contextExpanded = !page.contextExpanded
                    else page.compactPanel = page.contextVisible ? "" : "context"
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Theme.space5
            Pane {
                visible: page.stagesVisible
                padding: Theme.graphFramePadding
                background: Rectangle { color: Theme.bgPanel; border.color: Theme.borderStrong; radius: Theme.radiusControl }
                Layout.fillWidth: !page.wideStages
                Layout.preferredWidth: Math.min(page.width * 0.4, Theme.dictionaryStageWidth)
                Layout.maximumWidth: page.wideStages ? Theme.dictionaryStageWidth : Infinity
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                contentItem: ColumnLayout {
                    Label {
                        text: qsTr("Étages DSP · %1").arg(page.rows.length)
                        font.pixelSize: Theme.fontPanelTitle
                        font.weight: Font.DemiBold
                        color: Theme.textStrong
                    }
                    Styled.TextField {
                        id: filter
                        objectName: "dictionary-search"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Étage, réglage ou fonction SC")
                        Accessible.name: placeholderText
                        onTextEdited: page.requested = null
                    }
                    Label {
                        visible: !page.rows.length
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        color: Theme.textSecondary
                        text: page.parameters?.sections?.length ? qsTr("Aucun étage pour ce filtre.")
                                                                : qsTr("Les sections du dictionnaire sont indisponibles.")
                    }
                    ListView {
                        id: stages
                        objectName: "dictionary-stages"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: page.rows
                        section.property: "section"
                        section.delegate: SectionButton {
                            required property string section
                            height: Theme.listGroupHeight
                            width: stages.width
                            title: section
                            expanded: page.sectionOpen(section)
                            onClicked: if (!filter.text.length) page.toggleSection(section)
                        }
                        delegate: ItemDelegate {
                            required property var modelData
                            width: stages.width
                            visible: page.sectionOpen(modelData.section)
                            height: visible ? Theme.listGroupHeight : 0
                            highlighted: modelData.key === page.currentRow?.key && (!page.requested || page.selectedKey === modelData.key)
                            background: Rectangle {
                                color: parent.highlighted ? Theme.bgRaised : "transparent"
                                border.color: parent.highlighted || parent.visualFocus ? Theme.accent : "transparent"
                                radius: Theme.radiusSmall
                            }
                            Accessible.name: modelData.descriptor.label
                            contentItem: RowLayout {
                                Label { Layout.fillWidth: true; text: modelData.descriptor.label; elide: Text.ElideRight }
                                Label { Layout.maximumWidth: stages.width / 2; text: modelData.descriptor.personalId ? qsTr("Personnel") : modelData.stage; font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal; color: Theme.textSecondary; elide: Text.ElideRight }
                            }
                            onClicked: {
                                page.requested = null
                                page.selectedKey = modelData.key
                                if (!page.wideStages) {
                                    page.compactPanel = ""
                                    stagesToggle.forceActiveFocus()
                                }
                            }
                        }
                    }
                }
            }
            Pane {
                visible: (page.wideStages || !page.stagesVisible) && (page.wideContext || !page.contextVisible)
                padding: Theme.graphFramePadding
                background: Rectangle { color: Theme.bgSurface; border.color: Theme.borderStrong; radius: Theme.radiusControl }
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Layout.fillHeight: true
                contentItem: ColumnLayout {
                    GridLayout {
                        id: headingRow
                        Layout.fillWidth: true
                        columns: width < Theme.sidePanelWidth ? 2 : 3
                        Item {
                            id: stageHeading
                            Layout.columnSpan: headingRow.columns === 2 ? 2 : 1
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            implicitHeight: Math.max(stageTitle.implicitHeight, stageKey.implicitHeight)
                            Label {
                                id: stageTitle
                                objectName: "dictionary-stage-title"
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, Math.max(0, parent.width - stageKey.width - Theme.space5))
                                text: page.descriptor.label || qsTr("Aucun étage")
                                color: Theme.textStrong
                                font.pixelSize: Theme.fontPanelTitle
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Label {
                                id: stageKey
                                anchors.left: stageTitle.right
                                anchors.leftMargin: Theme.space5
                                anchors.baseline: stageTitle.baseline
                                width: Math.min(implicitWidth, parent.width / 3)
                                text: body.item?.sheet.stage === stageTitle.text ? "" : body.item?.sheet.stage || ""
                                color: Theme.textSecondary
                                font.family: Theme.fontMono
                                font.pixelSize: Theme.fontMonoNormal
                                elide: Text.ElideRight
                            }
                        }
                        Styled.ComboBox {
                            id: modelChoice
                            visible: !page.requested && count > 1
                            model: page.models
                            textRole: "id"
                            valueRole: "id"
                        }
                        ActionButton {
                            label: qsTr("Détacher ↗")
                            enabled: !!body.item
                            onClicked: {
                                const current = body.item.sheet
                                detachedContext.descriptors = current.descriptors
                                detachedContext.value = current.value
                                detachedContext.context = current.context
                                detachedContext.dspTarget = current.dspTarget
                                detachedContext.stage = current.stage
                                detachedContext.docs = current.docs
                                detachedContext.appliedVariant = current.appliedVariant
                                detachedContext.notesLocation = current.notesLocation
                                detachedContext.graphName = current.graphName
                                detached.show()
                                detached.requestActivate()
                            }
                        }
                    }
                    Label {
                        Layout.fillWidth: true
                        objectName: "dictionary-stage-breadcrumb"
                        textFormat: Text.PlainText
                        text: [body.item?.sheet.implementation?.summary?.split(". ")[0],
                               page.currentRow?.section, body.item?.sheet.targetLabel,
                               body.item?.sheet.graphName || body.item?.sheet.implementation?.synthDef || body.item?.sheet.implementation?.def]
                            .filter(value => value && value !== stageTitle.text && value !== stageKey.text).join(" · ")
                        color: Theme.textSecondary
                        elide: Text.ElideRight
                    }
                    Loader {
                        id: body
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        active: page.visible && !!(page.requested || page.currentRow)
                        sourceComponent: DspSheetView {
                            id: embedded
                            embedded: true
                            store: page.store
                            startEngineAction: page.startEngineAction
                            objectName: "dictionary-sheet"
                            dspLibrary: page.dspLibrary
                            descriptors: page.descriptor
                            highlightedField: page.requested?.highlightedField || ""
                            stage: page.requested?.stageRef?.stage || page.currentRow?.stage || ""
                            value: page.requested?.value || ({model: modelChoice.currentValue})
                            context: page.requested?.context || ({})
                            docs: page.requested?.docs || []
                            dspTarget: page.requested?.dspTarget || ({scope: page.currentRow?.scope || "", targetId: ""})
                            appliedVariant: page.requested?.appliedVariant || null
                            openOnGraph: page.requested?.openOnGraph || false
                            Binding { target: embedded; property: "sheet"; when: !!page.requested?.sheet; value: page.requested?.sheet }
                        }
                    }
                }
            }
            Loader {
                objectName: "dictionary-context"
                active: page.contextVisible
                visible: active
                Layout.fillWidth: !page.wideContext
                Layout.preferredWidth: Theme.dictionaryContextWidth
                Layout.fillHeight: true
                sourceComponent: DspStageSidebar {
                    sheet: body.item.sheet
                    sharedRegion: Dictionary.sharedExcerpt(Dictionary.rows(page.parameters || {}, ""), page.currentRow, sheet.implementation)
                    onShowCode: { page.compactPanel = ""; body.item.showCode() }
                    onCreateVariant: { page.compactPanel = ""; body.item.createVariant() }
                }
            }
        }
    }
    DspSheetContext { id: detachedContext; dspLibrary: page.dspLibrary }
    DspSheetWindow { id: detached; sheet: detachedContext; store: page.store; startEngineAction: page.startEngineAction }
}
