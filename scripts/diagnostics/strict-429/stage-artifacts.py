import hashlib
import io
import json
import pathlib
import sys
import tarfile
import zipfile

revision = '40c50fd02ddc1eae5d8741450bae893296a7185d'
run = 52663849917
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

with verified(18205626288, f'actql-distribution-runtime-{run}-1-{revision}',
              'bb6ea2e1256230aeda4187330d039ea0868284ff9cdff2b3f0542b4c7458256b') as runtime, \
     verified(18204703614, f'actql-client-packages-{run}-1-{revision}',
              '4129aefa3ed8490aca403cdd7f28137795747ee016c39093be6d953fe307a39b') as packages, \
     verified(18203844257, f'native-cli-linux-local-{run}-1',
              '182ff65ef241a2b2e7f07025d58238ff6183f49e34e5c45b45d47861319a1a75') as native:
    uncompressed = runtime.read('_build/js/release/build/actql/actql/client_values_host_abi/client_values_host_abi.js')
    packaged_path = 'packages/local-node/_build/js/release/build/client_values_host_abi/client_values_host_abi.js'
    manifest = json.loads(packages.read('packed-client-packages.json'))
    (consumer / 'packed-client-packages.json').write_bytes(packages.read('packed-client-packages.json'))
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
