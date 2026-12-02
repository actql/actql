import {ledgerUsageFieldsFor} from '../../../host-node/fixtures/ledger-usage.mjs';
// Component assembly only: real Account, Credential Site, SQLite and Common
// RowRun with one fresh loopback service. This is no installed Effect claim.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync, type BinaryLike} from 'node:crypto';
import {mkdir, mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import * as runtime from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson, createLocalAuthorizationGate} from '../../../host-node/local-account-config.mjs';
import {openRowSourceCredentialSite} from '../../../host-node/installed-row-source.mjs';
import {openHttpsCredentialBinding, closeHttpsCredentialBinding} from '../../../site-node/https-credential-resource.mjs';
import {openHttpsExchangeFixture, type Exchange} from '../../../site-node/https-exchange-fixture.mjs';
import {KINTONE_FORM_READ_OPERATION} from '../site/kintone-record-read.mjs';
import {sendRawKintoneDelete, KINTONE_TARGET_READ_OPERATION, KINTONE_RECORD_DELETE_OPERATION} from '../site/kintone-record-delete.mjs';
import {accountedKintoneResponses} from './kintone-accounted-response.fixture.mjs';
import {originalForm, record} from './installed-kintone.fixture.mjs';

import type {TestContext} from 'node:test';
import type {sendMappedKintoneDelete} from '../site/kintone-delete-execution.mjs';

type Options = Parameters<typeof sendRawKintoneDelete>[0];
type MappedDelete = Parameters<typeof sendMappedKintoneDelete>[0];
type Runtime = typeof runtime & Options['moon'] & MappedDelete['moon'] & {
  clientProgramKintoneDeleteRequest(targets: readonly unknown[], limits: unknown): unknown;
  clientProgramKintoneDeleteBody(request: unknown): string;
  clientProgramKintoneDeleteResponseRequest(response: unknown): unknown;
};
type TestOptions = {effect?: 'allow' | 'deny';
  faults?: NonNullable<Parameters<typeof openHttpsExchangeFixture>[1]>['faults']};
type State = {secret: string; resolutions: number; forms: number; targets: number; writes: number;
  appliedWrites: number; charges: number; consumed: number; active: boolean; closing: boolean;
  fixtureFailures: Record<string, unknown>[]; form?: () => unknown; records?: () => unknown;
  reply?: () => {status?: number; body?: unknown} | Promise<{status?: number; body?: unknown}>;
  resolve?: () => unknown; current?: (operation: string) => unknown; afterCharge?: () => unknown};
type Site = Extract<Awaited<ReturnType<typeof openRowSourceCredentialSite>>, {issueEffectGrant(...args: never[]): unknown}>;
type Grant = ReturnType<Site['issueReadGrant']> & {useId: string};
const common = runtime as Runtime;
const repo = new URL('../../../../', import.meta.url);
const read = (name: string) => readFile(new URL(name, repo), 'utf8');
const bytes = (value: unknown) => Buffer.from(JSON.stringify(value));
const cid = (value: BinaryLike) => 'sha256:' + createHash('sha256').update(value).digest('hex');
const ids = ['9007199254740992', '9007199254740993'];
const controlId = '9007199254740994';
const fields = ['RecordNumber', 'Subject', 'Tags'];
const limits = Object.freeze({maxResponseBytes: 8192, maxRequestBytes: 4096,
  maxNodes: 2000, maxDepth: 20, maxFields: 16, maxNameUnits: 512, maxRows: 2,
  maxColumns: 8, maxCells: 64, maxTableRows: 16, maxComparisonWork: 10000});


