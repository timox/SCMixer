import QtQuick

Canvas {
    // Les lectures faites par onPaint ne créent pas de liaison de propriété.
    readonly property var paintTokens: [Theme.borderStrong, Theme.textPrimary, Theme.textSecondary, Theme.accent,
        Theme.bgSurface, Theme.bandLow, Theme.bgInset, Theme.warn, Theme.fontMonoSmall, Theme.fontMono]
    onPaintTokensChanged: requestPaint()
}
