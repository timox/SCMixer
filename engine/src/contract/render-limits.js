/** Bornes du rendu hors ligne du Master, publiées par GET /api/render : l'interface ne fixe aucune plage. */
export const RENDER_LIMITS = Object.freeze({
  tailSeconds: Object.freeze({ min: 0, max: 60, step: 0.5, default: 5 }),
  durationSeconds: Object.freeze({ min: 1, max: 4 * 3600, step: 1, default: 60 }),
});
