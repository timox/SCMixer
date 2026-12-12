pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"

// Sélecteur de couloir de la barre (design system, Couloirs § 10.2) : « Couloir : nom ▾ », puis une liste
// rangée par Sources / Bus / Sorties avec recherche, nombre d'étapes actives ou de couloirs reçus,
// « Masquer de cette liste… » et « Gérer les enchaînements… ».
ActionButton {
    id: selector
    required property var view
    readonly property var current: view.lanes.find(l => l.id === view.currentLane) ?? null
    objectName: "lane-selector"
    checkable: false
    text: view.chain ? qsTr("Enchaînement : %1").arg(view.chain.name) : qsTr("Couloir : %1 ▾").arg(current?.name ?? "—")
    Accessible.name: qsTr("Choisir le couloir affiché")
    Layout.minimumWidth: Theme.laneMapMenuWidth
    onClicked: popup.opened ? popup.close() : popup.open()

    Popup {
        id: popup
        objectName: "lane-selector-popup"
        y: selector.height + Theme.space1
        width: Math.max(selector.width, Theme.laneMapMenuWidth + Theme.space6)
        height: Math.min(contentColumn.implicitHeight + topPadding + bottomPadding, (selector.Window.height || 600) - selector.mapToItem(null, 0, 0).y - selector.height - Theme.space6)
        padding: Theme.space1
        onOpened: { search.text = ""; search.forceActiveFocus() }
        background: Rectangle {
            radius: Theme.radiusSmall
            color: Theme.bgRaised
            border.color: Theme.borderStrong
        }
        contentItem: ColumnLayout {
            id: contentColumn
            spacing: Theme.space1
            Styled.TextField {
                id: search
                objectName: "lane-selector-search"
                Layout.fillWidth: true
                placeholderText: qsTr("Filtrer les couloirs")
                Accessible.name: placeholderText
                Keys.onReturnPressed: {
                    const first = list.model.find(e => e.lane)
                    if (first) { selector.view.openLane(first.lane.id); popup.close() }
                }
            }
            ListView {
                id: list
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: contentHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: Styled.ScrollBar {}
                model: {
                    const q = search.text.trim().toLowerCase()
                    const all = selector.view.lanes.filter(l => l.kind !== "band" && (!q || (l.name || l.id).toLowerCase().includes(q)))
                    const shown = all.filter(l => selector.view.showListHidden || !selector.view.listHidden[l.id])
                    const entries = []
                    for (const kind of ["source", "bus", "output"]) {
                        const group = shown.filter(l => l.kind === kind)
                        const total = all.filter(l => l.kind === kind).length
                        if (!total) continue
                        const hidden = total - group.length
                        entries.push({title: ({source: qsTr("Sources"), bus: qsTr("Bus"), output: qsTr("Sorties")})[kind]
                                      + " · " + total + (hidden ? qsTr(" · %1 masquées").arg(hidden) : "")})
                        for (const lane of group) entries.push({lane})
                    }
                    return entries
                }
                delegate: AbstractButton {
                    id: entry
                    required property var modelData
                    width: ListView.view.width
                    height: modelData.lane ? Theme.controlHeight : Theme.controlHeight - Theme.space1
                    enabled: !!modelData.lane
                    objectName: modelData.lane ? "lane-selector-" + modelData.lane.id : ""
                    onClicked: { selector.view.openLane(modelData.lane.id); popup.close() }
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        enabled: !!entry.modelData.lane
                        onTapped: { selector.view.menuHost?.openLane(entry.modelData.lane.id, entry) }
                    }
                    background: Rectangle {
                        radius: Theme.radiusTag
                        color: entry.modelData.lane && (entry.hovered || entry.modelData.lane.id === selector.view.currentLane) ? Theme.accentFaint : "transparent"
                    }
                    contentItem: RowLayout {
                        spacing: Theme.space2
                        Text {
                            Layout.leftMargin: Theme.space2
                            Layout.fillWidth: true
                            text: entry.modelData.lane ? entry.modelData.lane.name : entry.modelData.title
                            elide: Text.ElideRight
                            color: !entry.modelData.lane ? Theme.textMuted
                                 : selector.view.listHidden[entry.modelData.lane.id] ? Theme.textDisabled : Theme.textPrimary
                            font.pixelSize: entry.modelData.lane ? Theme.fontCaption : Theme.fontMonoTiny
                            font.capitalization: entry.modelData.lane ? Font.MixedCase : Font.AllUppercase
                        }
                        Text {
                            Layout.rightMargin: Theme.space2
                            visible: !!entry.modelData.lane
                            text: entry.modelData.lane ? selector.view.laneCount(entry.modelData.lane.id) : ""
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.fontMonoTiny
                        }
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.borderHairline }
            ActionButton {
                objectName: "lane-selector-show-hidden"
                Layout.fillWidth: true
                variant: "subtle"
                text: selector.view.showListHidden ? qsTr("Cacher les couloirs masqués de la liste") : qsTr("Montrer les couloirs masqués de la liste")
                visible: Object.keys(selector.view.listHidden).length > 0
                onClicked: selector.view.showListHidden = !selector.view.showListHidden
            }
            ActionButton {
                objectName: "lane-selector-hide-current"
                Layout.fillWidth: true
                variant: "subtle"
                enabled: !!selector.current
                text: selector.current && selector.view.listHidden[selector.current.id] ? qsTr("Remettre « %1 » dans la liste").arg(selector.current.name)
                                                                                         : qsTr("Masquer « %1 » de cette liste").arg(selector.current?.name ?? "")
                onClicked: selector.view.setListHidden(selector.current.id, !selector.view.listHidden[selector.current.id])
            }
            ActionButton {
                objectName: "lane-selector-chains"
                Layout.fillWidth: true
                variant: "subtle"
                text: qsTr("Gérer les enchaînements…")
                onClicked: { popup.close(); selector.view.manageChains() }
            }
        }
    }
}
