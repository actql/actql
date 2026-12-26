import {boundConstructionActualFixture} from './fixtures/bound-construction-actual.fixture.mjs';
import {canonicalJson, contentCid} from '../../scripts/fixtures/configuration-wire.mjs';
import {installedScope} from '../../scripts/fixtures/host-capacity-policy-scope.mjs';
import {composeInstalledSourceEnvironment, readInstalledHostEnvironment}
  from './installed-funded-environment.mjs';
import {installedSourceConfigurationReader, completeInstalledSourceInitialization}
  from './installed-host-services.mjs';
import {captureSourceAliasConstruction} from './source-alias-construction.mjs';
import {sourceAliasPublication, sourceAliasPublicationOriginal} from './source-alias-publication.mjs';
import {prepareInstalledSourceCheckpointInventory} from './installed-source.mjs';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm, access} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {createRequire} from 'node:module';
import {writeFile} from 'node:fs/promises';
import {analyticFrameParameterCapacity, analyticFrameParameterSuccesses}
  from '../../scripts/fixtures/analytic-frame-parameter-source-input.mjs';
import {userInfo} from 'node:os';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';
import test, {after} from 'node:test';
import './request-memory-policy.test.mjs';
import {connect as connectRemote} from '../../packages/sdk/index.mjs';
import {snapshotHostCapacityPolicy, snapshotHostLookupExecutionPolicy,
  selectInstalledHostEnvironment} from './installed-host-policy.mjs';
import {composeInstalledCheckEnvironment} from './installed-check-environment.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

const baseWire = (await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8')).trimEnd();
const base = JSON.parse(baseWire), policy = base.host_policy_profile.capacity;
const canonical = value => Array.isArray(value) ? '[' + value.map(canonical).join(',') + ']'
  : value !== null && typeof value === 'object' ? '{' + Object.keys(value).sort()
    .map(key => JSON.stringify(key) + ':' + canonical(value[key])).join(',') + '}' : JSON.stringify(value);
const hash = value => 'sha256:' + createHash('sha256').update(value).digest('hex');
const expectedScope = (directory, selected) => hash(JSON.stringify({
  version: 'actql-local-owner-scope/0.1', root: directory, principalId: userInfo().username,
  ...(selected === undefined ? {} : {hostCapacityPolicyCid: hash(canonical({max_graph_construction_edges: 1000,
    max_graph_construction_input_rows: 1000, max_graph_construction_nodes: 1000, ...selected}))}),
}));
const scratch = new URL('../../_build/installed-host-policy/', import.meta.url).pathname;
await mkdir(scratch, {recursive: true});
const tls = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'key.pem', '-out', 'cert.pem', '-days', '1', '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=IP:127.0.0.1'], {cwd: tls, stdio: 'ignore'});
const key = await readFile(join(tls, 'key.pem')), cert = await readFile(join(tls, 'cert.pem'));
const originalCertificates = getCACertificates('default');
setDefaultCACertificates([...originalCertificates, cert.toString('utf8')]);
after(async () => {setDefaultCACertificates(originalCertificates); await rm(tls, {recursive: true, force: true});});

test('installed Result read settings cap the wire limit before narrowing to Int32', () => {
  const int32Max = 2147483647;
  for (const [requested, expected] of [
    [1024, 1024],
    [int32Max, int32Max],
    [int32Max + 1, int32Max],
    [Number.MAX_SAFE_INTEGER, int32Max],
  ]) {
    const {limits, payloadLimits} = moon.clientNodeResultReadSettings(requested, 1024, 64, 1048576, 4096);
    assert.equal(limits.maxWireBytes, expected, `wire limit for ${requested}`);
    assert.equal(payloadLimits.windowBytes, Math.min(expected, 4096));
  }
});

