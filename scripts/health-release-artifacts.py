"""Inspect supplied ordinary Native package payloads through the existing verifier.

No installation, provider contact, benchmark or build occurs in this adapter.
"""
import importlib.util
import json
from pathlib import Path
import sys


def inspect_native_installed(manifest, consumer, source):
    """Read verified installed product bytes; never start the Native binary."""
    spec = importlib.util.spec_from_file_location('ordinary', Path(__file__).with_name('benchmark-ordinary-processes.py'))
    ordinary = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ordinary)
    value, cohort, observed = ordinary.verify_packages('native', Path(manifest), Path(consumer), source)
    selected = {'actql', '@actql/cli-' + ordinary.platform_key()}
    packages = {}
    for package in value['packages']:
        if package['name'] not in selected:
            continue
        prefix = Path() if package['name'] == 'actql' else Path('node_modules') / package['name']
        members = {(prefix / row['path']).as_posix(): observed[(prefix / row['path']).as_posix()]
                   for row in package['files']}
        packages[package['name']] = dict(installedBytes=sum(row['bytes'] for row in members.values()),
            payloads=len(members), inventorySha256=ordinary.digest(ordinary.wire(members)))
    return dict(sourceSha=source, cohortSha256=cohort, platform=ordinary.platform_key(), packages=packages)


if __name__ == '__main__':
    arguments = sys.argv[1:]
    assert len(arguments) == 4 and arguments[0] == '--native-installed'
    print(json.dumps(inspect_native_installed(*arguments[1:])))
