import QtQuick
import QtQuick.Controls.Basic
import QtTest
import "../../../desktop/qml/espace"
import "../../../desktop/qml/tabs"

// Contrat proposé, à intégrer à desktop/tests/qml quand les deux régressions sont corrigées.
TestCase {
    name: "LisibiliteDesChamps"
    when: windowShown
    width: 1100
    height: 600

    Component { id: presets; PresetsTab {} }
    Component { id: api; ApiTab {} }

    function luminance(c) {
        function linear(v) {
            return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }
    function test_contrasteDuTexteSaisi_data() {
        return [{tag: "Presets", page: presets, field: "field-preset-name"},
                {tag: "API", page: api, field: "api-search"}]
    }
    function test_contrasteDuTexteSaisi(data) {
        const page = createTemporaryObject(data.page, this, {width, height})
        verify(page)
        // Reproduit les rôles de FenetrePanneaux en utilisant sa palette réelle ci-dessous.
        page.palette = workspacePalette.palette
        const field = findChild(page, data.field)
        verify(field, data.field)
        field.text = "Filtrer"
        const bg = field.background.color
        const fg = field.color
        verify(bg.a === 1 && fg.a === 1, "Recalculer le fond composé si le style devient translucide")
        const a = luminance(bg), b = luminance(fg)
        const ratio = (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)
        verify(ratio >= 4.5, data.tag + " : " + fg + " sur " + bg + ", rapport " + ratio.toFixed(2))
    }
    FenetrePanneaux { id: workspacePalette; visible: false; panneaux: [] }
}
