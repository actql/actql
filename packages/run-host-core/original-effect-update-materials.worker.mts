import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const publicEntry = '@actql/run-host-core';
const {admitRequestFields, admitEffectRunMaterials, restoreEffectRunNormalization,
  privateRunDefinition, requestFields} = await import(publicEntry) as typeof import('./index.mjs');

const saved = JSON.parse(readFileSync(0, 'utf8')) as {
  definitionCid: string;
  request: Parameters<typeof admitRequestFields>[0];
  materialWire: string;
};
const expected = admitRequestFields(saved.request);
const restored = admitEffectRunMaterials(saved.materialWire, saved.definitionCid, {rela: true}, undefined, expected);
assert(restored.request);

process.stdout.write(JSON.stringify({definition: privateRunDefinition(restored.definition),
  request: requestFields(restored.request), journal: restoreEffectRunNormalization(restored)}));
