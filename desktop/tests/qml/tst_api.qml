import QtQuick
import QtTest
import "../../qml/tabs"

ApiTab {
    id: api
    width: 1300
    height: 700
    parameters: testStore.parameters

    TestCase {
        name: "DictionnaireDSP"
        when: windowShown

        function test_showsCatalogueFromApiState() {
            testBridge.reset();
            var button = findChild(api, "toggle-dsp-dictionary");
            mouseClick(button);
            tryVerify(function () { return api.dictionaryRows.length > 0; });
            var recording = api.dictionaryRows.find(function (row) { return row.path.endsWith("/ mx_record"); });
            verify(recording);
            compare(JSON.parse(recording.details).implementation.functions[0].name, "DiskOut.ar");
            verify(api.selectedOperation);
            mouseClick(button);
            compare(api.dictionaryRows.length, 0);
        }
    }
}
