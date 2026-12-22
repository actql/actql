import {ledgerUsageSnapshot} from '../../../host-common/runtime-core.mjs';
import {ledgerUsageFieldsFor} from '../../../host-node/fixtures/ledger-usage.mjs';
// Shared actual GitHub Credential/SQLite/HTTPS caller fixture. It exercises
// existing Owners with explicit fixture authority; it is not normal funding.
import assert from 'node:assert/strict';
import {generateKeyPairSync, randomUUID} from 'node:crypto';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {runtimeCore} from '../../../host-common/runtime-core.mjs';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';
import {rowSourceCheckEnvironment} from '../../../host-node/installed-row-source.mjs';
import {callHttpsCredentialResource, openHttpsCredentialBinding, closeHttpsCredentialBinding} from '../../../site-node/https-credential-resource.mjs';
import {openSqliteCredentialJournal} from '../../../site-node/sqlite-credential-journal.mjs';
import {signRemoteCredentialGrant} from '../../../site-node/remote-credential-signature.mjs';
import {GITHUB_GRAPHQL_READ_OPERATION, prepareGitHubRead,
  prepareGitHubSourceReadSequence} from '../site/github-issue-graphql-read.mjs';
import {runNodeConnectorRead} from '../../../host-common/node-connector-read.mjs';
import type {NodeConnectorReadOptions, Prefix, Response, Row} from '../../../host-common/node-connector-read.mjs';
import {graphqlRoute} from './github-graphql.fixture.mjs';
import type {TestContext} from 'node:test';

type SequenceOptions = Parameters<typeof import('../site/github-issue-graphql-read.mjs').prepareGitHubSourceReadSequence>[0];
type DriverOptions = Omit<NodeConnectorReadOptions, 'consumeObservation' | 'consumePage'> & Readonly<{
  moon: SequenceOptions['moon']; repository: SequenceOptions['repository']; limits: SequenceOptions['limits'];
  filters?: Readonly<{state: string; labels?: readonly string[]; since?: string}>;
  chargePage?(body: Response['body']): unknown;
  consumeObservation?(charge: unknown): unknown;
  consumePage?(rows: readonly Row[], page: number, ticket: Readonly<{charge: unknown}>): unknown;
}>;
type World = ReturnType<Parameters<typeof graphqlRoute>[0]>;
type ServerOptions = NonNullable<Parameters<typeof openHttpsExchangeFixture>[1]>;
type Resource = 'issues' | 'pull_requests' | 'issue_comments';
type FixtureOptions = Readonly<{faults?: ServerOptions['faults']; beforeAuthorize?: (index: number) => unknown;
  accounted?: boolean; resource?: Resource}>;
type Binding = ReturnType<typeof openHttpsCredentialBinding>;
type Credential = Pick<Parameters<typeof openHttpsCredentialBinding>[0], 'resolveSecret'> & {
  control: ReturnType<typeof runtimeCore>['remoteCredentialControl'];
  journal: ReturnType<typeof openSqliteCredentialJournal>;
  ca: Awaited<ReturnType<typeof openHttpsExchangeFixture>>['ca'];
  now: () => number;
  binding?: Binding;
};
type SourceView = Readonly<{resource: string; source_ref: string; view_cid: string; carrier_schema_cid: string}>;
type Declared = Parameters<typeof rowSourceCheckEnvironment>[1] & Readonly<{views: readonly SourceView[]}>;
type SequenceContracts = Readonly<{execution_contracts: Readonly<Record<string, unknown>>}>;
export type GitHubReadCommon = Parameters<typeof import('../host/installed-github-source.mjs').restoreGitHubDeclaration>[0] & Readonly<{
  clientProgramCheckEnvironment(wire: string, cid: string, textTime: boolean, veca: boolean, rela: boolean,
    sga: boolean, tea: boolean, calendar: boolean, textRank: boolean): unknown;
  clientProgramPrepareSourceWithParameters(program: string, format: string, environment: unknown,
    publication: string, parameters: undefined, optional: undefined): unknown;
  clientProgramPreparationReady(preparation: unknown): unknown;
  clientProgramPreparationIssueCode(preparation: unknown): string;
  clientPrepareInstalledSequenceContracts(registry: string, values: string, fragment: string, ordered: string): unknown;
  clientProgramPrepareLocalQueryRequirement(program: unknown, stageIndex: number, inputIndex: number,
    contracts: unknown, values: string, fragment: string, ordered: string): unknown;
  clientProgramRowSourcePrepareAcquisition(declaration: unknown, requirement: unknown, query: string, evidence: string): unknown;
  clientProgramAcquisitionLedger(sources: number, parallelism: number, transfer: bigint,
    retention: bigint, execution: bigint, mode: number): unknown;
  clientProgramMultiCapturedLedgerUsage(ledger: unknown): unknown;
  clientProgramRowSourceStartAccounted(acquisition: unknown, request: string, stopped: () => boolean,
    ledger: unknown, transfer: bigint, execution: bigint): unknown;
  clientProgramRowSourceBegin(run: unknown, bytes: number, pages: number, rows: number, capacity: undefined): unknown;
  clientProgramRowSourceChargePage(run: unknown, body: Uint8Array): unknown;
  clientProgramRowSourceConsumeObservationCharge(run: unknown, charge: unknown): unknown;
  clientProgramRowSourceAcceptChargedPage(run: unknown, charge: unknown, body: Uint8Array): unknown;
  clientProgramRowSourceFinish(run: unknown): unknown;
  clientProgramRowSourceCapture(run: unknown): unknown;
  clientProgramRowSourceCaptureSource(capture: unknown): unknown;
  clientProgramIdentifyCapturedSourceRelation(source: unknown): unknown;
  clientProgramCapturedSourceRowCount(relation: unknown): number;
  clientProgramRowSourceCloseAccounted(run: unknown): unknown;
}>;
const commonMoon = await import(new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href) as GitHubReadCommon;
const moon = await import(new URL('../../../../_build/js/release/build/connectors/github/host_node/host_node.js', import.meta.url).href) as DriverOptions['moon'];

