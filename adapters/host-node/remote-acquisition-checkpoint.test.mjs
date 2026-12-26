// Source authorization and Result delivery through a public HTTPS Host.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {generateKeyPairSync} from 'node:crypto';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {Readable} from 'node:stream';
import {EventEmitter} from 'node:events';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import test, {after} from 'node:test';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {connect, getSubmissionOutcome} from '../../packages/sdk/index.mjs';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {machineCid} from '../../scripts/actql-spec-family.mjs';
import {canonicalJson} from '../../scripts/fixtures/configuration-wire.mjs';

const repository = fileURLToPath(new URL('../../', import.meta.url));
const fixtureHostCapacityPolicy = Object.freeze(JSON.parse(await readFile(join(repository,
  'spec/local-check-environment.json'), 'utf8')).host_policy_profile.capacity);
const scratch = join(repository, '_build', 'remote-acquisition-checkpoint');
await mkdir(scratch, {recursive: true});
const tlsRoot = await mkdtemp(join(scratch, 'tls-'));
execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
  '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
  '-subj', '/CN=localhost',
  '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
{cwd: tlsRoot, stdio: 'ignore'});
const tlsKey = await readFile(join(tlsRoot, 'remote.key'));
const tlsCertificate = await readFile(join(tlsRoot, 'remote.crt'));
setDefaultCACertificates([...getCACertificates('default'),
  tlsCertificate.toString('utf8')]);
after(() => rm(tlsRoot, {recursive: true, force: true}));
const program = await readFile(join(repository,
  'adapters/connectors/duckdb/node/examples/program.json'), 'utf8');
const owner = userInfo().username;
const reviewerKeys = generateKeyPairSync('ed25519');
const hostKeys = generateKeyPairSync('ed25519');
const pem = key => key.export({type: key.type === 'private' ? 'pkcs8'
  : 'spki', format: 'pem'});
const {DuckDBInstance} = createRequire(join(repository,
  'adapters/connectors/duckdb/node/package.json'))('@duckdb/node-api');

// This checked environment is an independent test fixture, not extracted
// from another test's MoonBit source at runtime.
const sourceEnvironment = JSON.parse(await readFile(join(repository,
  'adapters/host-node/fixtures/query-amount-environment.json'), 'utf8'));
test('acquisition fixture retains its independently pinned identity', () => {
  const {evidence_bundle_cid: expected, ...body} = sourceEnvironment;
  assert.equal(machineCid(body), expected);
  assert.equal(expected,
    'sha256:b02d666b47279c7b0e76ed467f8b0e708dd3887878ba515264018876c5f44009');
});

const accountConfiguration = (outcome, operation, accountId) =>
  canonicalJson({version: 'actql-execution-account-config/0.1',
    account_id: accountId, entries: [{entry_id: `${accountId}-entry`,
      outcome, principal: {all: true}, connection: {all: true},
      resource: {all: true}, operation: {any_of: [operation]},
      exclusions: []}]});

const hostAccountConfiguration = outcome => {
  const body = JSON.parse(accountConfiguration(outcome, 'write', 'host-account'));
  body.entries.push({entry_id: 'host-observation', outcome: 'allow',
    principal: {any_of: [owner]}, connection: {any_of: ['actql-remote-host']},
    resource: {any_of: ['result/b', 'result/c', 'run']},
    operation: {any_of: ['read']}, exclusions: []});
  return canonicalJson(body);
};

async function installedSource(root, readOutcome) {
  // Keep the generic checking fixture unchanged; this publication extends
  // the installed Host's selected base policy.
  const base = JSON.parse(await readFile(join(repository,
    'spec/local-check-environment.json'), 'utf8'));
  const environment = {...sourceEnvironment, host_policy_profile: base.host_policy_profile};
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = machineCid(environment);
  const database = join(root, 'records.duckdb');
  const instance = await DuckDBInstance.create(database);
  const connection = await instance.connect();
  try {
    await connection.run('CREATE TABLE records(id DOUBLE, amount DOUBLE)');
    await connection.run('INSERT INTO records VALUES (3,30),(1,NULL),' +
      '(2,20),(3,30)');
  } finally {
    connection.closeSync();
    instance.closeSync();
  }
  const path = join(root, 'source-profile.json');
  const write = (outcome, target = {}) => writeFile(path, JSON.stringify({
    acquisitionPlanning: {policy: 'priority', priority: ['nativeQuery', 'broadQuery']},
    version: 'actql-installed-duckdb-source/0.1',
    database, schema: 'main', table: 'records', ...target,
    sourceRef: 'connector://crm/main/r#v',
    checkEnvironmentWire: canonicalText(environment),
    accountConfigurationWire: accountConfiguration(outcome, 'read',
      'source-account'),
  }));
  await write(readOutcome);
  return {path, write};
}

const tokens = new Map([['owner-token', owner],
  ['reviewer-token', 'reviewer-principal'],
  ['reader-token', 'reader-principal']]);


// On a timeout, `describe` records what the Host had reached, so a slow or
// stuck resume can be told apart.
async function waitFor(check, describe) {
  for (let attempt = 0; attempt < 400; attempt++) {
    const value = await check();
    if (value) return value;
    await new Promise(resolve => setTimeout(resolve, 50));
  }
  const detail = describe === undefined ? undefined : await describe();
  throw Object.assign(new Error(detail === undefined ? 'Timeout'
    : `Timeout ${JSON.stringify(detail)}`), {detail});
}




// A Result read records its delivery attempt only after the response ends.
// With that end held, the Host's close must wait for the read, refuse a new
// request, and complete once the read has recorded its attempt.
