import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {lstat, mkdtemp, mkdir, opendir, readFile, readdir, rm, writeFile} from
  'node:fs/promises';
import {tmpdir, userInfo} from 'node:os';
import {dirname, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {admitHostRootFormat} from './host-root-format.mjs';
import {openStoreOwnerLease} from '../store-local/publication-store-ownership.mjs';
import {registerSqliteOpenRecorder, sqliteOpens} from './fixtures/sqlite-open-record.fixture.mjs';

test('public Source and Effect publication reuse an installation without opening a Run journal', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-connector-publication-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const observer = registerSqliteOpenRecorder();
  t.after(() => observer.deregister());
  const {createInstalledConnectorTable} = await import('./installed-connectors.mjs');
  const {publishInstalledSource} = await import('./installed-source.mjs');
  const {publishInstalledEffect} = await import('./installed-effect.mjs');
  const directory = join(parent, 'installation');
  const sourceProfilePath = join(parent, 'source.json');
  const effectProfilePath = join(parent, 'effect.json');
  const calls = [];
  function role(name) {
    return {
      profileVersion: `actql-installed-publication-${name}/0.1`,
      load: async () => ({
        check(profile) {return profile;},
        identityParts: () => assert.fail('publication must not load an execution identity'),
        load: () => assert.fail('publication must not open a Run'),
        publish(_profile, original) {
          assert.equal(original.root, directory);
          assert.equal(openStoreOwnerLease(join(directory, 'publication')).close(), true);
          calls.push(name);
          return name;
        },
      }),
    };
  }
  const source = role('source');
  const effect = role('effect');
  const connectorTable = createInstalledConnectorTable([{name: 'publication', source, effect}]);
  await writeFile(sourceProfilePath, JSON.stringify({version: source.profileVersion}));
  await writeFile(effectProfilePath, JSON.stringify({version: effect.profileVersion}));
  const before = sqliteOpens.length;
  assert.equal(await publishInstalledSource({directory, sourceProfilePath, connectorTable}), 'source');
  assert.equal(await publishInstalledEffect({directory, effectProfilePath, connectorTable}), 'effect');
  assert.equal(await publishInstalledSource({directory, sourceProfilePath, connectorTable}), 'source');
  assert.deepEqual(calls, ['source', 'effect', 'source']);
  assert.deepEqual(sqliteOpens.slice(before).filter(path =>
    /(?:^|\/)(?:client|client-requests|checkpoint-journal|effect-ledger|delivery-attempts)\.sqlite3$/u.test(path)), []);
  await assert.rejects(lstat(join(directory, 'state')), {code: 'ENOENT'});
  await assert.rejects(lstat(join(directory, 'account-initialization.json')), {code: 'ENOENT'});
  await assert.rejects(lstat(join(directory, 'checkpoints')), {code: 'ENOENT'});
  await assert.rejects(lstat(join(directory, 'host-format.json')), {code: 'ENOENT'});
});

async function captureRootFiles(root) {
  const files = (await readdir(root, {recursive: true})).sort();
  return Promise.all(['.', ...files].map(async path => {
    const file = join(root, path);
    const stat = await lstat(file, {bigint: true});
    return {path, device: stat.dev, inode: stat.ino, mode: stat.mode, mtime: stat.mtimeNs,
      contents: stat.isFile() ? await readFile(file) : undefined};
  }));
}

function seedJournal(root, name) {
  const database = new DatabaseSync(join(root, name));
  try {
    database.exec('CREATE TABLE original(value TEXT NOT NULL)');
    database.prepare('INSERT INTO original VALUES (?)').run(name);
  } finally {
    database.close();
  }
}

