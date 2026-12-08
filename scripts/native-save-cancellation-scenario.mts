import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {readFile, readdir, stat, writeFile} from 'node:fs/promises';
import {basename, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setTimeout as pause} from 'node:timers/promises';

type CommandResult = {code: string | number | null; signal: string | null; stdout: string; stderr: string};
type RunReference = {namespaceId: string; authorityScopeCid: string; runDefinitionCid: string};
type Lookup = {requestId: string; controlRevision: string; ref: RunReference};
const asBody = (body: unknown): Uint8Array => {
  assert(body instanceof Uint8Array);
  return body;
};

function json(result: CommandResult) {
  assert.equal(result.signal, null, result.stderr);
  assert.equal(result.code, 0, result.stderr);
  return JSON.parse(result.stdout);
}

function stoppedNative(command: string, arguments_: readonly string[], project: string, env: NodeJS.ProcessEnv,
  stagedInput = false) {
  const child = spawn(command, arguments_, {cwd: project, env, stdio: [stagedInput ? 'pipe' : 'ignore', 'pipe', 'pipe']});
  const stdout: Buffer[] = [], stderr: Buffer[] = [];
  assert(child.stdout && child.stderr);
  child.stdout.on('data', chunk => stdout.push(chunk));
  child.stderr.on('data', chunk => stderr.push(chunk));
  const completed = once(child, 'close').then(([code, signal]): CommandResult => ({
    code, signal, stdout: Buffer.concat(stdout).toString(), stderr: Buffer.concat(stderr).toString(),
  }));
  return {child, completed, stderrText: () => Buffer.concat(stderr).toString()};
}

type Payload = {state: string; request_json: string; ownership_inode?: string};

function runRows(db: DatabaseSync) {
  return db.prepare("SELECT namespace, record_key, revision, body FROM actql_records WHERE namespace IN ('client_runs', 'client_submitted_intents', 'public_index') ORDER BY namespace, record_key").all();
}

function refusal(result: CommandResult) {
  assert.equal(result.signal, null, result.stderr);
  assert.equal(result.code, 1, result.stderr);
  assert.equal(result.stdout, '');
  assert.match(result.stderr, /LocalPublicationStoreLockUnavailable/u);
}

// The Run's admitted row is visible before its Store binding. This point
// checks the real CLI exclusion before any Result work or payload can start.
async function waitForStoppedBeforeBinding(db: DatabaseSync, original: ReturnType<typeof stoppedNative>,
  existing: ReadonlySet<string>, deadline: number) {
  const candidates = db.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_runs'");
  const current = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?");
  const unbound = (body: unknown) => JSON.parse(Buffer.from(asBody(body)).toString()).publication_binding === null;
  while (Date.now() < deadline && original.child.exitCode === null && original.child.signalCode === null) {
    for (const row of candidates.all()) {
      if (typeof row.record_key !== 'string' || existing.has(row.record_key) || !unbound(row.body)) continue;
      if (!original.child.kill('SIGSTOP')) break;
      const retained = current.get(row.record_key);
      if (retained && unbound(retained.body)) return row.record_key;
      original.child.kill('SIGCONT');
    }
    await pause(1);
  }
  if (original.child.exitCode !== null || original.child.signalCode !== null) {
    assert.fail('Native save ended before its unbound Run could be observed: ' + (await original.completed).stderr);
  }
  assert.fail('Native save did not expose an admitted Run before binding its Store');
}

