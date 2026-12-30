import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {once} from 'node:events';

export async function withHeldNativePublicationLock<T>(path: string, observe: () => Promise<T>): Promise<T> {
  const holder = spawn('python3', ['-c',
    'import fcntl, sys; lock = open(sys.argv[1]); fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB); print("held", flush=True); sys.stdin.buffer.read(1)',
    path], {stdio: ['pipe', 'pipe', 'inherit']});
  const closed = once(holder, 'close');
  try {
    const [held] = await Promise.race([once(holder.stdout, 'data'), closed]);
    assert.equal(String(held).trim(), 'held');
    const value = await observe();
    assert.equal(holder.exitCode, null);
    return value;
  } finally {
    holder.stdin.end();
    const [code, signal] = await closed;
    assert.equal(signal, null);
    assert.equal(code, 0);
  }
}
