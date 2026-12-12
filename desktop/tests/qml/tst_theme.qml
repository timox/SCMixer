import QtQuick
import QtTest
import SCMixer.Style as Styled
import SCMixer.Theme

TestCase {
    name: "Ardoise"
    Styled.TextField { id: field }
    function luminance(color) {
        const linear = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b)
    }
    function contrast(a, b) {
        const x = luminance(a), y = luminance(b)
        return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05)
    }
    function test_textFieldContrast() {
        verify(contrast(field.color, field.background.color) >= 4.5)
        verify(contrast(field.placeholderTextColor, field.background.color) >= 4.5)
        verify(contrast(field.selectionColor, field.selectedTextColor) >= 4.5)
    }
    function test_compatibility() {
        compare(Theme.signalPre, Theme.textSecondary)
        compare(Theme.signalPost, Theme.accent)
        compare(Theme.recActive, Theme.mute)
        compare(Theme.formatValue(1200, "Hz", 0), "1,20 kHz")
        compare(Theme.formatValue(-3.5, "dB", 0.1), "-3,50 dB")
        compare(Theme.formatBalance(0.5), "Centre")
    }
}
