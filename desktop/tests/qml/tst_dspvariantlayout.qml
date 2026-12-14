import QtQuick
import QtTest
import "../../qml/dsp"
import "../../qml/controls"

Item {
    width: 1100
    height: 760
    QtObject {
        id: catalog
        property bool connected: true
        property bool pending: false
        property string requestedFormula: ""
        readonly property var entries: [
            {id:"native", name:"HPF", native:true, model:"HPF", formula:"HPF.ar(dry, freq)"},
            {id:"copy", name:"Filtre personnel", native:false, model:"HPF", formula:"HPF.ar(dry, freq) * 0.8", note:"Essai"}
        ]
        signal completed(string action, var result)
        signal failed(string message)
        function variants(scope, stage, owner) { return catalog }
        function refresh() { Qt.callLater(() => completed("list", {})) }
        property var requestedControls
        property var saved
        function validate(id, formula, controls) { requestedFormula = formula; requestedControls = controls }
        function save(id, changes) { saved = changes }
    }
    Component {
        id: component
        DspVariantsTab {
            height: 700
            scope: "source"; stage: "hp"; originTarget: "src-9"; originLabel: "VLC"
            originSnapshot: ({id:"copy", formula:"dry", settings:{}})
            drafts: new Map()
            library: catalog
        }
    }
    Component {
        id: settings
        StageControls {
            width: 400
            stage: "hp"
            appliedVariant: ({id:"copy", name:"Filtre", def:"mx_copy", controls:[{name:"niveau",min:0,max:1,"default":0.3}]})
            dspTarget: QtObject {
                signal failed(string stage, string message)
                property var change
                function setVariantValues(stage,id,def,values) { change = [stage,id,def,values] }
            }
        }
    }
    DspSheetContext {
        id: sheet
        descriptors: ({
            implementation: {args:["freq"], functions:[], calls:[]},
            variantControl: {
                argument:"mxVar{index}",
                calls:[{name:"NamedControl.kr",doc:"NamedControl",arguments:["name","values","lags","fixedLag","spec"]}],
                functions:[{name:"NamedControl.kr",parameters:[{name:"values",controls:["{control}"],impact:"{argument} = {default}"}]}]
            }
        })
    }
    TestCase {
        name: "DspVariantLayout"
        when: windowShown
        function editor(width) {
            const view = createTemporaryObject(component, parent, {width: width})
            verify(view)
            tryVerify(() => view.selectedId === "copy")
            waitForPolish(view)
            return view
        }
        function test_columnsAndDraft() {
            const view = editor(960)
            const form = findChild(view, "dsp-variant-editor")
            const comparison = findChild(view, "dsp-variant-comparison")
            const formula = findChild(view, "dsp-variant-formula")
            const reference = findChild(view, "dsp-variant-original-code")
            verify(comparison.opened)
            tryVerify(() => comparison.width > 0 && comparison.mapToItem(view, 0, 0).x >= form.mapToItem(view, form.width, 0).x)
            compare(reference.code, catalog.entries[0].formula)
            formula.text = "dry * 0.6"
            for (const width of [620, 355]) {
                view.width = width
                tryVerify(() => comparison.compact)
                waitForPolish(view)
                tryVerify(() => form.mapToItem(view, form.width, 0).x <= view.width)
                tryVerify(() => comparison.mapToItem(view, 0, 0).y >= form.mapToItem(view, 0, form.height).y)
                compare(formula.text, "dry * 0.6")
            }
            const toggle = findChild(view, "dsp-variant-comparison-toggle")
            verify(toggle.visible)
            toggle.clicked()
            verify(reference.visible)
            catalog.completed("list", {})
            compare(formula.text, "dry * 0.6")
            view.select("native")
            verify(!findChild(view, "dsp-variant-save").visible)
            view.select("copy")
            compare(formula.text, "dry * 0.6")
            verify(!findChild(view, "dsp-variant-apply").enabled)
        }
        function test_variableSettingsUseConfirmedValues() {
            const panel = createTemporaryObject(settings, parent)
            verify(panel)
            const variable = panel.control("niveau")
            verify(variable)
            compare(variable.confirmedValue, 0.3)
            variable.edited(0.7)
            compare(panel.dspTarget.change, ["hp","copy","mx_copy",{niveau:0.7}])
            compare(variable.confirmedValue, 0.3)
            panel.appliedVariant = Object.assign({},panel.appliedVariant,{values:{niveau:0.7}})
            compare(panel.control("niveau"), variable)
            compare(variable.confirmedValue, 0.7)
            panel.appliedVariant = null
            compare(panel.control("niveau"), null)
        }
        function test_variableDocumentation() {
            sheet.appliedVariant = {controls:[{name:"gainA","default":1},{name:"gainB","default":0.4}]}
            compare(sheet.implementation.mapping.mxVar1, "gainB")
            compare(sheet.implementation.args, ["freq","mxVar0","mxVar1"])
            compare(sheet.signatures.length, 1)
            compare(sheet.localDocs[0].name, "NamedControl")
            compare(sheet.functions[1].parameters[0].controls, ["gainB"])
            compare(sheet.functions[1].parameters[0].impact, "mxVar1 = 0.4")
            sheet.appliedVariant = null
            compare(sheet.signatures.length, 0)
            compare(sheet.implementation.args, ["freq"])
        }
        function test_variableDeclaration() {
            const view = editor(355)
            const form = findChild(view, "dsp-variant-editor")
            form.formulaText = "dry * niveau"
            findChild(view, "variant-variable-add").clicked()
            verify(!form.canValidate)
            function enter(key, value) {
                const input = findChild(view, "variant-variable-" + key + "-0")
                verify(input)
                input.text = value
                input.textEdited()
            }
            enter("name","niveau")
            enter("min","0")
            enter("max","1")
            enter("default","1,5")
            verify(!form.canValidate)
            enter("default","0,5")
            verify(form.canValidate)
            const expected = [{name:"niveau",min:0,max:1,"default":0.5}]
            findChild(view, "dsp-variant-validate").clicked()
            compare(catalog.requestedControls, expected)
            catalog.completed("validate", {valid:true})
            verify(view.formulaConfirmed)
            findChild(view, "dsp-variant-save").clicked()
            compare(catalog.saved.controls, expected)
            enter("default","0,4")
            verify(!view.formulaConfirmed)
            view.select("native")
            view.select("copy")
            compare(form.controls[0]["default"],0.4)
            findChild(view, "variant-variable-remove-0").clicked()
            compare(form.controlRows.length, 0)
        }
        function test_validationTracksRequestedText() {
            const view = editor(940)
            const formula = findChild(view, "dsp-variant-formula")
            const validate = findChild(view, "dsp-variant-validate")
            formula.text = "dry * 0.8"
            validate.clicked()
            compare(catalog.requestedFormula, "dry * 0.8")
            verify(!view.formulaConfirmed)
            formula.text = "dry * 0.9"
            catalog.completed("validate", {valid:true})
            verify(!view.formulaConfirmed)
            validate.clicked()
            catalog.completed("validate", {valid:true})
            verify(view.formulaConfirmed)
            verify(!findChild(view, "dsp-variant-apply").enabled)
            compare(findChild(view, "dsp-variant-original-code").code, catalog.entries[0].formula)
        }
    }
}