// Synchronize with a real partially written payload of this exact process.
// A stopped child only qualifies while the original writing row and inode
// still match, before any seal/commit. No timing threshold establishes success.
async function waitForStoppedSave(db: DatabaseSync, project: string, original: ReturnType<typeof stoppedNative>,
  existing: Set<string>, deadline: number, afterSeal: boolean) {
  const candidates = db.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'publication_payload'");
  const current = db.prepare("SELECT body FROM actql_records WHERE namespace = 'publication_payload' AND record_key = ?");
  while (Date.now() < deadline && original.child.exitCode === null && original.child.signalCode === null) {
    const currentPayloads = candidates.all().filter(row => !existing.has(String(row.record_key))).map(row => ({
      key: String(row.record_key),
      payload: JSON.parse(Buffer.from(asBody(row.body)).toString()) as Payload,
    }));
    const sealed = currentPayloads.filter(candidate => candidate.payload.state === 'sealed')
      .map(({key}) => ({key, path: join(project, '.actql', 'results', 'payload-' + key.slice(7))}));
    if (afterSeal && sealed.length === 0) {
      await pause(1);
      continue;
    }
    for (const {key, payload} of currentPayloads) {
      if (payload.state !== 'writing' || !payload.ownership_inode) continue;
      const {max_bytes: extent, material_generation_cid: generation} = JSON.parse(payload.request_json);
      assert.equal(generation, key);
      const path = join(project, '.actql', 'results', 'stage-' + key.slice(7));
      const file = await stat(path, {bigint: true}).catch((error: NodeJS.ErrnoException) => {
        if (error.code !== 'ENOENT') throw error;
      });
      if (!file?.isFile() || file.ino !== BigInt(payload.ownership_inode) ||
          file.size <= 0n || file.size >= BigInt(extent) || !original.child.kill('SIGSTOP')) continue;
      const retained = current.get(key);
      const frozen = await stat(path, {bigint: true}).catch((error: NodeJS.ErrnoException) => {
        if (error.code !== 'ENOENT') throw error;
      });
      if (retained && (JSON.parse(Buffer.from(asBody(retained.body)).toString()) as Payload).state === 'writing' &&
          frozen?.isFile() && frozen.ino === file.ino && frozen.size > 0n && frozen.size < BigInt(extent)) {
        return {path, size: frozen.size, sealed};
      }
      original.child.kill('SIGCONT');
    }
    await pause(1);
  }
  if (original.child.exitCode !== null || original.child.signalCode !== null) {
    assert.fail('Native save ended before staging was observed: ' + (await original.completed).stderr);
  }
  assert.fail('Native save never presented a verified partially written payload');
}

async function waitForStoppedChange(db: DatabaseSync, command: ReturnType<typeof stoppedNative>,
  namespace: string, key: string, revision: number, deadline: number) {
  const point = db.prepare('SELECT revision FROM actql_records WHERE namespace = ? AND record_key = ?');
  while (Date.now() < deadline && command.child.exitCode === null && command.child.signalCode === null) {
    const row = point.get(namespace, key);
    if (row && Number(row.revision) > revision && command.child.kill('SIGSTOP')) return;
    await pause(1);
  }
  if (command.child.exitCode !== null || command.child.signalCode !== null) {
    assert.fail('Native mutation ended before its original change was observed: ' + (await command.completed).stderr);
  }
  assert.fail('Native mutation did not advance its original record before the deadline');
}

async function rejectRunWhileMutationOwnsStore(db: DatabaseSync, process: ReturnType<typeof stoppedNative>,
  mutation: {namespace: string; key: string; revision: number}, run: () => Promise<CommandResult>) {
  try {
    await waitForStoppedChange(db, process, mutation.namespace, mutation.key, mutation.revision, Date.now() + 120_000);
    const rows = runRows(db);
    refusal(await run());
    assert.deepEqual(runRows(db), rows, 'racing Run left no admission or index changes');
    assert(process.child.kill('SIGCONT'));
    return json(await process.completed);
  } finally {
    if (process.child.exitCode === null && process.child.signalCode === null) process.child.kill('SIGKILL');
    await process.completed;
  }
}

