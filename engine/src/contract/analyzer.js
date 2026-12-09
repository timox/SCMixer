export const ANALYZER_BANDS_HZ = Object.freeze(Array.from({ length: 31 }, (_, i) => 1000 * 2 ** ((i - 17) / 3)));
export const ANALYZER_RATE_HZ = 15;

/** Spectre par couloir : mêmes bandes et même cadence que l'analyseur Master, un seul signal (mid). */
export const LANE_SPECTRUM_BANDS_HZ = ANALYZER_BANDS_HZ;
export const LANE_SPECTRUM_RATE_HZ = ANALYZER_RATE_HZ;
