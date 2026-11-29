import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {admitRequestFields, admitEffectRunMaterials, restoreEffectRunNormalization,
  privateRunDefinition, requestFields} from '@actql/run-host-core';

const saved: unknown = JSON.parse(readFileSync(0, 'utf8'));
assert(saved && typeof saved === 'object' && 'request' in saved &&
  'materialWire' in saved && typeof saved.materialWire === 'string' &&
  'definitionCid' in saved && typeof saved.definitionCid === 'string');
const expected = admitRequestFields(saved.request as Parameters<typeof admitRequestFields>[0]);
const restored = admitEffectRunMaterials(saved.materialWire, saved.definitionCid,
  {rela: true}, undefined, expected);
assert(restored.request);
process.stdout.write(JSON.stringify({
  definitionCid: privateRunDefinition(restored.definition).cid,
  request: requestFields(restored.request),
  journal: restoreEffectRunNormalization(restored),
}));
