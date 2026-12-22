import assert from 'node:assert/strict';
import {generateKeyPairSync, sign} from 'node:crypto';
import {registerHooks} from 'node:module';
import test from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {installedSalesforceValues, accountConfiguration, recordEntry, effectProgram}
  from './installed-salesforce-provider.fixture.mjs';

const ports = {
  target: ['effect-target-read-continuation', 'effectTargetReadContinuation'],
  commit: ['client-checkpoints', 'openInstalledEffectCheckpointAuthorization'],
  compute: ['entry', 'runCapturedEffectComputation'],
} as const;
type Boundary = keyof typeof ports;
type Owner = {close(): unknown; cleanup?(): unknown; cleanupPending?(): boolean};
type PendingClose = Error & {
  cause?: unknown;
  code?: unknown;
  close?: unknown;
  errors?: readonly unknown[];
  cleanupPending?: boolean;
  cleanupErrors?: readonly unknown[];
  failures?: readonly unknown[];
  cleanup?: unknown;
  error?: unknown;
  primaryFailure?: unknown;
  cleanupHandle?: {status(): {pending: readonly string[]}; retry(): Promise<unknown>};
};

function hasOriginalFailure(error: unknown, original: Error, seen = new Set<unknown>()): boolean {
  if (error === original) return true;
  if (error === null || typeof error !== 'object' || seen.has(error)) return false;
  seen.add(error);
  const data = error as PendingClose;
  // The Host projects native failures to a bounded code for a pending drain.
  if (data.code === 'EIO') return true;
  return [data.cause, data.primaryFailure, data.close, data.cleanup, data.error, ...(data.cleanupErrors ?? []),
    ...(data.failures ?? []), ...(data.errors ?? [])].some(value => hasOriginalFailure(value, original, seen));
}

function closeFailure(selected: Boundary) {
  const original = Object.assign(new Error(`Refused original ${selected} owner return`), {code: 'EIO'});
  const owners: {boundary: Boundary; closes: number; cleanups: number; released: boolean}[] = [];
  let armed = true;
  let refusals = 0;

  function retain(boundary: Boundary, owner: Owner) {
    const calls = {boundary, closes: 0, cleanups: 0, released: false};
    owners.push(calls);
    let closeEntered = false;
    const refuse = () => {
      if (!armed || boundary !== selected) return;
      refusals++;
      throw original;
    };
    const closeOriginal = async () => {
      assert.equal(closeEntered, false, 'the same original close must not be entered twice');
      closeEntered = true;
      calls.closes++;
      return owner.close();
    };
    return {...owner, async close() {
      refuse();
      const closed = await closeOriginal();
      calls.released = boundary !== 'compute' && closed !== false && owner.cleanupPending?.() !== true;
      return closed;
    }, async cleanup() {
      refuse();
      // The fault can refuse before the real Compute close has begun.
      // Complete that same close before asking its original cleanup to finish.
      if (!closeEntered) await closeOriginal();
      calls.cleanups++;
      const cleaned = await owner.cleanup?.();
      calls.released = cleaned !== false && owner.cleanupPending?.() !== true;
      return cleaned;
    }, cleanupPending() { return !calls.released; }};
  }

  return {
    original, owners, retain,
    allowReturn() { armed = false; },
    get refusals() { return refusals; },
  };
}

let fault: ReturnType<typeof closeFailure> | undefined;
let observeCapture: (() => void) | undefined;
const ownerHooks = globalThis as typeof globalThis & Record<symbol, unknown>;

// Wrap only the owner handed to the installed Host. Each port calls its real
// implementation first. The installed Site, authorization, dispatch and
// journal all run through the regular public HTTPS Host.
const hostUrl = new URL('../../../host-node/embedded-local.mjs', import.meta.url).href;
const fixtureUrl = new URL('./installed-salesforce-effect.fixture.mjs', import.meta.url).href;
const keyName = 'actql.test.salesforce-effect-authorization-custody';
const dispatchKey = Symbol.for(keyName);
ownerHooks[dispatchKey] = {
  retain: (boundary: Boundary, owner: Owner) => fault?.retain(boundary, owner) ?? owner,
  captured: () => observeCapture?.(),
};
const replacements = new Map(Object.entries(ports).map(([boundary, [module, name]]) => {
  const url = new URL(`../../../host-node/${module}.mjs`, import.meta.url).href;
  const source = `import { ${name} as original } from ${JSON.stringify(url)};
    export * from ${JSON.stringify(url)};
    export async function ${name}(...args) {
      const owner = await original(...args);
      return globalThis[Symbol.for(${JSON.stringify(keyName)})].retain(${JSON.stringify(boundary)}, owner);
    }`;
  return [url, 'data:text/javascript,' + encodeURIComponent(source)] as const;
}));
const siteUrl = new URL('../../../host-node/installed-effect-site.mjs', import.meta.url).href;
const captureObserver = 'data:text/javascript,' + encodeURIComponent(`
  import {createInstalledEffectSite as original} from ${JSON.stringify(siteUrl)};
  export function createInstalledEffectSite(options) {
    return original({...options, prepareCaptured(facts) {
      globalThis[Symbol.for(${JSON.stringify(keyName)})].captured();
      return options.prepareCaptured(facts);
    }});
  }
`);
const hook = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const replacement = context.parentURL === hostUrl ? replacements.get(resolved.url)
    : context.parentURL === fixtureUrl && resolved.url === siteUrl ? captureObserver : undefined;
  return replacement === undefined ? resolved : {url: replacement, shortCircuit: true};
}});
let openSalesforceValuesHost: typeof import('./installed-salesforce-effect.fixture.mjs').openSalesforceValuesHost;
try {
  ({openSalesforceValuesHost} = await import('./installed-salesforce-effect.fixture.mjs'));
} finally {
  hook.deregister();
}
test.after(() => { delete ownerHooks[dispatchKey]; });

