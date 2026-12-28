import QtQuick
import QtTest
import "../../qml/tabs"
import "../../qml/tabs/ApiOperations.js" as Operations

Item {
    width: 1300; height: 700
    ApiTab {
        id: api
        anchors.fill: parent
        resource: QtObject {
            property var document: ({})
            property string error: ""
            function refresh() {}
            function dismissError() { error = "" }
        }
    }
    DspDictionaryTab { id: dictionary; visible: false; parameters: testStore.parameters }
    TestCase {
        name: "DictionnaireDSP"
        when: windowShown
        function test_openApiListsPublishedMethodsAndDetails() {
            const response = {description:"Retourné",content:{"application/json":{schema:{type:"string"}}}}
            api.resource.document = {openapi:"3.1", paths:{
                "/z": {post:{summary:"Écrire",tags:["Édition"]}},
                "/a": {parameters:[{name:"id",in:"path"}], get:{summary:"Lire",tags:["Lecture"],responses:{"200":{$ref:"#/components/responses/OK"}}}}
            }, components:{responses:{OK:response}}}
            tryCompare(api, "operations", Operations.operations(api.resource.document))
            compare(api.operations.length, 2)
            compare(findChild(api, "api-summary").text, "OpenAPI 3.1 · 2 opérations")
            compare(api.groups.map(g => g[0]).sort(), ["Lecture","Édition"].sort())
            const search = findChild(api, "api-search")
            search.text = "lecture"
            tryCompare(api, "selectedOperation", api.operations[0])
            compare(api.selectedOperation.path, "/a")
            compare(api.blocks[1].rows.length, 0)
            compare(api.blocks[1].empty, "Aucun corps.")
            compare(api.blocks[2].rows.length, 1)
            compare(api.blocks[2].rows[0].name, "200")
            compare(api.blocks[2].rows[0].description, "Retourné")
            compare(api.blocks[2].rows[0].mime, "application/json")
            compare(api.blocks[2].rows[0].schema.type, "string")
            search.clear()
        }
        function test_dictionaryUsesPublishedGroupsAndFiltersFunctions() {
            testBridge.reset()
            tryVerify(() => dictionary.rows.length > 0)
            const recording = dictionary.rows.find(row => row.stage === "mx_record")
            verify(recording)
            compare(recording.section, "Moteur")
            compare(recording.descriptor.implementation.functions[0].name,"DiskOut.ar")
            const search = findChild(dictionary, "dictionary-search")
            search.text = "DiskOut.ar"
            tryVerify(() => dictionary.rows.some(row => row.stage === "mx_record"))
            tryVerify(() => !dictionary.rows.some(row => row.stage === "hp"))
            search.clear()
            dictionary.selectedKey = recording.key
            dictionary.visible = true
            tryVerify(() => !!findChild(dictionary, "dictionary-sheet"))
            compare(findChild(dictionary, "dictionary-sheet").sheet.stageRef.scope, recording.scope)
            dictionary.visible = false
        }
    }
}
