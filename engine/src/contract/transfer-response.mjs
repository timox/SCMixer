// Courbes de transfert statiques du compresseur, du limiteur et du clipper.
export function evaluateTransfer(kind, args) {
    if (!['compressorCurve', 'limiterCurve', 'clipperCurve'].includes(kind))
        throw new Error('Courbe de transfert inconnue : ' + kind);
    return transfer(...args, kind);
}

function transfer(stage, low, high, points, kind) {
    if (points < 2 || !(high > low)) return [];
    return Array.from({length:points}, (_,i) => {
        const x = low+(high-low)*i/(points-1);
        if (kind === 'clipperCurve') {
            const a = stage.lo ?? -1, b = stage.hi ?? 1;
            return {in:x, out:stage.enabled ? Math.max(Math.min(a,b), Math.min(Math.max(a,b),x)) : x};
        }
        let y = x;
        if (kind === 'limiterCurve') {
            if (stage.enabled) y = Math.min(x,stage.ceilingDb ?? 0);
        } else if (!stage.bypass) {
            const t = stage.thresholdDb ?? 0;
            y = t+(x-t)*(x <= t ? stage.slopeBelow ?? 1 : stage.slopeAbove ?? 1)+gainDb(stage.mul ?? 1);
        }
        return {inDb:x,outDb:y};
    });
}

function gainDb(gain) {
    return gain > 0 ? Math.max(-120, 20 * Math.log10(gain)) : -120;
}
