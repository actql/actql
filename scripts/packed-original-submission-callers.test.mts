// Source-extracted packed callers through the real SDK with explicit Host wire
// replies. These controls do not establish installed Run or resource acceptance.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test, {type TestContext} from 'node:test';
import {parse, type Node} from 'acorn';
import type {QueryParameters, SubmissionInput} from '../packages/sdk/index.mjs';
import {openNativeGraphSourceHost, type NativeGraphHostOptions} from './fixtures/native-graph-source-host.mjs';

type SyntaxNode = Node & {
  name: string; value: unknown; expression?: SyntaxNode; argument: SyntaxNode;
  arguments: SyntaxNode[]; declarations: SyntaxNode[]; callee: SyntaxNode;
  expressions: SyntaxNode[]; quasis: {value: {cooked: string}}[]; id: SyntaxNode; right: SyntaxNode;
  init: SyntaxNode; source: SyntaxNode; property: SyntaxNode; object: SyntaxNode;
};
type HostOptions = {directory: string; sourceProfilePath?: string; hostCapacityPolicy?: unknown;
  authorization: {accountConfiguration: string}; authenticate(header: string): string | undefined};
type SubmissionPorts = {
  client: {newSubmission(options: {nonce: string}): {nonce: string}};
  writeFile(path: string, body: string, options: {mode: number}): Promise<void>;
  execFile(command: string, args: string[], options: object, callback: (error: Error | null, stdout: string, stderr: string) => void): void;
  randomUUID(): string;
};
type RefusalPorts = {
  refusals: readonly object[];
  selectOriginal(name: string): Promise<void>;
  writeFile(path: string, body: string): Promise<void>;
  observe(): {providerIo: number; dispatches: number; acceptedRuns: number};
  run(...args: string[]): Promise<string>; console: {log(line: string): unknown};
};
type SubmissionOutcome = NonNullable<ReturnType<typeof import('../packages/sdk/index.mjs').getSubmissionOutcome>>;
type FixtureSubmitBody = {submissionRef: NonNullable<SubmissionInput['submissionRef']>; intentCid: string;
  requestName: string; attemptRef: unknown; ref?: unknown};
type FakeFetch = typeof globalThis.fetch;

const source = readFileSync(new URL('./test-node-client-package.mjs', import.meta.url), 'utf8');
const tree = parse(source, {ecmaVersion: 'latest', sourceType: 'module'});
function actor(name: string) {
  const [writer] = nodes(tree, node => node.type === 'CallExpression' &&
    node.callee.name === 'writeFile' && node.arguments[0]?.callee?.name === 'join' &&
    node.arguments[0].arguments.some(value => value.value === name));
  assert(writer, name);
  assert.equal(writer.arguments[1].expressions.length, 0);
  return writer.arguments[1].quasis[0].value.cooked;
}
function between(text: string, before: string, after: string) {
  const start = text.indexOf(before), end = text.indexOf(after, start);
  assert(start >= 0 && end > start, before);
  return text.slice(start + before.length, end);
}
function nodes(value: unknown, predicate: (value: SyntaxNode) => boolean, found: SyntaxNode[] = []) {
  if (!value || typeof value !== 'object') return found;
  if (predicate(value as SyntaxNode)) found.push(value as SyntaxNode);
  for (const member of Object.values(value)) {
    if (Array.isArray(member)) member.forEach(node => nodes(node, predicate, found));
    else if (member && typeof member === 'object') nodes(member, predicate, found);
  }
  return found;
}

test('Native Graph Source Host forwards its exact selected profile policy once', async () => {
  const observeDispatch = () => {};
  for (const capacity of [{max_analytic_frame_memberships: 37},
    {max_analytic_frame_memberships: 53, max_graph_construction_nodes: 71}]) {
    const reads: string[] = [], host = {};
    let adopted = 0;
    const actual = await openNativeGraphSourceHost({
      sourceOnly: false, installation: 'fixture-root', cases: [{results: {answer: {}}}], observeDispatch,
    }, async options => {
      assert.equal(options.directory, 'fixture-root/sga-native-state');
      assert.equal(adopted, 1);
      assert.equal(options.authorization.observe, observeDispatch);
      assert.equal(await options.authenticate('Bearer fixture-token'), 'operator');
      assert.equal(await options.authenticate('Bearer foreign'), undefined);
      return host;
    }, {
      async readProfile(path, encoding) {
        reads.push(path);
        assert.equal(encoding, 'utf8');
        assert.equal(path, 'fixture-root/source-profile.json');
        return JSON.stringify({checkEnvironmentWire: JSON.stringify({host_policy_profile: {capacity}})});
      },
      async adopt(installation, directory, selected, names) {
        assert.equal(installation, 'fixture-root');
        assert.equal(directory, 'fixture-root/sga-native-state');
        assert.deepEqual(selected, capacity);
        assert.deepEqual(names, ['answer']);
        adopted++;
      },
    });
    assert.equal(actual, host);
    assert.deepEqual(reads, ['fixture-root/source-profile.json']);
  }
});

