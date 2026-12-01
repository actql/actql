"""Open the same selected platform image in source SDK lifecycle fixtures."""

from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

from actql_sdk._local_core import LocalCore, _NORMAL_HOST_BOOTSTRAP_FUEL
from actql_sdk._local_distribution import _execution_component_platform, _read_file
from actql_sdk._local_engine import _InstalledImageInput, _checked_installed_image
from actql_sdk._local_product import InstalledLocalHost, _ordinary_core_limits


ROOT = Path(__file__).resolve().parents[2]


def selected_image(module: Path, artifact: Path) -> _InstalledImageInput:
    spec = spec_from_file_location('python_local_runtime_recipe',
        ROOT / 'scripts/prepare-python-local-runtime.py')
    if spec is None or spec.loader is None:
        raise ValueError('Original Python Local runtime recipe is unavailable')
    recipe = module_from_spec(spec)
    spec.loader.exec_module(recipe)
    components = recipe.verify_artifact(artifact,
        target_platform=_execution_component_platform())
    _read_file(module, maximum=32 * 1024 * 1024, digest=components.module_sha256)
    return _checked_installed_image(components)


def new_core(image: _InstalledImageInput) -> LocalCore:
    return LocalCore(None, digest=image.recipe.module_sha256, _compiled_image=image,
        _ordinary_host=True, transfer_capacity=12 * 1024 * 1024,
        slots=128, resources=_ordinary_core_limits(), fuel=_NORMAL_HOST_BOOTSTRAP_FUEL)


def open_original(core: LocalCore, state: Path) -> InstalledLocalHost:
    with core._host_operation(initial=True):
        return InstalledLocalHost(core, state, now=lambda: 1_800_000_000_000,
            observed_at='2026-11-18T00:00:00.000Z', sdk_finite=True)
