// The standalone generator uses the same explicit presentation contract as the API.
// Input is data only, never a JS module supplied by a model.
import { readFileSync } from 'node:fs';
import { LayoutSave, validatePortableLayout } from '../src/session/portable-layout.js';
import { graphCatalog } from '../src/session/portable-graph.js';

const { graph, layout, parameterSlots } = JSON.parse(readFileSync(0, 'utf8'));
const draft = LayoutSave.parse({ revision: '0'.repeat(64), layoutRevision: '', layout, icon: '' });
validatePortableLayout(graph, graphCatalog(graph), draft, parameterSlots);
