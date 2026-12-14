// Puissances K sommées selon BS.1770. Le silence n’a pas de valeur finie en LUFS.
export const lufs = (power) => (power > 0 ? -0.691 + 10 * Math.log10(power) : null);

// Historique borné par la résolution de 0,1 LU, sans conserver les trames audio.
// L’énergie des blocs est accumulée sans arrondi. Le seuil relatif est appliqué
// aux classes après exclusion des blocs à −70 LUFS ou moins.
class Blocks {
  bins = new Map();
  sum = 0;
  count = 0;

  add(power) {
    const level = lufs(power);
    if (level === null || level <= -70) return;
    const bin = Math.round(level * 10);
    const item = this.bins.get(bin) ?? { sum: 0, count: 0 };
    item.sum += power;
    item.count++;
    this.bins.set(bin, item);
    this.sum += power;
    this.count++;
  }

  measure(range) {
    if (!this.count) return null;
    const gate = lufs(this.sum / this.count) - (range ? 20 : 10);
    let sum = 0,
      count = 0;
    const keys = [];
    for (const [key, item] of this.bins) {
      if (lufs(item.sum / item.count) <= gate) continue;
      sum += item.sum;
      count += item.count;
      if (range) keys.push(key);
    }
    if (!range) return lufs(sum / count);
    if (count < 2) return null;
    keys.sort((a, b) => a - b);
    const percentile = (fraction) => {
      let rank = Math.round(fraction * (count - 1));
      for (const key of keys) {
        rank -= this.bins.get(key).count;
        if (rank < 0) return key;
      }
    };
    return (percentile(0.95) - percentile(0.1)) / 10;
  }
}

export class Loudness {
  #momentary = new Blocks();
  #short = new Blocks();
  #last = 0;
  integratedLufs = null;
  loudnessRangeLu = null;
  shortLufs = null;

  // Un changement de nœud remet les fenêtres courtes à zéro, pas le programme intégré.
  restartWindow() {
    this.#last = 0;
    this.shortLufs = null;
  }

  // Première impulsion à t=0. Pas de 100 ms pour I, de 1 s pour LRA (EBU Tech 3342).
  add(count, momentary, short) {
    if (count <= this.#last) return;
    this.#last = count;
    if (count >= 5) {
      this.#momentary.add(momentary);
      this.integratedLufs = this.#momentary.measure(false);
    }
    if (count >= 31) {
      this.shortLufs = lufs(short);
      if ((count - 1) % 10 === 0) {
        this.#short.add(short);
        this.loudnessRangeLu = this.#short.measure(true);
      }
    }
  }
}
