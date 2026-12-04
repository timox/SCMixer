import QtQuick
import "../controls"

DspGraph {
    required property var sheet
    library: sheet.dspLibrary
    synthDef: sheet.graphName
}
