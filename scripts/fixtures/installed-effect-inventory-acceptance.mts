// An adopted HTTPS Host and independent GitHub HTTPS responder exercise the
// same signed Effect lifecycle in source, packed, OTel, and CLI consumers.
import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign} from 'node:crypto';
import {mkdir, mkdtemp, readFile, realpath, rm, stat, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {fixtureCertificates, openHttpsExchangeFixture} from '../../adapters/site-node/https-exchange-fixture.mjs';
import {commentSends, graphqlRoute} from '../../adapters/connectors/github/test/github-graphql.fixture.mjs';

import type {AddressInfo} from 'node:net';
import type {Client, Execution, RunReference, SignedCheckpointAnswer, SubmissionReference, connect} from '../../packages/sdk/index.mjs';
import type {publishEffect} from '@actql/local-node';
import type {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import type {EffectInventoryAdoption, EffectInventoryAdopted, EffectInventoryReviewer} from './native-github-effect-inventory-adoption.mjs';

type CheckpointSummary = Awaited<ReturnType<Client['checkpoints']>>['items'][number];
type Signer = {keyId: string; reviewerId: string; authorityScopeCid: string; sign(bytes: Uint8Array): Uint8Array};
type CliConnection = {endpoint: string; caPath: string; token: string};
type CliHandoff = Readonly<{
  sign(checkpoint: CheckpointSummary, signer: Signer): Promise<SignedCheckpointAnswer>;
  resolve(options: CliConnection & {answer: SignedCheckpointAnswer}): Promise<unknown>;
  observe(options: CliConnection & {runRef: RunReference; operation: 'status' | 'read'}): Promise<unknown>;
}>;
type AcceptancePorts = Readonly<{
  connect: typeof connect;
  openInstalledRemoteHttpHost: typeof openInstalledRemoteHttpHost;
  publishEffect: typeof publishEffect;
  setup: string;
} & ({program: PackedEffectInventoryProgram; cliHandoff?: never} | {program: 'reviewer-handoff'; cliHandoff: CliHandoff})>;
export const effectInventoryPrograms = [
  'alpha-both-positions', 'beta-both-positions',
  'missing-mapping-refusal', 'foreign-mapping-refusal', 'mixed-multistage-approved', 'waiting-cancellation',
  'lost-reply', 'singular-control', 'reviewer-metadata',
] as const;
export type PackedEffectInventoryProgram = typeof effectInventoryPrograms[number] | 'forward-alpha' |
  'lost-reply-with-applied-peer' | 'immediate-lost-reply-with-applied-peer';
export const effectObservationPrograms = [
  'forward-alpha', 'waiting-cancellation', 'lost-reply',
] as const satisfies readonly PackedEffectInventoryProgram[];
export function isEffectInventoryProgram(name: string): name is PackedEffectInventoryProgram {
  return name === 'forward-alpha' || name === 'lost-reply-with-applied-peer' ||
    name === 'immediate-lost-reply-with-applied-peer' || effectInventoryPrograms.some(program => program === name);
}
type CapturedRow = Readonly<{node_id: string; comment: string}>;
type Mapping = Readonly<{target: unknown; mappingRef: string}>;
type SavedRun = Readonly<{submissionRef: SubmissionReference; runRef: RunReference; runId: string}>;
type Provider = Readonly<{name: string; owner: string; repositoryId: string; databaseId: number; subjectId: string; number: number}>;

const terminal = ['succeeded', 'failed', 'needs_reconciliation', 'cancelled'];
const ownerToken = 'synthetic-owner-token';
const reviewerToken = 'synthetic-reviewer-token';
const foreignReviewer = 'inventory-reviewer-principal';
const metadataReader = 'inventory-preview-reader';
const outsider = 'inventory-unselected-peer';
const deniedReader = 'inventory-preview-reader-without-run-read';
const alpha = {name: 'alpha', owner: 'alpha-org', repositoryId: 'R_ALPHA', databaseId: 4101, subjectId: 'I_ALPHA', number: 7};
const beta = {name: 'beta', owner: 'beta-org', repositoryId: 'R_BETA', databaseId: 4202, subjectId: 'I_BETA', number: 9};
const canonical = (value: unknown) => JSON.stringify(value, function (_key, member) {
  return member !== null && typeof member === 'object' && !Array.isArray(member)
    ? Object.fromEntries(Object.keys(member).sort().map(key => [key, member[key]]))
    : member;
});

async function waitingEffect(execution: Execution, confirmed = false) {
  for (let attempt = 0; attempt < 400; attempt++) {
    const state = await execution.status();
    if (terminal.includes(state.status)) assert.fail(JSON.stringify(state));
    if (state.status === 'waiting_checkpoint' && (!confirmed || state.control?.physical_stop === 'confirmed')) {
      assert.equal(state.checkpoint?.kind, 'effect_set');
      return state;
    }
    await new Promise(resolve => setTimeout(resolve, 25));
  }
  throw new Error('InstalledEffectInventoryWaitingTimeout');
}

function program(mappings: readonly Mapping[], rows: readonly CapturedRow[], multistage = false) {
  const values = {inputs: {}, steps: [{values: {schema: {
    node_id: {type: 'string', nullable: false}, comment: {type: 'string', nullable: false}}, rows}, as: 'selected'}],
  results: {rows: {from: 'selected', fields: ['node_id', 'comment']}}};
  const effects = Object.fromEntries(mappings.map((mapping, index) => [index === 0 ? 'comment' : `comment_${index}`,
    {create: {target: mapping.target, mapping: mapping.mappingRef, from: {result: 'rows'}}}]));
  const source = {...values, id: 'source', effects};
  return JSON.stringify({version: 'actql/0.1', id: 'effect-inventory',
    stages: multistage ? [{...values, id: 'prelude'}, source] : [source],
    results: {answer: {from: {stage: 'source', result: 'rows'}}}});
}

async function original(client: Client, saved: SavedRun) {
  const lookup = await client.lookupSubmission(saved.submissionRef);
  assert.equal(lookup.kind, 'ready', JSON.stringify(lookup));
  assert.deepEqual(lookup.admission.ref, saved.runRef);
  assert.deepEqual(lookup.submissionRef, saved.submissionRef);
  return client.attach(saved.runRef);
}

// The installed consumer receives only the public fixture and responders. The
// checkout-side child uses the selected package's Native artifact and the
// existing finite operator authoring helper. It has no role in public I/O.
async function nativeAdoption(setup: string, input: EffectInventoryAdoption): Promise<EffectInventoryAdopted> {
  const {stdout} = await promisify(execFile)(process.execPath, [setup, JSON.stringify(input)],
    {encoding: 'utf8', timeout: 30_000});
  return JSON.parse(stdout);
}

type ResolveEffectSecret = (scope: {siteKey: string; resourceOrigin: string; namespaceId: string;
  connectorRegistration: string}) => Promise<string>;
type Site = Omit<Awaited<ReturnType<typeof openInventoryProvider>>, 'api' | 'originals' | 'resolveEffectSecret'> & {
  withClient<Value>(use: (client: Client, connection: CliConnection) => Promise<Value>): Promise<Value>;
  signer: Omit<Signer, 'authorityScopeCid'>;
  reviewer?: Omit<Signer, 'authorityScopeCid'>;
  reopenOriginal(): Promise<void>;
  verifyCold(saved: SavedRun, expected: ColdEffectOutcome, markers: readonly string[]): Promise<{receipts: string[]; separateProcess: boolean; mode: 'local'}>;
  suspendAfterApproval(checkpoint: CheckpointSummary): void;
  starts(): readonly RunReference[];
  setReviewerResolveCurrent(allowed: boolean): void;
};

async function openInventoryProvider(publishEffect: AcceptancePorts['publishEffect'],
  root: string, provider: Provider, loseReply: boolean) {
  const state = {repositories: new Map([[provider.repositoryId, {databaseId: provider.databaseId,
    nameWithOwner: `${provider.owner}/${provider.name}`, issues: []}]]), names: new Map([[`${provider.owner}/${provider.name}`, provider.repositoryId]]),
  subjects: new Map([[provider.subjectId, {type: 'Issue', repository: provider.repositoryId, number: provider.number}]]),
  comments: [] as {subjectId: string; body: string; fullDatabaseId: string}[]};
  const api = await openHttpsExchangeFixture(undefined, {routes: [graphqlRoute(() => state)],
    faults: loseReply ? [{kind: 'apply-then-lose-reply', method: 'POST', pathname: '/graphql', bodyIncludes: 'beta lost reply'}] : []});
  try {
    const directory = join(root, provider.name);
    await mkdir(directory, {mode: 0o700});
    const sitePath = join(directory, 'site.json'), publicationPath = join(directory, 'publication.json');
    const effectProfilePath = join(directory, 'effect.json'), journalRoot = join(directory, 'credential-journal');
    const keyPath = join(directory, 'credential.key');
    await writeFile(keyPath, generateKeyPairSync('ed25519').privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
    const providerConnection = `github:${new URL(api.origin).host}/${provider.owner}/${provider.name}`;
    const accountConfigurationWire = canonical({version: 'actql-execution-account-config/0.1', account_id: 'effect-inventory-publisher',
      entries: [{entry_id: 'target-read', outcome: 'allow', exclusions: [], principal: {any_of: [userInfo().username]},
        connection: {any_of: [providerConnection]}, resource: {any_of: ['issue_comments', 'issues']}, operation: {any_of: ['read']}}]});
    await writeFile(sitePath, canonical({version: 'actql-installed-github-site/0.1', apiOrigin: api.origin,
      owner: provider.owner, repo: provider.name, namespaceId: `namespace-${provider.name}`,
      environment: 'test', siteKey: `site-${provider.name}`, siteGeneration: 1,
      credentialAuthorityId: 'inventory-issuer', credentialKeyId: `key-${provider.name}`,
      credentialPrivateKeyPath: keyPath, journalRoot, caPath: api.caPath,
      tokenEnvironment: `ACTQL_SYNTHETIC_${provider.name.toUpperCase()}_TOKEN`}));
    await writeFile(effectProfilePath, canonical({version: 'actql-installed-github-effect/0.1', siteProfilePath: sitePath,
      publicationPath, connectorId: `gh-${provider.name}`, accountConfigurationWire,
      writes: [{resource: 'issue_comments', sources: [
        {target: 'subject_id', field: 'node_id', null_behavior: 'reject'},
        {target: 'body', field: 'comment', null_behavior: 'reject'}]}]}));
    let secrets = 0;
    const resolveEffectSecret: ResolveEffectSecret = async scope => {
      assert.equal(scope.siteKey, `site-${provider.name}`);
      assert.equal(scope.resourceOrigin, api.origin);
      assert.equal(scope.namespaceId, `namespace-${provider.name}`);
      assert.equal(scope.connectorRegistration, 'github');
      secrets++;
      return `synthetic-ephemeral-${provider.name}-token`;
    };
    const observation = () => ({requests: api.seen().length, secrets, sends: commentSends(api).length});
    const publication = await publishEffect({directory: join(directory, 'publisher'), effectProfilePath, resolveEffectSecret});
    assert.ok(publication && typeof publication === 'object' && 'mappings' in publication && Array.isArray(publication.mappings));
    assert.equal(publication.mappings.length, 1);
    const [published] = publication.mappings;
    assert.ok(published && typeof published.mappingRef === 'string' && typeof published.mappingCid === 'string');
    const mapping: Mapping = {target: published.target, mappingRef: published.mappingRef};
    const mappingCid: string = published.mappingCid;
    assert.deepEqual(observation(), {requests: 1, secrets: 1, sends: 0});
    const journal = await stat(join(journalRoot, 'connector-publication.sqlite3'));
    const assertSend = (offset: number, body: string) => {
      const sent = commentSends(api).slice(offset).map(request => request.variables);
      assert.equal(sent.length, 1);
      const marker = /\n\n<!-- actql:effect:(sha256:[0-9a-f]{64}) -->$/u.exec(sent[0].body);
      assert.ok(marker, 'the physical body retains its Common request marker');
      assert.deepEqual({...sent[0], body: sent[0].body.slice(0, marker.index)}, {subjectId: provider.subjectId, body});
      assert.deepEqual(state.comments.slice(offset), [{subjectId: provider.subjectId,
        body: sent[0].body, fullDatabaseId: String(1000 + offset)}]);
      return marker[1];
    };
    return {api, originals: {name: provider.name, sitePath, effectProfilePath, publicationPath}, provider,
      mapping, mappingCid, journalIdentity: `${journal.dev}:${journal.ino}`, observation, resolveEffectSecret, assertSend,
      unconsumedFaults: api.remainingFaults};
  } catch (failure) {
    await api.close();
    throw failure;
  }
}

type ColdEffectOutcome = Readonly<{status: 'succeeded'; rows: readonly CapturedRow[]}> |
  Readonly<{status: 'needs_reconciliation'}>;
type ColdRead = Readonly<{directory: string; saved: SavedRun; expected: ColdEffectOutcome}>;

function publishedMembers(directory: string, ref: RunReference) {
  const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const heads = journal.prepare(`SELECT record_key FROM actql_records WHERE namespace = 'public_index'
      AND json_extract(CAST(body AS TEXT), '$[0]') = 'committed-publication-head-v1'
      AND json_extract(CAST(body AS TEXT), '$[1][0]') = ?
      AND json_extract(CAST(body AS TEXT), '$[1][1]') = ?
      AND json_extract(CAST(body AS TEXT), '$[1][2]') = ?`).all(ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid);
    assert.equal(heads.length, 1);
    // A row shared by two Mappings can carry the same DispatchKey. Bind each
    // physical marker to the original dispatch and its own member receipt.
    const receipts = journal.prepare(`SELECT r.record_key, r.body, json_extract(CAST(d.body AS TEXT), '$.dispatch_key') AS marker
      FROM actql_records AS r JOIN actql_records AS d ON d.namespace = 'client_effect_ledger_entries'
        AND json_extract(CAST(d.body AS TEXT), '$.self_cid') = json_extract(CAST(r.body AS TEXT), '$.dispatch_entry_cid')
        AND json_extract(CAST(d.body AS TEXT), '$.effect_preview_cid') = json_extract(CAST(r.body AS TEXT), '$.effect_preview_cid')
      JOIN actql_records AS run ON run.namespace = 'client_runs'
        AND run.record_key = json_extract(CAST(d.body AS TEXT), '$.logical_request_scope_cid')
      WHERE r.namespace = 'client_effect_row_receipt'
        AND json_extract(json_extract(CAST(run.body AS TEXT), '$.request'), '$.authority_scope_cid') = ?
        AND json_extract(json_extract(CAST(run.body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
      ORDER BY r.record_key`).all(ref.authorityScopeCid, ref.runDefinitionCid).map(({record_key, body, marker}) => {
      assert(body instanceof Uint8Array && typeof record_key === 'string' && typeof marker === 'string');
      const receipt = JSON.parse(Buffer.from(body).toString('utf8'));
      assert.equal(receipt.typed_outcome.state, 'applied');
      assert.equal(receipt.receipt_cid, record_key);
      return {receipt, cid: record_key, marker};
    });
    assert.equal(receipts.length, 2);
    assert.equal(receipts[0].receipt.effect_preview_cid, receipts[1].receipt.effect_preview_cid);
    for (const key of ['receipt_cid', 'effect_member_preview_cid', 'dispatch_entry_cid', 'credential_use_cid']) {
      const values = receipts.map(({receipt}) => receipt[key]);
      for (const value of values) assert.match(value, /^sha256:[0-9a-f]{64}$/u);
      assert.equal(new Set(values).size, 2, key);
    }
    return {receipts: receipts.map(row => row.cid), markers: receipts.map(row => row.marker).sort()};
  } finally { journal.close(); }
}

function partiallyAppliedMembers(directory: string, ref: RunReference) {
  const journal = new DatabaseSync(join(directory, 'state', 'client.sqlite3'), {readOnly: true});
  try {
    const history = journal.prepare(`SELECT entry.record_key AS key, entry.revision,
        CAST(entry.body AS TEXT) AS entry
      FROM actql_records AS entry JOIN actql_records AS run ON run.namespace = 'client_runs'
        AND run.record_key = json_extract(CAST(entry.body AS TEXT), '$.logical_request_scope_cid')
      WHERE entry.namespace = 'client_effect_ledger_entries'
        AND json_extract(json_extract(CAST(run.body AS TEXT), '$.request'), '$.authority_scope_cid') = ?
        AND json_extract(json_extract(CAST(run.body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?
      ORDER BY entry.record_key`).all(ref.authorityScopeCid, ref.runDefinitionCid);
    const entries = history.map(({entry}) => {
      assert(typeof entry === 'string');
      return JSON.parse(entry);
    });
    assert.equal(entries.length, 6, 'Each original member has exactly one Prepared, Dispatching, and final Entry');
    const byState = (state: 'unknown' | 'applied') => {
      const heads = entries.filter(entry => entry.state === state);
      assert.equal(heads.length, 1, state);
      const [head] = heads;
      const dispatch = entries.find(entry => entry.self_cid === head.prior_entry_cid);
      const prepared = entries.find(entry => entry.self_cid === dispatch?.prior_entry_cid);
      assert.equal(dispatch?.state, 'dispatching');
      assert.equal(prepared?.state, 'prepared');
      assert.equal(prepared.prior_entry_cid, null);
      for (const key of ['logical_request_scope_cid', 'logical_item_locator_cid', 'original_membership_cid',
        'effect_preview_cid', 'dispatch_key']) {
        assert.equal(dispatch[key], head[key], key);
        assert.equal(prepared[key], head[key], key);
      }
      assert.deepEqual([prepared.attempt_sequence, dispatch.attempt_sequence, head.attempt_sequence], [0, 1, 1]);
      return {head, dispatch};
    };
    const unknown = byState('unknown');
    const applied = byState('applied');
    assert.notEqual(unknown.head.original_membership_cid, applied.head.original_membership_cid);
    assert.notEqual(unknown.head.logical_item_locator_cid, applied.head.logical_item_locator_cid);
    assert.equal(unknown.head.effect_preview_cid, applied.head.effect_preview_cid);
    assert.equal(unknown.head.outcome_receipt_cid, null);
    const receipts = journal.prepare(`SELECT record_key AS key, revision, CAST(body AS TEXT) AS receipt
      FROM actql_records WHERE namespace = 'client_effect_row_receipt'
        AND json_extract(CAST(body AS TEXT), '$.dispatch_entry_cid') IN (?, ?)
      ORDER BY record_key`).all(unknown.dispatch.self_cid, applied.dispatch.self_cid);
    assert.equal(receipts.length, 1, 'Only the applied peer has a row receipt');
    const [row] = receipts;
    assert(typeof row.key === 'string' && typeof row.receipt === 'string');
    const receipt = JSON.parse(row.receipt);
    assert.match(row.key, /^sha256:[0-9a-f]{64}$/u);
    assert.equal(row.key, applied.head.outcome_receipt_cid);
    assert.equal(row.key, receipt.receipt_cid);
    assert.equal(receipt.dispatch_entry_cid, applied.dispatch.self_cid);
    assert.equal(receipt.effect_preview_cid, applied.head.effect_preview_cid);
    assert.equal(receipt.typed_outcome.state, 'applied');
    const digest = createHash('sha256').update(JSON.stringify({history, receipts})).digest('hex');
    return {receipts: [row.key], markers: [unknown.dispatch.dispatch_key, applied.dispatch.dispatch_key], digest};
  } finally { journal.close(); }
}

// Read the HTTPS Run through the installed Local SDK in another process.
// It has the same adopted operator and no provider credentials to lend.
async function coldRead({directory, saved, expected}: ColdRead) {
  const {connect} = await import('@actql/node');
  let requests = 0;
  const client = await connect({mode: 'local', durability: 'durable', installation: {directory,
    resolveEffectSecret: async () => {requests++; throw new Error('UnexpectedColdCredential'); }}});
  try {
    const run = await original(client, saved);
    const status = await run.status();
    assert.equal(status.run_id, saved.runId);
    assert.equal(status.status, expected.status);
    if (expected.status === 'succeeded') assert.deepEqual(await run.result('answer').all(), expected.rows);
    else {
      assert.deepEqual(status.next_action, {effects: ['comment'], kind: 'reconcile'});
      assert.equal(status.result_available, false);
    }
  } finally { await client.close(); }
  assert.equal(requests, 0);
  const evidence = expected.status === 'succeeded' ? publishedMembers : partiallyAppliedMembers;
  return {pid: process.pid, evidence: evidence(directory, saved.runRef)};
}

if (process.argv[1] === fileURLToPath(import.meta.url) && process.argv[2] === '--cold-read') {
  process.stdout.write(JSON.stringify(await coldRead(JSON.parse(process.argv[3]))));
}

async function withInventorySites<Value>({connect, openInstalledRemoteHttpHost, publishEffect, setup, program}: AcceptancePorts,
  root: string, providers: readonly Provider[], tls: Awaited<ReturnType<typeof fixtureCertificates>>,
  loseReply: boolean, review: boolean, plural: boolean,
  runSites: (sites: readonly Site[], selectedFiles: readonly string[],
    oppositeOrder: () => Promise<readonly Site[]>) => Promise<Value>) {
  const opened: Awaited<ReturnType<typeof openInventoryProvider>>[] = [];
  const priorHome = process.env.HOME;
  try {
    for (const provider of providers) opened.push(await openInventoryProvider(publishEffect, root, provider, loseReply && provider.name === beta.name));
    assert.equal(new Set(opened.map(site => site.journalIdentity)).size, providers.length, 'each Site retains its own credential journal');
    assert.equal(new Set(opened.map(site => site.mapping.mappingRef)).size, providers.length);
    assert.equal(new Set(opened.map(site => site.mappingCid)).size, providers.length);
    const artifactDirectory = fileURLToPath(new URL('./_build/local-runtime', import.meta.resolve('@actql/local-node')));
    const metadataMode = program === 'reviewer-metadata';
    const reviewerKeys = review ? generateKeyPairSync('ed25519') : undefined;
    const reviewerOriginal: EffectInventoryReviewer | undefined = reviewerKeys && {
      principal: foreignReviewer, publicKey: reviewerKeys.publicKey.export({type: 'spki', format: 'pem'}).toString(),
      keyId: 'inventory-reviewer-key', reviewerId: 'inventory-reviewer', mayResolve: !metadataMode,
    };
    const installed = plural ? opened : opened.filter(site => site.provider === alpha);
    const reviewReaders = metadataMode ? [metadataReader, deniedReader] : review ? [foreignReviewer] : undefined;
    const metadataReadPrincipals = metadataMode ? [metadataReader, outsider] : undefined;
    async function install(directory: string, ordered: typeof installed) {
      const input: EffectInventoryAdoption = {directory, sites: ordered.map(site => site.originals),
        artifactDirectory, reviewer: reviewerOriginal, reviewReaders, metadataReadPrincipals,
        ...(program === 'immediate-lost-reply-with-applied-peer' && {effectPermission: 'allow'})};
      const selected = await nativeAdoption(setup, input);
      async function reopenOriginal() {
        if (!plural) return;
        const reopened = await nativeAdoption(setup, {...input, reopen: true});
        assert.deepEqual(reopened, selected, 'Cold adoption retains the original installation and owner');
      }
      const starts: RunReference[] = [];
      process.env.HOME = selected.operatorHome;
      const account = await readFile(selected.accountPath);
      const readOnlyAccount = JSON.parse(account.toString('utf8'));
      const reviewerAccess = readOnlyAccount.entries.find((entry: {entry_id: string}) => entry.entry_id === 'inventory-reviewer-run');
      if (reviewerAccess) reviewerAccess.operation.any_of = ['read'];
      const revokedReviewerAccount = Buffer.from(canonical(readOnlyAccount));
      let reviewerResolveCurrent = true;
      const key = createPrivateKey(await readFile(join(selected.directory, 'state', 'local-signing-key.pem')));
      const rawKey = createPublicKey(key).export({type: 'spki', format: 'der'}).subarray(-32);
      const keyId = 'sha256:' + createHash('sha256').update(canonical({algorithm: 'ed25519', public_key: rawKey.toString('base64'),
        version: 'actql-local-signing-public-key/0.1'})).digest('hex');
      const signer = {keyId, reviewerId: selected.principal, sign: (bytes: Uint8Array) => sign(null, bytes, key)};
      const reviewer = reviewerKeys && reviewerOriginal ? {keyId: reviewerOriginal.keyId,
        reviewerId: reviewerOriginal.reviewerId, sign: (bytes: Uint8Array) => sign(null, bytes, reviewerKeys.privateKey)} : undefined;
      const resolveEffectSecret: ResolveEffectSecret = scope => {
        const original = ordered.find(site => scope.siteKey === `site-${site.provider.name}`);
        assert.ok(original, 'the credential request selects an installed Site');
        return original.resolveEffectSecret(scope);
      };
      let suspendAfter: string | undefined;
      function suspendAfterApproval(checkpoint: CheckpointSummary) {
        suspendAfter = checkpoint.checkpointCid;
      }
      function approvedOriginal() {
        if (!suspendAfter) return false;
        // A second read sees only the committed approval. Withhold the current
        // account for subsequent Work until this Host has returned its lease.
        const journal = new DatabaseSync(join(selected.directory, 'state', 'client.sqlite3'), {readOnly: true});
        try {
          return journal.prepare(`SELECT 1 FROM actql_records
            WHERE namespace = 'client_runs'
              AND json_extract(json_extract(json_extract(CAST(body AS TEXT), '$.checkpoint'), '$.checkpoint'),
                '$.checkpoint_cid') = ?
              AND json_extract(json_extract(CAST(body AS TEXT), '$.checkpoint'), '$.resolution_cid') IS NOT NULL`
          ).get(suspendAfter) !== undefined;
        } finally { journal.close(); }
      }
      async function withClient<T>(use: (client: Client, connection: CliConnection) => Promise<T>) {
        const beforeOpen = opened.map(site => site.observation());
        const accountSubjects = [selected.principal, ...(review ? [foreignReviewer] : []),
          ...(metadataMode ? [metadataReader, outsider, deniedReader] : [])];
        const host = await openInstalledRemoteHttpHost({directory: selected.directory, resolveEffectSecret,
          authenticate(header) {
            if (header === `Bearer ${ownerToken}`) return selected.principal;
            if (header === `Bearer ${reviewerToken}`) return foreignReviewer;
            if (metadataMode && header?.startsWith('Bearer ')) {
              const peer = header.slice('Bearer '.length);
              if (accountSubjects.includes(peer) && peer !== selected.principal && peer !== foreignReviewer) return peer;
            }
          }, authorization: {principal: selected.principal, connection: selected.connection,
            realization: 'source-free-values',
            currentAccount: subject => accountSubjects.includes(subject) && !approvedOriginal()
              ? subject === foreignReviewer && !reviewerResolveCurrent ? revokedReviewerAccount : account
              : undefined,
            observe(operation, {ref}) { if (operation === 'physical_start_reserved') starts.push(ref); }}});
        const server = createServer({key: tls.key, cert: tls.cert}, host.handler);
        try {
          await new Promise<void>((resolve, reject) => {
            server.once('error', reject);
            server.listen(0, '127.0.0.1', resolve);
          });
          const endpoint = `https://127.0.0.1:${(server.address() as AddressInfo).port}/`;
          const client = await connect({mode: 'remote', durability: 'durable', token: ownerToken, endpoint});
          try {
            assert.deepEqual(opened.map(site => site.observation()), beforeOpen);
            return await use(client, {endpoint, caPath: tls.caPath, token: ownerToken});
          } finally { await client.close(); }
        } finally {
          try {
            if (server.listening) {
              server.closeAllConnections();
              await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));
            }
          } finally {
            await host.close();
            suspendAfter = undefined;
          }
        }
      }
      async function verifyCold(saved: SavedRun, expected: ColdEffectOutcome, markers: readonly string[]) {
        const snapshot = expected.status === 'succeeded' ? publishedMembers : partiallyAppliedMembers;
        const before = snapshot(selected.directory, saved.runRef);
        assert.deepEqual(before.markers, expected.status === 'succeeded' ? [...markers].sort() : markers);
        const data: ColdRead = {directory: selected.directory, saved, expected};
        const {stdout} = await promisify(execFile)(process.execPath,
          [fileURLToPath(import.meta.url), '--cold-read', JSON.stringify(data)],
          {encoding: 'utf8', timeout: 30_000});
        const cold = JSON.parse(stdout);
        assert.ok(Number.isSafeInteger(cold.pid) && cold.pid > 0 && cold.pid !== process.pid);
        assert.deepEqual(cold.evidence, before);
        return {receipts: before.receipts, separateProcess: true, mode: 'local' as const};
      }
      const sites = opened.map(({provider, mapping, mappingCid, journalIdentity, observation, assertSend, unconsumedFaults}) =>
        ({provider, mapping, mappingCid, journalIdentity, observation, assertSend, unconsumedFaults, signer, reviewer,
          withClient, reopenOriginal, verifyCold, suspendAfterApproval, starts: () => starts.slice(),
          setReviewerResolveCurrent(allowed: boolean) {reviewerResolveCurrent = allowed;}}));
      return {sites, selectedFiles: selected.selectedFiles};
    }

    const initial = await install(root, installed);
    return await runSites(initial.sites, initial.selectedFiles, async () => {
      // Each adoption pins config.json. Exercise the other order with the same
      // published Sites under a separate signed installation.
      assert.ok(plural);
      const opposite = await install(join(root, 'reverse'), [...installed].reverse());
      assert.deepEqual(opposite.selectedFiles, initial.selectedFiles);
      return opposite.sites;
    });
  } finally {
    if (priorHome === undefined) delete process.env.HOME;
    else process.env.HOME = priorHome;
    for (const site of opened.reverse()) await site.api.close();
  }
}

