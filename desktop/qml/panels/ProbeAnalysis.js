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
