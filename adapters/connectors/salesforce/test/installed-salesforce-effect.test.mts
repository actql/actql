import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {DatabaseSync} from 'node:sqlite';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test, {type TestContext} from 'node:test';
import './effect-target-read-inventory.test.mjs';
import '../../../host-node/installed-row-json.test.mjs';
import {accountConfiguration, effectHost, effectProgram, installedEffect,
  moon, recordEntry, salesforceMoon} from './installed-salesforce-effect.fixture.mjs';
import {closeFailingJournal} from './salesforce-effect-site.fixture.mjs';
import type {createLocalAuthorizationGate} from '../../../host-node/local-account-config.mjs';
import {checkInstalledSalesforceEffectProfile} from
  '../host/installed-salesforce-effect.mjs';

type Installation = Awaited<ReturnType<typeof installedEffect>>;
type InputOptions = Parameters<typeof installedEffect>[1];
type Host = Awaited<ReturnType<typeof effectHost>>;
type Org = Installation['org'];
type Mappings = Host['installed']['mappings'];
type Captured = Extract<Host['outcomes'][number]['stage'], {continuationWire: string}>;
type RunReply = Awaited<ReturnType<Host['run']>>;
type Started = Extract<RunReply['started'], {value: unknown}>;
type ResumeReply = Awaited<ReturnType<Host['resume']>>;
type RecoveryOwner = Parameters<NonNullable<NonNullable<Parameters<Host['resume']>[3]>['retainRecoveryOwner']>>[0] &
  {cleanup(): Promise<boolean>};
type Gate = Awaited<ReturnType<typeof createLocalAuthorizationGate>>;
type Decisions = Parameters<Captured['apply']['bindDispatch']>[0]['decisions'];
type ResumeObservation = {result?: {status: string}; error?: ErrorCode};
type ErrorCode = Error & {code?: string};
type RunError = ErrorCode & {accepted: RunReply['accepted']};
type RunObservation = {started?: RunReply['started'] & {value?: Started['value']};
  error?: RunError; accepted?: RunReply['accepted']};
type Preview = {effects: [{changes: {before: unknown; after: {state: string; value: {
  Due_Date__c: string; Amount__c: unknown; Choices__c: unknown}}}[]}]};
type InitializationFailure = ErrorCode & {primaryFailure?: ErrorCode; cleanupPending: boolean;
  cleanupHandle: {status(): {pending: boolean}}; cleanupErrors: readonly {owner: string; error: ErrorCode}[]};

const writesOf = (org: Org) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const recordReads = (org: Org) => org.seen.filter(item => item.method === 'GET' &&
  /\/sobjects\/[A-Za-z_]+\/[^/]+$/u.test(item.path!) &&
  !item.path!.endsWith('/describe'));
const ids = ['a00000000000001', 'a00000000000002'];

// The real installation parent retains the original refusal and its cleanup
// owner. A generic Host failure alone cannot satisfy a provider refusal.
const initializedFailure = (code: string) => (observed: unknown) => {
  const error = observed as InitializationFailure;
  assert.equal(error.code, 'InstalledHostInitializationFailed');
  assert.equal(error.primaryFailure?.code, code);
  assert.strictEqual(error.cause, error.primaryFailure);
  assert.equal(error.cleanupPending, false);
  assert.equal(error.cleanupHandle.status().pending, false);
  assert.deepEqual(error.cleanupErrors, []);
  return true;
};
const update = {resource: 'Test_Record__c', kind: 'update', fields: ['Name']};

// A Program of one update Effect per installed Mapping, over `rows`.
function updateProgram(mappings: Mappings, rows = ids.map(id => ({id}))) {
  return effectProgram(Object.fromEntries(mappings.map((mapping, index) =>
    [index === 0 ? 'save' : `save_${index}`, {update: {
      target: mapping.target, mapping: mapping.mappingRef,
      from: {result: 'rows'}, id: 'id', set: {Name: {field: 'id'}}}}])),
  rows);
}

test('an installed update Effect reads its targets, writes each row once and publishes',
  async t => {
    const installation = await installedEffect(t, {writes: [update]});
    const host = await effectHost(t, installation,
      join(installation.root, 'host'));
    installation.org.setTargetName('observed-before');
    const {started} = await host.run(updateProgram(host.installed.mappings),
      'update-once');
    assert.equal(started.kind, 'started');
    assert.equal((started as Started).value.status, 'published');
    const writes = writesOf(installation.org);
    assert.deepEqual(writes.map(item => [item.method,
      item.path!.split('/').slice(-2).join('/'), JSON.parse(item.body!)]),
    ids.map(id => ['PATCH', `Test_Record__c/${id}`, {Name: id}]));
    // Each target was read under a check-read decision before any write,
    // and again for the whole-set refresh after the commit decision.
    const firstWrite = installation.org.seen.indexOf(writes[0]!);
    assert.equal(recordReads(installation.org).filter(item =>
      installation.org.seen.indexOf(item) < firstWrite).length, 4);
    // The Preview carries the observed before-values.
    const preview = JSON.parse(((host.outcomes[0]!.stage as Captured).apply as Captured['apply'] & {capturedInputs?: unknown}).capturedInputs ===
      undefined ? '{}' : host.control.effectComputationPreviewWire(
        (host.outcomes[0]!.stage as Captured).preview)) as Preview;
    assert.deepEqual(preview.effects[0].changes.map(change => change.before),
      ids.map(id => ({state: 'present', value: {Name: 'observed-before'}})));
    assert.equal(JSON.stringify(preview).includes(installation.org.orgId),
      false);
  });

test('an installed create and upsert Effect write through their own Mappings',
  async t => {
    for (const [write, method] of [
      [{resource: 'Test_Record__c', kind: 'createFromResult', sources: [
        {target: 'External_Key__c', field: 'id', nullBehavior: 'reject'},
        {target: 'Name', field: 'id', nullBehavior: 'reject'}]}, 'POST'],
      [{resource: 'Test_Record__c', kind: 'upsert', key: 'External_Key__c',
        fields: ['Name']}, 'PATCH'],
    ] as const) {
      const installation = await installedEffect(t, {writes: [write],
        writeOperation: write.kind === 'upsert' ? 'upsert' : 'create'});
      const host = await effectHost(t, installation,
        join(installation.root, 'host'));
      const [mapping] = host.installed.mappings as [Mappings[number]];
      // A Result-backed create writes what its Mapping names from the Result.
      const program = write.kind === 'createFromResult'
        ? effectProgram({save: {create: {target: mapping.target,
          mapping: mapping.mappingRef, from: {result: 'rows'}}}},
        ids.map(id => ({id})))
        : effectProgram({save: {upsert: {target: mapping.target,
          mapping: mapping.mappingRef, from: {result: 'rows'}, key: 'id',
          set: {Name: {field: 'id'}}}}}, ids.map(id => ({id})));
      const {started} = await host.run(program, `${write.kind}-once`);
      assert.equal((started as Started).value.status, 'published', write.kind);
      assert.deepEqual(writesOf(installation.org).map(item => item.method),
        [method, method]);
      if (write.kind === 'upsert') {
        assert.deepEqual(writesOf(installation.org).map(item =>
          item.path!.split('/').slice(-3).join('/')).sort(),
        ids.map(id => `Test_Record__c/External_Key__c/${id}`));
      }
    }
  });

