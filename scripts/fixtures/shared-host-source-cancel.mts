// One original installed Host, its physical TLS listeners, two independent
// Source clients and the existing Native Remote cancellation operations.
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createServer} from 'node:https';
import {createRequire} from 'node:module';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {userInfo} from 'node:os';
import {readFile, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {setTimeout as delay} from 'node:timers/promises';
import type {IncomingMessage, ServerResponse} from 'node:http';
import type {ServerOptions} from 'node:https';
import type {InstalledRemoteHostOptions} from '@actql/local-node/http-host';

type Configuration = {
  outputRoot: string; certificate: string; privateKey: string;
  scenario?: string; consumerRoot?: string; connectorPackage?: string;
  installation?: Omit<InstalledRemoteHostOptions, 'authenticate'>;
  fixtureSecretPath?: string; executable?: string; clientScript?: string;
  nativeCrashExecutable?: string; nativeCrashContext?: string; nativeHttpLibrary?: string;
  programPath?: string; originalRefRoot?: string; pageEntered?: {first: string; second: string};
};
type HostOptions = {beforeDispatch(): void; authenticate(authorization: string | undefined): string | undefined;
  resolveSourceSecret(): Promise<string>};
type RequestHandler = (request: IncomingMessage, response: ServerResponse) => unknown;
type FixtureHost = {handler: RequestHandler; close(): unknown};
type Listener = {
  once(event: 'error', listener: (reason: unknown) => void): unknown;
  off(event: 'error', listener: (reason: unknown) => void): unknown;
  listen(port: number, hostname: string, listener: () => void): unknown;
  address(): {port: number} | string | null;
  close(listener: (reason?: unknown) => void): unknown;
};
type FixturePorts = {
  openHost?: (configuration: Configuration, options: HostOptions) => Promise<FixtureHost>;
  serverFactory?: (options: ServerOptions, handler: RequestHandler) => Listener;
};
type ChildTerminal = {code: number | null; signal: NodeJS.Signals | null};
type TerminationReason = 'original-child-timeout' | 'output-limit';
type CommandRecord = ChildTerminal & {label: string; pid: number | null; startedAt: string;
  endedAt: string; terminationReason: TerminationReason | null; stdout: string; stderr: string};
type RunStatus = {status: string; result_available: boolean;
  control: {cancellation_requested: boolean; physical_stop: string; revision: number}};
type Cancellation = {kind: string; cancellation: {kind: string; ref: unknown}};
type Failure = {name?: unknown; code?: unknown; message?: unknown};
type Shutdown = {storeCleanupPending?: unknown; pendingRetentionCount: number | null;
  authorizationCleanupPending?: unknown; diagnosticDeliveryPending?: unknown};
type Report = {passed: boolean; scope: string; completedOriginalSaved?: boolean;
  interruptedOriginalStatusObserved?: boolean; firstSourceSurvivedClientCrash?: boolean;
  otherRunUnaffected?: boolean; firstCancellationAndPhysicalStop?: boolean;
  dispatchObservations?: number; secretResolutions?: number; failure?: Failure;
  hostCloseReturned?: boolean; hostCloseReturn?: Shutdown; closeFailure?: Failure};

function failureFields(error: unknown): Failure {
  const observed = error as Failure | null | undefined;
  return {name: observed?.name, code: observed?.code, message: observed?.message};
}


// Fixture-only constructor/listener ports let inert lifecycle controls exercise
// this actual entry. The CLI always uses the normal installed public factories.
async function openFixtureHost(configuration: Configuration, options: HostOptions) {
  const require = createRequire(join(configuration.consumerRoot!, 'package.json'));
  const {openInstalledRemoteHttpHost} = await import(pathToFileURL(require.resolve('@actql/local-node/http-host')).href) as typeof import('@actql/local-node/http-host');
  const {createInstalledConnectorTable} = await import(pathToFileURL(require.resolve('@actql/local-node')).href) as typeof import('@actql/local-node');
  const connector = await import(pathToFileURL(require.resolve(configuration.connectorPackage!)).href) as {installedConnectors: Parameters<typeof createInstalledConnectorTable>[0]};
  return openInstalledRemoteHttpHost({...configuration.installation!,
    connectorTable: createInstalledConnectorTable(connector.installedConnectors), ...options});
}

export async function runSharedHostSourceFixture(configuration: Configuration, {
  openHost = openFixtureHost, serverFactory = createServer,
}: FixturePorts = {}) {
  const root = configuration.outputRoot, records: CommandRecord[] = [], flights: Promise<string>[] = [];
  const clientCrash = configuration.scenario === 'client-crash';
  const ownerCrash = configuration.scenario === 'owner-crash';
  const ownerRecover = configuration.scenario === 'owner-recover';
  assert(configuration.scenario === undefined || configuration.scenario === 'cancel' || clientCrash || ownerCrash || ownerRecover,
    'Unknown shared Source acceptance scenario');
  const nativeWaitEntered = Promise.withResolvers<{tlsRequestArrivedAt: string}>();
  const save = (name: string, value: unknown) => writeFile(join(root, name), JSON.stringify(value, null, 2) + '\n', {flag: 'wx'});
  const read = async <Value,>(name: string): Promise<Value> => JSON.parse(await readFile(join(root, name), 'utf8'));
  let dispatches = 0, secretResolutions = 0;
  let host: FixtureHost | undefined, server: Listener | undefined, sdkServer: Listener | undefined;
  let common: string[], listening: Promise<void>[] = [];
  let writes = Promise.resolve();
  async function command(executable: string, argv: readonly string[], label: string) {
    const startedAt = new Date().toISOString();
    const record = await new Promise<CommandRecord>((resolve, reject) => {
      const child = spawn(executable, argv, {cwd: root, env: process.env, stdio: ['ignore', 'pipe', 'pipe']});
      let stdout = '', stderr = '', bytes = 0, terminationReason: TerminationReason | null = null;
      const timer = setTimeout(() => {terminationReason = 'original-child-timeout'; child.kill('SIGTERM');}, 30_000);
      for (const [stream, isError] of [[child.stdout, false], [child.stderr, true]] as const) stream.on('data', chunk => {
        bytes += chunk.length;
        if (bytes > 8 * 1024 * 1024) {terminationReason = 'output-limit'; child.kill('SIGTERM');}
        else if (isError) stderr += chunk; else stdout += chunk;
      });
      child.once('error', error => {clearTimeout(timer); reject(error);});
      child.once('close', (code, signal) => {clearTimeout(timer); resolve({label, pid: child.pid ?? null,
        startedAt, endedAt: new Date().toISOString(), code, signal, terminationReason, stdout, stderr});});
    });
    records.push(record);
    const bytes = JSON.stringify(records, null, 2) + '\n';
    writes = writes.then(() => writeFile(join(root, 'source-client-commands.json'), bytes)); await writes;
    assert.equal(record.code, 0, `${label}: ${record.stderr}`); assert.equal(record.signal, null);
    assert.equal(record.terminationReason, null); return record.stdout;
  }
  const native = async <Value,>(...args: string[]): Promise<Value> => JSON.parse(await command(configuration.executable!, [...common, ...args], args[0]));
  async function crashOriginalNativeWait() {
    // The parent verifies this installed binary through the existing complete
    // artifact/platform/ABI admission. Killing the npm launcher would leave its
    // spawnSync Native child outside this retained child handle.
    assert.equal(typeof configuration.nativeCrashExecutable, 'string');
    const startedAt = new Date().toISOString();
    const env = {...process.env};
    delete env.ACTQL_NATIVE_LOCAL_RUNTIME;
    if (configuration.nativeCrashContext !== undefined) {
      assert.equal(typeof configuration.nativeCrashContext, 'string');
      env.ACTQL_NATIVE_LOCAL_RUNTIME = configuration.nativeCrashContext;
    }
    const child = spawn(configuration.nativeCrashExecutable!, [...common, 'wait', '--ref-file', 'source-first-run.json'],
      {cwd: root, env, stdio: ['ignore', 'pipe', 'pipe']});
    let stdout = '', stderr = '', bytes = 0, terminationReason: TerminationReason | null = null;
    let nativeExit: (ChildTerminal & {at: string}) | null = null;
    const timer = setTimeout(() => {terminationReason = 'original-child-timeout'; child.kill('SIGTERM');}, 30_000);
    for (const [stream, isError] of [[child.stdout, false], [child.stderr, true]] as const) stream.on('data', chunk => {
      bytes += chunk.length;
      if (bytes > 8 * 1024 * 1024) {terminationReason = 'output-limit'; child.kill('SIGTERM');}
      else if (isError) stderr += chunk; else stdout += chunk;
    });
    const terminal = new Promise<ChildTerminal & {streamsClosedAt: string}>((resolve, reject) => {
      child.once('error', reject);
      child.once('exit', (code, signal) => {nativeExit = {at: new Date().toISOString(), code, signal};});
      child.once('close', (code, signal) => resolve({code, signal, streamsClosedAt: new Date().toISOString()}));
    });
    terminal.catch(() => undefined);
    try {
      const arrival = await Promise.race([nativeWaitEntered.promise, terminal.then(() => {throw new Error('Native wait exited before its HTTP request');})]);
      const signalSendStartedAt = new Date().toISOString();
      const signalAccepted = child.kill('SIGKILL');
      const signalSentAt = new Date().toISOString();
      assert(signalAccepted, 'Only this own spawned Native child is targeted');
      const result = await terminal;
      const record = {label: 'expected-native-client-crash', pid: child.pid,
        executable: configuration.nativeCrashExecutable, startedAt, ...arrival,
        signalSendStartedAt, signalSentAt, signalAccepted, nativeExit,
        ...result, stdout, stderr, terminationReason,
        actualTlsWaitRequestObserved: true, internalWaitAdmission: 'UNOBSERVED',
        publicCloseAttempted: false, publicOperationReturned: false};
      await save('native-client-crash.json', record);
      assert.equal(result.code, null); assert.equal(result.signal, 'SIGKILL'); assert.equal(terminationReason, null);
    } finally {clearTimeout(timer);}
  }

  async function marker(path: string): Promise<unknown> {
    const signal = AbortSignal.timeout(30_000);
    while (true) {
      signal.throwIfAborted();
      try {return JSON.parse(await readFile(path, 'utf8'));}
      catch (error) {if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error;}
      await delay(10, undefined, {signal});
    }
  }
  const originalFailure = (flight: Promise<string>) => flight.then(() => {throw new Error('Source client exited before the controlled Read boundary');});
  let primary: unknown, failed = false;
  const cleanupFailures: unknown[] = [];
  function retainFailure(error: unknown) {
    if (!failed) {primary = error; failed = true;}
    else cleanupFailures.push(error);
  }
  const report: Report = {passed: false, scope: 'same-Host cancellation with another original Source Read still held'};
  try {
  host = await openHost(configuration, {
    beforeDispatch() {dispatches++;},
    authenticate: header => header === 'Bearer fixture-token' ? userInfo().username : undefined,
    async resolveSourceSecret() {secretResolutions++; return readFile(configuration.fixtureSecretPath!, 'utf8');},
  });
  const certificate = await readFile(configuration.certificate), key = await readFile(configuration.privateKey);
  server = serverFactory({key, cert: certificate, ca: certificate, requestCert: true, rejectUnauthorized: true}, (request, response) => {
    if (clientCrash && request.url === '/actql/client/0.1/wait') {
      nativeWaitEntered.resolve({tlsRequestArrivedAt: new Date().toISOString()});
    }
    return host!.handler(request, response);
  });
  sdkServer = serverFactory({key, cert: certificate}, host.handler);
  listening = [server, sdkServer].map(value => new Promise<void>((resolve, reject) => {
    const failed = (error: unknown) => reject(error);
    value.once('error', failed);
    value.listen(0, '127.0.0.1', () => {value.off('error', failed); resolve();});
  }));
  await Promise.all(listening);
  await save('connection.json', {mode: 'remote', owner: 'remote', durability: 'durable', consentRefs: [], runners: []});
  await writeFile(join(root, 'token.txt'), 'fixture-token\n', {mode: 0o600, flag: 'wx'});
  const nativeAddress = server.address();
  assert(nativeAddress && typeof nativeAddress !== 'string');
  common = ['--endpoint', `https://127.0.0.1:${nativeAddress.port}/`,
    '--connection-root', root, '--connection-file', 'connection.json', '--token-root', root, '--token-file', 'token.txt',
    '--http-library', configuration.nativeHttpLibrary ?? (process.platform === 'darwin' ? '/usr/lib/libcurl.4.dylib' : 'libcurl.so.4'),
    '--ca', configuration.certificate, '--cert', configuration.certificate, '--key', configuration.privateKey];
    const childInput = join(root, 'source-client-input.json');
    const sdkAddress = sdkServer.address();
    assert(sdkAddress && typeof sdkAddress !== 'string');
    await writeFile(childInput, JSON.stringify({consumerRoot: configuration.consumerRoot, outputRoot: root,
      originalRefRoot: configuration.originalRefRoot,
      endpoint: `https://127.0.0.1:${sdkAddress.port}/`, programPath: configuration.programPath}), {flag: 'wx'});
    if (ownerRecover) {
      await command(process.execPath, [configuration.clientScript!, childInput, 'recover-first'], 'source-recover-first');
      await command(process.execPath, [configuration.clientScript!, childInput, 'observe-second'], 'source-observe-second');
      report.scope = 'explicit owner restart: completed SAME original Saved and interrupted original status only';
      report.completedOriginalSaved = true;
      report.interruptedOriginalStatusObserved = true;
      assert.equal(dispatches, 0, 'Restart/Saved/status must not dispatch another original Source');
    } else {
    if (clientCrash || ownerCrash) {
      await command(process.execPath, [configuration.clientScript!, childInput, 'first-submit'], 'source-first-submit');
      const firstClose = await read<{clientCloseReturned: boolean}>('source-first-submit-report.json');
      assert.equal(firstClose.clientCloseReturned, true);
      await marker(configuration.pageEntered!.first);
      if (ownerCrash) {
        const completed = command(process.execPath, [configuration.clientScript!, childInput, 'recover-first'], 'source-recover-first');
        completed.catch(() => undefined); flights.push(completed);
        await save('release-first.json', {completeOriginalBeforeOwnerCrash: true});
        await completed;
        await command(process.execPath, [configuration.clientScript!, childInput, 'second-submit'], 'source-second-submit');
        await marker(configuration.pageEntered!.second);
        const completedState = await native<RunStatus>('status', '--ref-file', 'source-first-run.json');
        const interruptedState = await native<RunStatus>('status', '--ref-file', 'source-second-run.json');
        assert.equal(completedState.status, 'succeeded'); assert.equal(completedState.result_available, true);
        assert.equal(interruptedState.status, 'running'); assert.equal(interruptedState.result_available, false);
        await save('states-before-owner-crash.json', {completed: completedState, interrupted: interruptedState});
        // The parent retains this actual Host child handle and kills it only
        // after this observed boundary. No shutdown ACK is emitted here.
        console.log(JSON.stringify({stage: 'owner-crash-ready', pid: process.pid, at: new Date().toISOString()}));
        await new Promise(() => {});
      }
      const second = command(process.execPath, [configuration.clientScript!, childInput, 'second'], 'source-second');
      second.catch(() => undefined); flights.push(second);
      await Promise.race([marker(configuration.pageEntered!.second), originalFailure(second)]);
      await Promise.race([marker(join(root, 'source-second-run.json')), originalFailure(second)]);
    } else {
      for (const phase of ['first', 'second'] as const) {
        const flight = command(process.execPath, [configuration.clientScript!, childInput, phase], `source-${phase}`);
        flight.catch(() => undefined); flights.push(flight);
        await Promise.race([marker(configuration.pageEntered![phase]), ...flights.map(originalFailure)]);
        await Promise.race([marker(join(root, `source-${phase}-run.json`)), ...flights.map(originalFailure)]);
      }
    }
    const firstRef = await read('source-first-run.json'), secondRef = await read('source-second-run.json');
    assert.notDeepEqual(firstRef, secondRef);
    const before = await native<RunStatus>('status', '--ref-file', 'source-first-run.json');
    const otherBefore = await native<RunStatus>('status', '--ref-file', 'source-second-run.json');
    await save('state-before-cancel.json', {first: before, second: otherBefore});
    for (const state of [before, otherBefore]) {
      assert.equal(state.status, 'running'); assert.equal(state.result_available, false);
      assert.equal(state.control.cancellation_requested, false); assert.equal(state.control.physical_stop, 'unknown');
    }
    if (clientCrash) {
      await crashOriginalNativeWait();
      const firstAfter = await native<RunStatus>('status', '--ref-file', 'source-first-run.json');
      const secondAfter = await native<RunStatus>('status', '--ref-file', 'source-second-run.json');
      await save('states-after-client-crash.json', {first: firstAfter, second: secondAfter});
      for (const state of [firstAfter, secondAfter]) {
        assert.equal(state.status, 'running'); assert.equal(state.result_available, false);
        assert.equal(state.control.cancellation_requested, false);
      }
      const recovered = command(process.execPath, [configuration.clientScript!, childInput, 'recover-first'], 'source-recover-first');
      recovered.catch(() => undefined); flights.push(recovered);
      await save('release-first.json', {afterOwnNativeClientCrashAndUnchangedOriginalStates: true});
      await recovered;
      const stillRunning = await native<RunStatus>('status', '--ref-file', 'source-second-run.json');
      assert.equal(stillRunning.status, 'running'); assert.equal(stillRunning.control.cancellation_requested, false);
      await save('other-run-after-first-recovery.json', stillRunning);
      await save('release-second.json', {firstOriginalRecoveredWithoutSubmit: true});
      await flights[0];
      const recovery = await read<{publicStartSource: number; publicAttach: number}>('source-recover-first-report.json');
      assert.equal(recovery.publicStartSource, 0); assert.equal(recovery.publicAttach, 1);
      report.scope = 'client detach/exit and own Native wait SIGKILL with two original held Reads';
      report.firstSourceSurvivedClientCrash = true; report.otherRunUnaffected = true;
    } else {
      const cancelId = 'shared-source-first-cancel', revision = String(before.control.revision);
      await save('original-cancellation-input.json', {ref: firstRef, cancelId, expectedRevision: before.control.revision});
      const answer = await native<Cancellation>('cancel', '--ref-file', 'source-first-run.json', '--cancel-id', cancelId,
        '--expected-revision', revision, '--operation-attempt-id', 'shared-source-first-cancel-invocation');
      await save('original-cancellation-answer.json', answer);
      assert.equal(answer.kind, 'accepted'); assert.equal(answer.cancellation.kind, 'accepted');
      assert.deepEqual(answer.cancellation.ref, firstRef);
      const otherAfter = await native<RunStatus>('status', '--ref-file', 'source-second-run.json');
      await save('other-run-after-cancel.json', otherAfter);
      assert.equal(otherAfter.status, 'running'); assert.equal(otherAfter.control.cancellation_requested, false);
      // Release only the physical fixture reply after the real public cancellation
      // returned. This marker is not a stop/cleanup receipt or Owner instruction.
      await save('release-first.json', {publicCancelReturned: true});
      await flights[0];
      const lookup = await native<Cancellation>('lookup-cancellation', '--ref-file', 'source-first-run.json', '--cancel-id', cancelId,
        '--expected-revision', revision);
      assert.equal(lookup.kind, 'found'); assert.deepEqual(lookup.cancellation, answer.cancellation);
      await save('original-cancellation-lookup.json', lookup);
      const stillRunning = await native<RunStatus>('status', '--ref-file', 'source-second-run.json');
      assert.equal(stillRunning.status, 'running'); assert.equal(stillRunning.control.cancellation_requested, false);
      await save('other-run-after-first-stop.json', stillRunning);
      await save('release-second.json', {firstOriginalCancelledAndPhysicalStopObserved: true});
      await flights[1];
      const first = await read<RunStatus>('source-first-terminal.json'), second = await read<RunStatus>('source-second-terminal.json');
      assert.equal(first.control.physical_stop, 'confirmed'); assert.equal(first.status, 'cancelled');
      assert.equal(second.status, 'succeeded'); assert.equal(second.control.cancellation_requested, false);
      report.firstCancellationAndPhysicalStop = true; report.otherRunUnaffected = true;
    }
    }
    report.passed = true; report.dispatchObservations = dispatches; report.secretResolutions = secretResolutions;
  } catch (error) {
    retainFailure(error); report.failure = failureFields(error);
  } finally {
    // The parent releases its HTTP reply holds even after an unexpected failure.
    // Observe every original child before closing the SAME Host owner.
    // Release/evidence failure remains an error, but cannot skip the original
    // setup/flight drain or any remaining owner cleanup. No close ACK is inferred.
    try {await save('fixture-release-all.json', {cleanup: true});}
    catch (error) {retainFailure(error);}
    await Promise.allSettled(listening);
    await Promise.allSettled(flights);
    for (const value of [sdkServer, server]) {
      if (value === undefined) continue;
      try {await new Promise<void>((resolve, reject) => value.close(error => error ? reject(error) : resolve()));}
      catch (error) {retainFailure(error);}
    }
    if (host !== undefined) try {
      const returned = await host.close(); report.hostCloseReturned = true;
      // Record the existing public shutdown DATA, not opaque retained objects or
      // a synthesized ACK from the listener's close or the later FD observation.
      const fields: Record<string, PropertyDescriptor> = returned !== null && typeof returned === 'object'
        ? Object.getOwnPropertyDescriptors(returned) : {};
      const pendingRetention = fields.pendingRetention?.value;
      report.hostCloseReturn = {
        storeCleanupPending: fields.storeCleanupPending?.value,
        pendingRetentionCount: Array.isArray(pendingRetention) ? pendingRetention.length : null,
        authorizationCleanupPending: fields.authorizationCleanupPending?.value,
        diagnosticDeliveryPending: fields.diagnosticDeliveryPending?.value,
      };
      assert.equal(report.hostCloseReturn.storeCleanupPending, false);
      assert.equal(report.hostCloseReturn.pendingRetentionCount, 0);
      assert.equal(report.hostCloseReturn.authorizationCleanupPending, false);
      assert.equal(report.hostCloseReturn.diagnosticDeliveryPending, false);
    } catch (error) {
      report.hostCloseReturned ??= false; retainFailure(error);
      report.closeFailure = failureFields(error);
    }
    report.passed = report.passed && !failed;
    try {await save('shared-source-cancel-result.json', report);}
    catch (error) {retainFailure(error);}
  }
  if (failed) throw cleanupFailures.length === 0 ? primary :
    new AggregateError([primary, ...cleanupFailures], 'Shared Source fixture and cleanup failed');
  console.log(JSON.stringify({stage: 'closed', pid: process.pid, clientCloseReturned: true, hostCloseReturned: true}));
  const acknowledgement = await new Promise<string>(resolve => {
    let input = ''; process.stdin.setEncoding('utf8');
    process.stdin.on('data', chunk => {input += chunk; if (input.includes('\n')) resolve(input);});
    process.stdin.once('end', () => resolve(input));
  });
  assert.equal(acknowledgement, 'observed\n');
  console.log(JSON.stringify({stage: 'close-observation-ack', pid: process.pid}));

}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [configurationPath] = process.argv.slice(2);
  assert(process.argv.length === 3);
  await runSharedHostSourceFixture(JSON.parse(await readFile(configurationPath, 'utf8')));
}
