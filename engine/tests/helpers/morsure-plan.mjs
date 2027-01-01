import { startHarness } from './api-harness.js';
import { morsureSwagger } from './morsure-swagger.js';
const h = await startHarness({ running: false });
try {
  const { plan } = await morsureSwagger(h.base);
  process.stdout.write(JSON.stringify(plan.defs));
} finally {
  await h.close();
}
