import {execFileSync} from 'node:child_process';
import {readFile, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createOwnedScratch} from '../../../scripts/owned-scratch.mjs';

const child = fileURLToPath(new URL('../client-read-opening-installed.fixture.mjs', import.meta.url));

export async function createInstalledReadScratch(prefix: string, label: string) {
  const scratch = await createOwnedScratch({parent: tmpdir(), prefix, label});
  execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
    '-keyout', 'host.key', '-out', 'host.crt', '-days', '1', '-subj', '/CN=localhost',
    '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
  {cwd: scratch.path, stdio: 'ignore'});
  return scratch;
}

export async function observeInstalledRead(directory: string, input: object, name: string, logName = name + '.log',
    expectedExitStatus?: number) {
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
