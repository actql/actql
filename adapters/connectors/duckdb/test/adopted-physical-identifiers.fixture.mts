import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {constants} from 'node:fs';
import {copyFile, mkdir, rename, writeFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {adoptNativeDuckDbSources} from '../../../../scripts/fixtures/native-duckdb-query-adoption.mjs';
import {inspectNativeLocalSourceFixture, installedDistinctSourceFixture}
  from '../../../../scripts/test-native-local-source-result.mjs';

const queryConsumer = String.raw`
import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {registerHooks} from 'node:module';
import {join} from 'node:path';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
const [directory, input, handoff, phase, mode, certificate, key, targetChange] = process.argv.slice(1);

async function readOriginal(options) {
  const client = await connect(options);
  try {
    const saved = phase === 'cold' ? JSON.parse(await readFile(handoff, 'utf8')) : undefined;
    const submissionRef = saved?.submissionRef ?? client.newSubmission({nonce: 'physical-identifiers'});
    const program = JSON.parse(await readFile(input, 'utf8'));
    const run = saved ? await client.attach(saved.ref) : await client.start(program, {submissionRef});
    const lookup = await client.lookupSubmission(submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, run.ref);
    const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(12000)});
    assert.equal(state.status, 'succeeded');
    const original = {submissionRef, ref: run.ref, runId: state.run_id, rows: await run.result('answer').all()};
    if (saved) {
      assert.deepEqual(original, saved);
      const replay = await client.start(program, {submissionRef});
      assert.deepEqual(replay.ref, run.ref);
      assert.equal((await replay.status()).status, 'succeeded');
    } else await writeFile(handoff, JSON.stringify(original), {flag: 'wx'});
    console.log(JSON.stringify({pid: process.pid, runId: original.runId, rows: original.rows}));
  } finally {await client.close();}
}

if (phase === 'changed-target') {
  let starts = 0, driverResolutions = 0;
  const hook = registerHooks({resolve(specifier, context, next) {
    if (specifier.startsWith('@duckdb/')) driverResolutions++;
    return next(specifier, context);
  }});
  try {
    const client = await connect({mode: 'local', durability: 'durable', installation: {directory,
      authorization: {observe(name) {if (name === 'physical_start_reserved') starts++;}}}});
    try {
      const config = join(directory, 'source/source-installation.json');
      const original = await readFile(config, 'utf8');
      const changed = JSON.parse(original);
      Object.assign(changed.native.source, JSON.parse(targetChange));
      await writeFile(config, JSON.stringify(changed));
      try {
        const program = JSON.parse(await readFile(input, 'utf8'));
        await assert.rejects(client.start(program));
        assert.equal(starts, 0);
        assert.equal(driverResolutions, 0);
      } finally {await writeFile(config, original);}
    } finally {await client.close();}
  } finally {hook.deregister();}
  console.log(JSON.stringify({starts, driverResolutions}));
} else if (mode === 'local') {
  await readOriginal({mode, durability: 'durable', installation: {directory}});
} else {
  const [account, cert, privateKey] = await Promise.all(
    [join(directory, 'source/account.json'), certificate, key].map(path => readFile(path)));
  const host = await openInstalledRemoteHttpHost({directory,
    authorization: {principal: 'operator', connection: 'cli', realization: 'duckdb-acquired',
      currentAccount: principal => principal === 'operator' ? account : undefined},
    authenticate: header => header === 'Bearer physical-identifiers' ? 'operator' : undefined});
  const server = createServer({cert, key: privateKey}, host.handler);
  try {
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    await readOriginal({mode: 'remote', durability: 'durable', token: 'physical-identifiers',
      endpoint: 'https://127.0.0.1:' + server.address().port + '/'});
  } finally {
    server.closeAllConnections();
    try {
      if (server.listening) await new Promise((resolve, reject) =>
        server.close(error => error ? reject(error) : resolve()));
    } finally {await host.close();}
  }
}
`;

const cleanupConsumer = String.raw`
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {createServer} from 'node:https';
import {syncBuiltinESMExports} from 'node:module';
import {join, relative} from 'node:path';

const [directory, input, handoff, phase, mode, certificate, key] = process.argv.slice(1);

function failResultWriter() {
  const store = fs.realpathSync(join(directory, 'results'));
  const {openSync, closeSync, writeSync, unlinkSync} = fs;
  const writers = new Map();
  const heldOriginal = join(directory, 'held-result-original');
  const rescuedReplacement = join(directory, 'held-result-replacement');
  let staging, failed = 0, refused = 0, removed = 0, mayReturn = false;
  const ioError = message => Object.assign(new Error(message), {code: 'EIO'});

  fs.openSync = (path, ...args) => {
    const fd = openSync(path, ...args);
    if (typeof path === 'string' && /^alloc-[0-9a-f]{64}-1[\\/]payload$/u.test(relative(store, path))) {
      writers.set(fd, path);
    }
    return fd;
  };
  fs.closeSync = fd => {
    closeSync(fd);
    writers.delete(fd);
  };
  fs.writeSync = (fd, ...args) => {
    const path = writers.get(fd);
    if (path !== undefined && failed === 0 && typeof args[2] === 'number' && args[2] > 0) {
      if (staging === undefined && args[2] > 1) {
        args[2] = Math.floor(args[2] / 2);
        const written = writeSync(fd, ...args);
        if (written > 0) staging = path;
        return written;
      }
      if (path === staging) {
        failed++;
        throw ioError('Result write refused after an acknowledged prefix');
      }
    }
    return writeSync(fd, ...args);
  };
  fs.unlinkSync = path => {
    if (path === staging && !mayReturn) {
      refused++;
      throw ioError('Original Result writer cleanup refused');
    }
    unlinkSync(path);
    if (path === staging) removed++;
  };
  syncBuiltinESMExports();
  return {
    allowReturn() {mayReturn = true;},
    replaceStaging() {
      assert.ok(staging);
      assert.equal(fs.existsSync(heldOriginal), false);
      assert.equal(fs.existsSync(rescuedReplacement), false);
      fs.renameSync(staging, heldOriginal);
      fs.copyFileSync(heldOriginal, staging, fs.constants.COPYFILE_EXCL);
      return {inode: fs.statSync(staging, {bigint: true}).ino.toString(), bytes: fs.readFileSync(staging)};
    },
    restoreStaging() {
      if (fs.existsSync(staging)) fs.renameSync(staging, rescuedReplacement);
      fs.renameSync(heldOriginal, staging);
    },
    readReplacement() {
      return {inode: fs.statSync(rescuedReplacement, {bigint: true}).ino.toString(),
        bytes: fs.readFileSync(rescuedReplacement)};
    },
    evidence() {
      const present = staging !== undefined && fs.existsSync(staging);
      return {failed, refused, removed, present,
        inode: present ? fs.statSync(staging, {bigint: true}).ino.toString() : undefined};
    },
    restore() {Object.assign(fs, {openSync, closeSync, writeSync, unlinkSync}); syncBuiltinESMExports();},
  };
}

const fault = phase === 'submit' ? failResultWriter() : undefined;
const starts = [];
const observe = (operation, detail) => {
  if (operation === 'physical_start_reserved') starts.push(detail.ref);
};
const {connect} = await import('@actql/node');
let client, host, server;
async function close() {
  await client?.close();
  await host?.close();
}
try {
  if (mode === 'local') {
    client = await connect({mode, owner: 'local', durability: 'durable', installation: {directory, authorization: {observe}}});
  } else {
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const [account, cert, privateKey] = [join(directory, 'source/account.json'), certificate, key]
      .map(path => fs.readFileSync(path));
    host = await openInstalledRemoteHttpHost({directory, authorization: {
      principal: 'operator', connection: 'cli', realization: 'duckdb-acquired',
      currentAccount: principal => principal === 'operator' ? account : undefined, observe,
    }, authenticate: header => header === 'Bearer result-cleanup' ? 'operator' : undefined});
    server = createServer({cert, key: privateKey}, host.handler);
    await new Promise((resolve, reject) => {
      server.once('error', reject);
      server.listen(0, '127.0.0.1', resolve);
    });
    client = await connect({mode: 'remote', durability: 'durable', token: 'result-cleanup',
      endpoint: 'https://127.0.0.1:' + server.address().port + '/'});
  }
  if (fault) {
    const submissionRef = client.newSubmission({nonce: 'staged-result-write-fault'});
    const program = JSON.parse(fs.readFileSync(input, 'utf8'));
    await assert.rejects(client.start(program, {submissionRef}), {code: 'SubmissionUnknown'});
    const failed = fault.evidence();
    assert.equal(failed.failed, 1);
    assert.equal(failed.present, true);
    assert.equal(failed.removed, 0);
    assert.ok(failed.refused > 0);
    await assert.rejects(close(), {code: 'ClientCleanupPending'});
    const pending = fault.evidence();
    assert.equal(pending.present, true);
    assert.equal(pending.inode, failed.inode);
    assert.equal(pending.removed, 0);
    const replacement = fault.replaceStaging();
    try {
      assert.notEqual(replacement.inode, pending.inode);
      fault.allowReturn();
      await assert.rejects(close(), {code: 'ClientCleanupPending'});
      const refusedReplacement = fault.evidence();
      assert.equal(refusedReplacement.inode, replacement.inode);
      assert.equal(refusedReplacement.refused, pending.refused);
      assert.equal(refusedReplacement.removed, 0);
    } finally {
      fault.restoreStaging();
    }
    assert.equal(fault.evidence().inode, failed.inode);
    await close();
    assert.deepEqual(fault.readReplacement(), replacement);
    const reclaimed = fault.evidence();
    assert.equal(reclaimed.failed, 1);
    assert.equal(reclaimed.removed, 1);
    assert.equal(reclaimed.present, false);
    assert.equal(starts.length, 1);
    fs.writeFileSync(handoff, JSON.stringify({submissionRef, ref: starts[0]}), {flag: 'wx'});
    console.log(JSON.stringify({pid: process.pid, ref: starts[0], reclaimed,
      originalInode: failed.inode, replacementInode: replacement.inode, replacementRetained: true}));
  } else {
    const saved = JSON.parse(fs.readFileSync(handoff, 'utf8'));
    const lookup = await client.lookupSubmission(saved.submissionRef);
    assert.equal(lookup.kind, 'ready');
    assert.deepEqual(lookup.admission.ref, saved.ref);
    const run = await client.attach(lookup.admission.ref);
    const state = await run.status();
    assert.equal(state.status, 'failed');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.result_available, false);
    await assert.rejects(run.result('answer').all(), {code: 'ResultUnavailable'});
    assert.deepEqual(starts, []);
    console.log(JSON.stringify({pid: process.pid, ref: run.ref,
      status: state.status, result: 'ResultUnavailable', additionalStarts: starts.length}));
  }
} finally {
  fault?.allowReturn();
  try {await close();}
  finally {
    if (server) {
      server.closeAllConnections();
      if (server.listening) await new Promise((resolve, reject) =>
        server.close(error => error ? reject(error) : resolve()));
    }
    fault?.restore();
  }
}
`;

export async function checkAdoptedDuckDbPhysicalIdentifiers({root, consumer, cli}: {
  root: string; consumer: string; cli: string;
}) {
  await mkdir(root, {mode: 0o700});
  const databaseName = 'récords.duckdb';
  const database = join(root, databaseName);
  const schema = 'schéma', table = 'tâble';
  const schemas = [schema, schema.normalize('NFD')];
  const tables = [table, table.normalize('NFD')];
  assert.notEqual(schemas[0], schemas[1]);
  assert.notEqual(tables[0], tables[1]);
  const packageDirectory = join(consumer, 'node_modules/@actql/local-node');
  const {DuckDBInstance}: typeof import('@duckdb/node-api') =
    createRequire(join(packageDirectory, 'package.json'))('@duckdb/node-api');
  const inventory = await DuckDBInstance.create(database, {storage_compatibility_version: 'v1.0.0'});
  try {
    const connection = await inventory.connect();
    try {
      // A distinct value for every spelling pair catches normalization of either identifier.
      for (const [index, spelling] of schemas.entries()) {
        await connection.run(`CREATE SCHEMA "${spelling}"`);
        for (const [column, name] of tables.entries()) {
          const relation = `"${spelling}"."${name}"`;
          await connection.run(`CREATE TABLE ${relation} (id DOUBLE NOT NULL, amount DOUBLE NOT NULL)`);
          await connection.run(`INSERT INTO ${relation} VALUES (3, ${10 * (index + 1) + column + 1})`);
        }
      }
    } finally {connection.closeSync();}
  } finally {inventory.closeSync();}

  const selected = await installedDistinctSourceFixture(await inspectNativeLocalSourceFixture(true), 'forward');
  const cert = join(root, 'localhost.crt'), key = join(root, 'localhost.key');
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048', '-days', '1',
    '-subj', '/CN=localhost', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1',
    '-keyout', key, '-out', cert], {stdio: 'ignore'});
  const env = {...process.env, ACTQL_TEST_NATIVE_LOCAL_CLI: cli, NODE_EXTRA_CA_CERTS: cert};
  const [secondBinding] = selected.sourceOriginal.native.source.additional_sources ?? [];
  assert(secondBinding);
  const wholeProgram = {
    ...selected.program,
    // Keep both checked sources unfiltered so this variant selects Whole reads.
    stages: selected.program.stages.map((stage, index) =>
      index < 2 ? {...stage, steps: stage.steps.slice(1)} : stage),
  };
  const observations = [];
  for (const [sourcePath, program] of [['query', selected.program], ['whole', wholeProgram]] as const) {
    const input = join(root, sourcePath + '.json');
    await writeFile(input, JSON.stringify(program), {flag: 'wx'});
    for (const mode of ['local', 'https'] as const) {
      const directory = join(root, mode + '-' + sourcePath);
      const handoff = join(directory, 'original.json');
      await adoptNativeDuckDbSources({directory, checkedEnvironment: selected.environment,
        standardResultStore: true, resultNames: selected.expectedResults.map(result => result.resultName),
        environment: env, configuredHttps: mode === 'https',
        sources: [{database, schema: schemas[0], table: tables[0]},
          {database, schema: schemas[1], table: tables[1], sourceRef: secondBinding.source_ref}]}, packageDirectory);
      if (sourcePath === 'query' && mode === 'local') {
        let alternate = databaseName.normalize('NFD');
        try {
          await copyFile(database, join(directory, alternate), constants.COPYFILE_EXCL);
        } catch (error) {
          if ((error as NodeJS.ErrnoException).code !== 'EEXIST') throw error;
          // Some filesystems treat both Unicode names as the same entry.
          alternate = 'alternate.duckdb';
          await copyFile(database, join(directory, alternate), constants.COPYFILE_EXCL);
        }
        for (const changed of [{database_file: alternate}, {schema: schemas[1]}, {table: tables[1]}]) {
          const observed = JSON.parse(execFileSync(process.execPath, [
            '--input-type=module', '-e', queryConsumer, directory, input, handoff, 'changed-target',
            mode, cert, key, JSON.stringify(changed),
          ], {cwd: consumer, env, encoding: 'utf8', timeout: 30000}));
          assert.deepEqual(observed, {starts: 0, driverResolutions: 0});
        }
      }
      const run = (phase: 'submit' | 'cold') => JSON.parse(execFileSync(process.execPath,
        ['--input-type=module', '-e', queryConsumer, directory, input, handoff, phase, mode, cert, key],
        {cwd: consumer, env, encoding: 'utf8', timeout: 30000}));
      const fresh = run('submit');
      assert.deepEqual(fresh.rows, [{id: 3, left_amount: 11, right_amount: 22}]);
      await rename(join(directory, databaseName), join(directory, databaseName + '.withheld'));
      const cold = run('cold');
      assert.notEqual(cold.pid, fresh.pid);
      assert.equal(cold.runId, fresh.runId);
      assert.deepEqual(cold.rows, fresh.rows);
      observations.push({mode, sourcePath, fresh, cold});
    }
  }
  const secondDatabase = join(root, 'other-records.duckdb');
  await copyFile(database, secondDatabase);
  const publicationCleanup = [];
  for (const mode of ['local', 'https'] as const) {
    const directory = join(root, mode + '-publication-cleanup');
    const handoff = join(directory, 'failed-result.json');
    await adoptNativeDuckDbSources({directory, checkedEnvironment: selected.environment,
      standardResultStore: true, resultNames: selected.expectedResults.map(result => result.resultName),
      environment: env, configuredHttps: mode === 'https',
      sources: [{database, schema: schemas[0], table: tables[0]},
        {database: secondDatabase, schema: schemas[1], table: tables[1], sourceRef: secondBinding.source_ref}]}, packageDirectory);
    const run = (phase: 'submit' | 'cold') => JSON.parse(execFileSync(process.execPath,
      ['--input-type=module', '-e', cleanupConsumer, directory, join(root, 'query.json'), handoff, phase, mode, cert, key],
      {cwd: consumer, env, encoding: 'utf8', timeout: 30000}));
    const fresh = run('submit');
    for (const name of [databaseName, 'other-records.duckdb']) {
      await rename(join(directory, name), join(directory, name + '.withheld'));
    }
    const cold = run('cold');
    assert.notEqual(cold.pid, fresh.pid);
    assert.deepEqual(cold.ref, fresh.ref);
    publicationCleanup.push({mode, fresh, cold});
  }
  return {duckdbPhysicalIdentifiers: observations, duckdbPublicationCleanup: publicationCleanup};
}
