import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import type {DatabaseSync} from 'node:sqlite';

// Watch the actual input inode across processes. The producer's read is
// the positive control. Drain it only while Compute is blocked on its pipe.
const observeReads = String.raw`
import ctypes, os, sys
libc = ctypes.CDLL(None, use_errno=True)
fd = libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
path = os.fsencode(sys.argv[1])
IN_ACCESS, IN_OPEN, IN_DELETE_SELF, IN_MOVE_SELF = 1, 32, 1024, 2048
original = libc.inotify_add_watch(fd, path, IN_ACCESS)
if original < 0:
    raise OSError(ctypes.get_errno(), "cannot observe File input")
os.write(1, b"+")
if not sys.stdin.readline():
    sys.exit(0)
try:
    os.read(fd, 65536)
except BlockingIOError:
    raise RuntimeError("missing original File read")
if libc.inotify_add_watch(fd, path, IN_ACCESS | IN_OPEN | IN_DELETE_SELF | IN_MOVE_SELF) != original:
    raise RuntimeError("lost the original File watch")
os.write(1, b"+")
sys.stdin.read()
try:
    os.read(fd, 65536)
except BlockingIOError:
    sys.exit(0)
raise RuntimeError("File reopened, read or replaced after Compute began")
`;

export async function watchFileAcquisition(path: string) {
  if (process.platform !== 'linux') return;
  const watcher = spawn('python3', ['-c', observeReads, path], {stdio: ['pipe', 'pipe', 'inherit']});
  const completed = once(watcher, 'close');
  async function expectReady(phase: string) {
    const [marker] = await Promise.race([once(watcher.stdout, 'data'),
      completed.then(() => assert.fail('File observer exited before ' + phase))]);
    assert.equal(marker.toString(), '+');
  }
  async function close() {
    if (!watcher.stdin.writableEnded) watcher.stdin.end();
    return completed;
  }
  await expectReady('acquisition');
  return {
    close,
    async atCompute() {
      watcher.stdin.write('\n');
      await expectReady('cancellation');
    },
    async verify() {
      const [code, signal] = await close();
      assert.equal(signal, null);
      assert.equal(code, 0, 'File acquisition must not repeat on cancellation or cold status');
    },
  };
}

// The Run's cancellation state may change. Its start, and the task attempts
// already selected by the time Compute yields, must remain the originals.
export function observeFileStarts(database: DatabaseSync, acquiring: boolean) {
  const runs = database.prepare(`SELECT record_key, typeof(body) AS storage,
      json_type(CAST(body AS TEXT), '$.physical_start_claimed') AS started
    FROM actql_records WHERE namespace = 'client_runs'`);
  const attempts = database.prepare(`SELECT record_key, revision, body FROM actql_records
    WHERE namespace = 'client_run_execution_decisions' ORDER BY record_key`);
  const started = runs.all(), original = attempts.all();
  assert.equal(started.length, 1);
  assert.equal(started[0]!.storage, 'blob');
  assert.equal(started[0]!.started, 'true');
  // The acquisition barrier can precede selection of the first task.
  if (!acquiring) assert(original.length > 0, 'Compute must have an execution decision');
  return () => {
    assert.deepEqual(runs.all(), started, 'Only the original Run may own a start');
    assert.deepEqual(attempts.all(), original, 'Cancellation must not start another task attempt');
  };
}
