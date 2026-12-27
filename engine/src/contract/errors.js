export const codes = Object.freeze({
  VALIDATION: 400,
  NOT_FOUND: 404,
  CHANNEL_OVERLAP: 409,
  LANE_CHANGED: 409,
  MODEL_LAYOUT_CHANGED: 409,
  NO_DESTINATION: 409,
  CYCLE: 409,
  BUS_IN_USE: 409,
  MAX_BANDS: 409,
  MAX_DEPTH: 409,
  SUM_REQUIRED: 409,
  VST3_LAYOUT: 409,
  CHANNEL_LIMIT: 400,
  ENGINE_NOT_RUNNING: 409,
  ENGINE_BUSY: 409,
  ENGINE_RESTART_REQUIRED: 409,
  MODEL_UNAVAILABLE: 409,
  NATIVE_VARIANT: 409,
  VARIANT_NAME_EXISTS: 409,
  TIMOXVASIO_NOT_READY: 409,
  BENCH_RUNNING: 409,
  BENCH_NOT_RUNNING: 409,
  RECORDING_STATE: 409,
  RECORDING_FILE_EXISTS: 409,
  ANALYZER_STATE: 409,
  RECORDING_OPEN_FAILED: 502,
  SC_COMMAND_FAILED: 502,
  GITHUB_TOKEN_MISSING: 409,
  GITHUB_TARGET_CHANGED: 409,
  GITHUB_DISPATCH_FAILED: 502,
});

export class ApiError extends Error {
  constructor(code, status, message) {
    super(message);
    this.name = 'ApiError';
    this.code = code;
    this.status = status;
  }
}

/** Validation stricte d'un corps ou d'un contenu : 400 VALIDATION avec le détail des écarts. */
export function parse(schema, value, what) {
  const r = schema.safeParse(value);
  if (!r.success) {
    const detail = r.error.issues.map((i) => `${i.path.join('.') || '(racine)'} : ${i.message}`).join(' ; ');
    throw new ApiError('VALIDATION', codes.VALIDATION, `${what} invalide (${detail})`);
  }
  return r.data;
}
