import assert from 'node:assert/strict';
import {spawn, spawnSync} from 'node:child_process';
import {on, once} from 'node:events';
import {mkdir, readFile, readdir, realpath, stat, writeFile} from 'node:fs/promises';
import {basename, join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {RunState} from '@actql/sdk';
import {setTimeout as pause} from 'node:timers/promises';
import {observeFileStarts, watchFileAcquisition} from './fixtures/native-file-cancellation-observation.mjs';
import {canonicalText} from './check-canonical-json.mjs';
import {assertProjectCsvSourcesHaveNoBodies} from './fixtures/committed-model-settlement.fixture.mjs';
import {generatedProjectCsvRows} from './fixtures/project-csv-binding-data.mjs';

type CommandResult = {code: string | number | null; signal: string | null; stdout: string; stderr: string;
  pid?: number | null};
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

export async function stopNativePublicationAtCommit(
  command: string, arguments_: readonly string[], cwd: string, env: NodeJS.ProcessEnv,
  timeout: number, observeCommit: () => void,
) {
  const owner = stoppedNative(command, arguments_, cwd, {
    ...env, ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: 'publication-commit-race',
  }, true);
  const marker = 'ACTQL_NATIVE_PUBLICATION_COMMITTED\n';
  try {
    const deadline = Date.now() + timeout;
    while (!owner.stderrText().includes(marker) && owner.child.exitCode === null &&
        owner.child.signalCode === null && Date.now() < deadline) await pause(2);
    assert(owner.stderrText().includes(marker), owner.stderrText());
    observeCommit();
    assert(owner.child.kill('SIGKILL'));
    const stopped = await owner.completed;
    assert.equal(stopped.signal, 'SIGKILL');
    assert.equal(stopped.stdout, '');
    return {...stopped, pid: owner.child.pid};
  } finally {
    if (owner.child.exitCode === null && owner.child.signalCode === null) owner.child.kill('SIGKILL');
    await owner.completed;
  }
}

type Payload = {state: string};

const resultMaterialKeys = "SELECT record_key FROM actql_records WHERE namespace IN ('publication_payload', 'publication_result_staging')";

function runRows(db: DatabaseSync) {
  return db.prepare("SELECT namespace, record_key, revision, body FROM actql_records WHERE namespace IN ('client_runs', 'client_submitted_intents', 'public_index') ORDER BY namespace, record_key").all();
}

function reconcileJournalSnapshot(db: DatabaseSync) {
  db.exec('BEGIN');
  try {
    return {
      records: db.prepare('SELECT * FROM actql_records ORDER BY namespace, record_key').all(),
      claims: db.prepare('SELECT * FROM actql_claims ORDER BY namespace, claim_key').all(),
      capacity: db.prepare('SELECT * FROM actql_capacity ORDER BY namespace, reservation_key').all(),
      capacityUsage: db.prepare('SELECT * FROM actql_capacity_usage ORDER BY namespace').all(),
      storeUsage: db.prepare('SELECT * FROM actql_store_usage ORDER BY singleton').all(),
    };
  } finally {db.exec('ROLLBACK');}
}

function assertLiveReconciliation(before: RunState, after: RunState) {
  assert.equal(before.status, 'running');
  assert.equal(after.status, before.status);
  assert.equal(after.run_id, before.run_id);
  assert.equal(after.revision, before.revision);
  assert.equal(before.control?.physical_stop, 'unknown');
  assert.deepEqual(after.control, before.control);
  assert.deepEqual(after.next_action, before.next_action);
  assert.equal(after.result_available, false);
}

function refusal(result: CommandResult) {
  assert.equal(result.signal, null, result.stderr);
  assert.equal(result.code, 1, result.stderr);
  assert.equal(result.stdout, '');
  assert.match(result.stderr, /LocalPublicationStoreLockUnavailable/u);
}

const beforeBindingMarker = 'ACTQL_TEST_BEFORE_PUBLICATION_BINDING\n';

async function waitForNativeSaveMarker(original: ReturnType<typeof stoppedNative>, markerText: string,
  deadline: number, boundary: string) {
  const stop = new AbortController();
  const marker = async () => {
    if (!original.stderrText().includes(markerText)) {
      for await (const _ of on(original.child.stderr!, 'data', {signal: stop.signal})) {
        if (original.stderrText().includes(markerText)) break;
      }
    }
    return 'marker' as const;
  };
  try {
    const observed = await Promise.race([marker(), original.completed,
      pause(Math.max(0, deadline - Date.now()), 'deadline' as const, {ref: false, signal: stop.signal})]);
    if (observed === 'deadline') {
      assert.fail('Native save did not reach ' + boundary + ': ' + original.stderrText());
    }
    if (observed !== 'marker') {
      const {code, signal, stderr} = observed;
      assert.fail('Native save exited before ' + boundary + ': ' + JSON.stringify({code, signal, stderr}));
    }
    assert.equal(original.child.exitCode, null);
    assert.equal(original.child.signalCode, null);
  } finally {
    stop.abort();
  }
}

async function waitForUnboundRun(db: DatabaseSync, original: ReturnType<typeof stoppedNative>,
  existing: ReadonlySet<string>, deadline: number) {
  await waitForNativeSaveMarker(original, beforeBindingMarker, deadline, 'its pre-binding rendezvous');
  const rows = db.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_runs'")
    .all().filter(row => typeof row.record_key === 'string' && !existing.has(row.record_key));
  assert.equal(rows.length, 1, 'pre-binding rendezvous must retain exactly one new admitted Run');
  const row = rows[0]!;
  assert.equal(JSON.parse(Buffer.from(asBody(row.body)).toString()).publication_binding, null);
  return row.record_key as string;
}

// Only the child under test loads this observer. Each rendezvous holds the
// byte-for-byte original executable until the parent writes one byte to stdin.
const saveObserver = String.raw`
#include <dlfcn.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

typedef ssize_t (*write_fn)(int, const void *, size_t);
typedef ssize_t (*read_fn)(int, void *, size_t);
typedef ssize_t (*pread_fn)(int, void *, size_t, off_t);
typedef int (*fstatat_fn)(int, const char *, struct stat *, int);
typedef int (*flock_fn)(int, int);

static void rendezvous(const char *marker) {
  int saved_errno = errno;
  (void)write(STDERR_FILENO, marker, strlen(marker));
  char ack;
  while (read(STDIN_FILENO, &ack, 1) < 0 && errno == EINTR) {}
  errno = saved_errno;
}

static int observe_flock(int fd, int operation) {
#ifdef __APPLE__
  flock_fn original = flock;
#else
  flock_fn original = (flock_fn)dlsym(RTLD_NEXT, "flock");
  if (!original) { errno = ENOSYS; return -1; }
#endif
  const char *path = getenv("ACTQL_TEST_PUBLICATION_UNLOCK");
  if (path && operation == LOCK_UN) {
    int saved_errno = errno;
    struct stat actual, expected;
    static _Atomic unsigned entered;
    if (fstat(fd, &actual) == 0 && stat(path, &expected) == 0 &&
        actual.st_dev == expected.st_dev && actual.st_ino == expected.st_ino &&
        atomic_exchange(&entered, 1) == 0) {
      rendezvous("ACTQL_TEST_BEFORE_PUBLICATION_UNLOCK\n");
    }
    errno = saved_errno;
  }
  return original(fd, operation);
}

static int observe_fstatat(int fd, const char *name, struct stat *result, int flags) {
#ifdef __APPLE__
  fstatat_fn original = fstatat;
#else
  fstatat_fn original = (fstatat_fn)dlsym(RTLD_NEXT, "fstatat");
  if (!original) { errno = ENOSYS; return -1; }
#endif
  const char *directory = getenv("ACTQL_TEST_BEFORE_BINDING_DIRECTORY");
  // This split database check belongs to combined Store opening, after the
  // admission commit and before the Run's publication binding is written.
  if (directory && flags == AT_SYMLINK_NOFOLLOW && strcmp(name, ".actql-publication.sqlite3") == 0) {
    int saved_errno = errno;
    struct stat actual, expected;
    static _Atomic unsigned entered;
    if (fstat(fd, &actual) == 0 && stat(directory, &expected) == 0 &&
        actual.st_dev == expected.st_dev && actual.st_ino == expected.st_ino &&
        atomic_exchange(&entered, 1) == 0) {
      rendezvous("ACTQL_TEST_BEFORE_PUBLICATION_BINDING\n");
    }
    errno = saved_errno;
  }
  return original(fd, name, result, flags);
}

static int staging_file(int fd, const char *directory) {
  struct stat writer;
  if (fstat(fd, &writer) != 0 || !S_ISREG(writer.st_mode)) return 0;
  // The writer has the private allocation name until it is ready to seal.
  // Match the actual open file by device and inode.
  DIR *entries = opendir(directory);
  if (!entries) return 0;
  int match = 0;
  struct dirent *entry;
  while ((entry = readdir(entries))) {
    if (strncmp(entry->d_name, "alloc-", 6) != 0) continue;
    int area = openat(dirfd(entries), entry->d_name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    if (area < 0) continue;
    struct stat link;
    int found = fstatat(area, "payload", &link, AT_SYMLINK_NOFOLLOW) == 0 &&
      S_ISREG(link.st_mode) && link.st_dev == writer.st_dev && link.st_ino == writer.st_ino;
    close(area);
    if (found) {
      match = 1;
      break;
    }
  }
  closedir(entries);
  return match;
}

static ssize_t observe_write(int fd, const void *bytes, size_t size) {
#ifdef __APPLE__
  write_fn original = write;
#else
  write_fn original = (write_fn)dlsym(RTLD_NEXT, "write");
  if (!original) { errno = ENOSYS; return -1; }
#endif
  static _Atomic unsigned stages;
  const char *directory = getenv("ACTQL_TEST_STAGING_DIRECTORY");
  const char *which = getenv("ACTQL_TEST_STAGING_ORDINAL");
  unsigned target = which && strcmp(which, "2") == 0 ? 2 : 1;
  int saved_errno = errno;
  int watch = directory && fd > STDERR_FILENO && size > 0 &&
    atomic_load(&stages) < target && lseek(fd, 0, SEEK_CUR) == 0 &&
    staging_file(fd, directory);
  errno = saved_errno;
  if (watch && size > 1 && getenv("ACTQL_TEST_STAGING_PARTIAL")) size /= 2;
  ssize_t written = original(fd, bytes, size);
  if (watch && written > 0 && atomic_fetch_add(&stages, 1) + 1 == target) {
    rendezvous("ACTQL_TEST_STAGING_WRITTEN\n");
  }
  return written;
}

static _Atomic unsigned sealed_read;

static int sealed_result_file(int fd, const char *directory) {
  struct stat actual;
  if (fstat(fd, &actual) != 0 || !S_ISREG(actual.st_mode)) return 0;
  DIR *entries = opendir(directory);
  if (!entries) return 0;
  int match = 0;
  struct dirent *entry;
  while ((entry = readdir(entries))) {
    if (strncmp(entry->d_name, "payload-", 8) != 0) continue;
    struct stat candidate;
    if (fstatat(dirfd(entries), entry->d_name, &candidate, AT_SYMLINK_NOFOLLOW) == 0 &&
        candidate.st_dev == actual.st_dev && candidate.st_ino == actual.st_ino) {
      match = 1;
      break;
    }
  }
  closedir(entries);
  return match;
}

static int watch_sealed_read(int fd) {
  const char *directory = getenv("ACTQL_TEST_SEALED_DIRECTORY");
  return directory && fd > STDERR_FILENO && atomic_load(&sealed_read) == 0 &&
    sealed_result_file(fd, directory);
}

static ssize_t record_sealed_read(int watch, ssize_t count) {
  if (watch && count > 0 && atomic_exchange(&sealed_read, 1) == 0) {
    int saved_errno = errno;
    static const char marker[] = "ACTQL_TEST_SEALED_RESULT_READ\n";
    (void)write(STDERR_FILENO, marker, sizeof(marker) - 1);
    errno = saved_errno;
  }
  return count;
}

static ssize_t observe_read(int fd, void *bytes, size_t size) {
#ifdef __APPLE__
  read_fn original = read;
#else
  read_fn original = (read_fn)dlsym(RTLD_NEXT, "read");
  if (!original) { errno = ENOSYS; return -1; }
#endif
  int saved_errno = errno;
  int watch = watch_sealed_read(fd);
  errno = saved_errno;
  return record_sealed_read(watch, original(fd, bytes, size));
}

static ssize_t observe_pread(int fd, void *bytes, size_t size, off_t offset) {
#ifdef __APPLE__
  pread_fn original = pread;
#else
  pread_fn original = (pread_fn)dlsym(RTLD_NEXT, "pread");
  if (!original) { errno = ENOSYS; return -1; }
#endif
  int saved_errno = errno;
  int watch = watch_sealed_read(fd);
  errno = saved_errno;
  return record_sealed_read(watch, original(fd, bytes, size, offset));
}

#ifdef __APPLE__
__attribute__((used, section("__DATA,__interpose")))
static const struct { write_fn replacement, original; } write_interpose = {observe_write, write};
__attribute__((used, section("__DATA,__interpose")))
static const struct { fstatat_fn replacement, original; } stat_interpose = {observe_fstatat, fstatat};
__attribute__((used, section("__DATA,__interpose")))
static const struct { read_fn replacement, original; } read_interpose = {observe_read, read};
__attribute__((used, section("__DATA,__interpose")))
static const struct { pread_fn replacement, original; } pread_interpose = {observe_pread, pread};
__attribute__((used, section("__DATA,__interpose")))
static const struct { flock_fn replacement, original; } flock_interpose = {observe_flock, flock};
#else
int flock(int fd, int operation) {
  return observe_flock(fd, operation);
}
int fstatat(int fd, const char *name, struct stat *result, int flags) {
  return observe_fstatat(fd, name, result, flags);
}
ssize_t write(int fd, const void *bytes, size_t size) {
  return observe_write(fd, bytes, size);
}
ssize_t read(int fd, void *bytes, size_t size) {
  return observe_read(fd, bytes, size);
}
ssize_t pread(int fd, void *bytes, size_t size, off_t offset) {
  return observe_pread(fd, bytes, size, offset);
}
#endif
`;

async function observeNativeSave(project: string, environment: NodeJS.ProcessEnv, root: string,
  payloadDirectory = join(project, '.actql', 'results'), partial = false) {
  const apple = process.platform === 'darwin';
  const library = join(root, basename(project) + '-staging' + (apple ? '.dylib' : '.so'));
  const compile = spawnSync('cc', ['-Wall', '-Wextra', '-Werror', ...(apple ? ['-dynamiclib'] : ['-shared', '-fPIC']),
    '-x', 'c', '-', '-o', library, ...(apple ? [] : ['-ldl'])],
  {input: saveObserver, encoding: 'utf8', timeout: 20_000});
  assert.equal(compile.error, undefined, compile.stderr);
  assert.equal(compile.status, 0, compile.stderr);
  const directory = await realpath(payloadDirectory);
  const start = (binary: string, args: readonly string[], observations: NodeJS.ProcessEnv) =>
    stoppedNative(binary, args, project, {
      ...environment, [apple ? 'DYLD_INSERT_LIBRARIES' : 'LD_PRELOAD']: library, ...observations,
    }, true);
  return {
    stage(binary: string, args: readonly string[], afterSeal: boolean, beforeBinding = false,
      observeSealedReads = false) {
      return start(binary, args, {
        ACTQL_TEST_STAGING_DIRECTORY: directory,
        ACTQL_TEST_BEFORE_BINDING_DIRECTORY: beforeBinding ? directory : undefined,
        ACTQL_TEST_STAGING_ORDINAL: afterSeal ? '2' : '1',
        ACTQL_TEST_STAGING_PARTIAL: partial ? '1' : undefined,
        ACTQL_TEST_SEALED_DIRECTORY: observeSealedReads ? directory : undefined,
      });
    },
    beforeStoreUnlock(binary: string, args: readonly string[]) {
      return start(binary, args, {ACTQL_TEST_PUBLICATION_UNLOCK: join(directory, '.actql-publication.lock')});
    },
  };
}

// The marker is a rendezvous. The SQLite row, inode and partial size still
// have to agree before the independent cancellation command can run.
async function waitForStagedSave(db: DatabaseSync, project: string, original: ReturnType<typeof stoppedNative>,
  existing: ReadonlySet<string>, deadline: number, afterSeal: boolean,
  payloadDirectory = join(project, '.actql', 'results')) {
  while (!original.stderrText().includes('ACTQL_TEST_STAGING_WRITTEN\n') &&
      original.child.exitCode === null && original.child.signalCode === null && Date.now() < deadline) await pause(2);
  assert(original.stderrText().includes('ACTQL_TEST_STAGING_WRITTEN\n'),
    'Native save did not reach its staging rendezvous: ' + original.stderrText());
  assert.equal(original.child.exitCode, null);
  assert.equal(original.child.signalCode, null);
  const payloads = db.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'publication_payload'")
    .all().filter(row => !existing.has(String(row.record_key))).map(row => ({
      key: String(row.record_key), payload: JSON.parse(Buffer.from(asBody(row.body)).toString()) as Payload,
    }));
  const sealed = payloads.filter(candidate => candidate.payload.state === 'sealed')
    .map(({key}) => ({key, path: join(payloadDirectory, 'payload-' + key.slice(7))}));
  assert.equal(sealed.length, afterSeal ? 1 : 0);
  const stages = db.prepare("SELECT record_key, revision, body FROM actql_records WHERE namespace = 'publication_result_staging'")
    .all().filter(row => !existing.has(String(row.record_key)) && !sealed.some(result => result.key === row.record_key));
  assert.equal(stages.length, 1);
  const stage = stages[0]!;
  assert.equal(stage.revision, 0);
  const [,, , extent, name] = Buffer.from(asBody(stage.body)).toString().split('|');
  const key = String(stage.record_key);
  assert.match(key, /^sha256:[a-f0-9]{64}$/u);
  const allocationName = 'alloc-' + key.slice(7) + '-1';
  assert.equal(name, allocationName + '/payload');
  const allocation = db.prepare("SELECT body FROM actql_records WHERE namespace = 'publication_payload_allocation' AND record_key = ?").get(key);
  assert(allocation);
  const [savedName, device, inode] = Buffer.from(asBody(allocation.body)).toString().split('|');
  const area = join(payloadDirectory, allocationName);
  const directory = await stat(area, {bigint: true});
  assert.equal(savedName, allocationName);
  assert(directory.isDirectory() && device && inode && directory.dev === BigInt(device) && directory.ino === BigInt(inode));
  const path = join(area, 'payload');
  const file = await stat(path, {bigint: true});
  assert(file.isFile() && extent && file.size > 0n && file.size < BigInt(extent), 'rendezvous did not leave a partial payload');
  return {path, size: file.size, sealed};
}

async function rejectRunWhileMutationOwnsStore(db: DatabaseSync, process: ReturnType<typeof stoppedNative>,
  mutation: {namespace: string; key: string; revision: number}, run: () => Promise<CommandResult>) {
  try {
    // At the real Store unlock, the mutation's SQLite Write has returned.
    // The original flock remains held while the independent Run attempts entry.
    await waitForNativeSaveMarker(process, 'ACTQL_TEST_BEFORE_PUBLICATION_UNLOCK\n',
      Date.now() + 120_000, 'its Store unlock rendezvous');
    const point = db.prepare('SELECT revision FROM actql_records WHERE namespace = ? AND record_key = ?');
    const row = point.get(mutation.namespace, mutation.key);
    assert(row && Number(row.revision) > mutation.revision, 'the original mutation must be committed before Store unlock');
    const rows = runRows(db);
    refusal(await run());
    assert.deepEqual(runRows(db), rows, 'racing Run left no admission or index changes');
    assert(process.child.stdin);
    process.child.stdin.end('\n');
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
  runArgs: readonly string[], observeNative: Awaited<ReturnType<typeof observeNativeSave>>) {
  const db = new DatabaseSync(database, {readOnly: true});
  const known = db.prepare(resultMaterialKeys);
  const existing = new Set(known.all().map(row => String(row.record_key)));
  const sibling = observeNative.stage(binary, runArgs, true);
  try {
    const pending = await waitForStagedSave(db, project, sibling, existing, Date.now() + 120_000, true);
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

function cancellationProgram(rowCount = 160, resultCount = 6) {
  const names = Array.from({length: resultCount}, (_, index) => 'named_' + index);
  const program = {version: 'actql/0.1', id: 'cancel-mid-save', stages: [
    {id: 'main', inputs: {}, steps: [{values: {schema: {x: {type: 'string', nullable: false}},
      rows: Array.from({length: rowCount}, (_, index) => ({x: index.toString() + 'q'.repeat(280)}))}, as: 'items'}],
    results: {rows: {from: 'items', fields: ['x']}}},
  ], results: Object.fromEntries(names.map(name => [name, {from: {stage: 'main', result: 'rows'}}]))};
  return {names, program};
}

const sdkCancellationReplay = `
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
const [project, sourceDirectory, payloadDirectory, input, submission, mode, originalRef, journalPath] = process.argv.slice(1);
if (mode === 'produce') {
  const payloadRoot = fs.realpathSync(payloadDirectory) + '/';
  const {openSync, writeSync} = fs;
  let payload;
  fs.openSync = (path, ...args) => {
    const descriptor = openSync(path, ...args);
    if (typeof path === 'string' && path.startsWith(payloadRoot) &&
        /^alloc-[^/]+\\/payload$/u.test(path.slice(payloadRoot.length))) payload = descriptor;
    return descriptor;
  };
  fs.writeSync = (descriptor, ...args) => {
    if (descriptor === payload && typeof args[2] === 'number' && args[2] > 1)
      args[2] = Math.floor(args[2] / 2);
    const count = writeSync(descriptor, ...args);
    if (descriptor === payload && count > 0) {
      fs.writeSync = writeSync;
      syncBuiltinESMExports();
      writeSync(2, 'ACTQL_TEST_STAGING_WRITTEN\\n');
      fs.readSync(0, Buffer.alloc(1));
    }
    return count;
  };
  syncBuiltinESMExports();
}
const {open} = await import('@actql/node');
const starts = [];
const client = await open({stateDir: project, durability: 'durable', installation: {authorization: {
  observe(name, detail) {
    if (name === 'physical_start_reserved') starts.push(detail.ref);
  },
}}});
try {
  if (mode === 'observe-live') {
    const ref = JSON.parse(originalRef);
    const execution = await client.attach(ref);
    assert.deepEqual(execution.ref, ref);
    const before = await execution.status();
    // Opening and attaching may advance the durable clock before this comparison.
    const journal = new DatabaseSync(journalPath, {readOnly: true});
    const snapshot = ${reconcileJournalSnapshot.toString()};
    try {
      const rows = snapshot(journal);
      const after = await execution.reconcile();
      assert.deepEqual(snapshot(journal), rows, 'SDK reconcile changed the committed Journal or capacity');
      assert.deepEqual(starts, []);
      console.log(JSON.stringify({before, after}));
    } finally {journal.close();}
  } else {
    const submissionPath = join(sourceDirectory, submission);
    const submissionRef = mode === 'produce' ? client.newSubmission() :
      JSON.parse(fs.readFileSync(submissionPath, 'utf8'));
    if (mode === 'produce') fs.writeFileSync(submissionPath, JSON.stringify(submissionRef), {mode: 0o600, flag: 'wx'});
    const execution = await client.run(fs.readFileSync(join(sourceDirectory, input), 'utf8'), {
      format: 'json', submissionRef, attemptId: mode === 'produce' ? 'initial-save' : 'recover-save',
    });
    assert.equal(mode, 'replay', 'The original SDK save was allowed to finish');
    const observed = await client.lookupSubmission(submissionRef);
    assert.equal(observed.kind, 'ready');
    assert.deepEqual(execution.ref, observed.admission.ref);
    const state = await execution.status();
    assert.deepEqual(starts, []);
    console.log(JSON.stringify({ref: execution.ref, status: state.status, runId: state.run_id}));
  }
} finally {
  await client.close();
}`;

export async function runInstalledSaveCancellationReplay({root, consumer, binary, environment, prepare, run}: {
  root: string; consumer: string; binary: string; environment: NodeJS.ProcessEnv;
  prepare: (producer: 'cli' | 'sdk') => Promise<{
    root: string; sourceDirectory: string; journal: string; payloadDirectory: string; options: string[]; input: string;
  }>;
  run: (args: readonly string[], cwd: string) => Promise<CommandResult & {pid: number}>;
}) {
  const recover = async (producer: 'cli' | 'sdk') => {
    const {root: project, sourceDirectory, journal, payloadDirectory, options, input} = await prepare(producer);
    const submission = 'submission.json', reference = 'run-reference.json';
    const processes = new Set<number>();
    const distinct = (pid: number | undefined) => {
      assert(pid !== undefined && Number.isSafeInteger(pid) && pid > 0);
      assert(!processes.has(pid), 'Observe and recover the original Save in fresh processes');
      processes.add(pid);
    };
    const command = async (args: readonly string[]) => {
      const reply = await run([...options, ...args], project);
      distinct(reply.pid);
      return reply;
    };
    const runArgs = ['run', '--program-file', input, '--format', 'json', '--json', '--submission-ref-file', submission];
    const sdkArgs = (mode: 'produce' | 'replay' | 'observe-live') => ['--input-type=module', '-e',
      sdkCancellationReplay, project, sourceDirectory, payloadDirectory, input, submission, mode];
    const sdkObserve = (args: string[]) => {
      const child = spawnSync(process.execPath, args, {
        cwd: consumer, env: environment, encoding: 'utf8', timeout: 15_000,
      });
      assert.ifError(child.error);
      distinct(child.pid);
      return {pid: child.pid, value: json({code: child.status, signal: child.signal,
        stdout: child.stdout, stderr: child.stderr})};
    };
    let owner;
    if (producer === 'cli') {
      const original = await command(['new-submission', '--request-id', 'cancelled-save']);
      assert.equal(original.code, 0, original.stderr);
      await writeFile(join(sourceDirectory, submission), original.stdout, {mode: 0o600, flag: 'wx'});
      const observe = await observeNativeSave(project, environment, root, payloadDirectory, true);
      owner = observe.stage(binary, [...options, ...runArgs, '--operation-attempt-id', 'initial-save'], false);
    } else {
      owner = stoppedNative(process.execPath, sdkArgs('produce'), consumer, environment, true);
    }
    const database = new DatabaseSync(journal, {readOnly: true});
    try {
      const staged = await waitForStagedSave(database, project, owner, new Set(), Date.now() + 30_000, false, payloadDirectory);
      let liveReconcile: {pid: number; ref: RunReference; runId: string} | undefined;
      if (producer === 'cli') {
        const original = json(await command(['lookup-submission', '--submission-ref-file', submission])) as Lookup;
        await writeFile(join(sourceDirectory, reference), JSON.stringify(original.ref), {mode: 0o600, flag: 'wx'});
        const rows = runRows(database);
        const verifyStarts = observeFileStarts(database, false);
        const status = json(await command(['status', '--submission-ref-file', submission, '--ref-file', reference, '--json']));
        assert.equal(status.controlRevision, original.controlRevision);
        assert.equal(String(status.state.control?.revision), status.controlRevision);
        const observed = sdkObserve([...sdkArgs('observe-live'), JSON.stringify(original.ref), journal]);
        assert.notEqual(observed.pid, owner.child.pid);
        assertLiveReconciliation(status.state, observed.value.before);
        assertLiveReconciliation(observed.value.before, observed.value.after);
        assert.deepEqual(runRows(database), rows);
        verifyStarts();
        assert.equal(owner.child.exitCode, null);
        assert.equal(owner.child.signalCode, null);
        liveReconcile = {pid: observed.pid, ref: original.ref, runId: observed.value.after.run_id};
      }
      // The interrupted owner held the Local adoption lock. Its partial
      // Save survives the process and the next CLI must acquire that lock.
      assert.equal(owner.child.kill('SIGKILL'), true);
      assert.equal((await owner.completed).signal, 'SIGKILL');
      distinct(owner.child.pid);
      const verifyStarts = observeFileStarts(database, false);
      const lookup = ['lookup-submission', '--submission-ref-file', submission];
      const original = json(await command(lookup)) as Lookup;
      if (liveReconcile) {
        assert.deepEqual(original.ref, liveReconcile.ref);
        assert.equal(original.requestId, liveReconcile.runId);
      } else {
        await writeFile(join(sourceDirectory, reference), JSON.stringify(original.ref), {mode: 0o600, flag: 'wx'});
      }
      const selector = ['--submission-ref-file', submission, '--ref-file', reference];
      const cancellation = json(await command(['cancel', ...selector,
        '--expected-revision', original.controlRevision, '--cancel-id', 'cancelled-save',
        '--operation-attempt-id', 'cancel-original-save']));
      assert.equal(cancellation.action, 'accepted');
      assert.deepEqual(cancellation.ref, original.ref);
      const save = database.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'client_cancellable_save' AND record_key = ?");
      const held = save.get(original.ref.runDefinitionCid);
      assert(held, 'The cancelled Save must still need recovery');
      const partial = await stat(staged.path, {bigint: true});
      assert.equal(partial.size, staged.size);
      const status = ['status', ...selector, '--json'];
      const before = json(await command(status));
      assert.deepEqual(before.ref, original.ref);
      assert.equal(typeof before.state.run_id, 'string');
      assert(before.state.run_id.length > 0);
      assert.equal(before.state.status, 'needs_reconciliation');
      assert.equal(before.cancellation_requested, true);
      assert.equal(before.state.control?.physical_stop, 'unknown');
      assert.equal(BigInt(before.controlRevision), BigInt(original.controlRevision) + 1n);
      // Status can expose the missing owner, but only replay can retire the Save.
      assert.deepEqual(save.get(original.ref.runDefinitionCid), held);
      const retained = await stat(staged.path, {bigint: true});
      assert.deepEqual([retained.dev, retained.ino, retained.size], [partial.dev, partial.ino, partial.size]);
      verifyStarts();
      if (producer === 'cli') {
        const {value: replay} = sdkObserve(sdkArgs('replay'));
        assert.deepEqual(replay, {ref: original.ref, status: 'cancelled', runId: before.state.run_id});
      } else {
        const replay = json(await command([...runArgs, '--operation-attempt-id', 'recover-save']));
        assert.equal(replay.run_id, before.state.run_id);
        assert.equal(replay.status, 'cancelled');
      }
      const final = json(await command(status));
      assert.deepEqual(final.ref, original.ref);
      assert.equal(final.state.run_id, before.state.run_id);
      assert.equal(final.state.status, 'cancelled');
      assert.equal(final.cancellation_requested, true);
      assert.equal(final.state.control?.physical_stop, 'confirmed');
      assert.equal(BigInt(final.controlRevision), BigInt(before.controlRevision) + 1n);
      const observed = json(await command(status));
      assert.deepEqual(observed.ref, original.ref);
      assert.equal(observed.state.run_id, before.state.run_id);
      assert.equal(observed.state.status, 'cancelled');
      assert.equal(observed.cancellation_requested, true);
      assert.equal(observed.controlRevision, final.controlRevision);
      assert.deepEqual(observed.state.control, final.state.control);
      assert.equal(save.get(original.ref.runDefinitionCid), undefined);
      verifyStarts();
      const publications = database.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()!.count;
      assert.equal(publications, 0);
      await assert.rejects(stat(staged.path), {code: 'ENOENT'});
      console.log(`Installed ${producer.toUpperCase()} cancelled Save recovered by the other entry point`);
      return {
        case: `cancelled-save-from-${producer}`,
        outcome: 'passed' as const,
        producer,
        recovery: producer === 'cli' ? 'sdk' : 'cli',
        runId: final.state.run_id,
        status: final.state.status,
        physicalStop: final.state.control?.physical_stop,
        beforeRevision: String(before.controlRevision),
        finalRevision: String(final.controlRevision),
        additionalPhysicalStarts: 0,
        publications,
        stagedSaveRetired: true,
        liveReconcilePid: liveReconcile?.pid,
      };
    } finally {
      if (owner.child.exitCode === null && owner.child.signalCode === null) owner.child.kill('SIGKILL');
      await owner.completed;
      database.close();
    }
  };
  const cases: (Awaited<ReturnType<typeof recover>> | {case: string; outcome: 'failed'})[] = [];
  const failures: Error[] = [];
  for (const producer of ['cli', 'sdk'] as const) {
    try {
      cases.push(await recover(producer));
    } catch (cause) {
      const name = `cancelled-save-from-${producer}`;
      cases.push({case: name, outcome: 'failed'});
      failures.push(new Error(name, {cause}));
    }
  }
  return {cases, failures};
}

export async function runNativeSaveAfterSealCancellationScenario({root, binary, environment, run}: {
  root: string; binary: string; environment: NodeJS.ProcessEnv;
  run: (args: readonly string[], cwd: string) => Promise<CommandResult>;
}) {
  const project = join(root, 'native-save-cancel-after-seal');
  const installation = await run(['init', '--template', 'deal-review-mock', project], root);
  assert.equal(installation.signal, null, installation.stderr);
  assert.equal(installation.code, 0, installation.stderr);
  const {names, program} = cancellationProgram(160, 2);
  await writeFile(join(project, 'cancel-sealed.json'), JSON.stringify(program), {mode: 0o600, flag: 'wx'});
  const observe = await observeNativeSave(project, environment, root);
  const db = new DatabaseSync(join(project, '.actql', 'state', 'client.sqlite3'), {readOnly: true});
  const initialReservations = db.prepare("SELECT * FROM actql_capacity WHERE namespace = 'publication_payload' ORDER BY reservation_key").all();
  const owner = observe.stage(binary, ['run', 'cancel-sealed.json', '--format', 'json', '--json'], true, false, true);
  try {
    const staged = await waitForStagedSave(db, project, owner, new Set(), Date.now() + 120_000, true);
    const sealed = staged.sealed[0]!;
    const sealedSize = (await stat(sealed.path)).size;
    assert(sealedSize > Number(staged.size));
    assert(db.prepare("SELECT reservation_key FROM actql_capacity WHERE namespace = 'publication_payload'").all().length > 0);
    const indexes = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_run_id_index'").all();
    assert.equal(indexes.length, 1);
    await writeFile(join(project, 'sealed-submission.json'), asBody(indexes[0]!.body));
    const submission = ['--submission-ref-file', 'sealed-submission.json'];
    const found = json(await run(['--mode', 'local', 'lookup-submission', ...submission], project)) as Lookup;
    await writeFile(join(project, 'sealed-run.json'), JSON.stringify(found.ref));
    const selector = [...submission, '--ref-file', 'sealed-run.json'];
    const cancel = json(await run(['--mode', 'local', 'cancel', ...selector,
      '--expected-revision', found.controlRevision, '--cancel-id', 'cancel-after-seal',
      '--operation-attempt-id', 'cancel-after-seal-attempt'], project));
    assert.equal(cancel.action, 'accepted');
    owner.child.stdin!.end('\n');
    const stopped = await owner.completed;
    assert.equal(json(stopped).status, 'cancelled');
    assert.doesNotMatch(stopped.stderr, /ACTQL_TEST_SEALED_RESULT_READ/u);
    assert.equal(db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()!.count, 0);
    assert.equal(db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'publication_result_staging'").get()!.count, 0);
    const retired = db.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'publication_payload'").all();
    assert.equal(retired.length, 1);
    assert.equal(retired[0]!.record_key, sealed.key);
    assert.equal(JSON.parse(Buffer.from(asBody(retired[0]!.body)).toString()).state, 'reclaimed');
    assert.deepEqual(db.prepare("SELECT * FROM actql_capacity WHERE namespace = 'publication_payload' ORDER BY reservation_key").all(), initialReservations);
    await assert.rejects(stat(sealed.path), {code: 'ENOENT'});
    await assert.rejects(stat(staged.path), {code: 'ENOENT'});
    for (const name of names) {
      const result = await run(['result', found.requestId, '--result', name, '--format', 'jsonl'], project);
      assert.equal(result.code, 1, result.stderr);
      assert.equal(result.stdout, '');
    }
    return {sealedSize, stagedBytes: Number(staged.size)};
  } finally {
    db.close();
    if (owner.child.exitCode === null && owner.child.signalCode === null) owner.child.kill('SIGKILL');
    await owner.completed;
  }
}

export async function runNativeAtomicPublicationCrashScenario({root, binary, environment, run}: {
  root: string; binary: string; environment: NodeJS.ProcessEnv;
  run: (args: readonly string[], cwd: string) => Promise<CommandResult>;
}) {
  const project = join(root, 'native-publication-commit-reopen');
  const installation = await run(['init', '--template', 'deal-review-mock', project], root);
  assert.equal(installation.signal, null, installation.stderr);
  assert.equal(installation.code, 0, installation.stderr);
  const rows = 16;
  const {names, program} = cancellationProgram(rows, 1);
  await writeFile(join(project, 'atomic-publication.json'), JSON.stringify(program), {mode: 0o600, flag: 'wx'});
  const db = new DatabaseSync(join(project, '.actql', 'state', 'client.sqlite3'), {readOnly: true});
  const owner = stoppedNative(binary, ['run', 'atomic-publication.json', '--format', 'json', '--json'], project, {
    ...environment, ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: 'publication-commit-race',
  });
  try {
    const marker = 'ACTQL_NATIVE_PUBLICATION_COMMITTED\n';
    const deadline = Date.now() + 120_000;
    while (!owner.stderrText().includes(marker) && owner.child.exitCode === null &&
        owner.child.signalCode === null && Date.now() < deadline) await pause(2);
    assert(owner.stderrText().includes(marker), owner.stderrText());
    assert.equal(db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()!.count, 1);
    const submitted = db.prepare("SELECT revision, body FROM actql_records WHERE namespace = 'client_submitted_intents'");
    const readSubmitted = () => {
      const entries = submitted.all();
      assert.equal(entries.length, 1);
      const {body, revision} = entries[0]!;
      assert(typeof revision === 'number');
      const original = JSON.parse(Buffer.from(asBody(body)).toString());
      return {revision, runStateOriginal: original.run_state_original};
    };
    const committed = readSubmitted();
    const terminal = JSON.parse(committed.runStateOriginal);
    assert.equal(JSON.parse(terminal.state).status, 'succeeded');
    const indexes = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_run_id_index'").all();
    assert.equal(indexes.length, 1);
    await writeFile(join(project, 'committed-submission.json'), asBody(indexes[0]!.body));
    assert(owner.child.kill('SIGKILL'));
    const stopped = await owner.completed;
    assert.equal(stopped.signal, 'SIGKILL');
    assert.equal(stopped.stdout, '', 'the publishing command died before acknowledgement');
    const found = json(await run(['--mode', 'local', 'lookup-submission',
      '--submission-ref-file', 'committed-submission.json'], project)) as Lookup;
    const afterLookup = readSubmitted();
    assert.equal(afterLookup.runStateOriginal, committed.runStateOriginal,
      'reopening and locating the Run must preserve the original terminal');
    assert(afterLookup.revision >= committed.revision, 'the submitted revision must not roll back during lookup');
    const resultArgs = ['result', found.requestId, '--result', names[0]!, '--format', 'jsonl'];
    const result = await run(resultArgs, project);
    assert.equal(result.signal, null, result.stderr);
    assert.equal(result.code, 0, result.stderr);
    const reopened = await run(resultArgs, project);
    assert.equal(reopened.signal, null, reopened.stderr);
    assert.equal(reopened.code, 0, reopened.stderr);
    assert.equal(reopened.stdout, result.stdout);
    const lines = result.stdout.trimEnd().split('\n');
    assert.equal(lines.length, rows);
    for (const [index, line] of lines.entries()) {
      assert.deepEqual(JSON.parse(line), {x: index.toString() + 'q'.repeat(280)});
    }
    const afterReads = readSubmitted();
    assert.equal(afterReads.runStateOriginal, committed.runStateOriginal,
      'repeated result reads must preserve the original terminal');
    assert(afterReads.revision >= afterLookup.revision, 'the submitted revision must not roll back during reads');
    const status = json(await run(['status', found.requestId, '--json'], project));
    assert.equal(status.status, 'succeeded');
    // Status can refresh availability. It must preserve the committed identity and manifest.
    const refreshed = readSubmitted();
    assert(refreshed.revision >= afterReads.revision, 'refreshing availability must not roll back the submitted revision');
    const refreshedTerminal = JSON.parse(refreshed.runStateOriginal);
    assert.equal(refreshedTerminal.run_definition_cid, terminal.run_definition_cid);
    assert.equal(refreshedTerminal.manifest, terminal.manifest);
    assert.equal(JSON.parse(refreshedTerminal.state).status, 'succeeded');
    assert.equal(db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()!.count, 1);
    return {rows, published: 1};
  } finally {
    db.close();
    if (owner.child.exitCode === null && owner.child.signalCode === null) owner.child.kill('SIGKILL');
    await owner.completed;
  }
}

export async function runNativeSaveBeforeAllocationCancellationScenario({root, binary, environment, run,
  headerRace = false, ordinaryProject = false}: {
  root: string; binary: string; environment: NodeJS.ProcessEnv;
  run: (args: readonly string[], cwd: string) => Promise<CommandResult>;
  headerRace?: boolean; ordinaryProject?: boolean;
}) {
  const project = join(root, ordinaryProject ? 'ordinary-save-cancel-after-header'
    : headerRace ? 'native-save-cancel-after-header' : 'native-save-cancel-before-allocation');
  const template = ordinaryProject ? [] : ['--template', 'deal-review-mock'];
  const installation = await run(['init', ...template, project], root);
  assert.equal(installation.signal, null, installation.stderr);
  assert.equal(installation.code, 0, installation.stderr);
  const {names, program} = cancellationProgram();
  return assertNativeSaveBeforeAllocationCancellation({project, binary, environment, run, names, program, headerRace});
}

async function assertNativeSaveBeforeAllocationCancellation({project, binary, environment, run,
  names, program, headerRace}: {
  project: string; binary: string; environment: NodeJS.ProcessEnv;
  run: (args: readonly string[], cwd: string) => Promise<CommandResult>;
  names: readonly string[]; program: unknown; headerRace: boolean;
}) {
  const command = (args: readonly string[]) => run(args, project);
  const input = 'cancel-save.json', submission = 'original-submission.json', reference = 'original-run.json';
  await writeFile(join(project, input), JSON.stringify(program), {mode: 0o600, flag: 'wx'});
  const args = ['run', input, '--format', 'json', '--json'];
  const database = join(project, '.actql', 'state', 'client.sqlite3');
  const db = new DatabaseSync(database, {readOnly: true});
  const writes = db.prepare(`SELECT count(*) AS count FROM (${resultMaterialKeys})`);
  const mark = db.prepare("SELECT revision, record_key FROM actql_records WHERE namespace = 'client_cancellable_save'");
  // A journal reader can still see revision zero while the writer is in an
  // uncommitted allocation transaction. Park after the probe SELECT instead,
  // before opening the checked snapshot or taking an allocation Write.
  const saving = stoppedNative(binary, args, project, {...environment,
    ACTQL_NATIVE_TIMINGS: '1', ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: 'save-header-race',
  }, true);
  try {
    const deadline = Date.now() + 120_000;
    let entry;
    while (Date.now() < deadline && saving.child.exitCode === null && saving.child.signalCode === null) {
      if (saving.stderrText().includes('ACTQL_NATIVE_SAVE_HEADER_PROBED\n')) {
        entry = mark.get();
        break;
      }
      await pause(1);
    }
    assert(entry && typeof entry.record_key === 'string' && entry.revision === 0,
      'a cancellable save must retain its original entry before the first allocation');
    assert.equal(writes.get()!.count, 0);
    const verifyStarts = observeFileStarts(db, true);
    const indexes = db.prepare("SELECT body FROM actql_records WHERE namespace = 'client_run_id_index'").all();
    assert.equal(indexes.length, 1);
    await writeFile(join(project, submission), asBody(indexes[0]!.body), {mode: 0o600, flag: 'wx'});
    const found = json(await command(['--mode', 'local', 'lookup-submission', '--submission-ref-file', submission])) as Lookup;
    assert.equal(found.ref.runDefinitionCid, entry.record_key);
    await writeFile(join(project, reference), JSON.stringify(found.ref), {mode: 0o600, flag: 'wx'});
    const selector = ['--submission-ref-file', submission, '--ref-file', reference];
    const cancellationArgs = [...selector, '--expected-revision', found.controlRevision,
      '--cancel-id', 'before-first-reservation'];
    const cancel = await command(['--mode', 'local', 'cancel', ...cancellationArgs,
      '--operation-attempt-id', 'cancel-before-first-reservation']);
    const accepted = json(cancel);
    assert.equal(accepted.action, 'accepted');
    assert.deepEqual(accepted.ref, found.ref);
    const lookup = await command(['--mode', 'local', 'lookup-cancellation', ...cancellationArgs]);
    const observed = json(lookup);
    assert.equal(observed.action, 'accepted');
    assert.deepEqual(observed.cancelRef, accepted.cancelRef);
    assert(saving.child.pid && cancel.pid && lookup.pid);
    assert.equal(new Set([saving.child.pid, cancel.pid, lookup.pid]).size, 3);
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
    assert.deepEqual(final.ref, found.ref);
    assert.equal(final.state.run_id, found.requestId);
    assert.equal(final.state.status, 'cancelled');
    assert.equal(final.cancellation_requested, true);
    assert.equal(final.state.control?.physical_stop, 'confirmed');
    assert.equal(final.state.result_available, false);
    assert.deepEqual(Object.keys(final.state.result_availability).sort(), names);
    assert.equal(writes.get()!.count, 0);
    assert.equal(mark.get(), undefined, 'the terminal Write must retire the save entry');
    assert.equal(db.prepare("SELECT count(*) AS count FROM actql_records WHERE namespace = 'public_index'").get()!.count, 0);
    verifyStarts();
    return {mode: headerRace ? 'header-race' : 'before-allocation', allocations: 0, results: names.length,
      runId: final.state.run_id, savePid: saving.child.pid, cancelPid: cancel.pid, lookupPid: lookup.pid};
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
  const retainedSubmission = 'previously-published-submission.json';
  let retainedResult: string[] | undefined;
  if (crash) {
    // The previous Run uses the exact same Program, with its own Run ID and
    // material generations. Reading one of its Results fills a real pipe.
    const retained = json(await command(runArgs));
    assert.equal(retained.status, 'succeeded');
    retainedResult = ['result', retained.run_id, '--result', names[0]!, '--format', 'jsonl'];
    const journal = new DatabaseSync(join(project, '.actql', 'state', 'client.sqlite3'), {readOnly: true});
    try {
      const rows = journal.prepare("SELECT body FROM actql_records WHERE namespace = 'client_run_id_index'").all();
      assert.equal(rows.length, 1);
      await writeFile(join(project, retainedSubmission), asBody(rows[0]!.body), {mode: 0o600, flag: 'wx'});
    } finally {journal.close();}
    const saved = json(await command(['--mode', 'local', 'lookup-submission',
      '--submission-ref-file', retainedSubmission])) as Lookup;
    assert.equal(saved.requestId, retained.run_id);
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
  const observeNative = await observeNativeSave(project, environment, root);
  const sibling = crash ? await leaveUnpublishedSibling(project, database, binary, runArgs, observeNative) : undefined;
  const db = new DatabaseSync(database, {readOnly: true});
  const initial = db.prepare(resultMaterialKeys).all();
  const existing = new Set(initial.map(row => String(row.record_key)));
  const indexes = db.prepare("SELECT record_key, body FROM actql_records WHERE namespace = 'client_run_id_index'");
  const existingIndexes = new Set(indexes.all().map(row => row.record_key));
  const initialRuns = db.prepare("SELECT record_key, revision FROM actql_records WHERE namespace = 'client_runs'").all();
  const initialRunKeys = new Set(initialRuns.map(row => String(row.record_key)));
  const earlierRows = runRows(db);
  const earlierKeys = new Set(earlierRows.map(row => JSON.stringify([row.namespace, row.record_key])));
  const checkpointRow = waiting ? initialRuns[0] : undefined;
  const original = observeNative.stage(binary, runArgs, crash, !crash);
  const deadline = Date.now() + 120_000;
  try {
    if (!crash) {
      await waitForUnboundRun(db, original, initialRunKeys, deadline);
      const pending = runRows(db);
      refusal(await command(runArgs));
      assert.deepEqual(runRows(db), pending, 'racing CLI admitted a Run before the owning Store was bound');
      assert(original.child.stdin);
      original.child.stdin.write('\n');
    }
    const payload = await waitForStagedSave(db, project, original, existing, deadline, crash);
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
      const beforeReplay = runRows(db);
      const retainedReplay = json(await command([...runArgs, '--submission-ref-file', retainedSubmission,
        '--operation-attempt-id', 'replay-published-sibling']));
      assert.equal(retainedReplay.run_id, retainedResult[1]);
      assert.equal(retainedReplay.status, 'succeeded');
      assert.equal(retainedReplay.control?.physical_stop, 'confirmed');
      assert.deepEqual(runRows(db), beforeReplay);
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
    const committed = reconcileJournalSnapshot(db);
    const live = json(await command(['--mode', 'local', 'reconcile', '--ref-file', reference, '--json']));
    assert.deepEqual(reconcileJournalSnapshot(db), committed, 'CLI reconcile changed the committed Journal or capacity');
    assert.equal(String(before.state.control?.revision), before.controlRevision);
    assertLiveReconciliation(before.state, live);
    assert.deepEqual(await status(), before);
    assert.equal(original.child.exitCode, null);
    assert.equal(original.child.signalCode, null);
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
      assert.deepEqual(await status(), before);
      // Lookup still needs to confirm the durable epoch watermark.
      const lookedUp = await command(lookupArgs);
      assert.equal(lookedUp.signal, null, lookedUp.stderr);
      assert.equal(lookedUp.code, 1, lookedUp.stderr);
      assert.equal(lookedUp.stdout, '');
      assert.match(lookedUp.stderr, /LocalSubmissionLookupUnavailable/u);
      assert.deepEqual(runRows(db), initialRows, 'the observer sees only the committed rows');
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
    assert.equal(accepted.state.control?.physical_stop, 'unknown');
    assert.equal(BigInt(accepted.controlRevision), BigInt(before.controlRevision) + 1n);
    if (crash) assert(original.child.kill('SIGKILL'));
    else {
      assert(original.child.stdin);
      original.child.stdin.end('\n');
    }
    const stopped = await original.completed;
    if (crash) {
      assert.equal(stopped.signal, 'SIGKILL');
      const interrupted = await status();
      assert.deepEqual(interrupted, {
        ...accepted,
        state: {...accepted.state, status: 'needs_reconciliation',
          next_action: {kind: 'reconcile_run', reason: 'execution_unknown'}},
      });
      assert.equal((await stat(payload.path, {bigint: true})).size, payload.size);
      assert(payload.sealed.length > 0);
      for (const {path} of payload.sealed) assert((await stat(path)).isFile());
      assert(retainedResult && retainedFiles && sibling);
      const retainedNames = retainedFiles.map(file => file.name);
      // The reader holds a delivery fence for its original Result. Recovery
      // can take the writer lock for the cancelled Run while stdout is blocked.
      const sealed = payload.sealed[0]!;
      assert((await stat(sealed.path)).isFile());
      const row = db.prepare("SELECT revision FROM actql_records WHERE namespace = 'publication_payload' AND record_key = ?").get(sealed.key);
      assert(row);
      const retainedOutput = await withBlockedNamedResult(binary, retainedResult, project, environment, async () => {
        const recovery = observeNative.beforeStoreUnlock(binary, retry);
        const recovered = await rejectRunWhileMutationOwnsStore(db, recovery,
          {namespace: 'publication_payload', key: sealed.key, revision: Number(row.revision)}, () => command(runArgs));
        assert.equal(recovered.status, 'cancelled');
        assert.deepEqual(runRows(db).filter(row => earlierKeys.has(JSON.stringify([row.namespace, row.record_key]))),
          earlierRows, 'recovery changed an older Run, Submission or public index');
        assert.deepEqual(await physicalResultFiles(project, retainedNames), retainedFiles);
      });
      const lines = retainedOutput.trimEnd().split('\n');
      assert.equal(lines.length, retainedRowCount);
      for (const [index, line] of lines.entries()) {
        assert.deepEqual(JSON.parse(line), {x: index.toString() + 'q'.repeat(280)});
      }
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
    assert.equal(final.state.control?.physical_stop, 'confirmed');
    assert.equal(BigInt(final.controlRevision), BigInt(accepted.controlRevision) + 1n);
    assert.deepEqual(await status(), final);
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
      const approval = await rejectRunWhileMutationOwnsStore(db, observeNative.beforeStoreUnlock(binary, approvalArgs),
        {namespace: 'client_runs', key: String(checkpointRow.record_key), revision: Number(checkpointRow.revision)},
        () => command(runArgs));
      assert.equal(approval.status, 'succeeded');
      const beforeLost = new Set(db.prepare("SELECT record_key FROM actql_records WHERE namespace = 'client_runs'")
        .all().map(row => String(row.record_key)));
      const lockPath = join(project, '.actql', 'results', '.actql-publication.lock');
      const lockBefore = await stat(lockPath, {bigint: true});
      const unbound = observeNative.stage(binary, runArgs, false, true);
      try {
        const key = await waitForUnboundRun(db, unbound, beforeLost, Date.now() + 120_000);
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

// The pipe is open only after the installed binary completed an incomplete
// kernel advance (or built the actual export bridge). The independent CLI
// commits cancellation on the regular Local connection before releasing it.
export async function runNativeFileCurrentnessScenarios({root, binary, environment, run}: {
  root: string; binary: string; environment: NodeJS.ProcessEnv;
  run: (args: readonly string[], cwd: string) => Promise<CommandResult>;
}) {
  const reports = [];
  const fixture = await readFile(new URL('./fixtures/native-file-task-boundary.json', import.meta.url), 'utf8');
  for (const caseName of ['whole-file', 'whole-set', 'export', 'acquisition', 'save-header', 'large-csv-acquisition'] as const) {
    const project = join(root, 'file-currentness-' + caseName);
    const large = caseName === 'large-csv-acquisition';
    const acquiring = caseName === 'acquisition' || large;
    const init = await run(['init', '--template', large ? 'source-free' : 'churn-risk-mock', project], root);
    assert.equal(init.signal, null, init.stderr);
    assert.equal(init.code, 0, init.stderr);
    const program = JSON.parse(large ? fixture.replaceAll('account_id', 'payload') : fixture);
    const shortProgram = caseName === 'export' || caseName === 'save-header';
    if (shortProgram) {
      // Keep the real two-stage capture/compute route and its Named Result.
      // The stop cases use the longer chain to expose a kernel yield.
      program.stages.length = 2;
      program.results.answer.from.stage = 'main';
    }
    // Preserve the admitted file's schema and read policy. The retained
    // input is a real expanded Project file rather than a fixture driver.
    const path = join(project, large ? 'data/records.csv' : 'mock/data.json');
    let source: string;
    let count: number;
    if (large) {
      count = 6000;
      source = generatedProjectCsvRows(count, 520).body;
      assert.equal(Buffer.byteLength(source), 3_166_905);
      await mkdir(join(project, 'data'), {recursive: true, mode: 0o700});
      await Promise.all([
        writeFile(join(project, 'actql.config.json'), canonicalText({version: 'actql-config/0.1',
          connectors: './connectors.json', model_tasks: './model-tasks.json', state_dir: './.actql'})),
        writeFile(join(project, 'connectors.json'), canonicalText({version: 'actql-connectors/0.1', connections: {
          local: {connector: 'local', root: './data', tables: {
            records: {path: 'records.csv', columns: {id: 'int64', payload: 'string', tag: 'int64'}, key: ['id']},
          }},
        }})),
        writeFile(join(project, 'model-tasks.json'), canonicalText({
          version: 'actql-model-tasks/0.1', tasks: {}, providers: {},
        })),
      ]);
      program.stages[0].inputs.records = {connector: 'local', resource: 'records', view: 'records'};
    } else {
      const data = JSON.parse(await readFile(path, 'utf8'));
      const table = data.snowflake.usage_30d;
      count = shortProgram ? table.rows.length : 24;
      const seed = table.rows;
      table.rows = Array.from({length: count}, (_, index) => ({
        ...seed[index % seed.length],
        account_id: index < seed.length ? seed[index].account_id
          : 'account-' + '-'.repeat(512) + String(count - index).padStart(3, '0'),
      }));
      source = JSON.stringify(data);
    }
    const file = 'file-currentness.json';
    if (caseName === 'whole-set') {
      const second = structuredClone(program.stages[0]);
      second.id = 'capture_second';
      second.inputs.records.connector = 'salesforce';
      second.inputs.records.resource = 'Account';
      second.steps[0].select = ['id'];
      second.results.rows.fields = ['id'];
      const main = program.stages[1];
      main.inputs.accounts = {result: {stage: second.id, result: 'rows'}};
      main.steps = [{from: 'records', join: {with: 'accounts', kind: 'inner',
        on: [{left: 'account_id', right: 'id'}], max_output_rows: count,
        select: {account_id: 'left.account_id'}}, as: 'matched'},
      {...main.steps.at(-1), from: 'matched'}];
      program.stages.splice(1, 0, second);
    }
    if (!shortProgram && !large) {
      const main = program.stages.find((stage: {id: string}) => stage.id === 'main');
      for (const step of main.steps) {
        if (step.from === 'records') step.from = 'ordered';
      }
      main.steps.unshift({from: 'records', sort: [{account_id: 'asc'}], as: 'ordered'});
    }
    await writeFile(path, source);
    if (large) json(await run(['adopt', '--json'], project));
    await writeFile(join(project, file), JSON.stringify(program), {mode: 0o600, flag: 'wx'});
    const {report} = json(await run(['check', file, '--format', 'json', '--json'], project));
    assert.equal(report.runnable.verdict, 'yes');
    if (caseName === 'save-header') {
      const saved = await assertNativeSaveBeforeAllocationCancellation({project, binary, environment, run,
        names: Object.keys(program.results).sort(), program, headerRace: true});
      assert.deepEqual(await readFile(path, 'utf8'), source);
      const report = {caseName, ...saved};
      console.log('ACTQL_NATIVE_FILE_CURRENTNESS ' + JSON.stringify(report));
      reports.push(report);
      continue;
    }
    const database = new DatabaseSync(join(project, '.actql', 'state', 'client.sqlite3'), {readOnly: true});
    const observation = caseName === 'whole-file' ? await watchFileAcquisition(path) : undefined;
    const child = stoppedNative(binary, ['run', file, '--format', 'json', '--json'], project, {
      ...environment, ACTQL_NATIVE_TIMINGS: '1',
      ACTQL_NATIVE_ACCEPTANCE_OBSERVATIONS: caseName === 'export' ? 'file-export-race'
        : acquiring ? 'file-acquisition-race' : 'file-compute-race',
    }, true);
    const originalResults = () => database.prepare(
      "SELECT namespace FROM actql_records WHERE namespace IN ('client_cancellable_save','publication_payload','public_index')",
    ).all();
    try {
      const phase = caseName === 'export' ? 'ACTQL_NATIVE_FILE_EXPORT_BUILT'
        : acquiring ? 'ACTQL_NATIVE_FILE_ACQUISITION_PROGRESS'
        : 'ACTQL_NATIVE_WHOLE_SET_COMPUTE';
      const deadline = Date.now() + 30_000;
      while (child.child.exitCode === null && child.child.signalCode === null &&
          !child.stderrText().includes(phase + '\n') && Date.now() < deadline) await pause(2);
      assert(child.stderrText().includes(phase + '\n'), child.stderrText() || 'Physical File Work did not reach ' + phase);
      assert.equal(child.child.exitCode, null);
      assert.deepEqual(originalResults(), []);
      await observation?.atCompute();
      const verifyStarts = observeFileStarts(database, acquiring);
      const indexes = database.prepare("SELECT body FROM actql_records WHERE namespace = 'client_run_id_index'").all();
      assert.equal(indexes.length, 1);
      const submission = 'original-submission.json', reference = 'original-run.json';
      await writeFile(join(project, submission), asBody(indexes[0]!.body), {mode: 0o600, flag: 'wx'});
      const command = (args: string[]) => run(['--mode', 'local', ...args], project);
      const original = json(await command(['lookup-submission', '--submission-ref-file', submission])) as Lookup;
      await writeFile(join(project, reference), JSON.stringify(original.ref), {mode: 0o600, flag: 'wx'});
      const selector = ['--submission-ref-file', submission, '--ref-file', reference];
      const requestedAt = performance.now();
      const cancellation = await command(['cancel', ...selector, '--expected-revision', original.controlRevision,
        '--cancel-id', 'cancel-file-original', '--operation-attempt-id', 'cancel-file-original-attempt']);
      const cancel = json(cancellation);
      assert.equal(cancel.action, 'accepted');
      assert.deepEqual(cancel.ref, original.ref);
      assert.equal(child.child.exitCode, null, 'Cancellation acceptance precedes the Work acknowledgement');
      const acceptedAt = performance.now();
      const ack = caseName === 'export' ? 'ACTQL_NATIVE_FILE_EXPORT_CLOSED' : 'ACTQL_NATIVE_FILE_STOP_ACK';
      let acknowledgedAt: number | undefined;
      child.child.stderr!.on('data', () => {
        if (acknowledgedAt === undefined && child.stderrText().includes(ack + '\n')) {
          acknowledgedAt = performance.now();
        }
      });
      child.child.stdin!.end('\n');
      const stopped = await Promise.race([child.completed, pause(30_000, undefined, {ref: false}).then(() => {
        assert.fail('Physical File Work did not close: ' + child.stderrText());
      })]);
      assert.equal(stopped.signal, null, stopped.stderr);
      assert.doesNotMatch(stopped.stderr, /CleanupPending|CleanupFailed/u);
      const outcome = json(stopped);
      assert.equal(outcome.status, 'cancelled');
      assert.equal(outcome.control.cancellation_requested, true);
      assert.equal(outcome.control.physical_stop, 'confirmed');
      assert.equal(outcome.result_available, false);
      assert.equal(outcome.result_availability.answer.reason, 'not_published');
      assert.equal(stopped.stderr.split('\n').filter(line => line === ack).length, 1, stopped.stderr);
      assert(acknowledgedAt !== undefined, stopped.stderr);
      const status = await command(['status', ...selector, '--json']);
      const saved = json(status);
      assert(child.child.pid && cancellation.pid && status.pid);
      assert.equal(new Set([child.child.pid, cancellation.pid, status.pid]).size, 3);
      assert.deepEqual(saved.ref, original.ref);
      assert.equal(saved.state.run_id, original.requestId);
      assert.equal(saved.cancellation_requested, true);
      assert.equal(saved.state.status, 'cancelled', JSON.stringify(saved.state.control));
      assert.equal(saved.state.control?.physical_stop, 'confirmed');
      assert.equal(saved.state.result_available, false);
      assert.equal(saved.state.result_availability.answer.reason, 'not_published');
      verifyStarts();
      if (large) {
        const positions = assertProjectCsvSourcesHaveNoBodies(database, original.ref.runDefinitionCid);
        assert.deepEqual(positions.map(position => position[3]), ['started_unconfirmed']);
      }
      assert.deepEqual(originalResults(), [], 'The revoked execution did not enter the Save or publish a Result');
      await observation?.verify();
      assert.deepEqual(await readFile(path, 'utf8'), source);
      const report = {caseName, sourceRows: count, sourceBytes: Buffer.byteLength(source), stoppedAndReturned: true,
        requestToAcknowledgedCloseMs: acknowledgedAt - requestedAt, acceptedToAcknowledgedCloseMs: acknowledgedAt - acceptedAt,
        saved: false};
      console.log('ACTQL_NATIVE_FILE_CURRENTNESS ' + JSON.stringify(report));
      reports.push(report);
    } finally {
      database.close();
      if (child.child.exitCode === null && child.child.signalCode === null) child.child.kill('SIGKILL');
      await child.completed;
      await observation?.close();
    }
  }
  return reports;
}
