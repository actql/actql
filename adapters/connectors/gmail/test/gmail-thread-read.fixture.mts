import {ledgerUsageFieldsFor} from '../../../host-node/fixtures/ledger-usage.mjs';
// Thread Source component fixture: actual SQL/AQL Common, legacy accounted canonical
// RowRun, Account, signed Credential, SQLite and TLS. Its existing reservations
// do not fund the new reader raw/alias inventory or establish normal physical
// retirement. No packed/live Google, normal numeric or same-Host Run claim.
import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync, randomUUID} from 'node:crypto';
import {mkdir, mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {execFileSync} from 'node:child_process';
import type {IncomingMessage, ServerResponse} from 'node:http';
import type {AddressInfo} from 'node:net';
import type {TestContext} from 'node:test';
import type * as CommonExports from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
const common = await import(process.env.ACTQL_TEST_GMAIL_COMMON_MODULE ??
  new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href) as Common;
const provider = await import(process.env.ACTQL_TEST_GMAIL_PROVIDER_MODULE ??
  new URL('../../../../_build/js/release/build/connectors/gmail/host_node/host_node.js', import.meta.url).href) as GmailProvider;
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {runtimeField} from '../../../host-common/compiler-binding.generated.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {canonicalJson, createLocalAuthorizationGate} from '../../../host-node/local-account-config.mjs';
import {rowSourceCheckEnvironment} from '../../../host-node/installed-row-source.mjs';
import {openHttpsCredentialBinding, closeHttpsCredentialBinding} from '../../../site-node/https-credential-resource.mjs';
import {openSqliteCredentialJournal} from '../../../site-node/sqlite-credential-journal.mjs';
import {signRemoteCredentialGrant} from '../../../site-node/remote-credential-signature.mjs';
import {readGmailThreads, GMAIL_THREAD_LIST_OPERATION, GMAIL_THREAD_GET_OPERATION} from '../site/gmail-thread-read.mjs';

type ReadOptions = Parameters<typeof readGmailThreads>[0];
type GmailProvider = ReadOptions['moon'] & Readonly<{
  gmailThreadSchemaWire(bytes: number, nodes: number, depth: number): unknown;
}>;
type Common = typeof CommonExports & Readonly<{
  clientProgramRowSourcePrepareAcquisition(declaration: unknown, requirement: unknown, query: string, evidence: string): unknown;
  clientProgramRowSourceChargePage(run: unknown, bytes: Buffer): unknown;
  clientProgramRowSourceConsumeObservationCharge(run: unknown, charge: unknown): unknown;
  clientProgramRowSourceAcceptChargedPage(run: unknown, charge: unknown, rows: Buffer): unknown;
  clientProgramIdentifyCapturedSourceRelation(source: unknown): unknown;
  clientProgramCapturedSourceRowCount(source: unknown): number;
}>;
type FixtureOptions = {account?: string; factsWire?: string; format?: string; selection?: string; accounted?: boolean};
type FixtureState = {pages: string[]; rows: unknown[]; charges: number; resolutions: number; status: number; secret: string;
  beforeResponse?: (request: IncomingMessage, response: ServerResponse) => unknown; resolved?: () => unknown;
  requests: {path?: string; authorization?: string; method?: string; contentType?: string; body: Buffer}[]};
type Declared = Parameters<typeof rowSourceCheckEnvironment>[1] & Readonly<{views: readonly Readonly<{source_ref: string;
  view_cid: string; carrier_schema_cid: string}>[]}>;
type AcquisitionSize = Parameters<Common['clientProgramAcquisitionLedger']>[2];

const repo = new URL('../../../../', import.meta.url).pathname;
const control = runtimeCore(common).remoteCredentialControl;
const cid = (c: string) => `sha256:${c.repeat(64)}`;
const read = (name: string) => readFile(join(repo, name), 'utf8');
const vectors = JSON.parse(await readFile(new URL('../../../../spec/fixtures/gmail-thread-projection.json',import.meta.url),'utf8')) as
  {schema: Readonly<Record<string, unknown>>; schema_preimage: string; schema_cid: string};
export const threadRowSchema = Object.freeze(vectors.schema);
export const threadReadLimits: ReadOptions['limits'] = Object.freeze({maxResponseBytes:16384,maxTotalResponseBytes:131072,
  maxNodes:2048,maxDepth:16,pageSize:100,maxPages:3,maxThreads:10,
  maxMailboxBytes:256,maxTargetBytes:2048,maxIdBytes:128,maxTokenBytes:128,
  maxMessages:20,maxLabels:100,maxHeaders:100,maxHeaderUnits:1024,maxCommentDepth:8,
  maxValueNodes:100,maxValueTextBytes:8192,maxRowsWireBytes:16384,maxRowsWireNodes:100,maxRowsWireDepth:8});
export const threadReadResponses = () => [
  {threads:[{id:'t/+'}]},
  {id:'t/+',messages:[{id:'m',threadId:'t/+',internalDate:'-1',payload:{}}]},
];

export async function threadRowOwner(verifyOriginalTransport: () => boolean, factsWire: string, format: string, selection: string) {
  const wire = vectors.schema_preimage;
  assert.deepEqual(JSON.parse(wire),threadRowSchema);
  assert.equal(checked(provider.gmailThreadSchemaWire(4096,100,8)),wire);
  assert.equal(`sha256:${createHash('sha256').update(wire).digest('hex')}`,vectors.schema_cid);
  const declaration = checked(common.clientProgramRowSourceRestoreRelationDeclaration(
    'gmail', 'gmail', 'gmail/0.1', JSON.stringify({views: [{resource: 'threads',
      resource_kind: 'gmail_threads', schema_wire: wire,
      schema_cid: `sha256:${createHash('sha256').update(wire).digest('hex')}`,
      facts_wire: factsWire}]}), undefined));
  const declared = JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration)) as Declared;
  const environment = rowSourceCheckEnvironment((await read('spec/local-check-environment.json')).trimEnd(), declared);
  const check = common.clientProgramCheckEnvironment(environment.wire, environment.evidenceCid,
    false, false, true, false, false, false, false);
  assert.ok(check);
  const view = declared.views[0];
  const publication = JSON.stringify({environmentCid: environment.evidenceCid,
    aliases: [{name:'gmail.threads',sourceRef:view.source_ref,
      sourceViewContractCid:view.view_cid,schemaContractCid:view.carrier_schema_cid}]});
  // Text must enter the original Source binder; the canonical JSON-only
  // preparation API deliberately refuses SQL and AQL format names.
  // This fixture drives QueryMaterial's scan-filter-select capture prefix.
  const source = format === 'sql' ? `SELECT ${selection} FROM gmail.threads WHERE TRUE`
    : `FROM gmail.threads |> WHERE TRUE |> SELECT ${selection}`;
  const preparation = common.clientProgramPrepareSourceWithParameters(
    source, format, check, publication, undefined, undefined);
  const program = common.clientProgramPreparationReady(preparation);
  assert.ok(program,common.clientProgramPreparationIssueCode(preparation));
  const [registry, aoa, query, evidence] = await Promise.all([
    read('spec/dependencies/aoa-pipeline-registry.json'), read('spec/contracts/actql-aoa.json').then(JSON.parse),
    read('spec/contracts/actql-query-acquisition.json'), read('spec/contracts/actql-query-process-evidence.json')]);
  const values = JSON.stringify(aoa.execution_contracts['REL.values']);
  const fragment = JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']);
  const ordered = JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
  const contracts = checked(common.clientPrepareInstalledSequenceContracts(registry, values, fragment, ordered));
  const requirement = checked(common.clientProgramPrepareLocalQueryRequirement(program, 0, 0, contracts,
    values, fragment, ordered, undefined));
  const acquisition = checked(common.clientProgramRowSourcePrepareAcquisition(declaration, requirement, query, evidence));
  // Explicit independent component bounds, not normal Host funding.
  const ledger = checked(common.clientProgramAcquisitionLedger(1, 1, 262144n as AcquisitionSize, 100000000n as AcquisitionSize, 100000000n as AcquisitionSize, 0));
  const requestId = randomUUID();
  const run = checked(common.clientProgramRowSourceStartAccounted(acquisition, requestId, verifyOriginalTransport,
    ledger, 262144n as AcquisitionSize, 131072n as AcquisitionSize));
  checked(common.clientProgramRowSourceBegin(run, 16384, 1, 10, undefined));
  return {originals: Object.freeze({acquisition, run, requestId}),
    charge: (bytes: Buffer) => checked(common.clientProgramRowSourceChargePage(run, bytes)),
    observation: (charge: unknown) => checked(common.clientProgramRowSourceConsumeObservationCharge(run, charge)),
    page: (rows: unknown, charge: unknown) => checked(common.clientProgramRowSourceAcceptChargedPage(run, charge, Buffer.from(JSON.stringify(rows)))),
    finish: () => checked(common.clientProgramRowSourceFinish(run)),
    captureCount: () => {
      checked(common.clientProgramRowSourceCaptureBegin(run));
      let done = false;
      for (let advance = 0; advance < 1000 && !done; advance += 1) {
        const progress = checked(common.clientProgramRowSourceCaptureAdvance(run, 1));
        done = runtimeField(progress, 0) === true;
      }
      assert.ok(done, 'the original capture completes within the fixture work bound');
      const capture=checked(common.clientProgramRowSourceCapture(run));
      const source=checked(common.clientProgramRowSourceCaptureSource(capture));
      return common.clientProgramCapturedSourceRowCount(checked(common.clientProgramIdentifyCapturedSourceRelation(source)));},
    assertNoCapture: () => assert.throws(() => checked(common.clientProgramRowSourceCapture(run)), {code:'MoonBitHostFailure'}),
    usage: () => common.clientProgramMultiCapturedLedgerUsage(ledger),
    close: () => checked(common.clientProgramRowSourceCloseAccounted(run))};
}

