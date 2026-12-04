import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme

ColumnLayout {
    id: view
    property string code: ""
    property var highlight: null
    readonly property var lines: code.split(/\r?\n/)
    spacing: Theme.graphControlGap

    function escaped(value) {
        return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
                    .replace(/\t/g, "    ").replace(/ /g, "&nbsp;")
    }
    function colored(line) {
        const pattern = /\/\/[^\n]*|"(?:\\.|[^"\\])*"|[~\\][A-Za-z_]\w*|\b(?:var|arg|if|true|false|nil)\b|\b[A-Z][A-Za-z0-9_]*\b|\b\d+(?:\.\d+)?\b/g
        let result = "", start = 0, match
        while ((match = pattern.exec(line)) !== null) {
            const token = match[0]
            const color = token.startsWith("//") ? Theme.codeComment
                        : token.startsWith('"') ? Theme.codeString
                        : /^\d/.test(token) ? Theme.codeNumber : Theme.codeIdent
            result += escaped(line.slice(start, match.index)) + '<span style="color:' + color + '">' + escaped(token) + '</span>'
            start = match.index + token.length
        }
        return result + escaped(line.slice(start))
    }

    ActionButton {
        label: qsTr("Copier")
        Layout.alignment: Qt.AlignRight
        enabled: view.code.length > 0
        onClicked: {
            copyBuffer.selectAll()
            copyBuffer.copy()
            copyBuffer.deselect()
        }
    }
    TextEdit {
        id: copyBuffer
        visible: false
        readOnly: true
        textFormat: TextEdit.PlainText
        text: view.code
    }
    ScrollView {
        id: scroll
        objectName: "code-scroll"
        Layout.fillWidth: true
        Layout.preferredHeight: listing.implicitHeight + horizontal.implicitHeight
        implicitWidth: 0
        contentWidth: listing.implicitWidth
        contentHeight: listing.implicitHeight
        clip: true
        ScrollBar.horizontal: ScrollBar { id: horizontal }
        ScrollBar.vertical.policy: ScrollBar.AlwaysOff
        Column {
            id: listing
            Repeater {
                model: view.lines
                delegate: Rectangle {
                    id: row
                    required property int index
                    required property string modelData
                    readonly property bool marked: !!view.highlight && index + 1 >= view.highlight.from && index + 1 <= view.highlight.to
                    objectName: "code-line-" + (index + 1)
                    implicitWidth: line.implicitWidth + Theme.graphSectionGap
                    width: implicitWidth
                    height: line.implicitHeight
                    color: "transparent"
                    Rectangle {
                        visible: row.marked
                        width: Math.max(scroll.availableWidth, row.width)
                        height: row.height
                        color: Theme.selectionZone3
                    }
                    Rectangle {
                        visible: row.marked
                        height: parent.height
                        width: Theme.radiusXs
                        color: Theme.accent
                    }
                    Row {
                        id: line
                        spacing: Theme.graphSectionGap
                        Text {
                            width: numberWidth.advanceWidth + Theme.graphControlGap
                            horizontalAlignment: Text.AlignRight
                            text: row.index + 1
                            font: numberWidth.font
                            color: Theme.textSecondary
                        }
                        TextEdit {
                            text: view.colored(row.modelData)
                            readOnly: true
                            selectByMouse: true
                            textFormat: TextEdit.RichText
                            wrapMode: TextEdit.NoWrap
                            font: numberWidth.font
                            color: Theme.text
                        }
                    }
                }
            }
        }
    }
    TextMetrics {
        id: numberWidth
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontSmall
        text: String(view.lines.length)
    }
}