async function refuse(sites: readonly Site[], foreign: boolean) {
  const site = sites.find(peer => peer.provider === alpha);
  assert.ok(site);
  const before = {starts: site.starts(), providers: sites.map(peer => peer.observation())};
  await site.withClient(async client => {
    const submissionRef = client.newSubmission({nonce: foreign ? 'foreign-mapping' : 'absent-mapping'});
    // Both mappings were published. The foreign case installed only Alpha.
    const mappings = foreign ? sites.map(peer => peer.mapping) :
      [{...site.mapping, mappingRef: 'mapping:gh-absent/issue_comments/create-0000000000000000.v1'}];
    const authored = program(mappings, [{node_id: alpha.subjectId, comment: 'must never be sent'}], foreign);
    await assert.rejects(client.run(authored, {format: 'json', submissionRef}));
    const lookup = await client.lookupSubmission(submissionRef);
    assert.deepEqual(lookup.submissionRef, submissionRef);
    assert.equal('admission' in lookup, false, 'preparation refusal has no Run');
    assert.deepEqual((await client.checkpoints()).items, []);
    assert.ok(lookup.kind === 'not_accepted' || lookup.kind === 'preparation_failed', JSON.stringify(lookup));
    if (foreign) assert.equal(lookup.problem.code, 'ClientProgramRejected');
  }).finally(() => assert.deepEqual({starts: site.starts(), providers: sites.map(peer => peer.observation())}, before,
    'preparation refusal records no start, provider I/O or secret read'));
}

