import QtQuick
import QtTest
import "../../qml/tabs"

ApiTab {
    id: api
    width: 1300
    height: 700
    parametersOperation: testStore.parametersOperation
    parameters: testStore.parameters
    resource: QtObject {
        property var document: ({})
        property string error: ""
        function refresh() {}
        function dismissError() { error = "" }
    }

    TestCase {
        name: "DictionnaireDSP"
        when: windowShown

        function test_openApiListsPublishedMethodsAndDetails() {
            api.resource.document = {paths: {"/z": {post:{summary:"Écrire"}}, "/a": {get:{summary:"Lire"}}}};
            tryCompare(api, "operations", api.visibleOperations);
            compare(api.operations.length, 2);
            compare(findChild(api, "api-summary").text, "OpenAPI 3.1 · 2 opérations");
            compare(api.selectedOperation.path, "/a");
            compare(api.selectedOperation.method, "GET");
            compare(JSON.parse(api.selectedOperation.details).operation.summary, "Lire");
        }

        function test_showsCatalogueFromApiState() {
            testBridge.reset();
            var button = findChild(api, "toggle-dsp-dictionary");
            mouseClick(button);
            tryVerify(function () { return api.dictionaryRows.length > 0; });
            compare(findChild(api, "api-summary").text, "GET /api/parameters");
            var recording = api.dictionaryRows.find(function (row) { return row.path.endsWith("/ mx_record"); });
            verify(recording);
            compare(JSON.parse(recording.details).implementation.functions[0].name, "DiskOut.ar");
            verify(api.selectedOperation);
            mouseClick(button);
            compare(api.dictionaryRows.length, 0);
        }
    }
}
