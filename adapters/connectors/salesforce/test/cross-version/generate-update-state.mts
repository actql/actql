// Generate Salesforce record-update Host state at four phases with the
// checkout's own product code, through the public Client and real Host
// processes only. Usage:
//   node adapters/connectors/salesforce/test/cross-version/generate-update-state.mjs <output>
// A Host's authority scope and Store authority are derived from its absolute
// root and principal, so saved state resumes only at its original root, by
// the same user, on the same machine. Each phase runs in
// `<output>/work/<phase>` (its root) and, once its Host has stopped, is
// archived unchanged (with its Store's hard links) as
// `<output>/saved/<phase>/state.tar`, beside `manifest.json`: the
// generating checkout, the runtime it ran, the org's origin, the root, the
// independent expectations and the digest of every saved file. No journal
// or Store is edited.
import {execFileSync} from 'node:child_process';
import {mkdir, rm, writeFile} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {readFileSync} from 'node:fs';
import type {TestContext} from 'node:test';
import type {RunReference} from '../../../../../packages/sdk/index.mjs';
import {STATE_VERSION, approve, digests, install, kindProgram, kindWrites,
  localStep, newKeys, openOrg, runtimeBundleCid,
  waitFor, type StateManifest, type WriteKind} from './update-state.mjs';
import {openPreviousHttpsHost as openHost, startHostProcess} from './update-state.previous-host.mjs';

const previousLocalChild = new URL('./update-state.local-child.mjs', import.meta.url);

const repository = fileURLToPath(new URL('../../../../../', import.meta.url));
const output = resolve(process.argv[2] ?? '');
if (!process.argv[2]) throw new Error('Usage: generate-update-state.mjs <output>');

// The org's stored records; the phases update Name to the record's Id. For
// upserts, a record's external key is its Id, so the external-key target the
// row names is the stored record the org answers for it.
type Context = Parameters<typeof openHost>[0] & {org: Awaited<ReturnType<typeof openOrg>>;
  installation: Awaited<ReturnType<typeof install>>; heldWrite: Promise<number>; kind: WriteKind};
const recordsFor = (kind: WriteKind) => [1, 2, 3].map(index => ({
  Id: `a0000000000000${index}`, Name: `record-${index}`,
  External_Key__c: kind === 'upsert' ? `a0000000000000${index}`
    : `key-${index}`}));

function issueOrgCertificates(directory: string) {
  const openssl = (...args: string[]) => execFileSync('openssl', args,
    {cwd: directory, stdio: 'ignore'});
  openssl('genrsa', '-out', 'ca.key', '2048');
  openssl('req', '-x509', '-new', '-key', 'ca.key', '-out', 'ca.crt',
    '-subj', '/CN=ActQL Cross-Version Test CA', '-days', '3650');
  openssl('genrsa', '-out', 'resource.key', '2048');
  openssl('req', '-new', '-key', 'resource.key', '-out', 'resource.csr',
    '-subj', '/CN=localhost');
  execFileSync('sh', ['-c',
    'printf "subjectAltName=DNS:localhost,IP:127.0.0.1\\n" > resource.ext'],
  {cwd: directory});
  openssl('x509', '-req', '-in', 'resource.csr', '-CA', 'ca.crt', '-CAkey',
    'ca.key', '-CAcreateserial', '-out', 'resource.crt', '-days', '3650',
    '-extfile', 'resource.ext');
}

const git = (...args: string[]) => execFileSync('git', args, {cwd: repository,
  encoding: 'utf8'}).trim();

// The write kind of a phase: `create-…` and `upsert-…` phases write that
// kind; every other phase updates.
const kindOf = (name: string): WriteKind => name.startsWith('create-') ? 'create'
  : name.startsWith('upsert-') ? 'upsert' : 'update';

async function phase(name: string, ids: readonly string[],
  drive: (context: Context, ids: readonly string[]) => Promise<RunReference>) {
  const root = join(output, 'work', name);
  const pristine = join(output, 'saved', name);
  await rm(root, {recursive: true, force: true});
  await rm(pristine, {recursive: true, force: true});
  const tls = join(root, 'org-tls');
  await mkdir(tls, {recursive: true});
  issueOrgCertificates(tls);
  const keys = newKeys();
  const afters: Array<() => unknown> = [];
  const t = {after: (fn: () => unknown) => afters.push(fn)} as Pick<TestContext, 'after'>;
  let held: (sequence: number) => void;
  const heldWrite = new Promise<number>(resolveHeld => { held = resolveHeld; });
  const holdWrites = name.endsWith('unknown-after-send') ? [1]
    : name === 'response-saved' ? [2] : [];
  const org = await openOrg(t, {port: 0, certificateDirectory: tls,
    records: recordsFor(kindOf(name)),
    writeOperation: kindOf(name) === 'upsert' ? 'upsert' : 'update',
    holdWrites, onHeldWrite: held!});
  try {
    const installation = await install({root, org, keys,
      writes: [kindWrites[kindOf(name)]]});
    const tlsRoot = join(root, 'host-tls');
    await mkdir(tlsRoot, {recursive: true});
    const context = {installation, org, keys, tlsRoot, heldWrite,
      orgId: org.orgId, kind: kindOf(name)};
    const requestRef = await drive(context, ids);
    const manifest = {
      version: STATE_VERSION, phase: name,
      generated_by: {checkout: git('rev-parse', 'HEAD'),
        product_paths_changed_since_checkout: git('status', '--porcelain',
          '--', 'adapters', 'src', 'packages', 'spec')
          .split('\n').filter(line => line && !line.includes('/test/')),
        command: 'node adapters/connectors/salesforce/test/cross-version/' +
          'generate-update-state.mjs <output>'},
      runtime_bundle_cid: await runtimeBundleCid(),
      root, org: {origin: org.origin, port: new URL(org.origin).port,
        org_id: org.orgId,
        write_operation: kindOf(name) === 'upsert' ? 'upsert' : 'update'},
      request: {ids, ref: requestRef},
      expected: {
        writes_during_generation: org.seen.filter(item =>
          item.method === 'PATCH' || item.method === 'POST').map(item =>
          `${item.method} ${decodeURIComponent(item.path!.split('/')
            .slice(-2).join('/'))}`),
        records_after_generation: org.records()!,
      },
    } satisfies Omit<StateManifest, 'digests'>;
    await writeFile(join(root, 'keys.json'), JSON.stringify(keys));
    await mkdir(pristine, {recursive: true});
    execFileSync('tar', ['-cf', join(pristine, 'state.tar'), '-C', root, '.']);
    await writeFile(join(pristine, 'manifest.json'), JSON.stringify({
      ...manifest, digests: await digests(root)}, null, 2));
    return manifest;
  } finally {
    for (const after of afters.reverse()) await after();
  }
}

