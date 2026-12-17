import QtQuick
import SCMixer.Theme

// Les étapes fixes reçoivent la réponse du moteur. Les inserts utilisent la même
// fonction de transfert locale que l’aperçu pendant un glissement.
TransferGraph {
    property var editor: null
    property var curves: null
    property var confirmed: []
    readonly property var value: editor?.value ?? ({})
    readonly property var preview: editor?.preview
    readonly property var threshold: editor?.descriptors?.fields?.find(f => f.key === "thresholdDb")
    readonly property var variant: editor?.appliedVariant
    function makeup(v) { return v?.mul > 0 ? 20 * Math.log(v.mul) / Math.LN10 : 0 }
    function curve(v) { return curves && v && threshold ? curves.evaluate("compressorCurve", [v, lowIn, highIn, 97]) : [] }

    lowIn: threshold?.min ?? -80
    highIn: threshold?.max ?? 0
    lowOut: lowIn
    highOut: highIn + Math.max(0, Math.ceil(Math.max(makeup(value), makeup(preview)) / 6) * 6)
    active: !!editor?.active
    emptyText: variant ? qsTr("Courbe de transfert indisponible pour %1").arg(variant.name) : ""
    series: {
        if (variant) return []
        const points = confirmed?.length ? confirmed : curve(value)
        const list = [{points, xKey:"inDb", yKey:"outDb", color:Theme.dynamics, width:2.5}]
        if (editor?.dragging)
            list.push({points:curve(preview), xKey:"inDb", yKey:"outDb", color:Theme.preview, width:1.5, dashed:true})
        return list
    }
    thresholds: {
        if (variant || !Number.isFinite(value.thresholdDb)) return []
        const list = [{value:value.thresholdDb, label:qsTr("seuil %1 dB").arg(Theme.decimal(value.thresholdDb, 1)), color:Theme.textPrimary}]
        if (editor?.dragging && preview.thresholdDb !== value.thresholdDb)
            list.push({value:preview.thresholdDb, label:qsTr("aperçu"), color:Theme.preview})
        return list
    }
}
