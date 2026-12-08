import QtQuick
import QtQuick.Layouts
import SCMixer.Theme
import SCMixer.Style as Styled

RowLayout {
    id: levels
    required property var descriptor
    required property var value
    required property var channels
    required property var meterModel
    property var dspView: null
    required property string faderName
    signal moved(real volume)
    spacing: 3
    Layout.minimumHeight: fader.implicitHeight
    Item {
        Layout.preferredWidth: 22; Layout.fillHeight: true
        Repeater {
            model: fader.levelAxis.ticks
            delegate: Text {
                required property real modelData
                anchors.right: parent.right
                y: fader.trackTop + fader.levelAxis.coordinate(modelData,0,fader.trackHeight) - height/2
                text: modelData === -60 ? "−∞" : String(modelData).replace("-","−")
                color: modelData === 0 ? Theme.textPrimary : Theme.textSecondary
                font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoSmall; font.weight: modelData === 0 ? Font.Medium : Font.Normal
            }
        }
    }
    Fader {
        id: fader
        objectName: levels.faderName
        Layout.fillHeight: true
        display: levels.descriptor.display || null
        label: levels.descriptor.label || ""
        enabled: levels.descriptor.key === "volume"
        from: levels.descriptor.min ?? 0; to: levels.descriptor.max ?? 1
        defaultValue: levels.descriptor["default"] ?? 0; unit: levels.descriptor.unit || ""
        confirmedValue: levels.value?.volume ?? 0
        onMoved: v => levels.moved(v)
        HoverHandler { onHoveredChanged: levels.dspView?.highlightControl("volume",hovered) }
        Rectangle {
            anchors.fill: parent; radius: Theme.radiusSmall; color: "transparent"
            visible: !!levels.dspView?.highlightedKeys.includes("volume"); border.color: Theme.dspHighlight
        }
    }
    ListView {
        Layout.fillHeight: true; Layout.fillWidth: true
        Layout.minimumWidth: 8; Layout.preferredWidth: contentWidth
        clip: true; orientation: ListView.Horizontal
        model: levels.channels; spacing: 3
        delegate: Item {
            required property var modelData
            width: 8; height: ListView.view.height
            Meter {
                objectName: "meter-" + modelData.id
                width: parent.width; height: fader.trackHeight; y: fader.trackTop
                channel: modelData.id
                meterModel: levels.meterModel
                HoverHandler { id: hover }
                Styled.ToolTip.visible: hover.hovered
                Styled.ToolTip.text: modelData.displayName || modelData.id
            }
        }
    }
}