async function begin(site: Site, nonce: string, rows: readonly CapturedRow[], confirmed = false,
  members: readonly Site[] = [site]) {
  const sentBefore = members.map(member => member.observation().sends);
  return site.withClient(async client => {
    const submissionRef = client.newSubmission({nonce});
    const source = program(members.map(member => member.mapping), rows, members.length > 1);
    const execution = await client.run(source, {format: 'json', submissionRef});
    const waiting = await waitingEffect(execution, confirmed);
    assert.deepEqual(members.map(member => member.observation().sends), sentBefore);
    assert.ok(site.starts().some(ref => ref.runDefinitionCid === execution.ref.runDefinitionCid),
      'the accepted Run reached physical start reservation');
    return {submissionRef, runRef: execution.ref, runId: waiting.run_id};
  });
}

async function cancelled(site: Site) {
  const sentBefore = site.observation().sends;
  const saved = await begin(site, 'cancelled-alpha', [{node_id: alpha.subjectId, comment: 'must be cancelled'}], true);
  await site.withClient(async client => {
    const run = await original(client, saved);
    const waiting = await waitingEffect(run, true);
    assert.equal(waiting.control?.cancellation_requested, false);
    await run.cancel();
    assert.equal((await run.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)})).status, 'cancelled');
  });
  const after = site.observation();
  assert.equal(after.sends, sentBefore);
  await site.reopenOriginal();
  await site.withClient(async client => {
    const run = await original(client, saved);
    const state = await run.status();
    assert.equal(state.run_id, saved.runId);
    assert.equal(state.status, 'cancelled');
    assert.equal(state.result_available, false);
  });
  assert.deepEqual(site.observation(), after);
}

