// Milestone is the provider's title observation, never its numeric or node ID.
import assert from 'node:assert/strict';
import test from 'node:test';
type Runtime = Parameters<typeof import('../site/github-issue-graphql-read.mjs').prepareGitHubSourceReadSequence>[0]['moon'];
const moon = await import(new URL('../../../../_build/js/release/build/connectors/github/host_node/host_node.js',
  import.meta.url).href) as Runtime;

const issue = (milestone?: unknown) => ({number: 1, id: 'I_1',
  title: 'issue', state: 'OPEN', stateReason: null,
  assignees: {totalCount: 0, pageInfo: {hasNextPage: false, endCursor: null}, nodes: []},
  labels: {totalCount: 0, pageInfo: {hasNextPage: false, endCursor: null}, nodes: []},
  url: 'https://github.com/octo/repo/issues/1', body: '', author: {login: 'octo'},
  comments: {totalCount: 0}, milestone,
  createdAt: '2026-10-01T00:00:00Z', updatedAt: '2026-10-02T00:00:00Z',
  closedAt: null});
async function project(value: ReturnType<typeof issue>) {
  const prepared = moon.githubPrepareRead('issues', 'R_A', 17, 'octo/repo', 'all', [],
    false, '', 2, 100, 10, 100000, 10000, 32, 16384, 1, false);
  if (prepared.kind === 'refused') assert.fail(prepared.code);
  const decoder = prepared.read;
  const rows: {milestone: unknown; node_id: string}[] = [];
  let request = '';
  try {
    const output = await moon.githubRunRead(decoder, {
      current() {},
      observe() { assert.fail('No child connection in this fixture'); },
      consume(wire) { rows.push(...JSON.parse(wire)); },
      async send(_ordinal, _operation, method, path, body) {
        assert.equal(method, 'POST');
        assert.equal(path, '/graphql');
        request = Buffer.from(body).toString('utf8');
        return {accepted: true, statusCode: 200, headers: [], useCid: 'original-use',
          body: Buffer.from(JSON.stringify({data: {node: {__typename: 'Repository', id: 'R_A',
            databaseId: 17, nameWithOwner: 'octo/repo', issues: {
              pageInfo: {hasNextPage: false, endCursor: null}, nodes: [value]}}}}))} as
          Awaited<ReturnType<Parameters<Runtime['githubRunRead']>[1]['send']>>;
      },
    });
    return {rows, output, request};
  } finally {
    moon.githubRetireRead(decoder);
  }
}

test('GraphQL milestone preserves title separately from every provider ID', async () => {
  for (const title of ['2', '*', 'none', 'null', '', '  release β / 日本語  ']) {
    const result = await project(issue({title, number: 71, databaseId: 805, id: 'M_X'}));
    assert.equal(result.output.kind, 'complete');
    assert.equal(result.rows[0].milestone, title);
    assert.equal(result.rows[0].node_id, 'I_1');
  }
});

test('GraphQL milestone absence is NULL and malformed requested objects refuse', async () => {
  assert.equal((await project(issue(null))).rows[0].milestone, null);
  const missing = issue(null);
  delete (missing as {milestone?: unknown}).milestone;
  const malformed = [
    {value: issue({}), reason: 'MissingRequiredField', field: 'milestone.title'},
    {value: issue({number: 2}), reason: 'MissingRequiredField', field: 'milestone.title'},
    {value: issue({title: null}), reason: 'NullRequiredField', field: 'milestone.title'},
    {value: issue({title: 2}), reason: 'InvalidField', field: 'milestone.title'},
    ...['*', [], false].map(value => ({value: issue(value), reason: 'InvalidField', field: 'milestone'})),
    {value: missing, reason: 'MissingRequiredField', field: 'milestone'},
  ];
  for (const {value, reason, field} of malformed) {
    const {output, rows} = await project(value);
    assert.equal(output.kind, 'stopped', JSON.stringify(value));
    assert.equal(output.code, 'GitHubGraphQLRefused');
    assert.equal(output.hasCause, false);
    assert.deepEqual(JSON.parse(output.detailsWire), {
      refusal: {kind: 'Row', row: {issue: reason, field}},
    });
    assert.deepEqual(output.acceptedPages, []);
    assert.deepEqual(output.unfetched, {after: undefined, page: 1});
    assert.deepEqual(rows, []);
  }
});

test('the fixed read requests title without sending a milestone selector', async () => {
  const {request} = await project(issue(null));
  const body = JSON.parse(request);
  assert.match(body.query, /milestone \{ title \}/u);
  assert.doesNotMatch(body.query, /\$milestone|milestone\s*:/u);
  assert.equal(Object.hasOwn(body.variables, 'milestone'), false);
});
