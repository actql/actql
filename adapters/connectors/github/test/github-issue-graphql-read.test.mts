// Independent original GitHub Issue boundary cases; expected rows stay local.
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash, type Hash} from 'node:crypto';
import {performance} from 'node:perf_hooks';
import {callHttpsCredentialResource, withHttpsCredentialRunResponseOriginal} from '../../../site-node/https-credential-resource.mjs';
import {graphqlRoute, issueReads} from './github-graphql.fixture.mjs';
import {openGitHubReadFixture as setup, accountedGitHubRows as accountedIssueRows} from './github-read.fixture.mjs';

type Read = Awaited<ReturnType<typeof setup>>['read'];
type Request = Parameters<typeof callHttpsCredentialResource>[0];
type Response = Awaited<ReturnType<typeof callHttpsCredentialResource>>;
type World = Parameters<typeof setup>[1];
type Repository = World['repositories'] extends ReadonlyMap<string, infer Value>
  ? {-readonly [K in keyof Value]: Value[K]} : never;
type FixtureWorld = Omit<World, 'repositories' | 'names'> & {
  repositories: Map<string, Repository>; names: Map<string, string>;
};
type Stopped = Error & {code: string; stopped: boolean;
  acceptedPages: readonly {rows: number}[]; basis: {remaining: number};
  unfetched: {page: number; after: string | null}; refusal: {kind: string; basis?: unknown}};
const A = {nodeId: 'R_A', databaseId: 1296269, nameWithOwner: 'octo/hello'};
const issues = (count: number) => Array.from({length: count}, (_, index) =>
  ({number: index + 1}));
const row = (number: number) => ({number: String(number), node_id: `I_${number}`,
  // GitHub's GraphQL states no body as "", kept exactly as given.
  title: `Issue ${number}`, state: 'open', body: '', author: 'octocat',
  comments: '0', state_reason: null, assignees: [], labels: [],
  url: `https://github.com/octo/hello/issues/${number}`, milestone: null, created_at: '2026-10-01T00:00:00.000Z',
  updated_at: '2026-10-02T00:00:00.000Z', closed_at: null});


const world = (extra: Partial<FixtureWorld> = {}): FixtureWorld => ({
  repositories: new Map([['R_A', {databaseId: 1296269,
    nameWithOwner: 'octo/hello', issues: issues(5)}]]),
  names: new Map([['octo/hello', 'R_A']]), pageSize: 2, ...extra});

const stopOf = (promise: ReturnType<Read>) =>
  promise.then(() => undefined, error => error) as Promise<Stopped>;

test('pages are read from the published node ID until the last cursor', async t => {
  const context = await setup(t, world());
  const result = await context.read();
  assert.equal(result.complete, true);
  assert.deepEqual(result.rows, [1, 2, 3, 4, 5].map(row));
  const reads = issueReads(context.fixture);
  assert.equal(reads.length, 3);
  // Every request names the published node ID; the cursor advances.
  assert.deepEqual(reads.map(request => request.variables.id),
    ['R_A', 'R_A', 'R_A']);
  assert.deepEqual(reads.map(request => request.variables.after),
    [null, Buffer.from('cursor:1').toString('base64'),
      Buffer.from('cursor:3').toString('base64')]);
  for (const entry of context.fixture.seen()) {
    assert.equal(entry.method, 'POST');
    assert.equal(entry.pathname, '/graphql');
    assert.equal(entry.headers['x-github-api-version'], '2026-03-10');
  }
});

test('page callbacks do not hash the previously received response bodies', async t => {
  const context = await setup(t, world());
  const bodies = new Set<unknown>();
  const prototype = Object.getPrototypeOf(createHash('sha256'));
  const update = prototype.update;
  let checks = 0, bytes = 0, pages = 0;
  const hashes = t.mock.method(prototype, 'update', function (this: Hash, data: string | NodeJS.ArrayBufferView, ...args: unknown[]) {
    if (bodies.has(data)) { checks++; bytes += (data as NodeJS.ArrayBufferView).byteLength; }
    return Reflect.apply(update, this, [data, ...args]);
  });
  const cpu = process.cpuUsage(), started = performance.now();
  let result;
  try {
    result = await context.read({
      callResource: async (request: Request) => {
        const response = await callHttpsCredentialResource(request);
        bodies.add(response.body);
        return response;
      },
      chargePage: body => Object.freeze({body}),
      consumePage: () => { pages++; },
    });
  } finally { hashes.mock.restore(); }
  const used = process.cpuUsage(cpu);
  t.diagnostic(JSON.stringify({responsePrefixChecks: checks, hashedResponseBytes: bytes,
    elapsedMs: performance.now() - started, cpuUserMs: used.user / 1000,
    cpuSystemMs: used.system / 1000, physicalRequests: context.fixture.seen().length,
    qualification: 'one actual Credential/SQLite/loopback TLS diagnostic; not an ordinary latency distribution'}));
  assert.equal(result.complete, true);
  assert.deepEqual(result.rows, [1, 2, 3, 4, 5].map(row));
  assert.equal(context.fixture.seen().length, 3);
  assert.equal(pages, 3);
  // Count only hashes after the physical response returns to this driver;
  // the Credential Owner already hashed its original receipt before that.
  // Functional and mutation/refusal controls cover admission independently.
  assert.equal(checks, 0, `unchanged original response checks must not rehash bodies: ${checks}`);
  assert.ok(context.journal.recover().every(record => record.outcome === 'succeeded'));
});