test('a denied commit or check read writes nothing',
  async t => {
    const cases: [string, (org: string) => ReturnType<typeof recordEntry>[], string][] = [
      ['commit', org => [recordEntry(org, 'read'),
        recordEntry(org, 'effect', 'deny')], 'ExecutionAuthorizationDenied'],
      // Update Sets run on the Host's installed row Effect, whose common
      // owner refuses the undecided target read.
      ['check read', org => [recordEntry(org, 'effect')],
        'InstalledRowEffectCheckNotAuthorized'],
    ];
    for (const [label, entries, code] of cases) {
      const installation = await installedEffect(t, {writes: [update]});
      // The Host restarts under the changed account configuration.
      const host = await effectHost(t, installation,
        join(installation.root, 'host'), {effect: await installation.load({
          accountConfigurationWire: accountConfiguration(
            entries(installation.org.orgId))})});
      const failure = await host.run(updateProgram(host.installed.mappings),
        `denied-${label}`).then(() => undefined, error => error);
      assert.ok(failure, label);
      assert.equal(failure.code ?? failure.authorization?.code ?? code, code,
        `${label}: ${failure.code}`);
      assert.equal(writesOf(installation.org).length, 0, label);
      if (label === 'check read') {
        assert.equal(recordReads(installation.org).length, 0);
      }
    }
  });

test('a published generation is restored only as it was published',
  async t => {
    const installation = await installedEffect(t, {writes: [update]});
    // Another write set is another generation.
    await assert.rejects(installation.load({writes: [{...update,
      fields: ['Name', 'External_Key__c']}]}),
    initializedFailure('SalesforceEffectPublicationMismatch'));
    // A tampered Mapping list is not this generation.
    const path = installation.profile.publicationPath;
    const text = await readFile(path, 'utf8');
    const record = JSON.parse(text);
    record.mappings[0]!.mapping_cid = `sha256:${'9'.repeat(64)}`;
    await writeFile(path, JSON.stringify(record));
    await assert.rejects(installation.load(),
      initializedFailure('SalesforceEffectPublicationMismatch'));
    await writeFile(path, text);
    // Another Site generation must publish again first.
    await installation.writeSite({...installation.siteDocument,
      siteGeneration: 2});
    await assert.rejects(installation.load(),
      initializedFailure('ForeignSalesforceDeclaration'));
    // Nothing was read to restore any of them.
    assert.equal(writesOf(installation.org).length, 0);
    // An unknown profile is refused before anything is installed; a checked
    // profile keeps its shape and checks again.
    await assert.rejects(installation.load({version: 'unknown/0.1'}),
      {code: 'InvalidInstalledEffectProfile'});
    const checkedProfile = checkInstalledSalesforceEffectProfile(
      installation.profile);
    assert.deepEqual(checkInstalledSalesforceEffectProfile(checkedProfile),
      checkedProfile);
    for (const write of [{resource: 'Test_Record__c', kind: 'create',
      fields: ['Name']}, {...update, extra: true},
    {resource: 'Test_Record__c', kind: 'upsert', fields: ['Name']}]) {
      assert.throws(() => checkInstalledSalesforceEffectProfile({
        ...installation.profile, writes: [write]}),
      {code: 'InvalidInstalledEffectProfile'});
    }
  });

const other = {resource: 'Other_Record__c', kind: 'update', fields: ['Name']};
const twoTargets = (org: string) => [
  recordEntry(org, 'read'), recordEntry(org, 'effect'),
  recordEntry(org, 'read', 'allow', 'Other_Record__c'),
  recordEntry(org, 'effect', 'allow', 'Other_Record__c')];

// Capture a two-member Set in one Host process, stop before its commit, and
// return what a restarted Host continues from.
async function capturedSet(t: TestContext, {writes = [update, other],
  org: orgOptions}: Pick<NonNullable<InputOptions>, 'writes' | 'org'> = {}) {
  const installation = await installedEffect(t, {writes,
    org: {writableObjects: ['Other_Record__c'], ...orgOptions},
    entries: twoTargets('00D000000000001EAA')});
  const state = join(installation.root, 'host');
  const first = await effectHost(t, installation, state,
    {stopBeforeApply: true});
  const program = updateProgram(first.installed.mappings);
  const {accepted, started} = await first.run(program, 'restart-set');
  assert.equal((started as Started).value.status, 'captured');
  await first.close();
  assert.equal(writesOf(installation.org).length, 0);
  return {installation, state, accepted, program,
    continuation: ((started as Started).value as Extract<Started['value'], {status: 'captured'}>).continuation};
}

// Make the next `failures` closes of an Effect Ledger database fail, and
// count every attempt and successful close made from the Ledger.
function failLedgerCloses(t: TestContext, failures: number) {
  const original = DatabaseSync.prototype.close;
  const counts = {attempts: 0, closes: 0};
  DatabaseSync.prototype.close = function () {
    if (!new Error().stack!.includes('effect-ledger.mjs')) {
      return original.call(this);
    }
    counts.attempts++;
    if (failures > 0) {
      failures--;
      throw Object.assign(new Error('InjectedLedgerCloseFailure'),
        {code: 'InjectedLedgerCloseFailure'});
    }
    const closed = original.call(this);
    counts.closes++;
    return closed;
  };
  t.after(() => { DatabaseSync.prototype.close = original; });
  return counts;
}

