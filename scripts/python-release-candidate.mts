import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {realpath} from 'node:fs/promises';
import {join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {originalJson, verifyPythonColdArchives} from './python-release-cold-archive.mjs';
import {releaseParityCompanions} from './python-release-parity-stage.mjs';

const platformNames = ['linux-x64','darwin-arm64'] as const;
const sha = (value: string) => createHash('sha256').update(value).digest('hex');
const digest = /^[a-f0-9]{64}$/u;
const cid = /^sha256:[a-f0-9]{64}$/u;
const artifactId = /^[1-9][0-9]*$/u;
const commit = /^[a-f0-9]{40}$/u;

function record(value: unknown) {
  assert(value && typeof value === 'object' && !Array.isArray(value), 'Expected original Python release receipt');
  return value as Record<string, unknown>;
}

function field(value: unknown, format: RegExp, message: string) {
  assert(typeof value === 'string' && format.test(value),message);
  return value;
}

function pid(value: unknown) {
  assert(typeof value === 'number' && Number.isSafeInteger(value) && value > 0,'Missing original release parity process');
  return value;
}

type Original = Awaited<ReturnType<typeof verifyPythonColdArchives>>['platforms'][number];
type CompanionPins = ReturnType<typeof releaseParityCompanions>;

function expectedWheel(original: Original, distribution: string) {
  const wheel = original.wheels.find(member => member.distribution === distribution);
  assert(wheel,'Missing original wheel: ' + distribution);
  return wheel;
}

function ordinaryProducer(receipt: Record<string, unknown>, original: Original, sourceSha: string) {
  assert.equal(receipt.sourceSha,sourceSha,'Foreign original wheel producer source');
  const runId = field(receipt.runId,artifactId,'Missing original wheel run');
  const attempt = field(receipt.attempt,artifactId,'Missing original wheel attempt');
  assert(Array.isArray(receipt.producers) && receipt.producers.length === platformNames.length);
  const producer = record(receipt.producers[platformNames.indexOf(original.platform)]);
  const id = field(producer.artifactId,artifactId,'Missing original wheel artifact ID');
  const name = `python-wheel-acceptance-${original.platform}-${runId}-${attempt}`;
  assert(producer.platform === original.platform && producer.repository === 'actql/actql' &&
    producer.sourceSignatureVerified === true && producer.eventHeadSha === sourceSha &&
    producer.runId === runId && String(producer.attempt) === attempt && producer.artifactName === name,
  'Foreign ordinary wheel producer');
  const producerJobId = pid(producer.producerJobId);
  const archiveDigest = field(producer.artifactDigest,cid,'Missing original wheel archive digest');
  return {id,name,runId,attempt,producerJobId,archiveSha256:archiveDigest.slice(7)};
}

function verifyParityProcesses(receipt: Record<string, unknown>) {
  const selected = ['node','native','python-sync','python-async'];
  assert(Array.isArray(receipt.observations) && receipt.observations.length === selected.length,
    'Missing the four original release parity facades');
  for (const [index,raw] of receipt.observations.entries()) {
    const row = record(raw), facade = selected[index], native = facade === 'native';
    assert(row.facade === facade && row.resultName === (facade === 'node' ? 'main' : 'answer'),
      'Missing original named release parity result');
    field(row.runDefinitionCid,cid,'Missing original release parity Run');
    field(row.originalResultManifestCid,cid,'Missing original release parity Result manifest');
    field(row.requestSha256,digest,'Missing original release parity request digest');
    field(row.observationSha256,digest,'Missing original release parity observation digest');
    const phases = native ? ['open','start-wait','saved-0'] : ['fresh','saved'];
    assert(Array.isArray(row.observations) && row.observations.length === phases.length,'Missing release parity processes');
    const seen = new Set<number>();
    const acknowledgements = [];
    for (const [position,item] of row.observations.entries()) {
      const process = record(item);
      const originalPid = pid(process.pid);
      assert(process.firstClose === true && !seen.has(originalPid) &&
        (native ? process.label : process.phase) === phases[position], 'Missing original release parity first close or distinct Saved process');
      seen.add(originalPid);
      if (native) {
        field(process.stdoutSha256,digest,'Missing original Native stdout digest');
        field(process.stderrSha256,digest,'Missing original Native first-close digest');
      } else {
        field(process.observationSha,digest,'Missing original SDK observation digest');
        field(process.waitSha,digest,'Missing original SDK process wait digest');
        acknowledgements.push(field(process.ack,cid,'Missing original SDK delivery acknowledgement'));
      }
    }
    const ack = native ? row.acknowledgements : acknowledgements;
    assert(Array.isArray(ack) && ack.length === 2 && ack[0] !== ack[1],'Missing distinct original release parity acknowledgements');
    for (const value of ack) field(value,cid,'Missing original release parity acknowledgement');
  }
}

async function verifyRetainedReleaseParity(root: string, sourceSha: string, selectionSha256: string, original: Original,
  producer: ReturnType<typeof ordinaryProducer>, pins: CompanionPins) {
  const [parity,stage,transport,receipt,nodeManifest,nativeManifest,archivedConsumer] = await Promise.all([
    originalJson(root,'public-parity/release-parity.json'),
    originalJson(root,'parity-stage/staging.json'),
    originalJson(root,'parity-stage/custody.json'),
    originalJson(root,'parity-stage-result.json'),
    originalJson(root,'parity-stage/node/release.json'),
    originalJson(root,'parity-stage/native/release.json'),
    originalJson(root,'consumer.json'),
  ]);
  const manifests = {node:pins.node.manifestSha256,native:pins.native.manifestSha256,python:original.cohortSha256};
  const artifacts = {
    node:{...pins.node,...pins.rc},
    native:{...pins.native,...pins.rc},
    python:{id:Number(producer.id),archiveSha256:producer.archiveSha256,manifestSha256:original.cohortSha256,
      run:Number(producer.runId),attempt:Number(producer.attempt)},
  };
  assert.deepEqual(transport.value,{kind:'release-ordinary-parity-custody/1',source:sourceSha,...pins.rc,
    packageVersion:'0.0.3',pythonSelectionSha256:selectionSha256,artifacts},'Foreign original RC companion or ordinary wheel artifact');
  const origin = record(parity.value.artifactOrigin);
  assert(parity.value.kind === 'actql-ordinary-release-select-one/0.1' && parity.value.sourceSha === sourceSha &&
    parity.value.registryCloseReturned === true && parity.value.fixtureSqlSha256 === sha('SELECT 1 AS n') &&
    parity.value.rowSha256 === sha('{"n":1}\n') && parity.value.rowBytes === 8 &&
    origin.kind === 'release-ordinary-parity-custody/1' && origin.packageVersion === '0.0.3' &&
    origin.source === sourceSha && origin.run === pins.rc.run && origin.attempt === pins.rc.attempt &&
    origin.custodySha256 === transport.sha256 && origin.pythonSelectionSha256 === selectionSha256,
  'Foreign or incomplete original release parity');
  assert.deepEqual(parity.value.manifests,manifests,'Foreign original release parity manifests');
  for (const [originalManifest, expected] of [[nodeManifest,manifests.node],[nativeManifest,manifests.native]] as const) {
    assert(originalManifest.sha256 === expected && originalManifest.value.sourceSha === sourceSha &&
      record(originalManifest.value.cohort).packageVersion === '0.0.3','Changed original RC companion manifest');
  }
  assert.equal(receipt.value.custodySha256,transport.sha256,'Foreign original release parity stage digest');
  assert.deepEqual(receipt.value.origin,origin,'Release parity used another staged original');
  const dependencies = record(parity.value.pythonDependencies);
  assert(dependencies.originalPipReportSha256 === receipt.value.producerPipReportSha256 &&
    dependencies.originalPipReportSha256 === archivedConsumer.value.producerReportSha256 &&
    dependencies.installedPipReportSha256 === archivedConsumer.value.consumerReportSha256,
  'Release parity used another installed wheel dependency report');
  assert(stage.value.sourceSha === sourceSha && record(stage.value.node).kind === 'release',
    'Foreign staged release parity source or cohort');
  for (const family of ['node','native','python'] as const) {
    assert.equal(record(stage.value[family]).manifestSha256,manifests[family],'Foreign staged release parity manifest');
  }
  const python = record(stage.value.python);
  assert(typeof archivedConsumer.value.venv === 'string' &&
    python.interpreter === join(archivedConsumer.value.venv,'bin','python') && python.consumer === archivedConsumer.value.sitePackages,
  'Release parity used another installed Python environment');
  assert.equal(python.packageVersion,'0.0.3','Foreign staged Python release version');
  assert.deepEqual(python.interpreterIdentity,archivedConsumer.value.interpreterIdentity,'Foreign staged Python interpreter identity');
  const {moduleSha256,imageSha256} = original.runtime;
  assert.deepEqual(python.runtime,{moduleSha256,imageSha256},'Foreign staged Python Wasm or AOT image');
  assert(Array.isArray(origin.artifacts) && origin.artifacts.length === 3);
  for (const [index,family] of (['node','native','python'] as const).entries()) {
    const artifact = record(origin.artifacts[index]), {id,...expected} = artifacts[family];
    assert.equal(artifact.family,family,'Foreign parity artifact family');
    assert.equal(artifact.artifactId,id,'Foreign parity artifact ID');
    for (const [key,value] of Object.entries(expected)) assert.equal(artifact[key],value,'Foreign parity artifact identity: ' + family);
  }
  verifyParityProcesses(parity.value);
  return {paritySha256:parity.sha256,stageSha256:stage.sha256};
}

async function verifyFullAssessment(root: string, original: Original) {
  const assessment = await originalJson(root,'assessment.json');
  assert.equal(assessment.sha256,original.assessmentSha256,'Original full Gate B assessment changed after archive verification');
  const profileSha256 = field(assessment.value.sqliteProfileSha256,digest,'Missing original SQLite profile digest');
  const assessor = fileURLToPath(new URL('./operation-performance.mjs',import.meta.url));
  const replay = spawnSync(process.execPath,[assessor,'--python-release',join(root,'parity-stage/staging.json'),
    '--platform',original.platform,'--measurements',join(root,'measurements'),'--sqlite-controls',join(root,'sqlite-controls'),
    '--sqlite-profile',join(root,'sqlite-profile.json'),'--sqlite-profile-sha256',profileSha256,
    '--saved-run-history',join(root,'diagnostic-saved-run-history')],{encoding:'utf8',timeout:60_000,maxBuffer:4*1024**2});
  if (replay.error) throw replay.error;
  assert(replay.status === 0 && replay.signal === null,'Cannot replay full original Gate B assessment on ' + original.platform);
  assert.deepEqual(JSON.parse(replay.stdout),assessment.value,'Full Gate B differs from the original platform assessment');
  return assessment.sha256;
}

export async function verifyPythonReleasePair(directory: string, sourceSha: string, version: string, selectionSha256: string,
  env: NodeJS.ProcessEnv = process.env) {
  assert(commit.test(sourceSha) && version === '0.0.3','Expected the exact v0.0.3 source');
  const pins = releaseParityCompanions(env);
  const root = await realpath(directory);
  const verified = await verifyPythonColdArchives(root,sourceSha,selectionSha256);
  const accepted = await Promise.all(verified.platforms.map(async original => {
    const local = join(root,original.platform);
    const selected = await originalJson(local,'python-wheel-producers.json',65536);
    assert.equal(selected.sha256,selectionSha256,'Foreign original wheel selection digest');
    const producer = ordinaryProducer(selected.value,original,sourceSha);
    const parity = await verifyRetainedReleaseParity(local,sourceSha,selectionSha256,original,producer,pins);
    const gateBSha256 = await verifyFullAssessment(local,original);
    const wheels = {sdk:expectedWheel(original,'actql-sdk'),runtime:expectedWheel(original,'actql-local-runtime'),
      facade:expectedWheel(original,'actql')};
    return {wheelRunId:producer.runId,wheelRunAttempt:producer.attempt,platform:{platform:original.platform,producerRepository:'actql/actql',producerArtifactName:producer.name,
      producerArtifactId:producer.id,producerJobId:producer.producerJobId,archiveSha256:producer.archiveSha256,
      manifestSha256:original.cohortSha256,coreAbi:original.runtime.abi,moduleSha256:original.runtime.moduleSha256,
      imageSha256:original.runtime.imageSha256,wheels,gateBSha256,...parity}};
  }));
  const selected = accepted[0];
  assert(selected && accepted.every(item => item.wheelRunId === selected.wheelRunId &&
    item.wheelRunAttempt === selected.wheelRunAttempt),'Original platforms used separate ordinary wheel attempts');
  const {wheelRunId,wheelRunAttempt} = selected;
  const platforms = accepted.map(item => item.platform);
  const [linux,darwin] = platforms;
  assert(linux && darwin && linux.producerArtifactId !== darwin.producerArtifactId && linux.producerJobId !== darwin.producerJobId);
  const publishWheels = [linux.wheels.facade, linux.wheels.sdk, linux.wheels.runtime, darwin.wheels.runtime];
  assert(new Set(publishWheels.map(wheel => wheel.file)).size === 4,'Repeated Python publication wheel filename');
  const publishWheelOrigins = publishWheels.map(wheel => ({file:wheel.file,
    members:platforms.filter(platform => Object.values(platform.wheels).some(candidate => candidate.file === wheel.file))
      .map(({platform,producerArtifactId}) => ({platform,producerArtifactId,member:'cohort/wheels/'+wheel.file}))}));
  return {sourceSha,packageVersion:version,wheelRunId,wheelRunAttempt,platforms,publishWheels,publishWheelOrigins};
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    const [command,directory,source,version,selection,...extra] = process.argv.slice(2);
    assert(command === 'verify-pair' && directory && source && version && selection && extra.length === 0,
      'Expected verify-pair, original archive root, source, version and producer selection digest');
    process.stdout.write(JSON.stringify(await verifyPythonReleasePair(directory,source,version,selection),null,2)+'\n');
  } catch (error) {
    console.error(error instanceof Error ? error.message : String(error));
    process.exitCode = 1;
  }
}