test('Native Graph source-only Host retains default policy without reading a profile', async () => {
  const host = {};
  let adopted = false;
  const actual = await openNativeGraphSourceHost({
    sourceOnly: true, installation: 'fixture-root', stateDirectory: 'fixture-root/case-original',
    cases: [{results: {answer: {}}}], observeDispatch() {},
  }, async options => {
    assert.equal(options.directory, 'fixture-root/case-original');
    assert.equal(adopted, true);
    return host;
  }, {
    readProfile: () => assert.fail('Source-only must not read a profile'),
    async adopt(_, directory, capacity) {
      assert.equal(directory, 'fixture-root/case-original');
      assert.equal(capacity, undefined);
      adopted = true;
    },
  });
  assert.equal(actual, host);
});

test('Native Graph Host policy scopes observation to its original principal site and authored Results', async () => {
  for (const sourceOnly of [false, true]) {
    const cases = [{results: {answer: {}, second: {}}}, {results: {answer: {}}}];
    const before = structuredClone(cases);
    let adoptedAccount: Uint8Array | undefined;
    const selected = await openNativeGraphSourceHost({
      sourceOnly, installation: 'fixture-root', cases, observeDispatch() {},
    }, async (options: NativeGraphHostOptions) => options, {
      readProfile: async () => JSON.stringify({
        checkEnvironmentWire: JSON.stringify({host_policy_profile: {capacity: {selected: 1}}}),
      }),
      async adopt(_, __, ___, names, account) {
        assert.deepEqual(names, ['answer', 'second']);
        adoptedAccount = account;
      },
    });
    assert(adoptedAccount);
    const {principal, connection, realization, currentAccount} = selected.authorization;
    assert.equal(currentAccount(principal), adoptedAccount);
    assert.equal(currentAccount('foreign-owner'), undefined);
    assert.equal(realization, 'source-free-values');
    const account = JSON.parse(new TextDecoder().decode(adoptedAccount));
    assert.deepEqual(account, {version: 'actql-execution-account-config/0.1',
      account_id: 'operator', entries: [
        {entry_id: 'publish', outcome: 'allow', principal: {any_of: [principal]},
          connection: {any_of: [connection]}, resource: {any_of: ['run']},
          operation: {any_of: ['publish', 'submit']}, exclusions: []},
        {entry_id: 'read-original', outcome: 'allow',
          principal: {any_of: [principal]},
          connection: {any_of: [connection]}, resource: {any_of: ['result/answer', 'result/second', 'run']},
          operation: {any_of: ['read']}, exclusions: []},
        {entry_id: 'request-original', outcome: 'allow',
          principal: {any_of: [principal]},
          connection: {any_of: [connection]},
          resource: {any_of: ['source-free-values']},
          operation: {any_of: ['write']}, exclusions: []},
      ]});
    const [, read, write] = account.entries;
    assert.equal(read.principal.any_of.includes('foreign-owner'), false);
    assert.equal(read.connection.any_of.includes('foreign-site'), false);
    assert.equal(read.resource.any_of.includes('result/foreign'), false);
    assert.equal(read.operation.any_of.includes('write'), false);
    assert.equal(write.resource.any_of.includes('run'), false);
    assert.equal(write.resource.any_of.includes('duckdb-acquired'), false);
    assert.equal(await selected.authenticate('Bearer foreign'), undefined);
    assert.deepEqual(cases, before);
  }
});

function nativeGraphSubmissionCaller(ports: SubmissionPorts) {
  const text = readFileSync(new URL('./test-native-sga-public-source.mjs', import.meta.url), 'utf8');
  const parsed = parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
  const declarations = parsed.body.filter(node => node.type === 'VariableDeclaration' &&
    node.declarations.some(value => ['log', 'submissions', 'run'].includes((value.id as SyntaxNode).name)));
  assert.equal(declarations.length, 3);
  // Explicit SDK/file/process ports observe the actual argv and retained
  // submission, without importing product modules or invoking Native.
  return new Function('assert', 'client', 'writeFile', 'join', 'installation', 'execFile',
    'executable', 'common', 'randomUUID', declarations.map(node => text.slice(node.start, node.end)).join('\n') +
    '\nreturn run;')(assert, ports.client, ports.writeFile, (...parts: string[]) => parts.join('/'), 'fixture-root',
    ports.execFile, 'original-native', ['--endpoint', 'https://fixture.invalid/'], ports.randomUUID) as (...args: string[]) => Promise<string>;
}

