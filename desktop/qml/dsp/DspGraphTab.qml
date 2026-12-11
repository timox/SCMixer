import QtQuick
import "../controls"

DspGraph {
    required property var sheet
    library: sheet.dspLibrary
    synthDef: sheet.graphName
    scope: sheet.stageRef.scope
    stageName: sheet.stageRef.stage
    stageLabels: ({[stageName]: sheet.descriptors.label})
    availableRanges: sheet.implementation?.sourceRanges || []
}
