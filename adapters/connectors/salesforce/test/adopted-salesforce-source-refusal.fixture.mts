import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {readFile, writeFile} from 'node:fs/promises';
import {basename, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {TestContext} from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {localSqliteCombinedFormat} from '../../../store-local/local-sqlite-format.generated.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import type {RunReference} from '../../../../packages/sdk/index.mjs';
import type {RunState} from '../../../../packages/sdk/index.mjs';
import type {InstallationOptions, Setup, SourceTransport} from './standard-host.integration.test.mjs';

type Client = Awaited<ReturnType<Setup['openAdopted']>>['client'];
type ColdRead = (directory: string, ref: RunReference, submissionRef: ReturnType<Client['newSubmission']>) =>
  Promise<Readonly<{pid: number; observed: unknown}>>;

function sourceClaims(directory: string) {
  const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
  const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    return journal.prepare(`
      SELECT namespace, claim_key, ordinal FROM actql_claims
      WHERE namespace GLOB 'native-credential-use:*'
      ORDER BY namespace, ordinal
    `).all();
  } finally {
    journal.close();
  }
}

export async function assertAdoptedSalesforceLocatorRefusal(t: TestContext, transport: SourceTransport,
  installation: (t: TestContext, options: InstallationOptions) => Promise<Setup>, program: string, coldRead: ColdRead) {
  let directory: string | undefined;
  let firstPageClaims: ReturnType<typeof sourceClaims> | undefined;
  const setup = await installation(t, {
    queryPageSize: 1,
    queryResponse(page) {
      if (page.done) return page;
      assert.ok(directory);
      assert.equal(firstPageClaims, undefined);
      firstPageClaims = sourceClaims(directory);
      return {...page, nextRecordsUrl: '/services/data/v62.0/query/01gFIXTURE1?unexpected=1'};
    },
  });
  await setup.publish();
  ({directory} = await setup.adopt());
  const before = sourceClaims(directory);
  const opened = await setup.openAdopted(transport);
  const submissionRef = opened.client.newSubmission({nonce: 'salesforce-invalid-locator'});
  const run = await opened.client.startSource(program, {format: 'json', submissionRef});
  const state = await run.wait({signal: AbortSignal.timeout(12_000)});

  assert.equal(state.status, 'failed', JSON.stringify(state));
  assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_INVALID_RESPONSE');
  assert.equal(state.control?.physical_stop, 'confirmed');
  assert.equal(state.result_available, false);
  await assert.rejects(run.result('records').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  assert.equal(setup.queries().length, 1);
  assert.equal(new URL(setup.queries()[0]!.path!, setup.org.origin).pathname, '/services/data/v62.0/query');
  const admission = await opened.client.lookupSubmission(submissionRef);
  assert.equal(admission.kind, 'ready');
  assert.deepEqual(admission.admission.ref, run.ref);
  await opened.close();

  const claimed = sourceClaims(directory);
  assert.ok(firstPageClaims);
  assert.ok(firstPageClaims.length > before.length);
  assert.deepEqual(claimed, firstPageClaims);
  const sent = setup.org.seen.length;
  const cold = await setup.openAdopted(transport === 'local' ? 'https' : 'local');
  try {
    assert.deepEqual(await cold.client.lookupSubmission(submissionRef), admission);
    const original = await cold.client.attach(run.ref);
    assert.deepEqual(original.ref, run.ref);
    assert.deepEqual(await original.status(), state);
    await assert.rejects(original.result('records').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  } finally {
    await cold.close();
  }
  const reopened = await coldRead(directory, run.ref, submissionRef);
  assert.deepEqual(reopened.observed, {ref: run.ref, submission: admission, state, checkpoints: []});
  assert.deepEqual(sourceClaims(directory), claimed);
  assert.equal(setup.org.seen.length, sent);
  t.diagnostic(`invalid locator, distinct PID ${reopened.pid}, confirmed stop, additional claims and requests 0`);
}

export async function assertAdoptedSalesforcePageAuthority(t: TestContext,
  installation: (t: TestContext, options: InstallationOptions) => Promise<Setup>, program: string, coldRead: ColdRead) {
  let revokeAfterResponse: (() => void) | undefined;
  const setup = await installation(t, {
    queryPageSize: 2,
    queryResponse(page) {
      assert.equal(page.done, false);
      assert.ok(page.nextRecordsUrl);
      return page;
    },
    onQuery() { revokeAfterResponse?.(); },
  });
  await setup.publish();
  const {directory, account} = await setup.adopt();
  const before = sourceClaims(directory);
  const original = JSON.parse(account.toString('utf8')) as {entries: Array<{entry_id: string; outcome: string}>};
  const source = original.entries.find(entry => entry.entry_id === 'vendor-0-read');
  assert.equal(source?.outcome, 'allow');
  const denied = Buffer.from(canonicalJson({...original, entries: original.entries.map(entry =>
    entry === source ? {...entry, outcome: 'deny'} : entry)}));
  let current = account;
  let firstPage: ReturnType<typeof sourceClaims> | undefined;
  let sent: number | undefined;
  revokeAfterResponse = () => {
    assert.equal(firstPage, undefined);
    firstPage = sourceClaims(directory);
    sent = setup.org.seen.length;
    current = denied;
  };
  const {client, close} = await setup.openAdoptedHttps({currentAccount: () => current});
  const submissionRef = client.newSubmission({nonce: 'salesforce-page-authority'});
  const run = await client.startSource(program, {format: 'json', submissionRef});
  const terminal = await run.wait({signal: AbortSignal.timeout(12_000)});
  assert.ok(firstPage);
  assert.ok(firstPage.length > before.length);
  assert.equal(setup.queries().length, 1);
  assert.equal(terminal.status, 'failed', JSON.stringify(terminal));
  assert.equal(terminal.terminal_error?.code, 'ACTQL_E_ACCOUNT_DENIED');
  assert.equal(terminal.control?.physical_stop, 'confirmed');
  assert.equal(terminal.result_available, false);
  await assert.rejects(run.result('records').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  const admission = await client.lookupSubmission(submissionRef);
  assert.equal(admission.kind, 'ready');
  assert.deepEqual(admission.admission.ref, run.ref);
  await close();

  const cold = await setup.openAdoptedHttps({currentAccount: denied});
  try {
    assert.deepEqual(await cold.client.lookupSubmission(submissionRef), admission);
    const saved = await cold.client.attach(run.ref);
    assert.deepEqual(await saved.status(), terminal);
    await assert.rejects(saved.result('records').all(), {code: 'ResultUnavailable', rowsYielded: 0});
  } finally {
    await cold.close();
  }
  const reopened = await coldRead(directory, run.ref, submissionRef);
  assert.deepEqual(reopened.observed, {ref: run.ref, submission: admission, state: terminal, checkpoints: []});
  assert.equal(setup.org.seen.length, sent);
  assert.deepEqual(sourceClaims(directory), firstPage);
  t.diagnostic(`read revoked after first reply, distinct PID ${reopened.pid}, confirmed stop, additional claims and requests 0`);
}

export async function assertAdoptedSalesforcePageSite(t: TestContext,
  installation: (t: TestContext, options: InstallationOptions) => Promise<Setup>, program: string,
  coldRead: ColdRead, field: 'siteGeneration' | 'connectionRevision' | 'credentialKeyId',
  replacement: string | number) {
  let changeAfterResponse: (() => void) | undefined;
  const setup = await installation(t, {queryPageSize: 2, onQuery: () => changeAfterResponse?.()});
  await setup.publish();
  const {directory} = await setup.adopt();
  const path = join(directory, 'source', basename(setup.sitePath));
  const original = await readFile(path);
  const selected = JSON.parse(original.toString('utf8')) as Record<string, unknown>;
  assert.notEqual(selected[field], replacement);
  let firstPageClaims: ReturnType<typeof sourceClaims> | undefined;
  let sent = 0;
  changeAfterResponse = () => {
    assert.equal(firstPageClaims, undefined);
    assert.equal(setup.queries().length, 1);
    firstPageClaims = sourceClaims(directory);
    sent = setup.org.seen.length;
    writeFileSync(path, JSON.stringify({...selected, [field]: replacement}));
  };
  const opened = await setup.openAdoptedHttps();
  const submissionRef = opened.client.newSubmission({nonce: 'salesforce-page-site-original'});
  let ref: RunReference;
  let terminal: RunState;
  try {
    const run = await opened.client.startSource(program, {format: 'json', submissionRef});
    ref = run.ref;
    // Observe the exact saved Run while the selected Site is still changed.
    // A public status refusal does not establish the absence of a publication.
    const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
    const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
    try {
      const state = journal.prepare(`
        SELECT json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.state') AS wire
        FROM actql_records WHERE namespace = 'client_submitted_intents'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_state_original'), '$.run_definition_cid') = ?
      `);
      const deadline = AbortSignal.timeout(12_000);
      let wire = state.get(ref.runDefinitionCid)?.wire;
      while (typeof wire !== 'string') {
        await delay(10, undefined, {signal: deadline});
        wire = state.get(ref.runDefinitionCid)?.wire;
      }
      terminal = JSON.parse(wire) as RunState;
      assert.equal(terminal.status, 'failed');
      assert.equal(terminal.terminal_error?.code, 'ACTQL_E_SOURCE_CREDENTIAL_DENIED');
      assert.equal(terminal.control?.physical_stop, 'confirmed');
      assert.equal(terminal.result_available, false);
      assert.equal(journal.prepare("SELECT COUNT(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()?.count, 0);
    } finally {journal.close();}
    assert.ok(firstPageClaims);
    assert.deepEqual(sourceClaims(directory), firstPageClaims);
    assert.equal(setup.queries().length, 1);
    assert.equal(setup.org.seen.length, sent);
  } finally {
    await writeFile(path, original);
    await opened.close();
  }
  const cold = await coldRead(directory, ref, submissionRef);
  const observed = cold.observed as {ref: RunReference; submission: {
    kind: string; submissionRef: typeof submissionRef; admission: {ref: RunReference};
  }; state: RunState; checkpoints: unknown};
  assert.deepEqual(observed.ref, ref);
  assert.equal(observed.submission.kind, 'ready');
  assert.deepEqual(observed.submission.submissionRef, submissionRef);
  assert.deepEqual(observed.submission.admission.ref, ref);
  assert.deepEqual(observed.state, terminal);
  assert.deepEqual(observed.checkpoints, []);
  assert.deepEqual(sourceClaims(directory), firstPageClaims);
  assert.equal(setup.org.seen.length, sent);
  t.diagnostic(`confirmed stop on the original Run, distinct PID ${cold.pid}, additional claims and requests 0`);
}
