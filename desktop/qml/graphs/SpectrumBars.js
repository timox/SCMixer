.pragma library

// Barres d'un spectre en tiers d'octave, partagées par SpectrumGraph et la colonne Spectre des couloirs.
// options : values (dB), bandsHz, xOf(hz), yOf(db), bottom, color, opacity ; facultatifs : peaks (dB), peakColor,
// opacityAt(i) qui remplace opacity bande par bande (barres hors de la plage d'une bande atténuées).
function draw(ctx, options) {
    const bandsHz = options.bandsHz || []
    const values = options.values || []
    if (!bandsHz.length || values.length !== bandsHz.length)
        return
    const spacing = bandsHz.length > 1 ? options.xOf(bandsHz[1]) - options.xOf(bandsHz[0]) : 6
    const w = Math.max(1, spacing * 0.79)
    values.forEach(function (db, i) {
        const x = options.xOf(bandsHz[i]) - w / 2
        const y = options.yOf(db)
        ctx.fillStyle = options.color
        ctx.globalAlpha = options.opacityAt ? options.opacityAt(i) : options.opacity
        ctx.fillRect(x, y, w, options.bottom - y)
        ctx.globalAlpha = 1
        if (options.peaks && Number.isFinite(options.peaks[i])) {
            ctx.fillStyle = options.peakColor
            ctx.fillRect(x, options.yOf(options.peaks[i]), w, 1.5)
        }
    })
}
