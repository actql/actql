import hashlib
import io
import json
import pathlib
import sys
import tarfile
import zipfile

revision = '2058e4408c298db9d0a802f528211039ad5a72b6'
run = 52675927454
root = pathlib.Path(sys.argv[1]).resolve()
consumer = root / 'consumer'
consumer.mkdir(exist_ok=True)

def digest(data):
    return hashlib.sha256(data).hexdigest()

def verified(artifact, name, expected_digest):
    metadata = json.loads((root / f'{artifact}.json').read_bytes())
    assert metadata['id'] == artifact
    assert metadata['workflow_run'] == {'id': run, 'head_sha': revision}
    assert metadata['name'] == name
    path = root / f'{artifact}.zip'
    assert metadata['digest'] == 'sha256:' + expected_digest
    assert digest(path.read_bytes()) == expected_digest
    return zipfile.ZipFile(path)

with verified(18209043815, f'actql-distribution-runtime-{run}-1-{revision}',
              '81981be83c0bf652af54c47d679b7a54d1e55800d8fee716503c0f82e16cbc61') as runtime, \
     verified(18208909139, f'actql-client-packages-{run}-1-{revision}',
              'e1c3598dfbede263709bfbbc1a6c591e6fde55e62e38a12603085115eee773e4') as packages, \
     verified(18209308854, f'native-cli-linux-local-{run}-1',
              'b35811732618e2ad04c54798a3bd50a4a8a7c0dcd2d75e6a19279439c15ddd59') as native:
    uncompressed = runtime.read('_build/js/release/build/actql/actql/client_values_host_abi/client_values_host_abi.js')
    packaged_path = 'packages/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js'
    manifest = json.loads(packages.read('packed-client-packages.json'))
    assert manifest['revision'] == revision
    assert tuple(manifest['tarballs']) == ('client-wire', 'sdk', 'local-node', 'node')
    for name, expected in manifest['tarballs'].items():
        member = f'actql-{name}-0.0.0-development.tgz'
        archive = packages.read(member)
        assert digest(archive) == expected
        (consumer / member).write_bytes(archive)
        if name == 'local-node':
            with tarfile.open(fileobj=io.BytesIO(archive), mode='r:gz') as tar:
                local_runtime = json.load(tar.extractfile('package/_build/local-runtime/artifact.json'))
                packed = tar.extractfile(packaged_path.replace('packages/local-node/', 'package/')).read()
                assert packed == runtime.read(packaged_path)
    binary_manifest = json.loads(native.read('production/artifact/artifact.json'))
    assert binary_manifest['sourceSha'] == local_runtime['sourceSha'] == revision
    assert binary_manifest['localRuntime'] == local_runtime['localRuntime']
    assert binary_manifest['binarySha256'] == local_runtime['binarySha256']
    with tarfile.open(fileobj=io.BytesIO(native.read('release/actql-cli-linux-x64-gnu-0.0.2.tgz')), mode='r:gz') as tar:
        binaries = []
        for member in tar:
            if member.isfile():
                data = tar.extractfile(member).read()
                if data.startswith(b'\x7fELF') and digest(data) == binary_manifest['binarySha256']:
                    binaries.append(data)
        assert len(binaries) == 1
    cli = root / 'actql-native-client'
    cli.write_bytes(binaries[0])
    cli.chmod(0o755)
    (root / 'raw-abi.js').write_bytes(uncompressed)
    (root / 'packed-abi.js').write_bytes(packed)
    print(json.dumps({'run': run, 'attempt': 1, 'sourceSha': revision,
        'rawAbiSha256': digest(uncompressed), 'packedAbiSha256': digest(packed),
        'nativeCliSha256': digest(binaries[0])}, indent=2))
