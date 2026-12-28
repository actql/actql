import {ClientError, getSubmissionAttempt, type Client, type Execution, type RunReference} from '@actql/sdk';
import {sampleRestQuery, sampleRestToken} from '../../scripts/fixtures/independent-rest/sample-http-pages.fixture.mjs';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';
import {options, refusal, session, testInstallation} from './installed-host.fixture.mjs';
import {forgetObservedPublication, observedPublication} from './installed-journal-observer.fixture.mjs';

const resultName = 'entries';
const connectorFile = 'sample-http/connector.json';
const projectDirectory = '/home/worker/project';
const connections = {
  version: 'actql-connectors/0.1',
  connections: {
    sample_api: {connector: 'sample_http', definition: './' + connectorFile, credentials: {token: {env: 'FIXTURE_TOKEN'}}},
  },
};
const project = {version: 'actql-config/0.1', state_dir: './state', connectors: './connectors.json'};
const connectionOptions = {...options, project};
const source = sampleRestQuery('sample_api');

async function snapshot(run: Execution, requirePublicationRead = false) {
  const {run_id: runId, revision, status, control, result_available: resultAvailable, terminal_error: terminalError} = await run.status();
  const state = {ref: run.ref, runId, revision, status, stop: control?.physical_stop, resultAvailable, terminalError};
  if (!resultAvailable) return state;
  const result = run.result(resultName);
  const {resultArtifactCid} = await result.describe();
  const rows = await result.all();
  const artifact = observedPublication(run.ref, resultName, requirePublicationRead)?.artifact;
  if (artifact?.result_artifact_cid !== resultArtifactCid) {
    throw new Error('The committed Journal Manifest does not match the Result description');
  }
  return {...state, resultArtifactCid, logicalResultCid: artifact.logical_result_cid, rows};
}

let installation: ReturnType<typeof createInstallation> | undefined;
let heldAction: {begin: () => void; result: Promise<unknown>} | undefined;
let replaySubmitted: PromiseWithResolvers<void> | undefined;

type SourceInput = Readonly<{originals: WorkerdHostInstallation['originals']; definition: string}>;

function whenRequested<T>(action: () => Promise<T>) {
  const barrier = Promise.withResolvers<void>();
  const result = Promise.withResolvers<T>();
  // The SDK connection and its pending Source belong to the original request.
  // A second request can signal that action, but does not perform it itself.
  heldAction = {begin: barrier.resolve, result: result.promise};
  return barrier.promise.then(action).then(result.resolve, (error: unknown) => {
    result.reject(error);
    throw error;
  });
}

async function cancelWhileReading(client: Client, submissionRef: ReturnType<Client['newSubmission']>) {
  const original = await client.lookupSubmission(submissionRef);
  if (original.kind !== 'ready') throw new Error(JSON.stringify(original));
  const run = await client.attach(original.admission.ref);
  const before = await run.status();
  const cancellation = await run.cancel({cancelId: 'cancel-held-source', expectedRevision: before.control?.revision});
  return {ref: run.ref, before, cancellation};
}

async function replayWhileReading(client: Client, submissionRef: ReturnType<Client['newSubmission']>, submitted: () => void) {
  const before = await client.lookupSubmission(submissionRef);
  const competing = client.startSource(source + '\n', {format: 'sql', submissionRef}).then(
    run => ({ref: run.ref}),
    (error: unknown) => {
      if (!(error instanceof ClientError)) throw error;
      return {code: error.code, attempt: getSubmissionAttempt(error)};
    },
  );
  const replay = client.startSource(source, {format: 'sql', submissionRef});
  submitted();
  const [conflict, run] = await Promise.all([competing, replay]);
  return {before, competing: conflict, ref: run.ref, attempt: getSubmissionAttempt(run)};
}

