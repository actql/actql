import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {checkModelProviderDefaultsSchema, loadProviderDefaultsRegistry, modelProviderHandlingSchema,
  type ProviderDefaultsRegistry} from './model-provider-defaults-contract.mjs';
import {machineCid} from './actql-spec-family.mjs';

const registry: ProviderDefaultsRegistry = loadProviderDefaultsRegistry();

function record(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

test('original provider defaults DATA has an owned closed machine grammar', () => {
  checkModelProviderDefaultsSchema(registry);
  const schema = registry.schemas.model_provider_defaults;
  assert.deepEqual(schema.required, ['models']);
  assert.equal(schema.additionalProperties, false);
  assert.deepEqual(schema.properties.default_model, {type: 'string', minLength: 1});
  assert.equal(schema.properties.models.items.additionalProperties, false);
  const generation = schema.properties.models.items.properties.generation_config;
  assert.equal(generation.additionalProperties, false);
  assert.deepEqual(generation.required, ['temperature', 'top_p', 'max_output_tokens']);
  assert.deepEqual(generation.properties.max_output_tokens,
    {type: 'integer', minimum: 1, maximum: 9007199254740991});
});

test('per-model handling keeps the existing closed envelope and original policy role', () => {
  const loaded: ProviderDefaultsRegistry = registry;
  checkModelProviderDefaultsSchema(loaded);
  const schema = modelProviderHandlingSchema();
  assert.deepEqual(loaded.schemas.model_provider_defaults.properties.models.items.properties.data_handling, schema);
  assert.deepEqual(schema.properties.schema, {const: 'actql.contract/0.1'});
  assert.deepEqual(schema.properties.kind, {const: 'request_data_handling'});
  assert.equal(schema.additionalProperties, false);
  assert.equal(schema.properties.body.additionalProperties, false);
  assert.deepEqual(schema.properties.body.properties.training_use, {const: 'forbidden'});
  for (const name of ['accepted_classifications', 'allowed_regions'] as const) {
    assert.equal(schema.properties.body.properties[name].minItems, 1);
    assert.equal(schema.properties.body.properties[name].uniqueItems, true);
  }
});

test('profile selection does not broaden historical explicit Task or binding bytes', () => {
  for (const [body, cid] of [
    [registry.schemas.model_task,
      'sha256:f0b78bb09840a99b56f6fe910be33b9f51dfcc6349834aa44bcc1b5de1e87a7f'],
    [registry.schemas.model_task_v02,
      'sha256:4d573d3b4ef25cfe72ad6d8c7bd1c9b13296e14801ea829f839f2461137c5734'],
    [registry.artifact_schemas.model_provider_binding,
      'sha256:a4a37e0016403b483aa267dca7aae6c682940d2b23343b95defbcac2a1ca92b3'],
  ]) assert.equal(machineCid(body), cid);
});

test('independent original configuration vectors retain exact text and changed identities', () => {
  const vectors: unknown = JSON.parse(readFileSync('portability/corpus/model-provider-defaults.json', 'utf8'));
  assert(record(vectors) && Array.isArray(vectors.cases));
  const entries: readonly unknown[] = vectors.cases;
  const identities = new Set<unknown>();
  const [first, second, decomposed] = entries.map(entry => {
    assert(record(entry) && typeof entry.wire === 'string');
    assert.equal('sha256:' + createHash('sha256').update(entry.wire).digest('hex'), entry.cid);
    identities.add(entry.cid);
    const decoded: unknown = JSON.parse(entry.wire);
    assert(record(decoded) && record(decoded.model_defaults));
    return decoded.model_defaults;
  });
  assert.equal(identities.size, entries.length);
  for (const [config, expected] of [[first, 100], [second, 200]] as const) {
    assert(config && Array.isArray(config.models));
    const model: unknown = config.models[0];
    assert(record(model) && record(model.generation_config));
    assert.equal(model.generation_config.max_output_tokens, expected);
  }
  assert.equal(decomposed.default_model, 'e\u0301');
});
