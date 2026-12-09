import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../panels"

ColumnLayout {
    id: table
    required property var rows
    required property string selectedPath
    required property string sourceName
    required property string insertionProblem
    required property bool editable
    required property var collapsed
    required property string query
    signal scan()
    signal choose(string path)
    signal insert(string path)
    signal exclude(var effect)
    signal toggleGroup(string key)
    readonly property bool compact: width < Theme.graphCompactWidth
    readonly property real gap: Theme.graphSectionGap
    readonly property real stateWidth: Theme.fontSmall * 5
    readonly property real actionWidth: compact ? Theme.listGroupHeight : Math.min(width * 0.30, Theme.cellWidth * 2)
    // Share exact widths with headers and delegates. Nested layouts otherwise claim
    // stretch space for their state label even when its preferred width is fixed.
    readonly property real textWidth: Math.max(0, (width - 2 * Theme.space5 - stateWidth
        - actionWidth - (compact ? 2 : 3) * gap) / (compact ? 1 : 2))
    spacing: Theme.graphControlGap

    function reason(effect) {
        if (!effect || effect.header) return qsTr("Choisissez un effet")
        return effect.status && effect.status !== "ready" ? effect.status : insertionProblem
    }
    function chooseAt(index) {
        list.currentIndex = index
        choose(rows[index].path)
        list.forceActiveFocus()
    }
    function move(step) {
        const previous = rows.findIndex(row => row.path === selectedPath)
        let i = previous < 0 ? (step > 0 ? 0 : rows.length - 1) : previous + step
        while (i >= 0 && i < rows.length && rows[i].header) i += step
        if (i >= 0 && i < rows.length) chooseAt(i)
    }
    function openMenu(item, effect) {
        menu.effect = effect
        menu.popup(item, 0, item.height)
    }

    Styled.Menu {
        id: menu
        property var effect: null
        MenuItem {
            visible: table.compact
            height: visible ? implicitHeight : 0
            text: table.sourceName ? qsTr("Insérer dans %1").arg(table.sourceName) : qsTr("Insérer")
            enabled: !table.reason(menu.effect)
            onTriggered: table.insert(menu.effect.path)
        }
        MenuItem {
            visible: table.compact && !!table.reason(menu.effect)
            height: visible ? implicitHeight : 0
            enabled: false
            text: table.reason(menu.effect)
        }
        MenuItem {
            text: qsTr("Exclure…")
            enabled: table.editable
            onTriggered: table.exclude(menu.effect)
        }
    }

    component Caption: Label {
        color: Theme.textSecondary
        font.pixelSize: Theme.fontCaption
        font.capitalization: Font.AllUppercase
        font.letterSpacing: Theme.radiusHair
        elide: Text.ElideRight
    }
    RowLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.leftMargin: Theme.space5
        Layout.rightMargin: Theme.space5
        spacing: table.gap
        Caption { Layout.preferredWidth: table.textWidth; Layout.maximumWidth: table.textWidth; text: qsTr("Effet") }
        Caption { objectName: "vst-location-heading"; Layout.preferredWidth: table.textWidth; Layout.maximumWidth: table.textWidth; visible: !table.compact; text: qsTr("Emplacement") }
        Caption { objectName: "vst-state-heading"; Layout.preferredWidth: table.stateWidth; text: qsTr("État") }
        Caption { Layout.preferredWidth: table.actionWidth; text: table.compact ? "" : qsTr("Actions") }
    }

    ListView {
        id: list
        objectName: "vst-effects"
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        model: table.rows
        activeFocusOnTab: true
        keyNavigationEnabled: false
        ScrollBar.vertical: ScrollBar {}
        Keys.onDownPressed: table.move(1)
        Keys.onUpPressed: table.move(-1)
        Keys.onReturnPressed: {
            const effect = table.rows.find(row => row.path === table.selectedPath)
            if (effect && !table.reason(effect)) table.insert(effect.path)
        }
        Keys.onDeletePressed: {
            const effect = table.rows.find(row => row.path === table.selectedPath)
            if (effect && table.editable) table.exclude(effect)
        }
        delegate: Loader {
            id: delegate
            required property var modelData
            required property int index
            property var effect: modelData
            width: list.width
            height: modelData.header ? Theme.listGroupHeight : Theme.listRowHeight
            sourceComponent: modelData.header ? groupDelegate : effectDelegate
            Component {
                id: groupDelegate
                Rectangle {
                    color: Theme.bgPanel
                    Accessible.role: Accessible.Button
                    Accessible.name: groupCaption.text
                    Accessible.onPressAction: table.toggleGroup(delegate.effect.key)
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.space5
                        spacing: table.gap
                        Label {
                            color: Theme.textSecondary
                            text: !table.query.trim() && table.collapsed.includes(delegate.effect.key) ? "▸" : "▾"
                        }
                        Label {
                            id: groupCaption
                            text: delegate.effect.group || qsTr("Racine du dossier VST3")
                            color: Theme.textStrong
                            font.pixelSize: Theme.fontSmall
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            Layout.maximumWidth: parent.width - groupCount.implicitWidth - Theme.listRowHeight
                        }
                        Label { id: groupCount; color: Theme.textSecondary; text: "· " + delegate.effect.count }
                        Item { Layout.fillWidth: true }
                    }
                    TapHandler { onTapped: table.toggleGroup(delegate.effect.key) }
                }
            }
            Component {
                id: effectDelegate
                Rectangle {
                    id: strip
                    readonly property var effect: delegate.effect
                    readonly property bool selected: table.selectedPath === effect.path
                    readonly property bool showActions: selected || hover.hovered
                    color: selected ? Theme.selectionZone3 : hover.hovered ? Theme.bgRaised : Theme.bgSurface
                    Accessible.role: Accessible.ListItem
                    Accessible.name: effect.name
                    Accessible.description: effect.path
                    Accessible.selected: selected
                    Accessible.onPressAction: table.chooseAt(delegate.index)
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: Theme.radiusHair; color: Theme.borderStrong }
                    Rectangle { height: parent.height; width: Theme.selectionBarWidth; color: Theme.accent; visible: strip.selected }
                    HoverHandler { id: hover }
                    TapHandler { onTapped: table.chooseAt(delegate.index) }
                    DragHandler { id: drag; target: null }
                    Drag.active: drag.active
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.CopyAction
                    Drag.mimeData: ({"application/x-scmixer-vst3-path": effect.path})
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.space5
                        anchors.rightMargin: Theme.space5
                        spacing: table.gap
                        RowLayout {
                            Layout.preferredWidth: table.textWidth
                            Layout.minimumWidth: table.textWidth
                            Layout.maximumWidth: table.textWidth
                            spacing: table.gap
                            GraphBadge { kind: "vst" }
                            Label {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                objectName: "vst-effect-name"
                                elide: Text.ElideRight
                                color: Theme.textPrimary
                                font.pixelSize: Theme.fontNormal
                                text: strip.effect.name
                                HoverHandler { id: nameHover }
                                Styled.ToolTip.visible: nameHover.hovered
                                Styled.ToolTip.text: table.compact ? strip.effect.name + "\n" + strip.effect.path : strip.effect.name
                            }
                        }
                        Label {
                            Layout.preferredWidth: table.textWidth
                            Layout.minimumWidth: table.textWidth
                            Layout.maximumWidth: table.textWidth
                            objectName: "vst-effect-location"
                            visible: !table.compact
                            color: Theme.textSecondary
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoNormal
                            elide: Text.ElideLeft
                            text: (strip.effect.root ? "…\\" : "") + strip.effect.location
                            HoverHandler { id: pathHover }
                            Styled.ToolTip.visible: pathHover.hovered
                            Styled.ToolTip.text: strip.effect.path
                        }
                        RowLayout {
                            objectName: "vst-effect-state"
                            Layout.preferredWidth: table.stateWidth
                            Layout.maximumWidth: table.stateWidth
                            spacing: Theme.graphControlGap
                            Rectangle {
                                width: Theme.graphPinSize
                                height: width
                                radius: width / 2
                                color: !strip.effect.status || strip.effect.status === "ready" ? Theme.ok : Theme.textSecondary
                            }
                            Label {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                color: Theme.textSecondary
                                font.pixelSize: Theme.fontSmall
                                elide: Text.ElideRight
                                text: !strip.effect.status || strip.effect.status === "ready" ? qsTr("Prêt") : strip.effect.status
                            }
                        }
                        Item {
                            Layout.preferredWidth: table.actionWidth
                            Layout.fillHeight: true
                            Loader {
                                anchors.fill: parent
                                active: strip.showActions
                                sourceComponent: RowLayout {
                                    spacing: Theme.graphControlGap
                                    Item {
                                        Layout.fillWidth: true
                                        implicitHeight: primary.implicitHeight
                                        visible: !table.compact
                                        ActionButton {
                                            id: primary
                                            objectName: "vst-insert-action"
                                            anchors.fill: parent
                                            checked: true
                                            enabled: !table.reason(strip.effect)
                                            label: table.sourceName ? qsTr("Insérer dans %1").arg(table.sourceName) : qsTr("Insérer")
                                            contentItem: Text {
                                                text: primary.label
                                                color: Theme.onAccent
                                                font.pixelSize: Theme.fontSmall
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                                elide: Text.ElideRight
                                            }
                                            Accessible.description: table.reason(strip.effect)
                                            onClicked: table.insert(strip.effect.path)
                                        }
                                        HoverHandler { id: primaryHover }
                                        Styled.ToolTip.visible: primaryHover.hovered || primary.activeFocus
                                        Styled.ToolTip.text: table.reason(strip.effect) || primary.label
                                    }
                                    ActionButton {
                                        objectName: "vst-effect-menu"
                                        label: "⋯"
                                        Accessible.name: qsTr("Actions pour %1").arg(strip.effect.name)
                                        onClicked: table.openMenu(this, strip.effect)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        ColumnLayout {
            anchors.centerIn: parent
            width: parent.width
            visible: list.count === 0
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                color: Theme.textSecondary
                wrapMode: Text.Wrap
                text: table.query.trim() ? qsTr("Aucun effet ne correspond à « %1 »").arg(table.query.trim()) : qsTr("Aucun effet analysé")
            }
            ActionButton {
                Layout.alignment: Qt.AlignHCenter
                visible: !table.query.trim()
                enabled: table.editable
                label: qsTr("Analyser les dossiers")
                onClicked: table.scan()
            }
        }
    }
}
