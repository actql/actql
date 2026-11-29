import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {parameterPrograms, type ProgramRegistry} from './parameter-schema.mjs';
import {machineCid} from './actql-spec-family.mjs';

type CarrierProjection = 'events' | 'vectors';
type ProjectionSchema = {const?: boolean};
type ProjectionProgram = {
  properties: {steps: {items: {properties: Record<CarrierProjection, ProjectionSchema>}}};
};
export type ProjectionRegistry = ProgramRegistry<ProjectionProgram>;

const projections: readonly CarrierProjection[] = ['events', 'vectors'];

export function checkProjectionSchemas(registry: ProjectionRegistry) {
  for (const program of parameterPrograms(registry)) {
    const properties = program.properties.steps.items.properties;
    for (const operation of projections) {
      assert.deepEqual(properties[operation], {const: true});
    }
  }
  for (const [name, body] of Object.entries(registry.artifact_schemas)) {
    assert.equal(registry.artifact_schema_cids[name], machineCid(body));
  }
  assert.equal(registry.artifact_registry_cid, machineCid(registry.artifact_schemas));
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const path = 'spec/contracts/actql-protocol-schemas.json';
  const registry: ProjectionRegistry = JSON.parse(readFileSync(path, 'utf8'));
  if (process.argv.includes('--write')) {
    for (const program of parameterPrograms(registry)) {
      for (const operation of projections) {
        program.properties.steps.items.properties[operation] = {const: true};
      }
    }
    for (const [name, body] of Object.entries(registry.artifact_schemas)) {
      registry.artifact_schema_cids[name] = machineCid(body);
    }
    registry.artifact_registry_cid = machineCid(registry.artifact_schemas);
    writeFileSync(path, JSON.stringify(registry, null, 2) + '\n');
  }
  checkProjectionSchemas(registry);
  console.log('Carrier projection schemas and artifact pins verified.');
}
