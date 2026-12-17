import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme

ColumnLayout {
    id: view
    property string code: ""
    property string heading: ""
    property int firstLine: 1
    property var sourceNumbers: []
    property var highlight: null
    readonly property var lines: code.split(/\r?\n/)
    spacing: Theme.graphControlGap
    function lineOffset(index) {
        const row = lineRepeater.itemAt(index)
        return row ? scroll.y + row.y : 0
    }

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

    RowLayout {
        Layout.fillWidth: true
        Label {
            Layout.fillWidth: true
            text: view.heading
            font.weight: Font.DemiBold
            color: Theme.textSecondary
            elide: Text.ElideRight
        }
        ActionButton {
            objectName: "copy-code"
            label: feedback.running ? qsTr("Code copié") : qsTr("Copier le code")
            enabled: view.code.length > 0
            onClicked: {
                copyBuffer.selectAll()
                copyBuffer.copy()
                copyBuffer.deselect()
                feedback.restart()
            }
            Timer { id: feedback; interval: 1800 }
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
        ScrollBar.horizontal: ScrollBar {
            id: horizontal
            policy: scroll.contentWidth > scroll.availableWidth ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
        }
        ScrollBar.vertical.policy: ScrollBar.AlwaysOff
        Column {
            id: listing
            Repeater {
                id: lineRepeater
                model: view.lines
                delegate: Rectangle {
                    id: row
                    required property int index
                    required property string modelData
                    readonly property int lineNumber: view.sourceNumbers.length ? view.sourceNumbers[index] : view.firstLine + index
                    readonly property bool marked: lineNumber > 0 && !!view.highlight && lineNumber >= view.highlight.from && lineNumber <= view.highlight.to
                    objectName: "code-line-" + lineNumber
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
                        width: Theme.markerWidth
                        color: Theme.accent
                    }
                    Row {
                        id: line
                        spacing: Theme.graphSectionGap
                        Text {
                            width: numberWidth.advanceWidth + Theme.graphControlGap
                            horizontalAlignment: Text.AlignRight
                            text: row.lineNumber > 0 ? row.lineNumber : ""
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
                            color: Theme.textPrimary
                        }
                    }
                }
            }
        }
    }
    TextMetrics {
        id: numberWidth
        font.family: Theme.fontMono
        font.pixelSize: Theme.fontCode
        text: String(view.sourceNumbers.length ? Math.max(...view.sourceNumbers) : view.firstLine + view.lines.length - 1)
    }
}