test('a recovered Ledger handle whose close fails stays pending until its owner retries',
  async t => {
    const {installation, state, accepted, continuation} =
      await capturedSet(t);
    // The Host now runs another runtime, so recovery is refused after the
    // handle is retained (the capability no longer matches).
    const second = await effectHost(t, installation, state, {
      effect: await installation.load({}, {
        runtimeBundleCid: `sha256:${'c'.repeat(64)}`})});
    const seen = installation.org.seen.length;
    const owners: RecoveryOwner[] = [];
    const failure = await second.resume('restart-set',
      accepted.ref.runDefinitionCid, continuation,
      {retainRecoveryOwner: owner => owners.push(owner as RecoveryOwner)}).then(
      () => undefined, error => error);
    // The primary failure is kept; the factory leaves the retained handle to
    // its owner.
    assert.equal(failure?.code, 'InstalledRowEffectInstallationChanged');
    assert.equal(owners.length, 1);
    assert.equal(owners[0]!.cleanupPending(), true);
    const counts = failLedgerCloses(t, 1);
    // A failed close keeps the responsibility.
    await assert.rejects(owners[0]!.cleanup(),
      {code: 'InjectedLedgerCloseFailure'});
    assert.equal(owners[0]!.cleanupPending(), true);
    // The same owner's retry releases it, exactly once.
    assert.equal(await owners[0]!.cleanup(), true);
    assert.equal(owners[0]!.cleanupPending(), false);
    assert.equal(await owners[0]!.cleanup(), true);
    await owners[0]!.close();
    assert.deepEqual(counts, {attempts: 2, closes: 1});
    assert.equal(installation.org.seen.length, seen);
    assert.equal(writesOf(installation.org).length, 0);
  });

test('a captured Set continues after a restart and never writes twice',
  async t => {
    const {installation, state, accepted, continuation} =
      await capturedSet(t);
    const second = await effectHost(t, installation, state);
    const resumed = await second.resume('restart-set',
      accepted.ref.runDefinitionCid, continuation);
    assert.equal(resumed.result.status, 'published');
    assert.deepEqual(writesOf(installation.org).map(item =>
      item.path!.split('/').slice(-2).join('/')).sort(),
    ['Other_Record__c', 'Test_Record__c'].flatMap(resource =>
      ids.map(id => `${resource}/${id}`)));
    await second.close();
    // Another restart finds every row settled: nothing more is sent.
    const third = await effectHost(t, installation, state);
    const again: Partial<ResumeReply> & {error?: ErrorCode} = await third.resume('restart-set',
      accepted.ref.runDefinitionCid, continuation).then(value => value,
      error => ({error})) as RunObservation;
    assert.equal(again.result?.status, 'published',
      String(again.error?.code));
    assert.equal(writesOf(installation.org).length, 4);
  });

test('a restarted Set is refused before any write when one target changed',
  async t => {
    const changes: [string, (installation: Installation) => Promise<NonNullable<Parameters<Installation['load']>[0]> & {options?: Parameters<Installation['load']>[1]}>, string][] = [
      ['permission', async installation => ({
        accountConfigurationWire: accountConfiguration([
          ...twoTargets(installation.org.orgId).slice(0, 3),
          recordEntry(installation.org.orgId, 'effect', 'deny',
            'Other_Record__c')])}), 'ExecutionAuthorizationDenied'],
      ['Mapping', async installation => {
        const writes = [update, {...other, fields: ['Name',
          'External_Key__c']}];
        await installation.publish({writes});
        return {writes};
      }, 'ClientProgramRejected'],
      ['Site generation', async installation => {
        await installation.writeSite({...installation.siteDocument,
          siteGeneration: 2});
        await installation.publish();
        return {};
      }, 'InstalledRowEffectInstallationChanged'],
      ['target', async installation => {
        installation.org.setTargetName('changed-after-preview');
        return {};
      }, 'MoonBitHostFailure'],
      // The Host now runs another standard runtime: the Site attests it,
      // so the Preview's capability no longer matches.
      ['runtime', async () => ({options: {
        runtimeBundleCid: `sha256:${'c'.repeat(64)}`}}),
      'InstalledRowEffectInstallationChanged'],
    ];
    for (const [label, change, code] of changes) {
      const {installation, state, accepted, continuation, program} =
        await capturedSet(t);
      const {options, ...overrides} = await change(installation);
      const second = await effectHost(t, installation, state,
        {effect: await installation.load(overrides, options)});
      const seen = installation.org.seen.length;
      if (label === 'Mapping') {
        // The funded restart checks the SAME authored Program against the
        // current installation before recovering its Set. The replacement
        // Mapping has another identity; it cannot resolve the old reference.
        const oldRef = (program.stages[0]!.effects.save_1 as {update: {mapping: string}}).update.mapping;
        assert.equal(second.installed.mappings.some(mapping =>
          mapping.mappingRef === oldRef), false);
        const environmentWire = second.installed.environmentWire;
        const environment = moon.clientProgramCheckEnvironment(environmentWire,
          JSON.parse(environmentWire).evidence_bundle_cid,
          false, false, true, false, false, false, false);
        assert.ok(environment);
        const outcome = moon.clientProgramPrepareEffectComputationWithParameters(
          JSON.stringify(program), 'json', environment, undefined, []);
        assert.equal(moon.clientProgramEffectPreparationReady(outcome), undefined);
        assert.equal(moon.clientProgramEffectPreparationIssueCode(outcome),
          'effect_static_rejected');
      }
      const failure = await second.resume('restart-set',
        accepted.ref.runDefinitionCid, continuation).then(
        () => undefined, error => error);
      assert.ok(failure, label);
      assert.equal(failure.authorization?.code === undefined
        ? failure.code : 'ExecutionAuthorizationDenied', code,
      `${label}: ${failure.code}`);
      assert.equal(writesOf(installation.org).length, 0, label);
      if (label === 'Mapping') assert.equal(installation.org.seen.length, seen);
    }
  });

test('a republished wider Mapping refuses the original two-member Program at static closure',
  async t => {
    const installation = await installedEffect(t, {writes: [update, other],
      org: {writableObjects: ['Other_Record__c']},
      entries: twoTargets('00D000000000001EAA')});
    const original = await installation.load();
    const document = JSON.stringify(updateProgram(original.mappings));
    const writes = [update, {...other, fields: ['Name', 'External_Key__c']}];
    await installation.publish({writes});
    const current = await installation.load({writes});
    assert.equal(current.mappings.length, 2);
    assert.equal(current.mappings[0]!.mappingRef, original.mappings[0]!.mappingRef);
    assert.notEqual(current.mappings[1].mappingRef, original.mappings[1].mappingRef);
    assert.equal(current.mappings.some(mapping =>
      mapping.mappingRef === original.mappings[1].mappingRef), false);
    const environment = moon.clientProgramCheckEnvironment(current.environmentWire,
      JSON.parse(current.environmentWire).evidence_bundle_cid,
      false, false, true, false, false, false, false);
    assert.ok(environment);
    const seen = installation.org.seen.length;
    // The original Program still names the old Mapping. The existing typed
    // static closure refuses it before recovery, rather than resolving it to
    // the replacement merely because the resource and operation match.
    const outcome = moon.clientProgramPrepareEffectComputationWithParameters(
      document, 'json', environment, undefined, []);
    assert.equal(moon.clientProgramEffectPreparationReady(outcome), undefined);
    assert.equal(moon.clientProgramEffectPreparationIssueCode(outcome),
      'effect_static_rejected');
    assert.equal(installation.org.seen.length, seen);
    assert.equal(writesOf(installation.org).length, 0);
  });