export async function deleteFixture(t: Pick<TestContext, 'after' | 'diagnostic'>, {effect = 'allow', faults = []}: TestOptions = {}) {
  const parent = new URL('../../../../_build/kintone-delete-fixtures/', import.meta.url);
  await mkdir(parent, {recursive: true});
  const root = await mkdtemp(join(parent.pathname, 'delete-'));
  const records = new Map<string, ReturnType<typeof record>>([
    ...ids.map(id => [id, record(id)] as const),
    [controlId, record(controlId, 'APP-KEEP')],
  ]);
  const snapshot = () => structuredClone([...records.values()]);
  function advanceRevision(id: string, revision: string) {
    const entry = records.get(id);
    assert.ok(entry);
    records.set(id, {...entry, $revision: {...entry.$revision, value: revision}});
  }
  const state: State = {secret: 'original-test-kintone-token', resolutions: 0, forms: 0,
    targets: 0, writes: 0, appliedWrites: 0, charges: 0, consumed: 0, active: false, closing: false,
    fixtureFailures: [], form: undefined, records: undefined, reply: undefined,
    resolve: undefined, current: undefined, afterCharge: undefined};
  const tls = await openHttpsExchangeFixture(t, {faults, routes: [
    {method: 'POST', pathname: '/k/v1/app/form/fields.json', handle: exchange => serve(exchange, 'form')},
    {method: 'POST', pathname: '/k/v1/records.json', handle: exchange => serve(exchange,
      exchange.headers['x-http-method-override'] === 'DELETE' ? 'delete' : 'target')},
  ]});
  async function serve(exchange: Exchange, kind: 'form' | 'target' | 'delete') {
    try {
      assert.equal(exchange.authorized, true);
      const body = JSON.parse(exchange.body);
      if (kind === 'form') {
        state.forms++;
        assert.equal(exchange.headers['x-http-method-override'], 'GET');
        assert.deepEqual(body, {app: '12'});
        return {body: await state.form?.() ?? originalForm};
      }
      if (kind === 'target') {
        state.targets++;
        assert.equal(exchange.headers['x-http-method-override'], 'GET');
        assert.deepEqual(body, {app: '12', fields: ['$id', '$revision', ...fields],
          query: '$id in (9007199254740992,9007199254740993) order by $id asc limit 2'});
        return {body: await state.records?.() ?? {records: ids.map(id => records.get(id)).filter(Boolean), totalCount: null}};
      }
      state.writes++;
      assert.equal(exchange.headers['x-http-method-override'], 'DELETE');
      assert.deepEqual(body, {app: '12', ids, revisions: ['9', '9']});
      const forcedReply = await state.reply?.();
      if (forcedReply !== undefined) return forcedReply;
      if (!body.ids.every((id: string, index: number) => records.get(id)?.$revision.value === body.revisions[index])) {
        return {status: 409, body: {code: 'GAIA_CO02'}};
      }
      for (const id of body.ids) records.delete(id);
      state.appliedWrites++;
      return {body: {}};
    } catch (cause) {
      state.fixtureFailures.push({kind, code: (cause as {code?: unknown}).code, message: (cause as Error).message,
        actual: (cause as {actual?: unknown}).actual, expected: (cause as {expected?: unknown}).expected});
      throw cause;
    }
  }
  let site: Site, binding: ReturnType<typeof openHttpsCredentialBinding>,
    row: Awaited<ReturnType<typeof accountedKintoneResponses>>;
  t.after(async () => {
    const failures = [];
    try { if (binding) assert.equal(closeHttpsCredentialBinding(binding), 'closed'); }
    catch (cause) {failures.push(cause);}
    try { row?.close(); if (row) assert.deepEqual(ledgerUsageFieldsFor(row.usage(), ["reservedTransferBytes","heldBytes","reservedRetentionBytes","reservedExecutionBytes"]), [0n, 0n, 0n, 0n]); }
    catch (cause) {failures.push(cause);}
    try {site?.close();} catch (cause) {failures.push(cause);}
    await writeFile(join(root, 'original-observations.json'), JSON.stringify({
      tlsCertificatePath: tls.caPath, exchanges: tls.seen(), fixtureFailures: state.fixtureFailures,
      charges: state.charges, consumed: state.consumed, appliedWrites: state.appliedWrites,
      records: snapshot()}, null, 2) + '\n', {mode: 0o600});
    t.diagnostic(`Retained owned kintone delete fixture: ${root}`);
    if (failures.length) throw new AggregateError(failures, 'KintoneDeleteFixtureCleanupUnconfirmed');
  });
  const key = generateKeyPairSync('ed25519');
  const keyPath = join(root, 'credential-authority.key');
  await writeFile(keyPath, key.privateKey.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600});
  const accountPath = join(root, 'account.json');
  const writeAccount = (outcome = effect) => writeFile(accountPath, canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: 'kintone-delete-fixture',
    entries: [{entry_id: 'a-reads', outcome: 'allow', principal: {all: true},
      connection: {any_of: ['kintone:fixture']}, resource: {any_of: ['form', 'inquiries']},
      operation: {any_of: ['read']}, exclusions: []},
    {entry_id: 'b-delete', outcome, principal: {all: true}, connection: {any_of: ['kintone:fixture']},
      resource: {any_of: ['inquiries']}, operation: {any_of: ['effect']}, exclusions: []}]}));
  await writeAccount();
  const context = Object.freeze({principal: 'operator', contextCid: cid(root + '/account')});
  const gate = await createLocalAuthorizationGate({accountConfig: accountPath, principal: 'operator', context});
  const issued = new WeakSet<object>();
  const authorization = Object.freeze({...gate, context, issued: (decision: object) => issued.has(decision),
    authorize: async (...args: Parameters<typeof gate.authorize>) => {const decision = await gate.authorize(...args); issued.add(decision); return decision;}});
  const subjectCid = cid(root + '/original-delete-subject');
  const runInvocationCid = cid(root + '/original-invocation');
  const dispatchRequestCid = cid(root + '/original-dispatch');
  const decisionFor = (operation: string) => authorization.authorize(operation === KINTONE_RECORD_DELETE_OPERATION
    ? 'effect_commit' : 'acquisition', {connection: 'kintone:fixture',
    resource: operation === KINTONE_FORM_READ_OPERATION ? 'form' : 'inquiries',
    operation: operation === KINTONE_RECORD_DELETE_OPERATION ? 'effect' : 'read'}, {subjectCid});
  const current = async (operation: string) => {
    if (state.closing || !site.referenceCurrent()) throw Object.assign(new Error('OriginalAcquisitionRetiring'),
      {code: 'OriginalAcquisitionRetiring'});
    await state.current?.(operation);
    const decision = await decisionFor(operation);
    if (decision.action !== 'dispatch') throw Object.assign(new Error('ExecutionAuthorizationDenied'),
      {code: 'ExecutionAuthorizationDenied', decision});
    if (state.closing || !site.referenceCurrent()) throw Object.assign(new Error('OriginalAcquisitionRetiring'),
      {code: 'OriginalAcquisitionRetiring'});
  };
  site = await openRowSourceCredentialSite({profile: {credentialPrivateKeyPath: keyPath,
    credentialAuthorityId: 'kintone-delete-fixture', credentialKeyId: 'key',
    journalRoot: join(root, 'credential-journal'), resourceOrigin: tls.origin,
    namespaceId: 'kintone-fixture', environment: 'test', siteKey: 'original-site', siteGeneration: 1},
    principalId: 'operator', authorization, connection: 'kintone:fixture', connectorRegistration: 'kintone',
    connectorRevision: 'kintone/0.1', runtimeBundleCid: cid(await readFile(new URL(
      '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url))),
    commonMoon: common, ca: tls.ca, admitsApprovalTarget: () => false,
    resolveSecret: async () => {state.resolutions++; await state.resolve?.(); return state.secret;}}) as Site;
  const authorizations = new Map<string, Grant>();
  const authorizationFor = async ({operation}: {operation: string}) => {
    if (authorizations.has(operation)) return authorizations.get(operation)!;
    const decision = await decisionFor(operation);
    const args = {operation, decision, resource: operation === KINTONE_FORM_READ_OPERATION ? 'form' : 'inquiries',
      runInvocationCid, dispatchRequestCid, maxUses: 1, subjectCid};
    const grant = operation === KINTONE_RECORD_DELETE_OPERATION ? site.issueEffectGrant(args) : site.issueReadGrant(args);
    const original = Object.freeze({...grant, useId: operation + '/original'});
    authorizations.set(operation, original); return original;
  };
  const initialAuthorization = await authorizationFor({operation: KINTONE_FORM_READ_OPERATION});
  binding = openHttpsCredentialBinding({...site.credential, scope: initialAuthorization.scope,
    maxSecretBytes: 128, secretPresentation: 'kintone-api-token'});
  const formLimits = common.clientProgramKintoneFormLimits(8192, 2000, 20, 16, 512);
  const catalog = checked(common.clientProgramKintoneProjectForm(bytes(originalForm), '12', formLimits));
  const pageLimits = common.clientProgramKintonePageLimits(8192, 2000, 20, 2, 8, 64, 16);
  const page = checked(common.clientProgramKintoneProjectRecordPage(bytes({records: ids.map(id => record(id)),
    totalCount: null}), catalog, fields, pageLimits));
  const request = checked(common.clientProgramKintoneDeleteRequest(ids.map((_, index) => checked(
    common.clientProgramKintoneOriginalRecordTarget(page, index, 128))),
  common.clientProgramKintoneMutationLimits(100, 10000, 10000, 4096, 2000, 20)));
  row = await accountedKintoneResponses(catalog, () => !state.active && closeHttpsCredentialBinding(binding) === 'closed',
    {fields, programId: 'kintone-delete-response-custody'});
  const options: Options & {moon: Runtime} = {moon: common, originalAppId: '12', request, initialAuthorization,
    credential: Object.freeze({...site.credential, binding}), limits, authorizationFor, current,
    chargeResponse: body => {state.charges++; const charge = row.charge(body); state.afterCharge?.(); return charge;},
    consumeObservation: charge => {state.consumed++; row.consume(charge);}, callResource: site.callResource};
  const send = async (overrides: Partial<Options> & {send?: typeof sendRawKintoneDelete} = {}) => {
    assert.equal(state.active, false); state.active = true;
    try {const {send = sendRawKintoneDelete, ...selected} = overrides;
      return await send({...options, ...selected});} finally {state.active = false;}
  };
  return {root, tls, state, site, binding, row, options, common, catalog, request, send, writeAccount,
    snapshot, advanceRevision,
    closeRoot: () => {state.closing = true; return row.close();},
    journal: site.credential.journal, authorizationFor};
}
