import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {readFile, writeFile} from 'node:fs/promises';
import {registerHooks} from 'node:module';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as delay} from 'node:timers/promises';
import {createNodeInProcessClientHost} from '../in-process-client.mjs';
import {installNodeClientSubmission} from '../client-submission.mjs';
import {canonicalJson} from '../local-account-config.mjs';
import {submittedReferenceId} from './submitted-request-id.mjs';
import type {Execution} from '../../../packages/sdk/index.mjs';

const [directory] = process.argv.slice(2);
assert(directory);
const principal = userInfo().username;
const enteredPreparing = Promise.withResolvers<void>(), resumePreparing = Promise.withResolvers<void>();
let holdPreparation = true, otherPrincipal = false, transactions = 0, computes = 0;
let ingress: ReturnType<typeof createNodeInProcessClientHost> | undefined;
const interpositions = {
  './in-process-client.mjs': {
    createNodeInProcessClientHost(options: Parameters<typeof createNodeInProcessClientHost>[0],
        start?: Parameters<typeof createNodeInProcessClientHost>[1],
        readInstalled?: Parameters<typeof createNodeInProcessClientHost>[2]) {
      ingress = createNodeInProcessClientHost({...options,
        authenticate: () => otherPrincipal ? principal + '-different' : options.authenticate(),
      }, start, readInstalled);
      return ingress;
    },
  },
  './client-submission.mjs': {
    installNodeClientSubmission(options: Parameters<typeof installNodeClientSubmission>[0]) {
      const original = options.submit;
      return installNodeClientSubmission({...options, async submit(...args: Parameters<typeof original>) {
        if (holdPreparation) {
          enteredPreparing.resolve();
          await resumePreparing.promise;
        }
        return original(...args);
      }});
    },
  },
};
const installed = new URL('../embedded-local.mjs', import.meta.url);
type Connect = typeof import('../embedded-local.mjs')['connectEmbeddedLocal'];
const bindingKey = Symbol.for('actql.test.installed-owner-cancellation');
const globals = globalThis as typeof globalThis & {[key: symbol]: typeof interpositions | undefined};
globals[bindingKey] = interpositions;
const loader = registerHooks({resolve(specifier, context, next) {
  if (context.parentURL !== installed.href || !Object.hasOwn(interpositions, specifier)) {
    return next(specifier, context);
  }
  const selected = interpositions[specifier as keyof typeof interpositions];
  const target = new URL(specifier, installed).href;
  const binding = 'globalThis[Symbol.for("actql.test.installed-owner-cancellation")]';
  const body = ['export * from ' + JSON.stringify(target) + ';',
    ...Object.keys(selected).map(name => `export const ${name} = ${binding}[${JSON.stringify(specifier)}].${name};`)].join('\n');
  return {url: 'data:text/javascript,' + encodeURIComponent(body), shortCircuit: true};
}});
const {connectEmbeddedLocal}: {connectEmbeddedLocal: Connect} = await import(installed.href).finally(() => {
  loader.deregister();
  delete globals[bindingKey];
});
const exec = DatabaseSync.prototype.exec;
DatabaseSync.prototype.exec = function (sql) {
  if (/^BEGIN(?:\s|$)/u.test(sql)) transactions++;
  return exec.call(this, sql);
};

const siteKey = 'configured-local-site';
const subject = {principal: {any_of: [principal]}, connection: {any_of: [siteKey]}, exclusions: []};
const config = canonicalJson({version: 'actql-execution-account-config/0.1',
  account_id: 'configured-local', entries: [
    {...subject, entry_id: 'execute', outcome: 'allow',
      resource: {any_of: ['source-free-values']}, operation: {any_of: ['write']}},
    {...subject, entry_id: 'read-output', outcome: 'allow',
      resource: {any_of: ['result/answer']}, operation: {any_of: ['read']}},
    {...subject, entry_id: 'run', outcome: 'allow',
      resource: {any_of: ['run']}, operation: {any_of: ['read']}},
  ]});
