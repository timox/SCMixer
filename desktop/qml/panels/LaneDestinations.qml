pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import SCMixer.Style as Styled
import SCMixer.Theme
import "../controls"
import "../dsp"
import "LanePresentation.js" as Presentation

Styled.Dialog {
    id: editor
    required property var controller
    required property var lane
    readonly property int minimum: lane.kind === "output" ? 1 : controller.limits.minDestinations
    property var draft: []
    property double revision: 0
    property var rawLevels: ({})
    property var rawMaps: ({})
    property var invalidLevels: ({})
    function needsMap(d) {
        return d.kind === "lane" && (controller.circuitMode || lane.kind === "bus" || controller.lanes.find(l => l.id === d.laneId)?.kind === "bus");
    }
    property string targetId: ""
    title: qsTr("Routage du couloir · %1").arg(lane.name)
    anchors.centerIn: Overlay.overlay
    height: Math.min(430, Overlay.overlay ? Overlay.overlay.height - 16 : 430)
    footer: Styled.DialogButtonBox {
        ActionButton {
            objectName: "lane-save-destinations"
            variant: "primary"
            text: qsTr("Appliquer les destinations")
            enabled: editor.controller.editable && editor.lane.revision === editor.revision && editor.draft.length >= editor.minimum && !Object.keys(editor.invalidLevels).length && editor.draft.every(d => !editor.needsMap(d) || d.channelMap?.length) && JSON.stringify(editor.draft) !== JSON.stringify((editor.lane.destinations || []).map(Presentation.destination))
            onClicked: {
                editor.controller.setDestinations(editor.lane, editor.draft, false);
                editor.close();
            }
        }
        ActionButton { text: qsTr("Annuler"); DialogButtonBox.buttonRole: DialogButtonBox.RejectRole }
    }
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
            model: {
                const targets = editor.lane.destinationTargets || []
                if (!editor.targetId) return targets
                return Array.from(targets).sort((a,b) => Number(b.laneId === editor.targetId) - Number(a.laneId === editor.targetId))
            }
            delegate: ColumnLayout {
                id: choice
                required property var modelData
                readonly property int indexInDraft: editor.index(modelData)
                readonly property var value: editor.draft[indexInDraft]
                readonly property string reason: modelData.reason || (indexInDraft >= 0 && editor.draft.length <= editor.minimum ? qsTr("Conserver une destination") : "")
                width: ListView.view.width
            HoverHandler { id: reasonHover }
            ToolTip.visible: reasonHover.hovered && !!choice.reason
            ToolTip.text: choice.reason || ""
                Styled.CheckBox {
                    objectName: "lane-dest-" + Presentation.destinationId(choice.modelData)
                    Layout.fillWidth: true
                    text: Presentation.destinationName(choice.modelData, editor.controller.lanes)
                    checked: choice.indexInDraft >= 0
                    enabled: editor.controller.editable && !choice.reason && choice.modelData.allowed !== false
                    onClicked: {
                        if (choice.indexInDraft < 0) {
                            const send = Presentation.destination(choice.modelData);
                            if (editor.needsMap(choice.modelData))
                                send.channelMap = Presentation.defaultPairs(editor.lane.width, choice.modelData.width);
                            editor.draft = editor.draft.concat([send]);
                        } else {
                            const key = Presentation.destinationId(choice.modelData);
                            for (const fields of [editor.rawMaps, editor.rawLevels])
                                delete fields[key];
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
                LaneChannelField {
                    id: channels
                    visible: choice.indexInDraft >= 0 && editor.needsMap(choice.modelData)
                    Layout.fillWidth: true
                    objectName: "lane-map-" + Presentation.destinationId(choice.modelData)
                    sourceWidth: editor.lane.width
                    targetWidth: choice.modelData.width
                    targetName: Presentation.destinationName(choice.modelData, editor.controller.lanes)
                    color: sendSheet.highlightedKeys.includes("channelMap") ? Theme.focusRing : Theme.textPrimary
                    HoverHandler {
                        onHoveredChanged: sendSheet.highlightControl("channelMap", hovered)
                    }
                    text: editor.rawMaps[Presentation.destinationId(choice.modelData)] ?? Presentation.formatPairs(choice.value?.channelMap)
                    onTextEdited: {
                        editor.rawMaps = Object.assign({}, editor.rawMaps, {
                            [Presentation.destinationId(choice.modelData)]: text
                        });
                        editor.edit(choice.modelData, {channelMap: channels.parse(text) || []});
                    }
                }
                Label {
                    visible: channels.visible
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    font.pixelSize: Theme.fontCaption
                    color: channels.pairs ? Theme.textSecondary : Theme.stateDangerText
                    text: channels.hint
                }
                Label {
                    visible: choice.indexInDraft >= 0 && !editor.needsMap(choice.modelData) && choice.modelData.kind === "lane"
                    text: qsTr("Mix stéréo · 1:1, 2:2 · fixe")
                    color: Theme.textSecondary
                }
                RowLayout {
                    visible: choice.indexInDraft >= 0
                    ValueField {
                        id: gain
                        objectName: "lane-level-" + Presentation.destinationId(choice.modelData)
                        unit: "dB"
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
                    Styled.CheckBox {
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

    }
}