test('Native Graph submission retains its original reference and bounded submit attempt', async () => {
  const writes = new Map<string, unknown>(), calls: string[][] = [], attempts = new Map<string, string>();
  let submissions = 0, uuids = 0;
  const run = nativeGraphSubmissionCaller({
    client: {newSubmission({nonce}) {submissions++;return {nonce, epoch: 'original-epoch'};}},
    async writeFile(path, body, options) {
      assert.deepEqual(options, {mode: 0o600});assert.equal(writes.has(path), false);
      writes.set(path, JSON.parse(body));
    },
    randomUUID: () => `00000000-0000-4000-8000-${String(++uuids).padStart(12, '0')}`,
    execFile(command, args, options, callback) {
      assert.equal(command, 'original-native');
      assert.deepEqual(args.slice(0, 2), ['--endpoint', 'https://fixture.invalid/']);
      assert.deepEqual(options, {cwd: 'fixture-root', timeout: 60000, maxBuffer: 1024 * 1024});
      const argv = args.slice(2), kind = argv[0];calls.push(argv);
      if (kind === 'aql' || kind === 'start') {
        assert.equal(argv.filter(value => value === '--submission-ref-file').length, 1);
        assert.equal(argv.filter(value => value === '--operation-attempt-id').length, 1);
        const nonce = argv[argv.indexOf('--request-id') + 1];
        const file = argv[argv.indexOf('--submission-ref-file') + 1];
        assert.deepEqual(writes.get('fixture-root/' + file), {nonce, epoch: 'original-epoch'});
        const attempt = argv[argv.indexOf('--operation-attempt-id') + 1];
        assert.ok(attempt.length > 0 && attempt.length <= 128);
        if (attempts.has(nonce)) assert.equal(attempt, attempts.get(nonce));
        else attempts.set(nonce, attempt);
        assert.equal(argv.includes('--attempt-id'), false, 'submit is not a Result delivery attempt');
      } else if (kind === 'lookup-submission') {
        assert.equal(argv.includes('--operation-attempt-id'), false);
        assert.equal(argv.includes('--request-id'), false);
        assert.equal(argv.filter(value => value === '--submission-ref-file').length, 1);
      } else {
        assert.equal(kind, 'read');
        assert.equal(argv.includes('--operation-attempt-id'), false);
        assert.equal(argv.includes('--submission-ref-file'), false);
        assert.equal(argv[argv.indexOf('--attempt-id') + 1], 'original-read-attempt');
      }
      callback(null, 'original reply', '');
    },
  });
  const nonce = 'original-' + 'n'.repeat(110);
  for (let index = 0; index < 2; index++) {
    assert.equal(await run('aql', '--program-file', 'original.aql', '--format', 'aql-text',
      '--request-id', nonce), 'original reply');
  }
  await run('lookup-submission', '--request-id', nonce);
  await run('read', '--ref-file', 'original-ref.json', '--attempt-id', 'original-read-attempt');
  await run('start', '--program-file', 'original.json', '--request-id', 'second-original');
  assert.equal(submissions, 2);assert.equal(writes.size, 2);assert.equal(uuids, 2);
  assert.equal(new Set(attempts.values()).size, 2);
  assert.deepEqual(calls[0], calls[1]);
  assert.equal(calls[2][calls[2].indexOf('--submission-ref-file') + 1],
    calls[0][calls[0].indexOf('--submission-ref-file') + 1]);
});

test('Native Graph submission failures preserve the original error without retry or replacement', async () => {
  let writes = 0, submissions = 0, calls = 0;
  const original = Object.assign(new Error('duplicate operation attempt option'), {code: 2});
  const run = nativeGraphSubmissionCaller({
    client: {newSubmission({nonce}) {submissions++;return {nonce};}},
    async writeFile() {writes++;}, randomUUID: () => '00000000-0000-4000-8000-000000000001',
    execFile(command, args, options, callback) {
      calls++;
      if (args.includes('aql')) {
        assert.equal(args.filter(value => value === '--operation-attempt-id').length, 2);
        callback(original, '', 'duplicate operation attempt option');
      } else {
        assert.ok(args.includes('lookup-submission'));
        assert.equal(args.includes('--operation-attempt-id'), false);
        callback(null, 'same original lookup', '');
      }
    },
  });
  await assert.rejects(run('lookup-submission', '--request-id', 'never-submitted'), /lookup requires saved original/u);
  assert.equal(calls + writes + submissions, 0);
  await assert.rejects(run('aql', '--program-file', 'original.aql', '--format', 'aql-text',
    '--request-id', 'original', '--operation-attempt-id', 'foreign-attempt'), error => (error as Error).cause === original);
  assert.equal(calls, 1);
  assert.equal(await run('lookup-submission', '--request-id', 'original'), 'same original lookup');
  assert.equal(calls, 2);assert.equal(writes, 1);assert.equal(submissions, 1);
});

function nativeGraphRefusalCaller(ports: RefusalPorts) {
  const text = readFileSync(new URL('./test-native-sga-public-source.mjs', import.meta.url), 'utf8');
  const parsed = parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
  const declarations = nodes(parsed, node => node.type === 'VariableDeclaration' &&
    node.declarations.some(value => value.id.name === 'inputCodes'));
  const loops = nodes(parsed, node => node.type === 'ForOfStatement' && node.right.name === 'graphSourceRefusals');
  assert.equal(declarations.length, 1); assert.equal(loops.length, 1);
  // Exercise the actual refusal loop, including its original lookup/no-I/O
  // checks, with explicit process/file ports and no Native or product import.
  return new Function('assert', 'graphSourceRefusals', 'selectOriginal', 'writeFile', 'join', 'installation',
    'randomUUID', 'observe', 'run', 'console', 'return (async () => {\n' +
    text.slice(declarations[0].start, declarations[0].end) + '\n' +
    text.slice(loops[0].start, loops[0].end) + '\n})();')(
    assert, ports.refusals, ports.selectOriginal, ports.writeFile, (...parts: string[]) => parts.join('/'), 'fixture-root',
    () => 'original-nonce', ports.observe, ports.run, ports.console);
}

