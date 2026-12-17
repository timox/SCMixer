import QtQuick
import QtCore
import "DspSheetModel.js" as Model

QtObject {
    property var dspLibrary: null
    property var descriptors: ({})
    property var value: ({})
    property var context: ({})
    property var docs: []
    property string stage: ""
    property var dspTarget: null
    property var appliedVariant: null
    property bool openOnGraph: false
    property bool copyRequested: false
    property var hoveredRow: null
    property string hoveredControl: ""
    property url notesLocation: String(StandardPaths.writableLocation(StandardPaths.AppLocalDataLocation)) + "/dsp-notes.ini"
    property string graphName: Model.graphName(implementation, appliedVariant, context.width)
    readonly property var stageRef: Model.stageRef(dspTarget, stage, implementation, graphName)
    readonly property string targetLabel: context.targetLabel || dspTarget?.displayName
        || (stageRef.scope === "output" && stageRef.target === "master" ? qsTr("Master")
            : stageRef.scope === "output" && stageRef.target === "cue" ? qsTr("Cue") : stageRef.target)
    readonly property var implementation: Model.implementation(descriptors, value, appliedVariant)
    readonly property var functions: Model.atWidth(implementation?.functions, context.width)
    readonly property var signatures: Model.atWidth(implementation?.calls, context.width)
    readonly property var localDocs: Model.linkedDocs(signatures, docs)
    readonly property var variantDrafts: new Map()
    readonly property bool hasVariants: !!dspLibrary && descriptors.variants === true && !!stage
        && (!!descriptors.effect || stageRef.scope === "source" || stageRef.scope === "output")
}
