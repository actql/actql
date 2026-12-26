import assert from 'node:assert/strict';
import {request} from 'node:https';
import test from 'node:test';
import {type Exchange, linkHeader, openHttpsExchangeFixture, pagedListing} from './https-exchange-fixture.mjs';

test('the fixture redacts both kintone credential headers from routes and retained observations',
  async t => {
    const fixture = await openHttpsExchangeFixture(t, {routes: [{
      pathname: '/credential-header', handle: exchange => ({body: {
        authorized: exchange.authorized, headers: exchange.headers,
      }}),
    }]});
    for (const name of ['x-cybozu-api-token', 'x-cybozu-authorization']) {
      const body = await new Promise<{authorized: boolean; headers: Record<string, unknown>}>((resolve, reject) => {
        const call = request(`${fixture.origin}/credential-header`, {
          ca: fixture.ca, headers: {[name]: 'private-test-credential'},
          agent: false,
        }, response => {
          const chunks: Buffer[] = [];
          response.on('data', chunk => chunks.push(chunk));
          response.once('end', () => resolve(JSON.parse(Buffer.concat(chunks) as unknown as string)));
        });
        call.once('error', reject);
        call.end();
      });
      assert.equal(body.authorized, true);
      assert.equal(body.headers[name], undefined);
      assert.equal(JSON.stringify(body).includes('private-test-credential'), false);
    }
    assert.equal(fixture.seen().length, 2);
    assert.equal(JSON.stringify(fixture.seen()).includes('private-test-credential'), false);
    for (const seen of fixture.seen()) {
      assert.equal(seen.headers['x-cybozu-api-token'], undefined);
      assert.equal(seen.headers['x-cybozu-authorization'], undefined);
    }
  });

test('the fixture holds an asynchronous reply until its explicit release', async t => {
  let entered!: () => void, release!: () => void;
  const reached = new Promise<void>(resolve => { entered = resolve; });
  const held = new Promise<void>(resolve => { release = resolve; });
  const fixture = await openHttpsExchangeFixture(t, {routes: [{
    pathname: '/held', async handle() {
      entered();
      await held;
      return {body: {released: true}};
    },
  }]});
  t.after(release);
  let answered = false;
  const reply = new Promise((resolve, reject) => {
    const call = request(`${fixture.origin}/held`, {ca: fixture.ca}, response => {
      answered = true;
      const chunks: Buffer[] = [];
      response.on('data', chunk => chunks.push(chunk));
      response.once('end', () => resolve(JSON.parse(Buffer.concat(chunks) as unknown as string)));
    });
    call.once('error', reject);
    call.end();
  });
  await reached;
  assert.equal(answered, false);
  release();
  assert.deepEqual(await reply, {released: true});
});

test('paged listings link pages and the last page carries no next relation',
  async t => {
    const items = Array.from({length: 5}, (_, index) => ({number: index + 1}));
    const fixture = await openHttpsExchangeFixture(t);
    const route = pagedListing({items, origin: fixture.origin,
      pathname: '/repos/o/r/issues', maxSize: 2, query: {state: 'open'}});
    const page = (number: number, size = 2) => route.handle({query: {state: 'open',
      per_page: String(size), page: String(number)}} as unknown as Exchange);
    assert.deepEqual(page(1).body, items.slice(0, 2));
    assert.equal(page(1).headers!.link!, linkHeader({
      next: `${fixture.origin}/repos/o/r/issues?state=open&per_page=2&page=2`,
      last: `${fixture.origin}/repos/o/r/issues?state=open&per_page=2&page=3`}));
    assert.match(page(2).headers!.link!, /rel="next".*rel="prev"/s);
    assert.deepEqual(page(3).body, items.slice(4));
    assert.doesNotMatch(page(3).headers!.link!, /rel="next"/);
    assert.deepEqual(page(1, 500).body, items.slice(0, 2),
      'page size is bounded by the listing, not the caller');
    assert.equal(route.handle({query: {state: 'closed'}} as unknown as Exchange).status, 404);
    assert.equal(route.handle({query: {state: 'open', page: '0'}} as unknown as Exchange).status, 422);
  });
