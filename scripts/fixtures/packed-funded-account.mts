import assert from 'node:assert/strict';
import {execFile} from 'node:child_process';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {promisify} from 'node:util';
import {connect} from '@actql/node';
import type {ResultDescription, RunReference} from '@actql/sdk';

const runChild = promisify(execFile);
const directory = fileURLToPath(new URL('./account-boundary-funded', import.meta.url));
const accountPath = join(directory, 'source', 'account.json');
const expectedRows = [{id: 1}, {id: 2}];

type SavedOriginal = {
  pid: number;
  account: string;
  ref: RunReference;
  revision: number;
  description: ResultDescription;
};

async function accountDigest() {
  return createHash('sha256').update(await readFile(accountPath)).digest('hex');
}

function open(onStart: () => void) {
  return connect({mode: 'local', owner: 'local', durability: 'durable', installation: {
    directory,
    authorization: {
      observe(event) {
        if (event === 'physical_start_reserved') onStart();
      },
    },
  }});
}

async function readSaved(original: SavedOriginal) {
  assert.notEqual(process.pid, original.pid);
  assert.equal(await accountDigest(), original.account);
  let starts = 0;
  const client = await open(() => starts++);
  try {
    const run = await client.attach(original.ref);
    assert.deepEqual(run.ref, original.ref);
    const state = await run.status();
    assert.equal(state.status, 'succeeded');
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.revision, original.revision);
    assert.deepEqual(await run.result('answer').describe(), original.description);
    assert.deepEqual(await run.result('answer').all(), expectedRows);
  } finally {await client.close();}
  assert.equal(starts, 0);
  assert.equal(await accountDigest(), original.account);
  console.log(JSON.stringify({pid: process.pid, ref: original.ref, starts}));
}

if (process.argv[2] === '--read-saved') {
  const original = process.argv[3];
  assert(original);
  await readSaved(JSON.parse(original));
} else {
  test('an adopted Account above one MiB allows the same Result to reopen in a separate process', async () => {
    const originalAccount = await readFile(accountPath);
    assert(originalAccount.byteLength > 1_048_576);
    const account = createHash('sha256').update(originalAccount).digest('hex');
    const program = await readFile(new URL('./values.json', import.meta.url), 'utf8');
    let starts = 0;
    const client = await open(() => starts++);
    let original: SavedOriginal;
    try {
      const run = await client.startSource(program, {format: 'json'});
      const state = await run.wait({signal: AbortSignal.timeout(15_000)});
      assert.equal(state.status, 'succeeded');
      assert.equal(state.control?.physical_stop, 'confirmed');
      const result = run.result('answer');
      assert.deepEqual(await result.all(), expectedRows);
      original = {pid: process.pid, account, ref: run.ref,
        revision: state.revision, description: await result.describe()};
    } finally {await client.close();}
    assert.equal(starts, 1);
    assert.equal(await accountDigest(), account);
    const cold = await runChild(process.execPath, [
      fileURLToPath(import.meta.url), '--read-saved', JSON.stringify(original),
    ], {timeout: 45_000, encoding: 'utf8'});
    const observed = JSON.parse(cold.stdout);
    assert.notEqual(observed.pid, process.pid);
    assert.deepEqual(observed.ref, original.ref);
    assert.equal(observed.starts, 0);
  });
}
