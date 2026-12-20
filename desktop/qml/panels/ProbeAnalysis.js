.pragma library

// One peak per received interval. Missing metrics are never interpreted as silence.
function accumulate(previous, frame) {
    const sample = Number.isFinite(frame.peakDb)
    const estimated = Number.isFinite(frame.truePeakDbtp)
    const clip = sample && frame.peakDb >= 0
    const over = estimated && frame.truePeakDbtp > 0
    return {
        clip, over,
        windows: (previous?.windows ?? 0) + Number(sample),
        clips: (previous?.clips ?? 0) + Number(clip),
        episodes: (previous?.episodes ?? 0) + Number(clip && !previous?.clip),
        trueWindows: (previous?.trueWindows ?? 0) + Number(estimated),
        overs: (previous?.overs ?? 0) + Number(over),
        maxDb: sample ? Math.max(previous?.maxDb ?? frame.peakDb, frame.peakDb) : previous?.maxDb,
        maxTp: estimated ? Math.max(previous?.maxTp ?? frame.truePeakDbtp, frame.truePeakDbtp) : previous?.maxTp
    }
}

// Histogram intersection of normalized band energies (mid, not stereo power).
function compareBands(a, b) {
    if (a?.length !== 31 || b?.length !== 31 || !a.every(Number.isFinite) || !b.every(Number.isFinite))
        return null
    const energy = db => db <= -120 ? 0 : Math.pow(10, db / 10)
    const sum = values => values.reduce((total,x) => total + x, 0)
    const pa = a.map(energy), pb = b.map(energy)
    const sa = sum(pa), sb = sum(pb)
    if (!sa || !sb) return null
    const common = pa.map((x,i) => Math.min(x/sa,pb[i]/sb))
    const total = sum(common)
    return { percent: Math.min(100, 100*total), common, strongest: total ? common.indexOf(Math.max(...common)) : -1 }
}

function bandFeatures(bands, hz, previous) {
    if (bands?.length !== 31 || hz?.length !== 31 || !hz.every(x => Number.isFinite(x) && x > 0)) return null
    const powers = bands.map(db => db <= -120 ? 0 : Math.pow(10, db/10))
    const sum = powers.reduce((s,x) => s+x, 0)
    if (!sum) return null
    const prior = compareBands(bands,previous)
    return {centroid: powers.reduce((s,x,i) => s+x*hz[i],0)/sum, dominant: hz[powers.indexOf(Math.max(...powers))],
            change: prior ? 100-prior.percent : null}
}