const invalidPolicies = () => [null, [], {}, {...policy, version: 'future'},
  {...policy, unknown_capacity: 1}, {...policy, max_effect_items: undefined},
  ...[0, -1, -0, 1.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1, new Number(1)]
    .map(value => ({...policy, max_effect_items: value})),
  {...policy, get max_effect_items() {throw new Error('private getter');}},
];
test('Host lookup selection validates finite ceilings without adapter policy substitution', () => {
  let reads = 0;
  const lookup = {version: 'actql-lookup-execution-policy/0.1', max_network_attempts_per_request: 3,
    max_request_bytes_per_attempt: 4096, max_total_request_bytes: 32768,
    max_total_response_bytes: 32768, max_total_decoded_response_bytes: 32768,
    get max_total_duration_ms() {reads++; return 30000;}};
  const snapshot = snapshotHostLookupExecutionPolicy(lookup);
  assert.equal(reads, 1);
  assert.ok(Object.isFrozen(snapshot));
  assert.equal(snapshotHostLookupExecutionPolicy(snapshot), snapshot);
  assert.equal(snapshotHostLookupExecutionPolicy(undefined), undefined);
  for (const invalid of [null, [], {}, {...snapshot, version: 'future'},
    {...snapshot, extra: 1}, {...snapshot, max_total_request_bytes: undefined},
    ...[0, -1, -0, 1.5, NaN, Infinity, Number.MAX_SAFE_INTEGER + 1]
      .map(max_total_response_bytes => ({...snapshot, max_total_response_bytes}))]) {
    assert.throws(() => snapshotHostLookupExecutionPolicy(invalid),
      {code: 'InvalidInstalledHostLookupExecutionPolicy'});
  }
  const selected = selectInstalledHostEnvironment(moon, baseWire, undefined, snapshot);
  assert.deepEqual(JSON.parse(selected).host_policy_profile.lookup_execution, snapshot);
  assert.deepEqual(JSON.parse(selected).host_policy_profile.capacity, policy);
  assert.equal(composeInstalledCheckEnvironment(moon, selected, selected, undefined), selected);
  assert.throws(() => composeInstalledCheckEnvironment(moon, baseWire, selected, undefined),
    {code: 'InstalledCheckEnvironmentConflict'});
});
test('Host capacity selection snapshots the complete registered contract once', () => {
  let reads = 0;
  const source = {...policy, get max_effect_items() {reads++; return 1234;}};
  const snapshot = snapshotHostCapacityPolicy(source);
  assert.deepEqual(snapshot, {...policy, max_effect_items: 1234});
  assert.equal(reads, 1);
  assert.ok(Object.isFrozen(snapshot));
  assert.equal(snapshotHostCapacityPolicy(snapshot), snapshot);
  for (const value of invalidPolicies()) assert.throws(() => snapshotHostCapacityPolicy(value),
    {code: 'InvalidInstalledHostCapacityPolicy'});
  const inherited = Object.create(policy);
  assert.throws(() => snapshotHostCapacityPolicy(inherited), {code: 'InvalidInstalledHostCapacityPolicy'});
  const explicit = {...policy, max_graph_construction_nodes: 23,
    max_analytic_input_wire_bytes: 1048576, max_analytic_output_wire_bytes: 1048576,
    max_analytic_partition_wire_bytes: 1048576, max_analytic_frame_memberships: 10000};
  const selected = selectInstalledHostEnvironment(moon, baseWire, explicit);
  assert.deepEqual(JSON.parse(selected).host_policy_profile.capacity, explicit);
  assert.equal(selectInstalledHostEnvironment(moon, baseWire, undefined), baseWire);
  assert.equal(composeInstalledCheckEnvironment(moon, selected, selected, undefined), selected);
  assert.throws(() => composeInstalledCheckEnvironment(moon, baseWire, selected, undefined),
    {code: 'InstalledCheckEnvironmentConflict'});
});



async function submit(client, submissionRef) {
  const run = await client.startSource('SELECT 1 AS n', {format: 'sql', submissionRef});
  assert.equal((await run.wait({signal: AbortSignal.timeout(10000)})).status, 'succeeded');
  assert.deepEqual(await run.result('main').all(), [{n: 1}]);
  return run;
}







// Actual initial Resource and the ordinary Source completion chain. These
// components never start the fixture's nonexistent Python or submit a Run.
async function completeTableSourceInitialization(f, source, beforeComplete) {
  const composed = composeInstalledSourceEnvironment(f.services, f.moon, f.baseEnvironmentWire,
    source.environmentOriginal ?? source.environmentWire);
  // This is the ordinary late Host policy projection: preserve the published
  // base identity during Source loading, then fund the exact final document.
  const body = {...composed.body, host_policy_profile:{...composed.body.host_policy_profile,
    capacity:{max_graph_construction_edges:1000, max_graph_construction_input_rows:1000,
      max_graph_construction_nodes:1000, ...composed.body.host_policy_profile.capacity}}};
  const wire = canonicalJson({...body, evidence_bundle_cid:contentCid(body)});
  const [numeric, graph] = await Promise.all([
    readFile(new URL('../../spec/contracts/actql-numeric-reduction.json', import.meta.url), 'utf8').then(JSON.parse),
    readFile(new URL('../../spec/dependencies/actql-graph-laws.json', import.meta.url), 'utf8').then(JSON.parse),
  ]);
  const original = readInstalledHostEnvironment(f.services, f.moon, wire,
    {textTime:Object.hasOwn(composed.body.host_policy_profile,'text_time_evaluation'), calendar:false,
      numericProfileCid:contentCid(numeric),graphLawCid:contentCid(graph)});
  assert.equal(original.wire, wire);
  const construct = captureSourceAliasConstruction(installedSourceConfigurationReader(f.services), f.moon);
  const publication = sourceAliasPublication(f.moon, original.admitted, source.queryAliases ?? [], [],
    {construct, installedSources:[source], updateTargets:[], storeTargets:[]});
  const publicationOriginal = sourceAliasPublicationOriginal(f.moon, original.admitted, publication);
  assert.ok(publicationOriginal);
  const inventory = prepareInstalledSourceCheckpointInventory(source, construct);
  assert.equal(inventory.sources.length, 129);
  beforeComplete?.();
  completeInstalledSourceInitialization(f.services, f.sourceInputOriginal,
    publicationOriginal.preparedEnvironment, original.wire, original);
  return {original, inventory};
}

function constructionBudgetRefusal(failure) {
  const pending = [failure], seen = new Set();
  while (pending.length && seen.size < 12) {
    const value = pending.shift();
    if (!value || typeof value !== 'object' || seen.has(value)) continue;
    seen.add(value);
    if (value.installedSourcePhase === 'ReserveInstalledSourceConstruction' &&
        value.installedSourceIssueTag === 7 &&
        (BigInt(value.installedSourceRetainedBytes) > 536870912n ||
          BigInt(value.installedSourceExecutionBytes) > 536870912n)) return true;
    pending.push(value.primaryFailure, value.cause);
  }
  return false;
}
