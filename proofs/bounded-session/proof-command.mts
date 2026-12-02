import {spawn, type ChildProcessWithoutNullStreams} from 'node:child_process';

type ProofCommandOptions = {
  cwd?: string | URL;
  input?: string | Uint8Array;
  env?: NodeJS.ProcessEnv;
  maxBuffer?: number;
  timeout?: number;
};

type ClosedChild = {status: number | null; signal: NodeJS.Signals | null};
type ProofCommandResult = ClosedChild & {
  childPid: number | null;
  error: NodeJS.ErrnoException | undefined;
  interrupted: NodeJS.Signals | null;
  outputClosed: true;
  groupClosed: boolean | null;
  stdout: string;
  stderr: string;
};

// Proof tooling custody only: this does not establish a public Run terminal.
// Each POSIX child owns a separate process group. Keep custody through output
// close, including when a synchronous caller times out and signals this runner.
export async function runProofCommand(command: string, args: readonly string[], {
  cwd, input, env, maxBuffer = 4 * 1024 * 1024, timeout = 0,
}: ProofCommandOptions = {}): Promise<ProofCommandResult> {
  const grouped = process.platform !== 'win32';
  let child: ChildProcessWithoutNullStreams, error: NodeJS.ErrnoException | undefined,
    interrupted: NodeJS.Signals | null = null, timer: NodeJS.Timeout | undefined,
    killTimer: NodeJS.Timeout | undefined, groupClosed: boolean | null = null;
  let stdout: Buffer[] = [], stderr: Buffer[] = [], bytes = 0;
  const fail = (message: string, code: string) => {
    error ??= Object.assign(new Error(message), {code});
  };
  const signal = (value: NodeJS.Signals) => {
    if (!child?.pid) return;
    try {
      if (grouped) process.kill(-child.pid, value);
      else child.kill(value);
    } catch (cause) {
      if ((cause as NodeJS.ErrnoException).code !== 'ESRCH') error ??= cause as NodeJS.ErrnoException;
    }
  };
  const stop = (value: NodeJS.Signals) => {
    signal(value);
    // This bounds physical shutdown, not proof execution or its caller's limit.
    killTimer ??= setTimeout(() => signal('SIGKILL'), 1000);
  };
  const onTerm = () => {
    interrupted ??= 'SIGTERM';
    fail('Proof runner interrupted by SIGTERM', 'EINTR');
    stop('SIGTERM');
  };
  const onInt = () => {
    interrupted ??= 'SIGINT';
    fail('Proof runner interrupted by SIGINT', 'EINTR');
    stop('SIGINT');
  };
  process.on('SIGTERM', onTerm);
  process.on('SIGINT', onInt);
  try {
    child = spawn(command, args, {cwd, env, detached: grouped, stdio: 'pipe'});
    const collect = (chunks: Buffer[]) => (chunk: Buffer) => {
      bytes += chunk.length;
      if (bytes <= maxBuffer) chunks.push(chunk);
      else {
        fail('Proof command output exceeds maxBuffer', 'ENOBUFS');
        stop('SIGTERM');
      }
    };
    child.stdout.on('data', collect(stdout));
    child.stderr.on('data', collect(stderr));
    child.stdin.on('error', cause => {
      // Even status zero cannot certify proof input that was not delivered.
      error ??= cause as NodeJS.ErrnoException;
      stop('SIGTERM');
    });
    if (timeout) timer = setTimeout(() => {
      fail('Proof command timed out', 'ETIMEDOUT');
      stop('SIGTERM');
    }, timeout);
    const result = await new Promise<ClosedChild>(resolve => {
      child.on('error', cause => { error ??= cause as NodeJS.ErrnoException; });
      child.on('exit', () => {
        if (!grouped) return;
        try {
          process.kill(-child.pid!, 0);
          fail('Proof child exited with surviving group members', 'ECHILDCUSTODY');
          stop('SIGTERM');
        } catch (cause) {
          if ((cause as NodeJS.ErrnoException).code !== 'ESRCH') { error ??= cause as NodeJS.ErrnoException; stop('SIGTERM'); }
        }
      });
      child.on('close', (status, signal) => resolve({status, signal}));
      child.stdin.end(input);
    });
    // A detached descendant may have closed its output before physically
    // stopping. Do not equate pipe close with group shutdown.
    if (grouped && child.pid) {
      groupClosed = false;
      for (let i = 0; i < 200; i++) {
        try { process.kill(-child.pid!, 0); }
        catch (cause) {
          if ((cause as NodeJS.ErrnoException).code === 'ESRCH') { groupClosed = true; break; }
          error ??= cause as NodeJS.ErrnoException;
          break;
        }
        fail('Proof command retains group custody after output close', 'ECHILDCUSTODY');
        stop('SIGTERM');
        if (i === 199) fail('Proof group did not close after shutdown', 'ECHILDCUSTODY');
        await new Promise(resolve => setTimeout(resolve, 10));
      }
    }
    return {...result, childPid: child.pid ?? null, error, interrupted, outputClosed: true, groupClosed,
      stdout: Buffer.concat(stdout).toString('utf8'),
      stderr: Buffer.concat(stderr).toString('utf8')};
  } finally {
    clearTimeout(timer);
    clearTimeout(killTimer);
    process.off('SIGTERM', onTerm);
    process.off('SIGINT', onInt);
  }
}
