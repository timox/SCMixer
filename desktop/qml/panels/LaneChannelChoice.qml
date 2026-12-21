import QtQuick
import SCMixer.Style as Styled

// Les indices du couloir suivent l’ordre des entrées choisi dans Mixage.
Styled.ComboBox {
    id: choice
    required property var controller
    required property var lane
    required property var channels
    property string probePoint: ""
    property int fixedWidth: 0
    signal chosen(var selection)
    readonly property var choices: {
        const items = []
        if (!lane) return items
        if (!fixedWidth) items.push({label: qsTr("Tous les canaux"), range: null})
        for (const n of fixedWidth ? [fixedWidth] : [2, 1]) {
            const labels = controller.channelLabels(lane, n, probePoint)
            for (let i = 0; i < labels.length; ++i)
                items.push({label: labels[i], range: {first: i + 1, width: n}})
        }
        return items
    }
    readonly property int confirmed: choices.findIndex(item =>
        item.range?.first === channels?.first && item.range?.width === channels?.width)
    model: choices.map(item => item.label)
    currentIndex: confirmed
    onActivated: index => {
        currentIndex = Qt.binding(() => confirmed)
        if (index !== confirmed && choices[index]) chosen(choices[index].range)
    }
}
