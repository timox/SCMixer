// Sert la maquette et relaie /api vers un moteur : même origine, donc aucun réglage à changer dans le moteur.
//   node serveur.mjs                         moteur d'essai sans audio, données temporaires
//   node serveur.mjs http://127.0.0.1:3100   moteur déjà lancé (ses circuits sont alors réellement modifiés)
import http from 'node:http';
import net from 'node:net';
import { readFile } from 'node:fs/promises';
import { extname } from 'node:path';

const types = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.ttf': 'font/ttf' };
const ici = new URL('./', import.meta.url);
const polices = new URL('../../../assets/design-system/design-system/fonts/', ici);
const fichiers = new Set(['index.html', 'maquette.css', 'api.js', 'graphe.js', 'maquette.js']);
const base =
  process.argv[2] ??
  (await (await import('../../../engine/tests/helpers/api-harness.js')).startHarness({ running: false })).base;
const moteur = new URL(base);

const serveur = http.createServer(async (demande, reponse) => {
  if (demande.url.startsWith('/api/')) {
    const { origin: _origine, ...entetes } = demande.headers;
    const relais = http.request(
      new URL(demande.url, moteur),
      { method: demande.method, headers: { ...entetes, host: moteur.host } },
      (retour) => {
        reponse.writeHead(retour.statusCode, retour.headers);
        retour.pipe(reponse);
      },
    );
    relais.on('error', () => reponse.writeHead(502).end('Moteur injoignable'));
    demande.pipe(relais);
    return;
  }
  const nom = demande.url === '/' ? 'index.html' : demande.url.slice(1);
  const police = /^fonts\/(IBMPlex[\w-]+\.ttf)$/.exec(nom);
  if (!police && !fichiers.has(nom)) return reponse.writeHead(404).end();
  reponse.writeHead(200, { 'content-type': types[extname(nom)], 'cache-control': 'no-store' });
  reponse.end(await readFile(police ? new URL(police[1], polices) : new URL(nom, ici)));
});
serveur.on('upgrade', (demande, client, tete) => {
  const amont = net.connect(moteur.port, moteur.hostname, () => {
    const entetes = Object.entries({ ...demande.headers, host: moteur.host, origin: moteur.origin });
    amont.write(`GET ${demande.url} HTTP/1.1\r\n${entetes.map(([k, v]) => k + ': ' + v).join('\r\n')}\r\n\r\n`);
    amont.write(tete);
    amont.pipe(client).pipe(amont);
  });
  amont.on('error', () => client.destroy());
  client.on('error', () => amont.destroy());
});
serveur.listen(Number(process.env.PORT ?? 3200), '127.0.0.1', () =>
  console.log(`Maquette : http://127.0.0.1:${serveur.address().port}  ·  moteur : ${base}`),
);
