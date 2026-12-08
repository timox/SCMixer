import QtQuick
import QtQuick.Window
import QtTest
import SCMixer.Theme
import "../../qml/measures"
import "../../qml/controls"

Item {
    id: root
    width: 900; height: 520
    property bool source: false
    property double startMs: 0
    property double paintMs: 0
    property double frameMs: 0
    signal previewFrame()
    Knob {
        id: knob
        x: 20; y: 80
        from: 0; to: 1; confirmedValue: 1; dragRange: 180
        label: "Volume"
    }
    ResponsePanel {
        id: panel
        x: 140; width: 740; height: 440
        running: true
        isSource: root.source
        target: root.source ? benchSource : benchMaster
        previewOverrides: knob.dragging ? {mix:{volume:knob.dragValue}} : ({})
    }
    Connections {
        target: root.Window.window
        function onFrameSwapped() {
            if (root.paintMs && !root.frameMs) {
                root.frameMs = testBridge.monotonicMs()
                root.previewFrame()
            }
        }
    }
    SignalSpy { id: frame; target: root; signalName: "previewFrame" }
    TestCase {
        name: "DélaiCourbe"
        when: windowShown
        function test_gesteImage() {
            const graph = findChild(panel, "graph-chain-response")
            graph.painted.connect(function() {
                if (root.startMs && panel.hasPreview && !root.paintMs) root.paintMs = testBridge.monotonicMs()
            })
            for (const source of [false,true]) {
                root.source = source
                tryVerify(() => panel.points.length === 160, 10000, panel.error)
                for (const distance of [25,58,95,115,130]) {
                    mousePress(knob, 12, 12)
                    if (distance === 130) {
                        mouseMove(knob,12,52,10)
                        mouseMove(knob,12,92,10)
                    }
                    frame.clear()
                    root.frameMs = 0; root.paintMs = 0; root.startMs = testBridge.monotonicMs()
                    mouseMove(knob, 12, 12 + distance, 0)
                    verify(knob.dragging)
                    if (!frame.count) frame.wait(5000)
                    verify(panel.hasPreview, panel.previewError)
                    const expected = 20 * Math.log10(knob.dragValue)
                    const point = panel.preview.points[80]
                    const original = panel.points[80]
                    verify(Math.abs(point.mid - original.mid - expected) < 0.1, JSON.stringify(point))
                    if (!source) verify(Math.abs(point.side - original.side - expected) < 0.1)
                    const image = grabImage(root)
                    const pixel = graph.mapToItem(root,graph.xOf(point.hz),graph.yOf(point.mid))
                    const y = Math.round(pixel.y)
                    let painted = false
                    for (let x = Math.round(pixel.x)-12; x < Math.round(pixel.x)+12 && !painted; ++x) {
                        for (let dy = -2; dy <= 2 && !painted; ++dy)
                            painted = Qt.colorEqual(image.pixel(x,y+dy), Theme.stateWarn)
                    }
                    verify(painted,"Tracé d’aperçu à l’ordonnée mesurée")
                    console.log("APERÇU",source ? "source" : "Master",knob.dragValue,
                                "peinture_ms",(root.paintMs-root.startMs).toFixed(1),"image_ms",(root.frameMs-root.startMs).toFixed(1))
                    root.startMs = 0
                    mouseRelease(knob,12,12+distance)
                    tryVerify(() => !panel.hasPreview)
                }
            }
        }
    }
}
