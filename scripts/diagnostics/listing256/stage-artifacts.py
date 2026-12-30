import hashlib
import io
import json
import pathlib
import sys
import tarfile
import zipfile

revision = '62c7cba690a0391487c23d7aa5b3705d524b6fd7'
run = 52699425164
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

with verified(18218404089, f'actql-distribution-runtime-{run}-1-{revision}',
              'e03cf9507fbedc995a66494e696d6efcef302475334cba473e2db8420306de01') as runtime, \
     verified(18220317286, f'actql-client-packages-{run}-1-{revision}',
              '8bdd4cb500bf1d0764b7a7b6828dd0d52295473a48826743b0b7b645133fdbf5') as packages, \
     verified(18219951839, f'native-cli-linux-local-{run}-1',
              'b3beb405c464e7bc44872048ceb3c6e8b7f48722a30790f39d9ab5e0b4b821fa') as native:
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
