"""Read the original Python Local evidence used by Release Health."""
from pathlib import Path


PYTHON_RUNTIME_REQUIREMENTS = ('wasmtime==51.0.0',)


def select_release_version(value: str) -> dict[str, object]:
    """Use the sole build-time SemVer/PEP 440 projection; no Python grammar fork."""
    import json
    import subprocess

    if type(value) is not str or not 0 < len(value) <= 128:
        raise ValueError('Supply one complete explicit release version')
    result = subprocess.run(['node', str(Path(__file__).with_name('release-version.mjs')), value],
                            check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            text=True, timeout=10)
    return json.loads(result.stdout)


def verify_built_cohort(directory: Path, source: str, version: str) -> dict[str, object]:
    """Reobserve actual wheel bytes/metadata without loading a runtime or publishing.

    The producer's component/source correspondence and actual install acceptance
    remain separate evidence. Reuse its existing wheel metadata rules here;
    this is not another wheel/parser implementation or Linux support claim.
    """
    import hashlib
    import importlib.util
    import json
    import re

    if not re.fullmatch(r'[a-f0-9]{40}', source) or not version:
        raise ValueError('Expected the fixed source and explicit Python package version')
    root = directory.resolve(strict=True)
    manifest_path = root / 'cohort.json'
    if manifest_path.is_symlink() or not manifest_path.is_file():
        raise ValueError('Missing original Python cohort manifest')
    original = manifest_path.read_bytes()
    cohort = json.loads(original)
    fields = {'source_sha', 'package_version', 'artifact_sha256', 'platform', 'core_abi',
              'module_sha256', 'duckdb_sha256', 'image_sha256', 'engine_recipe_sha256',
              'host_capacity_sha256', 'wheels', 'runtime_executed',
              'public_local_accepted', 'recovery_accepted', 'published'}
    if set(cohort) not in (fields, fields | {'release_metadata'}):
        raise ValueError('Python cohort does not have the original producer fields')
    if 'release_metadata' in cohort:
        projection = cohort['release_metadata']
        if (type(projection) is not dict or set(projection) != {
                'version', 'source_package_version', 'source_artifact_sha256', 'transforms'}
                or select_release_version(projection['version'])['pythonVersion'] != version
                or type(projection['source_package_version']) is not str
                or not projection['source_package_version']
                or not isinstance(projection['source_artifact_sha256'], str)
                or not re.fullmatch(r'[a-f0-9]{64}', projection['source_artifact_sha256'])):
            raise ValueError('Python release metadata projection is invalid')
        transforms = projection['transforms']
        names = ['stages/python-product/pyproject.toml', 'stages/python-sdk/pyproject.toml',
                 'stages/python-local-runtime/pyproject.toml',
                 'stages/python-local-runtime/src/actql_local_runtime/artifact.json']
        if (type(transforms) is not list or len(transforms) != len(names)
                or any(type(item) is not dict or set(item) != {'file', 'before_sha256', 'after_sha256'}
                       or item['file'] != name
                       or any(not isinstance(item[key], str) or not re.fullmatch(r'[a-f0-9]{64}', item[key])
                              for key in ('before_sha256', 'after_sha256'))
                       for item, name in zip(transforms, names))
                or transforms[-1]['before_sha256'] != projection['source_artifact_sha256']
                or transforms[-1]['after_sha256'] != cohort['artifact_sha256']):
            raise ValueError('Python release metadata transform inventory is invalid')
    for key in ('artifact_sha256', 'module_sha256', 'duckdb_sha256', 'image_sha256', 'engine_recipe_sha256'):
        if not isinstance(cohort[key], str) or not re.fullmatch(r'[a-f0-9]{64}', cohort[key]):
            raise ValueError('Python cohort component digest is invalid')
    if (cohort['host_capacity_sha256'] is not None
            and (not isinstance(cohort['host_capacity_sha256'], str)
                 or not re.fullmatch(r'[a-f0-9]{64}', cohort['host_capacity_sha256']))):
        raise ValueError('Python cohort Host capacity digest is invalid')
    if type(cohort['core_abi']) is not int or cohort['core_abi'] <= 0:
        raise ValueError('Python cohort ABI is unavailable')
    if any(cohort[key] is not False for key in
           ('runtime_executed', 'public_local_accepted', 'recovery_accepted', 'published')):
        raise ValueError('Packaging manifest cannot supply runtime or publication acceptance')
    if cohort.get('source_sha') != source or cohort.get('package_version') != version:
        raise ValueError('Python cohort differs from the selected source/version')
    # Metadata/byte correspondence does not establish target execution. Each
    # selected profile still needs its own normal installed acceptance.
    if cohort.get('platform') not in ('darwin-arm64', 'linux-x64'):
        raise ValueError('Python cohort platform has no selected existing verifier')
    records = cohort.get('wheels')
    if (not isinstance(records, list) or [record.get('distribution') for record in records]
            != ['actql-sdk', 'actql-local-runtime', 'actql']):
        raise ValueError('Python release must retain the complete dependency-ordered cohort')
    specification = importlib.util.spec_from_file_location(
        'actql_existing_wheel_verifier', Path(__file__).with_name('build-python-product-wheels.py'))
    if specification is None or specification.loader is None:
        raise ValueError('Original wheel verifier is unavailable')
    verifier = importlib.util.module_from_spec(specification)
    specification.loader.exec_module(verifier)
    seen = set()
    wheel_root = root / 'wheels'
    if wheel_root.is_symlink() or not wheel_root.is_dir():
        raise ValueError('Original wheel directory is unavailable')
    for record in records:
        if set(record) != {'distribution', 'file', 'bytes', 'sha256'}:
            raise ValueError('Unexpected Python wheel identity fields')
        name = record['file']
        if (not isinstance(name, str) or Path(name).name != name or '\\' in name
                or not name.endswith('.whl') or name in seen):
            raise ValueError('Invalid Python wheel filename')
        seen.add(name)
        wheel = wheel_root / name
        if wheel.is_symlink() or not wheel.is_file():
            raise ValueError('Python release wheel is unavailable')
        if (type(record['bytes']) is not int or record['bytes'] <= 0
                or wheel.stat().st_size != record['bytes']
                or verifier.sha256(wheel) != record['sha256']):
            raise ValueError('Python release wheel bytes changed')
        verifier.wheel_metadata(wheel, record['distribution'], version,
            target_platform=cohort['platform'])
    if manifest_path.read_bytes() != original:
        raise ValueError('Python cohort manifest changed during verification')
    return {'qualification': 'existing wheel metadata and frozen-byte verification only; '
            'not component execution, install, Linux or public acceptance',
            'manifest_sha256': hashlib.sha256(original).hexdigest(), 'cohort': cohort}


if __name__ == '__main__':
    import argparse
    import json

    parser = argparse.ArgumentParser(description='Verify an existing frozen Python wheel cohort; no build or publication')
    parser.add_argument('--verify-directory', type=Path, required=True)
    parser.add_argument('--source', required=True)
    parser.add_argument('--version', required=True)
    arguments = parser.parse_args()
    print(json.dumps(verify_built_cohort(arguments.verify_directory, arguments.source, arguments.version)))