async function reviewerMetadata(site: Site, connectClient: typeof connect) {
  const body = 'only the explicit Review reader may see this';
  const rows = [{node_id: site.provider.subjectId, comment: body}];
  const saved = await begin(site, 'configured-reviewer-metadata', rows, true);
  const before = site.observation();
  const starts = site.starts();
  const result = await site.withClient(async (owner, {endpoint}) => {
    const run = await original(owner, saved);
    const waiting = await waitingEffect(run, true);
    const checkpointId = waiting.checkpoint?.checkpoint_id;
    assert.ok(checkpointId);
    const [checkpoint] = (await owner.checkpoints({checkpointId})).items;
    assert.equal(checkpoint.checkpointId, checkpointId);
    assert.equal(checkpoint.kind, 'effect_set');
    await assert.rejects(owner.reviewCheckpoint(checkpoint), {code: 'CheckpointReviewDenied'});

    const peer = (token: string) => connectClient({mode: 'remote', durability: 'durable', endpoint, token});
    await assert.rejects(peer(outsider), {code: 'ClientConnectionDenied'});
    await assert.rejects(peer(deniedReader), {code: 'ClientConnectionDenied'});
    await using reviewer = await peer(reviewerToken);
    await using reader = await peer(metadataReader);
    assert.deepEqual((await reviewer.checkpoints({checkpointId})).items, [checkpoint]);
    assert.deepEqual((await reader.checkpoints({checkpointId})).items, [checkpoint]);
    assert.deepEqual((await reader.checkpoints({checkpointId: 'absent-checkpoint'})).items, []);
    await assert.rejects(reader.checkpoints(), {code: 'ClientConnectionDenied'});
    await assert.rejects(reviewer.reviewCheckpoint(checkpoint), {code: 'ClientConnectionDenied'});
    const review = await reader.reviewCheckpoint(checkpoint);
    assert.equal(review.checkpointCid, checkpoint.checkpointCid);
    assert.equal(review.artifactCid, checkpoint.reviewProjectionCid);
    assert.ok(Buffer.from(review.bytes).includes(Buffer.from(body)));
    assert.throws(() => reader.newSubmission(), {code: 'SubmissionEpochUnavailable'});
    await assert.rejects(reader.attach(saved.runRef), {code: 'ClientConnectionDenied'});
    assert.ok(site.reviewer);
    const signer = {...site.reviewer, authorityScopeCid: saved.runRef.authorityScopeCid};
    await assert.rejects(reviewer.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer}),
      {code: 'CheckpointAnswerDenied', status: 403});
    await assert.rejects(reader.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer}),
      {code: 'CheckpointAnswerDenied', status: 403});
    const connection = {mode: 'remote', owner: 'remote', durability: 'durable', consentRefs: [], runners: []};
    assert.ok(waiting.control);
    for (const [operation, fields] of [
      ['status', {}],
      ['wait', {until: null, since: null}],
      ['cancel', {cancelId: 'foreign-metadata-cancel', expectedRevision: waiting.control.revision,
        attemptRef: {operation: 'cancel', attemptId: 'foreign-metadata-cancel-attempt'}}],
    ] as const) {
      const response = await fetch(new URL('/actql/client/0.1/' + operation, endpoint), {
        method: 'POST', headers: {authorization: 'Bearer ' + reviewerToken, 'content-type': 'application/json'},
        body: JSON.stringify({connection, ref: saved.runRef, ...fields}),
      });
      assert.equal(response.status, 403, operation);
      assert.deepEqual(await response.json(), {code: 'ClientConnectionDenied'}, operation);
    }
    await assert.rejects(reviewer.run(program([site.mapping], rows), {format: 'json'}),
      {code: 'SubmissionEpochUnavailable'});
    assert.deepEqual(await run.wait({signal: AbortSignal.timeout(5000)}), waiting);
    assert.deepEqual(await run.status(), waiting);
    return {runId: saved.runId, checkpointCid: checkpoint.checkpointCid,
      reviewerSummary: true, explicitReaderPreview: true, outsiderDenied: true, missingRunReadDenied: true,
      runStatus: waiting.status};
  });
  const after = site.observation();
  assert.deepEqual(after, before, 'Checkpoint metadata and Preview perform no provider or credential I/O');
  assert.deepEqual(site.starts(), starts, 'Metadata peers reserve no additional physical start');
  return {...result, providerRequests: after.requests - before.requests, credentialReads: after.secrets - before.secrets};
}