// Give the installed CLI a real pipe which already contains sentinel bytes.
// Positive FIONREAD beyond those bytes proves that result production started.
// Its full output is larger than the pipe and only the first page is drained
// before recovery runs, so the physical Result reader is still live.
const holdResultPipe = String.raw`
import array, fcntl, json, os, subprocess, sys, termios, time

read_fd, write_fd = os.pipe()
if hasattr(fcntl, "F_SETPIPE_SZ"):
    fcntl.fcntl(write_fd, fcntl.F_SETPIPE_SZ, 4096)
flags = fcntl.fcntl(write_fd, fcntl.F_GETFL)
fcntl.fcntl(write_fd, fcntl.F_SETFL, flags | os.O_NONBLOCK)
padded = 0
while True:
    try:
        padded += os.write(write_fd, b"\0" * 4096)
    except BlockingIOError:
        break
fcntl.fcntl(write_fd, fcntl.F_SETFL, flags)
env = json.loads(sys.stdin.readline())
child = subprocess.Popen(sys.argv[1:], stdout=write_fd, env=env)
os.close(write_fd)
try:
    sentinel = os.read(read_fd, min(padded, 4096))
    assert sentinel and not any(sentinel)
    remaining = padded - len(sentinel)
    count = array.array("i", [0])
    deadline = time.monotonic() + 120
    while True:
        fcntl.ioctl(read_fd, termios.FIONREAD, count, True)
        assert child.poll() is None, "Named Result exited before recovery could race it"
        if count[0] > remaining:
            break
        assert time.monotonic() < deadline, "Named Result did not write to its pipe"
        time.sleep(.001)
    print("named-result-reading", file=sys.stderr, flush=True)
    assert sys.stdin.readline() == "release\n"
    with os.fdopen(read_fd, "rb") as pipe:
        assert pipe.read(remaining) == b"\0" * remaining
        while chunk := pipe.read(65536):
            sys.stdout.buffer.write(chunk)
    sys.exit(child.wait())
finally:
    if child.poll() is None:
        child.kill()
        child.wait()
`;

async function withBlockedNamedResult(binary: string, args: readonly string[], project: string,
  env: NodeJS.ProcessEnv, raceRecovery: () => Promise<void>) {
  const reader = spawn('python3', ['-c', holdResultPipe, binary, ...args], {cwd: project, stdio: 'pipe'});
  const stdout: Buffer[] = [];
  let stderr = '';
  let reading!: () => void;
  const entered = new Promise<void>(resolve => { reading = resolve; });
  reader.stdout.on('data', chunk => stdout.push(chunk));
  reader.stderr.setEncoding('utf8').on('data', chunk => {
    stderr += chunk;
    if (stderr.includes('named-result-reading\n')) reading();
  });
  const completed = once(reader, 'close');
  try {
    reader.stdin.write(JSON.stringify(env) + '\n');
    await Promise.race([entered, completed.then(() => assert.fail(stderr))]);
    await raceRecovery();
    reader.stdin.end('release\n');
    const [code, signal] = await completed;
    assert.equal(signal, null, stderr);
    assert.equal(code, 0, stderr);
    return Buffer.concat(stdout).toString();
  } finally {
    if (!reader.stdin.writableEnded) reader.stdin.end();
    await completed;
  }
}

async function physicalResultFiles(project: string, selected?: readonly string[]) {
  const root = join(project, '.actql', 'results');
  const paths = selected ?? (await readdir(root)).filter(name => name.startsWith('payload-')).sort();
  assert(paths.length > 0, 'retained Named Result must have a physical payload');
  return Promise.all(paths.map(async name => {
    const path = join(root, name);
    return {name, inode: (await stat(path, {bigint: true})).ino, bytes: await readFile(path)};
  }));
}

// Leave another genuine Run of the very same Program without a public index.
async function leaveUnpublishedSibling(project: string, database: string, binary: string,
  runArgs: readonly string[], environment: NodeJS.ProcessEnv) {
  const db = new DatabaseSync(database, {readOnly: true});
  const known = db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'publication_payload'");
  const existing = new Set(known.all().map(row => String(row.record_key)));
  const sibling = stoppedNative(binary, runArgs, project, environment);
  try {
    const pending = await waitForStoppedSave(db, project, sibling, existing, Date.now() + 120_000, true);
    assert(pending.sealed.length > 0);
    assert(sibling.child.kill('SIGKILL'));
    assert.equal((await sibling.completed).signal, 'SIGKILL');
    return await physicalResultFiles(project, pending.sealed.map(({path}) => basename(path)));
  } finally {
    db.close();
    if (sibling.child.exitCode === null && sibling.child.signalCode === null) sibling.child.kill('SIGKILL');
    await sibling.completed;
  }
}

