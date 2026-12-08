.pragma library

// Motif repris de qml/panels/SourceInputMap.js (build) : boucle « let n »,
// puis une fermeture qui capture n (le contexte de bloc est cloné à chaque itération).
function build(capacity, others) {
    const bars = []
    let current = null
    for (let n = 1; n <= capacity; ++n) {
        const here = others.filter(o => o.first <= n && n < o.first + o.width)
        if (!here.length) {
            current = null
            continue
        }
        const label = [...new Set(here.map(o => o.name))].join(", ")
        if (!current || current.label !== label) {
            current = {first: n, width: 0, label: label, starts: []}
            bars.push(current)
        } else if (others.some(o => o.first === n)) {
            current.starts.push(n)
        }
        current.width++
    }
    return bars
}
