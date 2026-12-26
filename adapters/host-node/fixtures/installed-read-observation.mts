import {execFileSync} from 'node:child_process';
import {readFile, realpath, writeFile} from 'node:fs/promises';
import {ServerResponse} from 'node:http';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {mock} from 'node:test';
import {fileURLToPath} from 'node:url';
import {fixtureCertificates} from '../../site-node/https-exchange-fixture.mjs';
import {createOwnedScratch} from '../../../scripts/owned-scratch.mjs';
import type {WireRunRef} from '../../../packages/client-wire/index.js';

export function createReadScratch(prefix: string, label: string) {
  return createOwnedScratch({parent: tmpdir(), prefix, label});
}

export const createInstalledReadScratch = createReadScratch;

// The installed fixture retains the outstanding observation scenarios. Both
// fixtures provision the same adopted Host and reopen that original by Ref.
export async function observeInstalledRead(directory: string,
  input: {entrance: 'local' | 'https'; ref?: WireRunRef; capacity?: 'rows' | 'all'} & Record<string, unknown>,
  name: string, logName = name + '.log') {
  directory = await realpath(directory);
  if (input.ref === undefined) {
    await prepareReadInstallation(directory, input.entrance, {
      valuesMaxRows: input.capacity === undefined ? undefined : 121,
      resultName: input.retainedQueryTime || input.queryLanguage ? 'main' : 'answer',
    });
  }
  const child = fileURLToPath(new URL('../client-read-opening-installed.fixture.mjs', import.meta.url));
  return observeReadProcess(child, directory, input, name, logName);
}

export type AdoptedReadInput = {entrance: 'local' | 'https'; publicReceipt?: true} & (
  {ref?: undefined; completedAttempts?: number; exitAfterStartCommit?: true; concurrentAttempt?: true} |
  {ref: WireRunRef; attemptId: string; damagedAttemptId?: string; missingGrant?: true; replayFormats?: true}
);

export async function observeAdoptedRead(directory: string, input: AdoptedReadInput,
  name: string, logName = name + '.log', expectedExitStatus?: number) {
  directory = await realpath(directory);
  if (input.ref === undefined) await prepareReadInstallation(directory, input.entrance);
  const child = fileURLToPath(new URL('../client-read-opening-adopted.fixture.mjs', import.meta.url));
  return observeReadProcess(child, directory, input, name, logName, expectedExitStatus);
}

export async function prepareReadInstallation(directory: string, entrance: AdoptedReadInput['entrance'],
  {resultName = 'answer', valuesMaxRows}: {resultName?: string; valuesMaxRows?: number} = {}) {
  const packedAdopter = process.env.ACTQL_TEST_VALUES_HOST_ADOPTER;
  const adopter = packedAdopter ?? fileURLToPath(new URL('./adopted-values-host.mjs', import.meta.url));
  const runtime = packedAdopter === undefined
    ? fileURLToPath(new URL('../../../packages/local-node/_build/local-runtime/', import.meta.url))
    : fileURLToPath(new URL('./_build/local-runtime/', import.meta.resolve('@actql/local-node/http-host')));
  const remote = entrance === 'https';
  execFileSync(process.execPath, [adopter, join(directory, 'host'), JSON.stringify({
    configuredHttps: remote, resultNames: [resultName], valuesMaxRows,
    ...(remote ? {resultFormats: ['jsonl', 'csv']} : {}),
  }), runtime], {timeout: 15000, stdio: 'pipe'});
  if (remote) await fixtureCertificates(directory);
}

export function holdDeliveryTerminator(entrance: AdoptedReadInput['entrance']) {
  const reached = Promise.withResolvers<void>();
  const returned = Promise.withResolvers<void>();
  const isTerminator = (bytes: unknown) => bytes instanceof Uint8Array && bytes.length === 1 && bytes[0] === 0x1e;
  let restore;
  if (entrance === 'local') {
    const write = WritableStreamDefaultWriter.prototype.write;
    restore = mock.method(WritableStreamDefaultWriter.prototype, 'write', function (
      this: WritableStreamDefaultWriter<Uint8Array>, bytes?: Uint8Array,
    ) {
      const result = write.call(this, bytes);
      if (!isTerminator(bytes)) return result;
      reached.resolve();
      return result.then(() => returned.promise);
    });
  } else {
    const write = ServerResponse.prototype.write;
    restore = mock.method(ServerResponse.prototype, 'write', function (
      this: ServerResponse, bytes: unknown, acknowledge?: unknown,
    ) {
      if (!isTerminator(bytes) || typeof acknowledge !== 'function') return Reflect.apply(write, this, arguments);
      return Reflect.apply(write, this, [bytes, (error?: Error | null) => {
        reached.resolve();
        void returned.promise.then(() => acknowledge(error));
      }]);
    });
  }
  return {reached: reached.promise, release: returned.resolve,
    restore() {restore.mock.restore(); returned.resolve();}};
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
