// Independently authored inert SDK archive for the release readers.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdir, readFile, rm, writeFile} from 'node:fs/promises';
import {join} from 'node:path';

const sha = (bytes: Uint8Array) => createHash('sha256').update(bytes).digest('hex');

export async function writeInertPythonReleaseCohort(directory: string, python: string,
  {version = '0.0.7rc1', invalidRecord = false, nativeMember = false} = {}) {
  await mkdir(directory);
  execFileSync(python, ['-c', `
import base64, csv, hashlib, io, json, pathlib, sys, tomllib, zipfile

directory = pathlib.Path(sys.argv[1])
version, invalid_record, native_member = sys.argv[2:]
project = tomllib.loads(pathlib.Path('packages/python-sdk/pyproject.toml').read_text())['project']
wheel = directory / f'actql_sdk-{version}-py3-none-any.whl'
dist = f'actql_sdk-{version}.dist-info/'
metadata = f'Metadata-Version: 2.4\\nName: actql-sdk\\nVersion: {version}\\nRequires-Python: {project["requires-python"]}\\n'
for dependency in project['dependencies']:
    metadata += f'Requires-Dist: {dependency}\\n'
for extra, dependencies in project.get('optional-dependencies', {}).items():
    for dependency in dependencies:
        metadata += f'Requires-Dist: {dependency}; extra == "{extra}"\\n'
entries = {
    dist + 'METADATA': metadata.encode(),
    dist + 'WHEEL': b'Wheel-Version: 1.0\\nRoot-Is-Purelib: true\\nTag: py3-none-any\\n',
    'actql_sdk/__init__.py': b'# independent inert SDK\\n',
    'actql_sdk/__init__.pyi': b'# independent inert SDK types\\n',
    'actql_sdk/py.typed': b'',
    'actql_sdk/_contract.json': b'{}',
}
if native_member == 'true':
    entries['actql_sdk/foreign.wasm'] = b'inert binary fixture'
record = io.StringIO(newline='')
rows = csv.writer(record)
for name, value in entries.items():
    digest = base64.urlsafe_b64encode(hashlib.sha256(value).digest()).decode().rstrip('=')
    rows.writerow([name, 'sha256=' + digest, len(value)])
rows.writerow([dist + 'RECORD', '', ''])
entries[dist + 'RECORD'] = record.getvalue().encode()
if invalid_record == 'true':
    entries['actql_sdk/__init__.py'] = b'# changed after RECORD\\n'
with zipfile.ZipFile(wheel, 'w') as archive:
    for name, value in entries.items():
        member = zipfile.ZipInfo(name)
        member.create_system = 3
        member.external_attr = 0o100644 << 16
        archive.writestr(member, value)
(directory / 'acceptance.json').write_text(json.dumps(dict(
    sourceSha='a'*40, packageName='actql-sdk', packageVersion=version,
    wheel=wheel.name, wheelSha256=hashlib.sha256(wheel.read_bytes()).hexdigest(),
    acceptedPythonVersions=['3.11.11', '3.12.10'])))
`, directory, version, String(invalidRecord), String(nativeMember)], {encoding: 'utf8', stdio: 'pipe'});
  return {directory, targetId: 'python', kind: 'python-wheels' as const};
}

