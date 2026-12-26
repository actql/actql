import assert from 'node:assert/strict';
import test from 'node:test';
import './github-repository-validation.test.mjs';
import {cleanUpGitHubSourceFixture, githubSourceFixtureClose} from './github-standard-host-cleanup.fixture.mjs';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

test('GitHub Source fixture retries the same pending Host close after transport closure', async () => {
  for (const failure of [new Error('OriginalHostCleanupPending'), undefined]) {
    let serverCloses = 0, hostCloses = 0;
    const server = {closeAllConnections() {}, close(done: (error?: Error) => void) {serverCloses++; done();}};
    const host = {async close() {if (++hostCloses === 1) throw failure;}};
    const close = githubSourceFixtureClose(server, host);
    let threw = false;
    try {await close();} catch (error) {threw = true; assert.strictEqual(error, failure);}
    assert.equal(threw, true);
    assert.equal(serverCloses, 1); assert.equal(hostCloses, 1);
    await close();
    assert.equal(serverCloses, 1, 'an already closed transport is not a Host cleanup ACK');
    assert.equal(hostCloses, 2, 'the same original Host close still owns its retry');
    await close();
    assert.equal(serverCloses, 1); assert.equal(hostCloses, 2);
  }
});

test('GitHub Source fixture attempts every original closer and preserves failed cleanup evidence', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-github-source-cleanup-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const evidence = join(root, 'original.txt');
  await writeFile(evidence, 'original cleanup evidence');
  const events: string[] = [], first = new Error('OriginalClientCleanupPending');
  const closers = [async () => {events.push('older');},
    async () => {events.push('middle'); throw undefined;},
    async () => {events.push('newer'); throw first;}];
  await assert.rejects(cleanUpGitHubSourceFixture(closers, root), failure => {
    assert(failure instanceof AggregateError);
    assert.deepEqual(failure.errors, [first, undefined]);
    assert.equal(failure.cause, first);
    return true;
  });
  assert.deepEqual(events, ['newer', 'middle', 'older']);
  assert.equal(await readFile(evidence, 'utf8'), 'original cleanup evidence');
});

test('GitHub Source fixture shares its pending original close instead of returning an early ACK', async () => {
  let hostCloses = 0, finish: () => void;
  const host = {close() {hostCloses++; return new Promise<void>(resolve => {finish = resolve;});}};
  const server = {closeAllConnections() {}, close(done: (error?: Error) => void) {done();}};
  const close = githubSourceFixtureClose(server, host);
  const first = close(), second = close();
  assert.strictEqual(second, first);
  let settled = false;
  second.then(() => {settled = true;});
  for (let index = 0; index < 4; index++) await Promise.resolve();
  assert.equal(hostCloses, 1); assert.equal(settled, false);
  finish!();
  await first;
  assert.equal(settled, true);
});
