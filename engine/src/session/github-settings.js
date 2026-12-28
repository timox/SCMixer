import fs from 'node:fs';
import path from 'node:path';
import { z } from 'zod';
import { ApiError, codes } from '../contract/errors.js';
import { writeJsonAtomic } from './atomic-file.js';

export const DEFAULT_REPOSITORY = 'timox/SCMixer-Builder';
export const DEFAULT_REF = 'main';
export const WORKFLOW = 'portable.yml';
/** Page des exécutions du workflow dans le dépôt réellement utilisé. */
export const workflowRuns = (repository, workflow = WORKFLOW) =>
  `https://github.com/${repository}/actions/workflows/${workflow}`;
/** Page des portables publiés dans ce dépôt. La liste entière : chaque modèle a ses propres versions. */
export const publishedPortables = (repository) => `https://github.com/${repository}/releases`;
// Dépôts officiels, publics : leurs artefacts contiennent le modèle et les sources.
const OFFICIAL = ['timox/scmixer-builder', 'timox/scmixer'];
const VARIABLES = { token: 'SCMIXER_GITHUB_TOKEN', repository: 'SCMIXER_GITHUB_REPO', ref: 'SCMIXER_GITHUB_REF' };

const token = z
  .string()
  .max(512)
  .regex(/^[A-Za-z0-9_]*$/, 'lettres, chiffres et _ attendus');
const repository = z
  .string()
  .max(140)
  .regex(/^([A-Za-z0-9-]+\/[A-Za-z0-9._-]+)?$/, 'propriétaire/dépôt attendu');
const ref = z
  .string()
  .max(200)
  .regex(/^(?!.*\.\.)[A-Za-z0-9._/-]*$/, 'nom de branche attendu');
/** Un champ absent garde sa valeur, un champ vide l'efface. */
export const GithubSettingsUpdate = z.strictObject({
  token: token.optional(),
  repository: repository.optional(),
  ref: ref.optional(),
});

/**
 * Accès à GitHub Actions pour la compilation des portables. Une variable d'environnement l'emporte sur le fichier
 * `github.json` du dossier de données, écrit depuis l'éditeur de maquette et lisible par le seul utilisateur.
 */
export class GithubSettings {
  constructor(dataDir, env = process.env) {
    this.file = path.join(dataDir, 'github.json');
    this.env = env;
  }

  #stored() {
    let text;
    try {
      text = fs.readFileSync(this.file, 'utf8');
    } catch (error) {
      if (error.code === 'ENOENT') return {};
      throw new ApiError('VALIDATION', codes.VALIDATION, `Réglages GitHub illisibles : ${this.file}.`);
    }
    try {
      return GithubSettingsUpdate.parse(JSON.parse(text));
    } catch {
      // Le contenu n'est pas cité : il peut porter le jeton.
      throw new ApiError(
        'VALIDATION',
        codes.VALIDATION,
        `Réglages GitHub invalides : ${this.file}. Supprimez ce fichier.`,
      );
    }
  }

  /** Réglages utilisés par la compilation, jeton compris : ne pas les renvoyer par l'API. */
  current() {
    const stored = this.#stored();
    const pick = (key) => this.env[VARIABLES[key]]?.trim() || stored[key] || '';
    return {
      token: pick('token'),
      repository: pick('repository') || DEFAULT_REPOSITORY,
      ref: pick('ref') || DEFAULT_REF,
    };
  }

  /**
   * Réglages d'un envoi. `target` est la destination que l'éditeur a affichée : un modèle ne part pas ailleurs si les
   * réglages ont changé entre-temps.
   */
  forTarget(target) {
    const settings = this.current();
    if (target && (target.repository !== settings.repository || target.ref !== settings.ref))
      throw new ApiError(
        'GITHUB_TARGET_CHANGED',
        codes.GITHUB_TARGET_CHANGED,
        `La destination a changé : ${settings.repository}, branche ${settings.ref}. Vérifiez-la, puis relancez.`,
      );
    return settings;
  }

  /** État publié par l'API : la présence du jeton, jamais sa valeur. */
  describe() {
    const { token: secret, repository: repo, ref: branch } = this.current();
    return {
      tokenSet: !!secret,
      repository: repo,
      ref: branch,
      runs: workflowRuns(repo),
      releases: publishedPortables(repo),
      official: OFFICIAL.includes(repo.toLowerCase()),
      environment: Object.values(VARIABLES).filter((name) => this.env[name]?.trim()),
      file: this.file,
    };
  }

  update(change) {
    const next = Object.fromEntries(Object.entries({ ...this.#stored(), ...change }).filter(([, value]) => value));
    if (Object.keys(next).length) writeJsonAtomic(this.file, next, { mode: 0o600 });
    else fs.rmSync(this.file, { force: true });
    return this.describe();
  }
}
