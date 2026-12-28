// Independent ABI replies for testing the installed SDK transport. The
// installed runtime's admission and journal have separate acceptance cases.
import type {Client} from '@actql/sdk';
import {openInstalledSdkHost, type InstalledSdkOperations, type InstalledSdkPorts} from '../host-common/installed-sdk-port.mjs';
import {authorizedLocalResultFrames} from '../host-node/in-process-result.mjs';
import {originalSubmission, readySubmissionAttempt, submissionEpoch} from '../../packages/sdk/submission-fixture.mjs';

const ref = {namespaceId: 'worker', authorityScopeCid: submissionEpoch.authorityScopeCid,
  runDefinitionCid: 'sha256:' + 'b'.repeat(64)};
const connectionOptions = {mode: 'local', owner: 'local', durability: 'volatile'} as const;
const profile = {...connectionOptions, version: 'actql-client-host/0.1', scopeRef: 'worker',
  capabilities: ['aql-document'], submissionEpoch,
  limits: {maxReadWireBytes: 4096, maxRowWireBytes: 128, maxRowRetainedValueBytes: 512,
    maxRetainedValueBytes: 1024, maxRows: 10, maxBatchRows: 10, maxBatchRetainedValueBytes: 1024}};
const updated = '2026-10-09T00:00:00.000Z';
const state = {version: 'actql-run-state/0.1', run_id: 'worker-run', revision: 41,
  status: 'succeeded', updated_at: updated, next_action: {kind: 'read_result', results: ['answer']}, result_available: true,
  result_availability: {answer: {state: 'available', reason: 'confirmed_present', observed_at: updated}},
  control: {revision: 19, cancellation_requested: false, physical_stop: 'unknown'}};
const ok = <T,>(value: T) => ({$tag: 1 as const, _0: value});
const wire = (value: unknown) => ok(JSON.stringify(value));

export async function exercise({signal, observeClient, observeWaitSignal}: {
  signal?: AbortSignal;
  observeClient?: (client: Client) => void;
  observeWaitSignal?: (signal: AbortSignal) => void;
} = {}) {
  const events: string[] = [];
  const original = {}, lease = {};
  const check = (value: unknown, name: string) => {
    if (value !== lease) throw Error('ForeignLease');
    events.push(name);
  };
  const operations: Partial<InstalledSdkOperations> = {
    clientAcquireInstalledLocalSdk(value, owns) {
      if (value !== original || owns) throw Error('ForeignRuntime');
      return ok(lease);
    },
    clientInstalledLocalConnect(value) {check(value, 'connect'); return wire(profile);},
    async clientInstalledLocalSubmit(value, request) {
      check(value, 'submit');
      return wire(readySubmissionAttempt(JSON.parse(request), {ref, durability: 'volatile', revision: 1}));
    },
    async clientInstalledLocalStatus(value) {check(value, 'status'); return wire(state);},
    async clientInstalledLocalWait(value, _request, _now, _stopped, delay) {
      check(value, 'wait');
      if (observeWaitSignal !== undefined) await delay(0);
      return wire(state);
    },
    async clientInstalledLocalRead(value, request, write, finish) {
      check(value, 'read');
      if (JSON.parse(request).format !== 'jsonl') throw Error('InvalidDelivery');
      const row = new TextEncoder().encode('{"label":"日本"}\n');
      if (!await write(row.slice(0, 11)) || !await write(row.slice(11)) || !await finish()) throw Error('SinkClosed');
      return ok(undefined);
    },
    clientInstalledLocalCancellation(value, request, record) {
      check(value, 'cancel');
      if (!record) throw Error('UnexpectedLookup');
      const {cancelId, expectedRevision, attemptRef} = JSON.parse(request);
      return wire({kind: 'already_satisfied', attemptRef,
        cancellation: {ref, cancelRef: {...ref, cancelId, expectedRevision}, kind: 'already_terminal', revision: 19}});
    },
    clientSealInstalledLocalSdk(value) {check(value, 'seal');},
    async clientCloseInstalledLocalSdk(value) {check(value, 'release'); return ok(undefined);},
    async clientCloseInstalledLocalRuntime(value) {
      if (value !== original) throw Error('ForeignRuntime');
      events.push('close');
      return ok(undefined);
    },
  };
  const ports: InstalledSdkPorts = {authorizedLocalResultFrames, now: Date.now, requestSite: () => undefined,
    engine: () => async () => {throw Error('UnexpectedEngine');},
    discoverSite: async () => {throw Error('UnexpectedDiscovery');},
    observeOperation: undefined, decision: undefined, yieldTurn: async () => true,
    async delay(_milliseconds, pending) {
      observeWaitSignal?.(pending);
      return true;
    }};
  const host = await openInstalledSdkHost(operations as InstalledSdkOperations, ok(original), false,
    async () => ({connectionOptions, ports}));
  try {
    const client = await host.connect();
    observeClient?.(client);
    try {
      const run = await client.startSource('{"version":"actql/0.1"}',
        {format: 'json', submissionRef: originalSubmission('worker'), attemptId: 'first'});
      const status = await run.status();
      const waited = await run.wait({signal});
      const rows = await run.result('answer').all();
      const cancelled = await run.cancel({cancelId: 'original', expectedRevision: 19});
      return {status: status.status, waited: waited.status, rows, cancellation: cancelled.kind, events};
    } finally {await client.close();}
  } finally {await host.close();}
}

export default {async fetch() {return Response.json(await exercise());}};
