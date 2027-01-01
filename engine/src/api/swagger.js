import { getAbsoluteFSPath } from 'swagger-ui-dist';
import path from 'node:path';

const assets = getAbsoluteFSPath();

// Serve only the assets we actually use, from the pinned local package.
// No CDN, external validator or default remote example specification.
export function registerSwagger(app) {
  app.get('/swagger', (_req, res) => {
    res
      .set(
        'Content-Security-Policy',
        "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; font-src 'self' data:; frame-ancestors 'none'",
      )
      .type('html').send(`<!doctype html>
<html lang="fr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>SCMixer — API</title><link rel="stylesheet" href="/swagger/swagger-ui.css"></head>
<body><div id="swagger-ui"></div><script src="/swagger/swagger-ui-bundle.js"></script>
<script src="/swagger/init.js"></script></body></html>`);
  });
  for (const filename of ['swagger-ui.css', 'swagger-ui-bundle.js']) {
    app.get('/swagger/' + filename, (_req, res) => res.sendFile(path.join(assets, filename)));
  }
  app.get('/swagger/init.js', (_req, res) =>
    res.type('application/javascript').send(`SwaggerUIBundle({
  url: '/api/openapi.json',
  dom_id: '#swagger-ui',
  deepLinking: true,
  validatorUrl: null,
  layout: 'BaseLayout'
});`),
  );
}