test('Native Graph refusals preserve exact authored codes and closed fallback', async () => {
  async function execute({expectedCode, message, admitted = false, changed = false}: {
    expectedCode?: string; message: string; admitted?: boolean; changed?: boolean;
  }) {
    const item = Object.freeze({name: 'original-refusal', text: 'original source', format: 'aql-text',
      ...(expectedCode === undefined ? {} : {expectedCode})});
    const calls: string[][] = [], writes: {path: string; body: string}[] = [], logs: string[] = [];
    let observations = 0;
    const result = nativeGraphRefusalCaller({refusals: [item],
      async selectOriginal(name) {
        assert.equal(name, item.name);
        assert.equal(calls.length + writes.length + observations, 0);
      },
      async writeFile(path, body) {writes.push({path, body});},
      observe() {observations++;return {providerIo: 0, dispatches: 0,
        acceptedRuns: changed && observations > 1 ? 1 : 0};},
      async run(...args) {
        calls.push(args);
        if (args[0] === 'aql') throw new Error(message);
        assert.equal(args[0], 'lookup-submission');
        assert.deepEqual(args.slice(1), ['--request-id', calls[0].at(-1)]);
        return JSON.stringify(admitted ? {kind: 'not_accepted', admission: {}} : {kind: 'not_accepted'});
      }, console: {log: line => logs.push(line)},
    });
    return {result, calls, writes, logs, observations: () => observations};
  }
  const refusal = (code: string) => `aql: actql-native-client: ${code}\n`;
  const explicit = await execute({expectedCode: 'ClientProgramImplementationLimit',
    message: refusal('ClientProgramImplementationLimit')});
  await explicit.result;
  assert.deepEqual(explicit.calls.map(args => args[0]), ['aql', 'lookup-submission']);
  assert.deepEqual(explicit.writes, [{path: 'fixture-root/original-refusal.native-source', body: 'original source'}]);
  assert.equal(explicit.observations(), 2); assert.equal(explicit.logs.length, 1);
  for (const code of ['ClientProgramInvalidInput', 'ClientParametersInvalid', 'ClientParametersTooLarge',
    'ClientProgramUnsupported', 'ClientProgramNeedsInputs', 'ClientProgramRejected']) {
    const fallback = await execute({message: refusal(code)});
    await fallback.result;
    assert.equal(fallback.calls.length, 2);
  }
  for (const options of [
    {expectedCode: 'ClientProgramImplementationLimit', message: refusal('ClientProgramInvalidInput')},
    {expectedCode: 'ClientProgramImplementationLimit', message: refusal('UnknownRefusal')},
    {message: refusal('ClientProgramImplementationLimit')},
    {message: refusal('UnknownRefusal')},
    {message: 'untyped preparation failure'},
  ]) {
    const rejected = await execute(options);
    await assert.rejects(rejected.result, {code: 'ERR_ASSERTION'});
    assert.equal(rejected.calls.length, 1); assert.equal(rejected.observations(), 1);
    assert.deepEqual(rejected.logs, []);
  }
  for (const extra of [{admitted: true}, {changed: true}]) {
    const rejected = await execute({message: refusal('ClientProgramInvalidInput'), ...extra});
    await assert.rejects(rejected.result, {code: 'ERR_ASSERTION'});
    assert.equal(rejected.calls.length, 2); assert.deepEqual(rejected.logs, []);
  }
});

const limits = {maxReadWireBytes: 4096, maxRowWireBytes: 1024, maxRowRetainedValueBytes: 1024,
  maxRetainedValueBytes: 4096, maxRows: 10, maxBatchRows: 3, maxBatchRetainedValueBytes: 1024};

