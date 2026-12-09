import fs from 'node:fs';
import path from 'node:path';
import { materialize, storedSession } from './session-lanes.js';
import { Session } from '../contract/schemas.js';
import {
  checkLaneOwners,
  normalizeFixedSettings,
  emptySession,
  migrateLegacyOutputFields,
  validateChannels,
} from './session-model.js';
import { writeJsonAtomic } from './atomic-file.js';

export class SessionStore {
  constructor(dataDir) {
    this.file = path.join(dataDir, 'session.json');
    /** Message du dernier chargement si une session d'une version antérieure a été supprimée. */
    this.discarded = null;
  }

  load() {
    this.discarded = null;
    if (!fs.existsSync(this.file)) return emptySession();
    const unreadable = (why) => new Error(`Session illisible : ${this.file} (${why})`);
    let raw;
    try {
      raw = fs.readFileSync(this.file, 'utf8');
    } catch (e) {
      throw unreadable(e.message);
    }
    let json;
    try {
      json = JSON.parse(raw);
    } catch (e) {
      throw unreadable(`JSON invalide : ${e.message}`);
    }
    if (Number.isInteger(json?.version) && json.version < 5) {
      // Décision du 9 décembre 2026 : pas de migration, les sessions des versions antérieures sont supprimées
      // (version 5 : bandes en couloirs).
      fs.rmSync(this.file, { force: true });
      this.discarded = `Session de version ${json.version} supprimée : le modèle couloir (version 5) ne la reprend pas.`;
      return emptySession();
    }
    const r = Session.safeParse(migrateLegacyOutputFields(json));
    if (!r.success) {
      const detail = r.error.issues.map((i) => `${i.path.join('.') || '(racine)'} : ${i.message}`).join(' ; ');
      throw unreadable(detail);
    }
    try {
      validateChannels(r.data.sources);
      checkLaneOwners(r.data.sources, r.data.lanes);
      normalizeFixedSettings(r.data.lanes);
    } catch (e) {
      throw unreadable(e.message);
    }
    return materialize(r.data);
  }

  save(session) {
    writeJsonAtomic(this.file, storedSession(session));
  }
}
