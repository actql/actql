// Authored public consumer fixture. All product code comes from installed
// distributions; the fixture never supplies a completed capture or Ref.
import assert from 'node:assert/strict';
import type {AddressInfo} from 'node:net';
import type {Client, RunReference} from '../../packages/sdk/index.mjs';
import {createHash} from 'node:crypto';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {connect as connectLocal} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {connect as connectRemote} from '@actql/sdk';
import {canonicalJson} from '@actql/sdk/host-port';
import {fixtureCertificates} from '../../adapters/site-node/https-exchange-fixture.mjs';
import {checkGcsAcceptanceEnvironment, gcsAcceptancePrograms, gcsContentFixturePageBytes as pageBytes} from '../gcs-files-content-environment.mjs';
import {createGcsAcceptanceCredential} from '../gcs-files-content-credential.mjs';

type Configuration = {root: string; entrance: 'Local' | 'HTTPS'; manifest: unknown; deadlineUnixMs: number};
type CaptureRow = {name: string; content: {$actql_ref: string; media_type: string; metadata: {
  content_cid: string; size_bytes: number; truncated: boolean; issuer_evidence: {issuer_kind: string};
}}};
type Observation = {name: string; runRef: RunReference; rows: unknown; description?: unknown; orderedRowsSha256?: string};
type Result = {phase: string; entrance: Configuration['entrance']; pid: number; complete: boolean;
  cases: Observation[]; credential?: unknown};
const configuration: Configuration = JSON.parse(await readFile(process.argv[2]!, 'utf8'));
const phase = process.argv[3]!;
assert.ok(['capture', 'read'].includes(phase));
assert.ok(['Local', 'HTTPS'].includes(configuration.entrance));
const manifest = checkGcsAcceptanceEnvironment(configuration.manifest);
const deadline = configuration.deadlineUnixMs;
assert.ok(Number.isSafeInteger(deadline) && Date.now() < deadline);
const signal = AbortSignal.timeout(deadline - Date.now());
const credential = phase === 'capture' ? createGcsAcceptanceCredential(manifest,
  {maxResponseBytesPerCall: pageBytes}) : undefined;
let forbiddenCredentialCalls = 0, client: Client | undefined;
let host: Awaited<ReturnType<typeof openInstalledRemoteHttpHost>> | undefined;
let server: ReturnType<typeof createServer> | undefined, previousCertificates: string[] | undefined;
const canonical = (value: unknown) => canonicalJson(value, {dataKeys: true});
const directory = join(configuration.root, 'host');
const resolveSourceSecret = credential?.resolveSecret ?? (() => {
  forbiddenCredentialCalls++;
  throw new Error('PackedGcsRestartMustNotReacquire');
});
const result: Result = {phase, entrance: configuration.entrance, pid: process.pid, complete: false, cases: []};
try {
  if (configuration.entrance === 'Local') {
    client = await connectLocal({mode: 'local', owner: 'local', durability: 'durable',
      installation: {directory, resolveSourceSecret}});
  } else {
    const tlsRoot = join(configuration.root, `tls-${phase}`);
    await mkdir(tlsRoot, {mode: 0o700});
    const {key, cert, ca} = await fixtureCertificates(tlsRoot);
    previousCertificates = getCACertificates('default');
    setDefaultCACertificates([...previousCertificates, ca.toString('utf8')]);
    const account = await readFile(join(directory, 'source', 'account.json'));
    host = await openInstalledRemoteHttpHost({directory, resolveSourceSecret,
      authenticate: header => header === 'Bearer packed-gcs-fixture' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization: 'row-source-acquired',
        currentAccount: principal => principal === 'operator' ? account : undefined}});
    server = createServer({key, cert}, host.handler);
    await new Promise<void>((resolve, reject) => {
      server!.once('error', reject); server!.listen(0, '127.0.0.1', resolve);
    });
    client = await connectRemote({mode: 'remote', durability: 'durable',
      endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`, token: 'packed-gcs-fixture'});
  }
  if (phase === 'capture') {
    for (const [name, program] of Object.entries(gcsAcceptancePrograms(manifest))) {
      const before = credential!.observation();
      const checked = await client.check(program, {kind: 'program', scope: 'bound_input'}) as {report: {verdict: string; coverage: unknown}};
      assert.equal(checked.report.verdict, 'verified', JSON.stringify(checked.report.coverage));
      assert.deepEqual(credential!.observation(), before);
      const run: Awaited<ReturnType<Client['attach']>> = await client.run(program);
      assert.equal((await run.wait({signal})).status, 'succeeded');
      const description = await run.result('files').describe();
      const rows = await run.result('files').all() as CaptureRow[];
      const expected = name === 'capture' ? manifest.expectedObjects : [];
      assert.deepEqual(description.columns.map(column => column.name), ['name', 'content']);
      assert.equal(description.columns[1]!.contract.type, 'content_ref');
      assert.deepEqual(rows.map(row => row.name), expected.map(object => object.name));
      for (const [index, row] of rows.entries()) {
        assert.equal(row.content.$actql_ref, 'content');
        assert.equal(row.content.media_type, expected[index]!.mediaType);
        assert.equal(row.content.metadata.content_cid, expected[index]!.contentCid);
        assert.equal(row.content.metadata.size_bytes, expected[index]!.sizeBytes);
        assert.equal(row.content.metadata.truncated, false);
        assert.equal(row.content.metadata.issuer_evidence.issuer_kind, 'connector_capture');
      }
      assert.deepEqual(await (await client.attach(run.ref)).result('files').all(), rows);
      if (name === 'empty') assert.deepEqual(credential!.observation(), before);
      result.cases.push({name, runRef: run.ref, rows, description});
    }
    await writeFile(join(configuration.root, 'originals.json'), JSON.stringify(result.cases), {flag: 'wx', mode: 0o600});
  } else {
    for (const expected of JSON.parse(await readFile(join(configuration.root, 'originals.json'), 'utf8')) as Observation[]) {
      const run = await client.attach(expected.runRef);
      assert.deepEqual(run.ref, expected.runRef);
      assert.equal((await run.status()).status, 'succeeded');
      assert.deepEqual(await run.result('files').describe(), expected.description);
      const rows = await run.result('files').all() as CaptureRow[];
      assert.deepEqual(rows, expected.rows);
      result.cases.push({name: expected.name, runRef: run.ref, rows: rows.length,
        orderedRowsSha256: createHash('sha256').update(canonical(rows)).digest('hex')});
    }
    assert.equal(forbiddenCredentialCalls, 0);
  }
} finally {
  await client?.close();
  if (server?.listening) { server.closeAllConnections(); await new Promise<Error | undefined>(resolve => server!.close(resolve)); }
  await host?.close();
  if (previousCertificates !== undefined) setDefaultCACertificates(previousCertificates);
  result.credential = credential?.observation() ?? {credentialResolutions: forbiddenCredentialCalls, tokenMints: 0};
  credential?.close();
}
result.complete = true;
console.log(JSON.stringify(result));
