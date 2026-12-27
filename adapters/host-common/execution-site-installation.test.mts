import assert from 'node:assert/strict';
import test from 'node:test';
import {
  beginExecutionSiteTeardown,
  createInProcessExecutionSite,
  executionSitePlacements,
  executionSiteStatus,
  installExecutionSites,
  prepareExecutionSitePolicy,
  revokeExecutionSite,
} from './execution-sites.mjs';
import {createExecutionSiteControlFixture} from './execution-site-control.fixture.mjs';

type Control = ReturnType<typeof createExecutionSiteControlFixture>;
type Configuration = Parameters<Control['create']>[0];
type SiteHandle = ReturnType<Control['create']>;
type CleanupHandle = {status(): {pending: boolean}; retry(): {pending: boolean}};
type SiteFailure = Error & {cause: Error & {code?: string}; code?: string; cleanupHandle: CleanupHandle;
  cleanupFailure?: unknown; cleanupPending?: boolean};
const site = (key: string) => createInProcessExecutionSite({key, generation: 1, runtimeRevision: 'site-installation-test/1'});
const contribution = (key: string) => Object.freeze({managedSelectionKey: key});
const controlFixture = () => {
  const original = createExecutionSiteControlFixture();
  const created: SiteHandle[] = [], teardown: SiteHandle[] = [];
  let createFault: ((configuration: Configuration) => unknown) | undefined,
    teardownFault: ((handle: SiteHandle) => unknown) | undefined;
  const control = Object.freeze({...original,
    create(configuration: Configuration) {
      const failure = createFault?.(configuration);
      if (failure !== undefined) throw failure;
      const handle = original.create(configuration);
      created.push(handle);
      return handle;
    },
    beginTeardown(handle: SiteHandle) {
      teardown.push(handle);
      const failure = teardownFault?.(handle);
      if (failure !== undefined) throw failure;
      return original.beginTeardown(handle);
    },
  });
  return {control, original, created, teardown,
    failCreate(value: typeof createFault) { createFault = value; },
    failTeardown(value: typeof teardownFault) { teardownFault = value; }};
};

test('a later foreign binding rejects before creating an earlier unbound Site', () => {
  const fresh = site('fresh-before-foreign'), existing = site('foreign-existing');
  const original = controlFixture(), incoming = controlFixture();
  const oldItem = contribution('original');
  const oldInstallation = installExecutionSites(prepareExecutionSitePolicy({sites: [existing]}), [oldItem], original.control);
  assert.throws(() => installExecutionSites(prepareExecutionSitePolicy({sites: [fresh, existing]}),
    [contribution('incoming')], incoming.control), {code: 'ForeignExecutionSiteControl'});
  assert.equal(incoming.created.length, 0);
  assert.equal(executionSiteStatus(existing).accepting, true);
  assert.deepEqual(executionSitePlacements(oldInstallation, oldItem), [existing]);
  assert.equal(original.teardown.length, 0);
  const independent = controlFixture();
  installExecutionSites(prepareExecutionSitePolicy({sites: [fresh]}), [contribution('independent')], independent.control);
  assert.equal(independent.created.length, 1);
});

test('mid-create failure retains the new original handle and pending cleanup but does not tear down existing bindings', () => {
  const old = site('old-normal'), fresh = site('new-pending'), failed = site('create-failed');
  const tracked = controlFixture(), oldItem = contribution('old');
  const oldInstallation = installExecutionSites(prepareExecutionSitePolicy({sites: [old]}), [oldItem], tracked.control);
  const primary = Object.freeze(Object.assign(new Error('IndependentCreateFailure'), {code: 'IndependentCreateFailure'}));
  let cleanup: ReturnType<Control['retainCleanup']>;
  tracked.failCreate(configuration => {
    if (configuration.key !== 'create-failed') return;
    cleanup = tracked.original.retainCleanup(tracked.created[1]);
    return primary;
  });
  let failure: SiteFailure;
  assert.throws(() => installExecutionSites(prepareExecutionSitePolicy({sites: [old, fresh, failed]}),
    [contribution('new')], tracked.control), error => { failure = error as SiteFailure; return true; });
  assert.equal(failure!.cause, primary);
  assert.equal(failure!.code, primary.code);
  assert.equal(tracked.created.length, 2);
  assert.equal(executionSiteStatus(old).accepting, true);
  assert.deepEqual(executionSitePlacements(oldInstallation, oldItem), [old]);
  assert.equal(tracked.teardown.includes(tracked.created[0]), false);
  assert.equal(executionSiteStatus(fresh).accepting, false);
  assert.equal(executionSiteStatus(fresh).cleanupResponsibilities, 1);
  assert.equal(executionSiteStatus(fresh).teardownComplete, false);
  assert.equal(failure!.cleanupHandle.status().pending, true);
  assert.equal(failure!.cleanupHandle.retry().pending, true);
  assert.equal(tracked.original.releaseCleanup(cleanup!), true);
  assert.equal(failure!.cleanupHandle.retry().pending, false);
  assert.equal(executionSiteStatus(fresh).teardownComplete, true);
  // No WeakMap deletion/rebind pretending to undo the original handle.
  const foreign = controlFixture();
  assert.throws(() => installExecutionSites(prepareExecutionSitePolicy({sites: [fresh]}),
    [contribution('foreign')], foreign.control), {code: 'ForeignExecutionSiteControl'});
  assert.equal(foreign.created.length, 0);
  assert.equal(tracked.created.length, 2);
});

