import {execFileSync} from 'node:child_process';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {fixtureCertificates} from '../../site-node/https-exchange-fixture.mjs';
import {createOwnedScratch} from '../../../scripts/owned-scratch.mjs';
import type {WireRunRef} from '../../../packages/client-wire/index.js';

const legacyChild = fileURLToPath(new URL('../client-read-opening-installed.fixture.mjs', import.meta.url));

export function createReadScratch(prefix: string, label: string) {
  return createOwnedScratch({parent: tmpdir(), prefix, label});
}

export async function createInstalledReadScratch(prefix: string, label: string) {
  const scratch = await createReadScratch(prefix, label);
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
  {cwd: scratch.path, stdio: 'ignore'});
  return scratch;
}

export function observeInstalledRead(directory: string, input: object, name: string, logName = name + '.log') {
  return observeReadProcess(legacyChild, directory, input, name, logName);
}

export type AdoptedReadInput = {entrance: 'local' | 'https'} & (
  {ref?: undefined; completedAttempts?: number; exitAfterStartCommit?: true;
    observeCompletion?: true} |
  {ref: WireRunRef; attemptId: string; damagedAttemptId?: string; missingGrant?: true; replayFormats?: true}
);

export async function observeAdoptedRead(directory: string, input: AdoptedReadInput,
  name: string, logName = name + '.log', expectedExitStatus?: number) {
  directory = await realpath(directory);
  if (input.ref === undefined) {
    const packedAdopter = process.env.ACTQL_TEST_VALUES_HOST_ADOPTER;
    const adopter = packedAdopter ??
      fileURLToPath(new URL('./adopted-values-host.mjs', import.meta.url));
    const runtime = packedAdopter === undefined
      ? fileURLToPath(new URL('../../../packages/local-node/_build/local-runtime/', import.meta.url))
      : fileURLToPath(new URL('./_build/local-runtime/', import.meta.resolve('@actql/local-node/http-host')));
    const remote = input.entrance === 'https';
    execFileSync(process.execPath, [adopter, join(directory, 'host'), JSON.stringify({
      configuredHttps: remote, resultNames: ['answer'], ...(remote ? {resultFormats: ['jsonl', 'csv']} : {}),
    }), runtime], {timeout: 15000, stdio: 'pipe'});
    if (remote) await fixtureCertificates(directory);
  }
  const child = fileURLToPath(new URL('../client-read-opening-adopted.fixture.mjs', import.meta.url));
  return observeReadProcess(child, directory, input, name, logName, expectedExitStatus);
}

async function observeReadProcess(child: string, directory: string, input: object, name: string,
  logName: string, expectedExitStatus?: number) {
  const output = join(directory, name);
  let raw;
  let exitStatus = 0;
  try {
    raw = execFileSync(process.execPath, [child, JSON.stringify({directory, ...input, output})],
      {timeout: 15000, stdio: 'pipe', encoding: 'utf8'});
  } catch (cause) {
    const failure = cause as {stdout?: string; stderr?: string; code?: string; status?: number};
    const log = `${failure.stdout ?? ''}\n${failure.stderr ?? ''}`;
    if (expectedExitStatus === undefined || failure.status !== expectedExitStatus) {
      await writeFile(join(directory, logName), log);
      throw new Error(`${failure.code ?? 'InstalledReadFailed'}: ${log}`, {cause});
    }
    exitStatus = failure.status;
    raw = log;
  }
  if (expectedExitStatus !== undefined && exitStatus !== expectedExitStatus) {
    throw new Error(`Expected the installed read process to exit with status ${expectedExitStatus}`);
  }
  await writeFile(join(directory, logName), raw);
  return JSON.parse(await readFile(output, 'utf8'));
}
