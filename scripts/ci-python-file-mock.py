"""Exercise File and signed Mock using the live ordinary Python wheel install."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / 'scripts/fixtures/python-file-mock-acceptance'
SIGNING_TOOLS = {
    'linux-x64': Path('/usr/bin/openssl'),
    'darwin-arm64': Path('/opt/homebrew/opt/openssl@3/bin/openssl'),
}


def stage_fixtures(destination: Path) -> Path:
    originals = json.loads((FIXTURES / 'originals.json').read_bytes())
    for name, original in originals.items():
        relative = Path(name)
        if relative.is_absolute() or '..' in relative.parts:
            raise ValueError(f'Invalid fixture destination: {name}')
        source = ROOT / original['source'] if 'source' in original else FIXTURES / relative
        if source.is_symlink() or not source.resolve(strict=True).is_relative_to(ROOT):
            raise ValueError(f'Invalid fixture original: {name}')
        body = source.read_bytes()
        if sha256(body).hexdigest() != original['sha256']:
            raise ValueError(f'Wrong fixture original: {name}')
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(body)
    return destination / 'run.py'


def retain_receipts(evidence: Path, destination: Path) -> None:
    if not evidence.is_dir():
        return
    destination.mkdir(mode=0o700)
    phases = (path for path in evidence.glob('*/*/*/*.json')
              if path.name in ('receipt.json', 'process.json'))
    for source in (*phases, evidence / 'readback.json'):
        if source.is_file() and not source.is_symlink():
            target = destination / source.relative_to(evidence)
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify-fixtures', action='store_true',
                        help='Check the exact fixture closure without opening a Client')
    parser.add_argument('--producer', type=Path)
    parser.add_argument('--source')
    parser.add_argument('--platform', choices=tuple(SIGNING_TOOLS))
    args = parser.parse_args()
    if args.verify_fixtures:
        if args.producer or args.source or args.platform:
            parser.error('Select fixture verification or the original wheel install')
        with TemporaryDirectory(prefix='actql-python-file-mock-fixtures-') as scratch:
            consumer = stage_fixtures(Path(scratch))
            subprocess.run([sys.executable, '-I', '-B', consumer, '--verify-fixtures'], check=True)
        return
    if not all((args.producer, args.source, args.platform)):
        parser.error('Select the original wheel acceptance directory, source and platform')

    producer = args.producer.resolve(strict=True)
    receipts = producer / 'file-mock'
    if receipts.exists() or receipts.is_symlink():
        raise ValueError('Select fresh File and Mock receipt custody')
    openssl = SIGNING_TOOLS[args.platform].resolve(strict=True)
    openssl_sha256 = sha256(openssl.read_bytes()).hexdigest()
    version = subprocess.check_output([openssl, 'version'], encoding='ascii', timeout=5)
    if not version.startswith('OpenSSL 3.'):
        raise ValueError('The fixture signer requires the platform OpenSSL 3 executable')

    with TemporaryDirectory(prefix='actql-python-file-mock-', dir=producer.parent) as directory:
        scratch = Path(directory)
        consumer = stage_fixtures(scratch / 'fixtures')
        evidence = scratch / 'receipts'
        try:
            subprocess.run([sys.executable, '-I', '-B', consumer, '--producer', producer,
                            '--source', args.source, '--platform', args.platform,
                            '--destination', evidence, '--private-state', scratch / 'private',
                            '--openssl', openssl, '--openssl-sha256', openssl_sha256], check=True)
        finally:
            retain_receipts(evidence, receipts)


if __name__ == '__main__':
    main()
