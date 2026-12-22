import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {once} from 'node:events';
import {createServer} from 'node:http';
import {createServer as createHttpsServer} from 'node:https';
import {mkdtemp} from 'node:fs/promises';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect, type Client} from '../../../../packages/sdk/index.mjs';
import {assertNoLegacyModelDatabases, observeLegacyModelDatabaseOpens}
  from '../../../../scripts/fixtures/model-resource-cut.fixture.mjs';
import {openInstalledRemoteHttpHost} from '../../../host-node/embedded-local.mjs';
import {createInstalledEffectSite} from '../../../host-node/installed-effect-site.mjs';
import type {RunJournalRowDispatch} from '../../../host-node/installed-row-effect-physical-route.mjs';
import {fixtureCertificates} from '../../../site-node/https-exchange-fixture.mjs';
import {salesforceEffectSiteHooks} from '../host/installed-salesforce-effect-hooks.mjs';
import type {effectProgram, ValuesInstallation} from './installed-salesforce-provider.fixture.mjs';

export {accountConfiguration, effectProgram, installedEffect, installedSalesforceValues,
  loadSalesforceValuesInWorker, moon, recordEntry, salesforceMoon} from './installed-salesforce-provider.fixture.mjs';

type EffectSiteOptions = Parameters<typeof createInstalledEffectSite>[0];
type CaptureHook = Parameters<typeof salesforceEffectSiteHooks>[0];
type PhysicalWrite = Parameters<Parameters<RunJournalRowDispatch>[0]['project']>[0];