async function sdkOriginal(t: TestContext, name: string, parameters?: QueryParameters) {
  const sdk = await import('../packages/sdk/index.mjs');
  const {submissionEpoch} = await import('../packages/sdk/submission-fixture.mjs');
  const calls: string[] = [], original = {epoch: submissionEpoch, nonce: 'original-' + name};
  const ref = {namespaceId: 'packed-original', authorityScopeCid: submissionEpoch.authorityScopeCid,
    runDefinitionCid: 'sha256:' + 'd'.repeat(64)};
  let intentCid: string | undefined, foreign = false;
  const client = await sdk.connectInProcess({mode: 'local', owner: 'local'}, {perform(operation: string, body: FixtureSubmitBody): unknown {
    if (operation === 'connect') return {version: 'actql-client-host/0.1', mode: 'local', owner: 'local',
      durability: 'durable', scopeRef: 'packed-original', capabilities: ['aql-document'], submissionEpoch, limits};
    if (operation === 'close') return;
    calls.push(operation);
    if (operation === 'lookup-request') return {kind: 'not_found'};
    if (operation === 'lookup-submission') {
      assert.deepEqual(body.submissionRef, original, 'lookup needs the original Owner outcome, not this replay candidate');
      return {kind: 'ready', submissionRef: foreign ? {...original, nonce: 'foreign'} : original,
        intentCid, admission: {ref, durability: 'durable', revision: 1}};
    }
    if (operation === 'submit-intent') {
      assert.deepEqual(body.submissionRef, original);
      assert.equal(body.intentCid, intentCid);
      return {kind: 'already_satisfied', attemptRef: body.attemptRef,
        outcome: {kind: 'ready', submissionRef: original, intentCid,
          admission: {ref, durability: 'durable', revision: 1}}};
    }
    assert.equal(operation, 'submit-named-intent');
    assert.equal(body.requestName, name);
    intentCid ??= body.intentCid;
    if (body.intentCid !== intentCid) return {kind: 'conflict', reason: 'intent',
      requestName: name, intentCid: body.intentCid, attemptRef: body.attemptRef};
    return {kind: 'observed', requestName: name, intentCid, attemptRef: body.attemptRef,
      outcome: {kind: 'ready', submissionRef: original, intentCid,
        admission: {ref, durability: 'durable', revision: 1}}};
  }} as Parameters<typeof sdk.connectInProcess>[1]);
  t.after(() => client.close());
  const document = JSON.stringify({stages: [{steps: [{values: {rows: [{id: 1}, {id: 2}]}}]}]});
  const execution = await client.startSource(document, {format: 'json', requestId: name,
    ...(parameters === undefined ? {} : {parameters})});
  assert.notDeepEqual(sdk.getSubmissionInput(execution)!.submissionRef, original);
  assert.deepEqual((sdk.getSubmissionOutcome(execution) as Extract<SubmissionOutcome, {kind: 'ready'}>).submissionRef, original);
  return {sdk, client, execution, document, original, calls, makeForeign: () => {foreign = true;}};
}

test('packed named callers look up original outcomes and keep replay and intent conflict distinct', async t => {
  const smoke = actor('smoke.mjs');
  const acquired = between(smoke, 'async function runAcquiredApplication(options, requestId) {',
    '// Focused review acceptance');
  const checks = [
    ['packed-standard-values', between(smoke, "  .deliveryAttempt(reader.attemptId)).kind, 'found');",
      'assert.deepEqual((await installedLocal.attach(execution.ref)).ref,')],
    ['packed-remote-values', between(smoke, 'assert.deepEqual((await installedRemote.attach(remoteExecution.ref)).ref,\n  remoteExecution.ref);',
      "await assert.rejects(remoteExecution.result('answer').all({maxRows: 1}),")],
    ['packed-acquired-local', between(acquired, "    'found');", '  return {client, execution, b, c'), {minimum: 1}],
    ['packed-standard-values', between(smoke, "await checkSegmentedResults(installedLocal, 'local');",
      'installedLocal.close();')],
  ] as const;
  for (const [name, fragment, parameters] of checks) {
    const f = await sdkOriginal(t, name, parameters);
    const check = new Function('assert', 'installedLocal', 'installedRemote', 'client', 'execution', 'remoteExecution',
      'requestId', 'document', 'acquiredDocument', 'getSubmissionOutcome', 'getSubmissionAttempt', 'valuesSubmission',
      'return (async () => {' + fragment + '})();');
    const invoke = () => check(assert, f.client, f.client, f.client, f.execution, f.execution,
      name, f.document, f.document, f.sdk.getSubmissionOutcome, f.sdk.getSubmissionAttempt,
      f.sdk.getSubmissionOutcome(f.execution));
    const before = f.calls.length;
    await invoke();
    const calls = f.calls.slice(before);
    assert.equal(calls.filter(value => value === 'lookup-request').length, 0);
    const replayed = fragment.includes('startSource');
    assert.equal(calls.filter(value => value === 'submit-named-intent').length, replayed ? 2 : 0);
    if (calls.includes('lookup-submission')) {
      f.makeForeign();
      await assert.rejects(invoke(), {code: 'InvalidHostSubmissionLookup'});
      assert.equal(f.calls.slice(before).filter(value => value === 'submit-named-intent').length, replayed ? 2 : 0);
    }
  }
});

