import QtQuick
import QtTest
import "../../qml/controls"

TestCase {
    name: "MeterModel"
    Meter { id: consoleMeter; meterModel: testStore.meterModel("src-1") }
    Meter { id: processingMeter; meterModel: testStore.meterModel("src-1") }

    function test_sharedPeakHold() {
        const model = consoleMeter.meterModel;
        verify(model === processingMeter.meterModel);
        verify(!model.peakHold);
        testBridge.applyEvent("sourceMeter", { sourceId: "src-1", peakDb: -3, rmsDb: -10 });
        model.peakHold = true;
        testBridge.applyEvent("sourceMeter", { sourceId: "src-1", peakDb: -12, rmsDb: -20 });
        compare(consoleMeter.markerDb, -3);
        compare(processingMeter.peakDb, -12);
        compare(processingMeter.rmsDb, -20);
        model.peakHold = false;
        compare(processingMeter.markerDb, -12);
    }

    function test_sourceLifecycle() {
        const old = testStore.meterModel("src-2");
        verify(old !== null);
        const snapshot = JSON.parse(JSON.stringify(stateFixture));
        snapshot.sources = snapshot.sources.filter(s => s.id !== "src-2");
        testBridge.applyState(snapshot);
        compare(testStore.meterModel("src-2"), null);
        testBridge.applyEvent("sourceMeter", { sourceId: "src-2", peakDb: -2, rmsDb: -9 });
        testBridge.reset();
        const restored = testStore.meterModel("src-2");
        verify(restored !== old);
        verify(restored.levels.source === undefined);
    }
}
