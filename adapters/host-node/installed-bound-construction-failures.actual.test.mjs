import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import {boundConstructionActualFixture} from './fixtures/bound-construction-actual.fixture.mjs';
import {installedConnectors} from '../connectors-builtin/installations.generated.mjs';
import {createInstalledConnectorTable} from './installed-connectors.mjs';

function causedBy(error, code) {
  const pending = [error], seen = new Set();
  while (pending.length) {
    const value = pending.shift();
    if (value?.code === code) return true;
    if (!value || typeof value !== 'object' || seen.has(value)) continue;
    seen.add(value); pending.push(value.cause, value.primaryFailure);
  }
  return false;
}

// A trusted erroneous installer is the fault supplier. Its checker/identity
// and the generic loader, original parent, constructor, finish and cleanup
// remain real; no runtime value or original adapter is fabricated.
function faultySalesforceSource(load) {
  const original = installedConnectors.find(entry => entry.registration === 'salesforce');
  return createInstalledConnectorTable([{...original, source: {...original.source,
    async load() {return {...await original.source.load(), load};}}}]);
}

async function rowSiteOptions(selection) {
  const data = JSON.parse(await readFile(selection.value.siteProfilePath, 'utf8'));
  return {
    profile: {...data, resourceOrigin: data.apiOrigin},
    accountConfiguration: selection.value.accountConfigurationWire,
    connection: 'salesforce:original-connection',
    ca: await readFile(data.caPath),
    admitsApprovalTarget: () => false,
    runAcquisitionLimits: {maxBindings: 1, maxSecretBytes: 4096},
    resolveSecret() { assert.fail('Site construction must not resolve a provider token'); },
  };
}

test('bound Site construction captures mutable provider data before its first asynchronous boundary', async t => {
  const f = await boundConstructionActualFixture(t);
  const selection = await f.profile();
  const supplied = await rowSiteOptions(selection);
  const primary = Object.assign(new Error('OriginalSiteOpened'), {code: 'OriginalSiteOpened'});
  const connectorTable = faultySalesforceSource(async (_profile, {construction}) => {
    const opening = construction.openRowSite(supplied);
    assert.equal(Object.isFrozen(supplied.profile), false);
    supplied.profile.credentialPrivateKeyPath = `${f.root}/must-not-read-this-key`;
    supplied.profile.journalRoot = `${f.root}/must-not-open-this-journal`;
    await opening;
    if (process.platform === 'linux') {
      assert.ok(f.openJournalDescriptors(selection.journalPath).length > 0);
      assert.deepEqual(f.openJournalDescriptors(`${supplied.profile.journalRoot}/credential-journal.sqlite3`), []);
    }
    throw primary;
  });
  await assert.rejects(f.load(selection, {connectorTable}), error => causedBy(error, primary.code));
  if (process.platform === 'linux') assert.deepEqual(f.openJournalDescriptors(selection.journalPath), []);
  assert.equal(f.secretReads(), 0);
  await f.close();
  assert.equal(f.retire(), true);
});

for (const variant of ['accessor', 'proxy']) {
  test(`bound Site profile rejects ${variant} without invoking provider code or opening a journal`, async t => {
    const f = await boundConstructionActualFixture(t);
    const selection = await f.profile();
    const supplied = await rowSiteOptions(selection);
    let calls = 0;
    function observe() { calls++; throw new Error('ProviderProfileMustNotBeObserved'); }
    const profile = variant === 'proxy' ? new Proxy(supplied.profile, {
      ownKeys: observe, getOwnPropertyDescriptor: observe, get: observe,
    }) : Object.defineProperty(supplied.profile, 'credentialPrivateKeyPath', {enumerable: true, get: observe});
    const connectorTable = faultySalesforceSource((_profile, {construction}) =>
      construction.openRowSite({...supplied, profile}));
    await assert.rejects(f.load(selection, {connectorTable}), error => causedBy(error, 'InvalidInstalledSourceConstruction'));
    assert.equal(calls, 0);
    assert.equal(f.sources.length, 0);
    if (process.platform === 'linux') assert.deepEqual(f.openJournalDescriptors(selection.journalPath), []);
    assert.equal(f.secretReads(), 0);
    await f.close();
    assert.equal(f.retire(), true);
  });
}

