import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {macOSProductVersion} from '../../packages/native-cli/bin/actql.mjs';
import {installedLocalRuntimeEnvironment} from '../../packages/native-cli/lib/local-runtime.mjs';

const checkoutRuntime = fileURLToPath(new URL('../../packages/local-node/_build/local-runtime', import.meta.url));

export async function nativeLocalAdoptionRuntimeForTest(runtime = checkoutRuntime) {
  const {sourceSha, platform, localRuntime} = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const {header} = process.report.getReport() as {header: {glibcVersionRuntime?: string}};
  return installedLocalRuntimeEnvironment({root: runtime,
    expected: {sourceSha, platform, localRuntimeSha256: localRuntime.sha256},
    metadata: localRuntime, platformFacts: {glibc: header.glibcVersionRuntime,
      macOS: process.platform === 'darwin' ? macOSProductVersion() : undefined}, environment: {}}).ACTQL_NATIVE_LOCAL_RUNTIME;
}

export async function adoptNativeLocalForTest({
  runtime = checkoutRuntime, directory, cwd = dirname(directory), environment = process.env,
}: {
  runtime?: string; directory: string; cwd?: string; environment?: NodeJS.ProcessEnv;
}) {
  const cli = environment.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli, 'The installed Local fixture needs its staged Native executable');
  const env = {...environment, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)};
  execFileSync(cli, ['--mode', 'local', '--state-dir', directory, 'adopt', '--json'],
    {cwd, env, timeout: 15000});
}