test('a same-name repository B never changes the requested node', async t => {
  const state = world();
  const context = await setup(t, state);
  // B now owns the name; A keeps its node ID.
  state.repositories.set('R_B', {databaseId: 424242,
    nameWithOwner: 'octo/hello', issues: issues(9)});
  state.names.set('octo/hello', 'R_B');
  state.repositories.get('R_A')!.nameWithOwner = 'octo/hello';
  const result = await context.read();
  assert.deepEqual(result.rows.map(entry => entry.number), ['1', '2', '3', '4', '5']);
  assert.ok(issueReads(context.fixture).every(request =>
    request.variables.id === 'R_A'));
});

test('a response for another repository, ID spelling or name is refused', async t => {
  for (const [change, code] of [
    [(state: FixtureWorld) => { state.repositories.get('R_A')!.databaseId = 424242; },
      'GitHubRepositoryIdentityChanged'],
    [(state: FixtureWorld) => { state.repositories.get('R_A')!.answerId = 'R_A_next'; },
      'GitHubRepositoryRepublishRequired'],
    [(state: FixtureWorld) => { state.repositories.get('R_A')!.nameWithOwner = 'octo/renamed'; },
      'GitHubRepositoryBindingChanged'],
  ] as const) {
    const state = world();
    change(state);
    const context = await setup(t, state);
    const error = await stopOf(context.read());
    assert.equal(error.code, code);
    assert.equal(error.stopped, true);
    assert.deepEqual(error.acceptedPages, []);
    assert.equal(issueReads(context.fixture).length, 1);
  }
});

test('a vanished or unreadable repository is never looked up by name', async t => {
  const state = world();
  state.repositories.delete('R_A');
  state.repositories.set('R_B', {databaseId: 424242,
    nameWithOwner: 'octo/hello', issues: issues(3)});
  state.names.set('octo/hello', 'R_B');
  const context = await setup(t, state);
  const error = await stopOf(context.read());
  // NOT_FOUND arrives as GraphQL errors with a null node.
  assert.equal(error.code, 'GitHubGraphQLRefused');
  assert.equal(error.refusal.kind, 'Errors');
  const seen = context.fixture.seen();
  assert.equal(seen.length, 1);
  assert.equal(JSON.parse(seen[0].body).variables.id, 'R_A');
  // A null node without errors is refused as unavailable too.
  const silent = await setup(t, {...world(),
    answer: () => ({body: {data: {node: null}}})});
  assert.equal((await stopOf(silent.read())).code,
    'GitHubRepositoryUnavailable');
  // Permission loss is a rejection, never a fallback.
  const denied = await setup(t, {...world(),
    answer: () => ({status: 401, body: {message: 'Bad credentials'}})});
  const refusal = await stopOf(denied.read());
  assert.equal(refusal.code, 'GitHubReadRejected');
  assert.equal(denied.fixture.seen().length, 1);
});

test('HTTP 200 errors and partial data are never a page', async t => {
  const limited = await setup(t, {...world(), answer: () => ({
    headers: {'x-ratelimit-remaining': '0', 'x-ratelimit-reset': '1790000000'},
    body: {data: null, errors: [{type: 'RATE_LIMITED',
      message: 'API rate limit exceeded'}]}})});
  const stop = await stopOf(limited.read());
  assert.equal(stop.code, 'GitHubRateLimited');
  assert.equal(stop.basis.remaining, 0);
  assert.equal(issueReads(limited.fixture).length, 1);
  const partial = await setup(t, {...world(), answer: () => ({body: {
    errors: [{type: 'FORBIDDEN', message: 'Resource not accessible'}],
    data: {node: {__typename: 'Repository', id: 'R_A',
      databaseId: 1296269, nameWithOwner: 'octo/hello',
      issues: {pageInfo: {hasNextPage: false, endCursor: null},
        nodes: []}}}}})});
  const refused = await stopOf(partial.read());
  assert.equal(refused.code, 'GitHubGraphQLRefused');
  assert.deepEqual(refused.refusal, {kind: 'Errors', type: 'FORBIDDEN'});
});

test('the Node exchange preserves quota headers on both 429 and 403', async t => {
  for (const status of [429, 403]) {
    const normal = graphqlRoute(() => world());
    const context = await setup(t, world({answer: variables => variables.after === null
      ? normal.handle({body: JSON.stringify({query: 'query ActqlIssues(', variables})})
      : {status, headers: {'x-ratelimit-remaining': '0', 'retry-after': '13'},
        body: {message: 'rate limit exceeded'}}}));
    const failure = await stopOf(context.read());
    assert.equal(failure.code, 'GitHubRateLimited');
    assert.equal(failure.basis.remaining, 0);
    assert.deepEqual(failure.acceptedPages.map(page => page.rows), [2]);
    assert.deepEqual(failure.unfetched, {page: 2, after: Buffer.from('cursor:1').toString('base64')});
    assert.equal(context.fixture.seen().length, 2);
  }
});

