import QtQuick
import QtTest
import SCMixer.Theme
import "../../qml/panels"
import "couloirs.js" as Fixture

Rectangle {
    id:screen; width:1280; height:800; color:Theme.surfaceDeep
    QtObject {
        id:client; property bool connected:true; signal eventReceived(string type,var data)
    }
    QtObject {
        id:api
        function readLanes(owner,done) { done(Fixture.snapshot.lanes,"") }
        function readLaneLimits(owner,done) { done(Fixture.snapshot.limits,"") }
        function createBus() {}
    }
    LaneView {
        id:view; anchors.fill:parent; anchors.margins:12
        client:client; resources:api; running:true; parameters:parametersFixture
    }
    TestCase {
        name:"CapturesCouloirs"; when:windowShown
        function test_vue_data() {
            return [{tag:"couloirs-1280",w:1280,h:800},{tag:"couloirs-1440",w:1440,h:900},{tag:"couloirs-355",w:355,h:800},
                    {tag:"couloirs-1920",w:1920,h:1080}]
        }
        function test_vue(data) {
            screen.width=data.w; screen.height=data.h
            tryVerify(()=>view.rows.some(r=>r.depth===1) && view.rows.some(r=>r.lane.kind==="bus"))
            const source=view.lanes.find(l=>l.kind==="source")
            const bus=view.lanes.find(l=>l.kind==="bus")
            const output=view.lanes.find(l=>l.kind==="output")
            const levels=[{peakDb:-12,rmsDb:-20},{peakDb:-24,rmsDb:-32}]
            client.eventReceived("sourceMeter",{sourceId:source.sourceId,peakDb:-12,rmsDb:-20,channels:levels})
            const band=view.rows.find(r=>r.depth===1).owner
            for (const owner of [bus,band]) {
                client.eventReceived("laneMeter",{target:owner.id,channel:-1,peakDb:-12,rmsDb:-20,channels:levels})
                compare(view.readings[owner.id+"/-1"].channels[1].peakDb,-24)
            }
            client.eventReceived("outputMeter",{output:output.outputId,channel:"left",peakDb:-10,rmsDb:-18})
            client.eventReceived("outputMeter",{output:output.outputId,channel:"right",peakDb:-14,rmsDb:-21})
            compare(view.readings[source.id+"/-1"].peakDb,-12)
            compare(view.readings[output.id+"/-1"].peakDb,-10)
            compare(view.readings[output.id+"/-1"].channels[1].peakDb,-14)
            compare(view.readings[source.id+"/-1"].channels[0].peakDb,-12)
            waitForPolish(view); waitForRendering(view)
            view.showOverview()
            waitForPolish(view); waitForRendering(view)
            if (data.w === 1440 || data.w === 355) {
                mouseClick(findChild(view,"open-lane-" + source.id))
                tryCompare(view,"focusedLane",source.id)
                view.select(view.detailRows.find(r => r.depth && r.steps.length),
                            view.detailRows.find(r => r.depth && r.steps.length).steps[0])
                view.revealSelection()
                waitForPolish(view); waitForRendering(view)
                compare(view.currentStep.stage,"hp")
            }
            const capture=grabImage(screen)
            compare(capture.width,data.w); compare(capture.height,data.h)
            const url=Qt.resolvedUrl(data.tag+".png").toString()
            capture.save(decodeURIComponent(url.slice(Qt.platform.os==="windows" ? 8 : 7)))
        }
    }
}
