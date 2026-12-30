"""Stage the exact cohort 15 Linux artifacts without building any runtime."""

from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import sys
from tarfile import open as open_tar
from zipfile import ZipFile


SHA = 'ab6dbd09c85d5be9c6ee73a21d4a617515aedc0a'
RUN, ATTEMPT = 52684573644, 1
ABI = '_build/js/release/build/client_values_host_abi/client_values_host_abi.js'
ARTIFACTS = {
    'native': (18214815050, f'native-cli-linux-local-{RUN}-{ATTEMPT}',
               'ed631c765b3a791a0850dc848bc6e7c3f03174ef8302d0d05d0756fd2d7be55d'),
    'runtime': (18213463825, f'actql-distribution-runtime-{RUN}-{ATTEMPT}-{SHA}',
                '7efc1eb1b9e456d3222604fdced5ef2511ab7d2f57ebed1f82956a7f5225aa66'),
    'node': (18214610605, f'actql-client-packages-{RUN}-{ATTEMPT}-{SHA}',
             '614231accb684ae3703fe45de28adfc71c9cfe2dd828cd803b13b276fdce27ab'),
}


def check(data, expected):
    assert sha256(data).hexdigest() == expected
    return data


def member(tar, path):
    with tar.extractfile('package/' + path) as stream:
        return stream.read()


def stage(official, destination):
    archives = {}
    for role, (identifier, name, digest) in ARTIFACTS.items():
        metadata = json.loads((official / f'{identifier}.json').read_bytes())
        assert (metadata['id'], metadata['name'], metadata['digest']) == (identifier, name, 'sha256:' + digest)
        assert (metadata['workflow_run']['id'], metadata['workflow_run']['head_sha']) == (RUN, SHA)
        archives[role] = check((official / f'{identifier}.zip').read_bytes(), digest)

    with ZipFile(BytesIO(archives['native'])) as archive:
        release = json.loads(archive.read('release/release.json'))
        assert release['sourceSha'] == SHA
        native = release['platforms']['linux-x64-gnu']
        assert native['sourceSha'] == SHA
        [filename] = [path for path in archive.namelist() if path.startswith('release/actql-cli-linux-x64-gnu-') and path.endswith('.tgz')]
        with open_tar(fileobj=BytesIO(archive.read(filename))) as package:
            binary = check(member(package, 'bin/actql-native-client'), native['binarySha256'])
            check(member(package, 'local-runtime.json'), native['localRuntimeSha256'])
        assert binary[:6] == b'\x7fELF\x02\x01' and binary[18:20] == b'\x3e\x00'

    with ZipFile(BytesIO(archives['runtime'])) as archive:
        linked = json.loads(archive.read('_build/prepack-linked-runtimes.json'))
        abi_path = 'packages/local-node/' + ABI
        abi_digest = linked[abi_path]
        check(archive.read(abi_path), abi_digest)

    with ZipFile(BytesIO(archives['node'])) as archive:
        manifest_wire = archive.read('packed-client-packages.json')
        manifest = json.loads(manifest_wire)
        assert manifest['revision'] == SHA
        assert set(manifest['tarballs']) == {'client-wire', 'sdk', 'local-node', 'node'}
        tarballs = {}
        for name, digest in manifest['tarballs'].items():
            path = 'actql-' + name + '-0.0.0-development.tgz'
            tarballs[path] = check(archive.read(path), digest)
            if name == 'local-node':
                with open_tar(fileobj=BytesIO(tarballs[path])) as package:
                    check(member(package, ABI), abi_digest)
                    check(member(package, '_build/local-runtime/local-runtime.json'), native['localRuntimeSha256'])
                    artifact = json.loads(member(package, '_build/local-runtime/artifact.json'))
                    assert (artifact['sourceSha'], artifact['binarySha256']) == (SHA, native['binarySha256'])
                    assert artifact['localRuntime']['sha256'] == native['localRuntimeSha256']

    destination.mkdir(mode=0o700)
    executable = destination / 'actql-native-client'
    executable.write_bytes(binary)
    executable.chmod(0o700)
    (destination / 'packed-client-packages.json').write_bytes(manifest_wire)
    for name, contents in tarballs.items():
        (destination / name).write_bytes(contents)
    (destination / 'proof.json').write_text(json.dumps({
        'sourceSha': SHA, 'run': RUN, 'attempt': ATTEMPT, 'artifacts': ARTIFACTS,
        'binarySha256': native['binarySha256'], 'localRuntimeSha256': native['localRuntimeSha256'],
        'abiSha256': abi_digest, 'tarballs': manifest['tarballs'],
    }, indent=2) + '\n')


if __name__ == '__main__':
    assert sys.flags.optimize == 0, 'Artifact checks require Python assertions'
    stage(*map(Path, sys.argv[1:]))
