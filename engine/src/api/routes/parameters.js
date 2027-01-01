import { helpBlocks } from '../schelp-blocks.js';
import fs from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { route } from '../async-route.js';
import { buildParameterCatalog } from '../../contract/descriptors.js';
import { DEFAULT_SC_DIR } from '../../runtime/engine-process.js';
import { resolveVstExtension } from '../../runtime/vst-extension.js';

const html = (text) =>
  text.replace(/[&<>"']/g, (char) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char]);
const bundledHelpRoot = fileURLToPath(new URL('../../../', import.meta.url));
const inlineHelp = (text) =>
  html(text)
    .replace(/(code|emphasis|strong)::([^:]+)::/gi, (_, kind, content) => {
      const tag = kind.toLowerCase() === 'emphasis' ? 'em' : kind.toLowerCase();
      return `<${tag}>${content}</${tag}>`;
    })
    .replace(/link::Classes\/([A-Za-z]\w*)(?:#[^:]*)?::/gi, (_, name) => `<a href="${name}">${name}</a>`);

function helpPage(name, source) {
  const sections = source.split(/(^code::[^\S\n]*\n[\s\S]*?^::\s*$)/m).map((chunk) => {
    if (chunk.startsWith('code::'))
      return `<pre>${html(chunk.replace(/^code::\s*/i, '').replace(/\s*::\s*$/, ''))}</pre>`;
    return chunk
      .split(/\r?\n/)
      .map((line) => {
        const heading =
          /^(argument|method|summary|section|subsection|description|classmethods|instancemethods|examples)::\s*(.*)/i.exec(
            line.trim(),
          );
        if (heading) {
          const label = heading[2] || heading[1];
          return `<h2>${inlineHelp(label)}</h2>`;
        }
        return /^(class|related|categories)::/i.test(line) ? '' : `<div>${inlineHelp(line)}</div>`;
      })
      .join('');
  });
  return `<!doctype html><meta charset="utf-8"><title>${html(name)} — SuperCollider</title>
<style>body{font:16px/1.6 system-ui;max-width:52rem;margin:3rem auto;padding:0 1.25rem;color:#d9dde4;background:#16181c}h2,a{color:#76c2fa}h2{font-size:1.04rem;margin:1.3rem 0 .25rem}pre{padding:1rem;background:#272b33;overflow:auto;line-height:1.5}</style>
<h1>${html(name)}</h1><p>Aide locale SuperCollider · ${html(name)}.schelp</p>${sections.join('')}`;
}

/** Catalogue statique : publié moteur arrêté, sans lecture de la session. */
export function registerParameterRoutes(api, engine, scDir = DEFAULT_SC_DIR, variants) {
  api.get(
    '/parameters',
    route((req, res) => res.json(buildParameterCatalog(engine.state().models, variants.compositions()))),
  );
  api.get(
    '/supercollider/help/:name',
    route(async (req, res) => {
      const { name } = req.params;
      if (!/^[A-Za-z][A-Za-z0-9_]*$/.test(name)) return res.sendStatus(404);
      for (const root of new Set([scDir, bundledHelpRoot, DEFAULT_SC_DIR, resolveVstExtension()].filter(Boolean))) {
        try {
          const source = await fs.readFile(path.join(root, 'HelpSource', 'Classes', `${name}.schelp`), 'utf8');
          if (req.query.format === 'json') return res.json(helpBlocks(name, source));
          return res.type('html').send(helpPage(name, source));
        } catch (error) {
          if (error.code !== 'ENOENT') throw error;
        }
      }
      return res.sendStatus(404);
    }),
  );
}
