import {ClientError, type CancellationReference, type Execution, type RunReference, type SignedCheckpointAnswer} from '@actql/sdk';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';
import {options, session, testInstallation} from './installed-host.fixture.mjs';
import {forgetObservedPublication, observedPublication, observeJournalConnections, observeJournalWrites}
  from './installed-journal-observer.fixture.mjs';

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

async function snapshot(run: Execution, requirePublicationRead: boolean) {
  const state = await run.status();
  const result = run.result('answer');
  const rows = state.result_available ? await result.all() : undefined;
  const resultArtifactCid = state.result_available ? (await result.describe()).resultArtifactCid : undefined;
  const artifact = state.result_available ? observedPublication(run.ref, 'answer', requirePublicationRead)?.artifact : undefined;
  if (state.result_available && (!artifact || artifact.result_artifact_cid !== resultArtifactCid)) {
    throw new Error('The committed Journal Manifest does not match the Model Result description');
  }
  // Status projects the current observation time even when the original Run,
  // revision, control and Result are unchanged.
  const {updated_at: _observedAt, result_availability: availability, ...retained} = state;
  const resultAvailability = availability && Object.fromEntries(Object.entries(availability)
    .map(([name, {observed_at: _checkedAt, ...original}]) => [name, original]));
  return {state: {...retained, result_availability: resultAvailability}, ref: run.ref, rows, resultArtifactCid,
    logicalResultCid: artifact?.logical_result_cid};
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

async function observeMissingCredential(input: InstallInput) {
  const {open, starts, dispatchFailures} = install(input);
  const connections = {opened: 0, closed: 0};
  const stopConnections = observeJournalConnections(event => {connections[event]++;});
  const writes = {adoption: 0, credential: 0, attempts: 0};
  let adoption: {original: Uint8Array; read: () => Uint8Array | undefined} | undefined;
  const stopWrites = observeJournalWrites((namespace, {key, body, read}) => {
    if (namespace === 'client_local_adoption' && key === 'adoption') {
      writes.adoption++;
      adoption ??= {original: body, read};
    }
    if (namespace === 'client_local_installation_originals' && key === 'model-credential.json') writes.credential++;
    if (namespace === 'client_model_call_originals' || namespace === 'client_model_call_settlements') writes.attempts++;
  });
  function clientError(error: unknown) {
    if (!(error instanceof ClientError)) throw error;
    return error;
  }
  try {
    let openingFailure;
    try {
      await session(await open(options), async () => {});
    } catch (error) {
      const failure = clientError(error);
      openingFailure = {code: failure.code, cleanupPending: failure.cleanupPending === true};
    }
    const initial = {openingFailure, connections: {...connections}, writes: {...writes}};
    const submission = await session(await open(options), async client => {
      try {
        const run = await client.start(input.program, {requestId: 'missing-model-credential'});
        return {ref: run.ref};
      } catch (error) {
        const failure = clientError(error);
        return {code: failure.code, cause: failure.cause};
      }
    });
    const adoptionRow = adoption && {initialSha256: await digest(adoption.original),
      reopenedSha256: await digest(adoption.read())};
    return {initial, submission, adoptionRow, connections, writes, starts};
  } finally {
    stopWrites();
    stopConnections();
  }
}

async function observeUnsupportedTls(input: InstallInput) {
  const {open, starts} = install(input);
  const writes = {adoption: 0, checkpoints: 0};
  const stopWrites = observeJournalWrites(namespace => {
    if (namespace === 'client_local_adoption') writes.adoption++;
    if (namespace === 'client_checkpoint_id_index') writes.checkpoints++;
  });
  const trySubmission = async () => {
    try {
      await session(await open(options), async client => {
        const run = await client.start(input.program, {requestId: 'unsupported-model-tls'});
        await run.wait({signal: AbortSignal.timeout(12000)});
      });
      return null;
    } catch (error) {
      if (!(error instanceof ClientError)) throw error;
      return {code: error.code, cleanupPending: error.cleanupPending === true};
    }
  };
  try {
    const initial = await trySubmission();
    const reopened = await trySubmission();
    return {initial, reopened, writes, starts};
  } finally {
    stopWrites();
  }
}

export default {
  async fetch(request: Request) {
    try {
      const path = new URL(request.url).pathname;
      if (path === '/unsupported-tls') {
        return Response.json(await observeUnsupportedTls(await request.json() as InstallInput));
      }
      if (path === '/missing-credential') {
        return Response.json(await observeMissingCredential(await request.json() as InstallInput));
      }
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
      if (installation && (path === '/resolve' || path === '/cancel' || path === '/reopen')) {
        const {ref, signed, cancelRef} = await request.json() as {
          ref: RunReference; signed?: SignedCheckpointAnswer; cancelRef?: CancellationReference;
        };
        const {open, starts, dispatchFailures} = installation;
        const before = starts.length;
        if (path === '/reopen') forgetObservedPublication(ref);
        const result = await session(await open(options), async client => {
          const run = await client.attach(ref);
          let resolution, cancellation;
          if (path === '/resolve' && signed) {
            try {
              resolution = await client.resolveCheckpoints([signed]);
            } catch (error) {
              const state = await run.status().catch(statusError => String(statusError));
              throw new Error(describe({resolution: String(error), state, dispatchFailures}));
            }
            await run.wait({until: 'terminal', signal: AbortSignal.timeout(12000)});
          }
          if (path === '/cancel') {
            cancellation = await run.cancel({cancelId: 'cancel-pending-model'});
            await run.wait({until: 'terminal', signal: AbortSignal.timeout(12000)});
          }
          const recoveredCancellation = cancelRef && await run.lookupCancellation(cancelRef);
          return {snapshot: await snapshot(run, path === '/reopen'), starts: starts.slice(before),
            resolution, cancellation, recoveredCancellation};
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