async function submitHeld(context: Context, ids: readonly string[]) {
  const host = await openHost(context);
  const client = await host.as('owner-token');
  const program = kindProgram(context.kind, context.installation.mappingRef,
    ids);
  const submissionRef = client.newSubmission({nonce: 'cross-version-update'});
  // Archive the caller's original epoch and input beside the durable Host state.
  await writeFile(join(context.installation.directory, '..', 'original-submission.json'),
    JSON.stringify({program, format: 'json', submissionRef}), {flag: 'wx'});
  const execution = await client.startSource(program, {format: 'json', submissionRef});
  await waitFor(async () => (await execution.status()).status ===
    'waiting_checkpoint');
  await host.close();
  return execution;
}

async function approveStopped(context: Context, execution: {ref: RunReference}) {
  const reviewer = await openHost(context);
  await approve(reviewer, execution, context.keys);
  await reviewer.close();
}

// Resume the approved Set in a Host process, and kill that process while the
// org holds the write.
async function killedWhileHeld(context: Context) {
  const child = startHostProcess(context);
  const exited = new Promise(resolveExit => child.once('exit', resolveExit));
  await context.heldWrite;
  child.kill('SIGKILL');
  await exited;
}

const results = [];
results.push(await phase('held-for-approval', ['a00000000000001'],
  async context => (await submitHeld(context, ['a00000000000001'])).ref));
results.push(await phase('approval-saved', ['a00000000000001'],
  async (context, ids) => {
    const execution = await submitHeld(context, ids);
    await approveStopped(context, execution);
    return execution.ref;
  }));
results.push(await phase('unknown-after-send', ['a00000000000001'],
  async (context, ids) => {
    const execution = await submitHeld(context, ids);
    await approveStopped(context, execution);
    await killedWhileHeld(context);
    return execution.ref;
  }));
results.push(await phase('response-saved',
  ['a00000000000001', 'a00000000000003'], async (context, ids) => {
    const execution = await submitHeld(context, ids);
    await approveStopped(context, execution);
    await killedWhileHeld(context);
    return execution.ref;
  }));
// Sets of the other installed kinds, captured by the same factory.
for (const kind of ['create', 'upsert']) {
  results.push(await phase(`${kind}-held-for-approval`, ['a00000000000001'],
    async context => (await submitHeld(context, ['a00000000000001'])).ref));
  results.push(await phase(`${kind}-approval-saved`, ['a00000000000001'],
    async (context, ids) => {
      const execution = await submitHeld(context, ids);
      await approveStopped(context, execution);
      return execution.ref;
    }));
  results.push(await phase(`${kind}-unknown-after-send`, ['a00000000000001'],
    async (context, ids) => {
      const execution = await submitHeld(context, ids);
      await approveStopped(context, execution);
      await killedWhileHeld(context);
      return execution.ref;
    }));
}
// The same update captured through Embedded Local. (An Embedded Local Host
// attached to a Run an HTTPS Host captured was observed to stay `resuming`,
// so the Local path keeps its own captured state.)
const localContext = (context: Context, ids: readonly string[]) => ({...context,
  program: kindProgram('update', context.installation.mappingRef, ids),
  refPath: join(context.installation.directory, '..', 'local-ref.json')});
results.push(await phase('local-approval-saved', ['a00000000000001'],
  async (context, ids) => {
    const local = localContext(context, ids);
    await localStep('submit', local, previousLocalChild);
    await localStep('answer', local, previousLocalChild);
    return JSON.parse(readFileSync(local.refPath, 'utf8')) as RunReference;
  }));
results.push(await phase('local-unknown-after-send', ['a00000000000001'],
  async (context, ids) => {
    const local = localContext(context, ids);
    await localStep('submit', local, previousLocalChild);
    await localStep('answer', local, previousLocalChild);
    const child = localStep('resume', local, previousLocalChild);
    const exited = new Promise(resolveExit => child.once('exit', resolveExit));
    await context.heldWrite;
    child.kill('SIGKILL');
    await exited;
    return JSON.parse(readFileSync(local.refPath, 'utf8')) as RunReference;
  }));
console.log(JSON.stringify(results.map(result => ({phase: result.phase,
  writes: result.expected.writes_during_generation,
  runtime: result.runtime_bundle_cid})), null, 2));
process.exit(0);
