pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

ColumnLayout {
    id: editor
    required property string port
    required property var reference
    required property var choices
    signal edited(var reference)
    signal invalid(string message)
    Label {
        Layout.fillWidth: true
        text: editor.port
        color: Theme.textStrong
    }
    Styled.ComboBox {
        id: choice
        Layout.fillWidth: true
        textRole: "label"
        model: editor.choices.concat([{label:qsTr("Constante explicite"),ref:null}])
        currentIndex: editor.reference?.constant ? editor.choices.length : editor.choices.findIndex(c=>JSON.stringify(c.ref)===JSON.stringify(editor.reference))
        displayText: currentIndex < 0 ? qsTr("Choisir une référence") : currentText
        onActivated: if (currentIndex < editor.choices.length) editor.edited(editor.choices[currentIndex].ref)
    }
    RowLayout {
        Layout.fillWidth: true
        visible: choice.currentIndex === editor.choices.length
        Styled.TextField {
            id: literal
            Layout.fillWidth: true
            placeholderText: qsTr('{"type":"real","value":…}')
            text: editor.reference?.constant ? JSON.stringify(editor.reference.constant) : ""
        }
        ActionButton {
            text: qsTr("Appliquer")
            onClicked: {
                try { editor.edited({constant:JSON.parse(literal.text)}) }
                catch (e) { editor.invalid(qsTr("Constante JSON non valide.")) }
            }
        }
    }
}
