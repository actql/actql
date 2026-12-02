// Declaration for the original, byte-preserved installed-family process fixture.
export function runInstalledFamilyProcess(options: Readonly<{
  script: string;
  args?: readonly string[];
  cwd: string;
  env: NodeJS.ProcessEnv;
  output: string;
  maxOutputBytes?: number;
}>): Promise<{
  kind: 'installed-family-process/0.1'; pid: number; parentPid: number;
  code: 0; signal: null; spawnError: null; startedAt: string; endedAt: string;
  processClosed: true; truncated: false;
  stdout: string; stdoutBase64: string; stdoutBytes: number; stdoutRetainedBytes: number;
  stderr: string; stderrBase64: string; stderrBytes: number; stderrRetainedBytes: number;
}>;
