import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../panels"
import "VstCatalogRows.js" as CatalogRows

ColumnLayout {
    id: view
    required property var issues
    required property bool editable
    signal exclude(var files)
    signal rescan(var files)
    readonly property var retryFiles: issues.filter(issue => issue.canRescan === true).map(issue => issue.file)
    property bool byCause: true
    property var closed: []
    property var expanded: []
    property string detailId: ""
    readonly property var rows: CatalogRows.incidentRows(issues, search.text, byCause, closed, expanded)
    function focusSearch() { search.forceActiveFocus(); search.selectAll() }
    function stage(issue) { return issue.stage === "load" ? qsTr("Chargement") : qsTr("Analyse") }
    function details(issue) {
        return [qsTr("Étape · %1").arg(stage(issue)), qsTr("Cause · %1").arg(issue.cause.label),
                qsTr("Fichier · %1").arg(issue.file), qsTr("Message brut"), issue.raw,
                issue.at ? Qt.formatDateTime(new Date(issue.at), Qt.ISODate) : ""].join("\n")
    }
    function copyDetail(issue) { clipboard.text = details(issue); clipboard.selectAll(); clipboard.copy() }
    function toggle(row) {
        if (row.kind === "issue") detailId = detailId === row.issue.id ? "" : row.issue.id
        else if (row.kind === "more") expanded = expanded.concat([row.key])
        else closed = closed.includes(row.key) ? closed.filter(k => k !== row.key) : closed.concat([row.key])
    }
    TextEdit { id: clipboard; visible: false }
    component Caption: Label {
        textFormat: Text.PlainText
        color: Theme.textSecondary
        font.pixelSize: Theme.fontSmall
        wrapMode: Text.Wrap
    }
    Pane {
        visible: view.issues.length > 0
        Layout.fillWidth: true
        padding: Theme.space5
        background: Rectangle { radius: Theme.radiusControl; color: Theme.cautionBg }
        contentItem: RowLayout {
            Caption { text: "●"; color: Theme.warn }
            Caption {
                Layout.fillWidth: true
                color: Theme.textPrimary
                text: (view.issues.length === 1 ? qsTr("Un incident d’analyse.") : qsTr("%1 incidents d’analyse.").arg(view.issues.length))
                    + " " + qsTr("Les fichiers concernés sont indisponibles pour l’insertion. Le mixage n’est pas affecté.")
            }
            ActionButton {
                objectName: "vst-incidents-retry"
                visible: view.retryFiles.length > 0
                enabled: view.editable
                label: view.retryFiles.length === 1 ? qsTr("Réanalyser le fichier") : qsTr("Réanalyser les %1").arg(view.retryFiles.length)
                onClicked: view.rescan(view.retryFiles)
            }
        }
    }
    Styled.TextField {
        id: search
        objectName: "vst-incident-search"
        Layout.fillWidth: true
        placeholderText: qsTr("Rechercher un fichier ou un dossier")
        Accessible.name: placeholderText
    }
    readonly property bool wide: width >= Theme.graphCompactWidth
    readonly property real columnWidth: Math.floor((width - Theme.space5 * 4) / 3)
    Row {
        visible: view.wide && list.count > 0
        Layout.fillWidth: true
        leftPadding: Theme.space5
        Caption { width: view.columnWidth; font.capitalization: Font.AllUppercase; text: qsTr("Fichier") }
        Caption { width: view.columnWidth; font.capitalization: Font.AllUppercase; text: qsTr("Dossier") }
        Caption { font.capitalization: Font.AllUppercase; text: qsTr("Étape") }
    }
    ListView {
        id: list
        objectName: "vst-incidents"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: view.rows
        activeFocusOnTab: true
        keyNavigationEnabled: true
        ScrollBar.vertical: ScrollBar {}
        Keys.onReturnPressed: if (currentItem) view.toggle(currentItem.modelData)
        Keys.onDeletePressed: if (view.editable && currentItem?.files.length) view.exclude(currentItem.files)
        Keys.onPressed: event => {
            if (event.matches(StandardKey.Copy) && currentItem?.issue) {
                view.copyDetail(currentItem.issue)
                event.accepted = true
            }
        }
        delegate: Pane {
            id: item
            required property int index
            required property var modelData
            readonly property var issue: modelData.issue
            readonly property bool chosen: ListView.isCurrentItem
            readonly property bool detailed: !!issue && issue.id === view.detailId
            readonly property var files: modelData.files || (issue && /\.vst3$/i.test(issue.file) ? [issue.file] : [])
            width: list.width
            implicitHeight: Math.max(Theme.listGroupHeight + Theme.graphControlGap, implicitContentHeight + topPadding + bottomPadding)
            leftPadding: issue ? Theme.space5 * 2 : Theme.space5
            rightPadding: Theme.space5
            topPadding: Theme.graphControlGap
            bottomPadding: Theme.graphControlGap
            Accessible.role: Accessible.ListItem
            Accessible.name: issue?.name || modelData.cause?.label || modelData.name || ""
            HoverHandler { id: hover }
            TapHandler { onTapped: { list.currentIndex = item.index; list.forceActiveFocus(); view.toggle(item.modelData) } }
            background: Rectangle {
                color: item.detailed ? Theme.selectionZone3 : item.modelData.kind === "cause" ? Theme.bgPanel : Theme.bgSurface
                border.color: item.chosen && list.activeFocus ? Theme.focusRing : Theme.borderStrong
                radius: Theme.radiusSmall
                Rectangle { visible: item.detailed; width: Theme.markerWidth; height: parent.height; color: Theme.accent }
            }
            contentItem: ColumnLayout {
                spacing: Theme.graphControlGap
                RowLayout {
                    Layout.fillWidth: true
                    Caption { visible: !item.issue; text: item.modelData.kind === "more" || view.closed.includes(item.modelData.key) ? "▸" : "▾" }
                    Caption { visible: item.modelData.kind === "cause"; text: "●"; color: Theme.warn }
                    GraphBadge { visible: !!item.issue; kind: "vst"; size: Theme.graphBadgeSizeSmall }
                    Caption {
                        Layout.fillWidth: true
                        Layout.maximumWidth: item.issue && view.wide ? view.columnWidth - Theme.space5 - Theme.graphBadgeSizeSmall - parent.spacing : Number.POSITIVE_INFINITY
                        color: Theme.textStrong
                        font.weight: item.issue ? Font.Normal : Font.DemiBold
                        text: item.issue?.name || item.modelData.cause?.label
                            || (item.modelData.kind === "more" ? (item.modelData.count === 1 ? qsTr("Afficher le dernier fichier") : qsTr("Afficher les %1 autres").arg(item.modelData.count))
                                : item.modelData.name || qsTr("Racine"))
                    }
                    Caption {
                        visible: item.modelData.kind === "cause" || item.modelData.kind === "folder"
                        text: item.modelData.count ?? ""
                        padding: Theme.graphControlGap
                        background: Rectangle { color: Theme.bgRaised; radius: Theme.radiusSmall }
                    }
                    Caption {
                        visible: view.wide && (!!item.issue || !!text)
                        text: item.modelData.cause?.code || item.issue?.folder || ""
                        font.family: item.issue ? search.font.family : Theme.fontMono; font.pixelSize: item.issue ? Theme.fontSmall : Theme.fontMonoNormal
                        Layout.preferredWidth: item.issue ? view.columnWidth - parent.spacing : implicitWidth
                        Layout.maximumWidth: item.issue ? view.columnWidth : list.width / 4
                    }
                    Caption { visible: !!item.issue; text: item.issue ? view.stage(item.issue) : "" }
                    Item { Layout.fillWidth: true; visible: !!item.issue && view.wide }
                    ActionButton {
                        visible: item.modelData.kind === "cause" && item.files.length > 0
                        label: qsTr("Exclure les %1…").arg(item.files.length)
                        enabled: view.editable
                        onClicked: view.exclude(item.files)
                    }
                    ActionButton {
                        visible: !!item.issue && (hover.hovered || item.chosen)
                        objectName: "vst-incident-detail"
                        label: qsTr("Détail")
                        onClicked: { list.currentIndex = item.index; view.toggle(item.modelData) }
                    }
                    ActionButton {
                        visible: !!item.issue && (hover.hovered || item.chosen)
                        label: "⋯"
                        Accessible.name: qsTr("Actions de l’incident")
                        onClicked: actions.popup()
                        Menu {
                            id: actions
                            MenuItem { text: qsTr("Exclure…"); enabled: view.editable && item.files.length > 0; onTriggered: view.exclude(item.files) }
                            MenuItem { text: qsTr("Copier le détail"); onTriggered: view.copyDetail(item.issue) }
                        }
                    }
                }
                Caption {
                    Layout.fillWidth: true
                    visible: !!item.modelData.cause?.detail && !view.closed.includes(item.modelData.key)
                    text: visible ? qsTr("Message de la sonde · %1").arg(item.modelData.cause.detail) : ""
                }
                Caption {
                    Layout.fillWidth: true
                    visible: item.detailed
                    text: visible ? view.details(item.issue) : ""
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                    wrapMode: Text.Wrap
                }
                RowLayout {
                    id: detailActions
                    readonly property var retryIssue: item.issue
                    visible: item.detailed
                    ActionButton { label: qsTr("Copier le détail"); onClicked: view.copyDetail(item.issue) }
                    Loader {
                        active: detailActions.visible && detailActions.retryIssue?.canRescan === true
                        visible: active
                        sourceComponent: ActionButton {
                            objectName: "vst-incident-retry"
                            label: qsTr("Réessayer")
                            enabled: view.editable
                            onClicked: view.rescan([detailActions.retryIssue.file])
                        }
                    }
                    ActionButton { label: qsTr("Exclure…"); enabled: view.editable && item.files.length > 0; onClicked: view.exclude(item.files) }
                }
            }
        }
        Caption {
            anchors.centerIn: parent
            visible: !list.count
            text: view.issues.length ? qsTr("Aucun fichier correspondant") : qsTr("Aucun incident signalé")
        }
    }
}