const control = runtimeCore(commonMoon).remoteCredentialControl;
const cid = (digit: string) => `sha256:${digit.repeat(64)}`;
const A = {nodeId: 'R_A', databaseId: 1296269, nameWithOwner: 'octo/hello'};

export async function openGitHubReadFixture(t: TestContext, state: World,
  {faults = [], beforeAuthorize, accounted = false, resource = 'issues'}: FixtureOptions = {}) {
  assert.ok(resource === 'issues' || resource === 'pull_requests' || resource === 'issue_comments');
  const fixture = await openHttpsExchangeFixture(t, {faults,
    routes: [graphqlRoute(() => state)]});
  const root = await mkdtemp(join(tmpdir(), 'actql-github-graphql-'));
  const authority = generateKeyPairSync('ed25519');
  await writeFile(join(root, 'credential-authority.key'), authority.privateKey.export({format: 'pem', type: 'pkcs8'}), {mode: 0o600});
  await writeFile(join(root, 'credential-authority.pub'), authority.publicKey.export({format: 'pem', type: 'spki'}));
  const journal = openSqliteCredentialJournal(join(root, 'journal'), {
    credentialAuthorities: new Map([['authority-a',
      new Map([['key-a', authority.publicKey]])]]),
  });
  let binding: Binding | undefined;
  let rowRun: Awaited<ReturnType<typeof accountedGitHubRows>> | undefined;
  t.after(async () => {
    if (binding !== undefined) assert.equal(closeHttpsCredentialBinding(binding), 'closed');
    if (rowRun !== undefined) rowRun.close();
    journal.close();
    if (process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1') {
      await writeFile(join(root, 'physical-requests.json'), JSON.stringify(fixture.seen()), {mode: 0o600});
      t.diagnostic(`Retained GitHub GraphQL credential fixture: ${root}`);
    } else await rm(root, {recursive: true, force: true});
  });
  const scope = Object.freeze({
    issuerAuthority: 'authority-a', principal: 'principal-a',
    namespaceId: 'namespace-a', environment: 'production', siteKey: 'site-a',
    siteGeneration: 1, runtimeBundleCid: cid('a'),
    connectorRegistration: 'github', connectorRevision: 'github/0.1',
    resourceOrigin: fixture.origin, operation: GITHUB_GRAPHQL_READ_OPERATION,
    runInvocationCid: cid('b'), taskAttempt: 1, dispatchRequestCid: cid('c'),
    expiresUnixMilliseconds: 2_000_000_000_000n, maxUses: 32,
  });
  const grant = control.prepare(scope);
  journal.acceptGrant(signRemoteCredentialGrant(grant, control,
    {keyId: 'key-a', privateKey: authority.privateKey}), control);
  const credential: Credential = {control, journal, resolveSecret: async () => 'token-a',
    ca: fixture.ca, now: () => 1_999_999_999_999};
  if (accounted) {
    binding = openHttpsCredentialBinding({...credential, scope, maxSecretBytes: 128});
    credential.binding = binding;
    rowRun = await accountedGitHubRows(() => closeHttpsCredentialBinding(binding!) === 'closed', resource);
  }
  let reads = 0;
  const read = async (overrides: Partial<DriverOptions> = {}) => {
    const id = reads++;
    const options: DriverOptions = {moon, repository: A,
      credential,
      callResource: callHttpsCredentialResource,
      authorizationFor: async index => {
        await beforeAuthorize?.(index);
        return {grant, scope, useId: `read-${id}-${index}`};
      },
      limits: {maxPages: 5, maxRows: 100, maxBytes: 100_000,
        maxNodes: 10_000, maxDepth: 32, perPage: 100,
        maxRequestBytes: 16_384, maxSubjects: 100},
      ...(rowRun === undefined ? {} : {chargePage: rowRun.charge,
        consumeObservation: rowRun.observe, consumePage: rowRun.page}),
      ...overrides};
    const {moon: decoder, repository, filters = {state: 'all'}, limits,
      chargePage, consumeObservation, consumePage} = options;
    const rows: Row[] = [];
    // Unmodified requests exercise the production GitHub sequence. The
    // fixture supplies the physical child and records the original rows.
    if (rowRun === undefined && beforeAuthorize === undefined && Object.keys(overrides).length === 0) {
      const nonce = `read-${id}`;
      const initial = {grant, scope, useId: `${nonce}-read-0`};
      const project = (method: (...args: unknown[]) => unknown, receiver: unknown, args: readonly unknown[]) =>
        Reflect.apply(method, receiver, args);
      const managed = prepareGitHubSourceReadSequence({moon: decoder, site: {credential}, repository, limits,
        preparedRead: {resource, nonce, runInvocationCid: scope.runInvocationCid,
          dispatchRequestCid: scope.dispatchRequestCid},
        originalAuthorization: initial, retireProjection: project,
        responseCapacity() {assert.fail('the exercise supplies the fixture transport');},
      });
      try {
        await managed.read({project, consumeObservation() {}, consumePage(items: readonly Row[]) {
          rows.push(...items);
        }, readChild(plan: {prepare(): {original: Parameters<typeof callHttpsCredentialResource>[0]}}) {
          return callHttpsCredentialResource(plan.prepare().original);
        }}, initial);
        return Object.freeze({rows: Object.freeze(rows), complete: true});
      } finally {
        assert.equal(managed.retire(), true);
      }
    }
    // Explicit fault and accounting ports exercise the same exchange and
    // codec, with authority, ticket or filter controls supplied by the test.
    const prefix: Prefix = {read: undefined};
    let charge: unknown;
    try {
      const pages = await runNodeConnectorRead({
        ...options,
        consumeObservation() {
          if (chargePage !== undefined && consumeObservation === undefined) {
            const code = 'GitHubObservationNotAdmitted';
            throw Object.assign(new Error(code), {code});
          }
          return consumeObservation?.(charge);
        },
        async consumePage(pageRows, page) {
          if (consumePage !== undefined) await consumePage(pageRows, page, Object.freeze({charge}));
          for (const row of pageRows) rows.push(row);
        },
      }, {
        prefix, originalChanged: 'GitHubResponseOriginalChanged',
        prepare: () => prepareGitHubRead(decoder, resource, repository, limits, filters,
          chargePage !== undefined && (consumeObservation === undefined || consumePage === undefined),
          (method, args) => Reflect.apply(method, decoder, args)),
        run: (read, ports) => decoder.githubRunRead(read, chargePage === undefined ? ports : {
          ...ports,
          async send(...args) {
            const response = await ports.send(...args);
            ports.current();
            charge = await chargePage(response.body);
            return response;
          },
        }),
      });
      return Object.freeze({rows: Object.freeze(rows), pages, complete: true});
    } finally {
      if (prefix.read !== undefined) {
        assert.equal(decoder.githubRetireRead(prefix.read), true);
        prefix.read = undefined;
      }
    }
  };
  return {fixture, journal, read, rowRun, credential};
}

