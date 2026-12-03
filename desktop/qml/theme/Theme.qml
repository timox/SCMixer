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
    readonly property string badgeSourceIcon: "#c5edcd"
    readonly property string badgeSourceFill: "#293e31"
    readonly property string badgeSourceBorder: "#7baa86"
    readonly property string badgeOutputIcon: "#f4d0e3"
    readonly property string badgeOutputFill: "#44303e"
    readonly property string badgeOutputBorder: "#b68ba3"
    readonly property string badgeSynthIcon: "#c6e4ff"
    readonly property string badgeSynthFill: "#28394c"
    readonly property string badgeSynthBorder: "#7999b5"
    readonly property string badgeVstIcon: "#e6d6ff"
    readonly property string badgeVstFill: "#3d324c"
    readonly property string badgeVstBorder: "#a393b8"
    readonly property string badgeMergeIcon: "#ffd8ce"
    readonly property string badgeMergeFill: "#493531"
    readonly property string badgeMergeBorder: "#b68d80"
    readonly property string badgeGroupIcon: "#bce9e5"
    readonly property string badgeGroupFill: "#263f3e"
    readonly property string badgeGroupBorder: "#82aaa6"
    readonly property string badgeBusIcon: "#f6dda6"
    readonly property string badgeBusFill: "#403726"
    readonly property string badgeBusBorder: "#bca16c"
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

    function formatValue(value, unit, step) { return Format.formatValue(value, unit, step) }
    function formatBalance(value) { return Format.formatBalance(value) }
}