test('aborting an in-flight Node exchange stops before any page or retry', async t => {
  const requested = Promise.withResolvers<void>();
  const release = Promise.withResolvers<void>();
  const controller = new AbortController();
  const context = await setup(t, world({answer: async () => {
    requested.resolve();
    await release.promise;
    return {body: {data: null}};
  }}));
  let published = 0;
  const reading = stopOf(context.read({signal: controller.signal, consumePage: () => { published++; }}));
  try {
    await Promise.race([requested.promise, reading.then(() => assert.fail('read stopped before the provider request'))]);
    controller.abort(new Error('stop in-flight read'));
    const failure = await reading;
    assert.equal(failure.stopped, true);
    assert.deepEqual(failure.acceptedPages, []);
    assert.equal(published, 0);
    assert.equal(context.fixture.seen().length, 1);
  } finally {
    release.resolve();
  }
});

test('a missing, repeated or non-advancing cursor stops the read', async t => {
  const page = (endCursor: string | null, hasNextPage = true) => () => ({body: {data: {node: {
    __typename: 'Repository', id: 'R_A', databaseId: 1296269,
    nameWithOwner: 'octo/hello', issues: {pageInfo: {hasNextPage, endCursor},
      nodes: [{number: 1, id: 'I_1', title: 'Issue 1', state: 'OPEN',
        body: '', author: {login: 'octocat'}, comments: {totalCount: 0},
        createdAt: '2026-10-01T00:00:00Z', updatedAt: '2026-10-02T00:00:00Z',
        closedAt: null, milestone: null, stateReason: null,
        assignees: {totalCount: 0, pageInfo: {hasNextPage: false, endCursor: null}, nodes: []},
        labels: {totalCount: 0, pageInfo: {hasNextPage: false, endCursor: null}, nodes: []},
        url: 'https://github.com/octo/hello/issues/1'}]}}}}});
  const missing = await setup(t, {...world(), answer: page(null)});
  assert.equal((await stopOf(missing.read())).refusal.kind, 'MissingCursor');
  const repeated = await setup(t, {...world(), answer: page('same')});
  const cycle = await stopOf(repeated.read());
  assert.equal(cycle.code, 'GitHubCursorCycle');
  assert.deepEqual(cycle.acceptedPages.map(entry => entry.rows), [1]);
  assert.deepEqual(cycle.unfetched, {after: 'same', page: 2});
  assert.equal(issueReads(repeated.fixture).length, 2);

  const cursors = ['é', 'e\u0301', 'é'];
  let sent = 0;
  const older = await setup(t, {...world(), answer: () => page(cursors[sent++])()});
  const consumed: number[] = [];
  const charges: object[] = [];
  const longerCycle = await stopOf(older.read({
    chargePage: body => {const charge = {body}; charges.push(charge); return charge;},
    consumePage: (_, page, {charge}) => {assert.equal(charge, charges[page - 1]); consumed.push(page);},
  }));
  assert.equal(longerCycle.code, 'GitHubCursorCycle');
  assert.deepEqual(consumed, [1, 2]);
  assert.deepEqual(longerCycle.acceptedPages.map(entry => entry.rows), [1, 1]);
  assert.deepEqual(longerCycle.unfetched, {after: 'e\u0301', page: 3});
  assert.equal(charges.length, 3);
  assert.equal(issueReads(older.fixture).length, 3);
  assert.equal(older.journal.recover().length, 3);
});

test('page and row ceilings, revocation and a lost reply keep the stop', async t => {
  const pages = await setup(t, world());
  const ceiling = await stopOf(pages.read({limits: {maxPages: 1,
    maxRows: 100, maxBytes: 100_000, maxNodes: 10_000, maxDepth: 32,
    perPage: 100, maxRequestBytes: 16_384}}));
  assert.equal(ceiling.code, 'GitHubReadPageLimit');
  assert.deepEqual(ceiling.acceptedPages.map(entry => entry.rows), [2]);
  assert.deepEqual(ceiling.unfetched, {after: Buffer.from('cursor:1').toString('base64'), page: 2});
  assert.equal(issueReads(pages.fixture).length, 1);
  const rows = await setup(t, world());
  assert.equal((await stopOf(rows.read({limits: {maxPages: 5, maxRows: 3,
    maxBytes: 100_000, maxNodes: 10_000, maxDepth: 32, perPage: 100,
    maxRequestBytes: 16_384}}))).code, 'GitHubReadRowLimit');
  const revoked = await setup(t, world());
  let calls = 0;
  const denied = await stopOf(revoked.read({authorizationFor: async () => {
    calls++;
    throw Object.assign(new Error('ExecutionAuthorizationDenied'),
      {code: 'ExecutionAuthorizationDenied'});
  }}));
  assert.equal(denied.code, 'ExecutionAuthorizationDenied');
  assert.equal(calls, 1);
  assert.equal(revoked.fixture.seen().length, 0);
  const lost = await setup(t, world(), {faults: [{kind: 'lose-reply',
    method: 'POST', pathname: '/graphql'}]});
  const loss = await stopOf(lost.read());
  assert.equal(loss.stopped, true);
  assert.equal(lost.journal.recover().at(-1)!.outcome, 'unknown');
});

