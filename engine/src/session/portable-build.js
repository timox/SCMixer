import { gzipSync } from 'node:zlib';
import { randomBytes } from 'node:crypto';
import { ApiError, codes } from '../contract/errors.js';
import { WORKFLOW, workflowRuns } from './github-settings.js';

// Lancement de la compilation d'un modèle portable par l'API GitHub (workflow portable.yml), sans passer par le
// formulaire : un workflow_dispatch accepte au plus 65 535 caractères d'entrées, alors qu'un export indenté en fait
// vite plus de 100 000. Le moteur envoie donc l'export minifié, compressé en gzip et encodé en base64, avec le
// préfixe que profile_data.py reconnaît.
export const COMPACT = 'scmixer.gz64:';
const INPUT_LIMIT = 60000;

export function compactModel(exported) {
  return COMPACT + gzipSync(Buffer.from(JSON.stringify(exported)), { level: 9 }).toString('base64');
}

// Nom public accepté par le workflow (lettres ASCII, chiffres, espaces et tirets, commençant par une lettre ou un
// chiffre) ; un nom sans équivalent laisse le nom générique du build.
export function workflowName(name) {
  const ascii = String(name ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .replace(/[^A-Za-z0-9 -]+/g, '-')
    .replace(/^[ -]+|[ -]+$/g, '')
    .replace(/ {2,}/g, ' ')
    .slice(0, 60)
    .trim();
  return /^[A-Za-z0-9][A-Za-z0-9 -]*$/.test(ascii) ? ascii : '';
}

// The same public identity is used by the JSON export and the workflow, independently of the local title.
function validVst3Name(value) {
  return (
    /^[a-zA-Z0-9][a-zA-Z0-9_ -]{0,59}$/.test(value) &&
    !value.endsWith(' ') &&
    !/^(con|prn|aux|nul|com[1-9]|lpt[1-9])$/i.test(value)
  );
}

export function suggestedVst3Name(title) {
  return validVst3Name(title) ? title : workflowName(title);
}

export function checkedVst3Name(value) {
  if (!validVst3Name(value))
    throw new ApiError(
      'VALIDATION',
      codes.VALIDATION,
      'Nom VST3 invalide. Utilisez 1 à 60 caractères ASCII, commencez par une lettre ou un chiffre, évitez les noms Windows réservés et les espaces finaux. Séparateurs acceptés : espace, _ et -.',
    );
  return value;
}

export async function dispatchPortableBuild(exported, { verifyAudio = false } = {}, settings) {
  if (!settings.token)
    throw new ApiError(
      'GITHUB_TOKEN_MISSING',
      codes.GITHUB_TOKEN_MISSING,
      'Jeton GitHub absent · Renseignez-le dans Exporter › Réglages GitHub… (droit Actions en écriture sur le dépôt).',
    );
  const vst = exported.deliveryTarget === 'vst3';
  if (exported.hostInterface && settings.repository.toLowerCase() === 'timox/scmixer-builder')
    throw new ApiError(
      'VALIDATION',
      codes.VALIDATION,
      'Le nouveau contrat d’interface VST3 exige le workflow intégré à SCMixer. Choisissez timox/SCMixer ou une copie de SCMixer.',
    );
  const workflow = vst ? 'vst3.yml' : WORKFLOW;
  const model = compactModel(exported);
  if (model.length > INPUT_LIMIT)
    throw new ApiError(
      'VALIDATION',
      codes.VALIDATION,
      `Modèle trop volumineux pour GitHub Actions même compressé (${model.length} caractères, ${INPUT_LIMIT} au plus).`,
    );
  const request = 'scmixer-' + randomBytes(4).toString('hex');
  const name = workflowName(exported.modelName);
  const inputs = vst
    ? { model, request, model_name: exported.modelName }
    : { model, verify_audio: Boolean(verifyAudio), request, ...(name && { model_name: name }) };
  const url = `https://api.github.com/repos/${settings.repository}/actions/workflows/${workflow}/dispatches`;
  let response;
  try {
    response = await fetch(url, {
      method: 'POST',
      headers: {
        Accept: 'application/vnd.github+json',
        Authorization: `Bearer ${settings.token}`,
        'X-GitHub-Api-Version': '2022-11-28',
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ ref: settings.ref, inputs }),
      signal: AbortSignal.timeout(20000),
    });
  } catch (error) {
    throw new ApiError('GITHUB_DISPATCH_FAILED', codes.GITHUB_DISPATCH_FAILED, `GitHub injoignable · ${error.message}`);
  }
  if (response.status !== 204) {
    let detail = '';
    try {
      detail = (await response.json()).message ?? '';
    } catch {
      // Réponse sans JSON : le statut suffit.
    }
    // GitHub répond 404 pour un dépôt invisible avec ce jeton comme pour un workflow absent. Aucun autre dépôt n'est
    // essayé : le modèle ne part que vers la destination choisie.
    const hint =
      response.status === 404
        ? ` · Vérifiez que ${settings.repository} contient .github/workflows/${workflow} sur sa branche par défaut et ` +
          `que le jeton y a accès (Exporter › Réglages GitHub…)`
        : response.status === 401 || response.status === 403
          ? ' · Vérifiez le jeton dans Exporter › Réglages GitHub… et son droit Actions en écriture sur ' +
            settings.repository
          : response.status === 422
            ? ` · Vérifiez que la branche ${settings.ref} existe dans ${settings.repository} et contient ${workflow}`
            : '';
    throw new ApiError(
      'GITHUB_DISPATCH_FAILED',
      codes.GITHUB_DISPATCH_FAILED,
      `GitHub a refusé la compilation (${response.status}${detail ? ' : ' + detail : ''})${hint}.`,
    );
  }
  return {
    request,
    repository: settings.repository,
    ref: settings.ref,
    modelName: vst ? exported.modelName : name,
    characters: model.length,
    runs: workflowRuns(settings.repository, workflow),
  };
}
