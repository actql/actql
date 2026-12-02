import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {test} from 'node:test';
import {parameterPrograms} from './parameter-schema.mjs';
import {checkProjectionSchemas, type ProjectionRegistry} from './carrier-projection-schema.mjs';

test('explicit carrier projections require true in both embedded programs', () => {
  const registry: ProjectionRegistry = JSON.parse(readFileSync('spec/contracts/actql-protocol-schemas.json', 'utf8'));
  checkProjectionSchemas(registry);
  for (const index of [0, 1]) for (const operation of ['events', 'vectors'] as const) {
    const copy = structuredClone(registry);
    parameterPrograms(copy)[index].properties.steps.items.properties[operation] = {};
    assert.throws(() => checkProjectionSchemas(copy));
  }
});
