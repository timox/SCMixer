import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

ColumnLayout {
    id: row
    required property var editor
    required property int index
    readonly property var input: editor.inputs[index] || ({})
    readonly property var preview: editor.previewSource?.inputs?.[index]
    readonly property var options: editor.choices(input.width || 2, index)
    readonly property bool compact: width < Theme.sidePanelWidth
    spacing: Theme.graphControlGap

    function focusHandle() { handle.forceActiveFocus(Qt.TabFocusReason) }
    RowLayout {
        id: firstLine
        Layout.fillWidth: true
        spacing: Theme.graphSectionGap

        RowLayout {
            spacing: Theme.graphControlGap
            ActionButton {
                id: handle
                label: "⠿"
                objectName: "pair-handle-" + row.index
                Accessible.name: qsTr("Déplacer l’entrée %1").arg(row.index + 1)
                Accessible.description: qsTr("Alt + flèche haut ou bas")
                Layout.preferredWidth: implicitHeight
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: (row.input.id || qsTr("Nouvelle entrée")) + " · " + Accessible.description
                Keys.onPressed: event => {
                    if (!(event.modifiers & Qt.AltModifier)) return
                    if (event.key !== Qt.Key_Up && event.key !== Qt.Key_Down) return
                    const target = row.index + (event.key === Qt.Key_Up ? -1 : 1)
                    if (row.editor.move(row.index, target)) row.editor.focusRow(target)
                    event.accepted = true
                }
                MouseArea {
                    anchors.fill: parent
                    preventStealing: true
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    onPressed: handle.forceActiveFocus()
                    onReleased: mouse => {
                        const point = mapToItem(row.editor.rowsColumn, mouse.x, mouse.y)
                        row.editor.moveAt(row.index, point.y)
                    }
                }
            }
            Label {
                text: row.editor.position(row.index)
                color: Theme.textSecondary
                font.family: Theme.fontMono
                font.pixelSize: Theme.fontMonoNormal
            }
        }
        Styled.ComboBox {
            id: selector
            objectName: "pair-selector-" + row.index
            Layout.fillWidth: row.compact
            Layout.preferredWidth: Theme.graphDetailWidth
            Layout.minimumWidth: 0

            Accessible.name: qsTr("Entrées de la position %1").arg(row.index + 1)
            font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
            model: row.options
            textRole: "text"
            displayText: row.editor.channelTitle(row.input)
            currentIndex: row.options.findIndex(choice => choice.first === row.input.first)
            background: Rectangle {
                radius: Theme.radiusSmall
                color: Theme.bgPanel
                border.color: selector.visualFocus ? Theme.focusRing
                    : row.editor.owners(row.input).length ? Theme.warn : Theme.actionBorder
            }
            delegate: ItemDelegate {
                required property var modelData
                required property int index
                width: selector.popup.availableWidth
                enabled: !modelData.divider
                text: modelData.text
                font.weight: !!modelData.divider ? Font.DemiBold : Font.Normal
                highlighted: selector.highlightedIndex === index
            }
            onActivated: i => { if (!row.options[i]?.divider) row.editor.change(row.index, { first: row.options[i].first }) }
        }
        RowLayout {
            parent: row.compact ? narrowLine : firstLine
            Layout.fillWidth: true
            spacing: Theme.graphControlGap
            Styled.TextField {
                id: name
                objectName: "pair-name-" + row.index
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                Accessible.name: qsTr("Nom de l’entrée %1").arg(row.index + 1)
                text: row.input.name || ""
                placeholderText: row.preview?.defaultName ? qsTr("%1 · nom par défaut").arg(row.preview.defaultName) : qsTr("Nom facultatif")
                onTextEdited: row.editor.change(row.index, { name: text })
            }
            ActionButton {
                label: "↺"
                Layout.preferredWidth: implicitHeight
                Accessible.name: qsTr("Revenir au nom par défaut")
                enabled: !!row.input.name
                Styled.ToolTip.visible: hovered || visualFocus
                Styled.ToolTip.text: Accessible.name
                onClicked: row.editor.change(row.index, {name: ""})
            }
            ActionButton {
                label: "×"
                Layout.preferredWidth: implicitHeight
                Accessible.name: qsTr("Retirer l’entrée %1").arg(row.index + 1)
                enabled: row.editor.inputs.length > 1
                onClicked: row.editor.removeAt(row.index)
            }
        }
    }
    RowLayout {
        id: narrowLine
        visible: row.compact
        Layout.fillWidth: true
    }
    RowLayout {
        id: feedLine
        // Sans application connectée à TimoxVasio ni alimentation enregistrée, rien à choisir.
        visible: row.editor.applications.length > 0 || !!row.input.feed
        Layout.fillWidth: true
        spacing: Theme.graphControlGap
        readonly property var feeds: row.editor.feedChoices(row.input.width || 2, row.input.feed || null)
        Label { text: qsTr("Alimentée par"); color: Theme.textSecondary }
        Styled.ComboBox {
            id: feedSelector
            objectName: "pair-feed-" + row.index
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Accessible.name: qsTr("Application qui alimente l’entrée %1").arg(row.index + 1)
            model: feedLine.feeds
            textRole: "text"
            currentIndex: Math.max(0, feedLine.feeds.findIndex(choice => choice.feed ? row.editor.sameFeed(choice.feed, row.input.feed) : !row.input.feed))
            onActivated: i => row.editor.change(row.index, { feed: feedLine.feeds[i].feed })
        }
    }
    Label {
        Layout.fillWidth: true
        readonly property string others: row.editor.duplicates(row.index)
        visible: !!others
        text: qsTr("●  Aussi utilisé par %1").arg(others)
        color: Theme.warn
        font.pixelSize: Theme.fontSmall
        wrapMode: Text.Wrap
    }
}