test('public Local and HTTPS Hosts refuse old roots before opening any SQLite file', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-retired-host-roots-'));
  t.after(() => rm(parent, {recursive: true, force: true}));
  const observer = registerSqliteOpenRecorder();
  t.after(() => observer.deregister());
  const {connectEmbeddedLocal, openInstalledRemoteHttpHost} = await import('./embedded-local.mjs');
  const openLocal = (directory, authorization) => connectEmbeddedLocal({mode: 'local', owner: 'local',
    installation: {directory, authorization}});
  const accountConfiguration = JSON.stringify({version: 'actql-execution-account-config/0.1',
    account_id: 'retired-root-test', entries: [{entry_id: 'allow', outcome: 'allow',
      principal: {all: true}, connection: {all: true}, resource: {all: true},
      operation: {all: true}, exclusions: []}]});
  let starts = 0;
  const opens = [
    openLocal,
    (directory, authorization = {accountConfiguration}) => openInstalledRemoteHttpHost({
      directory, authenticate: () => userInfo().username, authorization, beforeDispatch() {starts++;}}),
  ];
  const seedSeparateJournals = async root => {
    for (const path of ['requests/client-requests.sqlite3', 'checkpoints/journal/checkpoint-journal.sqlite3']) {
      await mkdir(dirname(join(root, path)), {recursive: true});
      seedJournal(root, path);
    }
  };
  const keys = generateKeyPairSync('ed25519');
  const signed = {accountConfiguration, hostKey: {
    keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'}),
  }, reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: userInfo().username,
    publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}]};
  const priorLayouts = [
    ['old Host marker without Account or Journal state', async root => {
      await writeFile(join(root, 'host-format.json'),
        '{"version":"actql-local-host-root/0.1","isolation":"execution-namespace"}');
    }],
    ['separate Request and Checkpoint journals', seedSeparateJournals],
    ['signed installation with an unsupported root marker', async root => {
      await seedSeparateJournals(root);
      await mkdir(join(root, 'publication'));
      seedJournal(root, 'publication/delivery-attempts.sqlite3');
      await writeFile(join(root, 'host-format.json'),
        '{"version":"unsupported","isolation":"execution-namespace"}');
    }, signed],
    ['publication-only root with a delivery index', async root => {
      await mkdir(join(root, 'publication'));
      seedJournal(root, 'publication/delivery-attempts.sqlite3');
    }],
    ...[5, 7, 10, 14].map(version => [`publication-only root with delivery index format ${version}`, async root => {
      const publication = join(root, 'publication');
      const inventories = join(publication, 'metadata-inventories');
      await mkdir(inventories, {recursive: true});
      const database = new DatabaseSync(join(publication, 'delivery-attempts.sqlite3'));
      try {
        database.exec('CREATE TABLE coverage (version INTEGER NOT NULL, entries INTEGER NOT NULL) STRICT');
        database.prepare('INSERT INTO coverage VALUES (?, 1)').run(version);
      } finally {
        database.close();
      }
      await writeFile(join(inventories, 'original.json'), JSON.stringify({format: version, original: true}));
    }]),
    ['combined root with the retired Checkpoint key directory', async root => {
      const client = await openLocal(root);
      await client.close();
      const keyDirectory = join(root, 'checkpoints', 'combined');
      await mkdir(keyDirectory, {recursive: true});
      await writeFile(join(keyDirectory, 'private-evidence.key'), Buffer.alloc(32, 7), {mode: 0o600});
    }],
  ];
  for (const [name, seed, authorization] of priorLayouts) {
    await t.test(name, async () => {
      const root = await mkdtemp(join(parent, 'installation-'));
      await seed(root);
      const original = await captureRootFiles(root);
      for (const connect of opens) {
        const before = sqliteOpens.length;
        await assert.rejects(async () => {
          const client = await connect(root, authorization);
          await client.close();
        }, error => (error.primaryFailure?.code ?? error.code) === 'LegacyHostRootFormat' &&
          error.cleanupPending !== true);
        assert.deepEqual(sqliteOpens.slice(before), []);
        assert.equal(starts, 0);
        assert.deepEqual(await captureRootFiles(root), original);
      }
    });
  }
});

test('new and current Host roots use one exact marker', async () => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-host-format-'));
  const root = join(parent, 'host');
  try {
    assert.equal(await admitHostRootFormat(root), 'new');
    assert.equal(await admitHostRootFormat(root), 'current');
    assert.deepEqual(await readdir(root), ['host-format.json']);
    assert.deepEqual(JSON.parse(await readFile(join(root,
      'host-format.json'), 'utf8')), {
      version: 'actql-local-host-root/0.1',
      isolation: 'execution-namespace',
    });
  } finally {
    await rm(parent, {recursive: true, force: true});
  }
});

test('unmarked prior state and unknown roots are refused without writes',
  async () => {
    const parent = await mkdtemp(join(tmpdir(), 'actql-host-format-'));
    try {
      for (const [name, code] of [
        ['requests', 'LegacyHostRootFormat'],
        ['unrecognized', 'UnknownHostRootFormat'],
      ]) {
        const root = join(parent, name);
        await mkdir(root);
        const entry = name === 'requests' ? 'requests' : 'other-file';
        const value = Buffer.from(`preserve-${name}`);
        await writeFile(join(root, entry), value);
        const before = await readdir(root);
        await assert.rejects(admitHostRootFormat(root), error =>
          error.code === code && error.root === root);
        assert.deepEqual(await readdir(root), before);
        assert.deepEqual(await readFile(join(root, entry)), value);
      }
    } finally {
      await rm(parent, {recursive: true, force: true});
    }
  });