test('a rejected row fails, halts its member and is never retried',
  async t => {
    const installation = await installedEffect(t, {writes: [update],
      org: {rejectWrites: [2]}});
    const state = join(installation.root, 'host');
    const host = await effectHost(t, installation, state);
    const run: RunObservation = await host.run(updateProgram(host.installed.mappings,
      [...ids, 'a00000000000003'].map(id => ({id}))), 'partial-set')
      .then(value => value, error => ({error}));
    // The first row applied. Salesforce rejected the second with a 400
    // INVALID_FIELD error before saving it: a definite failure. The third
    // is never sent under halt, so the Run fails.
    assert.equal(run.started?.value?.status, 'failed',
      String(run.error?.code));
    assert.equal(writesOf(installation.org).length, 2);
    const stage = host.outcomes[0]!.stage as Captured;
    const [, rejected] = stage.receipt.members[0]!.rowOwners;
    const ledger = stage.apply.ledger;
    assert.ok('readClaimedOutcome' in ledger);
    const entry = ledger.readClaimedOutcome(rejected!.claim);
    assert.deepEqual(JSON.parse(entry!.outcomeJson).typed_outcome, {state: 'failed',
      error: {code: 'SalesforceWriteRejected',
        message: 'Salesforce rejected the write before saving it',
        details: {http_status: 400,
          errors: [{error_code: 'INVALID_FIELD', fields: ['Name']}]}}});
    await host.close();
    // A restart settles nothing new and sends nothing.
    const second = await effectHost(t, installation, state);
    const resumed = await second.resume('partial-set',
      run.accepted!.ref.runDefinitionCid,
      JSON.parse((host.outcomes[0]!.stage as Captured).continuationWire))
      .then(value => value, error => ({error}));
    assert.notEqual((resumed as ResumeObservation).result?.status, 'succeeded');
    assert.equal(writesOf(installation.org).length, 2);
  });

test('a lost write reply is kept unknown and never resent after restart',
  async t => {
    const installation = await installedEffect(t, {writes: [update],
      org: {loseWriteReplyOnce: true}});
    const state = join(installation.root, 'host');
    const host = await effectHost(t, installation, state);
    const run: RunObservation = await host.run(updateProgram(host.installed.mappings),
      'lost-reply').then(value => value, error => ({error}));
    const sent = writesOf(installation.org).length;
    // The send was claimed and its reply lost: this process reports the
    // transport failure, never success or a retryable failure.
    assert.equal(run.error?.code, 'ECONNRESET');
    assert.equal(sent, 1);
    await host.close();
    const second = await effectHost(t, installation, state);
    const continuation = JSON.parse(
      (host.outcomes[0]!.stage as Captured).continuationWire);
    const accepted = run.accepted ?? run.error!.accepted;
    const resumed = await second.resume('lost-reply',
      accepted.ref.runDefinitionCid, continuation).then(value => value,
      error => ({error})) as RunObservation;
    assert.equal((resumed as ResumeObservation).result?.status, 'needs_reconciliation',
      String((resumed as ResumeObservation).error?.code));
    assert.equal(writesOf(installation.org).length, sent);
  });

test('each member writes only under its own tuple\'s commit decision for the Set',
  async t => {
    const cases: [string, (decisions: NonNullable<Decisions>, foreign: NonNullable<Decisions>) => Decisions][] = [
      ['missing tuple', decisions => decisions.slice(0, 1)],
      ['another tuple reused', decisions => [decisions[0]!, decisions[0]!]],
      // Genuine dispatch decisions of the same gate, for another sealed Set.
      ['another Set', (decisions, foreign) => foreign],
      ['copied decision', decisions => decisions.map(decision =>
        ({...decision}) as NonNullable<Decisions>[number])],
    ];
    for (const [label, alter] of cases) {
      const installation = await installedEffect(t, {writes: [update, other],
        org: {writableObjects: ['Other_Record__c']},
        entries: twoTargets('00D000000000001EAA')});
      let foreign: Awaited<ReturnType<Gate['authorize']>>[];
      const host = await effectHost(t, installation,
        join(installation.root, 'host'), {wrapStage: stage => ({...stage,
          apply: {...stage.apply,
            async refreshPreflight(facts) {
              const {gate, scopes} = stage.apply.authorization;
              foreign = [];
              for (const scope of scopes) {
                foreign.push(await (gate as Gate).authorize('effect_commit',
                  {...scope, operation: 'effect'} as Parameters<Gate['authorize']>[1],
                  {subjectCid: `sha256:${'9'.repeat(64)}`}));
              }
              return stage.apply.refreshPreflight(facts);
            },
            bindDispatch: facts => stage.apply.bindDispatch({...facts,
              decisions: alter(facts.decisions!, foreign)})}})});
      const failure = await host.run(updateProgram(host.installed.mappings),
        `commit-${label.replaceAll(' ', '-')}`).then(() => undefined,
        error => error);
      assert.ok(['InstalledRowEffectCommitNotAuthorized',
        'SalesforceCredentialGrantNotAuthorized'].includes(failure?.code),
      `${label}: ${failure?.code}`);
      assert.equal(writesOf(installation.org).length, 0, label);
    }
  });