test('packed lost-reply callers keep the sent SDK candidate and only look it up', async t => {
  const sdk = await import('../packages/sdk/index.mjs');
  const {submissionEpoch} = await import('../packages/sdk/submission-fixture.mjs');
  const originalGlobalFetch = globalThis.fetch, packets: {operation: string | undefined; body: FixtureSubmitBody}[] = [],
    outcomes = new Map<string, {submissionRef: FixtureSubmitBody['submissionRef']; admission: {ref: unknown}}>();
  t.after(() => {globalThis.fetch = originalGlobalFetch;});
  const originalFetch: FakeFetch = async (url, options) => {
    const operation = new URL(url as string).pathname.split('/').at(-1), body: FixtureSubmitBody = JSON.parse(options!.body as string);
    if (operation === 'connect') return Response.json({version: 'actql-client-host/0.1', mode: 'remote', owner: 'remote',
      durability: 'durable', scopeRef: 'packed-loss', capabilities: ['aql-document'], submissionEpoch, limits});
    packets.push({operation, body});
    if (operation === 'lookup-submission') {
      const outcome = outcomes.get(body.submissionRef.nonce); assert(outcome);
      assert.deepEqual(body.submissionRef, outcome.submissionRef);
      return Response.json(outcome);
    }
    if (operation === 'attach') return Response.json({ref: body.ref, durability: 'durable', revision: 1});
    assert.equal(operation, 'submit-named-intent');
    const outcome = {kind: 'ready', submissionRef: body.submissionRef, intentCid: body.intentCid,
      admission: {ref: {namespaceId: 'packed-loss', authorityScopeCid: submissionEpoch.authorityScopeCid,
        runDefinitionCid: 'sha256:' + 'e'.repeat(64)}, durability: 'durable', revision: 1}};
    outcomes.set(body.submissionRef.nonce, outcome);
    return Response.json({kind: 'observed', requestName: body.requestName, intentCid: body.intentCid,
      attemptRef: body.attemptRef, outcome});
  };
  globalThis.fetch = originalFetch;
  const client = await sdk.connect({mode: 'remote', endpoint: 'https://packed.example/', token: 'fixture-token', durability: 'durable'});
  t.after(() => client.close());
  const smoke = actor('smoke.mjs');
  const adopted = actor('adopted-acquired-lost-ack.mjs');
  const attempts = [
    () => new Function('assert', 'installedRemote', 'document', 'originalFetch', 'getSubmissionInput',
      'return (async () => {let remoteReplyLost = false;' +
      between(smoke, 'let remoteReplyLost = false;', "assert.equal((await resumedRemote.wait()).status, 'succeeded');") +
      '})();')(assert, client, '{}', originalFetch, sdk.getSubmissionInput),
    () => new Function('assert', 'client', 'acquiredDocument', 'originalFetch', 'getSubmissionInput',
      'endpoint', 'signal', 'originalRef',
      'return (async () => {let acquiredReplyLost = false; let checkedFailure;' +
      between(adopted, 'let acquiredReplyLost = false;', 'const [reservedRef]') +
      'await checkedFailure; globalThis.fetch = originalFetch; const reservedRef = originalRef();' +
      'const foundAcquired = ' + between(adopted, 'const foundAcquired = ',
        "assert.equal((await recoveredAcquired.wait({signal})).status, 'succeeded');") +
      '})();')(assert, client, '{}', originalFetch, sdk.getSubmissionInput, 'https://packed.example',
      AbortSignal.timeout(3000), () => outcomes.get(packets.at(-1)!.body.submissionRef.nonce)!.admission.ref),
  ];
  for (const attempt of attempts) {
    const before = packets.length;
    await attempt();
    assert.deepEqual(packets.slice(before).map(value => value.operation), ['submit-named-intent', 'lookup-submission', 'attach']);
    assert.deepEqual(packets[before + 1].body.submissionRef, packets[before].body.submissionRef);
    assert.deepEqual(packets[before + 2].body.ref, outcomes.get(packets[before].body.submissionRef.nonce)!.admission.ref);
  }
});

test('packed restart actors retain complete original submission refs beside their Run refs', async t => {
  const ordinary = await sdkOriginal(t, 'saved-values'), acquired = await sdkOriginal(t, 'saved-acquired', {minimum: 1});
  const saved = new Map<string, string>();
  for (const [name, paths] of [
    ['smoke.mjs', ['run-submission-ref.json', 'acquired-local-submission-ref.json']],
    ['reserve-remote.mjs', ['restart-remote-submission-ref.json', 'restart-acquired-submission-ref.json']],
  ] as const) {
    const text = actor(name), parsed = parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
    for (const [index, path] of paths.entries()) {
      const calls = nodes(parsed, node => node.type === 'CallExpression' && node.callee.name === 'writeFileSync' &&
        node.arguments[0]?.value === path);
      assert.equal(calls.length, 1, path);
      const write = (file: string, bytes: string, options: {mode: number}) => {
        assert.equal(file, path); assert.equal(options.mode, 0o600);
        const expected = index === 0 ? ordinary.original : acquired.original;
        assert.deepEqual(JSON.parse(bytes), expected); saved.set(path, bytes);
      };
      new Function('writeFileSync', 'getSubmissionOutcome', 'execution', 'acquiredLocal', 'acquired',
        text.slice(calls[0].start, calls[0].end))(write, ordinary.sdk.getSubmissionOutcome,
        ordinary.execution, {execution: acquired.execution}, acquired.execution);
    }
  }
  for (const [name, paths] of [
    ['restart.mjs', ['run-submission-ref.json', 'acquired-local-submission-ref.json']],
    ['resume-remote.mjs', ['restart-remote-submission-ref.json', 'restart-acquired-submission-ref.json']],
  ] as const) {
    const text = actor(name), parsed = parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
    assert.equal(nodes(parsed, node => node.type === 'CallExpression' && node.callee.property?.name === 'lookupRequest').length, 0);
    for (const path of paths) {
      const reads = nodes(parsed, node => node.type === 'CallExpression' && node.callee.name === 'readFileSync' && node.arguments[0]?.value === path);
      assert.equal(reads.length, 1, path);
      const declaration = nodes(parsed, node => node.type === 'VariableDeclarator' &&
        node.init && node.start < reads[0].start && node.end >= reads[0].end);
      assert.equal(declaration.length, 1);
      const restored = new Function('readFileSync', 'return (' + text.slice(declaration[0].init.start, declaration[0].init.end) + ');')(
        (file: string, encoding: string) => {assert.equal(encoding, 'utf8'); return saved.get(file);});
      assert.deepEqual(restored, JSON.parse(saved.get(path)!));
    }
  }
});

