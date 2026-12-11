pragma ComponentBehavior: Bound
import QtQuick
import SCMixer.Theme

// Bulle d'aide flottante (bas d'un canevas) : courtes indications, touches dans un cadre kbd.
// items : [{ keys: ["Alt", "←"], text: "déplacer" }, …]
Rectangle {
    id: bubble
    property var items: []
    implicitWidth: row.implicitWidth + 2 * Theme.space3
    implicitHeight: row.implicitHeight + 2 * Theme.space2
    radius: height / 2
    color: Theme.bgRaised
    border.color: Theme.borderStrong
    Accessible.role: Accessible.StaticText
    Accessible.name: items.map(item => item.keys.join("+") + " " + item.text).join(" · ")

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.space3
        Repeater {
            model: bubble.items
            delegate: Row {
                id: hint
                required property var modelData
                spacing: Theme.space1
                Repeater {
                    model: hint.modelData.keys
                    delegate: Rectangle {
                        required property string modelData
                        anchors.verticalCenter: parent.verticalCenter
                        implicitWidth: Math.max(implicitHeight, key.implicitWidth + 2 * Theme.space1)
                        implicitHeight: key.implicitHeight + Theme.space1
                        radius: Theme.radiusTag
                        color: Theme.bgInset
                        border.color: Theme.borderStrong
                        Text {
                            id: key
                            anchors.centerIn: parent
                            text: parent.modelData
                            color: Theme.textPrimary
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoSmall
                        }
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: hint.modelData.text
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontSmall
                }
            }
        }
    }
}