function cancellationProgram() {
  const names = Array.from({length: 6}, (_, index) => 'named_' + index);
  const program = {version: 'actql/0.1', id: 'cancel-mid-save', stages: [
    {id: 'main', inputs: {}, steps: [{values: {schema: {x: {type: 'string', nullable: false}},
      rows: Array.from({length: 160}, (_, index) => ({x: index.toString() + 'q'.repeat(280)}))}, as: 'items'}],
    results: {rows: {from: 'items', fields: ['x']}}},
  ], results: Object.fromEntries(names.map(name => [name, {from: {stage: 'main', result: 'rows'}}]))};
  return {names, program};
}

export async function runNativeSaveBeforeAllocationCancellationScenario({root, binary, environment, run, headerRace = false}: {
  root: string; binary: string; environment: NodeJS.ProcessEnv;
  run: (args: readonly string[], cwd: string) => Promise<CommandResult>; headerRace?: boolean;
}) {
  const project = join(root, headerRace ? 'native-save-cancel-after-header' : 'native-save-cancel-before-allocation');
  const installation = await run(['init', '--template', 'deal-review-mock', project], root);
  assert.equal(installation.signal, null, installation.stderr);
  assert.equal(installation.code, 0, installation.stderr);
  const command = (args: readonly string[]) => run(args, project);
  const {names, program} = cancellationProgram();
  const input = 'cancel-save.json', submission = 'original-submission.json', reference = 'original-run.json';
  await writeFile(join(project, input), JSON.stringify(program), {mode: 0o600, flag: 'wx'});
  const args = ['run', input, '--format', 'json', '--json'];
  const database = join(project, '.actql', 'state', 'client.sqlite3');
  const db = new DatabaseSync(database, {readOnly: true});
  const writes = db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'publication_payload'");
  const mark = db.prepare("SELECT revision, record_key FROM actql_records WHERE namespace = 'client_cancellable_save'");
  const saving = stoppedNative(binary, args, project, headerRace ? {...environment,
    ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: 'save-header-race',
  } : environment, headerRace);
  try {
    const deadline = Date.now() + 120_000;
    let entry;
    while (Date.now() < deadline && saving.child.exitCode === null && saving.child.signalCode === null) {
      if (headerRace) {
        if (saving.stderrText().includes('ACTQL_NATIVE_SAVE_HEADER_PROBED\n')) {
          entry = mark.get();
          break;
        }
      } else {
        entry = mark.get();
        if (entry?.revision === 0 && saving.child.kill('SIGSTOP')) break;
      }
      await pause(1);
    }
    assert(entry && typeof entry.record_key === 'string' && entry.revision === 0,
      'a cancellable save must retain its original entry before the first allocation');
    assert.equal(writes.get()!.count, 0);
    const indexes = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_run_id_index'").all();
    assert.equal(indexes.length, 1);
    await writeFile(join(project, submission), asBody(indexes[0]!.body), {mode: 0o600, flag: 'wx'});
    const found = json(await command(['--mode', 'local', 'lookup-submission', '--submission-ref-file', submission])) as Lookup;
    assert.equal(found.ref.runDefinitionCid, entry.record_key);
    await writeFile(join(project, reference), JSON.stringify(found.ref), {mode: 0o600, flag: 'wx'});
    const selector = ['--submission-ref-file', submission, '--ref-file', reference];
    assert.equal(json(await command(['--mode', 'local', 'cancel', ...selector,
      '--expected-revision', found.controlRevision, '--cancel-id', 'before-first-reservation',
      '--operation-attempt-id', 'cancel-before-first-reservation'])).action, 'accepted');
    assert.equal(writes.get()!.count, 0);
    if (headerRace) {
      // The original CLI has already returned its probe header. The other
      // CLI committed the cancellation before it may open the snapshot.
      assert(saving.child.stdin);
      saving.child.stdin.end('\n');
      assert.equal(json(await saving.completed).status, 'cancelled');
    } else {
      assert.equal(saving.child.kill('SIGKILL'), true);
      assert.equal((await saving.completed).signal, 'SIGKILL');
      const retry = [...args, '--submission-ref-file', submission, '--operation-attempt-id', 'recover-before-first-reservation'];
      const other = new DatabaseSync(database);
      try {
        // Keep the original physical Run, but hide its entry under a different
        // key. A different Run's entry cannot justify zero allocations.
        const move = other.prepare("UPDATE actql_records SET record_key = ? WHERE namespace = 'client_cancellable_save' AND record_key = ?");
        const foreign = 'sha256:' + '0'.repeat(64);
        assert.equal(move.run(foreign, entry.record_key).changes, 1);
        const refused = await command(retry);
        assert.equal(refused.code, 1, refused.stderr);
        assert.equal(refused.stdout, '');
        assert.match(refused.stderr, /LocalCancellationNeedsReconciliation/u);
        assert.equal(move.run(entry.record_key, foreign).changes, 1);
      } finally {
        other.close();
      }
      assert.equal(json(await command(retry)).status, 'cancelled');
    }
    const final = json(await command(['--mode', 'local', 'status', ...selector, '--json']));
    assert.equal(final.state.status, 'cancelled');
    assert.equal(final.cancellation_requested, true);
    assert.deepEqual(Object.keys(final.state.result_availability).sort(), names);
    assert.equal(writes.get()!.count, 0);
    assert.equal(mark.get(), undefined, 'the terminal Write must retire the save entry');
    assert.equal(db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()!.count, 0);
    return {mode: headerRace ? 'header-race' : 'before-allocation', allocations: 0, results: names.length};
  } finally {
    db.close();
    if (saving.child.exitCode === null && saving.child.signalCode === null) saving.child.kill('SIGKILL');
    await saving.completed;
  }
}