test('another scope cannot publish a live sibling adapter or close its physical Site', async t => {
  const f = await boundConstructionActualFixture(t);
  const first = await f.profile();
  const sibling = await f.load(first);
  const second = await f.profile();
  let calls = 0;
  const connectorTable = faultySalesforceSource(async () => {calls++; return sibling;});
  await assert.rejects(f.load(second, {connectorTable}), error =>
    causedBy(error, 'InstalledSourceConstructorUnavailable'));
  assert.equal(calls, 1);
  assert.equal(f.sources.length, 1);
  assert.equal(f.sources[0], sibling);
  if (process.platform === 'linux') {
    assert.ok(f.openJournalDescriptors(first.journalPath).length > 0,
      'rejecting a foreign adapter must not dispose the unrelated original owner');
  }
  assert.equal(f.retire(), false, 'live original sibling still prevents parent retirement');
  await f.close();
});

test('real initial Resource refuses oversized native demand before the domain projection', async t => {
  const {checked} = await import('../host-common/runtime-result.mjs');
  const f = await boundConstructionActualFixture(t);
  const selected = await f.profile();
  let quotes = 0, projections = 0;
  const connectorTable = faultySalesforceSource(async (_profile, {construction, moon}) => {
    construction.prepareNativeDeclaration(Object.freeze({
      capacity() {
        quotes++;
        // A real native quote for a trusted hypothetical large producer.
        // No huge allocation, fake opaque value or parent quota override.
        return checked(moon.clientProgramInstalledSourceConstructionCapacity(
          0n, 0n, 1024n * 1024n * 1024n, 0n, 0n, 0n));
      },
      project() {projections++; assert.fail('An unfunded projection must not execute');},
    }));
  });
  await assert.rejects(f.load(selected, {connectorTable}), error => causedBy(error, 'MoonBitHostFailure'));
  assert.equal(quotes, 1);
  assert.equal(projections, 0);
  assert.equal(f.sources.length, 0);
  assert.equal(f.secretReads(), 0);
  if (process.platform === 'linux') assert.deepEqual(f.openJournalDescriptors(selected.journalPath), []);
  await f.close();
});

test('an accidentally asynchronous native producer keeps the real parent pending until its original settles', async t => {
  const {checked} = await import('../host-common/runtime-result.mjs');
  const f = await boundConstructionActualFixture(t);
  const selected = await f.profile();
  let settle, calls = 0;
  const pending = new Promise(resolve => {settle = resolve;});
  // This is the erroneous provider callback, not a replacement cleanup ACK.
  const connectorTable = faultySalesforceSource(async (_profile, {construction, moon}) => {
    construction.prepareNativeDeclaration(Object.freeze({
      capacity() {return checked(moon.clientProgramInstalledSourceConstructionCapacity(1n, 1n, 1n, 1n, 1n, 1n));},
      project() {calls++; return pending;},
    }));
  });
  try {
    await assert.rejects(f.load(selected, {connectorTable}), error =>
      causedBy(error, 'InstalledSourceConstructorNotSynchronous'));
    assert.equal(calls, 1);
    assert.equal(f.retire(), false, 'returned error is not a completed original producer');
    assert.equal(f.retire(), false, 'repeat observation does not replace producer settlement');
  } finally {
    settle(undefined);
    await pending;
    await Promise.resolve();
  }
  assert.equal(f.sources.length, 0);
  assert.equal(calls, 1, 'retirement never repeats domain construction');
  assert.equal(f.retire(), true);
  await f.close();
});