test('packed restart explicitly continues the original submission instead of only observing its name', async t => {
  const text = actor('resume-remote.mjs');
  const parsed = parse(text, {ecmaVersion: 'latest', sourceType: 'module'});
  for (const [name, requestName, parameters] of [
    ['execution', 'packed-restart-before-physical-start', undefined],
    ['acquiredResumed', 'packed-acquired-restart-before-start', {minimum: 1}],
  ] as const) {
    const f = await sdkOriginal(t, requestName, parameters);
    const declaration = nodes(parsed, node => node.type === 'VariableDeclaration' &&
      node.declarations.some(value => value.id.name === name));
    assert.equal(declaration.length, 1);
    const invoke = new Function('client', 'document', 'acquiredDocument', 'submissionRef', 'acquiredSubmissionRef',
      'return (async () => {' + text.slice(declaration[0].start, declaration[0].end) +
      '\nreturn ' + name + ';})();');
    const before = f.calls.length;
    const replayed = await invoke(f.client, f.document, f.document, f.original, f.original);
    assert.deepEqual(f.calls.slice(before), ['submit-intent']);
    assert.deepEqual(replayed.ref, f.execution.ref);
    assert.deepEqual((f.sdk.getSubmissionOutcome(replayed) as Extract<SubmissionOutcome, {kind: 'ready'}>).submissionRef, f.original);
  }
});

test('packed acquisition inspection consumes the original SDK outcome and existing typed identity projection', async t => {
  const f = await sdkOriginal(t, 'packed-acquired-remote', {minimum: 1});
  const smoke = actor('smoke.mjs'), parsed = parse(smoke, {ecmaVersion: 'latest', sourceType: 'module'});
  const writers = nodes(parsed, node => node.type === 'CallExpression' && node.callee.name === 'writeFileSync' &&
    node.arguments[0]?.value === 'acquired-remote-original.json');
  assert.equal(writers.length, 1, 'The child must retain its actual original outcome beside the original Run ref');
  let saved!: string;
  new Function('writeFileSync', 'acquiredRemote', 'getSubmissionOutcome',
    smoke.slice(writers[0].start, writers[0].end))((file: string, wire: string, options: {mode: number}) => {
    assert.equal(file, 'acquired-remote-original.json'); assert.equal(options.mode, 0o600); saved = wire;
  }, {execution: f.execution}, f.sdk.getSubmissionOutcome);
  const original = JSON.parse(saved);
  assert.deepEqual(original.submissionRef, f.original);
  assert.deepEqual(original.ref, f.execution.ref);
  assert.notDeepEqual(original.submissionRef, f.sdk.getSubmissionInput(f.execution)!.submissionRef);
  const imports = nodes(tree, node => node.type === 'VariableDeclarator' && node.id.name === 'installedControl');
  assert.equal(imports.length, 1);
  const installedModule = imports[0].init.argument;
  assert.equal(installedModule.type, 'ImportExpression');
  const installedSpecifier = installedModule.source;
  assert.equal(installedSpecifier.type, 'MemberExpression');
  assert.equal(installedSpecifier.property.name, 'href');
  const installedUrl = installedSpecifier.object;
  assert.equal(installedUrl.callee.name, 'pathToFileURL');
  const installedPath = installedUrl.arguments[0];
  assert.equal(installedPath.callee.name, 'join');
  assert.equal(installedPath.arguments[0].name, 'root');
  assert.deepEqual(installedPath.arguments.slice(1).map(node => node.value),
    ['node_modules', '@actql', 'local-node', '_build', 'js', 'release', 'build',
      'connectors_builtin_node', 'connectors_builtin_node.js']);
  const start = source.indexOf('const acquiredOriginal =');
  const end = source.indexOf('await remoteHost.close();', start);
  assert.ok(start >= 0 && end > start);
  const epoch = Object.freeze({fixture: 'typed-original-epoch'}), calls: string[] = [];
  const control = {
    clientSubmissionEpoch(...args: unknown[]) {
      calls.push('epoch');
      assert.deepEqual(args, [f.original.epoch.authorityScopeCid, f.original.epoch.epochNonce,
        f.original.epoch.notBefore, f.original.epoch.expiresAt]);
      return epoch;
    },
    clientSubmissionRequestId(value: unknown, nonce: string) {
      calls.push('identity'); assert.equal(value, epoch); assert.equal(nonce, f.original.nonce);
      return 'original-internal-request';
    },
  };
  let inspections = 0;
  const host = {async inspectAcquisition(value: {principalId: string; requestId: string; connection: object}) {
    inspections++;
    if (value.principalId !== 'fixture-owner') throw new Error('AcquisitionInspectionDenied');
    assert.deepEqual(value.connection, {mode: 'remote', owner: 'remote'});
    if (value.requestId === 'never-submitted') return {state: 'not_started'};
    assert.equal(value.requestId, 'original-internal-request');
    return {state: 'completed_retained', ref: f.execution.ref};
  }};
  await new Function('assert', 'readFile', 'join', 'root', 'installedControl', 'userInfo', 'remoteHost',
    'return (async () => {' + source.slice(start, end) + '})();')(
    assert, async (path: string, encoding: string) => {assert.equal(path, 'fixture-root/acquired-remote-original.json');
      assert.equal(encoding, 'utf8'); return saved;}, (...parts: string[]) => parts.join('/'), 'fixture-root',
    control, () => ({username: 'fixture-owner'}), host);
  assert.deepEqual(calls, ['epoch', 'identity']); assert.equal(inspections, 3);
});