test('failed teardown keeps every new handle available to the same cleanup retry', () => {
  const values = [site('new-a'), site('new-b'), site('fails-c')], tracked = controlFixture();
  const primary = Object.freeze(new Error('Original creation failure'));
  const teardownFailure = Object.freeze(new Error('Original teardown failure'));
  tracked.failCreate(configuration => configuration.key === 'fails-c' ? primary : undefined);
  tracked.failTeardown(handle => handle.key === 'new-a' ? teardownFailure : undefined);
  let failure: SiteFailure;
  assert.throws(() => installExecutionSites(prepareExecutionSitePolicy({sites: values}),
    [contribution('one')], tracked.control), error => { failure = error as SiteFailure; return true; });
  assert.equal(failure!.cause, primary);
  assert.equal(failure!.cleanupFailure, teardownFailure);
  assert.equal(tracked.created.length, 2);
  assert.ok(tracked.teardown.includes(tracked.created[1]), 'later created Site still receives teardown');
  assert.equal(failure!.cleanupHandle.status().pending, true);
  assert.throws(() => failure!.cleanupHandle.retry(), error => error === teardownFailure);
  tracked.failTeardown(undefined);
  assert.equal(failure!.cleanupHandle.retry().pending, false);
  assert.ok(values.slice(0, 2).every(value => executionSiteStatus(value).teardownComplete));
  assert.equal(tracked.created.length, 2);
});

test('successful repeated installation reuses the original normal binding and immutable placement', () => {
  const values = [site('success-a'), site('success-b')], tracked = controlFixture();
  const item = contribution('two'), fallback = contribution('fallback');
  const policy = prepareExecutionSitePolicy({sites: values,
    placements: new Map([['two', values]]), maxPlacements: 3});
  const first = installExecutionSites(policy, [item, fallback], tracked.control);
  const again = installExecutionSites(policy, [item], tracked.control);
  assert.equal(tracked.created.length, 2);
  assert.equal(tracked.teardown.length, 0);
  assert.deepEqual(executionSitePlacements(first, item), values);
  assert.deepEqual(executionSitePlacements(first, fallback), [values[0]]);
  assert.ok(Object.isFrozen(executionSitePlacements(again, item)));
  assert.ok(values.every(value => executionSiteStatus(value).accepting));
});

test('a teardown requested before installation still reaches the original created control', () => {
  const value = site('already-stopping'), tracked = controlFixture();
  beginExecutionSiteTeardown(value);
  installExecutionSites(prepareExecutionSitePolicy({sites: [value]}), [contribution('one')], tracked.control);
  assert.equal(tracked.created.length, 1);
  assert.equal(executionSiteStatus(value).accepting, false);
  assert.equal(executionSiteStatus(value).teardownComplete, true);
});

test('a null create result tears down earlier handles without inventing a binding for the failed Site', () => {
  const values = [site('null-before'), site('null-result')], tracked = controlFixture();
  const control = Object.freeze({...tracked.control,
    create: (configuration: Configuration) => configuration.key === 'null-result' ? null : tracked.control.create(configuration),
  });
  let failure: SiteFailure;
  assert.throws(() => installExecutionSites(prepareExecutionSitePolicy({sites: values}),
    [contribution('one')], control), error => { failure = error as SiteFailure; return true; });
  assert.equal(failure!.code, 'InvalidExecutionSite');
  assert.equal(failure!.cause.code, 'InvalidExecutionSite');
  assert.equal(failure!.cleanupPending, false);
  assert.equal(failure!.cleanupHandle.status().pending, false);
  assert.equal(tracked.created.length, 1);
  assert.equal(executionSiteStatus(values[0]).teardownComplete, true);
  const other = controlFixture();
  installExecutionSites(prepareExecutionSitePolicy({sites: [values[1]]}), [contribution('other')], other.control);
  assert.equal(other.created.length, 1);
});

test('pending revocation failure retains the created handle and retries the same revocation', () => {
  const value = site('revocation-failure'), tracked = controlFixture();
  revokeExecutionSite(value);
  const primary = Object.freeze(new Error('Revocation failed'));
  let reject = true, calls = 0;
  const control = Object.freeze({...tracked.control, revoke(handle: SiteHandle) {
    calls++;
    if (reject) throw primary;
    return tracked.original.revoke(handle);
  }});
  let failure: SiteFailure;
  assert.throws(() => installExecutionSites(prepareExecutionSitePolicy({sites: [value]}),
    [contribution('one')], control), error => { failure = error as SiteFailure; return true; });
  assert.equal(failure!.cause, primary);
  assert.equal(failure!.cleanupFailure, primary);
  assert.equal(failure!.cleanupPending, true);
  assert.equal(tracked.created.length, 1);
  reject = false;
  assert.equal(failure!.cleanupHandle.retry().pending, false);
  assert.equal(executionSiteStatus(value).revoked, true);
  assert.equal(calls, 3);
  assert.equal(tracked.created.length, 1);
});

test('failure before any handle is returned preserves the original error unchanged', () => {
  const tracked = controlFixture(), primary = Object.freeze(new Error('First create failed'));
  tracked.failCreate(() => primary);
  assert.throws(() => installExecutionSites(prepareExecutionSitePolicy({sites: [site('first-failure')]}),
    [contribution('one')], tracked.control), error => error === primary);
  assert.equal(tracked.created.length, 0);
  assert.equal(tracked.teardown.length, 0);
});
