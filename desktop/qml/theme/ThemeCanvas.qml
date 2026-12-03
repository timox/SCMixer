import QtQuick

Canvas {
    // Les lectures faites par onPaint ne créent pas de liaison de propriété.
    readonly property var paintTokens: [Theme.line, Theme.text, Theme.dim, Theme.accent,
        Theme.panel, Theme.bandLow, Theme.meterBg, Theme.warn, Theme.fontGraph, Theme.fontFamily]
    onPaintTokensChanged: requestPaint()
}
