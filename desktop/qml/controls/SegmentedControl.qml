pragma ComponentBehavior: Bound
import QtQuick
import SCMixer.Style as Styled
import SCMixer.Theme

// Contrôle segmenté : cadre en creux, segment actif en accentFaint avec texte accent.
// Le choix affiché suit currentIndex ; un clic ou les flèches émettent activated(index).
Rectangle {
    id: control
    property var model: []
    property int currentIndex: -1
    property var segmentNames: []
    property string accessibleName: ""
    signal activated(int index)
    function itemAt(i) { return segments.itemAt(i) }

    implicitWidth: row.implicitWidth + 2 * Theme.space1
    implicitHeight: Theme.segmentedHeight
    color: Theme.bgInset
    border.color: Theme.borderStrong
    radius: Theme.radiusControl
    Accessible.role: Accessible.PageTabList
    Accessible.name: accessibleName

    Row {
        id: row
        anchors.centerIn: parent
        Repeater {
            id: segments
            model: control.model
            delegate: Styled.Button {
                required property int index
                required property var modelData
                variant: "segment"
                objectName: control.segmentNames[index] ?? ""
                text: modelData
                checkable: true
                checked: index === control.currentIndex
                Accessible.role: Accessible.PageTab
                Accessible.selected: checked
                // Le clic coche le segment ; l'état affiché revient aussitôt à currentIndex.
                onClicked: {
                    checked = Qt.binding(() => index === control.currentIndex)
                    control.activated(index)
                }
                Keys.onRightPressed: step(1)
                Keys.onLeftPressed: step(-1)
                function step(delta) {
                    const target = (index + delta + segments.count) % segments.count
                    control.activated(target)
                    segments.itemAt(target).forceActiveFocus(Qt.TabFocusReason)
                }
            }
        }
    }
}
