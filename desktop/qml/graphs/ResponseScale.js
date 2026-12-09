.pragma library

function bounds(series, mode) {
    if (mode === "12") return {top: 12, bottom: -12}
    if (mode === "24") return {top: 24, bottom: -24}
    if (mode === "wide") return {top: 6, bottom: -60}
    let low = 0, high = 0
    for (const line of series) {
        for (const point of line.points) {
            const db = point[line.key || "db"]
            if (!Number.isFinite(db)) continue
            low = Math.min(low, db)
            high = Math.max(high, db)
        }
    }
    return {top: Math.max(6, 6 * Math.ceil((high + 3) / 6)),
            bottom: Math.max(-60, Math.min(-12, 6 * Math.floor((low - 3) / 6)))}
}

function ticks(top, bottom, step) {
    const values = [top]
    for (let db = (Math.ceil(top / step) - 1) * step; db > bottom; db -= step)
        values.push(db)
    values.push(bottom)
    return values
}