async function approved(site: Site, body: string, lost: boolean,
  cli?: CliHandoff, connectClient?: typeof connect, members: readonly Site[] = [site]) {
  const rows = [{node_id: site.provider.subjectId, comment: body}];
  const observations = () => members.map(member => member.observation());
  const sentBefore = observations().map(value => value.sends);
  const saved = await begin(site, lost ? 'lost-beta-response' : 'approved-' + body.replaceAll(' ', '-'),
    rows, cli !== undefined, members);
  const beforeApproval = observations();
  assert.deepEqual(beforeApproval.map(value => value.sends), sentBefore);
  const expectedStatus = lost ? 'needs_reconciliation' : 'succeeded';
  await site.reopenOriginal();
  const cliReceipt = await site.withClient(async (client, connection) => {
    const run = await original(client, saved);
    const waiting = await waitingEffect(run, cli !== undefined);
    const checkpointId = waiting.checkpoint?.checkpoint_id;
    assert.ok(checkpointId);
    async function checkpointFor(reviewer: Client) {
      const items = (await reviewer.checkpoints({checkpointId})).items;
      assert.equal(items.length, 1);
      const [checkpoint] = items;
      assert.equal(checkpoint.kind, 'effect_set');
      assert.equal(checkpoint.checkpointId, checkpointId);
      return checkpoint;
    }
    assert.deepEqual(observations(), beforeApproval);
    if (cli === undefined) {
      const checkpoint = await checkpointFor(client);
      const signer = {...site.signer, authorityScopeCid: saved.runRef.authorityScopeCid};
      site.suspendAfterApproval(checkpoint);
      const reply = await client.resolveCheckpoints([{checkpoint, decision: 'approved'}], {signer});
      assert.deepEqual(reply.results.map(item => item.status), ['committed']);
      return undefined;
    }
    assert.ok(connectClient && site.reviewer);
    const ownerCheckpoint = await checkpointFor(client);
    await assert.rejects(client.reviewCheckpoint(ownerCheckpoint), {code: 'CheckpointReviewDenied'});
    const reviewer = await connectClient({mode: 'remote', durability: 'durable', endpoint: connection.endpoint,
      token: reviewerToken});
    try {
      const checkpoint = await checkpointFor(reviewer);
      assert.deepEqual(checkpoint, ownerCheckpoint);
      const review = await reviewer.reviewCheckpoint(checkpoint);
      assert.equal(review.checkpointCid, checkpoint.checkpointCid);
      assert.equal(review.artifactCid, checkpoint.reviewProjectionCid);
      assert.ok(Buffer.from(review.bytes).includes(Buffer.from(body)));
      assert.deepEqual(await cli.observe({...connection, runRef: saved.runRef, operation: 'status'}), waiting);
      const signer = {...site.reviewer, authorityScopeCid: saved.runRef.authorityScopeCid};
      const answer = await cli.sign(checkpoint, signer);
      const wrongKey = generateKeyPairSync('ed25519').privateKey;
      const foreignAnswer = await cli.sign(checkpoint, {...signer, sign: bytes => sign(null, bytes, wrongKey)});
      const refused = await reviewer.resolveCheckpoints([foreignAnswer]);
      assert.deepEqual(refused.results.map(item => item.status), ['invalid']);
      assert.deepEqual(observations(), beforeApproval);
      assert.deepEqual(await run.status(), waiting);

      site.setReviewerResolveCurrent(false);
      try {
        await assert.rejects(reviewer.resolveCheckpoints([answer]), {code: 'CheckpointAnswerDenied', status: 403});
        assert.deepEqual(observations(), beforeApproval);
        assert.deepEqual(await run.status(), waiting);
      } finally {site.setReviewerResolveCurrent(true);}
      const {resolution_cid: resolutionCid} = JSON.parse(answer.resolutionWire);
      const acknowledged = (status: 'committed' | 'duplicate') => ({results: [{checkpointCid: answer.checkpointCid,
        resolutionCid, decision: 'approved', status}]});
      const reviewerConnection = {...connection, token: reviewerToken, answer};
      assert.equal((await run.status()).status, 'waiting_checkpoint');
      assert.deepEqual(observations().map(value => value.sends), sentBefore);
      assert.deepEqual(await cli.resolve(reviewerConnection), acknowledged('committed'));
      const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.equal(state.run_id, saved.runId);
      assert.deepEqual(await run.result('answer').all(), rows);
      const beforeReplay = site.observation();
      assert.deepEqual(await cli.resolve(reviewerConnection), acknowledged('duplicate'));
      assert.deepEqual(site.observation(), beforeReplay);
      return {checkpointCid: answer.checkpointCid, resolutionCid, decisions: ['committed', 'duplicate'],
        cliStatus: waiting.status, cliColdRead: true, hostReopened: true, hostCloseReturned: true};
    } finally { await reviewer.close(); }
  });

  const readOriginal = (wait: boolean) => site.withClient(async (client, connection) => {
    const run = await original(client, saved);
    const signal = AbortSignal.timeout(15_000);
    if (wait) {
      const resumed = await run.status({signal});
      assert.equal(resumed.status, 'resuming', JSON.stringify(resumed));
      assert.equal(resumed.run_id, saved.runId);
      assert.deepEqual(observations(), beforeApproval);
      // Status and wait are read-only. Let the authorized cold Host claim the
      // already approved intent through its public reconciliation operation.
      const continued = await run.reconcile({signal});
      assert.equal(continued.run_id, saved.runId);
    }
    const state = wait ? await run.wait({until: 'terminal', signal}) : await run.status();
    assert.equal(state.run_id, saved.runId);
    assert.equal(state.status, expectedStatus, JSON.stringify(state));
    if (lost) {
      assert.deepEqual(state.next_action, {effects: ['comment'], kind: 'reconcile'});
      assert.equal(state.result_available, false);
      assert.deepEqual(members.map(member => member.unconsumedFaults()), members.map(() => 0));
    } else assert.deepEqual(await run.result('answer').all(), rows);
    if (cli) assert.deepEqual(await cli.observe({...connection, runRef: saved.runRef, operation: 'read'}), rows);
  });
  if (cli === undefined) {
    assert.deepEqual(observations(), beforeApproval, 'Persisting approval before cold execution sends nothing');
    await site.reopenOriginal();
    await readOriginal(true);
  }
  const markers = members.map((member, index) => member.assertSend(sentBefore[index], body));
  const completed = observations();
  await site.reopenOriginal();
  await readOriginal(false);
  const cold = members.length > 1 ? await site.verifyCold(saved, lost
    ? {status: 'needs_reconciliation'} : {status: 'succeeded', rows}, markers) : undefined;
  assert.deepEqual(observations(), completed, 'Cold reread never replays the original Effect or borrows credentials');
  const sends = completed.reduce((total, value, index) => total + value.sends - sentBefore[index], 0);
  return {...saved, rows, occurrenceMarker: markers[0], sends, coldProviderRequests: 0,
    ...(cold && {cold, occurrenceMarkers: markers}), ...cliReceipt};
}

