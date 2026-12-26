import {spawnSync} from 'node:child_process';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
import {assertTestExecution, nodeTestArguments} from './test-execution.mjs';

type ChildOptions = {cwd: string; env: NodeJS.ProcessEnv; encoding: 'utf8'; maxBuffer: number};
type ChildStatus = {status: number | null; stdout: string; stderr: string; error?: Error};
type PhaseExecution = (command: string, args: readonly string[], options: ChildOptions) => ChildStatus;

export function connectorAdditionRunner(isolated: string, {
  platform = process.platform, execute = spawnSync, record = console.log,
  diagnostic = (text: string) => process.stderr.write(text),
}: {platform?: string; execute?: PhaseExecution; record?: (text: string) => void;
    diagnostic?: (text: string) => void} = {}) {
  return function run(label: string, args: readonly string[], executable = 'moon', env = process.env) {
    const testKind = args[0] === 'test' ? 'moon' : args.includes('--test') ? 'node' : null;
    if (testKind === 'node') args = nodeTestArguments(args);
    // Reuse Core CI's pinned Linux Native compiler soft-stack prerequisite.
    // Keep the inherited hard limit; failure aborts before the original exec.
    const nativeCompiler = platform === 'linux' && executable === 'moon' &&
      args[0] === 'test' && args[1] === '--target' && args[2] === 'native';
    const compilerProcess = nativeCompiler ? ['bash', '-e', '-c',
      'ulimit -S -s 65536\nexec "$@"', 'actql-native-compiler', executable, ...args] : null;
    record(JSON.stringify({phase: label, command: [executable, ...args], isolated,
      ...(compilerProcess ? {compilerProcess} : {})}));
    const result = execute(compilerProcess ? compilerProcess[0] : executable,
      compilerProcess ? compilerProcess.slice(1) : args, {
      cwd: isolated, env, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024,
    });
    writeFileSync(join(isolated, label + '.log'), (result.stdout ?? '') + (result.stderr ?? ''));
    if (result.error || result.status !== 0) {
      diagnostic((result.stdout ?? '') + (result.stderr ?? ''));
      throw result.error ?? new Error(`${label} failed: ${result.status}`);
    }
    if (testKind) assertTestExecution(testKind, executable, args, result);
    const totals = result.stdout.match(/Total tests: [^\n]+/g) ?? [];
    record(JSON.stringify({phase: label, success: true, totals}));
    return {stdout: result.stdout, totals};
  };
}
