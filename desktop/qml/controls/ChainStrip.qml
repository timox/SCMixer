import QtQuick
import QtQuick.Controls
import SCMixer.Theme

// Chaîne de traitement (GET …/processing-graph) : un bloc par étage, reliés dans l'ordre du signal.
// Voyant plein = étage actif, anneau = inactif ou contourné. Le modèle chargé s'affiche en 2e ligne ;
// s'il diffère du modèle demandé, une pastille d'alerte et une info-bulle le signalent.
// Un clic sur un bloc émet picked(stage) ; le bloc de la page courante (`currentPage`, via pageOf) est
// encadré.
Item {
    id: strip
    property var chain: []
    property string currentPage: ""
    property string selectedStage: ""
    property var pageOf: function (stage) { return stage; }
    property var canBypass: stage => false
    signal bypassToggled(string stage, bool on)
    signal picked(string stage)

    property var processingTarget: null
    property var settings: ({})
    property var hasCurve: stage => false
    property var summaryFor: null

    implicitHeight: grid.height
    Grid {
        id: grid
        width: parent.width
        columns: Math.max(1, Math.min(stages.count, Math.floor((width + spacing) / (Theme.chainStageWidthMin + spacing))))
        spacing: strip.summaryFor ? 6 : Theme.graphControlGap
        Repeater {
            id: stages
            model: strip.chain
            delegate: ChainStage {
                required property var modelData
                required property int index
                width: (grid.width - grid.spacing * (grid.columns - 1)) / grid.columns
                stage: modelData
                summary: strip.summaryFor ? strip.summaryFor(modelData) : null
                gain: summary !== null && stage.stage === "mix" ? strip.settings.mix?.volume ?? NaN : NaN
                current: strip.selectedStage ? stage.stage === strip.selectedStage : strip.pageOf(stage.stage) === strip.currentPage
                bypassable: strip.canBypass(stage.stage)
                processingTarget: strip.processingTarget
                curveSettings: strip.hasCurve(stage.stage) ? strip.settings[stage.stage] : null
                onPicked: strip.picked(stage.stage)
                onBypassToggled: on => { if (bypassable) strip.bypassToggled(stage.stage, on) }
                onSelectOffset: function(offset) {
                    const next = stages.itemAt(index + offset)
                    if (next) {
                        next.forceActiveFocus(Qt.TabFocusReason)
                        strip.picked(next.stage.stage)
                    }
                }
            }
        }
    }
}
