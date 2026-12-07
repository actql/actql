"""Project the selected release version for the Native producers."""
from pathlib import Path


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