// A loader that fails after acquiring its Site: the load's own failure stays
// the error, and an incomplete Site release travels with it as the caller's
// retry responsibility (the Host's initialization cleanup contract).
test('a failed Salesforce loader keeps its cause and hands over the Site release',
  async t => {
    const installation = await installedEffect(t, {writes: [update]});
    // Effect load: the published generation no longer matches the writes.
    const effectJournal = closeFailingJournal(1);
    const effectFailure = await installation.load({writes: [{...update,
      fields: ['Name', 'External_Key__c']}]},
    {openCredentialJournal: effectJournal.open}).then(() => undefined,
      error => error);
    assert.equal(effectFailure.code, 'InstalledHostInitializationFailed');
    assert.equal(effectFailure.primaryFailure.code, 'SalesforceEffectPublicationMismatch');
    assert.strictEqual(effectFailure.cause, effectFailure.primaryFailure);
    assert.equal(effectFailure.cleanupPending, true);
    assert.deepEqual((effectFailure as InitializationFailure).cleanupErrors.map(({owner, error}) => [owner, error.code]),
      [['source-profile', 'InjectedJournalCloseFailure']]);
    assert.equal((await effectFailure.cleanupHandle.retry()).pending, false);
    assert.equal(effectJournal.calls.close, 2);
    // Source load: its publication is missing.
    const sourceJournal = closeFailingJournal(1);
    const sourceFailure = await installation.loadSource({
      version: 'actql-installed-salesforce-source/0.1',
      siteProfilePath: installation.profile.siteProfilePath,
      publicationPath: join(installation.root, 'missing-source.json'),
      connectorId: 'salesforce', resources: ['Test_Record__c'],
      accountConfigurationWire: installation.profile.accountConfigurationWire,
    }, {openCredentialJournal: sourceJournal.open})
      .then(() => undefined, error => error);
    assert.equal(sourceFailure.code, 'InstalledHostInitializationFailed');
    assert.equal(sourceFailure.primaryFailure.code, 'SalesforcePublicationMissing');
    assert.strictEqual(sourceFailure.cause, sourceFailure.primaryFailure);
    assert.equal(sourceFailure.cleanupPending, true);
    assert.equal((await sourceFailure.cleanupHandle.retry()).pending, false);
    assert.equal(sourceJournal.calls.close, 2);
    // A publication whose describe cannot run (the Resource is not
    // declared) keeps that failure, not the release failure.
    const failedPublish = closeFailingJournal(1);
    const publishFailure = await installation.publish({writes: [{
      resource: 'Not_Declared__c', kind: 'update', fields: ['Name']}]},
    {openCredentialJournal: failedPublish.open}).then(() => undefined,
      error => error);
    assert.equal(publishFailure.code, 'SalesforceCatalogDescribeNotAuthorized');
    assert.equal(publishFailure.cleanupPending, true);
    assert.equal((await publishFailure.cleanupHandle.retry()).pending, false);
    // A successful publication whose release fails reports that release
    // failure with its retry; the generation it wrote stays published.
    const publishedJournal = closeFailingJournal(1);
    const releaseFailure = await installation.publish({},
      {openCredentialJournal: publishedJournal.open}).then(() => undefined,
      error => error);
    assert.equal(releaseFailure.code, 'InjectedJournalCloseFailure');
    assert.equal(releaseFailure.cleanupPending, true);
    assert.equal(publishedJournal.calls.close, 1);
    assert.equal((await releaseFailure.cleanupHandle.retry()).pending, false);
    assert.equal(publishedJournal.calls.close, 2);
    assert.ok(await installation.load());
  });

// Non-success replies to the first write of a two-row halted member. A
// documented rejection is a definite failure recorded in the Ledger; every
// other reply keeps the row unknown. Either way the Run never resends it,
// even after a restart.
test('non-success Salesforce write replies settle only on documented rejections',
  async t => {
    const error = (errorCode: string, fields?: string[]) => [{message: 'provider detail 42',
      errorCode, ...(fields === undefined ? {} : {fields})}];
    type Reply = NonNullable<NonNullable<NonNullable<InputOptions>['org']>['writeReplies']>[number];
    const cases: [string, Reply, string, unknown?][] = [
      ['403 request limit', {status: 403,
        body: error('REQUEST_LIMIT_EXCEEDED')}, 'failed',
      {code: 'SalesforceWriteRejected', http_status: 403,
        errors: [{error_code: 'REQUEST_LIMIT_EXCEEDED', fields: []}]}],
      ['400 with an undeclared field', {status: 400,
        body: error('INVALID_FIELD', ['Name', 'Secret__c'])}, 'failed',
      {code: 'SalesforceWriteRejected', http_status: 400,
        errors: [{error_code: 'INVALID_FIELD', fields: ['Name']}]}],
      ['404 record not found', {status: 404, body: error('NOT_FOUND')},
        'failed', {code: 'SalesforceWriteRejected', http_status: 404,
          errors: [{error_code: 'NOT_FOUND', fields: []}]}],
      ['500 provider error', {status: 500, body: error('UNKNOWN_EXCEPTION')},
        'needs_reconciliation'],
      ['503 unavailable', {status: 503, body: error('SERVER_UNAVAILABLE')},
        'needs_reconciliation'],
      ['400 proxy page', {status: 400, raw: '<html>Bad Request</html>'},
        'needs_reconciliation'],
      ['400 uncertainty code', {status: 400,
        body: error('SERVER_UNAVAILABLE')}, 'needs_reconciliation'],
    ];
    for (const [label, reply, expected, failure] of cases) {
      const installation = await installedEffect(t, {writes: [update],
        org: {writeReplies: {1: reply}}});
      const state = join(installation.root, 'host');
      const host = await effectHost(t, installation, state);
      const run: RunObservation = await host.run(updateProgram(host.installed.mappings),
        `reply-${label.replaceAll(' ', '-')}`)
        .then(value => value, value => ({error: value})) as RunObservation;
      assert.equal(run.started?.value?.status, expected,
        `${label}: ${run.error?.code}`);
      // The first row was sent once; under halt the second never was.
      assert.equal(writesOf(installation.org).length, 1, label);
      const {stage} = host.outcomes[0]! as {stage: Captured};
      const ledger = stage.apply.ledger;
      assert.ok('readClaimedOutcome' in ledger);
      const outcome = ledger.readClaimedOutcome(stage.receipt.members[0]!.rowOwners[0]!.claim);
      if (failure === undefined) {
        assert.equal(outcome, undefined, label);
      } else {
        const typed = JSON.parse(outcome!.outcomeJson).typed_outcome;
        assert.equal(typed.state, 'failed', label);
        assert.deepEqual({code: typed.error.code, ...typed.error.details},
          failure, label);
        assert.equal(JSON.stringify(typed).includes('provider detail'), false);
      }
      await host.close();
      // A restart sends nothing more for this Set.
      const second = await effectHost(t, installation, state);
      await second.resume(`reply-${label.replaceAll(' ', '-')}`,
        run.accepted!.ref.runDefinitionCid,
        JSON.parse(stage.continuationWire)).catch(() => undefined);
      assert.equal(writesOf(installation.org).length, 1, `${label} restart`);
    }
  });

