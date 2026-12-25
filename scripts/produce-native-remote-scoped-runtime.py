"""Explicit maintainer build of one selected command with the stock runtime.

Run through the existing local-check guard. This prepares a distinct artifact;
never installs it, executes it, changes the selected toolchain, or grants capacity.
The default remains the Remote CLI. Select --entry src/cmd/native_client for
the Local CLI's original release/no-strip recipe with the toolchain runtime
and the ordinary command memory adapter.
Neither selection supplies an installed Host, read claim or numeric profile.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import runpy
import shlex
import subprocess
import sys
import time
import shutil
import signal
import threading

ROOT = Path(__file__).resolve().parents[1]
ENTRY = 'src/cmd/native_remote_resident_site'
LOCAL_ENTRY = 'src/cmd/native_client'
BUNDLE_ENTRY = 'src/cmd/native_runtime_bundle'
DIRECT_TARGET = 'x86_64-unknown-linux-gnu'
C_BACKEND = 'pinned ordinary C (MOONBIT_NEW_NATIVE=0)'
DIRECT_BACKEND = 'pinned moonc object (' + DIRECT_TARGET + ')'
STOCK_RUNTIME_RECIPE = ROOT / 'scripts/native-command-runtime.json'
STOCK_RUNTIME_BYTES = STOCK_RUNTIME_RECIPE.read_bytes()
STOCK_RUNTIME = json.loads(STOCK_RUNTIME_BYTES)
COMMAND_HEADERS = {
    'owned_capacity.h': ROOT / 'src/platform_native/host_bootstrap/owned_capacity.h',
}
LOCAL_MEMORY_DEFINE = 'ACTQL_NATIVE_COMMAND_STANDARD_MEMORY'
FILE_CUSTODY_DEFINE = 'ACTQL_FILE_NATIVE_READ_CUSTODY'
SQLITE_CUSTODY_DEFINE = 'ACTQL_SQLITE_NATIVE_READ_CUSTODY'
CRYPTO_CUSTODY_DEFINE = 'ACTQL_CRYPTO_NATIVE_READ_CUSTODY'
RUNTIME_ORIGINALS = {Path(path).name: identity for path, identity in STOCK_RUNTIME['inputs'].items()
                     if path.startswith('lib/runtime/')}
RUNTIME_NAMES = frozenset(Path(name).stem for name in RUNTIME_ORIGINALS)
SQLITE_BINDING_ROOT = ROOT / 'packages/sqlite-binding'
PINNED_SQLITE_STUB = Path('.mooncakes/mizchi/sqlite/stub.c')
PINNED_SQLITE_DEPENDENCY_PREPARATION = ROOT / 'scripts/pinned_sqlite_dependency.py'
PINNED_SQLITE_PACKAGES = frozenset(('actql/sqlite_binding', 'mizchi/sqlite',
                                    'moonbitlang/x/encoding', 'moonbitlang/x/unicode'))
PINNED_CHECKSUM_PACKAGE = 'moonbitlang/x/crypto'
MOONBIT_X_ROOT = ROOT / '.mooncakes/moonbitlang/x'
RELEASE_UTF_OBJECTS = frozenset(('moonbit_simdutf.o', 'simdutf.o'))


def _run_build_process(command, *, cwd, env, timeout, stdout, stderr,
                       stop_grace_seconds=5.0):
    """Own only this entered build group; termination grace grants no work."""
    if timeout <= 0 or not 0 < stop_grace_seconds <= 5:
        raise ValueError('Positive original build timeout and bounded stop grace required')
    child = None
    opening, stopping, interrupted = True, False, None
    signal_cleanup = None
    handlers = {}

    class InterruptedBuild(BaseException):
        pass

    def interrupt(number, _frame):
        nonlocal interrupted
        if stopping:
            return
        interrupted = number
        # Retain the original PID before an interrupt can leave Popen. Once
        # opening returns, the same signal is handled before any wait/return.
        if not opening:
            raise InterruptedBuild()

    def group_alive():
        child.poll()  # Reap this direct child, never another owner's process.
        try:
            os.killpg(child.pid, 0)
            return True
        except ProcessLookupError:
            return False

    def wait_group(deadline):
        while group_alive():
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return False
            time.sleep(min(0.025, remaining))
        return True

    def stop_group():
        for requested in (signal.SIGTERM, signal.SIGKILL):
            if not group_alive():
                return True
            try:
                os.killpg(child.pid, requested)
            except ProcessLookupError:
                pass
            if wait_group(time.monotonic() + stop_grace_seconds):
                return True
        return False

    # The producer calls this on its main thread. Preserve ignored/custom
    # handlers; defer only default termination/KeyboardInterrupt until cleanup.
    if threading.current_thread() is threading.main_thread():
        for number in (signal.SIGTERM, signal.SIGINT):
            previous = signal.getsignal(number)
            if previous in (signal.SIG_DFL, signal.default_int_handler):
                handlers[number] = previous
                signal.signal(number, interrupt)
    try:
        child = subprocess.Popen(command, cwd=cwd, env=env, stdout=stdout,
                                 stderr=stderr, start_new_session=True)
        opening = False
        if interrupted is not None:
            raise InterruptedBuild()
        deadline = time.monotonic() + timeout
        code = child.wait(timeout=timeout)
        if code == 0:
            # A leader exiting zero cannot abandon an original compiler that
            # still holds the group. Its wait uses the SAME work deadline.
            if not wait_group(deadline):
                raise subprocess.TimeoutExpired(command, timeout)
            return subprocess.CompletedProcess(command, code)
        stopping = True
        result = subprocess.CompletedProcess(command, code)
        try:
            result.build_cleanup_pending = not stop_group()
        except BaseException as cleanup:
            result.build_cleanup_pending = True
            result.build_cleanup_error = type(cleanup).__name__
        return result
    except BaseException as primary:
        stopping = True
        cleanup_error = None
        if child is not None:
            try:
                primary.build_cleanup_pending = not stop_group()
            except BaseException as cleanup:
                primary.build_cleanup_pending = True
                cleanup_error = type(cleanup).__name__
                primary.add_note('Build group cleanup failed: ' + cleanup_error)
            if primary.build_cleanup_pending:
                primary.add_note('Original build process group cleanup remains unconfirmed')
                if interrupted is not None:
                    signal_cleanup = {'pending': True, 'signal': interrupted}
                    if cleanup_error is not None:
                        signal_cleanup['error'] = cleanup_error[:64]
        raise
    finally:
        if signal_cleanup is not None:
            # Default termination would discard the exception notes. Emit one
            # bounded inert diagnostic while repeated default signals remain
            # deferred; no command/input/output/error message is disclosed.
            try:
                os.write(2, ('ACTQL_NATIVE_BUILD_CLEANUP ' +
                    json.dumps(signal_cleanup, separators=(',', ':')) + '\n').encode())
            except BaseException:
                pass  # Diagnostic failure cannot replace the original signal.
        for number, previous in handlers.items():
            signal.signal(number, previous)
        if interrupted is not None:
            # Default SIGTERM remains SIGTERM; default SIGINT retains the
            # caller's KeyboardInterrupt, after this original group has drained.
            signal.raise_signal(interrupted)


RESIDENT_RECIPE = Path(ENTRY) / 'initial_control_recipe.json'
# Exact ports for the retained scoped-provider diagnostic producer.
LOCAL_COMPONENT_PROVIDER_EXPORTS = (
    'actql_native_owned_current',
    'actql_native_owned_allocate',
    'actql_native_owned_retire',
    'actql_read_context_retain',
    'actql_read_context_release_after_owner_ack',
    'actql_bootstrap_current_read_context',
    'actql_native_file_scoped_allocate',
    'actql_native_file_scoped_free',
)
COMMAND_COMPONENT_EXPORTS = ('actql_native_read_is_current',)


def selected_entry(entry: str) -> str:
    if entry not in (ENTRY, LOCAL_ENTRY, BUNDLE_ENTRY):
        raise ValueError('Only the original Remote, Local or bundle installer CLI entry may be selected')
    return entry.removeprefix('src/')


def moon_build_arguments(moon_home: Path, emission: Path, entry: str) -> list[str]:
    selected_entry(entry)
    # The existing Remote recipe strips; the ordinary Local artifact recipe
    # does not. Its native_client package remains the source of its selected flags.
    return [str(moon_home / 'bin/moon'), 'build', '--target', 'native', '--release',
            *(['--strip'] if entry != LOCAL_ENTRY else []),
            '--target-dir', str(emission), '-j', '1', entry]


def original(path: Path) -> dict[str, object]:
    if path.is_symlink() or not path.is_file():
        raise ValueError('Original build input unavailable: ' + str(path))
    data = path.read_bytes()
    return {'path': str(path), 'bytes': len(data), 'sha256': hashlib.sha256(data).hexdigest()}


def stock_runtime_record(target: str) -> dict[str, object]:
    return {
        'target': target,
        'recipe_sha256': hashlib.sha256(STOCK_RUNTIME_BYTES).hexdigest(),
        'inputs': {**STOCK_RUNTIME['inputs'], **STOCK_RUNTIME['targets'][target]},
    }


def under(path: Path, root: Path) -> bool:
    return path.is_absolute() and path.resolve().is_relative_to(root.resolve())


def moon_command_arguments(line: str, moon_home: Path) -> list[str]:
    """Resolve the toolchain path emitted by the selected Moon compiler."""
    parts = [re.sub(r'\$(?:MOON_HOME|MOON_TOOLCHAIN_ROOT)(?=/|$)',
                    lambda _: str(moon_home), part) for part in shlex.split(line)]
    if any('$' in part for part in parts):
        raise ValueError('Unresolved build placeholder')
    return parts


def selected_path_arguments(arguments: list[str], emission: Path,
                            drivers: tuple[Path, ...] = ()) -> list[str]:
    """Canonicalize only the selected emission and exact private drivers.

    Pinned Moon prints in-checkout outputs relatively, then may invoke its C
    port with absolute paths. Other inputs and compiler flags remain literal.
    """
    result = []
    for index, argument in enumerate(arguments):
        path = Path(argument)
        if not path.is_absolute():
            absolute = (ROOT / path).resolve()
            if under(absolute, emission) or (index == 0 and absolute in drivers):
                argument = str(absolute)
        result.append(argument)
    return result


def resident_initial_control_header(source: str, destination: Path) -> dict[str, object]:
    return command_initial_control_header(source, destination, ENTRY)


def command_initial_control_header(source: str, destination: Path, entry: str,
                                   target: str = 'darwin-arm64') -> dict[str, object]:
    """Pin a private physical entry, not a public Host/Run budget profile."""
    if re.fullmatch(r'[0-9a-f]{40}', source) is None:
        raise ValueError('Exact Resident source pin is required')
    if entry not in (ENTRY, BUNDLE_ENTRY):
        raise ValueError('No private command recipe for this entry')
    if target not in ('darwin-arm64', 'linux-x64'):
        raise ValueError('No selected command recipe for this target/entry')
    path = ROOT / entry / ('initial_control_recipe.linux-x64.json' if target == 'linux-x64'
                           else 'initial_control_recipe.json')
    raw = path.read_bytes()
    recipe = json.loads(raw)
    quantities = {
        'generation': 'GENERATION', 'capacityBytes': 'CAPACITY',
        'controlEnvelopeBytes': 'CONTROL_ENVELOPE', 'maximumArguments': 'ARGUMENTS',
        'maximumArgumentBytes': 'ARGUMENT_BYTES',
        'maximumArgumentStorageBytes': 'ARGUMENT_STORAGE',
        'maximumEnvironmentEntries': 'ENVIRONMENT_ENTRIES',
        'maximumEnvironmentStorageBytes': 'ENVIRONMENT_STORAGE',
    }
    resident_quantities = ({'sqliteHeapBytes': 'SQLITE_HEAP',
                            'cryptoHeapBytes': 'CRYPTO_HEAP',
                            'maximumDiagnosticBytes': 'DIAGNOSTIC_BYTES'}
                           if entry == ENTRY else {})
    installer_quantities = ({'managedPayloadBytes': 'MANAGED_PAYLOAD',
                             'sqliteHeapBytes': 'SQLITE_HEAP',
                             'cryptoHeapBytes': 'CRYPTO_HEAP',
                             'maximumDiagnosticBytes': 'DIAGNOSTIC_BYTES'}
                            if entry == BUNDLE_ENTRY else {})
    if target == 'linux-x64':
        installer_quantities['stockFileControlBytes'] = 'STOCK_FILE_CONTROL_BYTES'
    if (set(recipe) != {'kind', 'target', 'ledger', *quantities, *resident_quantities, *installer_quantities}
            or recipe['kind'] != ('private-resident-command-initial-control' if entry == ENTRY
                                  else 'private-runtime-bundle-command-initial-control')
            or recipe['target'] != target
            or set(recipe['ledger']) != {'planning_work', 'attempts', 'holdings',
                                         'transfer_bytes', 'retained_bytes'}
            or any(type(recipe[k]) is not int or not 0 < recipe[k] <= 2**31-1
                   for k in {**quantities, **resident_quantities, **installer_quantities})
            or any(type(v) is not int or not 0 <= v <= 2**31-1
                   for v in recipe['ledger'].values())
            or any(recipe['ledger'][k] <= 0 for k in ('planning_work', 'attempts', 'holdings'))
            or recipe['ledger']['transfer_bytes'] != 0
            or recipe['ledger']['retained_bytes'] != 0
            or recipe['maximumArgumentStorageBytes'] > 1048576
            or recipe['maximumEnvironmentEntries'] > 10000
            or recipe['maximumArgumentBytes'] > recipe['maximumArgumentStorageBytes']
            or recipe['capacityBytes'] % (4096 if target == 'linux-x64' else 16384)
            or (target == 'linux-x64' and (recipe['stockFileControlBytes'] != 4096
                or recipe['stockFileControlBytes'] >= recipe['controlEnvelopeBytes']))):
        raise ValueError('Incomplete Resident initial-control recipe')
    if entry == ENTRY and (
            recipe['sqliteHeapBytes'] % 16384 or recipe['cryptoHeapBytes'] % 16384
            or recipe['sqliteHeapBytes'] + recipe['cryptoHeapBytes'] >= recipe['capacityBytes']):
        raise ValueError('Resident component extents cannot coexist in original arena')
    if entry == BUNDLE_ENTRY and (
            recipe['sqliteHeapBytes'] % 16384 or recipe['cryptoHeapBytes'] % 16384
            or recipe['managedPayloadBytes'] + recipe['sqliteHeapBytes']
               + recipe['cryptoHeapBytes'] >= recipe['capacityBytes']):
        raise ValueError('Installer component extents cannot coexist in original arena')
    digest = hashlib.sha256(raw).hexdigest()
    lines = ['/* Private selected Resident entry DATA; not authority or capacity. */',
             '#define ACTQL_RESIDENT_SOURCE_SHA "' + source + '"',
             '#define ACTQL_RESIDENT_RECIPE_SHA "' + digest + '"',
             '#define ACTQL_RESIDENT_TARGET_' + ('LINUX_X64' if target == 'linux-x64' else 'DARWIN_ARM64') + ' 1']
    lines += ['#define ACTQL_RESIDENT_' + macro + ' ' + str(recipe[key])
              for key, macro in quantities.items()]
    lines += ['#define ACTQL_RESIDENT_' + key.upper() + ' ' + str(recipe['ledger'][key])
              for key in ('planning_work', 'attempts', 'holdings')]
    lines += ['#define ACTQL_RESIDENT_' + macro + ' ' + str(recipe[key])
              for key, macro in resident_quantities.items()]
    lines += ['#define ACTQL_BUNDLE_' + macro + ' ' + str(recipe[key])
              for key, macro in installer_quantities.items()]
    with destination.open('x') as stream:
        stream.write('\n'.join(lines) + '\n')
    return {'recipe': original(path), 'header': original(destination),
            'source': source, 'recipeSha256': digest, 'selected': recipe,
            'permission': False, 'physicalAcquired': False}


def local_initial_entry_arguments(parts: list[str], moon_home: Path,
                                  emission: Path, *, split_core: bool = False) -> list[str]:
    """Validate selected link members without imposing initializer order."""
    runtime = str(moon_home / 'lib/libmoonbitrun.o')
    directory = emission / 'native/release/build/actql/actql/cmd/native_client'
    archive_name = r'libnative_client\.a' if split_core else r'libnative_client-[0-9a-f]{16}\.a'
    archives = [p for p in parts if Path(p).parent == directory
                and re.fullmatch(archive_name, Path(p).name)]
    runtime_members = [str(p if p.is_absolute() else ROOT / p) for p in map(Path, parts)]
    if runtime_members.count(runtime) != 1 or len(archives) != 1:
        raise ValueError('Exact original CLI archive and allocator object are required')
    return list(parts)


def local_stock_file_control_header(source: str, destination: Path) -> dict[str, object]:
    """Select the existing Linux File record census, not a bundle arena."""
    if re.fullmatch(r'[0-9a-f]{40}', source) is None:
        raise ValueError('Exact Local CLI source pin is required')
    path = ROOT / LOCAL_ENTRY / 'stock_file_control.linux-x64.json'
    raw = path.read_bytes()
    recipe = json.loads(raw)
    if recipe != {'kind': 'private-native-client-stock-file-control',
                  'target': 'linux-x64', 'stockFileControlBytes': 4096}:
        raise ValueError('Exact Local Linux stock-File control recipe required')
    # The shared Linux provider profile already serves Resident and Bundle.
    # Its macro names select the same layout only; the ordinary Local entry
    # does not acquire either command's initial arena, capture or budget.
    with destination.open('x') as stream:
        stream.write('/* Local command fixed File records; not arena capacity. */\n'
                     '#define ACTQL_BUNDLE_STOCK_FILE_CONTROL_BYTES 4096\n')
    return {'recipe': original(path), 'header': original(destination),
            'source': source, 'recipeSha256': hashlib.sha256(raw).hexdigest(),
            'selected': recipe, 'permission': False, 'physicalAcquired': False}


def commands_for(output: str, moon_home: Path, emission: Path, command_include: Path,
                 clang: Path, sdk: Path, *, cc_driver: Path | None = None,
                 ar_driver: Path | None = None, entry: str = ENTRY,
                 source_sha: str | None = None,
                 package_version: str | None = None,
                 resident_control_header: Path | None = None,
                 bundle_control_header: Path | None = None,
                 local_control_header: Path | None = None,
                 target: str = 'darwin-arm64',
                 stock_file_control_bytes: int | None = None,
                 require_split_core: bool = False,
                 pinned_sqlite_archive: Path | None = None,
                 scoped: bool = True) -> list[list[str]]:
    """Keep the actual pinned dry-run closure; reject other targets/entries."""
    entry_package = selected_entry(entry)
    if target not in ('darwin-arm64', 'linux-x64'):
        raise ValueError('No selected scoped command for this target/entry')
    if scoped and target == 'linux-x64' and stock_file_control_bytes != 4096:
        raise ValueError('Exact bundle stock-File control page required')
    if package_version is not None:
        from python_release_cohort import select_release_version
        if entry != LOCAL_ENTRY:
            raise ValueError('Package version belongs to the Native client, not the resident helper')
        package_version = select_release_version(package_version)['version']
    if entry == LOCAL_ENTRY and (source_sha is None or re.fullmatch(r'[0-9a-f]{40}', source_sha) is None):
        raise ValueError('Exact Local CLI source pin is required')
    control_header = (resident_control_header if entry == ENTRY else
                      bundle_control_header if entry == BUNDLE_ENTRY else local_control_header)
    control_label = 'Resident' if entry == ENTRY else 'Bundle installer'
    control_macro = 'ACTQL_RESIDENT_' if entry == ENTRY else 'ACTQL_BUNDLE_'
    valid_resident_pin = (source_sha is not None and re.fullmatch(r'[0-9a-f]{40}', source_sha) is not None
                          and control_header is not None
                          and under(control_header, emission.parent)
                          and not any(c in str(control_header) for c in '\n\r"\\'))
    if scoped and target == 'linux-x64' and entry == LOCAL_ENTRY and not valid_resident_pin:
        raise ValueError('Exact Local CLI source and owned stock-File control header required')
    build_directory = emission / 'native/release/build'
    core = build_directory / 'actql/actql' / entry_package / (Path(entry_package).name + '.c')
    core_object = core.parent / '__moonbit_link_core__' / core.with_suffix('.o').name
    executable = core.with_suffix('.exe')
    runtime_archive = build_directory / 'libruntime.a'
    runtime_objects = {build_directory / f'runtime-{name}.o' for name in RUNTIME_NAMES}
    moon = str(moon_home / 'bin/moon')
    utf_objects = {moon_home / 'lib' / name for name in RELEASE_UTF_OBJECTS}
    commands: list[list[str]] = []
    links = finals = providers = source_pins = version_pins = resident_entries = 0
    runtime: set[str] = set()
    modules: set[str] = set()
    outputs: set[Path] = set()
    duplicate_outputs = False
    compiled: set[Path] = set()
    wrapped_archives: set[Path] = set()
    archived_objects: set[Path] = set()
    compile_runtime_objects: set[Path] = set()
    split_compile = split_final = legacy_archive = False
    for line in output.splitlines():
        parts = moon_command_arguments(line, moon_home)
        if not parts:
            continue
        if any(p.split('=', 1)[0] in {prefix + define
                for prefix in ('', '-D', '-U')
                for define in (LOCAL_MEMORY_DEFINE, FILE_CUSTODY_DEFINE, SQLITE_CUSTODY_DEFINE, CRYPTO_CUSTODY_DEFINE)} for p in parts):
            raise ValueError('Ordinary CLI memory must be selected by the producer')
        parts = selected_path_arguments(parts, emission,
                    tuple(p for p in (cc_driver, ar_driver) if p is not None))
        archive_files = None
        wrapped = parts[0] in ('moon', moon) and parts[1:4] == ['tool', 'archive', '--output']
        archive_command = parts
        if wrapped:
            if len(parts) < 10 or parts[5] != '--' or ar_driver is None:
                raise ValueError('Invalid Moon archive command')
            archive_command = selected_path_arguments(parts[6:], emission, (ar_driver,))
            if archive_command[0] != str(ar_driver):
                raise ValueError('Foreign Moon archive driver')
            parts = [moon, *parts[1:6], *archive_command]
        if ar_driver is not None and archive_command[0] == str(ar_driver):
            if archive_command[1:4] == ['-r', '-c', '-s']:
                archive_files = archive_command[4:]
            elif len(archive_command) >= 4 and archive_command[1] in ('rcs', 'crs', 'cq', 'qc'):
                archive_files = archive_command[2:]
            if archive_files is None or len(archive_files) < 2:
                raise ValueError('Unexpected original archive operation')
            output_path = Path(archive_files[0])
            if wrapped and Path(parts[4]) != output_path:
                raise ValueError('Moon archive output differs from its original ar output')
        elif parts.count('-o') == 1 and parts[-1] != '-o':
            output_path = Path(parts[parts.index('-o') + 1])
        else:
            raise ValueError('Missing selected build output')
        if not under(output_path, emission):
            raise ValueError('Build output escapes selected artifact')
        duplicate_outputs = duplicate_outputs or output_path in outputs
        outputs.add(output_path)
        if parts[0] == 'moonc':
            if len(parts) < 2 or parts[1] not in ('build-package', 'link-core'):
                raise ValueError('Unexpected Moon compiler operation')
            if '-target' not in parts or parts[parts.index('-target') + 1] != 'native':
                raise ValueError('Foreign Moon compiler target')
            if parts[1] == 'build-package':
                package = parts[parts.index('-pkg') + 1]
                allowed = (package.startswith('actql/actql/') or package == PINNED_CHECKSUM_PACKAGE
                           or (pinned_sqlite_archive is not None and package in PINNED_SQLITE_PACKAGES))
                if not allowed or package in modules:
                    raise ValueError('Duplicate or foreign generated package: ' + package)
                modules.add(package)
            else:
                links += 1
                if Path(parts[parts.index('-o') + 1]) != core:
                    raise ValueError('Foreign generated Core module')
            parts[0] = str(moon_home / 'bin/moonc')
        elif parts[0] == str(cc_driver or Path('/usr/bin/cc')):
            sources = [p for p in parts[1:] if p.endswith('.c')]
            final = '-c' not in parts
            provider_arguments = []
            if final:
                finals += 1
                if output_path != executable:
                    raise ValueError('Foreign executable output')
                if sources:
                    if sources != [str(core)] or split_compile:
                        raise ValueError('Foreign final Core source')
                else:
                    objects = [ROOT / p for p in parts[1:] if p.endswith('.o')]
                    archives = [ROOT / p for p in parts[1:] if p.endswith('.a')]
                    selected_archives = {*wrapped_archives, moon_home / 'lib/libbacktrace.a'}
                    if (not split_compile or runtime_archive not in wrapped_archives
                            or len(objects) != 2 or set(objects) != {core_object, moon_home / 'lib/libmoonbitrun.o'}
                            or len(archives) != len(selected_archives) or set(archives) != selected_archives):
                        raise ValueError('Foreign or incomplete split Core final link')
                    split_final = True
                if entry == LOCAL_ENTRY:
                    parts = local_initial_entry_arguments(parts, moon_home, emission, split_core=split_final)
                if pinned_sqlite_archive is not None:
                    parts = [part for part in parts if part != '-lsqlite3']
                    parts.append(str(pinned_sqlite_archive))
                if any(p == '-rdynamic' or 'exported_symbol' in p or 'export-dynamic' in p for p in parts):
                    raise ValueError('Duplicate or foreign component exports')
                if scoped:
                    parts.extend(('-Wl,-exported_symbol,_' if target == 'darwin-arm64'
                                  else '-Wl,--export-dynamic-symbol=') + symbol
                                 for symbol in COMMAND_COMPONENT_EXPORTS)
            elif len(sources) != 1 or output_path.suffix != '.o':
                raise ValueError('Each original C compile must have one source and one object')
            else:
                compiled.add(output_path)
            source = Path(sources[0]) if sources else None
            resolved = source if source is None or source.is_absolute() else ROOT / source
            if not final and source == core:
                if split_compile or links != 1 or output_path != core_object:
                    raise ValueError('Foreign generated Core object')
                split_compile = True
            elif not final and under(resolved, moon_home / 'lib/runtime'):
                if (resolved.parent != moon_home / 'lib/runtime'
                        or source.name not in RUNTIME_ORIGINALS or source.stem in runtime):
                    raise ValueError('Duplicate or foreign runtime source')
                runtime.add(source.stem)
                if output_path == build_directory / f'runtime-{source.stem}.o':
                    compile_runtime_objects.add(output_path)
            elif not final:
                # Preserve the actual source, including relative include layout.
                sqlite_binding = (pinned_sqlite_archive is not None and
                                  resolved == ROOT / PINNED_SQLITE_STUB)
                if not sqlite_binding and not under(resolved, ROOT / 'src'):
                    raise ValueError('Foreign FFI source')
                # The Read component ABI uses ordinary memory. Keep its
                # headers separate from the original compiler/runtime headers.
                if sqlite_binding:
                    provider_arguments = ['-I' + str(pinned_sqlite_archive.parent)]
                elif scoped:
                    provider_arguments = ['-I' + str(command_include),
                        '-DACTQL_SCOPED_READ_ALLOCATOR', '-DACTQL_RUNTIME_MANAGED_VALUES=1']
                if resolved.resolve() == (ROOT / 'src/platform_native/host_bootstrap/bootstrap_stub.c').resolve():
                    providers += 1
                    if scoped:
                        parts.append('-D' + LOCAL_MEMORY_DEFINE)
                if scoped and resolved.resolve() in (
                    ROOT / 'src/platform_native/filesystem/filesystem_stub.c',
                    ROOT / 'src/platform_native/remote_journal/inspection_stub.c',
                ):
                    parts.append('-D' + FILE_CUSTODY_DEFINE)
                if scoped and resolved.resolve() == (ROOT / 'src/platform_native/sqlite/sqlite_stub.c').resolve():
                    parts.append('-D' + SQLITE_CUSTODY_DEFINE)
                if scoped and resolved.resolve() == (ROOT / 'src/platform_native/signature/signature_stub.c').resolve():
                    parts.append('-D' + CRYPTO_CUSTODY_DEFINE)
                if entry in (ENTRY, BUNDLE_ENTRY) and resolved.resolve() == (ROOT / entry / 'initial_control_stub.c').resolve():
                    if not valid_resident_pin:
                        raise ValueError('Exact ' + control_label + ' source and owned initial-control header required')
                    if any(p.startswith(('-DACTQL_RESIDENT_', '-DACTQL_BUNDLE_')) for p in parts):
                        raise ValueError('Duplicate ' + control_label + ' entry compiler selection')
                    resident_entries += 1
                    parts.append('-D' + control_macro + 'INITIAL_CONTROL_HEADER="' + str(control_header) + '"')
                if scoped and entry == LOCAL_ENTRY and resolved.resolve() == (ROOT / 'src/cmd/native_client/stdout_stub.c').resolve():
                    if any(p.startswith(('-DACTQL_NATIVE_CLIENT_SOURCE_SHA', '-DACTQL_NATIVE_COMMAND_OPERATIONAL_ENTRY', '-DACTQL_NATIVE_COMMAND_INITIAL_OS_RECIPE')) for p in parts):
                        raise ValueError('Duplicate Local CLI source pin')
                    source_pins += 1
                    parts.append('-DACTQL_NATIVE_CLIENT_SOURCE_SHA="' + source_sha + '"')
                if package_version is not None and resolved.resolve() == (ROOT / 'src/cmd/native_client/version_stub.c').resolve():
                    if any(p.startswith('-DACTQL_NATIVE_CLIENT_PACKAGE_VERSION') for p in parts):
                        raise ValueError('Duplicate Native package version compiler input')
                    version_pins += 1
                    parts.append('-DACTQL_NATIVE_CLIENT_PACKAGE_VERSION="' + package_version + '"')
            parts[0] = str(clang)
            parts[1:1] = (["-isysroot", str(sdk), "-mmacosx-version-min=11.0"]
                          if target == 'darwin-arm64' else [] if not scoped else [
                              '-D_GNU_SOURCE', '-DACTQL_NATIVE_LINUX_X64_BUNDLE_ENTRY',
                              *(['-DACTQL_NATIVE_LINUX_X64_RESIDENT_ENTRY'] if entry == ENTRY else []),
                              '-include', str(control_header),
                              # Original LP64 {pointer,size_t,unsigned} record is24; its
                              # same compiled provider checks that layout and total page.
                              '-DACTQL_NATIVE_LINUX_STOCK_FILE_SLOTS=' + str((stock_file_control_bytes - 8) // 24),
                          ]) + provider_arguments
        elif wrapped:
            members = [ROOT / p for p in archive_files[1:]]
            if len(members) != len(set(members)):
                raise ValueError('Duplicate Moon archive member')
            if output_path == runtime_archive:
                if compile_runtime_objects != runtime_objects or set(members) != runtime_objects | utf_objects:
                    raise ValueError('Foreign or incomplete Moon runtime archive')
                owned = runtime_objects
            else:
                owned = set(members)
                if (output_path.name != f'lib{output_path.parent.name}.a'
                        or any(member.parent != output_path.parent for member in owned)
                        or not owned <= compiled - runtime_objects - {core_object}):
                    raise ValueError('Foreign or unproduced Moon FFI archive member')
            if archived_objects & owned:
                raise ValueError('Duplicate Moon archive object owner')
            archived_objects.update(owned)
            wrapped_archives.add(output_path)
        elif ar_driver is not None and parts[0] == str(ar_driver):
            legacy_archive = True
            members = [p if p.is_absolute() else ROOT / p for p in map(Path, archive_files)]
            outside = [p for p in members if not under(p, emission)]
            if outside:
                # Ordinary pinned release Moon links these two UTF conversion
                # objects into its runtime archive. Keep that exact command;
                # neither an arbitrary external object nor an FFI archive may
                # acquire this exception. Their bytes join the input receipt.
                selected = {moon_home / 'lib' / name for name in RELEASE_UTF_OBJECTS}
                if (output_path.parent != emission / 'native/release/build'
                        or not output_path.name.startswith('libruntime-')
                        or output_path.suffix != '.a'
                        or len(outside) != len(selected) or set(outside) != selected):
                    raise ValueError('Foreign archive input')
        elif Path(parts[0]).name == 'libtool':
            legacy_archive = True
            if parts[0] != '/Library/Developer/CommandLineTools/usr/bin/libtool' or '-static' not in parts:
                raise ValueError('Foreign archive tool')
        else:
            raise ValueError('Unexpected selected build tool')
        commands.append(parts)
    if (links, finals, providers) != (1, 1, 1) or runtime != RUNTIME_NAMES:
        raise ValueError('Incomplete or duplicated Core/runtime/provider composition')
    if require_split_core and not split_final:
        raise ValueError('Pinned Moon requires its split Core and archive composition')
    if split_compile != split_final or bool(wrapped_archives) != split_final or (
            split_final and (legacy_archive or archived_objects != compiled - {core_object})):
        raise ValueError('Incomplete or mixed Moon archive and Core composition')
    if entry in (ENTRY, BUNDLE_ENTRY) and not valid_resident_pin:
        raise ValueError('Exact ' + control_label + ' source and owned initial-control header required')
    if scoped and entry == LOCAL_ENTRY and source_pins != 1:
        raise ValueError('Missing or duplicate Local CLI source pin entrance')
    if entry in (ENTRY, BUNDLE_ENTRY) and resident_entries != 1:
        raise ValueError('Missing or duplicate ' + control_label + ' initial-control entrance')
    if package_version is not None and version_pins != 1:
        raise ValueError('Missing or duplicate Native package version stub compilation')
    if 'actql/actql/' + entry_package not in modules:
        raise ValueError('Selected CLI entry is missing')
    if duplicate_outputs:
        raise ValueError('Duplicate selected build output')
    return commands


def canonical_c_arguments(arguments: list[str], emission: Path | None = None) -> list[str]:
    # Moon prints checkout C and in-checkout toolchain members relatively, then
    # invokes cc with absolute spellings. Selection has already checked the exact
    # source/runtime/link members; flags and outputs still match unchanged.
    if emission is not None:
        arguments = selected_path_arguments(arguments, emission)
    selected = []
    pinned_stub_relative = './' + str(PINNED_SQLITE_STUB)
    for p in arguments:
        if p == pinned_stub_relative:
            selected.append(str((ROOT / PINNED_SQLITE_STUB).resolve()))
        elif p.startswith('-I./.toolchains/'):
            selected.append('-I' + str((ROOT / p[2:]).resolve()))
        elif (p.startswith('./src/') and p.endswith('.c')) or p.startswith('./.toolchains/'):
            selected.append(str((ROOT / p).resolve()))
        else:
            selected.append(p)
    return selected


def direct_core_arguments(arguments: list[str], emission: Path) -> list[str]:
    arguments = selected_path_arguments(arguments, emission)
    result = []
    for argument in arguments:
        if argument.startswith('./'):
            argument = str(ROOT / argument[2:])
        elif ':./' in argument:
            package, path = argument.split(':', 1)
            argument = package + ':' + str(ROOT / path[2:])
        result.append(argument)
    return result


def compile_direct_core(plan_path: Path, compiler: str, invocation: list[str]) -> None:
    # Moon uses one argument per line for its large link-core response file.
    arguments = invocation
    if len(invocation) == 2 and invocation[0] == '-rsp-file':
        arguments = [line for line in Path(invocation[1]).read_text().splitlines()
                     if line and not line.startswith('#')]
    if not arguments or arguments[0] != 'link-core':
        os.execv(compiler, [compiler, *invocation])
    plan = json.loads(plan_path.read_text())
    emission = Path(plan['emission'])
    step = plan['direct_core']
    original_args = direct_core_arguments(arguments, emission)
    if original_args != direct_core_arguments(step['original'], emission):
        raise ValueError('Unplanned direct Core compiler invocation')
    selected = step['selected']
    if selected[0] != compiler:
        raise ValueError('Direct Core plan selected another compiler')
    output = Path(selected[selected.index('-o') + 1])
    output.parent.mkdir(parents=True, exist_ok=True)
    result = subprocess.run(selected, check=False)
    receipt = {'invocation': invocation, 'original': original_args,
               'selected': selected, 'exit': result.returncode}
    if result.returncode == 0:
        receipt['output'] = original(output)
    Path(step['receipt']).write_text(json.dumps(receipt, indent=2) + '\n')
    if result.returncode:
        raise SystemExit(result.returncode)


def compile_selected_c(plan_path: Path, arguments: list[str]) -> None:
    """Private cc port: accept only an exact step from this Moon invocation."""
    plan = json.loads(plan_path.read_text())
    emission = Path(plan['emission']) if 'emission' in plan else None
    actual = canonical_c_arguments(arguments, emission)
    direct = plan.get('direct_core')
    if direct and actual == canonical_c_arguments(direct['omitted_c'], emission):
        receipt = json.loads(Path(direct['receipt']).read_text())
        output = Path(actual[actual.index('-o') + 1])
        if receipt['exit'] != 0 or original(output) != receipt['output']:
            raise ValueError('Direct Core output unavailable at the planned C handoff')
        return
    matches = [step for step in plan['steps']
               if canonical_c_arguments(step['original'], emission) == actual]
    if len(matches) != 1:
        raise ValueError('Unplanned or ambiguous C compiler invocation')
    step = matches[0]
    for item in plan['allocator_inputs']:
        if original(Path(item['path'])) != item:
            raise ValueError('Selected command source input changed before C compilation')
    command = step['selected']
    ccache = os.environ.get('ACTQL_CI_LINUX_CCACHE')
    if ccache and sys.platform == 'linux' and '-c' in command:
        command = [ccache, *command]
    result = subprocess.run(command, check=False)
    output = Path(step['selected'][step['selected'].index('-o') + 1])
    receipt = {'original': arguments, 'selected': step['selected'], 'exit': result.returncode}
    if result.returncode == 0:
        receipt['output'] = original(output)
    # Distinct output names and j1 preserve one actual record per selected step.
    Path(step['receipt']).write_text(json.dumps(receipt, indent=2) + '\n')
    if result.returncode:
        raise SystemExit(result.returncode)


def build(source: str, moon_home: Path, clang: Path, sdk: Path,
          destination: Path, seconds: int, *, plan_only: bool,
          entry: str = ENTRY, package_version: str | None = None,
          target: str = 'darwin-arm64', compiler_backend: str = 'c',
          scoped: bool = True) -> dict[str, object]:
    entry_package = selected_entry(entry)
    if target not in ('darwin-arm64', 'linux-x64'):
        raise ValueError('No selected scoped command for this target/entry')
    direct = compiler_backend == 'moonc-object'
    if compiler_backend not in ('c', 'moonc-object') or (
            direct and (target != 'linux-x64' or entry != LOCAL_ENTRY)) or (
            not scoped and not direct):
        raise ValueError('Direct Core compilation is limited to the Linux Native client')
    if package_version is not None:
        from python_release_cohort import select_release_version
        if entry != LOCAL_ENTRY:
            raise ValueError('Only the Native client has a release package version')
        package_version = select_release_version(package_version)['version']
    if type(seconds) is not int or seconds <= 0 or type(plan_only) is not bool:
        raise ValueError('Explicit positive preparation budget required')
    deadline = time.monotonic() + seconds
    environment = {**os.environ, 'MOON_HOME': str(moon_home), 'MOONBIT_NEW_NATIVE': '0',
                   **({'SDKROOT': str(sdk), 'MACOSX_DEPLOYMENT_TARGET': '11.0'} if target == 'darwin-arm64' else {}),
                   'PATH': str(moon_home / 'bin') + ':/usr/bin:/bin:/usr/sbin:/sbin'}

    if direct:
        environment.pop('MOONC_OVERRIDE', None)

    def run(command: list[str], *, capture: bool = False) -> str:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError('Selected build preparation budget exhausted')
        try:
            result = subprocess.run(command, cwd=ROOT, env=environment, check=True,
                                    timeout=remaining, text=True, capture_output=capture)
        except subprocess.CalledProcessError as error:
            if capture and destination.exists():
                (destination / 'tool-failure.stdout').write_text(error.stdout or '')
                (destination / 'tool-failure.stderr').write_text(error.stderr or '')
                (destination / 'tool-failure-command.json').write_text(json.dumps(command) + '\n')
            raise
        return result.stdout if capture else ''

    actual = ('darwin-arm64' if platform.system() == 'Darwin' and platform.machine() == 'arm64'
              else 'linux-x64' if platform.system() == 'Linux' and platform.machine() == 'x86_64' else None)
    if actual != target:
        raise ValueError('Selected command target does not match the actual producer')
    if (run(['git', 'rev-parse', 'HEAD'], capture=True).strip() != source
            or run(['git', 'status', '--porcelain'], capture=True)):
        raise ValueError('Exact clean committed build source required')
    pin = json.loads((ROOT / 'toolchain.json').read_text())
    if pin['version'] != STOCK_RUNTIME['toolchain']:
        raise ValueError('Stock runtime source recipe does not match the selected toolchain')
    if json.loads((moon_home / 'installed.json').read_text()) != {'pin': pin, 'platform': target}:
        raise ValueError('Original toolchain marker mismatch')
    if (run([str(moon_home / 'bin/moonc'), '-v'], capture=True).strip() != pin['moonc']
            or run([str(moon_home / 'bin/moon'), 'version'], capture=True).splitlines()[0] != 'moon ' + pin['moon']):
        raise ValueError('Original compiler mismatch')
    if (target == 'darwin-arm64' and (sdk is None or not sdk.is_dir() or sdk.is_symlink())) or not clang.is_file():
        raise ValueError('Original compiler/SDK unavailable')
    stock_runtime = stock_runtime_record(target)
    stock_inputs = stock_runtime['inputs']
    for path, identity in stock_inputs.items():
        if original(moon_home / path) != {'path': str(moon_home / path), **identity}:
            raise ValueError('Selected stock runtime input changed: ' + path)
    sqlite_preparation = runpy.run_path(str(PINNED_SQLITE_DEPENDENCY_PREPARATION))
    sqlite_head = sqlite_preparation['prepare_pinned_sqlite_dependency'](ROOT, moon_home)
    destination.mkdir(parents=True, exist_ok=False)
    command_include = destination / 'component-include'
    command_include.mkdir()
    command_header_inputs = []
    for name, path in COMMAND_HEADERS.items():
        selected_header = command_include / name
        shutil.copyfile(path, selected_header)
        source_header = original(path)
        copied_header = original(selected_header)
        if copied_header != {**source_header, 'path': str(selected_header)}:
            raise ValueError('Selected command component header changed: ' + name)
        command_header_inputs.extend([source_header, copied_header])
    resident_control = (command_initial_control_header(source, destination /
                        ('resident-initial-control.h' if entry == ENTRY else 'bundle-initial-control.h'), entry, target)
                        if entry in (ENTRY, BUNDLE_ENTRY) else
                        local_stock_file_control_header(source, destination / 'local-stock-file-control.h')
                        if scoped and target == 'linux-x64' else None)
    emission = destination / 'emission'
    cc_driver = destination / 'bin/cc'
    cc_driver.parent.mkdir()
    ar_driver = cc_driver.parent / 'ar'
    # Moon resolves this sibling for an explicitly selected compiler directory.
    # Delegate the real selected archiver; no archive bytes are synthesized.
    original_ar = (Path('/Library/Developer/CommandLineTools/usr/bin/ar') if target == 'darwin-arm64'
                   else Path(shutil.which('ar') or '/missing-selected-ar').resolve())
    if not original_ar.is_file():
        raise ValueError('Original selected archiver unavailable')
    ar_driver.write_text('#!/bin/sh\nexec ' + shlex.quote(str(original_ar)) + ' "$@"\n')
    ar_driver.chmod(0o755)
    cc_plan = destination / 'cc-plan.json'
    # Moon retains dependency/registry generation and the package compiler
    # arguments, including -all-pkgs. The C port checks each planned step.
    python = Path(sys.executable).resolve()
    cc_driver.write_text('#!' + str(python) + '\n'
        + 'import importlib.util, sys, subprocess\nfrom pathlib import Path\n'
        + 'if sys.argv[1:] in (["--version"], ["-v"]):\n'
        + '    raise SystemExit(subprocess.run([' + repr(str(clang)) + ',*sys.argv[1:]]).returncode)\n'
        + 's=importlib.util.spec_from_file_location("remote_cc",' + repr(str(Path(__file__).resolve())) + ')\n'
        + 'm=importlib.util.module_from_spec(s); s.loader.exec_module(m)\n'
        + 'm.compile_selected_c(Path(' + repr(str(cc_plan)) + '),sys.argv[1:])\n')
    cc_driver.chmod(0o755)
    environment['PATH'] = str(cc_driver.parent) + ':' + environment['PATH']
    moon_arguments = moon_build_arguments(moon_home, emission, entry)
    dry = run(moon_arguments + ['--dry-run'], capture=True)
    (destination / 'moon-dry-run.txt').write_text(dry)
    pinned_sqlite = None
    sqlite_inputs = set()
    built_packages = {
        parts[parts.index('-pkg') + 1]
        for line in dry.splitlines()
        if (parts := shlex.split(line))[:2] == ['moonc', 'build-package']
    }
    if 'mizchi/sqlite' in built_packages:
        sqlite_gitlink = run(
            ['git', 'rev-parse', f'{source}:packages/sqlite-binding/vendor/sqlite'], capture=True).strip()
        if sqlite_head != sqlite_gitlink:
            raise ValueError('Pinned Local Journal requires the selected clean SQLite fork')
        source_archive = os.environ.get('ACTQL_NATIVE_CLI_SQLITE_ARCHIVE')
        if not source_archive and not scoped:
            upstream = json.loads((ROOT / 'packages/python-local-runtime/native/sqlite-component/source.json')
                                  .read_text())['upstream']
            source_archive = str(destination / 'sqlite-original.zip')
            run(['curl', '--fail', '--silent', '--show-error', '--location',
                 '--max-filesize', str(upstream['bytes']), '--output', source_archive, upstream['url']])
        if not source_archive:
            raise ValueError('Pinned Local Journal requires the original SQLite archive')
        pinned_sqlite, sqlite_inputs = sqlite_preparation['compile_pinned_journal_sqlite'](
            ROOT, run, destination, clang, original_ar, sdk, Path(source_archive))
    commands = commands_for(dry, moon_home, emission, command_include, clang, sdk,
                            cc_driver=cc_driver, ar_driver=ar_driver, entry=entry, source_sha=source,
                            package_version=package_version,
                            resident_control_header=(Path(resident_control['header']['path'])
                                                     if resident_control and entry == ENTRY else None),
                            bundle_control_header=(Path(resident_control['header']['path'])
                                                   if resident_control and entry == BUNDLE_ENTRY else None),
                            local_control_header=(Path(resident_control['header']['path'])
                                                  if resident_control and entry == LOCAL_ENTRY else None), target=target,
                            stock_file_control_bytes=(resident_control['selected']['stockFileControlBytes']
                                if resident_control and target == 'linux-x64' else None), require_split_core=True,
                            pinned_sqlite_archive=pinned_sqlite, scoped=scoped)
    originals = [selected_path_arguments(
                    moon_command_arguments(line, moon_home),
                    emission, (cc_driver, ar_driver))
                 for line in dry.splitlines() if line.strip()]
    c_steps = [{'original': before[1:], 'selected': after,
                'receipt': str(destination / ('cc-' + str(index) + '.json'))}
               for index, (before, after) in enumerate(zip(originals, commands))
               if before[0] == str(cc_driver)]
    direct_plan = {}
    if direct:
        core = emission / 'native/release/build/actql/actql/cmd/native_client/native_client.c'
        core_link, = [command for command in commands if command[1] == 'link-core']
        core_compile, = [step for step in c_steps if str(core) in step['selected']]
        link_arguments = direct_core_arguments(core_link[1:], emission)
        link_arguments[link_arguments.index('-target') + 1] = DIRECT_TARGET
        link_arguments[link_arguments.index('-o') + 1] = core_compile['selected'][core_compile['selected'].index('-o') + 1]
        direct_command = [core_link[0], *link_arguments]
        direct_plan['direct_core'] = {'original': core_link[1:], 'selected': direct_command,
            'receipt': str(destination / 'moonc-link-core.json'), 'omitted_c': core_compile['original']}
        commands[commands.index(core_link)] = direct_command
        commands.remove(core_compile['selected'])
        c_steps.remove(core_compile)
        final_link, = [step['selected'] for step in c_steps
                       if str(core.with_suffix('.exe')) in step['selected']]
        # Drop the direct back end's large static symbol table. The dynamic
        # exports selected above still serve the in-process component ABI.
        final_link.append('-Wl,--strip-all')
        moonc_driver = cc_driver.parent / 'moonc'
        moonc_driver.write_text('#!' + str(python) + '\n'
            + 'import importlib.util, sys\nfrom pathlib import Path\n'
            + 's=importlib.util.spec_from_file_location("remote_cc",' + repr(str(Path(__file__).resolve())) + ')\n'
            + 'm=importlib.util.module_from_spec(s); s.loader.exec_module(m)\n'
            + 'm.compile_direct_core(Path(' + repr(str(cc_plan)) + '),'
            + repr(core_link[0]) + ',sys.argv[1:])\n')
        moonc_driver.chmod(0o755)
        environment['MOONC_OVERRIDE'] = str(moonc_driver)
    (destination / 'commands.json').write_text(json.dumps(commands, indent=2) + '\n')
    command_include_paths = ([ROOT / ENTRY / name for name in
                              ('initial_control_stub.c', 'initial_control_capture.h')]
                             if entry == BUNDLE_ENTRY else
                             [ROOT / ENTRY / 'initial_control_capture.h'] if entry == ENTRY else [])
    if target == 'linux-x64' and entry in (ENTRY, BUNDLE_ENTRY):
        command_include_paths.append(ROOT / BUNDLE_ENTRY / 'initial_control_capture_linux_x64.h')
    command_include_inputs = [original(path) for path in command_include_paths]
    cc_plan.write_text(json.dumps({'steps': c_steps, 'emission': str(emission), **direct_plan,
        'allocator_inputs': command_header_inputs
            + ([resident_control['recipe'], resident_control['header']] if resident_control else [])
            + command_include_inputs + [original(path) for path in sorted(sqlite_inputs)]}, indent=2) + '\n')
    # Preserve all selected package sources, the original pinned Core and FFI
    # include closure, and the exact runtime recipe. Source SHA alone cannot
    # stand in for the separately installed compiler/runtime/Core inputs.
    packages = [c[c.index('-pkg') + 1].removeprefix('actql/actql/')
                for c in commands if c[0] == str(moon_home / 'bin/moonc') and c[1] == 'build-package']
    paths = {ROOT / 'toolchain.json', ROOT / 'moon.mod', ROOT / 'moon.work', Path(__file__), STOCK_RUNTIME_RECIPE, clang,
             cc_driver, ar_driver, cc_plan, python,
             original_ar, moon_home / 'installed.json',
             moon_home / 'bin/moon', moon_home / 'bin/moonc',
             moon_home / 'lib/libmoonbitrun.o', moon_home / 'lib/libbacktrace.a'}
    if target == 'darwin-arm64':
        paths.update((Path('/Library/Developer/CommandLineTools/usr/bin/libtool'), sdk / 'SDKSettings.json'))
    if direct:
        paths.add(moonc_driver)
    paths.update(moon_home / 'lib' / name for name in RELEASE_UTF_OBJECTS)
    paths.update(moon_home / path for path in stock_inputs)
    paths.update(COMMAND_HEADERS.values())
    paths.update(command_include / name for name in COMMAND_HEADERS)
    if resident_control:
        paths.update((Path(resident_control['recipe']['path']), Path(resident_control['header']['path'])))
        # The selected command compiles the shared private helpers into its OWN
        # image. Preserve their include closure, not another command's handle.
        paths.update(command_include_paths)
    if package_version is not None:
        node = shutil.which('node')
        if node is None:
            raise ValueError('Explicit package version needs the selected build-time Node parser')
        paths.update((ROOT / 'scripts/release-version.mjs', ROOT / 'scripts/python_release_cohort.py', Path(node).resolve()))
    paths.update(sqlite_inputs)
    if pinned_sqlite is not None:
        paths.update((
            SQLITE_BINDING_ROOT / 'moon.mod',
            SQLITE_BINDING_ROOT / 'vendor/sqlite/moon.mod',
            PINNED_SQLITE_DEPENDENCY_PREPARATION,
            ROOT / PINNED_SQLITE_STUB.parent / 'moon.mod',
        ))
    dependency_modules = {
        'mizchi/sqlite': ROOT / PINNED_SQLITE_STUB.parent,
        'actql/sqlite_binding': SQLITE_BINDING_ROOT / 'src',
        'moonbitlang/x/encoding': MOONBIT_X_ROOT / 'encoding',
        'moonbitlang/x/unicode': MOONBIT_X_ROOT / 'unicode',
        PINNED_CHECKSUM_PACKAGE: MOONBIT_X_ROOT / 'crypto',
    }
    if PINNED_CHECKSUM_PACKAGE in packages:
        paths.add(MOONBIT_X_ROOT / 'moon.mod')
    for package in packages:
        directory = dependency_modules.get(package, ROOT / 'src' / package)
        paths.update(p for p in directory.iterdir()
                     if p.is_file() and p.suffix in ('.mbt', '.pkg', '.c', '.h', '.inc'))
    for directory in (moon_home / 'include', moon_home / 'lib/runtime',
                      moon_home / 'lib/core/_build/native/release/bundle'):
        paths.update(p for p in directory.rglob('*') if p.is_file()
                     and p.suffix in ('.mi', '.core', '.c', '.h', '.inc', '.json', '.py', '.patch'))
    inputs = [original(p) for p in sorted(paths)]
    stock_paths = {str(moon_home / path): identity for path, identity in stock_inputs.items()}
    for item in command_header_inputs:
        stock_paths[item['path']] = {key: item[key] for key in ('bytes', 'sha256')}
    for item in inputs:
        expected = stock_paths.get(item['path'])
        if expected is not None and item != {'path': item['path'], **expected}:
            raise ValueError('Selected stock runtime input changed: ' + str(item['path']))
    (destination / 'inputs.json').write_text(json.dumps(inputs, indent=2) + '\n')
    receipt: dict[str, object] = {
        'source': source, 'entry': entry, 'target': target,
        'compiler_backend': DIRECT_BACKEND if direct else C_BACKEND,
        'package_registry': 'Generated by ordinary pinned Moon; no compiler arguments omitted',
        'compiler_profile': 'ordinary Moon --release' + (' --strip' if entry != LOCAL_ENTRY else ''),
        'selected_packages': packages, 'core_modules': 1, 'providers': 1,
        'stock_runtime': stock_runtime, 'plan_only': plan_only, 'commands_completed': 0,
        'installed_supplier': False, 'normal_profile': None, 'runtime_cases': 0, 'public_e2e': 0,
    }
    if resident_control:
        receipt['resident_initial_control' if entry == ENTRY else
                'bundle_initial_control' if entry == BUNDLE_ENTRY else 'local_stock_file_control'] = resident_control
    if package_version is not None:
        receipt['package_version'] = package_version
    (destination / 'progress.json').write_text(json.dumps(receipt, indent=2) + '\n')
    if not plan_only:
        build_command = moon_arguments + ['--verbose']
        (destination / 'moon-build-command.json').write_text(json.dumps(build_command, indent=2) + '\n')
        with (destination / 'moon-build.stdout').open('wb') as stdout, (destination / 'moon-build.stderr').open('wb') as stderr:
            result = _run_build_process(build_command, cwd=ROOT, env=environment,
                                        timeout=max(0.001, deadline - time.monotonic()),
                                        stdout=stdout, stderr=stderr)
        receipt['moon_build_exit'] = result.returncode
        completed = [json.loads(Path(step['receipt']).read_text()) for step in c_steps if Path(step['receipt']).exists()]
        receipt['completed_c_steps'] = len(completed)
        (destination / 'progress.json').write_text(json.dumps(receipt, indent=2) + '\n')
        if result.returncode:
            failure = RuntimeError('Ordinary Moon build failed; original stdout/stderr and C receipts retained')
            if result.build_cleanup_pending:
                failure.add_note('Original build process group cleanup remains unconfirmed')
            cleanup_error = getattr(result, 'build_cleanup_error', None)
            if cleanup_error is not None:
                failure.add_note('Build group cleanup failed: ' + cleanup_error)
            raise failure
        if len(completed) != len(c_steps) or any(step['exit'] != 0 for step in completed):
            raise ValueError('Not every selected C step has an actual successful receipt')
        receipt['commands_completed'] = len(commands)
        executable = emission / 'native/release/build/actql/actql' / entry_package / (Path(entry_package).name + '.exe')
        receipt['executable'] = original(executable)
        if direct:
            step = direct_plan['direct_core']
            observed = json.loads(Path(step['receipt']).read_text())
            if (observed['exit'] != 0 or observed['selected'] != step['selected']
                    or executable.with_suffix('.c').exists()):
                raise ValueError('Unexpected direct Core build evidence')
            receipt['generated_object'] = observed['output']
        else:
            receipt['generated_c'] = original(executable.with_suffix('.c'))
    for item in inputs:
        if original(Path(str(item['path']))) != item:
            raise ValueError('Original build input changed during preparation')
    if (run(['git', 'rev-parse', 'HEAD'], capture=True).strip() != source
            or run(['git', 'status', '--porcelain'], capture=True)):
        raise ValueError('Original build source changed during preparation')
    # Last-only completion metadata. A failed command leaves the same partial
    # output/progress for inspection; it is never an installed runtime supplier.
    (destination / 'build.json').write_text(json.dumps(receipt, indent=2) + '\n')
    return receipt


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True)
    parser.add_argument('--moon-home', type=Path, required=True)
    parser.add_argument('--clang', type=Path, required=True)
    parser.add_argument('--sdk', type=Path)
    parser.add_argument('--target', choices=('darwin-arm64', 'linux-x64'), default='darwin-arm64')
    parser.add_argument('--destination', type=Path, required=True)
    parser.add_argument('--seconds', type=int, required=True)
    parser.add_argument('--plan-only', action='store_true')
    parser.add_argument('--entry', choices=(ENTRY, LOCAL_ENTRY, BUNDLE_ENTRY), default=ENTRY)
    parser.add_argument('--package-version')
    parser.add_argument('--compiler-backend', choices=('c', 'moonc-object'), default='c')
    parser.add_argument('--ordinary-local-entry', action='store_true')
    args = parser.parse_args()
    print(json.dumps(build(args.source, args.moon_home.resolve(), args.clang,
                           args.sdk, args.destination.resolve(), args.seconds,
                           plan_only=args.plan_only, entry=args.entry,
                           package_version=args.package_version, target=args.target,
                           compiler_backend=args.compiler_backend,
                           scoped=not args.ordinary_local_entry), sort_keys=True))
