import QtQuick
import QtQuick.Layouts
import QtTest
import SCMixer.Theme
import "../../qml/panels"

TestCase {
    id: test
    name: "GraphBadge"
    when: windowShown
    visible: true
    width: 260
    height: 100

    RowLayout {
        anchors.fill: parent
        GraphBadge { id: badge; Layout.fillWidth: true; Layout.fillHeight: true }
    }

    function test_fallback_data() {
        return ["", "nouveau", "__proto__", "constructor"].map(value => ({ tag: value || "absent", kind: value }))
    }
    function test_fallback(data) {
        badge.kind = data.kind
        compare(badge.descriptor, Theme.graphBadgeKinds.synth)
    }

    function test_geometry_data() {
        return [12, 16, 20, 28, 4].map(size => ({ tag: String(size), size: size }))
    }
    function test_geometry(data) {
        badge.size = data.size
        const expected = Math.max(12, data.size)
        tryCompare(badge, "width", expected)
        compare(badge.height, expected)
        compare(badge.drawingScale, expected / 24)
    }

    function test_shapesAndGlyphs() {
        const styles = Theme.graphBadgeKinds
        compare(styles.input.shape, styles.output.shape)
        verify(styles.input.glyph !== styles.output.glyph)
        verify(styles.group.dashed)
        const signatures = new Set()
        for (const kind of Object.keys(styles)) {
            badge.kind = kind
            compare(badge.descriptor, styles[kind])
            const family = styles[kind].family
            for (const suffix of ["", "Bg", "Line"])
                verify(Theme[family + suffix], family + suffix)
            verify(!signatures.has(styles[kind].shape + styles[kind].glyph), kind)
            signatures.add(styles[kind].shape + styles[kind].glyph)
        }
    }

    function test_renderedGlyphs_data() {
        return [16, 20, 28].map(size => ({ tag: String(size), size: size }))
    }
    function test_renderedGlyphs(data) {
        badge.size = data.size
        tryCompare(badge, "width", data.size)
        const masks = new Set()
        for (const kind of Object.keys(Theme.graphBadgeKinds)) {
            badge.kind = kind
            waitForPolish(badge)
            const raster = grabImage(badge)
            // Le masque binaire compare les silhouettes en supprimant la teinte et le fond sombre.
            let mask = ""
            for (let y = 0; y < raster.height; ++y) {
                for (let x = 0; x < raster.width; ++x) {
                    const light = 0.2126 * raster.red(x, y) + 0.7152 * raster.green(x, y) + 0.0722 * raster.blue(x, y)
                    mask += light >= 160 ? "1" : "0"
                }
            }
            verify(mask.includes("1") && mask.includes("0"), kind)
            verify(!masks.has(mask), kind)
            masks.add(mask)
        }
    }
}