async function immediateLostReply(site: Site, members: readonly Site[]): ReturnType<typeof approved> {
  const body = 'beta lost reply';
  const rows = [{node_id: site.provider.subjectId, comment: body}];
  const observations = () => members.map(member => member.observation());
  const before = observations();
  const saved = await site.withClient(async client => {
    const submissionRef = client.newSubmission({nonce: 'immediate-lost-reply-with-applied-peer'});
    const run = await client.run(program(members.map(member => member.mapping), rows, true),
      {format: 'json', submissionRef});
    const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(15_000)});
    assert.equal(state.status, 'needs_reconciliation', JSON.stringify(state));
    assert.equal(state.result_available, false);
    assert.deepEqual(state.next_action, {effects: ['comment'], kind: 'reconcile'});
    assert.equal((await client.checkpoints()).items.length, 0);
    return {submissionRef, runRef: run.ref, runId: state.run_id};
  });
  const markers = members.map((member, index) => member.assertSend(before[index].sends, body));
  assert.deepEqual(members.map(member => member.unconsumedFaults()), [0, 0]);
  const completed = observations();
  await site.reopenOriginal();
  const cold = await site.verifyCold(saved, {status: 'needs_reconciliation'}, markers);
  assert.deepEqual(observations(), completed, 'Cold attach preserves both original dispatches without borrowing credentials');
  const sends = completed.reduce((total, value, index) => total + value.sends - before[index].sends, 0);
  return {...saved, rows, occurrenceMarker: markers[0], occurrenceMarkers: markers, sends, coldProviderRequests: 0, cold};
}

