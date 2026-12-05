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
    readonly property var rows: Dictionary.rows(parameters || {}, filter.text)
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
        const match = matches[0] || rows.find(row => row.descriptor.implementation?.synthDef === ref.def)
        selectedKey = match?.key || ""
        requested = payload
    }

    RowLayout {
        anchors.fill: parent
        anchors.margins: Theme.space5
        spacing: Theme.space5
        ColumnLayout {
            Layout.preferredWidth: Math.min(page.width * 0.4, Theme.dictionaryStageWidth)
            Layout.maximumWidth: Theme.dictionaryStageWidth
            Layout.minimumWidth: 0
            Layout.fillHeight: true
            Label {
                text: qsTr("Étages DSP · %1").arg(page.rows.length)
                font.bold: true
                color: Theme.textTitle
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
                        color: parent.highlighted ? Theme.panel2 : "transparent"
                        border.color: parent.highlighted || parent.visualFocus ? Theme.accent : "transparent"
                        radius: Theme.radiusSm
                    }
                    Accessible.name: modelData.descriptor.label
                    contentItem: RowLayout {
                        Label { Layout.fillWidth: true; text: modelData.descriptor.label; elide: Text.ElideRight }
                        Label { Layout.maximumWidth: stages.width / 2; text: modelData.stage; font.family: Theme.fontMono; color: Theme.textSecondary; elide: Text.ElideRight }
                    }
                    onClicked: { page.requested = null; page.selectedKey = modelData.key }
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.fillHeight: true
            Label {
                Layout.fillWidth: true
                objectName: "dictionary-stage-breadcrumb"
                text: [page.currentRow?.section, body.item?.sheet.targetLabel,
                       body.item?.sheet.graphName || body.item?.sheet.implementation?.synthDef || body.item?.sheet.implementation?.def]
                    .filter(Boolean).join(" · ")
                color: Theme.textSecondary
                elide: Text.ElideRight
            }
            RowLayout {
                Layout.fillWidth: true
                Label {
                    Layout.fillWidth: true
                    text: [page.descriptor.label, body.item?.sheet.stage].filter(Boolean).join(" · ") || qsTr("Aucun étage")
                    color: Theme.textTitle
                    font.bold: true
                    elide: Text.ElideRight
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
        Loader {
            objectName: "dictionary-context"
            active: page.wideContext && !!body.item && [0, 1, 3, 4].includes(body.item.activeSection)
            visible: active
            Layout.preferredWidth: Theme.dictionaryContextWidth
            Layout.fillHeight: true
            sourceComponent: DspStageSidebar {
                sheet: body.item.sheet
                sharedRegion: Dictionary.sharedExcerpt(Dictionary.rows(page.parameters || {}, ""), page.currentRow, sheet.implementation)
                onShowCode: body.item.showCode()
                onCreateVariant: body.item.createVariant()
            }
        }
    }
    DspSheetContext { id: detachedContext; dspLibrary: page.dspLibrary }
    DspSheetWindow { id: detached; sheet: detachedContext; store: page.store; startEngineAction: page.startEngineAction }
}
