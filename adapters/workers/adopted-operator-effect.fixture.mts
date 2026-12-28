import type {Execution, RunReference} from '@actql/sdk';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';
import {options, refusal, session, testInstallation} from './installed-host.fixture.mjs';
import {forgetObservedPublication, observedPublication, observeJournalWrites} from './installed-journal-observer.fixture.mjs';

type InstallInput = {
  originals: WorkerdHostInstallation['originals'];
  files: Readonly<Record<string, string>>;
  program: string;
};

function install({originals, files, program}: InstallInput) {
  const starts: RunReference[] = [];
  const diagnostics: unknown[] = [];
  const base = testInstallation(originals, (event, detail) => {
    if (event === 'physical_start_reserved') starts.push((detail as {ref: RunReference}).ref);
    if (event === 'dispatch_failed') diagnostics.push(detail);
  });
  const encoder = new TextEncoder();
  const open = installWorkersHost({
    ...base,
    adoptOperator: true,
    storage: {
      ...base.storage,
      readEffectiveAccount(destination) {
        const actor = encoder.encode('operator');
        destination.set(actor);
        return actor.length;
      },
      projectFiles: Object.entries(files).map(([path, text]) => ({path, bytes: encoder.encode(text)})),
    },
    resolveEffectSecret: async selection => {
      diagnostics.push({operation: selection.operation, origin: selection.resourceOrigin, registration: selection.connectorRegistration});
      if (selection.principal !== 'operator' || selection.connectorRegistration !== 'github' ||
          selection.resourceOrigin !== 'https://github.fixture.invalid' ||
          selection.secretPath !== 'WORKER_EFFECT_FIXTURE_TOKEN') return undefined;
      return 'owned-effect-token';
    },
  });
  return {open, program, starts, diagnostics};
}

async function snapshot(run: Execution, requirePublicationRead: boolean) {
  const state = await run.status();
  const result = run.result('answer');
  const description = state.result_available ? await result.describe() : undefined;
  const rows = description && await result.all();
  const artifact = description && observedPublication(run.ref, 'answer', requirePublicationRead)?.artifact;
  if (description && (!artifact || artifact.result_artifact_cid !== description.resultArtifactCid)) {
    throw new Error('The committed Journal Manifest does not match the Effect Result description');
  }
  const observations = await run.observeOwners({maxEntries: 16});
  const effects = observations.owners.flatMap(owner => {
    if (owner.owner !== 'effect') return [];
    if (owner.kind !== 'observed' || owner.history.kind !== 'page' || !('snapshot' in owner)) {
      throw new Error(JSON.stringify(owner));
    }
    return [{owner: owner.ownerRef, snapshot: owner.snapshot, history: owner.history.entries}];
  });
  return {
    ref: run.ref, runId: state.run_id, revision: state.revision, status: state.status,
    stop: state.control?.physical_stop, resultAvailable: state.result_available, nextAction: state.next_action,
    result: description && {resultArtifactCid: description.resultArtifactCid,
      resultSchemaCid: description.resultSchemaCid, logicalResultCid: artifact?.logical_result_cid, rows}, effects,
  };
}

async function budgetSnapshot(run: Execution) {
  const state = await run.status();
  return {ref: run.ref, runId: state.run_id, revision: state.revision, status: state.status,
    stop: state.control?.physical_stop, resultAvailable: state.result_available,
    terminalError: state.terminal_error, resultRefusal: await refusal(() => run.result('answer').describe())};
}

let installation: ReturnType<typeof install> | undefined;
const receipts: {key: string; body: string; read: () => Uint8Array | undefined}[] = [];
const decoder = new TextDecoder('utf-8', {fatal: true});

export default {
  async fetch(request: Request) {
    try {
      const path = new URL(request.url).pathname;
      if ((path === '/submit' || path === '/bounded-collection') && installation === undefined) {
        const input = await request.json() as InstallInput;
        installation = install(input);
        observeJournalWrites((namespace, original) => {
          if (namespace === 'client_effect_row_receipt') {
            receipts.push({...original, body: decoder.decode(original.body)});
          }
        });
        const {open, program, starts, diagnostics} = installation;
        return Response.json(await session(await open(options), async client => {
          if (path === '/bounded-collection') {
            const run = await client.startSource(program, {format: 'sql', requestId: 'bounded-collection'});
            await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)});
            return {snapshot: await budgetSnapshot(run), starts, diagnostics};
          }
          // Check the same bound Program before submitting it to the adopted Host.
          const checked = await client.check(JSON.parse(program), {kind: 'program', scope: 'bound_input'});
          if (checked.outcome !== 'completed' || checked.report.verdict !== 'verified') {
            throw new Error(JSON.stringify(checked));
          }
          const run = await client.start(JSON.parse(program), {requestId: 'owned-effect'});
          const state = await run.wait({signal: AbortSignal.timeout(15000)});
          if (state.status !== 'waiting_checkpoint') throw new Error(JSON.stringify({state, diagnostics}));
          return {ref: run.ref, runId: state.run_id, status: state.status, checkpoint: state.checkpoint,
            starts, receiptWrites: receipts.length};
        }));
      }
      if (installation && path === '/bounded-reopen') {
        const ref = await request.json() as RunReference;
        const {open, starts} = installation;
        const before = starts.length;
        const snapshot = await session(await open(options), async client => budgetSnapshot(await client.attach(ref)));
        return Response.json({snapshot, starts: starts.slice(before)});
      }
      if (installation && (path === '/approve' || path === '/reopen' || path === '/reconcile')) {
        const ref = await request.json() as RunReference;
        const {open, starts} = installation;
        const before = starts.length;
        if (path === '/reopen') forgetObservedPublication(ref);
        const outcome = await session(await open(options), async client => {
          const run = await client.attach(ref);
          let approval: Awaited<ReturnType<typeof client.approve>> | undefined;
          if (path === '/approve') {
            const waiting = await run.status();
            if (waiting.status !== 'waiting_checkpoint' || waiting.checkpoint?.kind !== 'effect_set') {
              throw new Error(JSON.stringify(waiting));
            }
            try {
              approval = await client.approve(waiting.checkpoint.checkpoint_id);
            } catch (error) {
              const after = await run.status().catch(statusError => String(statusError));
              throw new Error(JSON.stringify({approval: String(error), after, diagnostics: installation?.diagnostics}));
            }
            await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)});
          }
          if (path === '/reconcile') await run.reconcile();
          return {snapshot: await snapshot(run, path === '/reopen'), starts: starts.slice(before), approval};
        });
        const receipt = receipts[0];
        return Response.json({...outcome, receiptWrites: receipts.length, receipt: receipt && {
          key: receipt.key, body: path === '/approve' ? receipt.body : decoder.decode(receipt.read()),
        }});
      }
      return new Response('Unexpected fixture request', {status: 400});
    } catch (error) {
      const cause = error instanceof Error ? error.cause : undefined;
      return new Response(`${String(error)}\n${JSON.stringify(cause)}`, {status: 500});
    }
  },
};
