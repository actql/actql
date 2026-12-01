"""Fresh-process public Saved observation of an independently retained Run.

The parent supplies only synthetic fixture reference/expected correspondence.
No prepare, lowering, dispatch, execution or replacement Run is allowed here.
This exercises the source SDK, selected platform image and SQLite.
"""
import argparse
import asyncio
import json
from pathlib import Path
import sys
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'packages/python-sdk/src'))
from actql_sdk import AsyncClient
from python_local_platform_image import new_core, open_original, selected_image


async def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('module', type=Path)
    parser.add_argument('document', type=Path)
    parser.add_argument('--platform-artifact', type=Path, required=True)
    args = parser.parse_args()
    document = args.document
    with document.open('rb') as source:
        wire = source.read(65537)
    if len(wire) > 65536:
        raise ValueError('Saved fixture correspondence exceeds its bound')
    saved = json.loads(wire)
    image = selected_image(args.module, args.platform_artifact)
    core = new_core(image)
    host = client = None
    try:
        host = open_original(core, Path(saved['state']))
        client = await AsyncClient._connect_local(host)
        original_call = core._call

        def only_saved(family, name, *args):
            if family in ('program', 'run', 'compute', 'task'):
                raise AssertionError('Saved observation prepared or dispatched another Run')
            return original_call(family, name, *args)

        with patch.object(core, '_call', side_effect=only_saved):
            execution = await client.attach(saved['ref'])
            assert (await execution.status()).to_dict() == saved['expected']
    finally:
        if client is not None:
            await client.aclose()
        if host is not None:
            await host.aclose()
        elif not core.close():
            raise AssertionError('Fresh Saved Core close remains pending')
    assert core._closed
    print(json.dumps({'success': True, 'actualCases': 1, 'module_sha256': image.recipe.module_sha256, 'image_sha256': image.sha256,
        'case': 'public_separate_process_saved_status_without_prepare_or_dispatch'}))


asyncio.run(main())