test('a faulty installer returning a sibling still cleans its own registered adapter only', async t => {
  const {loadInstalledSalesforceSource} = await import('../connectors/salesforce/host/installed-salesforce-source.mjs');
  const f = await boundConstructionActualFixture(t);
  const first = await f.profile();
  const sibling = await f.load(first);
  const second = await f.profile();
  let constructed;
  const connectorTable = faultySalesforceSource(async (profile, options) => {
    constructed = await loadInstalledSalesforceSource(profile, options);
    assert.notEqual(constructed, sibling);
    if (process.platform === 'linux') {
      assert.ok(f.openJournalDescriptors(second.journalPath).length > 0,
        'the failing installer really acquired its own physical Site');
    }
    return sibling;
  });
  await assert.rejects(f.load(second, {connectorTable}), error =>
    causedBy(error, 'InstalledSourceConstructorUnavailable'));
  assert.ok(constructed);
  assert.equal(f.sources.length, 1);
  if (process.platform === 'linux') {
    assert.deepEqual(f.openJournalDescriptors(second.journalPath), [],
      'the registered original, not the foreign return value, must be cleaned');
    assert.ok(f.openJournalDescriptors(first.journalPath).length > 0,
      'the unrelated sibling remains physically live');
  }
  assert.equal(f.retire(), false);
  await f.close();
});

test('real journal cleanup refusal keeps its original carrier and parent pending until the allowed retry', async t => {
  const {join} = await import('node:path');
  const {generateKeyPairSync} = await import('node:crypto');
  const {openSqliteCredentialJournal} = await import('../site-node/sqlite-credential-journal.mjs');
  const {retainInstalledHostInitializationFailure} = await import('./installed-host-cleanup.mjs');
  const {loadInstalledSalesforceSource} = await import('../connectors/salesforce/host/installed-salesforce-source.mjs');
  const f = await boundConstructionActualFixture(t);
  const selected = await f.profile();
  const directory = join(f.root, 'partially-acquired-journal');
  const path = join(directory, 'credential-journal.sqlite3');
  const authority = generateKeyPairSync('ed25519');
  const primary = new Error('OriginalDomainFailureAfterJournalAcquisition');
  const closeFault = new Error('ExplicitExternalJournalCloseUnavailable');
  let available = false, closeAttempts = 0, physicalCloses = 0, constructions = 0;
  let originalFailure, observedFailure;
  const connectorTable = faultySalesforceSource(async (profile, options) => {
    constructions++;
    await loadInstalledSalesforceSource(profile, options);
    const journal = openSqliteCredentialJournal(directory, {
      credentialAuthorities: new Map([['authority', new Map([['key', authority.publicKey]])]]),
    });
    // Only this external-IO supplier fails. The real cleanup owner captures
    // the actual journal and retries its same unfinished stage. No status,
    // retirement, Resource or primary-error projection is replaced.
    originalFailure = await retainInstalledHostInitializationFailure(primary, {journal,
      closeJournal() {
        closeAttempts++;
        if (!available) throw closeFault;
        assert.equal(journal.close(), true);
        physicalCloses++;
      }});
    throw originalFailure;
  });
  try {
    await assert.rejects(f.load(selected, {connectorTable}), error => {
      observedFailure = error;
      return error.primaryFailure === primary;
    });
    assert.equal(constructions, 1);
    assert.equal(originalFailure.cleanupHandle.status().pending, true);
    assert.equal(observedFailure.cleanupHandle.status().pending, true);
    assert.equal(physicalCloses, 0);
    assert.ok(closeAttempts > 0);
    assert.equal(f.retire(), false);
    if (process.platform === 'linux') {
      assert.ok(f.openJournalDescriptors(path).length > 0);
      assert.ok(f.openJournalDescriptors(selected.journalPath).length > 0,
        'registered adapter waits behind its own unfinished child cleanup');
    }
  } finally {
    available = true;
    if (observedFailure) assert.equal((await observedFailure.cleanupHandle.retry()).pending, false);
    else if (originalFailure) await originalFailure.cleanupHandle.retry();
  }
  assert.equal(originalFailure.cleanupHandle.status().pending, false);
  assert.equal(physicalCloses, 1);
  const attemptsAfterCompletion = closeAttempts;
  assert.equal((await observedFailure.cleanupHandle.retry()).pending, false);
  assert.equal(closeAttempts, attemptsAfterCompletion, 'completed physical stage is not reissued');
  assert.equal(constructions, 1);
  assert.equal(observedFailure.primaryFailure, primary);
  if (process.platform === 'linux') {
    assert.deepEqual(f.openJournalDescriptors(path), []);
    assert.deepEqual(f.openJournalDescriptors(selected.journalPath), []);
  }
  assert.equal(f.retire(), false, 'the original Account construction still owns its parent');
  await f.close();
  assert.equal(f.retire(), true);
});