function createInstallation({originals, definition}: SourceInput, {
  extraPath, directory = projectDirectory, stateParent,
}: {extraPath?: string; directory?: string; stateParent?: string} = {}) {
  const starts: RunReference[] = [];
  const base = testInstallation(originals, (event, detail) => {
    if (event === 'physical_start_reserved') starts.push((detail as {ref: RunReference}).ref);
  });
  const encoder = new TextEncoder();
  const projectFiles = Object.entries({'connectors.json': JSON.stringify(connections), [connectorFile]: definition})
    .map(([name, original]) => ({
      path: directory + '/' + name,
      bytes: encoder.encode(original),
    }));
  if (extraPath) projectFiles.push({path: extraPath, bytes: encoder.encode('{}')});
  const open = installWorkersHost({
    ...base,
    storage: {
      ...base.storage,
      projectDirectory: directory,
      stateParent: stateParent ?? base.storage.stateParent,
      projectFiles,
    },
    resolveSourceSecret: async (selection, maxBytes) => {
      const bytes = encoder.encode(sampleRestToken);
      return selection.$tag === 1 && selection._0 === 'FIXTURE_TOKEN' && bytes.length <= maxBytes
        ? {kind: 'acquired', bytes}
        : {kind: 'refused', issue: new Error('SourceCredentialUnavailable'), close: async () => true};
    },
  });
  return {open, starts};
}

export default {
  async fetch(request: Request): Promise<Response> {
    try {
      const path = new URL(request.url).pathname;
      if (path === '/refuse-installation-paths' && installation === undefined) {
        const input = await request.json() as SourceInput;
        const stateParent = projectDirectory + '/journal-owner';
        const reserve = (extraPath: string) => refusal(async () => createInstallation(input, {extraPath, stateParent}));
        return Response.json({
          duplicate: await reserve(projectDirectory + '/' + connectorFile),
          sibling: await reserve(projectDirectory + '-other/sample-http/connector.json'),
          traversal: await reserve(projectDirectory + '/sample-http/../../outside/connector.json'),
          state: await reserve(stateParent + '/state/connector.json'),
          outsideHome: await refusal(async () => createInstallation(input, {directory: '/home'})),
        });
      }
      if ((path === '/submit' || path === '/submit-held' || path === '/submit-with-replay') && installation === undefined) {
        installation = createInstallation(await request.json() as SourceInput);
        const {open, starts} = installation;
        const submitted = path === '/submit-with-replay' ? Promise.withResolvers<void>() : undefined;
        replaySubmitted = submitted;
        const original = await session(await open(connectionOptions), async client => {
          const submissionRef = path === '/submit' ? undefined : client.newSubmission();
          try {
            const pending = client.startSource(source,
              {format: 'sql', ...(submissionRef ? {submissionRef} : {requestId: 'adopted-project-http'})});
            const action = submissionRef === undefined ? undefined : submitted
              ? whenRequested(() => replayWhileReading(client, submissionRef, submitted.resolve))
              : whenRequested(() => cancelWhileReading(client, submissionRef));
            const [run] = await Promise.all([pending, action]);
            await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)});
            return snapshot(run);
          } finally {
            heldAction = undefined;
            replaySubmitted = undefined;
          }
        });
        return Response.json({snapshot: original, starts});
      }
      if ((path === '/cancel-held' || path === '/replay-held') && heldAction !== undefined) {
        const {begin, result} = heldAction;
        begin();
        return Response.json(await result);
      }
      if (path === '/replay-submitted' && replaySubmitted !== undefined) {
        await replaySubmitted.promise;
        return Response.json({submitted: true});
      }
      if (path === '/reopen' && installation !== undefined) {
        const {open, starts} = installation;
        const ref = await request.json() as RunReference;
        const before = starts.length;
        forgetObservedPublication(ref);
        const restored = await session(await open(connectionOptions),
          async client => snapshot(await client.attach(ref), true));
        return Response.json({snapshot: restored, starts: starts.slice(before)});
      }
      return new Response('Unexpected fixture request', {status: 400});
    } catch (error) {
      const cause = error instanceof Error ? error.cause : undefined;
      return new Response(`${String(error)}\n${JSON.stringify(cause)}`, {status: 500});
    }
  },
};
