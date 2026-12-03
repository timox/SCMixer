// Généré depuis design/tokens.json — ne pas éditer
pragma Singleton
import QtQml
import "ValueFormat.js" as Format

QtObject {
    id: theme
    readonly property string bg: "#171e25"
    readonly property string panel: "#212b35"
    readonly property string panel2: "#303e4b"
    readonly property string line: "#43525f"
    readonly property string text: "#d3dee6"
    readonly property string dim: "#a4b2be"
    readonly property string title: "#c3d0db"
    readonly property string accent: "#99c3cb"
    readonly property string sourceStrip: "#26333e"
    readonly property string outputStrip: "#293741"
    readonly property string dspHighlight: "#ffc46b"
    readonly property string dspHighlightBg: "#392e20"
    readonly property string ok: "#6cc08b"
    readonly property string warn: "#e0b354"
    readonly property string mute: "#d9645a"
    readonly property string meterBg: "#0f1114"
    readonly property string bandLow: "#d9845a"
    readonly property string bandMid: "#6cc08b"
    readonly property string bandHigh: "#5aa9e6"
    readonly property string preview: "#ffffff"
    readonly property string dynamics: warn
    readonly property var mixage: ({"label":"Mixage","color":"#92b0bc"})
    readonly property var traitements: ({"label":"Traitements","color":"#afa4c2"})
    readonly property var mesures: ({"label":"Mesures","color":"#94b2a5"})
    readonly property var session: ({"label":"Session","color":"#bca78e"})
    readonly property var diagnostic: ({"label":"Diagnostic","color":"#a3adba"})
    readonly property string dangerBg: "#3a1f1f"
    readonly property string cautionBg: "#33301f"
    readonly property alias onAccent: theme.valueOnAccent
    readonly property string valueOnAccent: "#101215"
    readonly property string meterLow: "#2f7a4c"
    readonly property string codeComment: "#8996a8"
    readonly property string codeString: "#a3d8a4"
    readonly property string codeNumber: "#efc889"
    readonly property string codeIdent: "#79c4f8"
    readonly property string surfaceBase: bg
    readonly property string surfacePanel: panel
    readonly property string surfaceRaised: panel2
    readonly property string textPrimary: text
    readonly property string textSecondary: dim
    readonly property string textTitle: title
    readonly property string controlBorder: line
    readonly property string focusRing: accent
    readonly property string selection: accent
    readonly property string stateOk: ok
    readonly property string stateWarn: warn
    readonly property string stateDanger: mute
    readonly property string signalPre: dim
    readonly property string signalPost: accent
    readonly property string recActive: mute
    readonly property string nodeSource: "#c5edcd"
    readonly property string nodeSourceBg: "#293e31"
    readonly property string nodeSourceLine: "#7baa86"
    readonly property string nodeOutput: "#f4d0e3"
    readonly property string nodeOutputBg: "#44303e"
    readonly property string nodeOutputLine: "#b68ba3"
    readonly property string nodeSynth: "#c6e4ff"
    readonly property string nodeSynthBg: "#28394c"
    readonly property string nodeSynthLine: "#7999b5"
    readonly property string nodeVst: "#e6d6ff"
    readonly property string nodeVstBg: "#3d324c"
    readonly property string nodeVstLine: "#a393b8"
    readonly property string nodeMerge: "#ffd8ce"
    readonly property string nodeMergeBg: "#493531"
    readonly property string nodeMergeLine: "#b68d80"
    readonly property string nodeGroup: "#bce9e5"
    readonly property string nodeGroupBg: "#263f3e"
    readonly property string nodeGroupLine: "#82aaa6"
    readonly property string nodeBus: "#f6dda6"
    readonly property string nodeBusBg: "#403726"
    readonly property string nodeBusLine: "#bca16c"
    readonly property string nodeGeneric: nodeSynth
    readonly property string nodeGenericBg: nodeSynthBg
    readonly property string nodeGenericLine: nodeSynthLine
    readonly property int fontPanelTitle: 17
    readonly property int fontTab: 14
    readonly property int fontSmall: 12
    readonly property int fontNormal: 13
    readonly property int fontTitle: 15
    readonly property string fontFamily: "sans-serif"
    readonly property int fontGraph: 10
    readonly property int fontCaption: 11
    readonly property int engineBarGap: 10
    readonly property int radiusHair: 1
    readonly property int radiusXs: 2
    readonly property int radiusSm: 3
    readonly property int radiusMd: 4
    readonly property int radiusLg: 5
    readonly property int radiusXl: 6
    readonly property int cellWidth: 108
    readonly property int dialSize: 52
    readonly property int cellWidthDense: 96
    readonly property int dialSizeDense: 44
    readonly property string nodeSourceGlyph: "M2 12h4l2-7 4 14 3-10 2 3h5"
    readonly property string nodeOutputGlyph: "M2 9h5l6-5v16l-6-5H2zm14-1q6 4 0 8"
    readonly property string nodeSynthGlyph: "M3 6h18M3 12h18M3 18h18M8 3v6m8 0v6m-7 0v6"
    readonly property string nodeVstGlyph: "M8 2v5m8-5v5M5 7h14v4a7 7 0 0 1-14 0zM12 18v4"
    readonly property string nodeMergeGlyph: "M2 5h4l8 7h8M2 19h4l8-7"
    readonly property string nodeGroupGlyph: "M2 5h6l2 2h12v13H2z"
    readonly property string nodeBusGlyph: "M2 8h20M2 16h20M5 5v6m14 2v6"
    readonly property string nodeGenericGlyph: nodeSynthGlyph

    function formatValue(value, unit, step) { return Format.formatValue(value, unit, step) }
    function formatBalance(value) { return Format.formatBalance(value) }
}