export async function runInstalledEffectInventoryAcceptance(ports: AcceptancePorts) {
  const {program: name} = ports;
  const root = await mkdtemp(join(await realpath(tmpdir()), 'actql-adopted-effect-inventory-'));
  const originalCAs = getCACertificates('default');
  let passed = false;
  try {
    const tlsRoot = join(root, 'tls');
    await mkdir(tlsRoot);
    const tls = await fixtureCertificates(tlsRoot);
    setDefaultCACertificates([...originalCAs, tls.ca.toString('utf8')]);
    const cli = name === 'reviewer-handoff' ? ports.cliHandoff : undefined;
    const metadata = name === 'reviewer-metadata';
    const immediate = name === 'immediate-lost-reply-with-applied-peer';
    const mixedLost = name === 'lost-reply-with-applied-peer' || immediate;
    const mixed = name === 'mixed-multistage-approved' || mixedLost;
    const plural = name !== 'singular-control' && name !== 'reviewer-handoff' && !metadata && name !== 'foreign-mapping-refusal';
    // The authored row names one node. Each independent HTTPS origin owns
    // that identifier in its own repository and validates its own subject.
    const providers = mixed ? [{...beta, subjectId: alpha.subjectId}, alpha] :
      name.endsWith('-refusal') || name === 'waiting-cancellation' || name === 'lost-reply' ? [beta, alpha] : [alpha, beta];
    const result = await withInventorySites(ports, root, providers, tls, name === 'lost-reply' || mixedLost, cli !== undefined || metadata, plural,
      async (sites, selectedFiles, oppositeOrder) => {
        const selectedProvider = name === 'beta-both-positions' || name === 'lost-reply' ? beta : alpha;
        const site = sites.find(candidate => candidate.provider === selectedProvider);
        assert.ok(site);
        const peer = sites.find(candidate => candidate !== site);
        const untouched = peer?.observation();
        const runs: Awaited<ReturnType<typeof approved>>[] = [];
        let metadataEvidence;
        if (metadata) metadataEvidence = await reviewerMetadata(site, ports.connect);
        else if (name.endsWith('-refusal')) await refuse(sites, name === 'foreign-mapping-refusal');
        else if (immediate) runs.push(await immediateLostReply(site, sites));
        else if (mixed) {
          const body = mixedLost ? 'beta lost reply' : 'must never be sent';
          runs.push(await approved(site, body, mixedLost, undefined, undefined, sites));
        }
        else if (name === 'waiting-cancellation') await cancelled(site);
        else {
          const body = name === 'lost-reply' ? 'beta lost reply' :
            name === 'singular-control' ? 'alpha singular' : selectedProvider.name + ' forward';
          runs.push(await approved(site, body, name === 'lost-reply', cli, ports.connect));
          if (name.endsWith('-both-positions')) {
            const reversed = (await oppositeOrder()).find(candidate => candidate.provider === selectedProvider);
            assert.ok(reversed);
            assert.equal(reversed.mappingCid, site.mappingCid);
            assert.equal(reversed.journalIdentity, site.journalIdentity);
            runs.push(await approved(reversed, selectedProvider.name + ' reverse', false));
            assert.notDeepEqual(runs[0].runRef, runs[1].runRef);
            assert.notEqual(runs[0].occurrenceMarker, runs[1].occurrenceMarker);
          }
        }
        if (!mixed) assert.deepEqual(peer?.observation(), untouched, 'the unselected Site retains no additional provider or secret activity');
        const providerSends = sites.map(member => member.observation().sends);
        assert.deepEqual(providerSends, sites.map(member => mixed || member === site ? runs.length : 0));
        return {program: name, providerOrder: providers.map(provider => provider.name), selectedFiles,
          distinctCredentialJournals: sites.length, providerSends, runs, result: runs.at(-1), metadataEvidence};
      });
    passed = true;
    return result;
  } finally {
    setDefaultCACertificates(originalCAs);
    if (passed && process.env.ACTQL_TEST_PRESERVE_SCRATCH !== '1') await rm(root, {recursive: true, force: true});
    else console.error(`Adopted Effect inventory fixture state retained at ${root}`);
  }
}
