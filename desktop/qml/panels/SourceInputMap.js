.pragma library

// Les coordonnées et les débuts de paires sont les numéros physiques, à partir de 1.
function build(capacity, inputs, otherInputs, pairAlignment, allowMono = true) {
    const channels = Array.from({length: capacity}, () =>
        ({kind: "free", label: "", owners: [], ownIndex: -1, proposal: null}))
    const occupants = channels.map(() => [])
    for (const input of otherInputs) {
        for (let n = Math.max(1, input.first); n < input.first + input.width && n <= capacity; ++n)
            occupants[n - 1].push(input)
    }
    inputs.forEach((input, ownIndex) => {
        for (let n = Math.max(1, input.first); n < input.first + input.width && n <= capacity; ++n) {
            if (channels[n - 1].ownIndex === -1) channels[n - 1].ownIndex = ownIndex
        }
    })

    const rows = []
    for (let first = 1; first <= capacity; first += 32)
        rows.push({first: first, width: Math.min(32, capacity - first + 1), bars: []})

    const freeRanges = []
    let pairCount = 0
    let currentBar = null
    let lastGroup = ""
    const bars = []
    // Contournement défaut Qt 6.12 QV4-CLONEBLOCK : voir desktop/docs/defaut-qt-v4-cloneblock.md
    for (let n = 1; n <= capacity; ++n) {
        const number = n
        const channel = channels[n - 1]
        const others = occupants[n - 1]
        const own = inputs[channel.ownIndex]
        if (!own && !others.length) {
            currentBar = null
            const last = freeRanges[freeRanges.length - 1]
            if (last && last.first + last.width === n) last.width++
            else freeRanges.push({first: n, width: 1, proposal: null})
            continue
        }
        channel.owners = [...new Set(others.map(input => input.sourceName))]
        channel.kind = own ? (others.length ? "shared" : "mine") : "other"
        channel.label = own ? own.name || own.displayName || (own.width === 1 ? String(own.first) : own.first + "–" + (own.first + own.width - 1))
                            : channel.owners.join(", ")
        if (!own) {
            const selectable = others.find(input => {
                if (input.first < 1 || input.first + input.width - 1 > capacity) return false
                if (input.width === 1 && !allowMono) return false
                if (input.width === 2 && pairAlignment === "odd" && input.first % 2 === 0) return false
                for (let j = input.first - 1; j < input.first - 1 + input.width; ++j)
                    if (channels[j].ownIndex !== -1) return false
                return true
            })
            if (selectable) channel.proposal = {first: selectable.first, width: selectable.width}
        }
        const identities = [...new Set(others.map(input => input.sourceId || input.sourceName))].sort()
        const group = JSON.stringify([channel.ownIndex, identities])
        if (!currentBar || group !== lastGroup) {
            currentBar = {first: n, width: 0, kind: channel.kind, label: channel.label,
                          owners: channel.owners, starts: [], pairs: new Set()}
            bars.push(currentBar)
            lastGroup = group
        } else if (others.some(input => input.first === number)) {
            currentBar.starts.push(n)
        }
        for (const input of own ? [own] : others)
            if (input.width === 2) currentBar.pairs.add(input)
        currentBar.width++
    }

    for (const range of freeRanges) {
        const end = range.first + range.width - 1
        const oddOnly = pairAlignment === "odd"
        const firstPair = range.first + (oddOnly && range.first % 2 === 0 ? 1 : 0)
        const count = Math.floor((end - firstPair + 1) / 2)
        pairCount += count
        range.proposal = count > 0 ? {first: firstPair, width: 2}
                                   : allowMono ? {first: range.first, width: 1} : null
        for (let n = range.first; n <= end; ++n) {
            const start = oddOnly ? (n % 2 === 0 ? n - 1 : n) : Math.min(n, end - 1)
            if (start >= range.first && start < end) channels[n - 1].proposal = {first: start, width: 2}
            else if (allowMono) channels[n - 1].proposal = {first: n, width: 1}
        }
    }
    for (const bar of bars) {
        const end = bar.first + bar.width
        // Contournement défaut Qt 6.12 QV4-CLONEBLOCK : voir desktop/docs/defaut-qt-v4-cloneblock.md
        for (let first = bar.first; first < end;) {
            const start = first
            const row = rows[Math.floor((first - 1) / 32)]
            const stop = Math.min(end, row.first + row.width)
            row.bars.push({first: first, width: stop - first, fullFirst: bar.first, fullWidth: bar.width,
                           kind: bar.kind, label: bar.label, owners: bar.owners, pairCount: bar.pairs.size,
                           starts: bar.starts.filter(n => n > start && n < stop)})
            first = stop
        }
    }
    return {rows: rows, freeRanges: freeRanges, pairCount: pairCount, channels: channels}
}
