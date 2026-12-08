// Généré depuis design/tokens.json — ne pas éditer
pragma Singleton
import QtQml
import "ValueFormat.js" as Format

QtObject {
    id: theme
    property string density: "compact"
    readonly property string actionBorder: "#8294a4"
    readonly property string stateDangerText: "#f2a59c"
    readonly property string bgCanvas: "#10151a"
    readonly property string bgPanel: "#151b21"
    readonly property string bgSurface: "#1b232a"
    readonly property string bgRaised: "#212a33"
    readonly property string bgInset: "#0d1216"
    readonly property string bgHover: "#252f39"
    readonly property string bgSubtle: "#2a3540"
    readonly property string borderStrong: "#33404c"
    readonly property string borderHairline: "#26313b"
    readonly property string gridDot: "#2c3742"
    readonly property string textStrong: "#eef3f6"
    readonly property string textPrimary: "#d3dee6"
    readonly property string textSecondary: "#a4b2be"
    readonly property string textMuted: "#8f9eab"
    readonly property string textDisabled: "#5f6d7a"
    readonly property string accent: "#8fd3dc"
    readonly property string accentFaint: "#248fd3dc"
    readonly property string accentRing: "#478fd3dc"
    readonly property string dspHighlight: "#ffc46b"
    readonly property string dspHighlightBg: "#392e20"
    readonly property string ok: "#6cc08b"
    readonly property string okFaint: "#266cc08b"
    readonly property string warn: "#e0b354"
    readonly property string bypass: "#e0b354"
    readonly property string bypassFaint: "#26e0b354"
    readonly property string mute: "#e66767"
    readonly property string muteFaint: "#24e66767"
    readonly property string meterLow: "#199e70"
    readonly property string meterHot: "#c98500"
    readonly property string meterClip: mute
    readonly property string meterTrack: "#222c35"
    readonly property string bandLow: "#d9845a"
    readonly property string bandMid: "#6cc08b"
    readonly property string bandHigh: "#5aa9e6"
    readonly property string bandHighFaint: "#405aa9e6"
    readonly property string preview: "#ffffff"
    readonly property string dynamics: warn
    readonly property string dynamicsFaint: "#1fe0b354"
    readonly property var mixage: ({"label":"Mixage","color":"#92b0bc"})
    readonly property var traitements: ({"label":"Traitements","color":"#afa4c2"})
    readonly property var dictionnaire: ({"label":"Dictionnaire DSP","color":"#afa4c2"})
    readonly property var mesures: ({"label":"Mesures","color":"#94b2a5"})
    readonly property var session: ({"label":"Session","color":"#bca78e"})
    readonly property var effetsVst: ({"label":"Effets VST3","color":"#bea8c8"})
    readonly property var diagnostic: ({"label":"Diagnostic","color":"#a3adba"})
    readonly property string dangerBg: "#3a1f1f"
    readonly property string cautionBg: "#33301f"
    readonly property alias onAccent: theme.valueOnAccent
    readonly property string valueOnAccent: "#0c1215"
    readonly property string codeComment: "#8996a8"
    readonly property string codeString: "#a3d8a4"
    readonly property string codeNumber: "#efc889"
    readonly property string codeIdent: "#79c4f8"
    readonly property string controlBorder: "#7a8c9b"
    readonly property string focusRing: accent
    readonly property string selection: accent
    readonly property string signalPre: textSecondary
    readonly property string signalPost: accent
    readonly property string recActive: mute
    readonly property string sigAudio: "#63b3ff"
    readonly property string catSource: "#39c6b0"
    readonly property string catSourceBg: "#1f3a3d"
    readonly property string catSourceLine: "#2f8d81"
    readonly property string catStage: "#5aa9e6"
    readonly property string catStageBg: "#243644"
    readonly property string catStageLine: "#447aa4"
    readonly property string catPlugin: "#a78bfa"
    readonly property string catPluginBg: "#2f3247"
    readonly property string catPluginLine: "#7667b1"
    readonly property string catBus: "#e0b354"
    readonly property string catBusBg: "#373730"
    readonly property string catBusLine: "#9b8145"
    readonly property string catOut: "#6cc08b"
    readonly property string catOutBg: "#263938"
    readonly property string catOutLine: "#508969"
    readonly property string nodeMerge: "#ffd8ce"
    readonly property string nodeMergeBg: "#493531"
    readonly property string nodeMergeLine: "#b68d80"
    readonly property string nodeGroup: "#bce9e5"
    readonly property string nodeGroupBg: "#263f3e"
    readonly property string nodeGroupLine: "#82aaa6"
    readonly property string nodeGeneric: catStage
    readonly property string nodeGenericBg: catStageBg
    readonly property string nodeGenericLine: catStageLine
    readonly property string selectionZone1: "#0d8fd3dc"
    readonly property string selectionZone2: "#148fd3dc"
    readonly property string selectionZone3: "#218fd3dc"
    readonly property string selectionZone4: "#3d8fd3dc"
    readonly property string busLane: "#1ae0b354"
    readonly property string bandLowMid: "#d6b35c"
    readonly property string bandHighMid: "#4fb5ae"
    readonly property string bandAir: "#9b8fe0"
    readonly property string fontSans: "IBM Plex Sans"
    readonly property string fontMono: "IBM Plex Mono"
    readonly property int fontPanelTitle: 18
    readonly property int fontTitle: 14
    readonly property int fontNormal: 13
    readonly property int fontSmall: 12
    readonly property int fontCaption: 11
    readonly property int fontMonoNormal: 11
    readonly property int fontMonoSmall: 10
    readonly property int fontMonoTiny: 9
    readonly property int fontCode: 12
    readonly property int space5: 10
    readonly property int engineBarGap: 10
    readonly property int graphRowGap: 14
    readonly property int graphRailGap: 60
    readonly property int graphFramePadding: 12
    readonly property int graphControlGap: 4
    readonly property int graphSectionGap: 8
    readonly property int radiusHair: 1
    readonly property int radiusWindow: 12
    readonly property int radiusCard: 10
    readonly property int radiusControl: 8
    readonly property int radiusSmall: 6
    readonly property int radiusChip: 5
    readonly property int radiusTag: 4
    readonly property int diagnosticEngineColumn: 400
    readonly property int diagnosticApiColumn: 560
    readonly property int diagnosticOperationHeight: 32
    readonly property int diagnosticLogTimeWidth: 96
    readonly property int diagnosticLogSourceWidth: 64
    readonly property int dictionaryStageWidth: 300
    readonly property int dictionaryContextWidth: 330
    readonly property int variantListWidth: 200
    readonly property int variantCompareWidth: 290
    readonly property int inputMapColumnGap: 6
    readonly property int inputMapRowHeight: 22
    readonly property int inputMapRowGap: 5
    readonly property int inputMapNumberWidth: 34
    readonly property int inputMapDotSize: 3
    readonly property int inputMapChipHeight: 24
    readonly property int measuresWaveHeight: 250
    readonly property int measuresNeutralHeight: 140
    readonly property int responseHeight: 260
    readonly property int responseInset: 6
    readonly property int responseLegendWidth: 18
    readonly property real responseChainStroke: 2.5
    readonly property real wavePreStroke: 1.2
    readonly property real wavePostStroke: 1.8
    readonly property int listRowHeight: 40
    readonly property int listGroupHeight: 30
    readonly property int sidePanelWidth: 420
    readonly property int cellWidth: 108
    readonly property int dialSize: 52
    readonly property int cellWidthDense: 96
    readonly property int dialSizeDense: 44
    readonly property int graphNodeWidth: 66
    readonly property int graphNodeHeight: 34
    readonly property int graphBadgeSize: 16
    readonly property int graphBadgeSizeSmall: 12
    readonly property int graphBadgeSizeLarge: 28
    readonly property int graphDrawerWidth: 34
    readonly property int graphInspectorWidth: 280
    readonly property int graphCompactWidth: 640
    readonly property int graphDrawerOpenWidth: 230
    readonly property int graphStroke: 2
    readonly property int graphStrokeActive: 3
    readonly property int graphFrameStroke: 1
    readonly property real graphFocusStroke: 1.5
    readonly property int graphPinSize: 8
    readonly property int graphGroupTitleWidth: 180
    readonly property int graphDetailWidth: 164
    readonly property int graphBadgeViewBox: 24
    readonly property real graphBadgeOutlineStroke: 1.4
    readonly property real graphBadgeGlyphStroke: 1.9
    readonly property var graphBadgeDash: ([2,1.6])
    readonly property real graphZoomMin: 0.72
    readonly property real graphZoomMax: 1.8
    readonly property int graphDropBar: 3
    readonly property int graphPreviewDelay: 250
    readonly property int toastDuration: 10000
    readonly property real graphInactiveOpacity: 0.55
    readonly property int sourceStripWidth: 150
    readonly property int outputStripWidth: 190
    readonly property int chainStageWidthMin: 88
    readonly property int chainStageHeight: 66
    readonly property int stageThumbnailWidth: 40
    readonly property int stageThumbnailHeight: 16
    readonly property int eqGraphHeight: 340
    readonly property int eqHandleSize: 18
    readonly property int laneCardWidth: 126
    readonly property int laneCardHeight: 64
    readonly property int laneIndent: 12
    readonly property int markerWidth: 2
    readonly property int selectionBarWidth: 3
    readonly property int labelGap: 3
    readonly property int occupationInset: 3
    readonly property var graphBadgeKinds: ({"input":{"label":"Entrée","family":"catSource","shape":"M12 1 A11 11 0 1 1 12 23 A11 11 0 1 1 12 1 Z","glyph":"M5 12 H13 M10 8 L14 12 L10 16 M17 7 V17"},"synth":{"label":"Traitement","family":"catStage","shape":"M5 1 H19 Q23 1 23 5 V19 Q23 23 19 23 H5 Q1 23 1 19 V5 Q1 1 5 1 Z","glyph":"M5 14 C8 14 8 6 11 10 S14 19 19 9"},"selector":{"label":"Sélecteur","family":"nodeMerge","shape":"M12 1 L23 12 L12 23 L1 12 Z","glyph":"M6 9 H9 L14 13 H18 M6 15 H9 L12 12"},"vst":{"label":"Plugin VST3","family":"catPlugin","shape":"M6 2 H18 L23 12 L18 22 H6 L1 12 Z","glyph":"M9 6 V10 M15 6 V10 M8 10 H16 V12 Q16 16 12 16 Q8 16 8 12 Z M12 16 V19"},"output":{"label":"Sortie son","family":"catOut","shape":"M12 1 A11 11 0 1 1 12 23 A11 11 0 1 1 12 1 Z","glyph":"M5 10 H8 L13 6 V18 L8 14 H5 Z M16 9 Q19 12 16 15"},"bus":{"label":"Bus","family":"catBus","shape":"M7 5 H17 A7 7 0 0 1 17 19 H7 A7 7 0 0 1 7 5 Z","glyph":"M6 10 H18 M6 14 H18"},"group":{"label":"Groupe","family":"nodeGroup","shape":"M4 1 H20 Q23 1 23 4 V20 Q23 23 20 23 H4 Q1 23 1 20 V4 Q1 1 4 1 Z","glyph":"M7 10 V7 H10 M14 7 H17 V10 M17 14 V17 H14 M10 17 H7 V14","dashed":true}})

    function graphBadgeKind(kind) {
        return Object.prototype.hasOwnProperty.call(graphBadgeKinds, kind) ? kind : "synth"
    }

    function formatValue(value, unit, step) { return Format.formatValue(value, unit, step) }
    function formatBalance(value) { return Format.formatBalance(value) }
}
