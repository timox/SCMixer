import QtQuick
import QtTest
import "../../qml/dsp"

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
        function validate(id, formula) { requestedFormula = formula }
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
