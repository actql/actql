// Independently authored inert SDK archive for the release readers.
import {execFileSync} from 'node:child_process';
import {mkdir} from 'node:fs/promises';

export async function writeInertPythonReleaseCohort(directory: string, python: string,
  {version = '0.0.7rc1', invalidRecord = false} = {}) {
  await mkdir(directory);
  execFileSync(python, ['-c', `
import base64, csv, hashlib, io, json, pathlib, sys, tomllib, zipfile

directory = pathlib.Path(sys.argv[1])
version, invalid_record = sys.argv[2:]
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
`, directory, version, String(invalidRecord)], {encoding: 'utf8', stdio: 'pipe'});
  return {directory, targetId: 'python', kind: 'python-wheels' as const};
}