// Independently authored archive and publisher metadata for local protocol tests.
export async function writeInertSdkCandidate(directory: string, python: string, {
  wheel, version = '0.0.7rc1', source = 'a'.repeat(40), invalidRecord = false, nativeMember = false,
  changeDarwin = (value: Buffer) => value, changeReceipt = (_platform: string, receipt: Record<string, unknown>) => receipt,
  extraMember = false,
}: {wheel?: Buffer; version?: string; source?: string; invalidRecord?: boolean; nativeMember?: boolean;
  changeDarwin?: (value: Buffer) => Buffer; changeReceipt?: (platform: string, receipt: Record<string, unknown>) => Record<string, unknown>;
  extraMember?: boolean} = {}) {
  if (!wheel) {
    const stage = join(directory, 'loose-wheel');
    await mkdir(directory);
    await writeInertPythonReleaseCohort(stage, python, {version, invalidRecord, nativeMember});
    wheel = await readFile(join(stage, `actql_sdk-${version}-py3-none-any.whl`));
    await rm(stage, {recursive: true});
  } else await mkdir(directory, {recursive: true});
  const repository = 'actql/actql', runId = 70, attempt = 3, repositoryId = 61;
  const repo = {id: repositoryId, full_name: repository};
  const run = {id: runId, run_attempt: attempt, head_sha: source, path: '.github/workflows/release-candidate.yml', event: 'workflow_dispatch',
    status: 'completed', repository: repo, head_repository: repo};
  const metadata = new Map<string, unknown>([[`runs/${runId}/attempts/${attempt}`, run]]);
  const file = `actql_sdk-${version}-py3-none-any.whl`;
  const producerArchives = {} as Record<'linux-x64' | 'darwin-arm64', string>;
  const archiveFiles = [], producers = [];
  for (const [index, platform] of (['linux-x64', 'darwin-arm64'] as const).entries()) {
    const member = platform === 'linux-x64' ? wheel : changeDarwin(wheel);
    const receipt = changeReceipt(platform, {platform, sourceSha: source, packageName: 'actql-sdk', packageVersion: version,
      wheel: file, wheelSha256: sha(member), acceptedPythonVersions: [index ? '3.12.10' : '3.12.16', '3.11.0', '3.15.2']});
    const archiveFile = platform + '.zip', archivePath = join(directory, archiveFile);
    execFileSync(python, ['-c', `
import base64, json, sys, zipfile
from pathlib import Path
value = json.load(sys.stdin)
with zipfile.ZipFile(sys.argv[1], 'x') as archive:
    archive.writestr(value['file'], base64.b64decode(value['wheel']))
    archive.writestr('acceptance.json', json.dumps(value['receipt']))
    if value['extra']: archive.writestr('foreign.whl', 'unselected')
`, archivePath], {input: JSON.stringify({file, wheel: member.toString('base64'), receipt, extra: extraMember})});
    const archive = await readFile(archivePath);
    const jobId = 80 + index, artifactId = 90 + index, archiveSha256 = sha(archive);
    producerArchives[platform] = archivePath;
    archiveFiles.push({path: `python/${archiveFile}`, bytes: archive.length, sha256: archiveSha256});
    metadata.set(`jobs/${jobId}`, {id: jobId, run_id: runId, run_attempt: attempt, head_sha: source,
      name: `Python SDK release consumer (${platform})`, status: 'completed', conclusion: 'success',
      steps: ['Build and accept the candidate actql-sdk wheel', 'Retain the exact accepted SDK wheel']
        .map(name => ({name, status: 'completed', conclusion: 'success'}))});
    metadata.set(`artifacts/${artifactId}`, {id: artifactId,
      name: `python-sdk-release-${source}-${runId}-${attempt}-${platform}`, digest: 'sha256:' + archiveSha256, expired: false,
      workflow_run: {id: runId, head_sha: source, repository_id: repositoryId, head_repository_id: repositoryId}});
    producers.push({platform, jobId, artifactId, archiveSha256});
  }
  const pair = {repository, sourceSha: source, packageVersion: version, runId, attempt, producers};
  const bytes = Buffer.from(JSON.stringify(pair));
  const pairFile = 'python-sdk-candidate.json';
  await writeFile(join(directory, pairFile), bytes);
  const fetchPythonCandidateMetadata: typeof fetch = async (input, options) => {
    const url = new URL(String(input));
    assert.equal(url.origin, 'https://api.github.com');
    assert.equal(options?.method, 'GET');
    assert.equal(options?.redirect, 'error');
    assert.equal(options?.credentials, 'omit');
    const key = url.pathname.slice('/repos/actql/actql/actions/'.length);
    return metadata.has(key) ? Response.json(metadata.get(key)) : new Response('', {status: 404});
  };
  const descriptor = {targetId: 'python', kind: 'python-wheels' as const, directory, pairSha256: sha(bytes), producerArchives};
  const cohort = {targetId: 'python', kind: 'python-wheels' as const, path: `python/${pairFile}`,
    bytes: bytes.length, sha256: descriptor.pairSha256, archives: archiveFiles, verification: 'Inert two-platform test evidence'};
  return {descriptor, cohort, pair, metadata, fetchPythonCandidateMetadata, wheel, file};
}