test('an unregistered projection cannot replace the actual registered adapter', async t => {
  const {loadInstalledSalesforceSource} = await import('../connectors/salesforce/host/installed-salesforce-source.mjs');
  const f = await boundConstructionActualFixture(t);
  const selected = await f.profile();
  let original, projection;
  const connectorTable = faultySalesforceSource(async (profile, options) => {
    original = await loadInstalledSalesforceSource(profile, options);
    // Intentional author mistake: project the adapter into another object.
    // Its functions remain real, but copying shape must not copy registration.
    projection = Object.freeze({...original});
    return projection;
  });
  await assert.rejects(f.load(selected, {connectorTable}), error =>
    causedBy(error, 'InstalledSourceConstructorUnavailable'));
  assert.notEqual(original, projection);
  assert.equal(f.sources.length, 0);
  if (process.platform === 'linux') assert.deepEqual(f.openJournalDescriptors(selected.journalPath), []);
  assert.equal(f.retire(), false, 'the original Account construction still owns its parent');
  await f.close();
  assert.equal(f.retire(), true);
});

function faultySalesforceEffect(load) {
  const original = installedConnectors.find(entry => entry.registration === 'salesforce');
  return createInstalledConnectorTable([{...original, effect: {...original.effect,
    async load() {return {...await original.effect.load(), load};}}}]);
}

for (const fault of ['copied', 'foreign', 'substituted-close']) {
  test(`Salesforce Effect refuses a ${fault} alias and cleans only its own actual Site`, async t => {
    const {retainInstalledRowEffectAdapter} = await import('./installed-row-effect.mjs');
    const original = installedConnectors.find(entry => entry.registration === 'salesforce');
    const module = await original.effect.load();
    const f = await boundConstructionActualFixture(t);
    const first = await f.salesforceProfile('effect');
    let siblingOriginal;
    const capture = faultySalesforceEffect(async (...args) => {
      siblingOriginal = await module.load(...args);
      return siblingOriginal;
    });
    const sibling = await f.load(first, {connectorTable: capture});
    const selected = await f.salesforceProfile('effect');
    let ownDescriptors, calls = 0, substitutedCloses = 0;
    const connectorTable = faultySalesforceEffect(async (...args) => {
      calls++;
      const actual = await module.load(...args);
      ownDescriptors = f.openJournalDescriptors(selected.journalPath);
      if (fault === 'foreign') return siblingOriginal;
      if (fault === 'copied') return Object.freeze({...actual});
      return retainInstalledRowEffectAdapter(actual, Object.freeze({...actual,
        close() {substitutedCloses++; throw new Error('SubstitutedCloseMustNotOwnCleanup');}}));
    });
    await assert.rejects(f.load(selected, {connectorTable}), error =>
      causedBy(error, 'InstalledSourceConstructorUnavailable'));
    assert.equal(calls, 1);
    assert.equal(substitutedCloses, 0, 'cleanup must use the retained raw owner, not the rejected alias');
    assert.equal(f.sources.length, 1);
    assert.equal(f.sources[0], sibling);
    if (process.platform === 'linux') {
      assert.ok(ownDescriptors.length > 0, 'fault occurs after actual acquisition');
      assert.deepEqual(f.openJournalDescriptors(selected.journalPath), []);
      assert.ok(f.openJournalDescriptors(first.journalPath).length > 0);
    }
    assert.equal(f.secretReads(), 0);
    assert.equal(f.retire(), false);
    await f.close();
    assert.equal(f.retire(), true);
  });
}

