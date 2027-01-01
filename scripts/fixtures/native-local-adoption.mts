import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readFile} from 'node:fs/promises';
import {basename, dirname, isAbsolute, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {macOSProductVersion} from '../../packages/native-cli/bin/actql.mjs';
import {installedLocalRuntimeEnvironment} from '../../packages/native-cli/lib/local-runtime.mjs';
import {projectInitialAdoptionArguments} from '../../packages/native-cli/lib/project-scaffold.mjs';

export const nativeSourceResultStore = Object.freeze({
  capacityBytes: 512 * 1024 * 1024,
  maxObjects: 10_000,
});

const nativeProductStoreFields = [
  'result_payload_bytes', 'store_capacity_bytes', 'store_objects', 'store_record_bytes',
] as const;

export async function readNativeProductStoreDefaults(file: string) {
  assert(isAbsolute(file), 'Pass the original product Store defaults');
  const originals = JSON.parse(await readFile(file, 'utf8')) as Record<typeof nativeProductStoreFields[number], number>;
  assert.deepEqual(Object.keys(originals).sort(), nativeProductStoreFields);
  for (const field of nativeProductStoreFields) {
    assert(Number.isSafeInteger(originals[field]) && originals[field] > 0, field);
  }
  return originals;
}

const checkoutRuntime = fileURLToPath(new URL('../../packages/local-node/_build/local-runtime', import.meta.url));

export async function nativeLocalAdoptionRuntimeForTest(runtime = checkoutRuntime) {
  const {sourceSha, platform, localRuntime} = JSON.parse(await readFile(join(runtime, 'artifact.json'), 'utf8'));
  const {header} = process.report.getReport() as {header: {glibcVersionRuntime?: string}};
  return installedLocalRuntimeEnvironment({root: runtime,
    expected: {sourceSha, platform, localRuntimeSha256: localRuntime.sha256},
    metadata: localRuntime, platformFacts: {glibc: header.glibcVersionRuntime,
      macOS: process.platform === 'darwin' ? macOSProductVersion() : undefined}, environment: {}}).ACTQL_NATIVE_LOCAL_RUNTIME;
}

export function signedMockReadmeAdopter(command: (executable: string, args: string[], options: {
  cwd: string; name: string; timeout: number; env: NodeJS.ProcessEnv;
}) => Promise<unknown>, runtimeDirectory?: string) {
  return async (project: string, environment: NodeJS.ProcessEnv) => {
    const executable = environment.ACTQL_TEST_NATIVE_LOCAL_CLI;
    assert(executable, 'The signed README workflow needs the staged Native adopter');
    const runtime = await nativeLocalAdoptionRuntimeForTest(runtimeDirectory);
    assert(runtime, 'The Native adopter needs its original Local Runtime');
    await command(executable, [...projectInitialAdoptionArguments({
      configuration: join(project, 'actql.config.json'), stateDirectory: join(project, '.actql'),
    }), '--json'], {cwd: project, name: `${basename(project)}-adopt`, timeout: 30_000,
      env: {...environment, ACTQL_NATIVE_LOCAL_RUNTIME: runtime}});
  };
}

export async function adoptNativeLocalForTest({
  runtime = checkoutRuntime, directory, configurationDirectory, cwd = dirname(directory), environment = process.env,
  initializeSigning = false, hostConfiguration,
}: {
  runtime?: string; directory: string; configurationDirectory?: string; cwd?: string; environment?: NodeJS.ProcessEnv;
  initializeSigning?: boolean; hostConfiguration?: string;
}) {
  const cli = environment.ACTQL_TEST_NATIVE_LOCAL_CLI;
  assert(cli, 'The installed Local fixture needs its staged Native executable');
  const env = {...environment, ACTQL_NATIVE_LOCAL_RUNTIME: await nativeLocalAdoptionRuntimeForTest(runtime)};
  const configuration = configurationDirectory === undefined
    ? ['--state-dir', directory]
    : ['--config-root', configurationDirectory, '--config-file', 'config.json'];
  if (hostConfiguration !== undefined) configuration.push('--host-config', hostConfiguration);
  const signing = initializeSigning ? ['--initialize-signing'] : [];
  return execFileSync(cli, ['--mode', 'local', ...configuration, 'adopt', ...signing, '--json'],
    {cwd, env, encoding: 'utf8', timeout: 15000});
}
