import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {machineCid} from './actql-spec-family.mjs';
import type {ArtifactRegistry} from './invocation-bindings-contract.mjs';

const path = 'spec/contracts/actql-protocol-schemas.json';
const version = 'actql-observation-set/0.1';
export const modelSlotCaptureReferences = Object.freeze({
  type: 'array', uniqueItems: true,
  items: {type: 'string', pattern: '^sha256:[0-9a-f]{64}$'},
});

type ObservationSchema = {
  required: string[];
  additionalProperties: boolean;
  properties?: {version?: {const?: string}; model_slot_capture_cids?: typeof modelSlotCaptureReferences};
};

// Update every embedded ObservationSet, including receipt and capture copies.
// Existing non-model bodies omit this optional field and keep their identities.
export function applyModelSlotObservationSchema<Registry extends
  Pick<ArtifactRegistry, 'artifact_schemas' | 'artifact_schema_cids'>>(registry: Registry) {
  const next = structuredClone(registry) as Registry & Pick<ArtifactRegistry, 'artifact_registry_cid'>;
  function visit(value: unknown) {
    if (value === null || typeof value !== 'object') return;
    if ((value as ObservationSchema).properties?.version?.const === version) {
      (value as Required<ObservationSchema>).properties.model_slot_capture_cids =
        structuredClone(modelSlotCaptureReferences);
    }
    for (const child of Object.values(value)) visit(child);
  }
  visit(next.artifact_schemas);
  for (const [name, schema] of Object.entries(next.artifact_schemas)) {
    next.artifact_schema_cids[name] = machineCid(schema);
  }
  next.artifact_registry_cid = machineCid(next.artifact_schemas);
  return next;
}

export function checkModelSlotObservationSchema(registry: ArtifactRegistry) {
  assert.deepEqual(registry, applyModelSlotObservationSchema(registry));
  const schema = registry.artifact_schemas.observation_set as Required<ObservationSchema>;
  assert.equal(schema.additionalProperties, false);
  assert.ok(!schema.required.includes('model_slot_capture_cids'));
  assert.deepEqual(schema.properties.model_slot_capture_cids,
    modelSlotCaptureReferences);
  assert.equal(Object.hasOwn(schema.properties, 'model_capture_bundle_cids'),
    false);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  let registry: ArtifactRegistry = JSON.parse(readFileSync(path, 'utf8'));
  if (process.argv.includes('--write')) {
    registry = applyModelSlotObservationSchema(registry);
    writeFileSync(path, JSON.stringify(registry, null, 2) + '\n');
  }
  checkModelSlotObservationSchema(registry);
}
