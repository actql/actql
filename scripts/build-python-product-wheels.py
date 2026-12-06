"""Read fixed Python wheel metadata and digests for the existing release verifier."""
from __future__ import annotations

from email.parser import BytesParser
import hashlib
from pathlib import Path
import zipfile

from python_release_cohort import PYTHON_RUNTIME_REQUIREMENTS


def sha256(path: Path) -> str:
    value = hashlib.sha256()
    with path.open('rb') as source:
        for block in iter(lambda: source.read(65536), b''):
            value.update(block)
    return value.hexdigest()


def wheel_metadata(path: Path, name: str, version: str, *, target_platform: str = 'darwin-arm64') -> None:
    """Inspect the actual wheel's defaults, tags and typed facade; never import it."""
    with zipfile.ZipFile(path) as archive:
        names = archive.namelist()
        if len(names) != len(set(names)) or any(value.startswith('/') or '..' in Path(value).parts for value in names):
            raise ValueError('Invalid Python cohort wheel member paths')
        metadata = [value for value in names if value.endswith('.dist-info/METADATA')]
        tags = [value for value in names if value.endswith('.dist-info/WHEEL')]
        if len(metadata) != 1 or len(tags) != 1:
            raise ValueError('Invalid Python cohort wheel metadata inventory')
        body = BytesParser().parsebytes(archive.read(metadata[0]))
        tag = BytesParser().parsebytes(archive.read(tags[0]))
        if body['Name'] != name or body['Version'] != version:
            raise ValueError('Python cohort wheel name/version mismatch')
        requirements = body.get_all('Requires-Dist', [])
        defaults = [value for value in requirements if ';' not in value]
        expected = {'actql': ['actql-sdk==' + version, 'actql-local-runtime==' + version],
                    'actql-sdk': ['httpx==0.28.1', 'rfc8785==0.1.4'],
                    'actql-local-runtime': PYTHON_RUNTIME_REQUIREMENTS}[name]
        if sorted(defaults) != sorted(expected):
            raise ValueError('Python cohort wheel default dependencies mismatch')
        if name == 'actql-sdk' and ('local' in body.get_all('Provides-Extra', [])
                or any('actql-local-runtime' in value or 'wasmtime' in value or 'duckdb' in value for value in requirements)):
            raise ValueError('Lightweight SDK wheel contains a Local dependency')
        runtime_tags = {'darwin-arm64': 'py3-none-macosx_11_0_arm64',
                        'linux-x64': 'py3-none-manylinux_2_28_x86_64'}
        if type(target_platform) is not str or target_platform not in runtime_tags:
            raise ValueError('Python cohort wheel has no selected target')
        expected_tag = runtime_tags[target_platform] if name == 'actql-local-runtime' else 'py3-none-any'
        if tag.get_all('Tag', []) != [expected_tag]:
            raise ValueError('Python cohort wheel target mismatch')
        if path.name != name.replace('-', '_') + '-' + version + '-' + expected_tag + '.whl':
            raise ValueError('Python cohort wheel filename differs from its metadata')
        if name == 'actql' and not {'actql/__init__.py', 'actql/__init__.pyi', 'actql/py.typed'} <= set(names):
            raise ValueError('Standard product wheel has no typed facade')
        if name != 'actql-local-runtime' and any(value.endswith(('.wasm', '.cwasm', '.dylib', '.so', '.dll')) for value in names):
            raise ValueError('Python facade/SDK wheel contains a native engine')
