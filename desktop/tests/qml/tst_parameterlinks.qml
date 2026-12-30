import QtQuick
import QtTest
import "../../qml/panels"

Item {
    width: 360
    height: 680
    ParameterLinks {
        id: editor
        width: parent.width
        lanes: [{name:"Piste",steps:[
            {id:"a",hostParameters:{name:"Filtre",controls:[{control:"mxVar0",label:"Fréquence",unit:"Hz"}]}},
            target
        ]}]
        target: ({id:"b",hostParameters:{name:"Volume",controls:[{control:"level",label:"Gain",min:0,max:8}]}})
        property var draft: []
        onEdited: links => draft = links
    }
    TestCase {
        name: "ParameterLinks"
        when: windowShown
        function test_link() {
            const button = findChild(editor,"vst3-parameter-links")
            button.checked = true
            const choose = (name,index) => {
                const combo = findChild(editor,"vst3-link-"+name)
                combo.currentIndex = index
                combo.activated(index)
            }
            choose("target",0)
            compare(editor.sources.length,1)
            choose("processor",0)
            choose("source",0)
            const apply = findChild(editor,"vst3-link-apply")
            verify(!apply.enabled)
            findChild(editor,"vst3-link-depth").text = "-0.5"
            verify(apply.enabled)
            apply.clicked()
            const expected = [{sourceStep:"a",sourceControl:"mxVar0",targetControl:"level",depth:-0.5}]
            compare(editor.draft,expected)
            editor.target = Object.assign({},editor.target,{parameterLinks:expected})
            button.checked = true
            choose("target",0)
            compare(editor.parameter.control,"mxVar0")
            compare(findChild(editor,"vst3-link-depth").text,"-0.5")
            findChild(editor,"vst3-link-remove").clicked()
            compare(editor.draft,[])
        }
    }
}
