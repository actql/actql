import {spawn, type ChildProcessByStdio, type SpawnOptions} from 'node:child_process';
import type {Readable} from 'node:stream';
import {readFileSync, writeFileSync} from 'node:fs';

type MutationOptions = SpawnOptions & {maxBuffer: number};
type MutationOutcome = {
  status: number | null;
  signal: NodeJS.Signals | null;
  error: NodeJS.ErrnoException | undefined;
  interrupted: NodeJS.Signals | undefined;
  stdout: string;
  stderr: string;
};
type MutationStatus = Partial<Pick<MutationOutcome, 'status' | 'signal' | 'error' | 'interrupted'>>;

// Wait for the child to close before restoring its compilation inputs. A caught
// parent signal is an interruption, even when the child prints an assertion.
// SIGKILL cannot run cleanup; the existing supervisor must retain that custody.
export async function runRestoredMutation(file: string, source: string | Uint8Array, mutant: string | Uint8Array,
  command: string, args: readonly string[], options: MutationOptions, observeMutation?: () => unknown): Promise<MutationOutcome> {
  const original = typeof source === 'string' ? Buffer.from(source, 'utf8') : Buffer.from(source);
  const changed = typeof mutant === 'string' ? Buffer.from(mutant, 'utf8') : Buffer.from(mutant);
  if (observeMutation !== undefined && typeof observeMutation !== 'function') {
    throw new Error('Mutation observer must be a synchronous function');
  }
  if (!readFileSync(file).equals(original)) throw new Error('Mutation source changed before execution');
  let child: ChildProcessByStdio<null, Readable, Readable> | undefined;
  let interrupted: NodeJS.Signals | undefined;
  const stop = (signal: NodeJS.Signals) => {
    interrupted ??= signal;
    child?.kill(signal);
  };
  const term = () => stop('SIGTERM');
  const interrupt = () => stop('SIGINT');
  process.on('SIGTERM', term);
  process.on('SIGINT', interrupt);
  try {
    writeFileSync(file, changed);
    // The chain receipt records its actual mutated snapshot before launch.
    // This observer cannot supply arguments or a decision to the child.
    observeMutation?.();
    if (!readFileSync(file).equals(changed)) {
      throw new Error('Mutation source changed before child execution');
    }
    return await new Promise<MutationOutcome>(resolve => {
      let error: NodeJS.ErrnoException | undefined;
      const stdout: Buffer[] = [];
      const stderr: Buffer[] = [];
      let bytes = 0;
      child = spawn(command, args, {...options, stdio: ['ignore', 'pipe', 'pipe']});
      const capture = (chunks: Buffer[]) => (data: Buffer) => {
        bytes += data.length;
        if (bytes > options.maxBuffer) {
          error ??= new Error('Mutation command output exceeds maxBuffer');
          child!.kill('SIGTERM');
        } else chunks.push(data);
      };
      child.stdout.on('data', capture(stdout));
      child.stderr.on('data', capture(stderr));
      child.on('error', failure => { error ??= failure; });
      child.on('close', (status, signal) => resolve({status, signal, error,
        interrupted, stdout: Buffer.concat(stdout).toString('utf8'),
        stderr: Buffer.concat(stderr).toString('utf8')}));
    });
  } finally {
    try {
      const current = readFileSync(file);
      if (!current.equals(original) && !current.equals(changed)) {
        throw new Error('Mutation source changed externally; refusing to overwrite it');
      }
      if (!current.equals(original)) writeFileSync(file, original);
    } finally {
      process.off('SIGTERM', term);
      process.off('SIGINT', interrupt);
    }
  }
}

// Assertion-shaped output from an interrupted or uncompleted process is not
// fault detection. Keep the original nonzero assertion and compiler refusals.
export function requireMutationDetection(result: MutationStatus, output: string): number {
  if (result.error || result.interrupted || result.signal ||
      !Number.isSafeInteger(result.status) || result.status! <= 0) {
    throw result.error ?? new Error('Process failure is not assertion detection');
  }
  const count = Number(output.match(/Total tests: \d+, passed: \d+, failed: (\d+)/)?.[1] ?? 0);
  if (!Number.isSafeInteger(count) || count <= 0 || /Error: \[\d+\]/.test(output)) {
    throw new Error('Mutation was not killed by running assertions');
  }
  return count;
}