test('a malformed marker is not reinitialized', async () => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-host-format-'));
  try {
    const root = join(parent, 'host');
    await mkdir(root);
    await writeFile(join(root, 'host-format.json'), 'wrong-format');
    await assert.rejects(admitHostRootFormat(root), error =>
      error.code === 'UnsupportedHostRootFormat');
    assert.equal(await readFile(join(root, 'host-format.json'), 'utf8'),
      'wrong-format');
  } finally {
    await rm(parent, {recursive: true, force: true});
  }
});

test('format selection reads one Dirent and preserves marker/legacy priority without listing all entries', async () => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-host-format-bounded-'));
  const root = join(parent, 'host');
  try {
    await mkdir(root);
    for (let index = 0; index < 128; index++) await writeFile(join(root, 'unknown-' + index), 'original');
    await writeFile(join(root, 'requests'), 'legacy-original');
    let reads = 0, closes = 0;
    const openDirectory = async (path, options) => {
      assert.deepEqual(options, {bufferSize: 1});
      const original = await opendir(path, options), read = original.read, close = original.close;
      original.read = function () { reads++; return Reflect.apply(read, this, []); };
      original.close = function () { closes++; return Reflect.apply(close, this, []); };
      return original;
    };
    await assert.rejects(admitHostRootFormat(root, {openDirectory}), {code: 'LegacyHostRootFormat'});
    assert.equal(reads, 1); assert.equal(closes, 1);
    await writeFile(join(root, 'host-format.json'), JSON.stringify({
      version: 'actql-local-host-root/0.1', isolation: 'execution-namespace'}));
    assert.equal(await admitHostRootFormat(root, {openDirectory}), 'current');
    assert.equal(reads, 2); assert.equal(closes, 2);
    assert.equal(await readFile(join(root, 'requests'), 'utf8'), 'legacy-original');
  } finally { await rm(parent, {recursive: true, force: true}); }
});

test('a pending real Dir close refuses admission and retries only its captured original receiver', async () => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-host-format-dir-close-'));
  const root = join(parent, 'host');
  let pending;
  try {
    await mkdir(root);
    let original, reads = 0, closes = 0;
    const openDirectory = async (path, options) => {
      original = await opendir(path, options);
      const read = original.read, close = original.close;
      original.read = function () { reads++; return Reflect.apply(read, this, []); };
      original.close = function () {
        assert.equal(this, original); closes++;
        if (closes === 1) return false;
        return Reflect.apply(close, this, []);
      };
      return original;
    };
    await assert.rejects(admitHostRootFormat(root, {openDirectory}), cause => {
      pending = cause.cleanupHandle; return cause.cleanupPending === true;
    });
    assert.equal(pending.status().pending, true);
    assert.equal(reads, 1); assert.equal(closes, 1);
    assert.deepEqual(await readdir(root), []);
    original.close = () => { throw new Error('ReplacementMustNotRetireDir'); };
    assert.equal((await pending.retry()).pending, false);
    assert.equal(closes, 2); assert.equal(reads, 1);
    assert.equal(await admitHostRootFormat(root), 'new');
  } finally {
    if (pending?.status().pending) await pending.retry();
    await rm(parent, {recursive: true, force: true});
  }
});

test('an acquired Dir read failure with ENOENT is not absence or permission to create a marker', async () => {
  const parent = await mkdtemp(join(tmpdir(), 'actql-host-format-dir-read-'));
  const root = join(parent, 'host');
  try {
    await mkdir(root);
    const cause = Object.freeze(Object.assign(new Error('OriginalDirRead'), {code: 'ENOENT'}));
    let closes = 0;
    const openDirectory = async (path, options) => {
      const original = await opendir(path, options), close = original.close;
      original.read = () => { throw cause; };
      original.close = function () { closes++; return Reflect.apply(close, this, []); };
      return original;
    };
    await assert.rejects(admitHostRootFormat(root, {openDirectory}), value => value === cause);
    assert.equal(closes, 1); assert.deepEqual(await readdir(root), []);
  } finally { await rm(parent, {recursive: true, force: true}); }
});
