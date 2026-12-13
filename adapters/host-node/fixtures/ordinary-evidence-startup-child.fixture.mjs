import assert from 'node:assert/strict';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {localSqliteContentEvidenceStartup, localSqliteFormat} from '../../store-local/local-sqlite-format.generated.mjs';

const [root, stop] = process.argv.slice(2);
const {stateDirectory, journalDatabaseFile} = localSqliteFormat.storeLocation;
const {namespace, key} = localSqliteContentEvidenceStartup;
const state = join(root, stateDirectory);
const databasePath = join(state, journalDatabaseFile);
const keyPath = join(root, 'checkpoints', 'private-evidence.key');

if (stop !== undefined) {
  let genesisCommitted = false;
  let writing = false;
  const exec = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function (sql) {
    const original = this.location('main') === databasePath;
    const commitsStartup = original && writing && sql === 'COMMIT';
    if (commitsStartup && genesisCommitted && stop === 'before-key-ack' && fs.existsSync(keyPath)) {
      process.kill(process.pid, 'SIGKILL');
    }
    const result = Reflect.apply(exec, this, [sql]);
    if (original) {
      if (sql === 'BEGIN IMMEDIATE') writing = true;
      if (sql === 'COMMIT' || sql === 'ROLLBACK') writing = false;
    }
    if (commitsStartup && !genesisCommitted) {
      genesisCommitted = true;
      if (stop === 'after-commit') process.kill(process.pid, 'SIGKILL');
    }
    return result;
  };
  const mkdir = fs.promises.mkdir;
  fs.promises.mkdir = async function (path, ...options) {
    const result = await Reflect.apply(mkdir, this, [path, ...options]);
    if (genesisCommitted && stop === 'after-key-directory-create' && path === join(root, 'checkpoints')) {
      process.kill(process.pid, 'SIGKILL');
    }
    return result;
  };
  const link = fs.promises.link;
  fs.promises.link = function (source, destination) {
    if (genesisCommitted && stop === 'before-key-material' && destination === keyPath) {
      process.kill(process.pid, 'SIGKILL');
    }
    return Reflect.apply(link, this, [source, destination]);
  };
  const fsync = fs.fsyncSync;
  fs.fsyncSync = function (fd) {
    const result = fsync(fd);
    if (genesisCommitted && stop === 'after-state-sync') {
      const actual = fs.fstatSync(fd, {bigint: true});
      const expected = fs.statSync(state, {bigint: true});
      if (actual.isDirectory() && actual.dev === expected.dev && actual.ino === expected.ino) {
        process.kill(process.pid, 'SIGKILL');
      }
    }
    return result;
  };
  syncBuiltinESMExports();
}

const {prepareSourceNodeClient} = await import('./source-node-client.mjs');
const {open} = await prepareSourceNodeClient({duckdb: false});
try {
  const client = await open({stateDir: root});
  try {
    assert.equal(stop, undefined, 'the original startup boundary must stop the process');
    const journal = new DatabaseSync(databasePath, {readOnly: true});
    try {
      assert.equal(journal.prepare('SELECT revision FROM actql_records WHERE namespace = ? AND record_key = ?')
        .get(namespace, key), undefined, 'the public Client is returned only after the pending record is gone');
    } finally {journal.close();}
  } finally {await client.close();}
  process.stdout.write('opened\n');
} catch (error) {
  if (error?.code !== 'PrivateEvidenceKeyUnavailable') throw error;
  process.stdout.write(`${error.code}\n`);
  process.exitCode = 1;
}
