import QtQuick
import QtQuick.Controls
import SCMixer.Style as Styled
import SCMixer.Theme
import "../espace"

CommandePanneau {
    id: view
    DspSheetContext { id: model }
    property alias dspLibrary: model.dspLibrary
    readonly property alias sheet: model
    property alias descriptors: model.descriptors
    property alias value: model.value
    property alias context: model.context
    property alias docs: model.docs
    property alias openOnGraph: model.openOnGraph
    property alias graphName: model.graphName
    property alias appliedVariant: model.appliedVariant
    property alias dspTarget: model.dspTarget
    property alias stage: model.stage
    property alias notesLocation: model.notesLocation
    property alias hoveredControl: model.hoveredControl
    property alias signatures: model.signatures
    property alias hasVariants: model.hasVariants
    property alias stageRef: model.stageRef
    readonly property bool available: !!model.implementation
    readonly property string implementationKey: model.stageRef.model
    readonly property string targetId: model.stageRef.target
    readonly property var highlightedKeys: model.hoveredRow?.keys || []
    property var popup: null
    objectName: "toggle-dsp-implementation"
    implicitHeight: 28
    implicitWidth: 32 + (hasVariants ? 28 : 0)
    padding: 0
    rightPadding: hasVariants ? 28 : 0
    Accessible.name: qsTr("Fiche DSP — %1").arg(descriptors.label || implementationKey)
    Styled.ToolTip.text: Accessible.name
    Styled.ToolTip.visible: (hovered && !duplicate.hovered) || visualFocus
    Styled.ToolTip.delay: 450
    contentItem: Item {
        Rectangle {
            anchors.centerIn: parent
            width: 12
            height: 15
            radius: Theme.radiusTag
            color: "transparent"
            border.color: view.hovered || view.visualFocus ? Theme.textPrimary : Theme.textSecondary
            Column {
                anchors.centerIn: parent
                spacing: 2
                Rectangle { width: 6; height: 1; color: parent.parent.border.color }
                Rectangle { width: 4; height: 1; color: parent.parent.border.color }
            }
        }
    }
    CommandePanneau {
        id: duplicate
        objectName: "duplicate-synthdef"
        visible: view.hasVariants
        enabled: !view.popup || !view.popup.visible
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        width: 28
        height: parent.height
        text: "⧉"
        Accessible.name: qsTr("Dupliquer ce traitement")
        Styled.ToolTip.visible: hovered
        Styled.ToolTip.text: Accessible.name
        onClicked: { view.openDspSheet(true) }
    }

    onGraphNameChanged: if (popup?.visible) popup.close()
    onTargetIdChanged: if (popup?.visible) popup.close()
    onStageChanged: if (popup?.visible) popup.close()
    onImplementationKeyChanged: if (popup?.visible) popup.close()
    onClicked: openDspSheet(false)
    function openDspSheet(copy) {
        model.copyRequested = copy === true
        if (dspLibrary?.sheetRequested) {
            dspLibrary.sheetRequested({origin: view, sheet: model, stageRef, descriptors, value, context, dspTarget, docs,
                                       appliedVariant, openOnGraph, copyRequested: model.copyRequested})
            return
        }
        openDetached()
    }
    function openDetached() {
        if (!popup) popup = windowFactory.createObject(view)
        if (popup.visible) { popup.close(); return }
        popup.show()
        popup.requestActivate()
    }
    function highlightControl(key, active) {
        if (active || model.hoveredControl === key) model.hoveredControl = active ? key : ""
    }
    Component { id: windowFactory; DspSheetWindow { sheet: model; transientParent: view.Window.window } }
}
