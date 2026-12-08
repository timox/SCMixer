pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"
import "LanePresentation.js" as Presentation

Dialog {
    id: editor
    required property var controller
    required property var lane
    property var draft: []
    property double revision: 0
    property var rawLevels: ({})
    property var rawMaps: ({})
    property var invalidLevels: ({})
    function needsMap(d) {
        return d.kind === "lane" && (lane.kind === "bus" || controller.lanes.find(l => l.id === d.laneId)?.kind === "bus");
    }
    title: qsTr("Destinations · %1").arg(lane.name)
    modal: true
    anchors.centerIn: Overlay.overlay
    width: Math.min(430, Overlay.overlay ? Overlay.overlay.width - 16 : 430)
    height: Math.min(430, Overlay.overlay ? Overlay.overlay.height - 16 : 430)
    standardButtons: Dialog.Cancel
    function index(d) {
        return draft.findIndex(item => Presentation.destinationId(item) === Presentation.destinationId(d));
    }
    function edit(d, patch) {
        draft = draft.map(item => Presentation.destinationId(item) === Presentation.destinationId(d) ? Object.assign({}, item, patch) : item);
    }
    function setInvalid(d, on) {
        const keys = Object.assign({}, invalidLevels), id = Presentation.destinationId(d);
        if (on)
            keys[id] = true;
        else
            delete keys[id];
        invalidLevels = keys;
    }
    onOpened: {
        draft = (lane.destinations || []).map(Presentation.destination);
        revision = lane.revision;
        invalidLevels = ({});
        rawMaps = ({});
        rawLevels = ({});
    }
    ColumnLayout {
        anchors.fill: parent
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 6
            model: editor.lane.destinationTargets || []
            delegate: ColumnLayout {
                id: choice
                required property var modelData
                readonly property int indexInDraft: editor.index(modelData)
                readonly property var value: editor.draft[indexInDraft]
                readonly property string reason: modelData.reason || (indexInDraft >= 0 && editor.draft.length <= editor.controller.limits.minDestinations ? qsTr("Conserver une destination") : "")
                width: ListView.view.width
            HoverHandler { id: reasonHover }
            ToolTip.visible: reasonHover.hovered && !!choice.reason
            ToolTip.text: choice.reason || ""
                CheckBox {
                    objectName: "lane-dest-" + Presentation.destinationId(choice.modelData)
                    Layout.fillWidth: true
                    text: Presentation.destinationName(choice.modelData, editor.controller.lanes)
                    checked: choice.indexInDraft >= 0
                    enabled: editor.controller.editable && !choice.reason && choice.modelData.allowed !== false
                    onClicked: {
                        if (choice.indexInDraft < 0)
                            editor.draft = editor.draft.concat([Presentation.destination(choice.modelData)]);
                        else {
                            editor.draft = editor.draft.filter(item => Presentation.destinationId(item) !== Presentation.destinationId(choice.modelData));
                            editor.setInvalid(choice.modelData, false);
                        }
                    }
                }
                Label {
                    visible: !!choice.reason
                    text: choice.reason
                    color: Theme.textSecondary
                    font.pixelSize: Theme.fontCaption
                }
                Styled.TextField {
                    visible: choice.indexInDraft >= 0 && editor.needsMap(choice.modelData)
                    font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                    Layout.fillWidth: true
                    placeholderText: qsTr("Canaux source → destination (1→1, 2→2)")
                    Accessible.name: placeholderText
                    color: sendSheet.highlightedKeys.includes("channelMap") ? Theme.focusRing : Theme.textPrimary
                    HoverHandler {
                        onHoveredChanged: sendSheet.highlightControl("channelMap", hovered)
                    }
                    text: editor.rawMaps[Presentation.destinationId(choice.modelData)] ?? Presentation.formatPairs(choice.value?.channelMap)
                    onTextEdited: {
                        editor.rawMaps = Object.assign({}, editor.rawMaps, {
                            [Presentation.destinationId(choice.modelData)]: text
                        });
                        const map = Presentation.parsePairs(text, editor.lane.width, choice.modelData.width);
                        editor.edit(choice.modelData, {
                            channelMap: map || []
                        });
                    }
                }
                RowLayout {
                    visible: choice.indexInDraft >= 0
                    Label {
                        visible: gain.visible
                        text: "dB"
                        color: Theme.textSecondary
                    }
                    Styled.TextField {
                        id: gain
                        font.family: Theme.fontMono; font.pixelSize: Theme.fontMonoNormal
                        color: sendSheet.highlightedKeys.includes("levelDb") ? Theme.focusRing : Theme.textPrimary
                        HoverHandler {
                            onHoveredChanged: sendSheet.highlightControl("levelDb", hovered)
                        }
                        visible: true
                        Layout.preferredWidth: 76
                        Accessible.name: qsTr("Niveau en dB")
                        text: editor.rawLevels[Presentation.destinationId(choice.modelData)] ?? (Number.isFinite(choice.value?.levelDb) ? String(choice.value.levelDb) : "")
                        onTextEdited: {
                            editor.rawLevels = Object.assign({}, editor.rawLevels, {
                                [Presentation.destinationId(choice.modelData)]: text
                            });
                            const n = Number(text.trim().replace(",", "."));
                            const invalid = !text.trim() || !Number.isFinite(n);
                            editor.setInvalid(choice.modelData, invalid);
                            if (!invalid)
                                editor.edit(choice.modelData, {
                                    levelDb: n
                                });
                        }
                    }
                    CheckBox {
                        visible: true
                        palette.windowText: sendSheet.highlightedKeys.includes("mute") ? Theme.focusRing : Theme.textPrimary
                        HoverHandler {
                            onHoveredChanged: sendSheet.highlightControl("mute", hovered)
                        }
                        text: qsTr("Muet")
                        checked: choice.value?.mute === true
                        onClicked: editor.edit(choice.modelData, {
                            mute: !choice.value.mute
                        })
                    }
                }
            }
        }
        DspSheetButton {
            id: sendSheet
            stage: editor.lane.kind === "output" ? "mx_output_writer" : "mx_lane_send"
            visible: !!editor.controller.parameters?.internalSynthDefs?.[stage]
            descriptors: editor.controller.parameters?.internalSynthDefs?.[stage] || ({})
            dspLibrary: editor.controller.dspLibrary
            dspTarget: ({
                    scope: "synthdef",
                    targetId: ""
                })
            context: ({
                    width: editor.lane.width,
                    targetLabel: editor.lane.name
                })
            onClicked: openDetached()
        }
        ActionButton {
            objectName: "lane-save-destinations"
            text: qsTr("Appliquer les destinations")
            enabled: editor.controller.editable && editor.lane.revision === editor.revision && editor.draft.length >= editor.controller.limits.minDestinations && !Object.keys(editor.invalidLevels).length && editor.draft.every(d => !editor.needsMap(d) || d.channelMap?.length) && JSON.stringify(editor.draft) !== JSON.stringify((editor.lane.destinations || []).map(Presentation.destination))
            onClicked: {
                editor.controller.setDestinations(editor.lane, editor.draft, false);
                editor.close();
            }
        }
    }
}
