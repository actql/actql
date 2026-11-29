// A selected ordinary-package boundary collector, not a product implementation
// or a latency measurement. It never prepares packages or issues Host ports.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {lstat, mkdir, open as openFile, readFile, writeFile} from 'node:fs/promises';
import {arch, cpus, platform, release, totalmem} from 'node:os';
import {join, resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
import {nodeOperationProtocol, verifyNodeBenchmarkPackages} from './node-benchmark-evidence.mjs';
import {assessBoundaries} from './operation-performance-boundaries.mjs';
import type {BinaryLike} from 'node:crypto';
import type {LocalSession, open as openLocal} from '../packages/node/index.js';
import type {RunReference} from '../packages/sdk/index.mjs';
import type {BenchmarkPackageManifest} from './node-benchmark-evidence.mjs';

type BoundaryInputs = {manifestPath: string; consumer: string; output: string; controlsPath: string; mode?: string};
type CollectorManifest = BenchmarkPackageManifest & {sourceSha: string};
type Controls = {sourceSha: string; cohortSha256: string; environment: unknown; historyProtocolSha256: string};
type Binding = {cohortSha256: string; environmentSha256: string; historyProtocolSha256: string};
type ErrorFacts = {name?: unknown; code?: unknown; message?: unknown; cleanupPending?: unknown} | null | undefined;
type ErrorRecord = ReturnType<typeof errorRecord>;
type Observation = {case: 'used-row-tamper'} &
  ({outcome: 'succeeded'; actualSha256: string} | {outcome: 'rejected'; error: ErrorRecord});
type PublicationIndex = {namespace_id: string; authority_scope_cid: string; run_definition_cid: string;
  durable_result_binding_cids: readonly string[]};
type DurableResultBinding = {run_definition_cid: string; result_definition_cid: string;
  material_generation_cid: string; byte_count: number};
type ResultDefinition = {result_name: string};

const hash = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
const identity = (value: unknown) => hash(Buffer.from(JSON.stringify(value)));
const cidHex = (cid: string) => {assert.match(cid, /^sha256:[0-9a-f]{64}$/u); return cid.slice(7);};
const errorRecord = (error: ErrorFacts) => ({name: error?.name ?? null, code: error?.code ?? null,
  message: error?.message ?? String(error), cleanupPending: error?.cleanupPending === true});

// This only locates the fault target in this collector's new state. It grants
// no authority and does not replace the product's typed/current Store checks.
async function mutateSelectedMaterial(stateDir: string, ref: RunReference, output: string) {
  const publication = join(stateDir, 'publication');
  for (const directory of [stateDir, publication, ...['indexes', 'contracts', 'objects']
    .map(name => join(publication, name))]) {
    const info = await lstat(directory);
    assert(info.isDirectory() && !info.isSymbolicLink(), 'Fault target directory must be original');
  }
  const indexHash = createHash('sha256').update('actql-local-public-index-key/0.1\0');
  for (const text of [ref.namespaceId, ref.authorityScopeCid, ref.runDefinitionCid]) {
    assert.equal(typeof text, 'string');
    const bytes = Buffer.from(text), length = Buffer.alloc(8);
    length.writeBigUInt64BE(BigInt(bytes.length)); indexHash.update(length).update(bytes);
  }
  const readObject = async <Value,>(path: string): Promise<Value> => {
    const file = await openFile(path, constants.O_RDONLY | constants.O_NOFOLLOW);
    try {
      const info = await file.stat();
      assert(info.isFile() && info.size <= 1024 ** 2, 'Selected fixture metadata exceeds bounded input');
      return JSON.parse(await file.readFile('utf8'));
    }
    finally {await file.close();}
  };
  const index = await readObject<PublicationIndex>(join(publication, 'indexes', indexHash.digest('hex') + '.json'));
  assert.equal(index.namespace_id, ref.namespaceId);
  assert.equal(index.authority_scope_cid, ref.authorityScopeCid);
  assert.equal(index.run_definition_cid, ref.runDefinitionCid);
  assert.equal(index.durable_result_binding_cids?.length, 1, 'Selected seed must have one Result binding');
  const bindingCid = index.durable_result_binding_cids[0];
  const readSelectedContract = async <Value,>(cid: string, name: string): Promise<{value: Value; storage: string}> => {
    cidHex(cid);
    const databasePath = join(publication, 'delivery-attempts.sqlite3');
    let before;
    try { before = await lstat(databasePath); }
    catch (error) { if ((error as NodeJS.ErrnoException).code !== 'ENOENT') throw error; }
    if (before !== undefined) {
      assert(before.isFile() && !before.isSymbolicLink() && before.nlink === 1,
        'Selected fixture database must be original and unshared');
      const {DatabaseSync} = await import('node:sqlite');
      const database = new DatabaseSync(databasePath, {readOnly: true, allowExtension: false});
      let row;
      try {
        // Fault selection reads only this original contract's indexed row.
        // Never create a legacy shadow or scan unrelated publication history.
        row = database.prepare(`SELECT name, byte_count,
          length(CAST(wire AS BLOB)) AS actual_bytes,
          CASE WHEN length(CAST(wire AS BLOB))<=? THEN wire ELSE NULL END AS wire
          FROM publication_contracts WHERE semantic_cid=?`).get(1024 ** 2, cid);
      } finally { database.close(); }
      const after = await lstat(databasePath);
      assert.equal(after.dev, before.dev); assert.equal(after.ino, before.ino);
      if (row !== undefined) {
        assert.equal(row.name, name);
        assert.equal(typeof row.wire, 'string');
        assert.equal(Buffer.byteLength(row.wire as string), row.byte_count);
        assert.equal(row.actual_bytes, row.byte_count);
        return {value: JSON.parse(row.wire as string), storage: 'sqlite'};
      }
    }
    return {value: await readObject<Value>(join(publication, 'contracts', cidHex(cid) + '.json')), storage: 'file'};
  };
  const bindingOriginal = await readSelectedContract<DurableResultBinding>(bindingCid, 'durable_result_binding');
  const binding = bindingOriginal.value;
  assert.equal(binding.run_definition_cid, ref.runDefinitionCid);
  const definitionOriginal = await readSelectedContract<ResultDefinition>(binding.result_definition_cid, 'result_definition');
  const definition = definitionOriginal.value;
  assert.equal(definition.result_name, 'main');
  const materialCid = binding.material_generation_cid;
  const path = join(publication, 'objects', cidHex(materialCid));
  const file = await openFile(path, constants.O_RDWR | constants.O_NOFOLLOW);
  try {
    const before = await file.stat();
    assert(before.isFile() && before.nlink === 1 && before.size > 0 && before.size <= 1024 ** 2 && before.size === binding.byte_count,
      'Selected one-row fixture requires unshared bounded material');
    const bytes = await file.readFile();
    assert(bytes.length > 0 && bytes.length === binding.byte_count);
    assert.equal(hash(bytes), cidHex(materialCid));
    await writeFile(join(output, 'original-selected-generation.bin'), bytes, {flag: 'wx', mode: 0o600});
    const offset = bytes.length - 1, changed = Buffer.from([bytes[offset] ^ 1]);
    assert.equal((await file.write(changed, 0, 1, offset)).bytesWritten, 1);
    const after = await file.stat();
    assert.equal(after.dev, before.dev); assert.equal(after.ino, before.ino); assert.equal(after.size, before.size);
    return {bindingCid, resultDefinitionCid: binding.result_definition_cid, materialCid,
      metadataStorage: {binding: bindingOriginal.storage, definition: definitionOriginal.storage},
      bytes: bytes.length, offset, originalSha256: hash(bytes), device: before.dev, inode: before.ino};
  } finally {await file.close();}
}

type BoundaryReport = Binding & {
  sourceSha: string;
  observedEnvironment: unknown;
  historyProtocol: ReturnType<typeof nodeOperationProtocol>;
  ordinaryPackageManifest: string;
  mode: string;
  boundaries: Binding & {rows: Observation[]};
  cleanup: {closed: boolean; failure?: ErrorRecord};
  stateDir: string;
  selectedBoundaryPassed: boolean;
  latencyMeasured: boolean;
  fullAcceptance: boolean;
  originalRun?: RunReference;
  mutation?: Awaited<ReturnType<typeof mutateSelectedMaterial>>;
  observedBoundary?: Observation;
  firstFailure?: ErrorRecord & {step: string};
  installedPayloadsUnchanged?: boolean;
  packageFailure?: ErrorRecord;
  assessment?: ReturnType<typeof assessBoundaries>;
};

export async function runNodeUsedMaterialBoundary({manifestPath, consumer, output, controlsPath, mode = 'diagnostic'}: BoundaryInputs) {
  assert(['diagnostic', 'final'].includes(mode));
  consumer = resolve(consumer); output = resolve(output);
  const manifestBytes = await readFile(manifestPath), manifest: CollectorManifest = JSON.parse(manifestBytes.toString('utf8'));
  const controls: Controls = JSON.parse((await readFile(controlsPath)).toString('utf8'));
  assert.match(manifest.sourceSha, /^[a-f0-9]{40}$/u);
  assert.equal(controls.sourceSha, manifest.sourceSha);
  assert.equal(controls.cohortSha256, hash(manifestBytes));
  const environment = {platform: platform(), arch: arch(), osRelease: release(), node: process.version,
    cpuModel: cpus()[0].model, logicalCpus: cpus().length, memoryBytes: totalmem()};
  assert.deepEqual(controls.environment, environment);
  const protocol = nodeOperationProtocol(mode);
  assert.equal(controls.historyProtocolSha256, identity(protocol), 'Boundary requires the complete shared experiment protocol');
  const before = await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer);
  await mkdir(output, {mode: 0o700}); // Never reuse an existing state or output.
  const stateDir = join(output, 'new-state');
  const sectionIdentity: Binding = {cohortSha256: hash(manifestBytes), environmentSha256: identity(environment),
    historyProtocolSha256: controls.historyProtocolSha256};
  const report: BoundaryReport = {sourceSha: manifest.sourceSha, ...sectionIdentity, observedEnvironment: environment,
    historyProtocol: protocol, ordinaryPackageManifest: resolve(manifestPath), mode,
    boundaries: {...sectionIdentity, rows: []}, cleanup: {closed: false}, stateDir,
    selectedBoundaryPassed: false, latencyMeasured: false, fullAcceptance: false};
  const save = () => writeFile(join(output, 'boundaries.json'), JSON.stringify(report, null, 2) + '\n', {mode: 0o600});
  let client: LocalSession | undefined, active = 'public open';
  try {
    const {open}: {open: typeof openLocal} = await import(pathToFileURL(join(consumer, 'node_modules/@actql/node/index.mjs')).href);
    client = await open({stateDir});
    active = 'fresh seed and positive Result';
    const seed = protocol.boundaries.usedMaterial.seed;
    const original = await client.startSource(seed.source, {format: seed.format, requestId: 'boundary-original'});
    assert.equal((await original.wait()).status, 'succeeded');
    assert.deepEqual(await original.result(seed.result).all(), seed.expected);
    report.originalRun = original.ref;
    active = 'selected test-owned material mutation';
    report.mutation = await mutateSelectedMaterial(stateDir, original.ref, output);
    active = 'new public Result after used material changed';
    try {
      const value = await original.result(seed.result).all();
      report.observedBoundary = {case: 'used-row-tamper', outcome: 'succeeded', actualSha256: identity(value)};
    } catch (error) {
      report.observedBoundary = {case: 'used-row-tamper', outcome: 'rejected', error: errorRecord(error as ErrorFacts)};
    }
  } catch (error) {report.firstFailure = {step: active, ...errorRecord(error as ErrorFacts)};}
  finally {
    if (client !== undefined) {
      try {await client.close(); report.cleanup.closed = true;}
      catch (error) {report.cleanup.failure = errorRecord(error as ErrorFacts);}
    }
    try {
      assert.deepEqual(await verifyNodeBenchmarkPackages(manifest, manifestPath, consumer), before);
      report.installedPayloadsUnchanged = true;
    } catch (error) {report.packageFailure = errorRecord(error as ErrorFacts);}
    // Keep the observation, but never qualify it if cleanup or software
    // correspondence failed. A successful corrupt read remains a failing row.
    if (!report.firstFailure && report.cleanup.closed && report.installedPayloadsUnchanged && report.observedBoundary) {
      report.boundaries.rows.push(report.observedBoundary);
      report.selectedBoundaryPassed = report.observedBoundary.outcome === 'rejected';
    }
    report.assessment = assessBoundaries(report.boundaries.rows);
    await save();
  }
  return report;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const args = process.argv.slice(2), options: Partial<BoundaryInputs> = {};
    assert(args.length % 2 === 0);
    for (let n = 0; n < args.length; n += 2) {
      const key = ({'--manifest': 'manifestPath', '--consumer': 'consumer', '--output': 'output',
        '--controls': 'controlsPath', '--mode': 'mode'} as Record<string, keyof BoundaryInputs>)[args[n]];
      assert(key && !Object.hasOwn(options, key)); options[key] = args[n + 1];
    }
    for (const key of ['manifestPath', 'consumer', 'output', 'controlsPath'] as const) assert(options[key]);
    const report = await runNodeUsedMaterialBoundary(options as BoundaryInputs);
    console.log(JSON.stringify({sourceSha: report.sourceSha, selectedBoundaryPassed: report.selectedBoundaryPassed,
      assessment: report.assessment, fullAcceptance: false, latencyMeasured: false}));
    process.exitCode = report.selectedBoundaryPassed ? 0 : 1;
  } catch (error) {console.error((error as Error).message); process.exitCode = 2;}
}
