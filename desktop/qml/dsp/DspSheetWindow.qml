import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import SCMixer.Theme
import "../controls"
ApplicationWindow {
    id: details
    required property var sheet
    property var store: null
    property var startEngineAction: null
    objectName: "dsp-dialog"
    flags: Qt.Window | Qt.WindowTitleHint | Qt.WindowSystemMenuHint | Qt.WindowCloseButtonHint | Qt.WindowMaximizeButtonHint
    minimumWidth: 430
    minimumHeight: 340
    width: 650
    height: 700
    color: Theme.bgSurface
    title: qsTr("Fiche DSP — %1").arg(sheet.descriptors.label || qsTr("SuperCollider"))
    palette: MixerPalette {}
    Shortcut { sequence: "Escape"; enabled: details.active; onActivated: details.close() }
    onClosing: {
        if (transientParent) transientParent.requestActivate()
        sheet.copyRequested = false
        sheet.hoveredRow = null
        sheet.hoveredControl = ""
        if (body.item) body.item.saveDraft()
    }
    Loader {
        id: body
        anchors.fill: parent
        anchors.margins: Theme.graphFramePadding
        active: details.visible
        sourceComponent: DspSheetView { sheet: details.sheet; store: details.store; startEngineAction: details.startEngineAction }
    }
}
