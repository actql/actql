import assert from 'node:assert/strict';
import {generateKeyPairSync, sign, type KeyObject} from 'node:crypto';
import {once} from 'node:events';
import {createServer} from 'node:http';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {setTimeout} from 'node:timers/promises';
import {connect, type CheckpointSigner, type Client} from '../../../packages/sdk/index.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens}
  from '../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {checked} from '../../host-common/runtime-result.mjs';
import {openInstalledRemoteHttpHost} from '../embedded-local.mjs';
import {prepareInstalledPhysicalWritePlanRecipe} from '../installed-effect-plan.mjs';
import {createInstalledEffectSite} from '../installed-effect-site.mjs';
import {installedRowEffectConstructionLimits, installedRowEffectUnit, type createInstalledRowEffect}
  from '../installed-row-effect.mjs';
import type {JournalEffectCapture} from '../installed-row-effect-capture-stage.mjs';

const captureOutcome = new Set(['waiting_checkpoint', 'failed', 'cancelled', 'succeeded', 'needs_reconciliation']);
const pem = (key: KeyObject) => key.export({format: 'pem', type: key.type === 'private' ? 'pkcs8' : 'spki'});

type Effect = Awaited<ReturnType<typeof createInstalledRowEffect>>;
type EffectSite = Parameters<typeof createInstalledEffectSite>[0];
type PrepareJournalRecovery = NonNullable<EffectSite['prepareJournalRecovery']>;
type RecoveryStage = Awaited<ReturnType<PrepareJournalRecovery>>;

export function combinedRowFixtureKeys() {
  return {host: generateKeyPairSync('ed25519'), reviewer: generateKeyPairSync('ed25519')};
}

export function combinedRowFixtureAccount(connection: string, resource: string,
  {resultNames = [], effectOutcome = 'delegate'}: Pick<Options<unknown>, 'resultNames' | 'effectOutcome'> = {}) {
  const owner = userInfo().username;
  return JSON.stringify({version: 'actql-execution-account-config/0.1', account_id: 'row-effect-fixture',
    entries: [
      {entry_id: 'fixture-effect', outcome: effectOutcome, principal: {any_of: [owner]},
        connection: {any_of: [connection]}, resource: {any_of: [resource]},
        operation: {any_of: ['effect']}, exclusions: []},
      {entry_id: 'fixture-read', outcome: 'allow', principal: {any_of: [owner]},
        connection: {any_of: [connection]}, resource: {any_of: [resource]},
        operation: {any_of: ['read']}, exclusions: []},
      {entry_id: 'host-observe', outcome: 'allow', principal: {all: true},
        connection: {any_of: ['actql-remote-host']}, resource: {any_of: [...resultNames.map(name => `result/${name}`), 'run'].sort()},
        operation: {any_of: ['read']}, exclusions: []},
      {entry_id: 'host-submit', outcome: 'allow', principal: {all: true},
        connection: {all: true}, resource: {all: true},
        operation: {any_of: ['write']}, exclusions: []},
    ]});
}
type CaptureMoon = Parameters<typeof installedRowEffectUnit>[0] & Readonly<{
  strategyPublicationAdmit(kind: 'compiled_plan', wire: string, maxBytes: number, maxNodes: number,
    maxDepth: number): unknown;
  clientProgramEffectCompilationCompiledPlanWire(compilation: unknown): string;
}>;
type Plan = Readonly<{invocationOwner: unknown;
  contractLimits: Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>}>;

type Options<Reads> = Readonly<{
  directory: string;
  effect: Effect;
  resource: string;
  resultNames?: readonly string[];
  effectOutcome?: 'allow' | 'delegate';
  observe?(event: string, detail: unknown): void;
  countReads(): Reads;
  inspectCapture?(capture: JournalEffectCapture): Promise<void> | void;
  observeRecovery?(previewWire: string, requestCids: readonly string[],
    parent: Parameters<PrepareJournalRecovery>[0]['managedEffect']): void;
  authorizeEvidenceRead?(binding: Readonly<{canonicalRequestCid: string}>): boolean;
  keys?: ReturnType<typeof combinedRowFixtureKeys>;
  resumeAfterAnswer?: boolean;
  onClose(close: () => Promise<void>): void;
}>;

export function fixtureRowWriteRecipe(moon: Parameters<typeof prepareInstalledPhysicalWritePlanRecipe>[0]['moon'],
  operation: string) {
  const construction = Object.freeze({nodes: 64n, text: 1024n, wire: 1024n});
  return prepareInstalledPhysicalWritePlanRecipe({moon, operation,
    inputLimits: installedRowEffectConstructionLimits(),
    construction: Object.freeze({retained: construction, workspace: construction}),
    limits: Object.freeze({maxRequestBytes: 1024, maxRecoveryBytes: 4096,
      maxResponseBytes: 4096, maxOutcomeBytes: 4096, maxTransferBytes: 4096})});
}