async function until<T>(read: () => Promise<T | undefined>, message: string): Promise<T> {
  const deadline = performance.now() + 15_000;
  do {
    const value = await read();
    if (value !== undefined) return value;
    await delay(25);
  } while (performance.now() < deadline);
  throw new Error(message);
}

for (const boundary of ['target', 'commit', 'compute'] as const) {
  test(`the HTTPS Host keeps the original ${boundary} owner through failed cleanup and cold Effect recovery`,
    {timeout: 40_000}, async t => {
      const installed = await installedSalesforceValues(t, {
        writes: [{resource: 'Test_Record__c', kind: 'update', fields: ['Name']}],
      });
      const delegatedEntries = ['read', 'effect'].map(operation => recordEntry(installed.org.orgId, operation, 'delegate'));
      const {entries} = JSON.parse(installed.profile.accountConfigurationWire) as
        {entries: Parameters<typeof accountConfiguration>[0]};
      for (const delegated of delegatedEntries) {
        assert.equal(entries.filter(entry => entry.entry_id === delegated.entry_id).length, 1);
      }
      const account = accountConfiguration(entries.map(entry =>
        delegatedEntries.find(delegated => delegated.entry_id === entry.entry_id) ?? entry));
      const selected = await installed.load();
      const {target, mappingRef} = selected.mappings[0]!;
      selected.close();
      const ids = ['a00000000000001', 'a00000000000002'];
      const originalText = 'e\u0301\r\nline\rreturn\n' + JSON.stringify({nested: 'e\u0301'});
      const expected = ids.map(id => ({id, original: originalText}));
      const program = effectProgram({save: {update: {target, mapping: mappingRef,
        from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}}, expected,
      {id: {type: 'string', nullable: false}, original: {type: 'string', nullable: false}});
      const keys = {host: generateKeyPairSync('ed25519'), reviewer: generateKeyPairSync('ed25519')};
      const signer = {keyId: 'reviewer', reviewerId: 'reviewer',
        sign: (bytes: Uint8Array) => sign(null, bytes, keys.reviewer.privateKey)};
      const injection = closeFailure(boundary);
      fault = injection;
      let recoveries = 0;
      let captures = 0;
      observeCapture = () => { captures++; };
      t.after(() => {
        injection.allowReturn();
        fault = undefined;
        observeCapture = undefined;
      });

      const diagnostics: {event: string; code?: string}[] = [];
      async function open() {
        const installation = {
          root: installed.root, profile: {...installed.profile, accountConfigurationWire: account},
          load: () => installed.load({accountConfigurationWire: account}),
          // This test registers close below so a refused close also retries its retained cleanup.
          onClose() {},
        };
        const options = {https: true, leaseMs: 60_000, checkpointTtlMs: 60_000,
          afterRecoveredPreparation() { recoveries++; },
          observe(event: string, value: unknown) { diagnostics.push({event, code: (value as {code?: string})?.code}); }};
        const host = await openSalesforceValuesHost(installation, keys, options);
        let failure: PendingClose | undefined;
        const close = async () => {
          try { await host.close(); }
          catch (error) { failure = error as PendingClose; throw error; }
        };
        installed.onClose(async () => {
          injection.allowReturn();
          try { await close(); }
          catch (error) { if (failure?.cleanupHandle) await failure.cleanupHandle.retry(); else throw error; }
        });
        return {client: host.client, close};
      }

      const writes = () => installed.org.seen.filter(request => request.method === 'PATCH' || request.method === 'POST');
      let host = await open();
      const beforeRead = installed.org.seen.length;
      let run = await host.client.start(program, {submissionRef: host.client.newSubmission({nonce: 'effect-owner-return'})});
      const ref = run.ref;
      const signerForRun = {...signer, authorityScopeCid: ref.authorityScopeCid};
      const issuedCheckpoint = (kind: 'read_access' | 'effect_set') =>
        until(async () => (await host.client.checkpoints()).items.find(item => item.kind === kind),
          `Run did not expose its ${kind} checkpoint`).catch(error => {
          t.diagnostic(JSON.stringify(diagnostics));
          throw error;
        });
      const closePhase = async (blocked: boolean) => {
        const io = installed.org.seen.length;
        if (!blocked) {
          await host.close();
        } else {
          let failure: PendingClose | undefined;
          await assert.rejects(host.close(), error => {
            failure = error as PendingClose;
            assert.equal(failure.cleanupPending, true);
            assert.ok(hasOriginalFailure(error, injection.original), 'the exact injected failure remains reachable');
            assert.ok(failure.cleanupHandle?.status().pending.length);
            return true;
          });
          const handle = failure!.cleanupHandle!;
          const refused = injection.owners.filter(owner => owner.boundary === boundary && !owner.released);
          assert.equal(refused.length, 1, 'the original owner remains pending');
          assert.equal(refused[0].closes, 0, 'the failure occurs before the real close');
          assert.ok(injection.refusals > 0);
          await assert.rejects(run.status(), {code: 'ClientClosed'});
          await assert.rejects(host.client.checkpoints(), {code: 'ClientClosed'});
          assert.equal(installed.org.seen.length, io, 'a closing Host cannot make provider requests');
          await assert.rejects(handle.retry(), error => hasOriginalFailure(error, injection.original));
          const completed = injection.owners.filter(owner => owner.released)
            .map(owner => [owner, owner.closes, owner.cleanups] as const);
          injection.allowReturn();
          await handle.retry();
          assert.deepEqual(handle.status().pending, []);
          assert.equal(refused[0].released, true);
          assert.equal(refused[0].closes, 1);
          const settled = injection.owners.map(owner => [owner, owner.closes, owner.cleanups] as const);
          await handle.retry();
          for (const [owner, closes, cleanups] of [...completed, ...settled]) {
            assert.equal(owner.closes, closes, 'retry does not close an already returned owner');
            assert.equal(owner.cleanups, cleanups, 'retry does not reclaim an already returned owner');
          }
        }
        assert.equal(installed.org.seen.length, io, 'cleanup cannot reacquire or send provider requests');
      };

      const read = await issuedCheckpoint('read_access');
      assert.equal(installed.org.seen.length, beforeRead);
      const waiting = await run.status();
      assert.equal(waiting.status, 'waiting_checkpoint');
      await closePhase(boundary === 'target');
      host = await open();
      run = await host.client.attach(ref);
      assert.deepEqual(run.ref, ref);
      assert.equal((await host.client.resolveCheckpoints([{checkpoint: read, decision: 'approved'}],
        {signer: signerForRun})).results[0].status, 'committed');

      const commit = await issuedCheckpoint('effect_set');
      assert.deepEqual(run.ref, ref);
      assert.equal((await run.status()).run_id, waiting.run_id);
      assert.equal(writes().length, 0);
      await closePhase(boundary !== 'target');
      host = await open();
      run = await host.client.attach(ref);
      assert.deepEqual(run.ref, ref);
      assert.equal((await host.client.resolveCheckpoints([{checkpoint: commit, decision: 'approved'}],
        {signer: signerForRun})).results[0].status, 'committed');
      assert.equal((await run.wait({signal: AbortSignal.timeout(10_000)})).status, 'succeeded');
      assert.deepEqual(await run.result('answer').all(), expected);
      assert.deepEqual(writes().map(request => request.path!.split('/').at(-1)), ids);
      assert.equal(injection.owners.filter(owner => owner.boundary === 'compute').length, 1);
      assert.equal(captures, 1, 'approval resumes the one captured computation');
      assert.equal(recoveries, 1);
      await closePhase(false);

      const calls = installed.org.seen.length;
      host = await open();
      run = await host.client.attach(ref);
      assert.deepEqual(run.ref, ref);
      const reopened = await run.status();
      assert.equal(reopened.status, 'succeeded');
      assert.equal(reopened.run_id, waiting.run_id);
      assert.deepEqual(await run.result('answer').all(), expected);
      await closePhase(false);
      assert.equal(installed.org.seen.length, calls, 'cold reopen cannot reacquire or send again');
      assert.equal(recoveries, 1);
      assert.equal(captures, 1);
      assert.equal(writes().length, 2);
    });
}
