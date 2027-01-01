import assert from 'node:assert/strict';
import SwaggerUIBundle from 'swagger-ui-dist/swagger-ui-bundle.js';

export async function swaggerClient(base, diagnostic = () => {}) {
  const documentationRequest = { headers: { connection: 'close' } };
  const { fn } = SwaggerUIBundle.plugins.SwaggerClient({ configs: {}, getConfigs: () => ({}) });
  const contextUrl = base + '/api/openapi.json';
  const published = await fn.fetch({ url: contextUrl, ...documentationRequest });
  diagnostic('OpenAPI : HTTP ' + published.status);
  const openapi = published.body;
  assert.equal(published.status, 200);
  assert.equal(openapi.openapi, '3.1.0');
  const resolved = await fn.resolve({ spec: openapi, url: contextUrl });
  assert.deepEqual(resolved.errors ?? [], []);
  diagnostic('Résolution OpenAPI : aucune erreur');
  const spec = resolved.spec;
  const invoke = async (operationId, parameters = {}, requestBody, expected = 200) => {
    const req = {
      spec,
      operationId,
      contextUrl,
      parameters,
      requestContentType: 'application/json',
      responseContentType: 'application/json',
      ...(requestBody !== undefined && { requestBody }),
    };
    let response;
    try {
      response = await fn.execute(req);
    } catch (error) {
      if (!error.response) throw new Error(operationId + ' : ' + error.message, { cause: error });
      response = error.response;
    }
    assert.equal(response.status, expected, JSON.stringify(response.body));
    diagnostic(operationId + ' → HTTP ' + response.status);
    return response.body;
  };

  const example = (path, method, name) =>
    openapi.paths[path][method].requestBody.content['application/json'].examples[name].value;
  return { openapi, invoke, example };
}
