import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs as Dialogs
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "VstCatalogRows.js" as CatalogRows

Control {
    id: panel
    required property var client
    required property var catalog
    property string sourceName: ""
    property string insertionProblem: ""
    property string selectedPath: ""
    property bool externalHeader: false
    property int section: 0
    property bool grouped: true
    property var collapsed: []
    signal effectChosen(string path)
    signal insertRequested(string path)
    readonly property var doc: catalog?.document || ({})
    readonly property bool connected: client?.connected === true
    readonly property bool editable: connected && !!doc.directories && !catalog?.loading && !doc.scanning
    readonly property var directories: doc.directories || []
    readonly property var excluded: doc.blacklist || []
    readonly property var roots: (doc.defaultDirectories || []).concat(directories)
    readonly property var inventory: CatalogRows.inventory(doc.effects || [], roots)
    readonly property var shown: CatalogRows.rows(inventory, filter.text, grouped, collapsed)
    readonly property var directoryCounts: {
        const counts = {}
        for (const effect of inventory) counts[effect.root] = (counts[effect.root] || 0) + 1
        return counts
    }
    readonly property var selected: inventory.find(effect => effect.path === selectedPath)
    readonly property var sectionNames: [qsTr("Effets"), qsTr("Dossiers"), qsTr("Liste noire"), qsTr("Incidents")]
    readonly property var counts: [inventory.filter(e => !e.status || e.status === "ready").length, roots.length, excluded.length, (doc.issues || []).length]
    readonly property var settingsRows: section === 1
        ? roots.map((path, i) => ({path: path, standard: i < (doc.defaultDirectories || []).length}))
        : section === 2 ? excluded.map(path => ({path: path})) : []
    readonly property bool narrow: availableWidth < Theme.graphCompactWidth
    property var pendingExclusion: []
    padding: Theme.space5

    function effectCount(count) { return count === 1 ? qsTr("1 effet") : qsTr("%1 effets").arg(count) }
    function refresh() {
        // ApiDocument mémorise une demande reçue pendant une lecture en cours.
        if (visible && connected && catalog) catalog.refresh()
    }
    function appendPath(path) {
        const value = path.trim()
        if (!value || !editable) return
        if (section === 1) catalog.save(directories.concat([value]), excluded)
        else catalog.save(directories, excluded.concat([value]))
    }
    function confirmExclusion(files) {
        if (!editable || !files.length) return
        pendingExclusion = files
        confirmation.open()
    }
    onConnectedChanged: Qt.callLater(refresh)
    onVisibleChanged: Qt.callLater(refresh)
    Component.onCompleted: Qt.callLater(refresh)
    // Pilotage par les événements : le catalogue suit vstCatalog.changed (réglage, début et fin d'analyse).
    Connections {
        target: panel.client
        function onEventReceived(type, data) { if (type === "vstCatalog.changed") panel.refresh() }
    }
    Shortcut {
        sequences: [StandardKey.Find]
        enabled: panel.visible && panel.Window.window?.active === true
        onActivated: {
            if (panel.section === 3) incidents.focusSearch()
            else { panel.section = 0; filter.forceActiveFocus(); filter.selectAll() }
        }
    }

    readonly property Component headerTools: Component {
        RowLayout {
            spacing: Theme.graphSectionGap
            Label {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: panel.effectCount(panel.inventory.length) + (panel.doc.scannedAt
                    ? qsTr(" · analysé le %1").arg(new Date(panel.doc.scannedAt).toLocaleString(Qt.locale(), Locale.ShortFormat))
                    : qsTr(" · aucune analyse terminée"))
                color: Theme.textSecondary
                font.pixelSize: Theme.fontSmall
                wrapMode: Text.Wrap
            }
            ActionButton {
                objectName: "vst-scan"
                label: panel.doc.scanning ? qsTr("Analyse en cours…") : qsTr("Analyser les dossiers")
                enabled: panel.editable
                onClicked: panel.catalog.scan()
            }
        }
    }

    contentItem: ColumnLayout {
        spacing: Theme.graphSectionGap
        Loader {
            Layout.fillWidth: true
            active: !panel.externalHeader
            visible: active
            sourceComponent: panel.headerTools
        }
        GridLayout {
            Layout.fillWidth: true
            columns: panel.narrow ? 1 : 2
            rowSpacing: Theme.graphControlGap
            columnSpacing: Theme.graphSectionGap
            Rectangle {
                implicitWidth: segments.implicitWidth
                implicitHeight: segments.implicitHeight
                color: Theme.bgPanel
                border.color: Theme.actionBorder
                radius: Theme.radiusSmall
                Row {
                    id: segments
                    spacing: 0
                    Repeater {
                        model: panel.sectionNames
                        delegate: ActionButton {
                            required property int index
                            required property string modelData
                            objectName: "vst-section-" + index
                            checked: panel.section === index
                            label: modelData + " " + panel.counts[index]
                            implicitWidth: contentItem.implicitWidth + (panel.narrow ? Theme.graphSectionGap : Theme.space5 * 2)
                            onClicked: { panel.section = index; entry.clear() }
                            contentItem: Text {
                                text: parent.label
                                color: parent.checked ? Theme.onAccent
                                    : index === 3 && panel.counts[3] ? Theme.warn : Theme.textPrimary
                                font.pixelSize: Theme.fontSmall
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: Rectangle {
                                color: parent.checked ? Theme.accent : parent.hovered ? Theme.bgRaised : "transparent"
                                border.width: parent.visualFocus ? Theme.radiusHair : 0
                                border.color: Theme.focusRing
                            }
                        }
                    }
                }
            }
            ToggleSwitch {
                objectName: "vst-group"
                Layout.alignment: panel.narrow ? Qt.AlignLeft : Qt.AlignRight
                visible: panel.section === 0 || panel.section === 3
                checked: panel.section === 3 ? incidents.byCause : panel.grouped
                label: panel.section === 3 ? qsTr("Regrouper par cause") : qsTr("Regrouper par dossier")
                onToggled: value => {
                    if (panel.section === 3) incidents.byCause = value
                    else panel.grouped = value
                }
            }
        }
        Label {
            Layout.fillWidth: true
            visible: panel.section === 0
            text: qsTr("Classement par thème dans Couloirs › Bibliothèque")
            color: Theme.textSecondary
            wrapMode: Text.Wrap
        }
        Styled.TextField {
            id: filter
            objectName: "vst-search"
            Layout.fillWidth: true
            visible: panel.section === 0
            leftPadding: Theme.listGroupHeight
            placeholderText: qsTr("Rechercher par nom, dossier ou chemin")
            Accessible.name: placeholderText
            Item {
                width: Theme.graphBadgeSize
                height: width
                anchors.left: parent.left
                anchors.leftMargin: Theme.graphSectionGap
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    width: parent.width * 0.66; height: width
                    radius: width / 2; color: "transparent"
                    border.color: Theme.textSecondary
                }
                Rectangle {
                    x: parent.width * 0.55; y: x
                    width: parent.width / 2; height: Theme.radiusHair
                    rotation: 45; transformOrigin: Item.Left
                    color: Theme.textSecondary
                }
            }
        }
        RowLayout {
            visible: panel.section === 1 || panel.section === 2
            Layout.fillWidth: true
            enabled: panel.editable
            Styled.TextField {
                id: entry
                objectName: "vst-path-entry"
                Layout.fillWidth: true
                Layout.minimumWidth: Theme.listRowHeight
                placeholderText: panel.section === 1 ? qsTr("Chemin d’un dossier") : qsTr("Chemin du module .vst3")
                Accessible.name: placeholderText
                onAccepted: panel.appendPath(text)
            }
            ActionButton { label: qsTr("Parcourir…"); onClicked: panel.section === 1 ? folder.open() : file.open() }
            ActionButton { objectName: "vst-path-add"; label: qsTr("Ajouter"); enabled: !!entry.text.trim(); onClicked: panel.appendPath(entry.text) }
        }
        Label {
            Layout.fillWidth: true
            visible: !!text
            color: Theme.stateDangerText
            wrapMode: Text.Wrap
            text: panel.catalog?.error || ""
        }
        VstEffectTable {
            Layout.minimumWidth: 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: panel.section === 0
            rows: panel.shown
            query: filter.text
            collapsed: panel.collapsed
            selectedPath: panel.selectedPath
            sourceName: panel.sourceName
            insertionProblem: panel.insertionProblem
            editable: panel.editable
            onScan: panel.catalog.scan()
            onChoose: path => panel.effectChosen(path)
            onInsert: path => panel.insertRequested(path)
            onExclude: effect => panel.confirmExclusion([effect.path])
            onToggleGroup: key => panel.collapsed = panel.collapsed.includes(key)
                ? panel.collapsed.filter(it => it !== key) : panel.collapsed.concat([key])
        }
        VstIncidentList {
            id: incidents
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: panel.section === 3
            issues: panel.doc.issues || []
            editable: panel.editable
            onExclude: files => panel.confirmExclusion(files)
            onRescan: files => panel.catalog.rescan(files)
        }
        ListView {
            id: settings
            objectName: "vst-catalog-rows"
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: panel.section === 1 || panel.section === 2
            clip: true
            model: panel.settingsRows
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                id: row
                required property var modelData
                width: settings.width
                implicitHeight: Math.max(Theme.listRowHeight, settingContent.implicitHeight + Theme.space5)
                color: Theme.bgSurface
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.radiusHair; color: Theme.borderStrong }
                RowLayout {
                    id: settingContent
                    anchors.fill: parent
                    anchors.leftMargin: Theme.space5
                    anchors.rightMargin: Theme.space5
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        spacing: Theme.graphControlGap
                        Label {
                            Layout.fillWidth: true
                            color: Theme.textPrimary
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoNormal
                            elide: Text.ElideLeft
                            text: row.modelData.path
                            HoverHandler { id: settingHover }
                            Styled.ToolTip.visible: settingHover.hovered
                            Styled.ToolTip.text: text
                        }
                        Label {
                            Layout.fillWidth: true
                            visible: !!text
                            font.pixelSize: Theme.fontSmall
                            color: Theme.textSecondary
                            wrapMode: Text.Wrap
                            text: panel.section === 1 ? (row.modelData.standard ? qsTr("Dossier standard") : qsTr("Dossier supplémentaire"))
                                + " · " + panel.effectCount(panel.directoryCounts[CatalogRows.normalized(row.modelData.path)] || 0)
                                : ""
                        }
                    }
                    ActionButton {
                        objectName: "vst-row-action"
                        visible: !row.modelData.standard
                        enabled: panel.editable
                        label: panel.section === 1 ? qsTr("Retirer") : qsTr("Réintégrer")
                        onClicked: {
                            const path = row.modelData.path
                            if (panel.section === 1) panel.catalog.save(panel.directories.filter(p => p !== path), panel.excluded)
                            else if (panel.section === 2) panel.catalog.save(panel.directories, panel.excluded.filter(p => p !== path))
                        }
                    }
                }
            }
            Label {
                anchors.centerIn: parent
                visible: !settings.count
                color: Theme.textSecondary
                text: [ "", qsTr("Aucun dossier configuré"), qsTr("Aucun module exclu"), qsTr("Aucun incident signalé") ][panel.section]
            }
        }
        Label {
            Layout.fillWidth: true
            visible: panel.section === 0
            color: Theme.textSecondary
            font.pixelSize: Theme.fontSmall
            wrapMode: Text.Wrap
            text: (panel.selected ? qsTr("Sélection · %1").arg(panel.selected.name) : qsTr("Aucun effet sélectionné"))
                + qsTr("    ↑ ↓ Choisir · Entrée Insérer · Suppr Exclure")
        }
    }
    Dialogs.FolderDialog { id: folder; onAccepted: entry.text = panel.client.localPath(selectedFolder) }
    Dialogs.FileDialog { id: file; nameFilters: [qsTr("Modules VST3 (*.vst3)")]; onAccepted: entry.text = panel.client.localPath(selectedFile) }
    Styled.Dialog {
        id: confirmation
        objectName: "vst-exclusion-dialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        implicitHeight: visible ? topPadding + bottomPadding + confirmationText.implicitHeight + implicitHeaderHeight + implicitFooterHeight + 2 * spacing : 0
        title: qsTr("Exclure de l’analyse ?")
        footer: Styled.DialogButtonBox {
            ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
            ActionButton { variant: "danger"; text: qsTr("Exclure"); DialogButtonBox.buttonRole: DialogButtonBox.AcceptRole }
        }
        onAccepted: {
            if (panel.editable && panel.pendingExclusion.length)
                panel.catalog.exclude(panel.pendingExclusion)
        }
        contentItem: Label {
            id: confirmationText
            wrapMode: Text.Wrap
            color: Theme.textPrimary
            text: (panel.pendingExclusion.length === 1 ? qsTr("« %1 » passera dans la liste noire.").arg(panel.pendingExclusion[0])
                : qsTr("%1 fichiers passeront dans la liste noire.").arg(panel.pendingExclusion.length))
                + " " + qsTr("Les fichiers exclus ne seront plus analysés. Vous pourrez les réintégrer depuis l’onglet Liste noire.")
        }
    }
}
