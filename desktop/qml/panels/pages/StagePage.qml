import SCMixer.Style as Styled
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../../controls"
import "../../dsp"
import "../../controls/Contract.js" as Contract
import ".."
import SCMixer.Theme

// Gabarit de page d'étape (direction cible, lot 5, maquette 03) : courbe à gauche, colonne de réglages
// de stageSettingsWidth à droite. En-tête : grande pastille, titre, contexte mono, un seul interrupteur
// (l'état publié par le catalogue). Onglets Réglages, Fiche DSP et Variantes ; filtre des réglages,
// compteur et « Tout réinitialiser » au-dessus des groupes (sections = StageControls de la page).
// En colonne, la courbe précède les réglages. Les indicateurs secondaires gardent leur place en bas.
// embedded : sans en-tête ni carte, une colonne (bandes du compresseur multibande).
Item {
    id: body
    property Item graph: null
    property bool hasGraph: !!graph
    property bool embedded: false
    property bool graphFirst: hasGraph && !embedded
    readonly property bool stackedGraph: graphFirst && !wide
    property string title: ""
    property string context: ""
    property var descriptors: ({ fields: [] })
    property var value: ({})
    property var unavailable: []
    property var dspTarget: null
    property string stage: ""
    property var dsp: null
    property var store: null
    property var sections: []
    property bool resettable: true
    readonly property alias filterText: filter.text
    default property alias content: settingsColumn.data

    readonly property bool wide: !embedded && width >= Theme.stageSettingsWidth + (graphFirst ? Theme.eqGraphHeight : Theme.fieldWidth) + Theme.space4
    readonly property var stateField: descriptors?.state || null
    readonly property bool active: Contract.active(descriptors, value, unavailable)
    readonly property int shownCount: sections.reduce((sum, section) => sum + (section?.shownCount ?? 0), 0)
    readonly property var tabs: [qsTr("Réglages")].concat(dsp?.available ? [qsTr("Fiche DSP")] : [])
                                                    .concat(dsp?.available && dsp?.hasVariants ? [qsTr("Variantes")] : [])
    property int tab: 0
    readonly property real graphHeight: embedded ? Theme.eqGraphHeight / 2 : Theme.eqGraphHeight

    implicitWidth: embedded ? Theme.fieldWidth : Theme.stageSettingsWidth + Theme.fieldWidth
    implicitHeight: wide ? graphHeight : (hasGraph ? graphHeight + Theme.space3 : 0) + panel.implicitHeight

    onGraphChanged: if (graph) graph.parent = graphHost
    onTabsChanged: if (tab >= tabs.length) showTab(0)

    function setActive(on) {
        const body = { [stateField.field]: on ? stateField.active : !stateField.active };
        if (on && value.inserted === false)
            body.inserted = true;
        dspTarget?.setFields(stage, body);
    }
    function resetAll() {
        const stages = [];
        for (const section of sections)
            if (section?.stage && !stages.includes(section.stage))
                stages.push(section.stage);
        stages.forEach(name => dspTarget?.resetStage(name));
    }
    // Fait défiler la colonne de réglages jusqu'à un groupe ; false quand c'est la page qui défile.
    function reveal(item) {
        if (!wide || !item)
            return false;
        showTab(0);
        const y = item.mapToItem(settingsView.contentItem, 0, 0).y;
        settingsView.contentY = Math.max(0, Math.min(settingsView.contentHeight - settingsView.height, y));
        return true;
    }
    function showTab(index) {
        tab = index;
        const view = sheetLoader.item;
        if (!view)
            return;
        if (index === 2)
            view.showVariants();
        else if (index === 1)
            view.showParameters();
    }

    GridLayout {
        anchors.fill: parent
        columns: body.wide ? 2 : 1
        columnSpacing: Theme.space4
        rowSpacing: Theme.space3
        Item {
            id: graphHost
            visible: body.hasGraph
            Layout.row: body.wide || body.stackedGraph ? 0 : 1
            Layout.column: 0
            Layout.fillWidth: true
            Layout.fillHeight: body.wide
            Layout.preferredHeight: body.wide ? -1 : body.graphHeight
            Layout.minimumWidth: 0
        }
        Rectangle {
            id: panel
            objectName: "stage-panel"
            Layout.row: body.stackedGraph ? 1 : 0
            Layout.column: body.wide ? 1 : 0
            Layout.fillWidth: !body.wide || !body.hasGraph
            Layout.fillHeight: body.wide
            Layout.preferredWidth: body.wide ? Theme.stageSettingsWidth : -1
            Layout.alignment: Qt.AlignTop
            implicitHeight: panelLayout.implicitHeight
            color: body.embedded ? "transparent" : Theme.bgSurface
            radius: Theme.radiusCard
            border.color: body.embedded ? "transparent" : Theme.borderStrong

            ColumnLayout {
                id: panelLayout
                anchors.fill: parent
                spacing: 0
                RowLayout {
                    objectName: "stage-header"
                    visible: !body.embedded
                    Layout.fillWidth: true
                    Layout.margins: Theme.space4
                    spacing: Theme.space3
                    GraphBadge { kind: "synth"; size: Theme.stageBadgeSize }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            objectName: "stage-title"
                            Layout.fillWidth: true
                            text: body.title
                            elide: Text.ElideRight
                            color: Theme.textStrong
                            font.pixelSize: Theme.fontPanelTitle
                            font.weight: Font.DemiBold
                            Accessible.role: Accessible.Heading
                            Accessible.name: text
                        }
                        Text {
                            objectName: "stage-context"
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: body.context
                            elide: Text.ElideRight
                            color: Theme.textSecondary
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoNormal
                        }
                    }
                    ToggleSwitch {
                        objectName: "stage-activation"
                        visible: !!body.stateField
                        Layout.alignment: Qt.AlignTop
                        label: ""
                        checked: body.active
                        stateText: Contract.activationLabel(checked, body.value?.inserted)
                        hint: body.value?.inserted === false ? qsTr("Insérer") : checked ? qsTr("Contourner") : qsTr("Réactiver")
                        enabled: !!body.dspTarget
                        Accessible.name: body.title + " · " + stateText + " · " + hint
                        onToggled: value => body.setActive(value)
                    }
                }
                Rectangle { visible: !body.embedded; Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
                SegmentedControl {
                    objectName: "stage-tabs"
                    visible: !body.embedded && body.tabs.length > 1
                    Layout.margins: Theme.space4
                    Layout.bottomMargin: 0
                    model: body.tabs
                    segmentNames: ["stage-tab-settings", "stage-tab-sheet", "stage-tab-variants"]
                    currentIndex: body.tab
                    accessibleName: qsTr("Onglets de l’étape")
                    onActivated: index => body.showTab(index)
                }
                RowLayout {
                    visible: !body.embedded && body.tab === 0
                    Layout.fillWidth: true
                    Layout.margins: Theme.space4
                    spacing: Theme.space2
                    Styled.TextField {
                        id: filter
                        objectName: "stage-filter"
                        Layout.fillWidth: true
                        placeholderText: qsTr("Filtrer les réglages")
                        Accessible.name: placeholderText
                        Keys.onEscapePressed: event => { if (text !== "") { clear(); event.accepted = true } else event.accepted = false }
                    }
                    Text {
                        objectName: "stage-count"
                        text: body.shownCount === 1 ? qsTr("1 réglage") : qsTr("%1 réglages").arg(body.shownCount)
                        color: Theme.textSecondary
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.fontMonoNormal
                    }
                    ConfirmButton {
                        objectName: "stage-reset-all"
                        visible: body.resettable && !!body.dspTarget && body.sections.length > 0
                        text: qsTr("Réinitialiser · %1").arg(body.title)
                        confirmText: qsTr("Confirmer · %1").arg(body.title)
                        onConfirmed: body.resetAll()
                    }
                }
                Flickable {
                    id: settingsView
                    visible: body.tab === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: body.wide
                    Layout.preferredHeight: body.wide ? -1 : contentHeight
                    implicitHeight: contentHeight
                    clip: true
                    contentWidth: width
                    contentHeight: settingsColumn.implicitHeight + (body.embedded ? 0 : Theme.space4)
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: body.wide && contentHeight > height
                    ScrollBar.vertical: Styled.ScrollBar { policy: settingsView.interactive ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff }
                    ColumnLayout {
                        id: settingsColumn
                        x: body.embedded ? 0 : Theme.space4
                        width: settingsView.width - 2 * x - (settingsView.interactive ? Theme.space3 : 0)
                        spacing: Theme.space3
                    }
                }
                Loader {
                    id: sheetLoader
                    objectName: "stage-sheet"
                    visible: body.tab > 0
                    active: body.tab > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.margins: Theme.space4
                    Layout.preferredHeight: body.wide ? -1 : Theme.eqGraphHeight
                    sourceComponent: DspSheetView {
                        sheet: body.dsp.sheet
                        store: body.store
                        embedded: true
                        Component.onCompleted: Qt.callLater(() => body.showTab(body.tab))
                    }
                }
            }
        }
    }
}