export async function openCombinedRowEffectFixture<Reads>(
  {directory, effect, resource, resultNames = [], effectOutcome = 'delegate', observe, countReads, inspectCapture, observeRecovery,
    authorizeEvidenceRead,
    keys = combinedRowFixtureKeys(), resumeAfterAnswer, onClose}: Options<Reads>) {
  const owner = userInfo().username;
  const reviewer = 'row-fixture-reviewer';
  const previews: {body: ReturnType<typeof JSON.parse>; reads: Reads}[] = [];
  const refusals: unknown[] = [];
  const verifyOpens = observeLegacyModelDatabaseOpens(join(directory, 'state', 'client.sqlite3'));
  const prepareRecovered = () => assert.fail('Only the combined Journal can resume this fixture');
  const prepareJournalRecovery: PrepareJournalRecovery = async facts => {
    assert.ok(observeRecovery, 'This fixture does not expect a resumed Effect');
    const originalRecovery = facts.journalRecovery;
    // Probe whether the combined response reader can honor the same
    // authorization callback as the standalone response reader.
    const journalRecovery: typeof originalRecovery = authorizeEvidenceRead === undefined ? originalRecovery : {
      ...originalRecovery!,
      recover(input, authorize, recorded, project, lookup) {
        assert.ok(originalRecovery);
        return originalRecovery.recover(input, async binding => {
          if (!authorizeEvidenceRead(binding)) return false;
          return authorize(binding);
        }, recorded, project, lookup);
      },
    };
    const recovered = await effect.prepareRecovered({...facts,
      journalRecovery,
      updateTargetSelections: facts.recovered.updateTargetSelections,
      assertUpdateSelectionCurrent: facts.recovered.assertUpdateSelectionCurrent});
    observeRecovery(facts.control.effectComputationPreviewWire(facts.recovered.computation.preview),
      recovered.receipt.members.flatMap(member => member.rowOwners.map(row => row.claim.canonicalRequestCid!)),
      facts.managedEffect);
    return recovered as unknown as RecoveryStage;
  };
  const site = createInstalledEffectSite({
    environmentWire: effect.environmentWire,
    prepareManagedPlan: effect.prepareManagedPlan,
    async prepareCaptured(facts) {
      const {compilation, control, retainEffectCapture} = facts;
      const moon = facts.moon as unknown as CaptureMoon;
      assert.ok(retainEffectCapture);
      const plan = facts.publicationPlan as Plan;
      const {maxWireBytes, maxNodes, maxDepth} = plan.contractLimits;
      try {
        const stage: unknown = await effect.prepareCaptured({...facts, plan, retainEffectCapture,
          unit: installedRowEffectUnit(moon, compilation),
          previewContext: {runDefinition: facts.definition, runInvocation: plan.invocationOwner,
            compiledPlan: checked(moon.strategyPublicationAdmit('compiled_plan',
              moon.clientProgramEffectCompilationCompiledPlanWire(compilation),
              maxWireBytes, maxNodes, maxDepth))}});
        assert.ok(stage && typeof stage === 'object' && 'captureWire' in stage &&
          typeof stage.captureWire === 'string');
        const capture = stage as JournalEffectCapture;
        previews.push({
          body: JSON.parse(control.effectComputationPreviewWire(capture.preview)),
          reads: countReads(),
        });
        await inspectCapture?.(capture);
        return capture;
      } catch (error) {
        refusals.push(error instanceof Error && 'code' in error ? error.code : undefined);
        observe?.('capture_refused', error);
        throw error;
      }
    },
    prepareRecovered,
    prepareJournalRecovery,
  });
  const accountConfiguration = combinedRowFixtureAccount(effect.connection, resource, {resultNames, effectOutcome});
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | undefined;
  let client: Client | undefined;
  let reviewerClient: Client | undefined;
  let closed = false;
  const close = async () => {
    if (closed) return;
    closed = true;
    try {
      try {
        await Promise.all([client?.close(), reviewerClient?.close()]);
      } finally {
        if (server?.listening) {
          const closed = once(server, 'close');
          server.close();
          server.closeAllConnections();
          await closed;
        }
        await host?.close();
      }
      await assertNoLegacyModelDatabases(directory);
    } finally {
      verifyOpens();
    }
  };
  onClose(close);
  host = await openInstalledRemoteHttpHost({directory, workspaceId: 'row-effect-fixture',
    loopbackHttp: true, effectInstallation: site,
    authenticate(header) {
      if (header === 'Bearer fixture-owner') return owner;
      if (header === 'Bearer fixture-reviewer') return reviewer;
    },
    authorization: {accountConfiguration, resumeAfterAnswer, observe, reviewReaders: [reviewer],
      reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer', principalId: reviewer,
        publicKey: pem(keys.reviewer.publicKey)}],
      hostKey: {keyId: 'host-key', privateKey: pem(keys.host.privateKey)}}});
  server = createServer(host.handler);
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address === 'object');
  const endpoint = `actql://localhost:${address.port}/row-effect-fixture?transport=http`;
  const submitter = await connect(endpoint, {token: 'fixture-owner'});
  client = submitter;
  reviewerClient = await connect(endpoint, {token: 'fixture-reviewer'});
  const signer: CheckpointSigner = {keyId: 'reviewer-key', reviewerId: 'reviewer',
    sign: bytes => sign(null, bytes, keys.reviewer.privateKey)};
  let ref: Awaited<ReturnType<Client['startSource']>>['ref'] | undefined;
  return {
    previews, refusals, reviewer: reviewerClient, submitter, signer, close,
    get ref() {assert.ok(ref); return ref;},
    async run(program: Record<string, unknown>, nonce: string, format: 'program' | 'json' | 'yaml' = 'json') {
      const submissionRef = submitter.newSubmission({nonce});
      const run = format === 'program' ? await submitter.start(program, {submissionRef})
        : await submitter.startSource(JSON.stringify(program), {format, submissionRef});
      ref = run.ref;
      const signal = AbortSignal.timeout(10_000);
      for (;;) {
        const state = await run.status({signal});
        if (captureOutcome.has(state.status)) return state;
        await setTimeout(25, undefined, {signal});
      }
    },
  };
}
