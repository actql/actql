import type {Execution, RunReference} from '@actql/sdk';
import {installWorkersHost, type WorkerdHostInstallation} from './installed-host.mjs';
import {options, refusal, session, testInstallation} from './installed-host.fixture.mjs';

const origin = 'https://owned-project-fixture.invalid';
const sourcePath = '/v1/entries';
const token = 'owned-project-fixture-token';
const resultName = 'entries';
const connectorFile = 'sample-http/connector.json';
const projectDirectory = '/home/worker/project';

const source = {
  version: 'actql-rest-connector/0.1',
  id: 'sample_http',
  origin,
  auth: {kind: 'bearer'},
  connection: {},
  sources: {
    entries: {
      read: {method: 'GET', path: sourcePath, sizeParameter: 'limit'},
      pagination: {kind: 'cursor', items: ['entries'], next: ['cursor'], parameter: 'after', pageLimit: 2},
      uniqueKey: 'id',
      fields: [
        {name: 'id', type: 'string', nullable: false},
        {name: 'label', type: 'string', nullable: false},
      ],
    },
  },
};
const connections = {
  version: 'actql-connectors/0.1',
  connections: {
    fixture: {connector: source.id, definition: './' + connectorFile, credentials: {token: {env: 'FIXTURE_TOKEN'}}},
  },
};
const project = {version: 'actql-config/0.1', state_dir: './state', connectors: './connectors.json'};
const connectionOptions = {...options, project};

async function snapshot(run: Execution) {
  const {run_id: runId, revision, status, control} = await run.status();
  const result = run.result(resultName);
  const {resultArtifactCid} = await result.describe();
  return {ref: run.ref, runId, revision, status, stop: control?.physical_stop, resultArtifactCid, rows: await result.all()};
}

let installation: ReturnType<typeof createInstallation> | undefined;

function createInstallation(originals: WorkerdHostInstallation['originals'], {
  extraPath, directory = projectDirectory, stateParent,
}: {extraPath?: string; directory?: string; stateParent?: string} = {}) {
  const starts: RunReference[] = [];
  const base = testInstallation(originals, (event, detail) => {
    if (event === 'physical_start_reserved') starts.push((detail as {ref: RunReference}).ref);
  });
  const encoder = new TextEncoder();
  const projectFiles = Object.entries({'connectors.json': connections, [connectorFile]: source})
    .map(([name, original]) => ({
      path: directory + '/' + name,
      bytes: encoder.encode(JSON.stringify(original)),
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
      const bytes = encoder.encode(token);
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
        const originals = await request.json() as WorkerdHostInstallation['originals'];
        const stateParent = projectDirectory + '/journal-owner';
        const reserve = (extraPath: string) => refusal(async () => createInstallation(originals, {extraPath, stateParent}));
        return Response.json({
          duplicate: await reserve(projectDirectory + '/' + connectorFile),
          sibling: await reserve(projectDirectory + '-other/sample-http/connector.json'),
          traversal: await reserve(projectDirectory + '/sample-http/../../outside/connector.json'),
          state: await reserve(stateParent + '/state/connector.json'),
          outsideHome: await refusal(async () => createInstallation(originals, {directory: '/home'})),
        });
      }
      if (path === '/submit' && installation === undefined) {
        installation = createInstallation(await request.json() as WorkerdHostInstallation['originals']);
        const {open, starts} = installation;
        const original = await session(await open(connectionOptions), async client => {
          const run = await client.startSource('SELECT id, label FROM fixture.entries |> RESULT entries',
            {format: 'sql', requestId: 'adopted-project-http'});
          const terminal = await run.wait({until: 'terminal', signal: AbortSignal.timeout(15000)});
          if (terminal.status !== 'succeeded') throw new Error(JSON.stringify(terminal));
          return snapshot(run);
        });
        return Response.json({snapshot: original, starts});
      }
      if (path === '/reopen' && installation !== undefined) {
        const {open, starts} = installation;
        const ref = await request.json() as RunReference;
        const before = starts.length;
        const restored = await session(await open(connectionOptions), async client => snapshot(await client.attach(ref)));
        return Response.json({snapshot: restored, starts: starts.slice(before)});
      }
      return new Response('Unexpected fixture request', {status: 400});
    } catch (error) {
      const cause = error instanceof Error ? error.cause : undefined;
      return new Response(`${String(error)}\n${JSON.stringify(cause)}`, {status: 500});
    }
  },
};
