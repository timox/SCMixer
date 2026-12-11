import QtQuick
import SCMixer.Theme
import "../graphs/SpectrumBars.js" as Bars

// Colonne Spectre d'un couloir : spectre du mid en tiers d'octave (événement laneSpectrum), barres à la couleur
// du couloir. Pour une bande, sa plage est éclairée et les barres hors plage restent visibles mais atténuées :
// une fuite au-delà de la coupure se voit. Un couloir muet est hachuré, sa mesure reste lisible.
ThemeCanvas {
    id: spectrum
    property var bands: []
    property var bandsHz: []
    property var range: null
    property color barColor: Theme.accent
    property bool muted: false
    // Échelle d'affichage, choix proposé le 9 décembre : −72 dB en bas, 0 dBFS en haut.
    property real floorDb: -72
    readonly property bool measured: bands.length > 0 && bands.length === bandsHz.length
    readonly property real inset: Theme.space1

    Accessible.role: Accessible.Graphic
    Accessible.name: measured ? qsTr("Spectre du couloir") : qsTr("Spectre non mesuré")
    onBandsChanged: requestPaint()
    onBandsHzChanged: requestPaint()
    onRangeChanged: requestPaint()
    onBarColorChanged: requestPaint()
    onMutedChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    // Fréquences 20 Hz – 20 kHz en échelle logarithmique sur la largeur utile.
    function xOf(hz) {
        const span = Math.log(20000 / 20);
        return inset + (width - 2 * inset) * Math.log(Math.max(20, Math.min(20000, hz)) / 20) / span;
    }
    function yOf(db) {
        const level = Math.max(floorDb, Math.min(0, db));
        return inset + (height - 2 * inset) * level / floorDb;
    }
    function inRange(hz) {
        return !range || (hz >= range.fromHz && hz <= range.toHz);
    }

    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        ctx.fillStyle = Theme.bgInset;
        ctx.fillRect(0, 0, width, height);
        if (range) {
            const left = xOf(range.fromHz), right = xOf(range.toHz);
            ctx.fillStyle = barColor;
            ctx.globalAlpha = Theme.laneSpectrumRangeOpacity;
            ctx.fillRect(left, 0, Math.max(1, right - left), height);
            ctx.globalAlpha = 1;
        }
        if (measured)
            Bars.draw(ctx, {values: bands, bandsHz, xOf, yOf, bottom: height - inset, color: barColor,
                opacityAt: i => inRange(bandsHz[i]) ? 1 : Theme.laneSpectrumOutOfBandOpacity});
        if (muted) {
            ctx.strokeStyle = Theme.spectrumHatch;
            ctx.lineWidth = 1;
            ctx.beginPath();
            for (let x = -height; x < width; x += Theme.space2) {
                ctx.moveTo(x, height);
                ctx.lineTo(x + height, 0);
            }
            ctx.stroke();
        }
        ctx.strokeStyle = Theme.borderHairline;
        ctx.strokeRect(0.5, 0.5, width - 1, height - 1);
        if (!measured) {
            ctx.fillStyle = Theme.textSecondary;
            ctx.font = Theme.fontSmall + "px '" + Theme.fontSans + "'";
            ctx.textAlign = "center";
            ctx.textBaseline = "middle";
            ctx.fillText(qsTr("Non mesuré"), width / 2, height / 2);
        }
    }
}
