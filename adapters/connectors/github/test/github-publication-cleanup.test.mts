import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import fs, {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {tmpdir, userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {openHttpsExchangeFixture} from '../../../site-node/https-exchange-fixture.mjs';
import {canonicalJson} from '../../../../scripts/fixtures/configuration-wire.mjs';
import {publishInstalledEffectProfile} from '../../../host-node/installed-effect.mjs';
import {publishHttpSourceDeclaration} from '../../../host-node/installed-source-publication.mjs';
import {readBoundedConfigurationText} from '../../../host-node/source-profile-json.mjs';
import {INSTALLED_GITHUB_SITE_VERSION, INSTALLED_GITHUB_SOURCE_VERSION,
  githubRegistration, type GitHubEffectPublication, type GitHubPublication} from './github-publication.fixture.mjs';
import {graphqlRoute} from './github-graphql.fixture.mjs';
import type {TestContext} from 'node:test';

type Options = Parameters<typeof publishHttpSourceDeclaration>[1];
type Failure = Readonly<{
  code: string; primaryFailure: Readonly<{code: string}>; cleanupPending?: boolean;
  cleanupHandle?: Readonly<{status(): Readonly<{owners: readonly string[]; pending: boolean}>; retry(): Promise<unknown>}>;
}>;
const runtimeUrl = new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url);
const moon = await import(runtimeUrl.href) as Options['moon'];
const providerMoon = await import(new URL('../../../../_build/js/release/build/connectors/github/host_node/host_node.js', import.meta.url).href) as Options['providerMoon'];

async function setup(t: TestContext, outcome: 'allow' | 'deny') {
  const world = {repositories: new Map([['R_original', {databaseId: 1296269,
    nameWithOwner: 'octocat/hello', issues: []}]]),
  names: new Map([['octocat/hello', 'R_original']])};
  const api = await openHttpsExchangeFixture(t, {routes: [graphqlRoute(() => world)]});
  const root = await mkdtemp(join(tmpdir(), 'actql-github-publication-cleanup-'));
  const {privateKey} = generateKeyPairSync('ed25519');
  const key = join(root, 'credential.key');
  await writeFile(key, privateKey.export({type: 'pkcs8', format: 'pem'}), {mode: 0o600});
  const sitePath = join(root, 'site.json');
  await writeFile(sitePath, JSON.stringify({version: INSTALLED_GITHUB_SITE_VERSION,
    apiOrigin: api.origin, owner: 'octocat', repo: 'hello', namespaceId: 'namespace-a',
    environment: 'test', siteKey: 'github-site', siteGeneration: 1,
    credentialAuthorityId: 'host-credential-authority', credentialKeyId: 'host-credential-key',
    credentialPrivateKeyPath: key, journalRoot: join(root, 'credential-journal'),
    tokenEnvironment: 'ACTQL_TEST_GITHUB_TOKEN', caPath: api.caPath}));
  const profile = {version: INSTALLED_GITHUB_SOURCE_VERSION, siteProfilePath: sitePath,
    publicationPath: join(root, 'publication.json'), connectorId: 'github-original',
    accountConfigurationWire: canonicalJson({version: 'actql-execution-account-config/0.1',
      account_id: 'github-source-account', entries: [{entry_id: 'read-own-repository', outcome,
        exclusions: [], principal: {all: true},
        connection: {any_of: [`github:${new URL(api.origin).host}/octocat/hello`]},
        resource: {any_of: ['issues']}, operation: {any_of: ['read']}}]})};
  return {root, profile, api, publish: async () => (await publishHttpSourceDeclaration(profile,
    {root: join(root, 'state'), principalId: userInfo().username, moon, providerMoon,
      runtimeBundleCid: `sha256:${'a'.repeat(64)}`, installation: githubRegistration,
      resolveSecret: async () => 'test-only-token'})).publication as GitHubPublication};
}

// Inject before the real close, preserving the exact original DatabaseSync
// object and every product journal operation. Retry must close that same DB.
function failOriginalClose(t: TestContext, times: number) {
  const close = DatabaseSync.prototype.close;
  const cause = Object.assign(new Error('FixtureSqliteClosePending'), {code: 'FixtureSqliteClosePending'});
  let original: DatabaseSync | undefined, calls = 0, physicalClosed = false;
  DatabaseSync.prototype.close = function(this: DatabaseSync, ...args: Parameters<typeof close>) {
    original ??= this;
    assert.equal(this, original);
    calls++;
    if (calls <= times) throw cause;
    const result = Reflect.apply(close, this, args);
    physicalClosed = true;
    return result;
  };
  t.after(() => {
    DatabaseSync.prototype.close = close;
    // On the original regression's red path the public retry handle is lost.
    // The fixture still owns this exact injected physical DB for final close.
    // Keep all files, including failed metadata, rather than resetting a DB.
    if (original !== undefined && !physicalClosed) Reflect.apply(close, original, []);
  });
  return {cause, calls: () => calls, physicalClosed: () => physicalClosed};
}

test('GitHub publication retains its original journal after successful publication close fails', async t => {
  const fixture = await setup(t, 'allow');
  const close = failOriginalClose(t, 2);
  const failure = await fixture.publish().then(() => assert.fail('close must not be acknowledged'), (error: unknown) => error as Failure);
  assert.equal(failure.code, 'InstalledHostInitializationFailed');
  assert.equal(failure.primaryFailure, close.cause);
  assert.equal(failure.cleanupPending, true);
  assert.deepEqual(failure.cleanupHandle!.status().owners, ['source-profile']);
  assert.equal(close.physicalClosed(), false);
  const saved = await readFile(fixture.profile.publicationPath);
  assert.equal(JSON.parse(saved.toString('utf8')).repository.node_id, 'R_original');
  assert.equal(fixture.api.seen().length, 1);
  await failure.cleanupHandle!.retry();
  assert.equal(close.physicalClosed(), true);
  assert.equal(failure.cleanupHandle!.status().pending, false);
  assert.equal(fixture.api.seen().length, 1, 'cleanup never repeats repository discovery');
  assert.deepEqual(await readFile(fixture.profile.publicationPath), saved);
  const count = close.calls();
  await failure.cleanupHandle!.retry();
  assert.equal(close.calls(), count, 'the confirmed physical close is not repeated');
});

test('GitHub publication keeps authorization refusal primary while original cleanup is pending', async t => {
  const fixture = await setup(t, 'deny');
  const close = failOriginalClose(t, 2);
  const failure = await fixture.publish().then(() => assert.fail('denied read must fail'), (error: unknown) => error as Failure);
  assert.equal(failure.code, 'InstalledHostInitializationFailed');
  assert.equal(failure.primaryFailure.code, 'ExecutionAuthorizationDenied');
  assert.equal(failure.cleanupPending, true);
  assert.equal(fixture.api.seen().length, 0);
  await failure.cleanupHandle!.retry();
  assert.equal(failure.cleanupHandle!.status().pending, false);
  assert.equal(close.physicalClosed(), true);
  assert.equal(fixture.api.seen().length, 0, 'cleanup never retries the denied operation');
});

test('GitHub publication still returns its durable original after confirmed close', async t => {
  const fixture = await setup(t, 'allow');
  const close = failOriginalClose(t, 0);
  const publication = await fixture.publish();
  assert.equal(publication.repository.node_id, 'R_original');
  assert.deepEqual(JSON.parse(await readFile(fixture.profile.publicationPath, 'utf8')), publication);
  assert.equal(close.physicalClosed(), true);
  assert.equal(close.calls(), 1);
  assert.equal(fixture.api.seen().length, 1);
});

test('GitHub Effect publishes the Mapping from its durable repository Catalog', async t => {
  const fixture = await setup(t, 'allow');
  t.after(() => rm(fixture.root, {recursive: true, force: true}));
  const profilePath = join(fixture.root, 'effect.json');
  await writeFile(profilePath, JSON.stringify({
    ...fixture.profile, version: 'actql-installed-github-effect/0.1',
    writes: [{resource: 'issue_comments', sources: [
      {target: 'subject_id', field: 'node_id', null_behavior: 'reject'},
      {target: 'body', field: 'comment', null_behavior: 'reject'},
    ]}],
  }));
  const baseEnvironmentWire = await readFile(new URL('../../../../spec/local-check-environment.json',
    import.meta.url), 'utf8');
  const {mappings, ...published} = await publishInstalledEffectProfile(profilePath, {
    root: join(fixture.root, 'state'), principalId: userInfo().username,
    moon: moon as Parameters<typeof publishInstalledEffectProfile>[1]['moon'], runtimeUrl,
    baseEnvironmentWire, resolveSecret: async () => 'test-only-token',
  }) as GitHubEffectPublication;
  assert.deepEqual(published, JSON.parse(await readFile(fixture.profile.publicationPath, 'utf8')));
  assert.equal(published.repository.node_id, 'R_original');
  assert.match(published.catalogCid, /^sha256:[0-9a-f]{64}$/u);
  assert.equal(mappings.length, 1);
  assert.equal(mappings[0]!.resource, 'issue_comments');
  assert.equal(mappings[0]!.kind, 'create');
  assert.equal(mappings[0]!.target, 'connector://github-original/issue_comments');
  assert.match(mappings[0]!.mappingRef, /^mapping:github-original\/issue_comments\/create-[0-9a-f]{16}\.v1$/u);
  assert.match(mappings[0]!.mappingCid, /^sha256:[0-9a-f]{64}$/u);
  assert.equal(fixture.api.seen().length, 1);
});

test('GitHub publication leaves an ordinary authorization refusal unchanged after confirmed close', async t => {
  const fixture = await setup(t, 'deny');
  const close = failOriginalClose(t, 0);
  const failure = await fixture.publish().then(() => assert.fail('denied read must fail'), (error: unknown) => error as Failure);
  assert.equal(failure.code, 'ExecutionAuthorizationDenied');
  assert.equal(failure.cleanupHandle, undefined);
  assert.equal(close.physicalClosed(), true);
  assert.equal(close.calls(), 1);
  assert.equal(fixture.api.seen().length, 0);
});

test('GitHub publication read retains the original FD when malformed JSON and close both fail', async t => {
  const root = await mkdtemp(join(tmpdir(), 'actql-github-publication-read-cleanup-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const path = join(root, 'publication.json');
  const read = async () => JSON.parse(await readBoundedConfigurationText(path, {maxBytes: 1024 * 1024}));
  const closeCause = new Error('original publication FD close failed');
  const open = fs.open;
  let handle: Awaited<ReturnType<typeof open>> | undefined;
  let opens = 0, reads = 0, closes = 0, closeAllowed = true;
  fs.open = async (selected, ...args) => {
    const original = await open(selected, ...args);
    if (selected !== path) return original;
    handle = original;
    opens++;
    return {
      async read(...args: [Buffer, number, number, number | null]) {
        reads++;
        return original.read(...args);
      },
      async close() {
        closes++;
        if (!closeAllowed) throw closeCause;
        await original.close();
      },
    } as typeof original;
  };
  syncBuiltinESMExports();
  try {
    await writeFile(path, '{"incomplete":');
    await assert.rejects(read(), SyntaxError);
    assert.equal(opens, 1);
    assert.equal(closes, 1);

    closeAllowed = false;
    const failure = await read().then(
      () => assert.fail('unclosed original must not be acknowledged'),
      (error: unknown) => error as Error & {code: string; cleanupPending: boolean;
        cleanupHandle: {primaryFailure: unknown; retry(): Promise<{pending: boolean}>}},
    );
    assert.equal(failure, closeCause);
    assert.equal(failure.cleanupHandle.primaryFailure, closeCause);
    assert.equal(failure.cleanupPending, true);
    assert.equal(opens, 2);
    assert.equal(closes, 2);
    await handle!.stat();
    closeAllowed = true;
    const readsBeforeRetry = reads;
    assert.equal((await failure.cleanupHandle.retry()).pending, false);
    assert.equal(opens, 2);
    assert.equal(closes, 3);
    assert.equal(reads, readsBeforeRetry);
    await assert.rejects(handle!.stat(), {code: 'EBADF'});
  } finally {
    fs.open = open;
    syncBuiltinESMExports();
    await handle?.close();
  }
});