export async function runNativeSaveCancellationScenario({root, binary, environment, run, crash} : {
  root: string; binary: string; environment: NodeJS.ProcessEnv;
  run: (args: readonly string[], cwd: string) => Promise<CommandResult>; crash: boolean;
}) {
  const project = join(root, crash ? 'native-save-cancel-reopen' : 'native-save-cancel-live');
  const installation = await run(['init', '--template', 'deal-review-mock', project], root);
  assert.equal(installation.signal, null, installation.stderr);
  assert.equal(installation.code, 0, installation.stderr);
  const command = (args: readonly string[]) => run(args, project);
  const waiting = crash ? undefined : json(await command(
    ['run', 'deal-review.aql', '--stop-before', 'commit', '--json']));
  if (waiting) assert.equal(waiting.status, 'waiting_checkpoint');
  const {names, program} = cancellationProgram();
  const input = 'cancel-save.json', submission = 'original-submission.json', reference = 'original-run.json';
  await writeFile(join(project, input), JSON.stringify(program), {mode: 0o600, flag: 'wx'});
  const runArgs = ['run', input, '--format', 'json', '--json'];
  const retainedRowCount = 160;
  let retainedResult: string[] | undefined;
  if (crash) {
    // The previous Run uses the exact same Program, with its own Run ID and
    // material generations. Reading one of its Results fills a real pipe.
    const retained = json(await command(runArgs));
    assert.equal(retained.status, 'succeeded');
    retainedResult = ['result', retained.run_id, '--result', names[0]!, '--format', 'jsonl'];
    const checked = json(await command(['status', retained.run_id, '--json']));
    assert.equal(checked.status, 'succeeded');
    assert.equal(checked.result_available, true);
    for (const name of names) {
      assert.equal(checked.result_availability[name].state, 'available');
      assert.equal(checked.result_availability[name].reason, 'confirmed_present');
    }
  }
  const retainedFiles = retainedResult ? await physicalResultFiles(project) : undefined;
  const database = join(project, '.actql', 'state', 'client.sqlite3');
  const sibling = crash ? await leaveUnpublishedSibling(project, database, binary, runArgs, environment) : undefined;
  const db = new DatabaseSync(database, {readOnly: true});
  const initial = db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'publication_payload'").all();
  const existing = new Set(initial.map(row => String(row.record_key)));
  const indexes = db.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_run_id_index'");
  const existingIndexes = new Set(indexes.all().map(row => row.record_key));
  const initialRuns = db.prepare("SELECT record_key, revision FROM actql_records WHERE namespace = 'client_runs'").all();
  const initialRunKeys = new Set(initialRuns.map(row => String(row.record_key)));
  const checkpointRow = waiting ? initialRuns[0] : undefined;
  const original = stoppedNative(binary, runArgs, project, environment);
  const deadline = Date.now() + 120_000;
  try {
    if (!crash) {
      await waitForStoppedBeforeBinding(db, original, initialRunKeys, deadline);
      const pending = runRows(db);
      refusal(await command(runArgs));
      assert.deepEqual(runRows(db), pending, 'racing CLI admitted a Run before the owning Store was bound');
      assert(original.child.kill('SIGCONT'));
    }
    const payload = await waitForStoppedSave(db, project, original, existing, deadline, crash);
    const rows = indexes.all().filter(row => !existingIndexes.has(row.record_key));
    assert.equal(rows.length, 1);
    const [index] = rows;
    assert(index);
    await writeFile(join(project, submission), asBody(index.body), {mode: 0o600, flag: 'wx'});
    const lookupArgs = ['--mode', 'local', 'lookup-submission', '--submission-ref-file', submission];
    const found = json(await command(lookupArgs)) as Lookup;
    await writeFile(join(project, reference), JSON.stringify(found.ref), {mode: 0o600, flag: 'wx'});
    const selector = ['--submission-ref-file', submission, '--ref-file', reference];
    const status = async () => json(await command(['--mode', 'local', 'status', ...selector, '--json']));
    const before = await status();
    assert.equal(before.state.status, 'running');
    assert.equal(before.cancellation_requested, undefined);
    assert.equal(before.controlRevision, found.controlRevision);
    if (retainedResult) {
      // The same published Run was physically confirmed above. While another
      // CLI holds the flock, its Journal status never repeats that confirmation.
      const published = json(await command(['status', retainedResult[1]!, '--json']));
      assert.equal(published.run_id, retainedResult[1]);
      assert.equal(published.status, 'succeeded');
      assert.equal(published.result_available, false);
      assert.equal(published.cancellation_requested, undefined);
      assert.deepEqual(published.next_action, {kind: 'refresh_availability', results: names});
      for (const name of names) {
        assert.equal(published.result_availability[name].state, 'unknown');
        assert.equal(published.result_availability[name].reason, 'verification_pending');
      }
    }
    const initialRows = runRows(db);
    refusal(await command(runArgs));
    refusal(await command([...runArgs, '--submission-ref-file', submission, '--operation-attempt-id', 'racing-original']));
    if (waiting) refusal(await command(['approve', waiting.next_action.checkpoint_id, '--wait', '--json']));
    refusal(await command(['--mode', 'local', 'reconcile', '--ref-file', reference]));
    assert.deepEqual(runRows(db), initialRows, 'no concurrent write admitted a Run or mutated its original');
    // Keep a real, unfinished SQLite write with a deliberately invalid Run
    // body. The ordinary observer must see the previously committed original.
    const writer = new DatabaseSync(database);
    try {
      writer.exec('BEGIN IMMEDIATE');
      const originalRun = db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'client_runs'")
        .all().filter(row => !initialRunKeys.has(String(row.record_key)));
      assert.equal(originalRun.length, 1);
      writer.prepare("UPDATE actql_records SET body = ? WHERE namespace = 'client_runs' AND record_key = ?")
        .run(Buffer.from('{}'), originalRun[0]!.record_key!);
      const observed = await command(['--mode', 'local', 'status', ...selector, '--json']);
      // Both commands must confirm the durable epoch watermark. This
      // unfinished Write owns the SQLite writer so their epoch CAS refuses.
      assert.equal(observed.signal, null, observed.stderr);
      assert.equal(observed.code, 1, observed.stderr);
      assert.equal(observed.stdout, '');
      assert.match(observed.stderr, /Local(?:OriginalRunStateCustodyUnavailable|RunStateLookupUnknown)/u);
      const lookedUp = await command(lookupArgs);
      assert.equal(lookedUp.signal, null, lookedUp.stderr);
      assert.equal(lookedUp.code, 1, lookedUp.stderr);
      assert.equal(lookedUp.stdout, '');
      assert.match(lookedUp.stderr, /LocalSubmissionLookupUnavailable/u);
    } finally {
      writer.exec('ROLLBACK');
      writer.close();
    }
    assert.deepEqual(await status(), before);
    assert.deepEqual(json(await command(lookupArgs)), found);
    const cancelArgs = [...selector, '--expected-revision', found.controlRevision,
      '--cancel-id', 'cancel-while-saving'];
    const reply = json(await command(['--mode', 'local', 'cancel', ...cancelArgs,
      '--operation-attempt-id', 'cancel-while-saving-attempt']));
    assert.equal(reply.action, 'accepted');
    const retry = [...runArgs, '--submission-ref-file', submission, '--operation-attempt-id', 'finish-original-save'];
    if (crash) refusal(await command(retry));
    assert.deepEqual(reply.ref, found.ref);
    const lookup = json(await command(['--mode', 'local', 'lookup-cancellation', ...cancelArgs]));
    assert.equal(lookup.action, 'accepted');
    assert.deepEqual(lookup.cancelRef, reply.cancelRef);
    assert.equal((await stat(payload.path, {bigint: true})).size, payload.size);
    const accepted = await status();
    assert.equal(accepted.state.status, 'running');
    assert.equal(accepted.cancellation_requested, true);
    assert.equal(BigInt(accepted.controlRevision), BigInt(before.controlRevision) + 1n);
    assert(original.child.kill(crash ? 'SIGKILL' : 'SIGCONT'));
    const stopped = await original.completed;
    if (crash) {
      assert.equal(stopped.signal, 'SIGKILL');
      assert.deepEqual(await status(), accepted);
      assert.equal((await stat(payload.path, {bigint: true})).size, payload.size);
      assert(payload.sealed.length > 0);
      for (const {path} of payload.sealed) assert((await stat(path)).isFile());
      assert(retainedResult && retainedFiles && sibling);
      const retainedNames = retainedFiles.map(file => file.name);
      const retainedOutput = await withBlockedNamedResult(binary, retainedResult, project, environment, async () => {
        const rows = runRows(db);
        refusal(await command(retry));
        assert.deepEqual(runRows(db), rows, 'recovery entered while a Named Result reader held its Store');
        assert.deepEqual(await physicalResultFiles(project, retainedNames), retainedFiles);
        assert.equal((await stat(payload.path, {bigint: true})).size, payload.size);
      });
      const lines = retainedOutput.trimEnd().split('\n');
      assert.equal(lines.length, retainedRowCount);
      for (const [index, line] of lines.entries()) {
        assert.deepEqual(JSON.parse(line), {x: index.toString() + 'q'.repeat(280)});
      }
      // Store close can recover the unsealed staging. Only the explicit
      // cancelled Run recovery may remove its earlier sealed generation.
      const sealed = payload.sealed[0]!;
      assert((await stat(sealed.path)).isFile());
      const row = db.prepare("SELECT revision FROM actql_records WHERE namespace = 'publication_payload' AND record_key = ?").get(sealed.key);
      assert(row);
      const recovery = stoppedNative(binary, retry, project, environment);
      const recovered = await rejectRunWhileMutationOwnsStore(db, recovery,
        {namespace: 'publication_payload', key: sealed.key, revision: Number(row.revision)}, () => command(runArgs));
      assert.equal(recovered.status, 'cancelled');
      assert.equal(json(await command(retry)).status, 'cancelled');
      assert.deepEqual(await physicalResultFiles(project, retainedNames), retainedFiles);
      assert.deepEqual(await physicalResultFiles(project, sibling.map(file => file.name)), sibling,
        'recovery of a cancelled Run must preserve sealed, unpublished Results owned by another Run of the same Program');
      const available = await command(retainedResult);
      assert.equal(available.code, 0, available.stderr);
      assert.equal(available.stdout, retainedOutput);
      const checkedAgain = json(await command(['status', retainedResult[1]!, '--json']));
      assert.equal(checkedAgain.result_available, true);
      assert.equal(checkedAgain.result_availability[names[0]!].reason, 'confirmed_present');
    } else {
      assert.equal(json(stopped).status, 'cancelled');
    }
    const final = await status();
    assert.equal(final.state.status, 'cancelled');
    assert.equal(final.cancellation_requested, true);
    assert.equal(final.controlRevision, accepted.controlRevision);
    assert.deepEqual(Object.keys(final.state.result_availability).sort(), names);
    for (const value of Object.values(final.state.result_availability) as {state: string; reason: string}[]) {
      assert.equal(value.state, 'unavailable');
      assert.equal(value.reason, 'not_published');
    }
    assert.equal(db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()!.count, crash ? 1 : 0);
    await assert.rejects(stat(payload.path), {code: 'ENOENT'});
    for (const {path} of payload.sealed) await assert.rejects(stat(path), {code: 'ENOENT'});
    const result = await command(['result', found.requestId, '--result', names[0]!, '--format', 'jsonl']);
    assert.equal(result.code, 1, result.stderr);
    assert.equal(result.stdout, '');
    if (!crash) {
      const beforeCommitted = new Set(db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'client_run_id_index'")
        .all().map(row => row.record_key));
      const committed = json(await command(runArgs));
      assert.equal(committed.status, 'succeeded');
      const inserted = db.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_run_id_index'")
        .all().filter(row => !beforeCommitted.has(row.record_key));
      assert.equal(inserted.length, 1);
      await writeFile(join(project, 'committed-submission.json'), asBody(inserted[0]!.body), {mode: 0o600, flag: 'wx'});
      const observed = json(await command(['--mode', 'local', 'lookup-submission',
        '--submission-ref-file', 'committed-submission.json'])) as Lookup;
      assert.equal(observed.requestId, committed.run_id);
      assert.equal(db.prepare("SELECT revision FROM actql_records WHERE namespace = 'client_cancellable_save' AND record_key = ?")
        .get(observed.ref.runDefinitionCid), undefined, 'publication must retire the original save entry');
      await writeFile(join(project, 'committed-run.json'), JSON.stringify(observed.ref), {mode: 0o600, flag: 'wx'});
      const later = json(await command(['--mode', 'local', 'cancel',
        '--submission-ref-file', 'committed-submission.json', '--ref-file', 'committed-run.json',
        '--expected-revision', observed.controlRevision, '--cancel-id', 'after-publication',
        '--operation-attempt-id', 'after-publication-attempt']));
      assert.equal(later.action, 'already_terminal');
      const published = await command(['result', observed.requestId, '--result', names[0]!, '--format', 'jsonl']);
      assert.equal(published.code, 0, published.stderr);
      assert.equal(published.stdout.trimEnd().split('\n').length, 160);
      assert(waiting && checkpointRow);
      const approvalArgs = ['approve', waiting.next_action.checkpoint_id, '--wait', '--json'];
      const approval = await rejectRunWhileMutationOwnsStore(db, stoppedNative(binary, approvalArgs, project, environment),
        {namespace: 'client_runs', key: String(checkpointRow.record_key), revision: Number(checkpointRow.revision)},
        () => command(runArgs));
      assert.equal(approval.status, 'succeeded');
      const beforeLost = new Set(db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'client_runs'")
        .all().map(row => String(row.record_key)));
      const lockPath = join(project, '.actql', 'results', '.actql-publication.lock');
      const lockBefore = await stat(lockPath, {bigint: true});
      const unbound = stoppedNative(binary, runArgs, project, environment);
      try {
        const key = await waitForStoppedBeforeBinding(db, unbound, beforeLost, Date.now() + 120_000);
        const original = db.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'client_runs' AND record_key = ?");
        const admission = original.get(key);
        assert(admission);
        assert(unbound.child.kill('SIGKILL'));
        assert.equal((await unbound.completed).signal, 'SIGKILL');
        const replacement = json(await command(runArgs));
        assert.equal(replacement.status, 'succeeded');
        assert.deepEqual(original.get(key), admission, 'fresh Run must leave the unbound original unchanged');
        assert.equal((await stat(lockPath, {bigint: true})).ino, lockBefore.ino);
      } finally {
        if (unbound.child.exitCode === null && unbound.child.signalCode === null) unbound.child.kill('SIGKILL');
        await unbound.completed;
      }

    }
    return {mode: crash ? 'reopen' : 'live', stagedBytes: Number(payload.size), results: names.length};
  } finally {
    db.close();
    if (original.child.exitCode === null && original.child.signalCode === null) original.child.kill('SIGKILL');
    await original.completed;
  }
}
