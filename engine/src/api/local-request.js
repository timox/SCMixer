import { ApiError } from '../contract/errors.js';

/** Commande émise depuis cette machine (VST3, chemin de fichier) : refuse un appel relayé par une page web. */
export function assertLocal(req, message) {
  const { host, origin } = req.headers;
  if (!/^(localhost|127\.0\.0\.1)(:\d+)?$/i.test(host ?? '') || (origin && origin !== 'http://' + host))
    throw new ApiError('VALIDATION', 400, message);
}
