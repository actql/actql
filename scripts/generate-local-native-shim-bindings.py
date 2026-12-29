"""Generate the private Native redeclaration header from named C shim definitions."""
from __future__ import annotations

import argparse
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
ENTRY = Path('src/platform_native/installed_arena_entry')
HEADER = ENTRY / 'shim_abi.generated.h'
SHIMS = ('control', 'backing', 'domain', 'domain_read', 'worker_selection',
         'original_read', 'live_channel', 'process', 'sqlite', 'sqlite_database',
         'packaged_product', 'local_journal', 'local_host_resources',
         'local_adoption', 'read_crypto')
SCALARS = frozenset(('int', 'int32_t', 'int64_t', 'uint64_t', 'size_t',
                     'uint16_t', 'uint8_t', 'unsigned char', 'double', 'bool'))


def check_parameter_type(text: str) -> None:
    text = ' '.join(text.replace('const ', '').split())
    base = text.replace('*', '').strip()
    if base in SCALARS:
        return
    if base != 'void' and not base.startswith('actql_'):
        raise ValueError('Unclassified private Native C type: ' + text)
    if '*' not in text:
        raise ValueError('Opaque value must remain a pointer: ' + text)


def source_path(shim: str) -> Path:
    # The existing Native Host owns this one implementation. Its .c includes
    # the .h body so ordinary Moon incremental builds track include changes.
    if shim == 'local_journal':
        return Path('src/platform_native/client_host/local_journal_shim_impl.h')
    return ENTRY / (shim + '_shim.c')


def declarations(root: Path = ROOT) -> dict[str, str]:
    declarations = {}
    for shim in SHIMS:
        original = (root / source_path(shim)).read_text()
        source = original
        # Expand only the local, named operation macros already used by these
        # shims. Their bodies remain the source authority, including role names.
        for macro in re.finditer(r'^#define (\w+)\(([^()]*)\) ((?:[^\n]*\\\n)+[^\n]*)', original, re.M):
            name, parameters, body = macro.groups()
            parameters = [p.strip() for p in parameters.split(',')]
            body = body.replace('\\\n', '\n')
            def expand(call):
                arguments = [a.strip() for a in call[1].split(',')]
                if len(arguments) != len(parameters) or not all(re.fullmatch(r'\w+', a) for a in arguments):
                    raise ValueError('Unsupported private Native macro: ' + name)
                result = body
                for parameter, argument in zip(parameters, arguments):
                    result = re.sub(r'\b' + parameter + r'\b', argument, result)
                return result
            source = re.sub(r'^' + name + r'\(([^()]*)\)', expand, source, flags=re.M)
        results = 'int32_t|int64_t|uint64_t|int|size_t'
        pattern = r'^((?:' + results + r'))\s+(actql_\w+)\s*\(([^()]*)\)\s*\{'
        for match in re.finditer(pattern, source, re.M):
            result, symbol, arguments = match.groups()
            parameters = []
            for argument in arguments.split(','):
                argument = argument.strip()
                if argument in ('', 'void'):
                    continue
                parameter = re.fullmatch(r'(.+?)([A-Za-z_]\w*)(\[\d+\])?', argument, re.S)
                if parameter is None:
                    raise ValueError('Unnamed Native parameter: ' + symbol)
                native_type, name, array = parameter.groups()
                if array:
                    native_type = native_type.strip() + ' *'
                check_parameter_type(native_type)
                parameters.append(' '.join(native_type.split()) + ' ' + name)
            if symbol in declarations:
                raise ValueError('Duplicate Native symbol: ' + symbol)
            if symbol not in original:
                raise ValueError('Missing original Native declaration: ' + symbol)
            args = ', '.join(parameters) or 'void'
            declarations[symbol] = f'{result} {symbol}({args});'
    if not declarations:
        raise ValueError('No private Native declarations found')
    return declarations


def render_header(entries: dict[str, str]) -> str:
    guard = 'ACTQL_PRIVATE_SHIM_ABI_GENERATED_H'
    lines = ['/* Generated from the existing named C shim definitions. */',
             '#ifndef ' + guard, '#define ' + guard]
    lines.extend('#include "' + shim + '_shim.h"' for shim in SHIMS)
    lines.extend(entries[symbol] for symbol in sorted(entries))
    return '\n'.join([*lines, '#endif', ''])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    path = ROOT / HEADER
    entries = declarations()
    rendered = render_header(entries)
    if args.check:
        if path.read_text() != rendered:
            raise SystemExit('Private Native shim binding is stale: ' + str(path))
    else:
        path.write_text(rendered)
    print('Private Native shim C declarations are current: ' + str(len(entries)))
