import {spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdir, mkdtemp, readFile, readdir, realpath, writeFile, rm, appendFile, symlink} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import test from 'node:test';
import type {TestContext} from 'node:test';
import {deflateRawSync} from 'node:zlib';
import {DEFAULT_ARTIFACT_LIMITS, openArtifactZip} from './ci-artifact-reader.mjs';
import {verifyOrdinaryParityStage, type StagedPackages} from './ordinary-parity-stage.mjs';
import {releaseParityCompanions, stagePythonReleaseParity} from './python-release-parity-stage.mjs';

type ArtifactOptions = Parameters<typeof openArtifactZip>[1];
type Patch = (bytes: Buffer) => void;
type Member = {name: string | Buffer; data?: string | Buffer; packed?: Buffer;
  method?: number; crc?: number; bytes?: number; compressedBytes?: number; flags?: number;
  needed?: number; extra?: Buffer; localExtra?: Buffer; localName?: string | Buffer;
  localPatch?: Patch; centralPatch?: Patch; descriptorPatch?: Patch; unsignedDescriptor?: boolean;
  attributes?: number; localOffset?: number};
type Archive = ReturnType<typeof zip>;

// Independent, deliberately simple fixture CRC; no product ZIP construction.
function crc32(data: Buffer) {
  let crc = 0xffffffff;
  for (const byte of data) {
    crc ^= byte;
    for (let bit = 0; bit < 8; bit++) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return (crc ^ 0xffffffff) >>> 0;
}
const sha256 = (data: Buffer) => createHash('sha256').update(data).digest('hex');

// ZIP records are authored here rather than using an archive package. Each
// optional override exists to construct a particular malformed test record.
function zip(specs: readonly Member[], {comment = Buffer.alloc(0), endPatch}: {comment?: Buffer; endPatch?: Patch} = {}) {
  const locals = [];
  const centrals = [];
  const layout = [];
  let offset = 0;
  for (const spec of specs) {
    const name = Buffer.isBuffer(spec.name) ? spec.name : Buffer.from(spec.name);
    const localName = spec.localName ? Buffer.from(spec.localName as string) : name;
    const data = Buffer.isBuffer(spec.data) ? spec.data : Buffer.from(spec.data ?? '123456789');
    const method = spec.method ?? 0;
    const packed = spec.packed ?? (method === 8 ? deflateRawSync(data) : data);
    const crc = spec.crc ?? crc32(data);
    const bytes = spec.bytes ?? data.length;
    const compressedBytes = spec.compressedBytes ?? packed.length;
    const flags = spec.flags ?? 0x0800;
    const needed = spec.needed ?? 20;
    const extra = spec.extra ?? Buffer.alloc(0);
    const localExtra = spec.localExtra ?? extra;
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(needed, 4);
    local.writeUInt16LE(flags, 6);
    local.writeUInt16LE(method, 8);
    local.writeUInt32LE(flags & 8 ? 0 : crc, 14);
    local.writeUInt32LE(flags & 8 ? 0 : compressedBytes, 18);
    local.writeUInt32LE(flags & 8 ? 0 : bytes, 22);
    local.writeUInt16LE(localName.length, 26);
    local.writeUInt16LE(localExtra.length, 28);
    spec.localPatch?.(local);
    let descriptor = Buffer.alloc(0);
    if (flags & 8) {
      const start = spec.unsignedDescriptor ? 0 : 4;
      descriptor = Buffer.alloc(start + 12);
      if (start) descriptor.writeUInt32LE(0x08074b50, 0);
      descriptor.writeUInt32LE(crc, start);
      descriptor.writeUInt32LE(compressedBytes, start + 4);
      descriptor.writeUInt32LE(bytes, start + 8);
      spec.descriptorPatch?.(descriptor);
    }
    const central = Buffer.alloc(46);
    central.writeUInt32LE(0x02014b50, 0);
    central.writeUInt16LE(0x0314, 4);
    central.writeUInt16LE(needed, 6);
    central.writeUInt16LE(flags, 8);
    central.writeUInt16LE(method, 10);
    central.writeUInt32LE(crc, 16);
    central.writeUInt32LE(compressedBytes, 20);
    central.writeUInt32LE(bytes, 24);
    central.writeUInt16LE(name.length, 28);
    central.writeUInt16LE(extra.length, 30);
    central.writeUInt32LE((spec.attributes ?? (0o100644 << 16)) >>> 0, 38);
    central.writeUInt32LE(spec.localOffset ?? offset, 42);
    spec.centralPatch?.(central);
    const localRecord = Buffer.concat([local, localName, localExtra, packed, descriptor]);
    locals.push(localRecord);
    centrals.push(Buffer.concat([central, name, extra]));
    layout.push({localOffset: offset, dataOffset: offset + 30 + localName.length + localExtra.length,
      recordBytes: localRecord.length});
    offset += localRecord.length;
  }
  const centralBytes = Buffer.concat(centrals);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(specs.length, 8);
  end.writeUInt16LE(specs.length, 10);
  end.writeUInt32LE(centralBytes.length, 12);
  end.writeUInt32LE(offset, 16);
  end.writeUInt16LE(comment.length, 20);
  endPatch?.(end);
  return {bytes: Buffer.concat([...locals, centralBytes, end, comment]), layout, centralOffset: offset};
}

async function fixture(t: TestContext, bytes: Buffer, options?: ArtifactOptions) {
  const directory = await mkdtemp(join(tmpdir(), 'ci-artifact-reader-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const path = join(directory, 'artifact.zip');
  await writeFile(path, bytes);
  const reader = await openArtifactZip(path, options);
  t.after(() => reader.close());
  return {reader, path, directory};
}

async function rejected(t: TestContext, archive: Archive | Buffer, pattern: RegExp, options?: unknown) {
  const directory = await mkdtemp(join(tmpdir(), 'ci-artifact-invalid-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const path = join(directory, 'artifact.zip');
  await writeFile(path, (archive as Archive).bytes ?? archive as Buffer);
  await assert.rejects(openArtifactZip(path, options as ArtifactOptions), pattern);
}

test('ordinary release parity binds RC and ordinary wheel workflow attempts while preserving historical custody', async t => {
  const platform = process.platform === 'linux' && process.arch === 'x64' ? 'linux-x64'
    : process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64' : undefined;
  if (!platform) return t.skip('requires a supported ordinary Python wheel platform');
  const root = await mkdtemp(join(tmpdir(), 'ci-artifact-parity-custody-'));
  t.after(() => rm(root, {recursive: true, force: true}));
  const source = 'd'.repeat(40);
  const pipReport = Buffer.from('{"version":"1","install":[]}');
  const custodyPath = join(root, 'custody.json'), selectionPath = join(root, 'python-wheel-producers.json');
  const rc = {run: 71, attempt: 2}, ordinary = {run: 83, attempt: 3};

  async function retainArtifact(family: string, member: string, manifest: Record<string, unknown>, id: number) {
    const archive = join(root, family + '.zip'), directory = join(root, family);
    const bytes = Buffer.from(JSON.stringify(manifest));
    const manifestFile = member.endsWith('cohort.json') ? 'cohort.json' : 'release.json';
    await mkdir(directory, {recursive:true});
    await writeFile(join(directory, manifestFile), bytes);
    const members: Member[] = [{name:member, data:bytes}];
    if (family === 'python') members.push({name:'pip-report.json', data:pipReport});
    const archived = zip(members).bytes;
    await writeFile(archive, archived);
    const manifestSha256 = sha256(bytes);
    return {origin:{id, archiveSha256:sha256(archived), manifestSha256}, stage:{archive,directory,manifestSha256}};
  }

  const companion = {sourceSha:source, cohort:{packageVersion:'0.0.3'}};
  const node = await retainArtifact('node','node-release-rc/release.json',companion,111);
  const native = await retainArtifact('native','release.json',companion,112);
  const pythonManifest = {source_sha:source, platform, package_version:'0.0.3'};
  const python = await retainArtifact('python','cohort/cohort.json',pythonManifest,113);
  const stage = {sourceSha:source,custody:custodyPath,
    node:{...node.stage,kind:'release'}, native:native.stage, python:{...python.stage,
      interpreter:join(root,'python-bin'),consumer:join(root,'site-packages'),pipReport:join(root,'pip.json'),
      producerSelection:selectionPath}} satisfies StagedPackages;
  const pinnedArtifact = [node,native,python].map(artifact => artifact.origin);
  const selection = {sourceSha:source,runId:String(ordinary.run),attempt:String(ordinary.attempt),
    producers:['linux-x64','darwin-arm64'].map(family => ({
      platform:family,adapter:'python',artifactId:String(family === platform ? python.origin.id : 114),
      artifactDigest:'sha256:' + (family === platform ? python.origin.archiveSha256 : '7'.repeat(64)),
      artifactName:`python-wheel-acceptance-${family}-${ordinary.run}-${ordinary.attempt}`,
      eventHeadSha:source,sourceSignatureVerified:true,runId:String(ordinary.run),attempt:ordinary.attempt,
      sourceTreeSha:'e'.repeat(40),producerJobId:family === 'linux-x64' ? 301 : 302,
    }))};
  const retainJson = async (path: string, value: unknown) => {
    const bytes = Buffer.from(JSON.stringify(value));
    await writeFile(path, bytes);
    return sha256(bytes);
  };
  const pythonSelectionSha256 = await retainJson(selectionPath, selection);
  const original = {kind:'release-ordinary-parity-custody/1',source,...rc,packageVersion:'0.0.3',pythonSelectionSha256,
    artifacts:{node:{...node.origin,...rc},native:{...native.origin,...rc},python:{...python.origin,...ordinary}}};
  const run = async (value: unknown = original, input: StagedPackages = stage) =>
    verifyOrdinaryParityStage(input, await retainJson(custodyPath, value));
  const admitted = await run();
  assert.equal(admitted.kind, original.kind);
  assert.equal(admitted.packageVersion, '0.0.3');
  assert.deepEqual(admitted.originalPythonReport, pipReport);
  assert.deepEqual(admitted.artifacts.map(({artifactId, run, attempt}) => [artifactId,run,attempt]),
    [[111,71,2],[112,71,2],[113,83,3]]);
  assert.equal(admitted.pythonSelectionSha256, pythonSelectionSha256);
  const wrongCompanion = structuredClone(original);
  wrongCompanion.artifacts.native.attempt++;
  await assert.rejects(run(wrongCompanion), /Foreign companion release workflow attempt: native/u);
  const crossed = structuredClone(original);
  crossed.artifacts.python.run = rc.run;
  await assert.rejects(run(crossed), /separately admitted ordinary Python producer/u);
  await assert.rejects(run({...original,kind:'release-ordinary-parity-custody/2'}), /Unsupported artifact custody kind/u);
  await assert.rejects(run(original, {...stage,node:{...stage.node,kind:'development'}}), /requires the v0.0.3 release packages/u);
  const foreignSelection = structuredClone(selection);
  foreignSelection.producers.find(item => item.platform === platform)!.sourceSignatureVerified = false;
  const unsigned = await retainJson(selectionPath, foreignSelection);
  await assert.rejects(run(), /producer selection changed/u);
  await assert.rejects(run({...original,pythonSelectionSha256:unsigned}), /Foreign signed ordinary Python platform artifact/u);
  const withForeignAttempt = await retainJson(selectionPath, {...selection,attempt:'4'});
  await assert.rejects(run({...original,pythonSelectionSha256:withForeignAttempt}), /Foreign ordinary Python selection source, run or attempt/u);
  const foreignTree = structuredClone(selection);
  foreignTree.producers[1]!.sourceTreeSha = 'f'.repeat(40);
  const differentTrees = await retainJson(selectionPath, foreignTree);
  await assert.rejects(run({...original,pythonSelectionSha256:differentTrees}), /Foreign or repeated ordinary Python producer/u);
  const foreignDigest = structuredClone(selection);
  foreignDigest.producers.find(item => item.platform === platform)!.artifactDigest = 'sha256:' + '8'.repeat(64);
  const crossedDigests = await retainJson(selectionPath, foreignDigest);
  await assert.rejects(run({...original,pythonSelectionSha256:crossedDigests}), /Foreign selected ordinary Python platform archive/u);
  await retainJson(selectionPath, selection);
  const {producerSelection:_selection, ...legacyPython} = stage.python;
  const legacy = {source,...rc,artifacts:{node:pinnedArtifact[0],native:pinnedArtifact[1],python:pinnedArtifact[2]}};
  await assert.rejects(run(legacy), /requires release custody/u);
  const historical = await run(legacy, {...stage,python:legacyPython});
  assert.equal(historical.kind, undefined);
  assert.equal(historical.artifacts[2]?.run, undefined);
  assert.deepEqual(historical.originalPythonReport, pipReport);
});

test('RC parity stages only pinned release members and ties them to the original installed Python producer', async t => {
  const platform = process.platform === 'linux' && process.arch === 'x64' ? 'linux-x64'
    : process.platform === 'darwin' && process.arch === 'arm64' ? 'darwin-arm64' : undefined;
  if (!platform) return t.skip('requires a supported ordinary Python wheel platform');
  const root = await realpath(await mkdtemp(join(tmpdir(),'ci-artifact-rc-parity-stage-')));
  t.after(() => rm(root,{recursive:true,force:true}));
  const cohort = join(root,'packages/cohort');
  await mkdir(cohort,{recursive:true});
  const source = 'a'.repeat(40), pythonRun = 99, pythonAttempt = 4;
  const wheels = ['actql','actql-sdk','actql-local-runtime'].map((distribution,index) => ({
    distribution,file:`${distribution.replaceAll('-','_')}-0.0.3-py3-none-any.whl`,bytes:9,sha256:String(index+1).repeat(64),
  }));
  const wheelManifest = Buffer.from(JSON.stringify({source_sha:source,platform,package_version:'0.0.3',
    module_sha256:'c'.repeat(64),image_sha256:'d'.repeat(64),core_abi:160,wheels}));
  const linux = platform === 'linux-x64', pythonVersion = '3.12.12';
  const pip = (prefix: string) => ({
    version:'1',environment:{sys_platform:linux?'linux':'darwin',platform_machine:linux?'x86_64':'arm64',
      implementation_name:'cpython',python_version:'3.12',python_full_version:pythonVersion},
    install:[...wheels.map(wheel => ({metadata:{name:wheel.distribution,version:'0.0.3'},is_yanked:false,
      download_info:{url:'file://'+prefix+wheel.file,archive_info:{hashes:{sha256:wheel.sha256}}}})),
    {metadata:{name:'wasmtime',version:'51.0.0'},is_yanked:false,
      download_info:{url:'https://files.pythonhosted.org/packages/12/ab/abcd/wasmtime-51.0.0-py3-none-any.whl',
        archive_info:{hashes:{sha256:'9'.repeat(64)}}}}],
  });
  const pipReport = Buffer.from(JSON.stringify(pip('/original/')));
  const pyZip = zip([{name:'cohort/cohort.json',data:wheelManifest},{name:'pip-report.json',data:pipReport}]).bytes;
  await writeFile(join(root,'wheels.zip'),pyZip);
  await writeFile(join(cohort,'cohort.json'),wheelManifest);
  const python = {id:303,run:pythonRun,attempt:pythonAttempt,archiveSha256:sha256(pyZip),manifestSha256:sha256(wheelManifest)};
  const producers = ['linux-x64','darwin-arm64'].map((item,index) => ({
    platform:item,adapter:'python',artifactId:item === platform ? '303' : '304',
    artifactDigest:'sha256:'+(item === platform ? python.archiveSha256 : 'c'.repeat(64)),
    artifactName:`python-wheel-acceptance-${item}-${pythonRun}-${pythonAttempt}`,
    eventHeadSha:source,sourceSignatureVerified:true,sourceTreeSha:'d'.repeat(40),
    producerJobId:3010+index,runId:String(pythonRun),attempt:pythonAttempt,
  }));
  const selection = Buffer.from(JSON.stringify({sourceSha:source,runId:String(pythonRun),attempt:String(pythonAttempt),producers}));
  await writeFile(join(root,'python-wheel-producers.json'),selection);

  async function companion(family: string, prefix: string, id: number, names: string[], changed = false) {
    const packages = names.map((name,index) => ({name,version:'0.0.3',file:`${family}-${index}.tgz`,
      bytes:4,sha256:sha256(Buffer.from('test'))}));
    const manifest = Buffer.from(JSON.stringify({sourceSha:source,cohort:{packageVersion:'0.0.3'},packages}));
    const archive = zip([{name:prefix+'release.json',data:manifest},{name:prefix+'unselected.txt',data:'not extracted'},
      ...packages.map((item,index) => ({name:prefix+item.file,data:changed && index === 0 ? 'fake' : 'test'}))]).bytes;
    await writeFile(join(root,family+'-release.zip'),archive);
    return {id,archiveSha256:sha256(archive),manifestSha256:sha256(manifest)};
  }
  const nodeNames = ['@actql/client-wire','@actql/local-node','@actql/node','@actql/sdk'];
  const nativeNames = ['@actql/cli-darwin-arm64','@actql/cli-linux-x64-gnu','actql'];
  const node = await companion('node','node-release-rc/',301,nodeNames);
  const native = await companion('native','',302,nativeNames);
  const env = {GITHUB_RUN_ID:'70',GITHUB_RUN_ATTEMPT:'2',NODE_ARTIFACT_ID:'301',NATIVE_ARTIFACT_ID:'302',
    NODE_ARTIFACT_DIGEST:'sha256:'+node.archiveSha256,NODE_MANIFEST_SHA256:node.manifestSha256,
    NATIVE_ARTIFACT_DIGEST:native.archiveSha256,NATIVE_MANIFEST_SHA256:native.manifestSha256};
  const selected = releaseParityCompanions(env);
  assert.deepEqual([selected.node,selected.native],[node,native]);
  assert.throws(() => releaseParityCompanions({...env,NATIVE_ARTIFACT_ID:'0'}), /Missing exact Native RC artifact/u);
  const identity = {source,...selected.rc,selectionSha256:sha256(selection)};
  const interpreter = Buffer.from('#!/bin/sh\nexit 78\n');
  const interpreterIdentity = {python:pythonVersion,pythonExecutableSha256:sha256(interpreter)};
  const installed = {executable:join(root,'consumer/venv/bin/python'),sitePackages:join(root,'consumer/venv/lib/python3.12/site-packages'),
    producerPipReportSha256:sha256(pipReport),interpreterIdentity,runtime:{moduleSha256:'c'.repeat(64),imageSha256:'d'.repeat(64)}};
  const stage = (nodeOrigin = node, originalInstall = installed) =>
    stagePythonReleaseParity(root,identity,nodeOrigin,native,python,originalInstall);
  const stageDir = join(root,'parity-stage'), staging = join(stageDir,'staging.json');
  await assert.rejects(stage({...node,archiveSha256:native.archiveSha256}), /SHA-256 mismatch/u);
  await assert.rejects(readFile(staging), {code:'ENOENT'});
  await rm(stageDir,{recursive:true});
  const changed = await companion('node','node-release-rc/',301,nodeNames,true);
  await assert.rejects(stage(changed), /Foreign original node release member/u);
  await assert.rejects(readFile(staging), {code:'ENOENT'});
  await rm(stageDir,{recursive:true});
  assert.deepEqual(await companion('node','node-release-rc/',301,nodeNames),node);
  await assert.rejects(stage(node,{...installed,producerPipReportSha256:'b'.repeat(64)}),
    /producer report differs from the original selected ZIP member/u);
  await assert.rejects(readFile(staging), {code:'ENOENT'});
  await rm(stageDir,{recursive:true});
  const receipt = await stage();
  assert.equal(receipt.stagePath,staging);
  assert.equal(receipt.producerPipReportSha256,sha256(pipReport));
  assert.deepEqual(receipt.origin.artifacts.map(({artifactId,run,attempt}) => [artifactId,run,attempt]),
    [[301,70,2],[302,70,2],[303,99,4]]);
  assert.deepEqual((await readdir(join(stageDir,'node'))).sort(),['node-0.tgz','node-1.tgz','node-2.tgz','node-3.tgz','release.json']);
  assert.deepEqual((await readdir(join(stageDir,'native'))).sort(),['native-0.tgz','native-1.tgz','native-2.tgz','release.json']);
  const selectedStage = JSON.parse(await readFile(staging,'utf8')).python;
  assert.equal(selectedStage.interpreter,installed.executable);
  assert.deepEqual(selectedStage.interpreterIdentity,interpreterIdentity);
  assert.equal(selectedStage.packageVersion,'0.0.3');
  assert.deepEqual(selectedStage.runtime,installed.runtime);
  await rm(stageDir,{recursive:true});
  const venv = join(root,'consumer/venv');
  await mkdir(join(venv,'bin'),{recursive:true});
  await mkdir(installed.sitePackages,{recursive:true});
  await writeFile(installed.executable,interpreter,{mode:0o700});
  const producerAcceptance = Buffer.from(JSON.stringify({source_sha:source,platform,package_version:'0.0.3',
    cohort_sha256:python.manifestSha256,normal_wheel_install:true,public_local_accepted:true}));
  const consumerPip = Buffer.from(JSON.stringify(pip('/consumer/')));
  await writeFile(join(root,'packages/acceptance.json'),producerAcceptance);
  await writeFile(join(root,'packages/pip-report.json'),pipReport);
  await writeFile(join(root,'consumer/pip-report.json'),consumerPip);
  await writeFile(join(root,'archive.json'),JSON.stringify({sourceSha:source,platform,
    ...python,producerAcceptanceSha256:sha256(producerAcceptance),producerReportSha256:sha256(pipReport)}));
  await writeFile(join(root,'consumer.json'),JSON.stringify({venv,sitePackages:installed.sitePackages,
    interpreterIdentity:{python:pythonVersion,pythonExecutableSha256:sha256(interpreter)},
    producerReportSha256:sha256(pipReport),consumerReportSha256:sha256(consumerPip)}));
  const cli = fileURLToPath(new URL('./python-release-cold-archive.mjs',import.meta.url));
  const invocation = spawnSync(process.execPath,[cli,'stage-parity',root,source,sha256(selection),platform],
    {encoding:'utf8',env:{...process.env,...env}});
  assert.ifError(invocation.error);
  assert.equal(invocation.status,0,invocation.stderr);
  assert.deepEqual(JSON.parse(invocation.stdout),receipt);
});

test('reads stored/deflated files and both descriptor layouts without extraction', async t => {
  const specs = [
    {name: 'reports/', data: '', attributes: (0o40755 << 16) | 16},
    {name: 'reports/plain.txt'},
    {name: 'reports/data.json', data: '{"ok":true,"samples":[1,2]}', method: 8, flags: 0x0808},
    {name: 'reports/unsigned.txt', data: 'unsigned', method: 8, flags: 0x0808, unsignedDescriptor: true},
    {name: 'empty', data: ''},
    {name: 'empty-deflated', data: '', method: 8},
    {name: 'cafe\u0301.json', data: '{}'},
  ];
  const archive = zip(specs, {comment: Buffer.from('comment PK\u0005\u0006 is not an EOCD')});
  const {reader, directory} = await fixture(t, archive.bytes, {expectedSha256: `sha256:${sha256(archive.bytes)}`});
  assert.equal(reader.sha256, sha256(archive.bytes));
  assert.equal(reader.compressedBytes, archive.bytes.length);
  assert.deepEqual(reader.entries[0], {path: 'reports/plain.txt', bytes: 9, compressedBytes: 9});
  assert.equal(reader.entries.length, 6);
  assert.equal((await reader.read('reports/plain.txt')).toString(), '123456789');
  assert.equal(await reader.digest('reports/plain.txt'), '15e2b0d3c33891ebb0f1ef609ec419420c20e320ce94c65fbc8c3312448eb225');
  assert.deepEqual(await reader.json('reports/data.json'), {ok: true, samples: [1, 2]});
  assert.equal((await reader.read('reports/unsigned.txt')).toString(), 'unsigned');
  assert.equal((await reader.read('empty')).length, 0);
  assert.equal((await reader.read('empty-deflated')).length, 0);
  assert.deepEqual(await reader.json('café.json'), {});
  const {readdir} = await import('node:fs/promises');
  assert.deepEqual(await readdir(directory), ['artifact.zip']);
  assert.ok(Object.isFrozen(reader) && Object.isFrozen(reader.entries) && Object.isFrozen(reader.entries[0]));
});

test('empty ZIP and ASCII names without UTF-8 flag are supported', async t => {
  const {reader} = await fixture(t, zip([]).bytes);
  assert.deepEqual(reader.entries, []);
  const {reader: ascii} = await fixture(t, zip([{name: 'ascii', flags: 0}]).bytes);
  assert.equal((await ascii.read('ascii')).toString(), '123456789');
});

test('rejects unsafe and ambiguous paths', async t => {
  for (const name of ['../escape', '/absolute', '//server/share', 'C:/drive', 'C:drive', 'a\\b',
    'a/../b', './a', 'a/./b', 'a//b', 'a///', '', '/', 'a\0b', 'a\nb']) {
    await t.test(JSON.stringify(name), inner => rejected(inner, zip([{name}]), /unsafe member path|empty member name/u));
  }
});

test('rejects invalid/legacy filenames and normalized duplicates', async t => {
  await rejected(t, zip([{name: Buffer.from([0xff])}]), /invalid UTF-8/u);
  await rejected(t, zip([{name: 'café', flags: 0}]), /non-UTF-8/u);
  for (const names of [['same', 'same'], ['café', 'cafe\u0301'], ['a', 'a/']]) {
    const specs = names.map(name => ({name, data: '', attributes: 0}));
    await rejected(t, zip(specs), /duplicate normalized/u);
  }
  await rejected(t, zip([{name: 'a'}, {name: 'a/b'}]), /ancestor/u);
});

test('rejects symlinks, special files and inconsistent directory metadata', async t => {
  for (const kind of [0o120777, 0o20600, 0o60600, 0o10600, 0o140600]) {
    await rejected(t, zip([{name: 'link', attributes: kind << 16}]), /symlink or special/u);
  }
  await rejected(t, zip([{name: 'dir', data: '', attributes: (0o40755 << 16) | 16}]), /inconsistent member type/u);
  await rejected(t, zip([{name: 'dir/', data: '', attributes: 0o100644 << 16}]), /inconsistent member type/u);
  await rejected(t, zip([{name: 'dir/', data: 'payload', attributes: 0o40755 << 16}]), /directory has a payload/u);
  await rejected(t, zip([{name: 'volume', attributes: 8}]), /inconsistent member type/u);
});

test('rejects encryption, unsupported flags/methods/versions, multi-disk and ZIP64', async t => {
  for (const flags of [1, 0x40, 0x2000]) {
    await rejected(t, zip([{name: 'a', flags}]), /encrypted/u);
  }
  await rejected(t, zip([{name: 'a', flags: 0x10}]), /flags are unsupported/u);
  await rejected(t, zip([{name: 'a', flags: 2}]), /invalid stored-member flags/u);
  await rejected(t, zip([{name: 'a', method: 12}]), /compression method/u);
  await rejected(t, zip([{name: 'a', needed: 21}]), /ZIP version/u);
  await rejected(t, zip([{name: 'a', needed: 45}]), /ZIP64/u);
  await rejected(t, zip([{name: 'a', extra: Buffer.from([1, 0, 0, 0])}]), /ZIP64/u);
  await rejected(t, zip([{name: 'a', bytes: 0xffffffff}]), /ZIP64/u);
  await rejected(t, zip([{name: 'a', centralPatch: h => h.writeUInt16LE(1, 34)}]), /multi-disk/u);
  await rejected(t, zip([{name: 'a'}], {endPatch: h => h.writeUInt16LE(1, 4)}), /multi-disk/u);
  await rejected(t, zip([{name: 'a'}], {endPatch: h => h.writeUInt16LE(0xffff, 10)}), /ZIP64/u);
});

test('enforces compressed/member/total/count/ratio/JSON bounds and limit validation', async t => {
  assert.equal(DEFAULT_ARTIFACT_LIMITS.maxCompressedBytes, 512 * 1024 * 1024);
  assert.equal(DEFAULT_ARTIFACT_LIMITS.maxMemberBytes, 256 * 1024 * 1024);
  assert.equal(DEFAULT_ARTIFACT_LIMITS.maxTotalBytes, 8 * 1024 ** 3);
  assert.equal(DEFAULT_ARTIFACT_LIMITS.maxEntries, 20_000);
  assert.equal(DEFAULT_ARTIFACT_LIMITS.maxCompressionRatio, 2_000);
  assert.equal(DEFAULT_ARTIFACT_LIMITS.maxJsonBytes, 160 * 1024 * 1024);
  const archive = zip([{name: 'a'}, {name: 'b'}]);
  await rejected(t, archive, /compressed archive bytes exceed/u, {limits: {maxCompressedBytes: 30}});
  await rejected(t, archive, /member logical bytes exceed/u, {limits: {maxMemberBytes: 8}});
  await rejected(t, archive, /total logical bytes exceed/u, {limits: {maxTotalBytes: 17}});
  await rejected(t, archive, /member count exceeds/u, {limits: {maxEntries: 1}});
  await rejected(t, zip([{name: 'ratio', data: 'x'.repeat(4096), method: 8}]), /compression ratio/u,
    {limits: {maxCompressionRatio: 2}});
  for (const limits of [{maxEntries: 20_001}, {maxEntries: 0}, {maxEntries: 1.5}, {unknown: 1}, null, []]) {
    await rejected(t, archive, /limit/u, {limits});
  }
  const {reader} = await fixture(t, zip([{name: 'a.json', data: '{"x":1}'}]).bytes, {limits: {maxJsonBytes: 6}});
  await assert.rejects(reader.json('a.json'), /JSON bytes exceed limit/u);
  assert.equal((await reader.read('a.json')).length, 7);
});

test('requires expected digest to match the complete archive', async t => {
  const archive = zip([{name: 'a'}]);
  await rejected(t, archive, /SHA-256 mismatch/u, {expectedSha256: '0'.repeat(64)});
  for (const expectedSha256 of ['', 'abc', null, 1]) {
    await rejected(t, archive, /invalid expected SHA-256/u, {expectedSha256});
  }
  const modified = Buffer.from(archive.bytes);
  modified[archive.layout[0].dataOffset] ^= 1;
  await rejected(t, modified, /SHA-256 mismatch/u, {expectedSha256: sha256(archive.bytes)});
});

test('rejects malformed records, truncation, trailing data and bad directory extents', async t => {
  const archive = zip([{name: 'a'}]);
  await rejected(t, Buffer.alloc(2), /truncated/u);
  await rejected(t, archive.bytes.subarray(0, -1), /end-of-central-directory/u);
  await rejected(t, Buffer.concat([archive.bytes, Buffer.from('extra')]), /end-of-central-directory/u);
  await rejected(t, zip([{name: 'a'}], {endPatch: h => h.writeUInt32LE(1, 16)}), /extent/u);
  await rejected(t, zip([{name: 'a'}], {endPatch: h => { h.writeUInt16LE(2, 8); h.writeUInt16LE(2, 10); }}), /range/u);
  await rejected(t, zip([{name: 'a', extra: Buffer.from([3, 0, 5, 0])}]), /truncated extra field payload/u);
  await rejected(t, zip([{name: 'a', extra: Buffer.from([3, 0])}]), /truncated extra field/u);
  await rejected(t, zip([{name: 'a', localExtra: Buffer.from([3, 0])}]), /truncated extra field/u);
  await rejected(t, zip([{name: 'a', centralPatch: h => h.writeUInt32LE(0, 0)}]), /central-directory member/u);
  await rejected(t, zip([{name: 'a', localPatch: h => h.writeUInt32LE(0, 0)}]), /local member header/u);
});

test('rejects local/central disagreement, invalid descriptors and overlapping records', async t => {
  await rejected(t, zip([{name: 'central', localName: 'changed'}]), /names disagree/u);
  for (const localPatch of [(h: Buffer) => h.writeUInt16LE(8, 8), (h: Buffer) => h.writeUInt16LE(10, 4),
    (h: Buffer) => h.writeUInt16LE(0, 6), (h: Buffer) => h.writeUInt32LE(1, 10)]) {
    await rejected(t, zip([{name: 'a', localPatch}]), /headers disagree/u);
  }
  for (const position of [14, 18, 22]) {
    await rejected(t, zip([{name: 'a', localPatch: h => h.writeUInt32LE(1, position)}]), /sizes or CRC disagree/u);
  }
  await rejected(t, zip([{name: 'a', flags: 0x0808, descriptorPatch: h => h.writeUInt32LE(123, 4)}]), /data descriptor/u);
  await rejected(t, zip([{name: 'a', flags: 0x0808, localPatch: h => h.writeUInt32LE(123, 18)}]), /sizes or CRC disagree/u);
  const inner = zip([{name: 'inner'}]);
  const innerRecord = inner.bytes.subarray(0, inner.centralOffset);
  await rejected(t, zip([{name: 'outer', data: innerRecord}, {name: 'inner', localOffset: 35}]), /overlapping/u);
  await rejected(t, zip([{name: 'a', method: 8, compressedBytes: 10_000}]), /payload overlaps/u);
  await rejected(t, zip([{name: 'a', bytes: 8}]), /stored-member sizes disagree/u);
});

test('validates actual CRC/length and bounds dishonest or invalid deflate payloads', async t => {
  const {reader} = await fixture(t, zip([
    {name: 'crc', crc: 0},
    {name: 'short', method: 8, bytes: 10},
    {name: 'bomb', method: 8, data: 'x'.repeat(1024 * 1024), bytes: 32},
    {name: 'invalid', method: 8, packed: Buffer.from('invalid deflate')},
    {name: 'truncated', method: 8, packed: deflateRawSync(Buffer.from('123456789')).subarray(0, -1)},
    {name: 'trailing', method: 8, packed: Buffer.concat([deflateRawSync(Buffer.from('123456789')), Buffer.from('extra')])},
    {name: 'good'},
  ]).bytes);
  await assert.rejects(reader.read('crc'), /CRC mismatch/u);
  await assert.rejects(reader.digest('crc'), /CRC mismatch/u);
  await assert.rejects(reader.read('short'), /logical byte count mismatch/u);
  await assert.rejects(reader.read('bomb'), /inflated member exceeds/u);
  await assert.rejects(reader.read('invalid'));
  await assert.rejects(reader.read('truncated'));
  await assert.rejects(reader.read('trailing'), /trailing bytes in deflated/u);
  assert.equal((await reader.read('good')).toString(), '123456789');
});

test('JSON is parsed as data with strict UTF-8 and errors do not poison subsequent reads', async t => {
  const {reader} = await fixture(t, zip([
    {name: 'invalid.json', data: '{'},
    {name: 'encoding.json', data: Buffer.from([34, 0xff, 34])},
    {name: 'data.json', data: '{"__proto__":{"polluted":true},"script":"throw Error()"}'},
  ]).bytes);
  await assert.rejects(reader.json('invalid.json'), /invalid JSON/u);
  await assert.rejects(reader.json('encoding.json'), /invalid UTF-8/u);
  const data = await reader.json('data.json') as {script: unknown};
  assert.equal(data.script, 'throw Error()');
  assert.equal(Object.hasOwn(data, '__proto__'), true);
  assert.equal(({} as {polluted?: unknown}).polluted, undefined);
  await assert.rejects(reader.read('../missing'), /not found/u);
});

test('large digest streams through bounded chunks and concurrent operations serialize', async t => {
  const data = Buffer.alloc(2 * 1024 * 1024, 0x61);
  const {reader} = await fixture(t, zip([{name: 'large', data, method: 8}, {name: 'small'}]).bytes);
  const [digest, small] = await Promise.all([reader.digest('large'), reader.read('small')]);
  assert.equal(digest, sha256(data));
  assert.equal(small.toString(), '123456789');
});

test('detects mutation, refuses symlink inputs, and closes idempotently after queued work', async t => {
  const {reader, path, directory} = await fixture(t, zip([{name: 'a'}]).bytes);
  const pending = reader.read('a');
  const closing = reader.close();
  assert.equal(reader.close(), closing);
  assert.equal((await pending).toString(), '123456789');
  await closing;
  await assert.rejects(reader.read('a'), /closed/u);
  const link = join(directory, 'link.zip');
  await symlink(path, link);
  await assert.rejects(openArtifactZip(link), /ELOOP/u);
  const {reader: changing, path: changingPath} = await fixture(t, zip([{name: 'a'}]).bytes);
  await appendFile(changingPath, 'x');
  await assert.rejects(changing.read('a'), /archive changed/u);
});


test('repeated streaming reads do not retain FileHandle close listeners', async t => {
  const {reader} = await fixture(t, zip([{name: 'many', method: 8}]).bytes);
  const warnings: Error[] = []; const capture = (warning: Error) => warnings.push(warning);
  process.on('warning', capture); t.after(() => process.off('warning', capture));
  for (let i = 0; i < 32; i++) assert.equal(await reader.digest('many'), sha256(Buffer.from('123456789')));
  await new Promise<void>(resolve => setImmediate(resolve));
  assert.equal(warnings.filter(w => w.name === 'MaxListenersExceededWarning').length, 0);
});
test('FIFO archive input is rejected without waiting for a writer', {skip: process.platform === 'win32'}, async t => {
  const directory = await mkdtemp(join(tmpdir(), 'ci-artifact-fifo-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const path = join(directory, 'input.zip');
  const result = spawnSync('mkfifo', [path]);
  assert.equal(result.status, 0);
  await assert.rejects(openArtifactZip(path), /regular file/);
});