// Salesforce documents an upsert 300 as writing nothing, but the credential
// transport refuses every 3xx as a redirect before reading its body. The
// sent row therefore stays unknown and is never resent: the gap is in the
// transport, not in the classification.
test('an upsert 300 stays unknown: the transport refuses it as a redirect',
  async t => {
    const installation = await installedEffect(t, {writes: [{
      resource: 'Test_Record__c', kind: 'upsert', key: 'External_Key__c',
      fields: ['Name']}], writeOperation: 'upsert',
    org: {writeReplies: {1: {status: 300, body: [
      '/services/data/v62.0/sobjects/Test_Record__c/a01',
      '/services/data/v62.0/sobjects/Test_Record__c/a02']}}}});
    const state = join(installation.root, 'host');
    const host = await effectHost(t, installation, state);
    const [mapping] = host.installed.mappings as [Mappings[number]];
    const program = effectProgram({save: {upsert: {target: mapping.target,
      mapping: mapping.mappingRef, from: {result: 'rows'}, key: 'id',
      set: {Name: {field: 'id'}}}}}, ids.map(id => ({id})));
    const run: RunObservation = await host.run(program, 'upsert-300').then(value => value,
      error => ({error})) as RunObservation;
    assert.equal(run.error?.code, 'RemoteCredentialRedirectRejected');
    assert.equal(writesOf(installation.org).length, 1);
    const {stage} = host.outcomes[0]! as {stage: Captured};
    const ledger = stage.apply.ledger;
    assert.ok('readClaimedOutcome' in ledger);
    assert.equal(ledger.readClaimedOutcome(stage.receipt.members[0]!.rowOwners[0]!.claim), undefined);
    await host.close();
    const second = await effectHost(t, installation, state);
    const resumed = await second.resume('upsert-300',
      run.error!.accepted.ref.runDefinitionCid,
      JSON.parse(stage.continuationWire));
    assert.equal(resumed.result.status, 'needs_reconciliation');
    assert.equal(writesOf(installation.org).length, 1);
  });

// An update of the `date` Due_Date__c and the `datetime` Due_At__c from a
// Result of ActQL dates and timestamps.
const temporalUpdate = {resource: 'Test_Record__c', kind: 'update',
  fields: ['Due_At__c', 'Due_Date__c']};
const temporalRows = (mappings: Mappings, rows: Parameters<typeof effectProgram>[1]) => effectProgram({save: {update: {
  target: mappings[0]!.target, mapping: mappings[0]!.mappingRef,
  from: {result: 'rows'}, id: 'id',
  set: {Due_Date__c: {field: 'due'}, Due_At__c: {field: 'at'}}}}}, rows,
{id: {type: 'string', nullable: false}, due: {type: 'date', nullable: false},
  at: {type: 'timestamp', nullable: false}});
const temporalEffect = (t: TestContext) => installedEffect(t, {writes: [temporalUpdate],
  org: {temporalFields: true, patchFields: ['Due_At__c', 'Due_Date__c']}});

test('an approved date and whole-second timestamp are previewed and sent as they are',
  async t => {
    const installation = await temporalEffect(t);
    const host = await effectHost(t, installation,
      join(installation.root, 'host'));
    const rows = [
      {id: ids[0], due: '2024-06-01', at: '2024-06-01T09:30:00.000Z'},
      {id: ids[1], due: '4000-12-31', at: '1700-01-01T00:00:00.000Z'}];
    const {started} = await host.run(temporalRows(host.installed.mappings,
      rows), 'temporal-update');
    assert.equal((started as Started).value.status, 'published');
    // Independently expected: each value is sent exactly as approved, in
    // canonical key order.
    assert.deepEqual(writesOf(installation.org).map(item => [
      item.path!.split('/').slice(-2).join('/'), item.body]), [
      [`Test_Record__c/${ids[0]}`,
        '{"Due_At__c":"2024-06-01T09:30:00.000Z","Due_Date__c":"2024-06-01"}'],
      [`Test_Record__c/${ids[1]}`,
        '{"Due_At__c":"1700-01-01T00:00:00.000Z","Due_Date__c":"4000-12-31"}'],
    ]);
    // The approved Preview names the same values, and the observed target's
    // `+0000` datetime as the same UTC instant ending in Z.
    const preview = JSON.parse(host.control.effectComputationPreviewWire(
      (host.outcomes[0]!.stage as Captured).preview)) as Preview;
    const changes = preview.effects[0].changes;
    assert.deepEqual(changes.map(change => change.before), ids.map(() => ({
      state: 'present', value: {Due_At__c: '2012-07-12T17:49:01.123Z',
        Due_Date__c: '2024-05-22'}})));
    assert.deepEqual(changes.map(change => change.after).sort((a, b) =>
      a.value.Due_Date__c < b.value.Due_Date__c ? -1 : 1), [
      {state: 'present', value: {Due_At__c: '2024-06-01T09:30:00.000Z',
        Due_Date__c: '2024-06-01'}},
      {state: 'present', value: {Due_At__c: '1700-01-01T00:00:00.000Z',
        Due_Date__c: '4000-12-31'}}]);
  });

test('a written value outside its declared type is refused before any write',
  async t => {
    const cases = [
      // Milliseconds are refused, never rounded.
      [{due: '2024-06-01', at: '2024-06-01T09:30:00.500Z'},
        {expected_type: 'timestamp', field: 'Due_At__c', kind: 'precision'}],
      // Outside Salesforce's documented range.
      [{due: '4001-01-01', at: '2024-06-01T09:30:00.000Z'},
        {expected_type: 'date', field: 'Due_Date__c', kind: 'range'}],
      [{due: '2024-06-01', at: '4000-12-31T00:00:01.000Z'},
        {expected_type: 'timestamp', field: 'Due_At__c', kind: 'range'}],
    ];
    for (const [row, refusal] of cases) {
      const installation = await temporalEffect(t);
      const host = await effectHost(t, installation,
        join(installation.root, 'host'));
      const failure = await host.run(temporalRows(host.installed.mappings,
        [{id: ids[0], due: '2024-06-02', at: '2024-06-02T00:00:00.000Z'},
          {id: ids[1], ...row}]), 'temporal-refused').then(() => undefined,
        error => error);
      assert.equal(failure?.code, 'SalesforceWriteValueRefused',
        String(failure?.code));
      assert.deepEqual(failure.refusal, {...refusal,
        resource: 'Test_Record__c'});
      assert.equal(JSON.stringify(failure.refusal).includes(row.at!), false);
      // Refused while the Preview was authored: no row was sent.
      assert.equal(writesOf(installation.org).length, 0);
    }
  });