const accountConfig = join(directory, 'account.json');
await writeFile(accountConfig, config, {mode: 0o600});
const program = JSON.parse(await readFile(new URL('../../../packages/sdk/fixtures/values.json', import.meta.url), 'utf8'));
function observe(name: string) {
  if (name === 'computed') computes++;
}
async function waitForPhysicalStop(run: Execution) {
  const expires = AbortSignal.timeout(15000);
  for (;;) {
    const state = await run.status();
    if (state.control?.physical_stop === 'confirmed') return state;
    await delay(10, undefined, {signal: expires});
  }
}
async function cancelBeforeRunAndCheckOwnership() {
  const root = join(directory, 'host');
  const client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory: root, authorization: {accountConfig, siteKey, observe}}});
  const database = new DatabaseSync(join(root, 'state/client.sqlite3'), {readOnly: true});
  const runs = () => database.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'client_runs'").get()?.count;
  try {
    const submissionRef = client.newSubmission({nonce: 'owner-cancel-before-run'});
    const requestId = submittedReferenceId(submissionRef);
    const pending = client.start(program, {submissionRef});
    void pending.catch(() => {});
    await Promise.race([enteredPreparing.promise, pending.then(() => assert.fail('Run admitted before the pause'))]);
    // The real Preparing transaction has returned. Pause only the call that
    // would admit the Run, leaving the same Journal's cancellation API live.
    assert.equal(runs(), 0);
    assert.equal(database.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'client_submitted_intents'").get()?.count, 1);
    const beforePreRun = transactions;
    assert.deepEqual(await client.cancelRequest(requestId), {kind: 'accepted', requestId});
    assert(transactions > beforePreRun, 'request cancellation uses a real Preparing transaction');
    assert.deepEqual(await client.cancelRequest(requestId), {kind: 'already_requested', requestId});
    holdPreparation = false;
    resumePreparing.resolve();
    await assert.rejects(pending, {code: 'SubmissionUnknown'});
    assert.deepEqual(await client.cancelRequest(requestId), {kind: 'already_requested', requestId});
    assert.equal(runs(), 0);
    assert.equal(computes, 0);

    const run = await client.start(program);
    const state = await waitForPhysicalStop(run);
    assert.equal(state.status, 'succeeded');
    assert.ok(state.control);
    assert.equal(runs(), 1);
    assert.ok(ingress);
    const installedPort = ingress;
    const cancelId = 'owner-cancel', expectedRevision = state.control.revision;
    const connection = {mode: 'local', owner: 'local', durability: 'durable', consentRefs: [], runners: []};
    async function refuse(ref: typeof run.ref) {
      const target = {connection, ref, cancelId, expectedRevision};
      await assert.rejects(installedPort.perform('cancel', {...target,
        attemptRef: {operation: 'cancel', attemptId: 'foreign-cancel-attempt'}}), {code: 'ClientConnectionDenied'});
      await assert.rejects(installedPort.perform('lookup-cancellation', target), {code: 'ClientConnectionDenied'});
    }
    const beforeRefusals = transactions;
    otherPrincipal = true;
    await refuse(run.ref);
    otherPrincipal = false;
    await refuse({...run.ref, authorityScopeCid: 'sha256:' + 'f'.repeat(64)});
    assert.equal(transactions - beforeRefusals, 0);
    // The live Account grants run:read and source-free-values:write.
    // The owner can still invoke cancellation and retrieve its receipt.
    const beforeOwner = transactions;
    const receipt = await run.cancel({cancelId, expectedRevision});
    assert.equal(receipt.kind, 'already_satisfied');
    assert.equal(receipt.cancellation.kind, 'already_terminal');
    assert(transactions > beforeOwner);
    assert.deepEqual(await run.lookupCancellation(receipt.cancellation.cancelRef),
      {kind: 'found', cancellation: receipt.cancellation});
  } finally {
    otherPrincipal = false;
    resumePreparing.resolve();
    database.close();
    await client.close();
  }
}

async function stopRunningRun() {
  const entered = Promise.withResolvers<void>(), release = Promise.withResolvers<void>();
  const keys = generateKeyPairSync('ed25519');
  const root = join(directory, 'signed-host');
  const client = await connectEmbeddedLocal({mode: 'local', owner: 'local', installation: {
    directory: root, authorization: {accountConfiguration: config, siteKey, observe,
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: principal,
        publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
      hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
      async faultInjection(name: string) {
        if (name === 'physical_start_reserved') {
          entered.resolve();
          await release.promise;
        }
      },
    },
  }});
  const database = new DatabaseSync(join(root, 'state/client.sqlite3'), {readOnly: true});
  try {
    const before = computes;
    const run = await client.start(program);
    await entered.promise;
    const state = await run.status();
    assert.equal(state.status, 'running');
    assert.equal(state.control?.physical_stop, 'unknown');
    assert.equal(database.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'client_runs' " +
      "AND json_extract(CAST(body AS TEXT), '$.physical_start_claimed') = 1").get()?.count, 1);
    const accepted = await run.cancel({cancelId: 'owner-cancel-running', expectedRevision: state.control.revision});
    assert.equal(accepted.kind, 'accepted');
    release.resolve();
    const stopped = await waitForPhysicalStop(run);
    assert.equal(stopped.status, 'cancelled');
    assert.equal(stopped.control?.cancellation_requested, true);
    assert.equal(stopped.result_available, false);
    assert.equal(computes, before);
    assert.deepEqual(await run.lookupCancellation(accepted.cancellation.cancelRef),
      {kind: 'found', cancellation: accepted.cancellation});
  } finally {
    release.resolve();
    database.close();
    await client.close();
  }
}

try {
  await cancelBeforeRunAndCheckOwnership();
  await stopRunningRun();
  console.log('Local owner cancelled before Run admission and stopped a running Run. Foreign principal and Scope started zero transactions.');
} finally {
  DatabaseSync.prototype.exec = exec;
}
