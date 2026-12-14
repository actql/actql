import assert from 'node:assert/strict';
import {providerBindingOriginals} from '../../scripts/fixtures/model-provider-binding-fixture.mjs';
import test from 'node:test';
import {generateKeyPairSync} from 'node:crypto';
import {mkdtemp, readFile, writeFile, rm} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {connectEmbeddedLocal} from './embedded-local.mjs';
import {canonical, cid, configuration} from
  '../../scripts/fixtures/installed-infer-fixture.mjs';

// Reissue the fixture's owned source policy, references and Catalog together.
// This is installation metadata, not a provider claiming a lower classification.
function withSourceClassification(original, classification) {
  const source = structuredClone(original);
  const policy = source.contract_registry.find(value => value.kind === 'data_policy');
  const {cid: previousPolicy, ...policyBody} = policy;
  assert.equal(cid(policyBody), previousPolicy);
  policy.body.classification = classification;
  policy.cid = cid({...policyBody, body: policy.body});
  const view = source.source_views[0];
  const {contract_cid: previousView, ...viewBody} = view;
  assert.equal(cid(viewBody), previousView);
  view.output.data_policy.cid = policy.cid;
  view.contract_cid = cid({...viewBody, output: view.output});
  const catalog = source.connector_catalogs[0];
  catalog.contracts = source.contract_registry.map(value => structuredClone(value))
    .sort((left, right) => left.cid < right.cid ? -1 : left.cid > right.cid ? 1 : 0);
  catalog.source_views = [structuredClone(view)];
  delete catalog.catalog_cid;
  catalog.catalog_cid = cid(catalog);
  for (const capability of source.connector_capabilities) {
    capability.source_contract_cid = view.contract_cid;
    capability.source_view_contract_cid = view.contract_cid;
    capability.capability_contract_cids.sort();
  }
  for (const snapshot of source.schema_snapshots) {
    snapshot.source_contract_cid = view.contract_cid;
    snapshot.source_view_contract_cid = view.contract_cid;
    snapshot.source_data_policy_cid = policy.cid;
    snapshot.data_classification = classification;
  }
  delete source.evidence_bundle_cid;
  source.evidence_bundle_cid = cid(source);
  return source;
}

