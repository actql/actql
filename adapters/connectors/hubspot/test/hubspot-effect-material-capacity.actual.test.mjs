import assert from 'node:assert/strict';
import test from 'node:test';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {boundConstructionActualFixture} from '../../../host-node/fixtures/bound-construction-actual.fixture.mjs';
import {installedSourceConfigurationReader} from '../../../host-node/installed-host-services.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {runtimeField} from '../../../host-common/compiler-binding.generated.mjs';
import * as provider from '../../../../_build/js/release/build/connectors/hubspot/host_node/host_node.js';

// Actual unchanged policy/Ledger and provider constructors. No public Run,
// real provider, credential, caller budget replacement or successful mock.
const input = () => {
  const value = {results: Array.from({length: 245}, (_, i) => ({name: `field_${i}`,
    type: 'string', fieldType: 'text', calculated: false, modificationMetadata: {readOnlyValue: false}})), ignored: ''};
  value.ignored = 'x'.repeat(361489 - Buffer.byteLength(JSON.stringify(value)));
  const body = Buffer.from(JSON.stringify(value)); assert.equal(body.length, 361489);
  return body;
};
const quote = moon => {
  const value = moon.clientProgramHubSpotObjectConstructionCapacity(
    361489, 481988, 9, 524288, 65536, 32, 256, 6003, 256, 6003, 65536, 8000, 32);
  assert(value !== null && typeof value === 'object');
  return value;
};

test('actual HubSpot Source projection releases completed native workspace before the next original reservation', async t => {
  const f = await boundConstructionActualFixture(t);
  const reader = installedSourceConfigurationReader(f.services), quantity = quote(f.moon);
  const pair = f.moon.clientProgramSerializationCapacityBytes(quantity), retained = runtimeField(pair, 0), peak = runtimeField(pair, 1);
  let completed = 0, body;
  const output = reader.prepareNativeInput(Object.freeze({capacity: () => quantity, project() {
    body = input();
    const catalog = checked(provider.hubspotProjectProperties(body, 'companies', 524288, 65536, 32, 256, 6003));
    const names = provider.hubspotPropertyCatalogNames(catalog);
    const wire = checked(provider.hubspotObjectSchemaWire(catalog, names, 256, 6003, 65536, 8000, 32));
    assert.equal(names.length, 245); assert.equal(Object.keys(JSON.parse(wire)).length, 246);
    completed++;
    return Object.freeze({body, catalog, names, wire, view: Object.freeze({resource: 'companies', schema_wire: wire})});
  }}));
  assert.equal(completed, 1); assert.strictEqual(output.body, body);
  const path = join(f.root, 'next.txt'); await writeFile(path, 'next');
  assert.equal(await reader.readText(path, {maxBytes: 4}), 'next');
  const pressure = 'x'.repeat(4 * 1024 * 1024);
  for (let index = 0; index < 6; index++) {
    const next = join(f.root, 'after-projection-' + index);
    await writeFile(next, pressure);
    assert.equal(await reader.readText(next, {maxBytes: pressure.length}), pressure);
  }
  assert.equal(output.names.length, 245); assert.equal(f.secretReads(), 0);
  await f.close(); assert.equal(f.pending(), false); assert.equal(f.retire(), true);
});

test('actual HubSpot Source still refuses an overlapping native peak before entering its constructor', async t => {
  const f = await boundConstructionActualFixture(t);
  const reader = installedSourceConfigurationReader(f.services), text = 'x'.repeat(4 * 1024 * 1024);
  for (let i = 0; i < 6; i++) {
    const path = join(f.root, `prefix-${i}.txt`); await writeFile(path, text);
    assert.equal((await reader.readText(path, {maxBytes: text.length})).length, text.length);
  }
  let entered = 0;
  assert.throws(() => reader.prepareNativeInput(Object.freeze({capacity: () => quote(f.moon),
    project() {entered++; assert.fail('An unadmitted original constructor must not start');}})), {code: 'MoonBitHostFailure'});
  assert.equal(entered, 0);
  assert.equal(f.secretReads(), 0);
  await f.close(); assert.equal(f.pending(), false); assert.equal(f.retire(), true);
});

// The same constructor that failed at the real Effect boundary, preceded by
// distinct retained configuration originals. No whole-install budget override.
test('completed configuration JSON retains its actual tree before the next real HubSpot constructor', async t => {
  const f = await boundConstructionActualFixture(t);
  const reader = installedSourceConfigurationReader(f.services), payload = 'A'.repeat(482480);
  const originals = [];
  for (let index = 0; index < 6; index++) {
    const path = join(f.root, `metadata-${index}.json`);
    const wire = JSON.stringify({payload, unicode: 'é😀', ordinal: index});
    await writeFile(path, wire);
    const value = await reader.readJson(path, {maxBytes: Buffer.byteLength(wire)});
    assert.equal(value.payload, payload); assert.equal(value.unicode, 'é😀'); assert.equal(value.ordinal, index);
    originals.push(value);
  }
  const quantity = quote(f.moon); let entered = 0;
  const output = reader.prepareNativeInput(Object.freeze({capacity: () => quantity, project() {
    entered++;
    const body = input();
    const catalog = checked(provider.hubspotProjectProperties(body, 'companies', 524288, 65536, 32, 256, 6003));
    const names = provider.hubspotPropertyCatalogNames(catalog);
    const wire = checked(provider.hubspotObjectSchemaWire(catalog, names, 256, 6003, 65536, 8000, 32));
    return Object.freeze({body, catalog, names, wire, view: Object.freeze({resource: 'companies', schema_wire: wire})});
  }}));
  assert.equal(entered, 1); assert.equal(output.names.length, 245);
  assert.equal(Object.keys(JSON.parse(output.wire)).length, 246);
  assert.equal(originals.length, 6); assert.equal(originals[0].payload, payload);
  assert.equal(f.secretReads(), 0);
  await f.close(); assert.equal(f.pending(), false); assert.equal(f.retire(), true);
});
