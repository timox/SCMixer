// Seul accès au moteur. Aucune adresse n'est écrite ici ni ailleurs : une commande désigne une opération du contrat
// publié (operationId, ou « MÉTHODE adresse » quand le contrat n'en donne pas), et l'adresse, la méthode et les paramètres viennent de ce contrat. Une opération absente du
// contrat ne peut pas être exécutée. Aucune reprise, aucune valeur de remplacement : un refus est rendu tel quel.
const CONTRAT = '/api/openapi.json';

const figer = (valeur) => {
  if (valeur && typeof valeur === 'object' && !Object.isFrozen(valeur)) {
    Object.freeze(valeur);
    Object.values(valeur).forEach(figer);
  }
  return valeur;
};

export class Refus extends Error {
  constructor(operation, statut, code, message) {
    super(message);
    Object.assign(this, { operation, statut, code });
  }
}

export class Api {
  #operations = new Map();
  journal = [];

  static async ouvrir() {
    const api = new Api();
    const reponse = await fetch(CONTRAT);
    if (!reponse.ok) throw new Refus('contrat', reponse.status, '', 'Contrat illisible');
    api.contrat = figer(await reponse.json());
    for (const [chemin, methodes] of Object.entries(api.contrat.paths))
      for (const [methode, operation] of Object.entries(methodes))
        if (operation.responses)
          api.#operations.set(operation.operationId ?? methode.toUpperCase() + ' ' + chemin, {
            chemin,
            methode,
            operation,
          });
    return api;
  }

  connait(operationId) {
    return this.#operations.has(operationId);
  }

  exemple(operationId, nom) {
    return this.#operations.get(operationId)?.operation.requestBody?.content['application/json'].examples?.[nom]?.value;
  }

  schema(nom) {
    return this.contrat.components.schemas[nom];
  }

  async executer(operationId, parametres = {}, corps) {
    const cible = this.#operations.get(operationId);
    if (!cible) throw new Refus(operationId, 0, 'HORS_CONTRAT', 'Opération absente du contrat : ' + operationId);
    const reste = { ...parametres };
    const chemin = cible.chemin.replace(/\{(\w+)\}/g, (_, nom) => {
      const valeur = reste[nom];
      delete reste[nom];
      return encodeURIComponent(valeur);
    });
    const suite = new URLSearchParams(reste).toString();
    const debut = performance.now();
    const reponse = await fetch(chemin + (suite && '?' + suite), {
      method: cible.methode.toUpperCase(),
      ...(corps !== undefined && { headers: { 'content-type': 'application/json' }, body: JSON.stringify(corps) }),
    });
    const contenu = await reponse.json();
    this.journal.unshift({
      operationId,
      requete: cible.methode.toUpperCase() + ' ' + cible.chemin,
      statut: reponse.status,
      ms: Math.round(performance.now() - debut),
      revision: corps?.revision ?? parametres.revision,
    });
    if (!reponse.ok) throw new Refus(operationId, reponse.status, contenu.error?.code, contenu.error?.message);
    return figer(contenu);
  }

  ecouter(recevoir, etat) {
    const flux = new WebSocket(location.origin.replace(/^http/, 'ws') + '/api/ws');
    flux.onopen = () => etat(true);
    flux.onclose = () => etat(false);
    flux.onmessage = ({ data }) => {
      const { type, data: fait } = JSON.parse(data);
      recevoir(type, fait);
    };
  }
}
