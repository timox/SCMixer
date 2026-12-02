import QtQuick
import "Theme.js" as Theme

Palette {
    window: Theme.panel
    windowText: Theme.text
    base: Theme.bg
    text: Theme.text
    placeholderText: Theme.dim
    button: Theme.panel2
    buttonText: Theme.text
    highlight: Theme.accent
    highlightedText: Theme.bg
    toolTipBase: Theme.panel2
    toolTipText: Theme.text
    dark: Theme.line
}
