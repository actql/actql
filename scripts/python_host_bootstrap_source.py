"""Verify the private Native bootstrap source closure without compiling.

This is a build-input check, not installed supplier adoption or physical funding.
The selected compiler, SDK, MoonBit runtime and final artifact remain separately
required build inputs. Runtime packaging must not accept this source manifest as
an installed component or infer a completed numerical Host profile from it.
"""
from __future__ import annotations

import json
from pathlib import Path
import re
import subprocess


INPUTS = (
    'src/platform_native/host_bootstrap/moon.pkg',
    'src/platform_native/host_bootstrap/bootstrap_native.mbt',
    'src/platform_native/host_bootstrap/execution_domain_minimum_native.mbt',
    'src/platform_native/host_bootstrap/backed_region_native.mbt',
    'src/platform_native/host_bootstrap/backed_view_native.mbt',
    'src/platform_native/host_bootstrap/backed_domain_native.mbt',
    'src/platform_native/host_bootstrap/backed_domain_growth_native.mbt',
    'src/platform_native/host_bootstrap/backed_domain_growth.inc',
    'src/platform_native/host_bootstrap/backed_read_native.mbt',
    'src/platform_native/host_bootstrap/backed_region_wbtest.mbt',
    'src/platform_native/host_bootstrap/bootstrap_stub.c',
    'src/platform_native/host_bootstrap/process_region.h',
    'src/platform_native/host_bootstrap/bootstrap_wbtest.mbt',
    'src/platform_native/host_bootstrap/fd_supplier_wbtest.mbt',
    'src/platform_native/host_bootstrap/in_process_domain_wbtest.mbt',
    'packages/python-local-runtime/native/pre-root/owned_capacity.c',
    'packages/python-local-runtime/native/pre-root/owned_capacity.h',
    'packages/python-local-runtime/native/pre-root/owned_inventory.inc',
    'packages/python-local-runtime/native/pre-root/owned_region.h',
    'packages/python-local-runtime/native/pre-root/owned_region.inc',
    'packages/python-local-runtime/native/pre-root/owned_domain_borrow.h',
    'packages/python-local-runtime/native/pre-root/owned_domain_borrow.inc',
    'packages/python-local-runtime/native/pre-root/owned_image.c',
    'packages/python-local-runtime/native/pre-root/owned_rust_heap.inc',
    'src/platform_native/host_bootstrap/component_domain_minimum.h',
    'src/platform_native/host_bootstrap/read_cleanup_observation_native.mbt',
    'src/platform_native/host_bootstrap/extent_work_native.mbt',
    'src/platform_native/host_bootstrap/domain_inventory_native.mbt',
    'src/platform_native/host_bootstrap/backing_growth_native.mbt',
    'src/platform_native/host_bootstrap/backing_growth_wbtest.mbt',
    'packages/python-local-runtime/native/pre-root/owned_domain_growth.inc',
    'src/platform_native/host_bootstrap/backed_live_child_native.mbt',
    'src/platform_native/host_bootstrap/backed_initialization_native.mbt',
    'src/platform_native/host_bootstrap/backed_request_preparation_native.mbt',
    'src/platform_native/host_bootstrap/request_preparation_physical_scoped_wbtest.mbt',
    'src/platform_native/host_bootstrap/root_control.inc',
    'src/platform_native/host_bootstrap/root_control_native.mbt',
    'src/platform_native/host_bootstrap/root_control_physical_scoped_wbtest.mbt',
    'src/platform_native/host_bootstrap/root_control_unavailable_wbtest.mbt',
    'packages/python-local-runtime/native/pre-root/fixtures/scoped_read.c',
    'scripts/test_native_prepared_controls.py',
    'src/platform_native/host_bootstrap/working_origin.inc',
    'src/platform_native/host_bootstrap/working_origin_fixture.c',
    'scripts/test_native_working_origin.py',
)


def _verify_checkout(root: Path, source: str) -> None:
    # Package-local hashes do not qualify imported Common Owner source. Require
    # the whole committed checkout before and after reading the selected closure.
    head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root).decode().strip()
    status = subprocess.check_output(
        ['git', 'status', '--porcelain', '--untracked-files=normal'], cwd=root)
    if head != source or status:
        raise ValueError('Private bootstrap requires the exact clean source checkout')


def verify_source(root: Path, source: str) -> dict[str, object]:
    """Require the committed inputs of the selected checkout and no symlink paths."""
    if re.fullmatch('[0-9a-f]{40}', source) is None:
        raise ValueError('Full source SHA is required')
    _verify_checkout(root, source)
    for path in INPUTS:
        current = root
        for part in Path(path).parts:
            current = current / part
            if current.is_symlink():
                raise ValueError('Symlink bootstrap input is unavailable')
        if not current.is_file():
            raise ValueError('Missing private bootstrap input: ' + path)
        blob = subprocess.check_output(['git', 'show', f'{source}:{path}'], cwd=root)
        if current.read_bytes() != blob:
            raise ValueError('Private bootstrap source mismatch')
    _verify_checkout(root, source)
    return {'source': source, 'target': 'aarch64-apple-darwin',
            'verified_inputs': len(INPUTS),
            'native_execution': 0, 'installed_capability': False}


if __name__ == '__main__':
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--source', required=True)
    arguments = parser.parse_args()
    print(json.dumps(verify_source(arguments.root, arguments.source), sort_keys=True))