test('specialized Salesforce Site physical cleanup refusal keeps its real parent pending until retry', async t => {
  const {openSqliteCredentialJournal} = await import('../site-node/sqlite-credential-journal.mjs');
  const original = installedConnectors.find(entry => entry.registration === 'salesforce');
  const module = await original.effect.load();
  const f = await boundConstructionActualFixture(t);
  const first = await f.profile();
  const sibling = await f.load(first);
  const selected = await f.salesforceProfile('effect');
  let available = false, attempts = 0, physicalCloses = 0, failure, originalAuthorization;
  const connectorTable = faultySalesforceEffect(async (profile, options) => {
    const real = options.construction;
    const construction = Object.freeze({...real, openSpecializedSite(input) {
      return real.openSpecializedSite({...input,
        async authorizationConstructor(...args) {
          originalAuthorization = await input.authorizationConstructor(...args);
          return originalAuthorization;
        }, siteOptions: {...input.siteOptions,
        openCredentialJournal(root, options) {
          const journal = openSqliteCredentialJournal(root, options);
          return Object.freeze({...journal, close() {
            attempts++;
            if (!available) throw new Error('ExplicitSpecializedJournalCloseUnavailable');
            const result = journal.close();
            if (result === true) physicalCloses++;
            return result;
          }});
        }}});
    }});
    return module.load(profile, {...options, construction});
  });
  // This is after the real specialized Site returns, not a fabricated
  // exception inside its otherwise synchronous constructor tail.
  const fault = f.failCurrentAfterJournal(selected);
  let cleanupHandle;
  try {
    await assert.rejects(f.load(selected, {connectorTable}), error => {
      failure = error;
      return error.primaryFailure === fault.failure;
    });
    assert.equal(fault.calls, 1);
    assert.equal(failure.cleanupHandle.status().pending, true);
    cleanupHandle = failure.cleanupHandle;
    assert.equal(f.retire(), false);
    assert.equal(physicalCloses, 0);
    assert.doesNotThrow(() => originalAuthorization.assertConfigurationCurrent(),
      'real authorization stays live while original physical custody is pending');
    assert.equal(f.sources[0], sibling);
    if (process.platform === 'linux') {
      assert.ok(f.openJournalDescriptors(selected.journalPath).length > 0);
      assert.ok(f.openJournalDescriptors(first.journalPath).length > 0);
    }
  } finally {
    available = true;
    if (cleanupHandle !== undefined) assert.equal((await cleanupHandle.retry()).pending, false);
  }
  assert.equal(physicalCloses, 1);
  assert.throws(() => originalAuthorization.assertConfigurationCurrent(),
    {code: 'AuthorizationDecisionScopeClosed'});
  const completedAttempts = attempts;
  assert.equal((await failure.cleanupHandle.retry()).pending, false);
  assert.equal(attempts, completedAttempts);
  if (process.platform === 'linux') {
    assert.deepEqual(f.openJournalDescriptors(selected.journalPath), []);
    assert.ok(f.openJournalDescriptors(first.journalPath).length > 0);
  }
  assert.equal(f.retire(), false, 'live sibling still owns the parent');
  await f.close();
  assert.equal(f.retire(), true);
});

test('failed native workspace stays on its original parent while completed workspace returns', async t => {
  const {checked} = await import('../host-common/runtime-result.mjs');
  const {installedSourceConfigurationReader} = await import('./installed-host-services.mjs');
  for (const failed of [false, true]) {
    const f = await boundConstructionActualFixture(t);
    const reader = installedSourceConfigurationReader(f.services);
    const limits = f.moon.clientLocalPreparationResourceLimits(f.moon.clientLocalResourcePolicyOriginal());
    const quantity = checked(f.moon.clientProgramInstalledSourceConstructionCapacity(
      1n, 0n, 0n, 0n, 0n, limits[5] / 2n));
    const primary = new Error('OriginalNativeProjectionFailed');
    let entered = 0;
    const first = () => reader.prepareNativeInput(Object.freeze({capacity: () => quantity,
      project() {entered++; if (failed) throw primary; return Object.freeze({});}}));
    if (failed) assert.throws(first, error => error === primary);
    else assert.deepEqual(first(), {});
    const next = () => reader.prepareNativeInput(Object.freeze({capacity: () => quantity,
      project() {entered++; return Object.freeze({});}}));
    if (failed) assert.throws(next, error => error.code === 'MoonBitHostFailure' && error.cause !== undefined);
    else assert.deepEqual(next(), {});
    assert.equal(entered, failed ? 1 : 2, 'only admitted constructors may enter');
    await f.close(); assert.equal(f.pending(), false); assert.equal(f.retire(), true);
  }
});