// The installed-package comparison covers successful, cancelled, over-budget
// and recovered acquisitions. Keep the independent typed preparation check here.
test('acquired INFER rejects unclassified authored contributions before dispatch', async () => {
  const root = await mkdtemp(join(tmpdir(), 'actql-acquired-infer-'));
  let client;
  let calls = 0;
  let egressIssueKind;
  const observed = [];
  try {
    const base = JSON.parse(await readFile(new URL(
      '../../spec/local-check-environment.json', import.meta.url), 'utf8'));
    const source = withSourceClassification(JSON.parse(await readFile(new URL(
      './fixtures/query-amount-environment.json', import.meta.url), 'utf8')), 'public');
    source.host_policy_profile = base.host_policy_profile;
    delete source.evidence_bundle_cid;
    source.evidence_bundle_cid = cid(source);
    const database = join(root, 'records.duckdb');
    const {DuckDBInstance} = createRequire(new URL(
      '../connectors/duckdb/node/package.json', import.meta.url))(
      '@duckdb/node-api');
    const instance = await DuckDBInstance.create(database);
    const connection = await instance.connect();
    try {
      await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
      await connection.run('INSERT INTO records VALUES (1, 42)');
    } finally {
      connection.closeSync();
      instance.closeSync();
    }
    const accountConfiguration = canonical({
      version: 'actql-execution-account-config/0.1', account_id: 'infer-source',
      entries: [{entry_id: 'allow', outcome: 'allow', principal: {all: true},
        connection: {all: true}, resource: {all: true}, operation: {all: true},
        exclusions: []}],
    });
    const sourceProfilePath = join(root, 'source-profile.json');
    await writeFile(sourceProfilePath, canonical({
      version: 'actql-installed-duckdb-source/0.1', database,
      schema: 'main', table: 'records', sourceRef: 'connector://crm/main/r#v',
      acquisitionPlanning: {policy: 'priority',
        priority: ['nativeQuery', 'broadQuery']},
      checkEnvironmentWire: canonical(source),
      accountConfigurationWire: accountConfiguration,
    }));
    const {installation, taskCid} = configuration(base);
    const keys = generateKeyPairSync('ed25519');
    const keyMaterial = {privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'}),
      publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})};
    const checked = value => {
      assert.equal(value.$tag, 1);
      return value._0;
    };
    client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
      durability: 'durable', installation: {directory: join(root, 'host'),
        sourceProfilePath, modelInstallation: installation,
        authorization: {accountConfiguration,
          observe(name, detail) {
            observed.push({name, detail});
          },
          hostKey: {keyId: 'host', privateKey: keyMaterial.privateKey},
          reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer',
            principalId: userInfo().username,
            publicKey: keyMaterial.publicKey}]},
        llm: {transport: moon => {
          egressIssueKind = issue => moon.clientProgramInferEgressIssueKind(issue);
          return [{providerId: 'models/packed',
          bindingOriginals: providerBindingOriginals('models/packed', {selector: 'packed-risk-model'}),
          invoke() { throw new Error('UnpreparedModelCall'); },
          validatePrompt(actual, selector, wire) {
            return actual === taskCid && selector === 'packed-risk-model' &&
              JSON.parse(wire).format === 'packed-risk/0.1';
          },
          quantityCapacity: {
            limits: {tokens: 33n, costUnits: 0n, durationMs: 500n},
            perAttempt: {tokens: 33n, costUnits: 0n, durationMs: 500n}},
          observeEgress: () => ({_0: 'public', _1: 'fixture-region',
            _2: false, _3: false}),
          physicalPreflight: request => moon.clientProgramModelRequestPreflight(
            () => ({_0: true,
              _1: checked(moon.clientProgramModelPhysicalRequestPlan(
                request, 1000n, 33n, 0n, 500n, () => {
                  calls++;
                  assert.equal(moon.clientProgramModelRequestInput(request,
                    'text'), '"urgent"');
                  return moon.clientProgramModelResponse(request,
                    '{"reason":null,"risk":"high"}', 'packed-risk-model',
                    'acquired-request', 1n, 2n,
                    new Date().toISOString());
                }))}), () => true),
        }];
        }},
      }});
    const program = {version: 'actql/0.1', id: 'acquired-infer',
      stages: [{id: 'main',
        inputs: {source: {connector: 'crm/main', resource: 'r'}},
        steps: [{filter: 'id > 0'}, {select: ['id', 'amount']},
          {assert_rows: {unique_by: ['id']}},
          {derive: {text: {literal: 'urgent'}}},
          {infer: {contract: 'model-task:packed-risk.v1', key: 'id',
            input: {text: {field: 'text'}}}, as: 'captured'}],
        results: {captured: {from: 'captured',
          fields: ['id', 'outcome', 'value']}}}],
      results: {answer: {from: {stage: 'main', result: 'captured'}}}};
    await assert.rejects(client.start(program, {requestId: 'acquired-infer'}), error => {
      assert.equal(error.code, 'ClientProgramUnsupported');
      let cause = error;
      while (cause && cause.code !== 'MoonBitHostFailure') cause = cause.cause;
      const refused = observed.find(value => value.name === 'infer_preparation_rejected');
      const typed = cause?.cause ?? refused?.detail.cause;
      assert.ok(typed, 'the common owner must provide the typed refusal');
      assert.equal(egressIssueKind(typed), 'unknown_classification');
      return true;
    });
    assert.equal(calls, 0);
  } finally {
    await client?.close();
    await rm(root, {recursive: true, force: true});
  }
});