test('an Effect runtime missing a required entry is refused before provider I/O',
  async t => {
    // The value refusal, and the row value the Preview states.
    for (const entry of ['salesforceWriteValueRefusal',
      'salesforceSingleWriteRequestValue']) {
      const installation = await temporalEffect(t);
      const before = installation.org.seen.length;
      const {[entry]: _omitted, ...runtime} = salesforceMoon as typeof salesforceMoon & Record<string, unknown>;
      await assert.rejects(installation.load({}, {salesforceMoon: runtime as typeof salesforceMoon}),
        initializedFailure('InvalidSalesforceEffectRuntime'), entry);
      assert.equal(installation.org.seen.length, before, entry);
    }
  });

// An update of the Number(15,2) `Amount__c` from a Result of ActQL decimals.
const numberUpdate = {resource: 'Test_Record__c', kind: 'update',
  fields: ['Amount__c']};
const numberRows = (mappings: Mappings, rows: Parameters<typeof effectProgram>[1]) => effectProgram({save: {update: {
  target: mappings[0]!.target, mapping: mappings[0]!.mappingRef,
  from: {result: 'rows'}, id: 'id', set: {Amount__c: {field: 'amount'}}}}},
rows, {id: {type: 'string', nullable: false},
  amount: {type: 'decimal', precision: 15, scale: 2, nullable: false}});
const numberEffect = (t: TestContext) => installedEffect(t, {writes: [numberUpdate],
  org: {numberFields: true, patchFields: ['Amount__c']}});

test('an approved decimal is previewed as decimal text and sent as the same number text',
  async t => {
    const installation = await numberEffect(t);
    const host = await effectHost(t, installation,
      join(installation.root, 'host'));
    const rows = [{id: ids[0], amount: '9999999999999.99'},
      {id: ids[1], amount: '-0.10'}];
    const {started} = await host.run(numberRows(host.installed.mappings,
      rows), 'number-update');
    assert.equal((started as Started).value.status, 'published');
    // Independently expected: the provider bodies spell the approved digits
    // as JSON numbers, trailing zero kept.
    assert.deepEqual(writesOf(installation.org).map(item => [
      item.path!.split('/').slice(-2).join('/'), item.body]), [
      [`Test_Record__c/${ids[0]}`, '{"Amount__c":9999999999999.99}'],
      [`Test_Record__c/${ids[1]}`, '{"Amount__c":-0.10}'],
    ]);
    // The Preview states the approved decimal text, and the observed
    // `1.2345678E7` as the same decimal at scale 2.
    const preview = JSON.parse(host.control.effectComputationPreviewWire(
      (host.outcomes[0]!.stage as Captured).preview)) as Preview;
    const changes = preview.effects[0].changes;
    assert.deepEqual(changes.map(change => change.before), ids.map(() => ({
      state: 'present', value: {Amount__c: '12345678.00'}})));
    assert.deepEqual(changes.map(change => change.after.value.Amount__c)
      .sort(), ['-0.10', '9999999999999.99']);
  });

for (const numberNativeType of ['currency', 'percent']) {
test(`an approved ${numberNativeType} preserves original preview digits and physical PATCH bytes`,
  async t => {
    const installation = await installedEffect(t, {writes: [numberUpdate],
      org: {numberFields: true, numberNativeType, patchFields: ['Amount__c']}});
    const host = await effectHost(t, installation,
      join(installation.root, 'host'));
    const rows = [{id: ids[0], amount: '9999999999999.99'},
      {id: ids[1], amount: '-0.10'}];
    const {started} = await host.run(numberRows(host.installed.mappings,
      rows), `${numberNativeType}-update`);
    assert.equal((started as Started).value.status, 'published');
    // Independently expected: the provider bodies spell the approved digits
    // as JSON numbers, trailing zero kept.
    assert.deepEqual(writesOf(installation.org).map(item => [
      item.path!.split('/').slice(-2).join('/'), item.body]), [
      [`Test_Record__c/${ids[0]}`, '{"Amount__c":9999999999999.99}'],
      [`Test_Record__c/${ids[1]}`, '{"Amount__c":-0.10}'],
    ]);
    // The Preview states the approved decimal text, and the observed
    // `1.2345678E7` as the same decimal at scale 2.
    const preview = JSON.parse(host.control.effectComputationPreviewWire(
      (host.outcomes[0]!.stage as Captured).preview)) as Preview;
    const changes = preview.effects[0].changes;
    assert.deepEqual(changes.map(change => change.before), ids.map(() => ({
      state: 'present', value: {Amount__c: '12345678.00'}})));
    assert.deepEqual(changes.map(change => change.after.value.Amount__c)
      .sort(), ['-0.10', '9999999999999.99']);
  });

}