export async function openSalesforceValuesHost(installation: ValuesInstallation,
  keys = {host: generateKeyPairSync('ed25519'), reviewer: generateKeyPairSync('ed25519')},
  {leaseMs, https = false, checkpointTtlMs, beforeRecoveredDispatch, beforeRecoveredObservation,
    beforeProjection, afterRecoveredPreparation, observe}:
    {leaseMs?: number; https?: boolean; checkpointTtlMs?: number;
    afterRecoveredPreparation?(stage: Awaited<ReturnType<ReturnType<typeof salesforceEffectSiteHooks>['prepareRecovered']>>): void;
    observe?(event: string, detail: unknown): void;
    beforeRecoveredDispatch?(memberIndex: number, rowIndex: number): void;
    beforeRecoveredObservation?(): void;
    beforeProjection?(requestCid: string, physical: PhysicalWrite): void} = {}) {
  const owner = userInfo().username;
  const directory = join(installation.root, 'host');
  const account = installation.profile.accountConfigurationWire;
  const installed = await installation.load();
  const hooks = salesforceEffectSiteHooks(installed as CaptureHook);
  const captured: unknown[] = [];
  const captureFailures: unknown[] = [];
  const dispatchFailures: unknown[] = [];
  const observeProjection = <Response extends Readonly<{claimed: boolean}>>(
      dispatch: (work: Parameters<RunJournalRowDispatch>[0]) => Promise<Response>): typeof dispatch =>
    beforeProjection === undefined ? dispatch : work => dispatch({...work, project(physical) {
      beforeProjection(work.requestCid, physical);
      return work.project(physical);
    }});
  const effectInstallation = createInstalledEffectSite({
    ...hooks,
    leaseMs,
    async prepareJournalRecovery(facts: Parameters<typeof hooks.prepareJournalRecovery>[0]) {
      const prepare = async (recoveryFacts: typeof facts) => {
        const stage = await hooks.prepareJournalRecovery(recoveryFacts);
        afterRecoveredPreparation?.(stage);
        return stage;
      };
      const original = facts.journalRecovery;
      if (original === undefined ||
          (beforeRecoveredDispatch === undefined && beforeRecoveredObservation === undefined && beforeProjection === undefined)) {
        return prepare(facts);
      }
      const recovery = {...original};
      if ((beforeRecoveredDispatch !== undefined || beforeProjection !== undefined) && original.dispatch !== undefined) {
        const originalDispatch = original.dispatch;
        recovery.dispatch = recorded => {
          const dispatch = observeProjection(originalDispatch(recorded));
          return work => {
            beforeRecoveredDispatch?.(work.memberIndex, work.rowIndex);
            return dispatch(work);
          };
        };
      }
      if (beforeRecoveredObservation !== undefined) {
        recovery.recover = async (...args) => {
          beforeRecoveredObservation();
          return original.recover(...args);
        };
      }
      return prepare({...facts, journalRecovery: recovery});
    },
    async prepareCaptured(facts: Parameters<EffectSiteOptions['prepareCaptured']>[0]) {
      try {
        const stage = await hooks.prepareCaptured(facts as unknown as Parameters<typeof hooks.prepareCaptured>[0]);
        assert.ok(stage && 'captureWire' in stage);
        captured.push(JSON.parse(facts.control.effectComputationPreviewWire(stage.preview)));
        const prepareDirectDispatch = stage.prepareDirectDispatch;
        if (beforeProjection !== undefined && prepareDirectDispatch !== undefined) {
          return Object.freeze({...stage,
            prepareDirectDispatch(binding: Parameters<typeof prepareDirectDispatch>[0]): ReturnType<typeof prepareDirectDispatch> {
              const invoke = prepareDirectDispatch(binding);
              return dispatch => invoke(observeProjection(dispatch));
            }});
        }
        return stage;
      } catch (error) {
        captureFailures.push(error);
        throw error;
      }
    },
  } as unknown as EffectSiteOptions);
  const verifyDatabases = observeLegacyModelDatabaseOpens(join(directory, 'state', 'client.sqlite3'));
  let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
  let server: ReturnType<typeof createServer> | ReturnType<typeof createHttpsServer> | undefined;
  let previousTrust: string[] | undefined;
  let client: Client | undefined;
  let closing: Promise<void> | undefined;
  const close = () => closing ??= closeHost();
  async function closeHost() {
    try {
      try {
        await client?.close();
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
      try { verifyDatabases(); }
      finally { if (previousTrust !== undefined) setDefaultCACertificates(previousTrust); }
    }
  }
  installation.onClose(close);
  host = await openInstalledRemoteHttpHost({directory, workspaceId: 'salesforce-values',
    ...(!https && {loopbackHttp: true}), effectInstallation,
    authenticate: header => header === 'Bearer salesforce-fixture' ? owner : undefined,
    authorization: {accountConfiguration: account, reviewReaders: [owner], leaseMs, checkpointTtlMs,
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: owner,
        publicKey: keys.reviewer.publicKey.export({format: 'pem', type: 'spki'})}],
      hostKey: {keyId: 'host', privateKey: keys.host.privateKey.export({format: 'pem', type: 'pkcs8'})},
      observe(event: string, detail: unknown) {
        if (event === 'dispatch_failed' || event === 'effect_preflight_failed') dispatchFailures.push(detail);
        observe?.(event, detail);
      }}});
  if (https) {
    const tlsRoot = await mkdtemp(join(installation.root, 'host-tls-'));
    const {ca, cert, key} = await fixtureCertificates(tlsRoot);
    previousTrust = getCACertificates('default');
    setDefaultCACertificates([...previousTrust, ca.toString('utf8')]);
    server = createHttpsServer({cert, key}, host.handler);
  } else {
    server = createServer(host.handler);
  }
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert(address && typeof address === 'object');
  const endpoint = https ? `actql://127.0.0.1:${address.port}/salesforce-values`
    : `actql://localhost:${address.port}/salesforce-values?transport=http`;
  const submitter = await connect(endpoint, {token: 'salesforce-fixture'});
  client = submitter;
  const start = (document: ReturnType<typeof effectProgram>, nonce: string) =>
    submitter.startSource(JSON.stringify(document),
      {format: 'json', submissionRef: submitter.newSubmission({nonce})});
  return {installed, captured, captureFailures, dispatchFailures, keys, client: submitter, close, start,
    verifyDatabases,
    async run(document: ReturnType<typeof effectProgram>, nonce: string) {
      return (await start(document, nonce)).wait({signal: AbortSignal.timeout(12_000)});
    }};
}
