import QtQuick
import QtTest
import SCMixer.Theme
import "../../qml/panels"

TestCase {
    name: "GraphBadge"
    GraphBadge { id: badge }

    function test_unknownKindUsesGenericStyle() {
        badge.glyphRole = "nouveau"
        compare(badge.styleKey, "nodeGeneric")
        compare(badge.color.toString(), Theme.nodeGenericBg)
        badge.glyphRole = "source"
        compare(badge.styleKey, "nodeSource")
        compare(badge.border.color.toString(), Theme.nodeSourceLine)
    }
}