export async function accountedGitHubRows(verifyTransport: () => boolean, resource: Resource = 'issues') {
  const read = (name: string) => readFile(new URL('../../../../' + name, import.meta.url), 'utf8');
  const declaration = checked(commonMoon.clientProgramRowSourceRestoreRelationDeclaration(
    'gh', 'github', 'github/0.1', await read('src/connectors/github/source-views.json'), undefined));
  const declared = JSON.parse(commonMoon.clientProgramRowSourceDeclarationJson(declaration)) as Declared;
  const environment = rowSourceCheckEnvironment((await read('spec/local-check-environment.json')).trimEnd(), declared);
  const check = commonMoon.clientProgramCheckEnvironment(environment.wire, environment.evidenceCid,
    false, false, true, false, false, false, false);
  const view = declared.views.find(view => view.resource === resource);
  assert.ok(view);
  const publication = JSON.stringify({environmentCid: environment.evidenceCid, aliases: [{name: `gh.${resource}`,
    sourceRef: view.source_ref, sourceViewContractCid: view.view_cid, schemaContractCid: view.carrier_schema_cid}]});
  // This component explicitly selects the Query acquisition profile. Ordinary
  // unfiltered input uses the separate managed Whole-input path.
  const preparation = commonMoon.clientProgramPrepareSourceWithParameters(
    resource === 'issues' ? 'SELECT number, comments, state_reason, assignees, labels, url FROM gh.issues WHERE TRUE ORDER BY number'
      : resource === 'pull_requests' ? 'SELECT * FROM gh.pull_requests WHERE TRUE ORDER BY number'
      : 'SELECT * FROM gh.issue_comments WHERE TRUE ORDER BY id',
    'sql', check, publication, undefined, undefined);
  const program = commonMoon.clientProgramPreparationReady(preparation);
  assert.ok(program, commonMoon.clientProgramPreparationIssueCode(preparation));
  const aoa = JSON.parse(await read('spec/contracts/actql-aoa.json')) as SequenceContracts;
  const values = JSON.stringify(aoa.execution_contracts['REL.values']);
  const fragment = JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']);
  const ordered = JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
  const installedContracts = checked(commonMoon.clientPrepareInstalledSequenceContracts(
    await read('spec/dependencies/aoa-pipeline-registry.json'), values, fragment, ordered));
  const requirement = checked(commonMoon.clientProgramPrepareLocalQueryRequirement(program, 0, 0,
    installedContracts, values, fragment, ordered));
  const acquisition = checked(commonMoon.clientProgramRowSourcePrepareAcquisition(declaration, requirement,
    await read('spec/contracts/actql-query-acquisition.json'), await read('spec/contracts/actql-query-process-evidence.json')));
  const ledger = checked(commonMoon.clientProgramAcquisitionLedger(1, 1, 100000n, 100000000n, 100000000n, 0));
  const run = checked(commonMoon.clientProgramRowSourceStartAccounted(acquisition, randomUUID(), verifyTransport,
    ledger, 100000n, 100000n));
  checked(commonMoon.clientProgramRowSourceBegin(run, 100000, 5, 100, undefined));
  let charges = 0;
  let observations = 0;
  let receivedBytes = 0;
  return {
    charge: (body: Uint8Array) => { charges++; receivedBytes += body.byteLength; return checked(commonMoon.clientProgramRowSourceChargePage(run, body)); },
    observe: (charge: unknown) => { observations++; return checked(commonMoon.clientProgramRowSourceConsumeObservationCharge(run, charge)); },
    page: (rows: readonly unknown[], _page: number, {charge}: Readonly<{charge: unknown}>) => checked(commonMoon.clientProgramRowSourceAcceptChargedPage(run, charge, Buffer.from(JSON.stringify(rows)))),
    finish() {
      checked(commonMoon.clientProgramRowSourceFinish(run));
      const capture = checked(commonMoon.clientProgramRowSourceCapture(run));
      const source = checked(commonMoon.clientProgramRowSourceCaptureSource(capture));
      const relation = checked(commonMoon.clientProgramIdentifyCapturedSourceRelation(source));
      return commonMoon.clientProgramCapturedSourceRowCount(relation);
    },
    counts: () => ({charges, observations}),
    receivedBytes: () => receivedBytes,
    transferredBytes: () => ledgerUsageSnapshot(commonMoon.clientProgramMultiCapturedLedgerUsage(ledger)).transferredBytes,
    heldBytes: () => ledgerUsageSnapshot(commonMoon.clientProgramMultiCapturedLedgerUsage(ledger)).heldBytes,
    close() {
      checked(commonMoon.clientProgramRowSourceCloseAccounted(run));
      assert.deepEqual(ledgerUsageFieldsFor(commonMoon.clientProgramMultiCapturedLedgerUsage(ledger), ["reservedTransferBytes","heldBytes","reservedRetentionBytes","reservedExecutionBytes"]), [0n, 0n, 0n, 0n]);
    },
  };
}