export async function threadReadFixture(t: TestContext, {account = 'allow', factsWire = '{"relation_keys":{"candidate_keys":[["id"]]}}', format='sql', selection='id, labels, last_message_date, message_count, subject', accounted=true}: FixtureOptions = {}) {
  const parent = join(repo, '_build', 'gmail-thread-read-fixtures'); await mkdir(parent, {recursive: true});
  const root = await mkdtemp(join(parent, 'query-'));
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', 'server.key',
    '-out', 'server.crt', '-days', '1', '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
    {cwd: root, stdio: 'ignore'});
  const [key, cert] = await Promise.all([readFile(join(root, 'server.key')), readFile(join(root, 'server.crt'))]);
  const state: FixtureState = {pages: threadReadResponses().map(value=>JSON.stringify(value)),
    requests: [], charges: 0, resolutions: 0, rows: [], status: 200, secret:'gmail-fixture-secret', beforeResponse: undefined, resolved: undefined};
  const server = createServer({key, cert}, async (request, response) => {
    const chunks=[];for await(const chunk of request)chunks.push(chunk);
    state.requests.push({path:request.url,authorization:request.headers.authorization,method:request.method,
      contentType:request.headers['content-type'],body:Buffer.concat(chunks)});
    try {
      await state.beforeResponse?.(request, response);
      if (response.writableEnded || response.destroyed) return;
      const body = state.pages[state.requests.length - 1]; assert.equal(typeof body, 'string');
      response.writeHead(state.status, {'content-type': 'application/json'}); response.end(body);
    } catch (error) {response.destroy(error as Error);}
  });
  await new Promise<void>((resolve, reject) => {server.once('error', reject);server.listen(0, '127.0.0.1', resolve);});
  let binding: ReturnType<typeof openHttpsCredentialBinding>,
    journal: ReturnType<typeof openSqliteCredentialJournal>,
    row: Awaited<ReturnType<typeof threadRowOwner>> | undefined;
  t.after(async () => {
    const failures = [];
    try {if (binding) assert.equal(closeHttpsCredentialBinding(binding), 'closed');} catch (cause) {failures.push(cause);}
    try {row?.close();if (row) assert.deepEqual(ledgerUsageFieldsFor(row.usage(), ["reservedTransferBytes","heldBytes","reservedRetentionBytes","reservedExecutionBytes"]), [0n,0n,0n,0n]);} catch (cause) {failures.push(cause);}
    try {journal?.close();} catch (cause) {failures.push(cause);}
    try {await new Promise<void>((resolve, reject) => server.close(error => error ? reject(error) : resolve()));} catch (cause) {failures.push(cause);}
    t.diagnostic(`Retained original Gmail thread-read fixture: ${root}`);
    if (failures.length) throw new AggregateError(failures, 'GmailThreadReadFixtureCleanupUnconfirmed');
  });
  const authority = generateKeyPairSync('ed25519');
  await Promise.all([writeFile(join(root, 'credential-authority.key'), authority.privateKey.export({format:'pem',type:'pkcs8'}),{mode:0o600}),
    writeFile(join(root, 'credential-authority.pub'), authority.publicKey.export({format:'pem',type:'spki'}))]);
  journal = openSqliteCredentialJournal(join(root,'credential-journal'), {credentialAuthorities: new Map([
    ['gmail-fixture',new Map([['key',authority.publicKey]])]])});
  const scope = Object.freeze({issuerAuthority:'gmail-fixture',principal:'operator',namespaceId:'fixture',environment:'test',
    siteKey:'site',siteGeneration:1,runtimeBundleCid:cid('a'),connectorRegistration:'gmail',connectorRevision:'gmail/0.1',
    resourceOrigin:`https://127.0.0.1:${(server.address() as AddressInfo).port}`,operation:GMAIL_THREAD_LIST_OPERATION,
    runInvocationCid:cid('b'),taskAttempt:1,dispatchRequestCid:cid('c'),expiresUnixMilliseconds:BigInt(Date.now()+60000),maxUses:3});
  const grant = control.prepare(scope);
  const sign = (value: unknown) => signRemoteCredentialGrant(value,control,{keyId:'key',privateKey:authority.privateKey});
  journal.acceptGrant(sign(grant),control);
  const getScope=Object.freeze({...scope,operation:GMAIL_THREAD_GET_OPERATION,maxUses:10});
  const getGrant=control.prepare(getScope);journal.acceptGrant(sign(getGrant),control);
  const accountPath=join(root,'account.json');
  const writeAccount = (outcome: string) => writeFile(accountPath,canonicalJson({version:'actql-execution-account-config/0.1',account_id:'fixture',entries:[{
    entry_id:'gmail-read',outcome,principal:{all:true},connection:{any_of:['gmail:fixture']},resource:{any_of:['threads']},
    operation:{any_of:['read']},exclusions:[]}]}));
  await writeAccount(account);
  const gate=await createLocalAuthorizationGate({accountConfig:accountPath,principal:'operator',context:{principal:'operator',contextCid:cid('d')}});
  const current=async () => {const decision=await gate.authorize('acquisition',{connection:'gmail:fixture',resource:'threads',operation:'read'},
    {subjectCid:scope.runInvocationCid});if(decision.action!=='dispatch')throw Object.assign(new Error('GmailReadDenied'),{code:'GmailReadDenied'});};
  const credential={control,journal,ca:cert,resolveSecret:async () => {state.resolutions++;await state.resolved?.();return state.secret;}};
  binding=openHttpsCredentialBinding({...credential,scope,maxSecretBytes:128});
  if(accounted)row=await threadRowOwner(() => closeHttpsCredentialBinding(binding)==='closed', factsWire, format, selection);
  const initialAuthorization={grant,scope,useId:'initial'};
  const options={moon:provider,mailbox:'support+box@example.test',names:Object.keys(threadRowSchema),initialAuthorization,
    credential:{...credential,binding},limits:threadReadLimits,current,
    authorizationFor:({operation,index}) => operation===GMAIL_THREAD_LIST_OPERATION
      ? {grant,scope,useId:`list-${index}`} : {grant:getGrant,scope:getScope,useId:`get-${index}`},
    chargeResponse:body => {state.charges++;return row!.charge(body);},
    consumeObservation:charge=>row!.observation(charge),
    consumePage:(rows,{charge}) => {row!.page(rows,charge);state.rows.push(...rows as readonly unknown[]);}} satisfies ReadOptions;
  return {root,state,row,journal,binding,scope,grant,getScope,getGrant,control,sign,current,writeAccount,options,
    read:(overrides?: Partial<ReadOptions>)=>{assert.ok(row,'the direct reader fixture requires its original RowRun');
      return readGmailThreads({...options,...overrides});}};
}
