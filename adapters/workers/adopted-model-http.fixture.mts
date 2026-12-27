import type {Execution, RunReference, SignedCheckpointAnswer} from '@actql/sdk';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';
import {options, session, testInstallation} from './installed-host.fixture.mjs';
import {observeJournalWrites} from './installed-journal-observer.fixture.mjs';

type InstallInput = {
  originals: WorkerdHostInstallation['originals'];
  files: Readonly<Record<string, string>>;
  program: Readonly<Record<string, unknown>>;
};

function install({originals, files}: InstallInput) {
  const starts: RunReference[] = [];
  const dispatchFailures: unknown[] = [];
  const base = testInstallation(originals, (event, detail) => {
    if (event === 'physical_start_reserved') starts.push((detail as {ref: RunReference}).ref);
    if (event === 'dispatch_failed') dispatchFailures.push(detail);
  });
  const encoder = new TextEncoder();
  const open = installWorkersHost({...base, adoptOperator: true, storage: {...base.storage,
    readEffectiveAccount(destination) {
      const account = encoder.encode('numeric-operator');
      destination.set(account);
      return account.length;
    },
    projectFiles: Object.entries(files).map(([path, text]) => ({path, bytes: encoder.encode(text)})),
  }});
  return {open, starts, dispatchFailures};
}

async function snapshot(run: Execution) {
  const state = await run.status();
  const result = run.result('answer');
  const rows = state.result_available ? await result.all() : undefined;
  const resultArtifactCid = state.result_available ? (await result.describe()).resultArtifactCid : undefined;
  // Status projects the current observation time even when the original Run,
  // revision, control and Result are unchanged.
  const {updated_at: _observedAt, result_availability: availability, ...retained} = state;
  const resultAvailability = availability && Object.fromEntries(Object.entries(availability)
    .map(([name, {observed_at: _checkedAt, ...original}]) => [name, original]));
  return {state: {...retained, result_availability: resultAvailability}, ref: run.ref, rows, resultArtifactCid};
}

let installation: ReturnType<typeof install> | undefined;
const modelRows: {namespace: string; key: string; digest: Promise<string>; read: () => Uint8Array | undefined}[] = [];

async function digest(bytes: Uint8Array | undefined) {
  if (bytes === undefined) throw new Error('The original Model Journal row is missing');
  const hash = await crypto.subtle.digest('SHA-256', new Uint8Array(bytes));
  return Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, '0')).join('');
}

function describe(value: unknown) {
  return JSON.stringify(value, (_key, item) => {
    if (typeof item === 'bigint') return item.toString();
    if (item && typeof item === 'object' && '$tag' in item) return {...item, $tag: item.$tag};
    return item;
  });
}

export default {
  async fetch(request: Request) {
    try {
      const path = new URL(request.url).pathname;
      if (path === '/submit') {
        const input = await request.json() as InstallInput;
        installation = install(input);
        modelRows.length = 0;
        observeJournalWrites((namespace, original) => {
          if (namespace === 'client_model_call_originals' || namespace === 'client_model_call_settlements') {
            modelRows.push({namespace, key: original.key, digest: digest(original.body), read: original.read});
          }
        });
        const {open, starts, dispatchFailures} = installation;
        // Close the explicit installation opening before the SDK submits to it.
        await session(await open(options), async () => {});
        return Response.json(await session(await open(options), async client => {
          const checked = await client.check(input.program, {kind: 'program', scope: 'bound_input'});
          if (checked.outcome !== 'completed' || checked.report.verdict !== 'verified') {
            throw new Error(JSON.stringify(checked));
          }
          const run = await client.start(input.program, {requestId: 'owned-model'});
          const state = await run.wait({signal: AbortSignal.timeout(12_000)});
          if (state.status !== 'waiting_checkpoint' || state.checkpoint?.kind !== 'model_invocation') {
            throw new Error(describe({state, dispatchFailures}));
          }
          const page = await client.checkpoints({checkpointId: state.checkpoint.checkpoint_id});
          return {state, ref: run.ref, summary: page.items[0], starts, modelRows: modelRows.length};
        }));
      }
      if (installation && (path === '/resolve' || path === '/reopen')) {
        const {ref, signed} = await request.json() as {ref: RunReference; signed?: SignedCheckpointAnswer};
        const {open, starts, dispatchFailures} = installation;
        const before = starts.length;
        const result = await session(await open(options), async client => {
          const run = await client.attach(ref);
          let resolution;
          if (path === '/resolve' && signed) {
            try {
              resolution = await client.resolveCheckpoints([signed]);
            } catch (error) {
              const state = await run.status().catch(statusError => String(statusError));
              throw new Error(describe({resolution: String(error), state, dispatchFailures}));
            }
            await run.wait({until: 'terminal', signal: AbortSignal.timeout(12000)});
          }
          return {snapshot: await snapshot(run), starts: starts.slice(before), resolution};
        });
        const evidence = await Promise.all(modelRows.map(async row => ({namespace: row.namespace,
          key: row.key, digest: path === '/reopen' ? await digest(row.read()) : await row.digest})));
        return Response.json({...result, evidence});
      }
      return new Response('Unexpected fixture request', {status: 400});
    } catch (error) {
      return new Response(`${String(error)}\n${describe(error instanceof Error ? error.cause : undefined)}`,
        {status: 500});
    }
  },
};
