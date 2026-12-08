"""Generate private memory declarations from the existing C headers."""
from __future__ import annotations

import argparse
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
NATIVE = Path('packages/python-local-runtime/native/pre-root')
HEADER = NATIVE / 'memory_abi.generated.h'


def declarations(root: Path = ROOT):
    functions = {}
    for file in ('owned_capacity.h', 'owned_domain_borrow.h'):
        original = (root / NATIVE / file).read_text()
        source = re.sub(r'/\*.*?\*/', '', original, flags=re.S)
        for match in re.finditer(r'^(int|size_t|actql_owned_capacity\s*\*)\s*(actql_native_\w+)\s*\(([^()]*)\);', source, re.M):
            result, name, arguments = match.groups()
            parameters = []
            for argument in arguments.split(','):
                if argument.strip() in ('', 'void'):
                    continue
                parameter = re.fullmatch(r'\s*(.+?)(\w+)(\[\d+\])?\s*', argument, re.S)
                if parameter is None:
                    raise ValueError('Unclassified memory parameter: ' + name)
                kind, role, array = parameter.groups()
                kind = ' '.join(kind.split())
                parameters.append((role, kind + (' *' if array else ''), array))
            functions[name] = (result, tuple(parameters), str(NATIVE / file))
    return functions


def outputs(root: Path = ROOT):
    functions = declarations(root)
    header = ['/* Generated from the existing C headers. */',
              '#ifndef ACTQL_PRIVATE_MEMORY_ABI_GENERATED_H', '#define ACTQL_PRIVATE_MEMORY_ABI_GENERATED_H',
              '#include "owned_capacity.h"', '#include "owned_domain_borrow.h"']
    for name, (result, parameters, _) in sorted(functions.items()):
        arguments = ', '.join(p[1] + ' ' + p[0] for p in parameters) or 'void'
        header.append(result + ' ' + name + '(' + arguments + ');')
    return {root / HEADER: '\n'.join([*header, '#endif', ''])}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    for path, rendered in outputs().items():
        if args.check:
            if path.read_text() != rendered:
                raise SystemExit('Private Native memory binding is stale: ' + str(path))
        else:
            path.write_text(rendered)
    print('Private Native memory binding is current: ' + str(len(declarations())))