test('filters reach the fixed query only as typed variables', async t => {
  const context = await setup(t, world());
  await assert.rejects(context.read({filters: {state: 'draft', labels: []}}),
    {code: 'InvalidGitHubReadFilters'});
  assert.equal(context.fixture.seen().length, 0);
  assert.deepEqual(context.journal.recover(), []);

  await context.read({filters: {state: 'open', labels: ['日本語ラベル'],
    since: '2026-10-01T00:00:00Z'}});
  const [first] = issueReads(context.fixture);
  assert.deepEqual(first.variables, {id: 'R_A', first: 100, after: null,
    states: ['OPEN'], labels: ['日本語ラベル'],
    since: '2026-10-01T00:00:00Z'});
  const {fixture: unfilteredFixture, read: readUnfiltered} = await setup(t, world());
  await readUnfiltered();
  assert.equal(first.query, issueReads(unfilteredFixture)[0].query);
  assert.match(first.query, /^query ActqlIssues\(/u);
  assert.ok(!first.query.includes('日本語ラベル'));
  assert.ok(!first.query.includes('mutation'));
});

test('Issue read rejects invalid bounds and repository identities before provider I/O', async t => {
  const context = await setup(t, world());
  const limits = {maxPages: 5, maxRows: 100, maxBytes: 100_000, maxNodes: 10_000,
    maxDepth: 32, perPage: 100, maxRequestBytes: 16_384};
  for (const invalid of [{maxPages: 0}, {maxRows: 1.5}, {perPage: 101}]) {
    await assert.rejects(context.read({limits: {...limits, ...invalid}}),
      {code: 'InvalidGitHubReadLimits'});
  }
  await assert.rejects(context.read({repository: {...A, databaseId: Number.NaN}}),
    {code: 'InvalidGitHubRead'});
  await assert.rejects(context.read({repository: {...A, nodeId: ''}}),
    {code: 'InvalidGitHubReadRequest', refusal: 'InvalidNodeId'});
  assert.equal(context.fixture.seen().length, 0);
  assert.deepEqual(context.journal.recover(), []);
});


test('milestone titles survive authorized pages without an API selector', async t => {
  const titles = ['2', '*', 'none', 'null', '', '  release β / 日本語  '];
  const state = world();
  state.repositories.get('R_A')!.issues = [...titles.map((title, index) => ({
    number: index + 1, milestone: {title, number: 71, databaseId: 805, id: 'M_X'},
  })), {number: 7, milestone: null}];
  const context = await setup(t, state);
  const result = await context.read();
  assert.deepEqual(result.rows.map(row => row.milestone), [...titles, null]);
  const reads = issueReads(context.fixture);
  assert.equal(reads.length, 4);
  for (const request of reads) {
    assert.match(request.query, /milestone \{ title \}/u);
    assert.doesNotMatch(request.query, /\$milestone|milestone\s*:/u);
    assert.equal(Object.hasOwn(request.variables, 'milestone'), false);
  }
});

test('all Issue columns and both child connections complete through separately authorized physical uses', async t => {
  const state = world();
  const assignees = Array.from({length: 101}, (_, index) => index === 100 ? 'user-0' : `user-${index}`);
  const labels = Array.from({length: 101}, (_, index) => index === 100 ? ' é ' : `label-${index}`);
  state.repositories.get('R_A')!.issues = [{number: 7, stateReason: 'NOT_PLANNED',
    assignees, labels, url: 'https://github.com/octo/hello/issues/7'}];
  const context = await setup(t, state);
  const charged: unknown[] = [];
  const observed: unknown[] = [];
  let published = 0;
  const result = await context.read({
    chargePage: body => {
      const original = Object.freeze({body}); charged.push(original); return original;
    },
    consumeObservation: original => {
      assert.equal(charged.includes(original), true);
      assert.equal(original, charged[observed.length]); observed.push(original);
    },
    consumePage: (rows, page, {charge}) => {
      assert.equal(charge, charged[2]); assert.equal(page, 1);
      assert.deepEqual(rows[0].assignees, assignees);
      assert.deepEqual(rows[0].labels, labels);
      assert.equal(observed.length, 2); published++;
    },
  });
  assert.equal(result.complete, true);
  assert.equal(published, 1);
  assert.equal(charged.length, 3);
  assert.equal(context.fixture.seen().length, 3);
  assert.deepEqual(result.rows, [{...row(7), state_reason: 'not_planned', assignees, labels}]);
  const requests = context.fixture.seen().map(entry => JSON.parse(entry.body));
  assert.deepEqual(requests.map(value => value.variables.id), ['R_A', 'R_A', 'R_A']);
  assert.deepEqual(requests.slice(1).map(value => value.variables.number), [7, 7]);
  assert.match(requests[1].query, /^query ActqlIssueAssignees\(/u);
  assert.match(requests[2].query, /^query ActqlIssueLabels\(/u);
  const records = context.journal.recover();
  assert.equal(records.length, 3);
  assert.deepEqual(records.map(value => value.useId), ['read-0-0', 'read-0-1', 'read-0-2']);
});

test('a child page cannot cross repository Issue update or cursor identity and no partial row is published', async t => {
  for (const change of ['repository', 'issue', 'updated', 'count', 'cursor']) {
    const state = world();
    state.repositories.get('R_A')!.issues = [{number: 7,
      labels: Array.from({length: 101}, (_, index) => `label-${index}`)}];
    state.childAnswer = (_field, variables) => ({body: {data: {node: {
      __typename: 'Repository', id: 'R_A', databaseId: change === 'repository' ? 424242 : 1296269,
      nameWithOwner: 'octo/hello', issue: {
        id: change === 'issue' ? 'I_foreign' : 'I_7', number: 7,
        updatedAt: change === 'updated' ? '2026-10-03T00:00:00Z' : '2026-10-02T00:00:00Z',
        labels: {totalCount: change === 'count' ? 102 : 101,
          pageInfo: {hasNextPage: change === 'cursor',
            endCursor: change === 'cursor' ? variables.after : null},
          nodes: [{name: 'label-100'}]}}}}}});
    const context = await setup(t, state);
    let published = 0;
    const failure = await stopOf(context.read({consumePage: () => { published++; }}));
    assert.equal(failure.stopped, true, change);
    assert.equal(published, 0, change);
    assert.deepEqual(failure.acceptedPages, [], change);
    assert.equal(context.fixture.seen().length, 2, change);
  }
});

test('nested pages spend the existing request ceiling and current authorization is checked again before send', async t => {
  const state = world();
  state.repositories.get('R_A')!.issues = [{number: 7,
    labels: Array.from({length: 101}, (_, index) => `label-${index}`)}];
  const bounded = await setup(t, state);
  const failure = await stopOf(bounded.read({limits: {maxPages: 1,
    maxRows: 100, maxBytes: 100_000, maxNodes: 10_000, maxDepth: 32,
    perPage: 100, maxRequestBytes: 16_384}}));
  assert.equal(failure.code, 'GitHubReadPageLimit');
  assert.deepEqual(failure.acceptedPages, []);
  assert.equal(bounded.fixture.seen().length, 1);
  const checks: number[] = [];
  const revoked = await setup(t, state, {beforeAuthorize: index => {
    checks.push(index);
    if (index === 1) throw Object.assign(new Error('ExecutionAuthorizationDenied'),
      {code: 'ExecutionAuthorizationDenied'});
  }});
  const denied = await stopOf(revoked.read());
  assert.equal(denied.code, 'ExecutionAuthorizationDenied');
  assert.deepEqual(checks, [0, 1]);
  assert.equal(revoked.fixture.seen().length, 1);
  assert.equal(revoked.journal.recover().length, 1);
});


// Explicit component reservations exercise the original accounted RowRun;
// they are not the installed Host's normal resource supplier.

test('the same actual accounted RowRun admits child observations then captures exact array and int64 contracts', async t => {
  const state = world();
  const labels = Array.from({length: 101}, (_, index) => `label-${index}`);
  state.repositories.get('R_A')!.issues = [{number: 7, comments: 2147483647, labels}];
  const context = await setup(t, state, {accounted: true});
  const actualBodies: Response['body'][] = [];
  const result = await context.read({callResource: async (request: Request) => {
    const response = await callHttpsCredentialResource(request);
    actualBodies.push(response.body);
    return response;
  }});
  assert.equal(context.rowRun!.receivedBytes(), actualBodies.reduce((sum, body) => sum + body.byteLength, 0));
  assert.equal(context.rowRun!.transferredBytes(), BigInt(context.rowRun!.receivedBytes()));
  assert.equal(actualBodies.length, 2);
  assert.equal(result.rows[0].number, '7');
  assert.equal(result.rows[0].comments, '2147483647');
  assert.deepEqual(result.rows[0].labels, labels);
  assert.deepEqual(context.rowRun!.counts(), {charges: 2, observations: 1});
  assert.equal(context.rowRun!.finish(), 1);
  assert.equal(context.fixture.seen().length, 2);
});

test('the accounted GitHub RowRun charges raw page padding without retaining it', async t => {
  const charges: bigint[] = [];
  const holdings: bigint[] = [];
  for (const padding of [0, 257]) {
    const state = world();
    const normal = graphqlRoute(() => ({...state, answer: undefined}));
    const bodies: number[] = [];
    state.answer = async variables => {
      const reply = await normal.handle({body: JSON.stringify({query: 'query ActqlIssues(', variables})});
      const body = JSON.stringify(reply.body) + ' '.repeat(padding);
      bodies.push(Buffer.byteLength(body));
      return {...reply, body};
    };
    const context = await setup(t, state, {accounted: true});
    const acquisition = context.rowRun;
    assert(acquisition);
    const result = await context.read();
    assert.deepEqual(result.rows, [1, 2, 3, 4, 5].map(row));
    assert.equal(bodies.length, 3);
    assert.equal(issueReads(context.fixture).length, 3);
    assert.deepEqual(acquisition.counts(), {charges: 3, observations: 0});
    assert.equal(acquisition.transferredBytes(), BigInt(bodies.reduce((sum, size) => sum + size, 0)));
    assert.equal(acquisition.finish(), 5);
    const held = acquisition.heldBytes();
    assert.ok(held > 0n);
    charges.push(acquisition.transferredBytes());
    holdings.push(held);
  }
  assert.equal(charges[1]! - charges[0]!, 3n * 257n);
  assert.equal(holdings[1], holdings[0]);
});

test('a lost nested reply remains the original unknown use and no complete row or resend is produced', async t => {
  const state = world();
  state.repositories.get('R_A')!.issues = [{number: 7,
    labels: Array.from({length: 101}, (_, index) => `label-${index}`)}];
  const context = await setup(t, state, {faults: [{kind: 'lose-reply',
    method: 'POST', pathname: '/graphql', bodyIncludes: 'query ActqlIssueLabels('}]});
  let published = 0;
  const failure = await stopOf(context.read({consumePage: () => { published++; }}));
  assert.equal(failure.stopped, true);
  assert.deepEqual(failure.acceptedPages, []);
  assert.equal(published, 0);
  assert.equal(context.fixture.seen().length, 2);
  const records = context.journal.recover();
  assert.equal(records.length, 2);
  assert.equal(records[1].useId, 'read-0-1');
  assert.equal(records[1].outcome, 'unknown');
});

test('current authorization after awaited child consumption still fences the next physical field request', async t => {
  const state = world();
  state.repositories.get('R_A')!.issues = [{number: 7,
    assignees: Array.from({length: 101}, (_, index) => `user-${index}`),
    labels: Array.from({length: 101}, (_, index) => `label-${index}`)}];
  let current = true;
  const checks: number[] = [];
  const context = await setup(t, state, {beforeAuthorize: index => {
    checks.push(index);
    if (!current) throw Object.assign(new Error('ExecutionAuthorizationDenied'),
      {code: 'ExecutionAuthorizationDenied'});
  }});
  const originals: unknown[] = [];
  let published = 0;
  const failure = await stopOf(context.read({
    chargePage: body => { const charge = Object.freeze({body}); originals.push(charge); return charge; },
    consumeObservation: async charge => {
      assert.equal(originals.includes(charge), true);
      if (charge === originals[1]) { await Promise.resolve(); current = false; }
    },
    consumePage: () => { published++; },
  }));
  assert.equal(failure.code, 'ExecutionAuthorizationDenied');
  assert.deepEqual(checks, [0, 1, 2]);
  assert.equal(context.fixture.seen().length, 2);
  assert.equal(published, 0);
});


test('changing a borrowed copy during awaited accounting or consumption leaves the original rows intact', async t => {
  for (const phase of ['charge', 'observation', 'page']) {
    const state = world();
    const labels = Array.from({length: 101}, (_, index) => `label-${index}`);
    state.repositories.get('R_A')!.issues = [{number: 7, labels}];
    const context = await setup(t, state);
    let original: Response | undefined, copy: Buffer | undefined;
    let charged = 0, observed = 0, published = 0, mutated = false;
    const corrupt = async () => {
      await Promise.resolve();
      assert.ok(original && copy, phase);
      copy.fill(0);
      mutated = true;
      assert.notDeepEqual(copy, original.body, phase);
    };
    const result = await context.read({
      callResource: async (request: Request) => {
        const response = await callHttpsCredentialResource(request);
        if (original === undefined) { original = response; copy = response.body; }
        return response;
      },
      chargePage: async body => {
        if (++charged === 1 && phase === 'charge') await corrupt();
        return Object.freeze({body});
      },
      consumeObservation: async () => { observed++; if (phase === 'observation') await corrupt(); },
      consumePage: async () => { published++; if (phase === 'page') await corrupt(); },
    });
    assert.equal(mutated, true, phase);
    assert.deepEqual(result.rows, [{...row(7), labels}], phase);
    assert.deepEqual([charged, observed, published, context.fixture.seen().length], [2, 1, 1, 2], phase);
    withHttpsCredentialRunResponseOriginal(original!, context.credential.control, context.journal, facts => {
      assert.equal(facts.response, original, phase);
      assert.equal(facts.isolatedBody, true, phase);
    });
    assert.ok(context.journal.recover().every(record => record.outcome === 'succeeded'), phase);
  }
});

test('changing an accepted page copy before the next authorization cannot change the retained original', async t => {
  let original: Response | undefined, copy: Buffer | undefined;
  const context = await setup(t, world(), {beforeAuthorize: index => {
    if (index === 1) {
      assert.ok(original && copy);
      copy[0] ^= 1;
      assert.notDeepEqual(copy, original.body);
    }
  }});
  let charged = 0;
  const delivered: number[] = [];
  const result = await context.read({
    callResource: async (request: Request) => {
      const response = await callHttpsCredentialResource(request);
      if (original === undefined) { original = response; copy = response.body; }
      return response;
    },
    chargePage: () => { charged++; },
    consumeObservation: () => {},
    consumePage: rows => { delivered.push(rows.length); },
  });
  assert.deepEqual(result.rows, [1, 2, 3, 4, 5].map(row));
  assert.deepEqual(delivered, [2, 2, 1]);
  assert.equal(context.fixture.seen().length, 3);
  assert.equal(charged, 3);
  withHttpsCredentialRunResponseOriginal(original!, context.credential.control, context.journal,
    facts => assert.equal(facts.isolatedBody, true));
});

test('an exchange that lends the physical original body is refused before charge or disclosure', async t => {
  for (const changed of [false, true]) {
    const context = await setup(t, world());
    let charged = 0, delivered = 0;
    const failure = await stopOf(context.read({
      callResource: async (request: Request) => {
        assert.equal(request.isolateRunResponseBody, true);
        const response = await callHttpsCredentialResource({...request, isolateRunResponseBody: false});
        if (changed) response.body[0] ^= 1;
        return response;
      },
      chargePage: () => { charged++; },
      consumePage: () => { delivered++; },
    }));
    assert.equal(failure.code, changed ? 'RemoteCredentialRunResponseChanged' : 'GitHubResponseOriginalChanged');
    assert.deepEqual(failure.acceptedPages, []);
    assert.equal(context.fixture.seen().length, 1);
    assert.equal(charged, 0);
    assert.equal(delivered, 0);
  }
});

test('copied and another read original responses cannot substitute for this request use before charge', async t => {
  for (const kind of ['copy', 'foreign-read']) {
    const context = await setup(t, world());
    let previous: Response;
    if (kind === 'foreign-read') {
      await context.read({callResource: async (request: Request) => {
        const response = await callHttpsCredentialResource(request);
        previous ??= response; return response;
      }});
    }
    const sends = context.fixture.seen().length;
    let charged = 0;
    const failure = await stopOf(context.read({
      callResource: async (request: Request) => {
        const response = await callHttpsCredentialResource(request);
        return kind === 'copy' ? Object.freeze({...response}) : previous;
      },
      chargePage: () => { charged++; },
    }));
    assert.equal(failure.code, kind === 'copy' ?
      'RemoteCredentialRunResponseOriginalUnavailable' : 'GitHubResponseOriginalChanged', kind);
    assert.equal(charged, 0, kind);
    assert.equal(context.fixture.seen().length, sends + 1, kind);
    assert.deepEqual(failure.acceptedPages, [], kind);
  }
});

test('a physical original for different request text of the same length is refused before charge', async t => {
  const context = await setup(t, world());
  let charged = 0;
  const failure = await stopOf(context.read({
    callResource: (request: Request) => {
      const operations = new Map(request.operations as ReadonlyMap<string, {body: string}>);
      const name = 'github:graphql:read';
      const operation = operations.get(name)!;
      const body = operation.body.replace('"first":100', '"first":101');
      assert.notEqual(body, operation.body);
      assert.equal(Buffer.byteLength(body), Buffer.byteLength(operation.body));
      operations.set(name, {...operation, body});
      return callHttpsCredentialResource({...request, operations});
    },
    chargePage: () => { charged++; },
  }));
  assert.equal(failure.code, 'GitHubResponseOriginalChanged');
  assert.equal(charged, 0);
  assert.deepEqual(failure.acceptedPages, []);
  assert.equal(context.fixture.seen().length, 1);
});

for (const boundary of ['transport', 'accounting']) {
  test(`queued mutation of an exchange body copy never reaches row disclosure: ${boundary}`, async t => {
    const state = world();
    state.repositories.get('R_A')!.issues = [{number: 7, title: 'original'}];
    const context = await setup(t, state);
    let original: Response, copy: Buffer, offset: number;
    const disclosed: unknown[] = [];
    const mutate = () => Buffer.from('modified').copy(copy, offset);
    const result = await context.read({
      callResource: (request: Request) => ({then(resolve: (response: Response) => unknown, reject: (error: unknown) => unknown) {
        callHttpsCredentialResource(request).then(response => {
          original = response;
          copy = response.body;
          const at = copy.indexOf(Buffer.from('"title":"original"'));
          assert(at >= 0);
          offset = at + Buffer.byteLength('"title":"');
          resolve(response);
          if (boundary === 'transport') queueMicrotask(mutate);
        }).catch(reject);
      }}),
      ...(boundary !== 'accounting' ? {} : {chargePage: () => ({then(resolve: (value: undefined) => unknown) {
        resolve(undefined);
        queueMicrotask(mutate);
      }})}),
      consumePage: rows => { disclosed.push(...rows); },
    });
    assert.equal(copy!.subarray(offset!, offset! + 8).toString(), 'modified');
    assert.equal(original!.body.subarray(offset!, offset! + 8).toString(), 'original');
    assert.deepEqual(result.rows, [{...row(7), title: 'original'}]);
    assert.deepEqual(disclosed, result.rows);
    assert.equal(context.fixture.seen().length, 1);
    assert.equal(context.journal.recover()[0].outcome, 'succeeded');
  });
}

test('actual RowRun refuses copied foreign reused and observed-only tickets without releasing a row prefix', async t => {
  const first = await accountedIssueRows(() => true);
  const foreign = await accountedIssueRows(() => true);
  t.after(() => { first.close(); foreign.close(); });
  const body = Buffer.from('[]');
  const ticket = first.charge(body);
  assert.throws(() => foreign.page([], 1, {charge: ticket}));
  assert.throws(() => first.page([], 1, {charge: {...ticket as object}}));
  // Each refusal aborts only its original attempt; fresh attempts cover reuse.
  const observed = await accountedIssueRows(() => true);
  t.after(() => observed.close());
  const observation = observed.charge(body);
  observed.observe(observation);
  assert.throws(() => observed.page([], 1, {charge: observation}));
});


test('cancellation after an actual response retains the original pending or consumed ticket without another send', async t => {
  for (const phase of ['charge', 'observation']) {
    const state = world();
    state.repositories.get('R_A')!.issues = [{number: 7,
      labels: Array.from({length: 101}, (_, index) => `label-${index}`)}];
    const context = await setup(t, state, {accounted: true});
    const controller = new AbortController();
    const stop = Object.assign(new Error('OriginalReadStopped'), {code: 'OriginalReadStopped'});
    let response: Response;
    let published = 0;
    const failure = await stopOf(context.read({signal: controller.signal,
      callResource: async (request: Request) => {
        response = await callHttpsCredentialResource(request); return response;
      },
      chargePage: async body => {
        const ticket = context.rowRun!.charge(body);
        if (phase === 'charge') { await Promise.resolve(); controller.abort(stop); }
        return ticket;
      },
      consumeObservation: async ticket => {
        context.rowRun!.observe(ticket);
        if (phase === 'observation') { await Promise.resolve(); controller.abort(stop); }
      },
      consumePage: () => { published++; },
    }));
    assert.equal(failure.code, stop.code, phase);
    assert.equal(failure.cause, stop, phase);
    assert.deepEqual(failure.acceptedPages, [], phase);
    assert.equal(published, 0, phase);
    assert.equal(context.fixture.seen().length, 1, phase);
    assert.equal(context.journal.recover()[0].outcome, 'succeeded', phase);
    assert.deepEqual(context.rowRun!.counts(), {charges: 1,
      observations: phase === 'observation' ? 1 : 0}, phase);
    assert.equal(context.rowRun!.transferredBytes(), BigInt(response!.body.byteLength), phase);
    withHttpsCredentialRunResponseOriginal(response!, context.credential.control,
      context.journal, facts => { assert.equal(facts.response, response); });
  }
});


test('original filter capture refuses non-array labels before I/O and keeps the admitted array snapshot', async t => {
  const context = await setup(t, world());
  for (const labels of ['x', new Set(['x']), {0: 'x', length: 1}, [7]]) {
    await assert.rejects(context.read({filters: {state: 'all', labels: labels as unknown as readonly string[]}}),
      {code: 'InvalidGitHubReadFilters'});
  }
  assert.equal(context.fixture.seen().length, 0);
  assert.deepEqual(context.journal.recover(), []);
  const labels = [' a ', 'β', ' a '];
  const filters = {state: 'all', labels};
  let captured = false;
  const result = await context.read({filters,
    chargePage: () => {
      if (!captured) { labels.push('changed'); filters.state = 'draft'; captured = true; }
    },
  });
  assert.equal(result.complete, true);
  const requests = issueReads(context.fixture);
  assert.equal(requests.length, 3);
  for (const request of requests) {
    assert.deepEqual(request.variables.labels, [' a ', 'β', ' a ']);
    assert.equal(request.variables.states, null);
  }
});

test('native label snapshot ignores an own slice payload supplier', async t => {
  const context = await setup(t, world());
  const labels = [' original ', 'β', ' original '];
  let sliceCalls = 0;
  labels.slice = () => { sliceCalls += 1; return ['replacement']; };
  const result = await context.read({filters: {state: 'all', labels}});
  assert.equal(result.complete, true);
  assert.equal(sliceCalls, 0);
  const requests = issueReads(context.fixture);
  assert.equal(requests.length, 3);
  for (const request of requests) {
    assert.deepEqual(request.variables.labels, [' original ', 'β', ' original ']);
  }
});

test('native label snapshot cannot hide an invalid member with an own some method', async t => {
  const context = await setup(t, world());
  const labels = ['original', 7];
  let someCalls = 0;
  labels.some = () => { someCalls += 1; return false; };
  await assert.rejects(context.read({filters: {state: 'all', labels: labels as unknown as readonly string[]}}),
    {code: 'InvalidGitHubReadFilters'});
  assert.equal(someCalls, 0);
  assert.equal(context.fixture.seen().length, 0);
  assert.deepEqual(context.journal.recover(), []);
});

test('native label snapshot validates the single captured value of a changing index getter', async t => {
  const context = await setup(t, world());
  const labels: string[] = [];
  let indexReads = 0;
  Object.defineProperty(labels, '0', {get() {
    indexReads += 1;
    return indexReads === 1 ? 'original' : 'replacement';
  }});
  const result = await context.read({filters: {state: 'all', labels}});
  assert.equal(result.complete, true);
  assert.equal(indexReads, 1);
  const requests = issueReads(context.fixture);
  assert.equal(requests.length, 3);
  for (const request of requests) assert.deepEqual(request.variables.labels, ['original']);
});