// The common owner compares data values by their exact text, never by a
// configuration normalization: a request whose value or target differs from
// the Program only by Unicode normalization is refused before any send, and a
// provider outcome is stored with its exact text. Each scenario wraps the
// real driver in its own process (see row-effect-value-identity.child.mjs).
for (const scenario of ['value', 'target', 'outcome', 'outcome-keys',
  'outcome-single-key']) {
  test(`installed row Effect keeps exact data values: ${scenario}`,
    async () => {
      const child = fileURLToPath(new URL(
        './row-effect-value-identity.child.mjs', import.meta.url));
      // The child is its own test run, not a subtest of this one.
      const {NODE_TEST_CONTEXT: _parent, ...env} = process.env;
      const {code, stdout} = await new Promise<{code: number | string; stdout: string}>(resolve => execFile(
        process.execPath, ['--experimental-test-module-mocks', '--test',
          '--test-reporter=tap', child], {env: {...env, ACTQL_ROW_VALUE_SCENARIO: scenario},
          timeout: 300_000},
        (error, out) => resolve({code: error?.code ?? 0, stdout: out})));
      assert.equal(code, 0, stdout);
      assert.match(stdout, /^# pass 1$/mu, stdout);
    });
}


const multiSelectRows = (mappings: Mappings, rows: Parameters<typeof effectProgram>[1]) => effectProgram({save: {update: {
  target: mappings[0]!.target, mapping: mappings[0]!.mappingRef,
  from: {result: 'rows'}, id: 'id', set: {Choices__c: {field: 'choices'}}}}}, rows,
{id: {type: 'string', nullable: false}, choices: {type: 'array', nullable: true,
  items: {type: 'string', nullable: false}}});
const multiSelectEffect = (t: TestContext) => installedEffect(t, {writes: [{
  resource: 'Test_Record__c', kind: 'update', fields: ['Choices__c']}],
org: {multiPicklistFields: true, patchFields: ['Choices__c']}});

test('approved multi-select arrays keep original target Preview and exact physical PATCH text', async t => {
  const installation = await multiSelectEffect(t);
  const host = await effectHost(t, installation, join(installation.root, 'host'));
  const rows = [
    {id: ids[0], choices: ['red', '東京', 'red']},
    {id: ids[1], choices: ['', 'a', '', '']},
    {id: 'a00000000000003', choices: []},
    {id: 'a00000000000004', choices: null},
  ];
  const {started} = await host.run(multiSelectRows(host.installed.mappings, rows), 'multi-select-update');
  assert.equal((started as Started).value.status, 'published');
  assert.deepEqual(writesOf(installation.org).map(item => [
    item.path!.split('/').at(-1), item.body]), [
    [ids[0], '{"Choices__c":"red;東京;red"}'],
    [ids[1], '{"Choices__c":";a;;"}'],
    ['a00000000000003', '{"Choices__c":""}'],
    ['a00000000000004', '{"Choices__c":null}'],
  ]);
  const preview = JSON.parse(host.control.effectComputationPreviewWire((host.outcomes[0]!.stage as Captured).preview)) as Preview;
  assert.deepEqual(preview.effects[0].changes.map(change => change.before),
    rows.map(() => ({state: 'present', value: {Choices__c: ['old', '元']}})));
  assert.deepEqual(preview.effects[0].changes.map(change => change.after.value.Choices__c),
    rows.map(row => row.choices));
});

test('unrepresentable multi-select singleton empty or separator item refuses before physical write', async t => {
  for (const choices of [[''], ['a;b']]) {
    const installation = await multiSelectEffect(t);
    const host = await effectHost(t, installation, join(installation.root, 'host'));
    const error = await host.run(multiSelectRows(host.installed.mappings,
      [{id: ids[0], choices}]), 'multi-select-unrepresentable').then(() => undefined, error => error);
    assert.equal(error?.code, 'SalesforceWriteValueRefused', String(error?.code));
    assert.deepEqual(error.refusal, {expected_type: 'array', field: 'Choices__c',
      kind: 'format', resource: 'Test_Record__c'});
    assert.equal(writesOf(installation.org).length, 0);
  }
});


test('approved geolocation component decimals preserve original Preview and physical PATCH bytes', async t => {
  const installation = await installedEffect(t, {writes: [{
    resource: 'Test_Record__c', kind: 'update',
    fields: ['Location__Latitude__s', 'Location__Longitude__s']}],
  org: {geolocationFields: true,
    patchFields: ['Location__Latitude__s', 'Location__Longitude__s']}});
  const host = await effectHost(t, installation, join(installation.root, 'host'));
  const [mapping] = host.installed.mappings as [Mappings[number]];
  const rows = [{id: ids[0], latitude: '37.750000000000000',
    longitude: '-122.500000000000000'}];
  const program = effectProgram({save: {update: {
    target: mapping.target, mapping: mapping.mappingRef, from: {result: 'rows'},
    id: 'id', set: {Location__Latitude__s: {field: 'latitude'},
      Location__Longitude__s: {field: 'longitude'}}}}}, rows,
  {id: {type: 'string', nullable: false},
    latitude: {type: 'decimal', precision: 18, scale: 15, nullable: false},
    longitude: {type: 'decimal', precision: 18, scale: 15, nullable: false}});
  const {started} = await host.run(program, 'geolocation-components-update');
  assert.equal((started as Started).value.status, 'published');
  assert.deepEqual(writesOf(installation.org).map(item => [
    item.path!.split('/').at(-1), item.body]), [[ids[0],
    '{"Location__Latitude__s":37.750000000000000,"Location__Longitude__s":-122.500000000000000}']]);
  const preview = JSON.parse(host.control.effectComputationPreviewWire((host.outcomes[0]!.stage as Captured).preview)) as Preview;
  assert.deepEqual(preview.effects[0].changes.map(change => change.before), [
    {state: 'present', value: {Location__Latitude__s: '37.500000000000000',
      Location__Longitude__s: '-122.250000000000000'}}]);
  assert.deepEqual(preview.effects[0].changes.map(change => change.after.value), [
    {Location__Latitude__s: rows[0].latitude, Location__Longitude__s: rows[0].longitude}]);
});


test('approved Address component writes preserve original values and physical PATCH text', async t => {
  for (const custom of [false, true]) {
    const fields = custom ? ['Address__CountryCode__s', 'Address__StateCode__s']
      : ['BillingCity', 'BillingStreet'];
    const original = custom ? ['JP', '13'] : ['東京', 'line 1\nline 2'];
    const installation = await installedEffect(t, {writes: [{
      resource: 'Test_Record__c', kind: 'update', fields}],
    org: {addressFields: true, addressCustom: custom, patchFields: fields}});
    const host = await effectHost(t, installation, join(installation.root, 'host'));
    const [mapping] = host.installed.mappings as [Mappings[number]];
    const document = effectProgram({save: {update: {
      target: mapping.target, mapping: mapping.mappingRef, from: {result: 'rows'},
      id: 'id', set: {[fields[0]]: {field: 'first'}, [fields[1]]: {field: 'second'}}}}},
    [{id: ids[0], first: original[0], second: original[1]}],
    {id: {type: 'string', nullable: false}, first: {type: 'string', nullable: false},
      second: {type: 'string', nullable: false}});
    const {started} = await host.run(document, `address-components-${custom}`);
    assert.equal((started as Started).value.status, 'published');
    const expected = custom ? '{"Address__CountryCode__s":"JP","Address__StateCode__s":"13"}'
      : '{"BillingCity":"東京","BillingStreet":"line 1\\nline 2"}';
    assert.deepEqual(writesOf(installation.org).map(item => item.body), [expected]);
    const preview = JSON.parse(host.control.effectComputationPreviewWire((host.outcomes[0]!.stage as Captured).preview)) as Preview;
    assert.deepEqual(preview.effects[0].changes.map(change => change.before), [
      {state: 'present', value: custom ? {Address__CountryCode__s: 'JP', Address__StateCode__s: '13'}
        : {BillingCity: 'old city', BillingStreet: 'old street'}}]);
    assert.deepEqual(preview.effects[0].changes.map(change => change.after.value), [
      {[fields[0]]: original[0], [fields[1]]: original[1]}]);
  }
});
