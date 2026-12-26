import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {checked} from '../adapters/host-common/runtime-result.mjs';
import {fixtureWire} from './fixtures/declared-source-environment.mjs';
import {admitFixtureEnvironment, host} from './fixtures/source-program.fixture.mjs';

const {body, connector_manifest_entry: connector} = JSON.parse(
  readFileSync(new URL('../portability/corpus/collection-mapping.json', import.meta.url), 'utf8'));
const {evidence_bundle_cid: ignored, ...base} = JSON.parse(
  readFileSync(new URL('../spec/local-check-environment.json', import.meta.url), 'utf8'));

function prepare(operation: string, {target = body.target_ref, mapping = body.mapping_ref,
  selector, mappings = [body]}: {target?: string; mapping?: string; selector?: object; mappings?: object[]} = {}) {
  const environment = admitFixtureEnvironment(fixtureWire({
    ...base, connector_manifest: {version: 'actql-connectors/0.1', connectors: [connector]},
    connector_catalogs: [{schema: 'actql.connector_catalog/0.1', connector_id: connector.connector_id,
      connector_version: connector.connector_version, commands: [], source_views: [], contracts: [],
      catalog_cid: 'sha256:8be12324e4cf4af221321b9aa59d750a69f4c3a43ecf4001214c2df80ddb389d'}],
    mapping_contracts: mappings,
  }));
  const program = {version: 'actql/0.1', id: 'collection-create', stages: [{id: 'produce', inputs: {},
    steps: [{values: {schema: {text: {type: 'string', nullable: false}},
      rows: [{text: 'literal e\u0301\r\n'}]}, as: 'values'}],
    results: {rows: {from: 'values', fields: ['text']}},
    effects: {append: {[operation]: {target, mapping, selector, from: {result: 'rows'}}}}}],
  results: {answer: {from: {stage: 'produce', result: 'rows'}}}};
  return checked(host.clientValuesHostPrepareEffect(
    JSON.stringify(program), 'json', environment, undefined, undefined));
}

test('a checked collection permits create without row addressing and rejects a different binding', () => {
  assert.ok(prepare('create'));
  const refused = {code: 'MoonBitHostFailure'};
  for (const kind of ['update', 'upsert', 'delete']) assert.throws(() => prepare(kind), refused);
  assert.throws(() => prepare('create', {selector: {id: 'invented-row'}}), refused);
  assert.throws(() => prepare('create', {target: 'connector://fixture/other'}), refused);
  assert.throws(() => prepare('create', {mappings: []}), refused);
  assert.throws(() => prepare('create', {mappings: [
    {...body, resource_identity_cid: 'sha256:' + '0'.repeat(64)},
  ]}), refused);
});