for (const hasOriginal of [false, true]) {
  test(`packed restart acquisition inspection ${hasOriginal ? 'uses the saved original' : 'does not inspect before any original exists'}`, async t => {
    const f = await sdkOriginal(t, 'packed-acquired-restart-before-start', {minimum: 1});
    const text = actor('restart-remote-host.mjs');
    const prefix = text.slice(0, text.indexOf('const server ='));
    const parsed = parse(prefix, {ecmaVersion: 'latest', sourceType: 'module'});
    let body = prefix;
    // Evaluate the actual caller with explicit Core/Host/file ports only.
    // This is not a compiled image, original epoch or Host initialization.
    const replacements = nodes(parsed, node => node.type === 'ImportExpression').map(node => {
      const path = node.source.arguments[0];
      assert.equal(node.source.callee.name, 'pathToFileURL'); assert.equal(path.callee.name, 'join');
      assert.deepEqual(path.arguments.slice(1).map(value => value.value),
        ['node_modules', '@actql', 'local-node', '_build', 'js', 'release', 'build',
          'connectors_builtin_node', 'connectors_builtin_node.js']);
      return {start: node.start, end: node.end, replacement: 'control'};
    });
    replacements.push(...parsed.body.filter(node => node.type === 'ImportDeclaration')
      .map(node => ({start: node.start, end: node.end, replacement: ''})));
    for (const node of replacements.sort((a, b) => b.start - a.start)) {
      body = body.slice(0, node.start) + node.replacement + body.slice(node.end);
    }
    const reads: string[] = [], projections: string[] = [], logs: string[] = [], epoch = {}, originalRef = f.execution.ref;
    const control = {
      clientSubmissionEpoch(...args: unknown[]) {
        projections.push('epoch');
        assert.deepEqual(args, [f.original.epoch.authorityScopeCid, f.original.epoch.epochNonce,
          f.original.epoch.notBefore, f.original.epoch.expiresAt]); return epoch;
      },
      clientSubmissionRequestId(value: unknown, nonce: string) {
        projections.push('identity'); assert.equal(value, epoch); assert.equal(nonce, f.original.nonce);
        return 'same-original-private-id';
      },
    };
    let selected!: HostOptions, inspections = 0;
    const host = {async inspectAcquisition(value: {principalId: string; requestId: string; connection: object}) {
      inspections++; assert.equal(hasOriginal, true, 'No inspection may invent an original at first startup');
      assert.deepEqual(value, {requestId: 'same-original-private-id', principalId: 'fixture-owner',
        connection: {mode: 'remote', owner: 'remote'}});
      return {state: 'completed_retained', ref: originalRef};
    }};
    await new Function('assert', 'readFileSync', 'existsSync', 'join', 'process', 'userInfo',
      'openInstalledRemoteHttpHost', 'control', 'console', 'return (async () => {' + body + '})();')(
      assert, (path: string, encoding: string) => {
        reads.push(path); assert.equal(encoding, 'utf8');
        if (path === 'source-profile.json') return JSON.stringify({checkEnvironmentWire:
          JSON.stringify({host_policy_profile: {capacity: {fixture: 'same-host-capacity'}}})});
        if (path === 'remote-authorization.json') return '{}';
        assert.equal(hasOriginal, true);
        if (path === 'restart-acquired-submission-ref.json') return JSON.stringify(f.original);
        assert.equal(path, 'restart-acquired-ref.json'); return JSON.stringify(originalRef);
      }, (path: string) => {assert.equal(path, 'restart-acquired-submission-ref.json'); return hasOriginal;},
      (...parts: string[]) => parts.join('/'), {cwd: () => 'fixture-root', env: {}}, () => ({username: 'fixture-owner'}),
      async (options: HostOptions) => {selected = options; return host;}, control, {log: (value: string) => logs.push(value)});
    assert.equal(selected.sourceProfilePath, 'fixture-root/source-profile.json');
    assert.deepEqual(selected.hostCapacityPolicy, {fixture: 'same-host-capacity'});
    assert.deepEqual(logs, ['RECOVERY:' + (hasOriginal ? 'completed_retained' : 'not_observed')]);
    assert.equal(inspections, hasOriginal ? 1 : 0);
    assert.deepEqual(projections, hasOriginal ? ['epoch', 'identity'] : []);
    assert.equal(reads.includes('restart-acquired-submission-ref.json'), hasOriginal);
  });
}
