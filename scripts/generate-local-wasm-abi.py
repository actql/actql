"""Generate scalar binding declarations from the existing MoonBit ABI roots.

This reads declarations, not function bodies or transition rules. Unsupported
syntax/types fail closed; actual compiled imports/exports remain an independent
check. Default generation and --check cover Python, C and the neutral contract.
The frozen Rust projection is selected only by the explicit --rust option.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / 'packages/python-sdk/src/actql_sdk/_local_wasm_abi.py'
COMPILER_OUTPUT = ROOT / 'packages/python-local-runtime/native/pre-root/compiler_core_abi.generated.h'
CONTRACT_OUTPUT = ROOT / 'spec/contracts/core-wasm-abi.generated.json'
RUST_OUTPUT = ROOT / 'packages/rust/src/abi_generated.rs'
SCALAR = {'Int': 'i32', 'Int64': 'i64'}
# Only these original imports lower borrowed source buffers to wasm32 payload
# offsets. Scalar exports and every other import remain scalar-only. The source
# annotations must keep each buffer alive through the whole foreign operation.
BORROWED_IMPORTS = {
    'journal_live_return_header': ('src/client_host_wasm/journal_observation.mbt',
        'physical_journal_live_return_header', {'key': 'Bytes', 'header': 'FixedArray[Byte]'}),
    'journal_read_scope': ('src/client_host_wasm/journal_observation.mbt',
        'physical_journal_read_scope', {'stamp': 'FixedArray[Byte]'}),
    'journal_offer_mutations': ('src/client_host_wasm/sdk_delivery_write_wire.mbt',
        'physical_journal_offer_mutations', {'packet': 'FixedArray[Byte]'}),
    'journal_observe_evidence_usage': ('src/client_host_wasm/sdk_delivery_write_wire.mbt',
        'physical_journal_observe_evidence_usage', {'scope': 'Bytes', 'response': 'FixedArray[Byte]'}),
    'journal_staged_mutations': ('src/client_host_wasm/sdk_delivery_write_wire.mbt',
        'physical_journal_staged_mutations', {'response': 'FixedArray[Byte]'}),
    'journal_read_body_batch': ('src/client_host_wasm/journal_observation.mbt',
        'physical_journal_read_body_batch', {
            'request_buffer': 'FixedArray[Byte]', 'response_buffer': 'FixedArray[Byte]',
        }),
    'journal_match_exact_rows': ('src/client_host_wasm/journal_observation.mbt',
        'physical_journal_match_exact_rows', {'rows_buffer': 'FixedArray[Byte]'}),
    'journal_query_header': ('src/client_host_wasm/journal_observation.mbt',
        'physical_journal_query_header', {
            'namespace_buffer': 'Bytes', 'key_buffer': 'Bytes',
            'header_buffer': 'FixedArray[Byte]',
        }),
    'journal_copy_row': ('src/client_host_wasm/journal_observation.mbt',
        'physical_journal_copy_row', {
            'key_buffer': 'FixedArray[Byte]', 'body_buffer': 'FixedArray[Byte]',
        }),
}
PUBLIC = re.compile(r'^pub fn (\w+)\((.*?)\)\s*->\s*(\w+)\s*\{', re.S | re.M)
IMPORT = re.compile(r'^fn (\w+)\(([^()]*)\)\s*->\s*(\w+)\s*=\s*"actql_host"\s*"([^"]+)"', re.S | re.M)
FAMILIES = (
    'buffer', 'program', 'check', 'run', 'submission', 'bootstrap', 'source_publication',
    'run_invocation', 'material', 'publication', 'publication_preflight',
    'publication_commit_export', 'payload_request', 'result_binding',
    'payload_chunk', 'payload_record', 'payload_reservation', 'payload_writing',
    'payload_allocation', 'payload_names', 'payload_binding', 'source', 'task',
    'compute', 'result', 'workspace', 'publisher', 'journal', 'current', 'original',
)


def unit(symbol: str, name: str) -> str:
    """Name the existing scalar domain, without copying Owner validation."""
    if symbol == 'actql_host.journal_offer_mutations':
        if name == 'holder':
            return 'same-instance original start or delivery holder in the active prewrite frame'
        if name == 'packet_bytes':
            return 'bounded extent of original ordered physical mutations and first-delivery reservation in bytes'
    if symbol == 'actql_host.journal_observe_evidence_usage':
        if name == 'holder':
            return 'same original first-delivery holder under the active Publication Write'
        if name == 'scope_bytes':
            return 'fixed 71-byte original logical Request scope CID'
        if name in ('max_entries', 'max_body_bytes'):
            return 'Common inventory bound for this original logical Request scope'
        if name == 'response':
            return 'borrowed wasm32 offset of two signed i64 physical inventory counts'
    if symbol == 'actql_publication_commit_export_prepare_sdk_read_delivery_storage' and name == 'maximum_scopes':
        return 'positive scope count from the admitted physical Publication writer profile'
    if (symbol in ('actql_publication_commit_export_prepare_sdk_read_delivery_storage',
                   'actql_publication_commit_export_produce_sdk_delivery_lookup')
            and name == 'observed_at_ms'):
        return 'original Saved delivery clock sample in Unix milliseconds, zero on a live input with its own sample'
    if symbol == 'actql_host.journal_staged_mutations':
        if name == 'holder':
            return 'same original offered mutation holder'
        if name == 'write_serial':
            return 'positive same Publication SQLite Write serial from the mutation offer'
        if name == 'response_bytes':
            return 'fixed 64-byte applied revision control'
    if symbol == 'actql_host.journal_read_body_batch':
        if name == 'mode':
            return 'low two bits choose the original Store reader use, bit 2 selects a prepaid body pair'
        if name in ('request_bytes', 'response_capacity'):
            return 'bounded bytes for the same synchronous original-memory observation'
        if name == 'row_count':
            return 'one through ten ordered row targets'
    if symbol == 'actql_host.journal_match_exact_rows' and name == 'row_count':
        return '1 through 16 ordered exact raw rows in the original read'
    if symbol == 'actql_host.journal_query_header' and name == 'mode':
        return '0 scan, 1 point, 2 named key census, 3 selected epoch authenticator'
    if symbol == 'actql_current_enter_read' and name == 'read_mode':
        return 'bit 0 selects retained installation facts, bit 1 Journal DATA only, bit 2 includes the verified original Journal epoch point'
    if symbol == 'actql_current_enter_read' and name == 'installation_input':
        return 'same-instance checked installation input, zero for the nested Publication reader'
    if symbol == 'actql_host.journal_read_scope' and name == 'ticket':
        return 'positive original current ticket; same uninterrupted physical reader observation only'
    if symbol == 'actql_host.journal_read_scope' and name == 'mode':
        return '0 Saved status, 1 live scope, 2 stamped live scope, 3 closed Saved phase'
    if symbol == 'actql_host.journal_read_scope' and name == 'stamp':
        return 'borrowed wasm32 byte-buffer offset; mode 2 writes a 40-byte stamp, mode 3 may lend its 48-byte Publication predecessor'
    if symbol == 'actql_submission_advance_saved_read':
        if name == 'handle':
            return 'same-instance original Saved operation'
        if name == 'current':
            return 'same original active Read, or zero for immutable planning only'
        if name == 'descriptor_ticket':
            return 'positive original child callback ticket for payload acquisition or zero for metadata only'
        if name == 'descriptor_copy_bytes':
            return 'charged physical capacity for the descriptor and its returned original child handle'
    if symbol == 'actql_publication_commit_export_acquire_reader_evidence':
        if name in ('result', 'binding_index'):
            return 'zero-based coordinate in the original Result and binding inventories'
        if name == 'physical_ticket':
            return 'next positive Host metadata callback ticket; zero checks binding on exhausted ticket allocation'
        if name == 'physical_copy_bytes':
            return 'charged Host allocation and copy extent for the fixed 237-byte original reader observation'
    if symbol == 'actql_publication_commit_export_validate_sealed_reader_facts':
        if name in ('result', 'binding_index'):
            return 'zero-based coordinate in the original Result and binding inventories'
        if name == 'observation':
            return 'same-instance sealed physical observation input handle in the current original frame'
    if symbol == 'actql_publication_commit_export_validate_live_reader_facts':
        if name in ('result', 'binding_index'):
            return 'zero-based coordinate in the same live Compute Result and binding inventories'
        if name == 'observation':
            return 'same-instance sealed physical observation input handle in the current live reader'
    if symbol == 'actql_publication_commit_export_validate_saved_reader_facts':
        if name in ('result', 'binding_index'):
            return 'zero-based coordinate 0..7 in the same original Saved Result and binding inventories'
        if name == 'observation':
            return 'same-instance sealed physical observation input handle; valid for the original reader only'
    if symbol == 'actql_publication_commit_export_produce_sdk_payload_chunk' and name == 'source_extent':
        return '0–65536 original source bytes owned by this output’s physical ticket'
    if symbol in ('actql_current_enter_read', 'actql_current_leave_read'):
        if name == 'physical_ticket':
            return 'exact installed Journal or Publication physical Read ticket in the same current scope'
        if name in ('reader', 'returned'):
            return 'signed i64 original physical Read sequence'
        if name in ('device_bits', 'inode_bits'):
            return 'unsigned original file identity in the i64 bit representation'
        if name == 'data_version':
            return 'original signed SQLite data_version before normalizing'
        if name == 'writer':
            return 'nonnegative original local Write sequence'
    if name == 'nonce':
        return 'positive instance nonce; identity only, not authority'
    if name == 'observed_at_ms':
        return 'nonnegative physical Unix epoch milliseconds; the original Owner decides availability and expiry'
    if name.endswith('_bytes') or name in {
        'bytes', 'length', 'transferred', 'uncertain', 'reserved_transfer',
        'held', 'reserved_retention', 'reserved_execution', 'peak_retention',
    }:
        return 'bytes; bounds and retention charge remain with original Owner'
    if name in {'planning', 'planning_work', 'quantum'}:
        return 'logical work units; original Owner bounds'
    if name in {'max_slots', 'attempts', 'holdings', 'count',
                'reserved_attempts', 'live_reservations', 'live_delegations'}:
        return 'count in ' + symbol + '; original named collection/chunk bounds'
    borrowed = BORROWED_IMPORTS.get(symbol.removeprefix('actql_host.'))
    if symbol.startswith('actql_host.') and borrowed is not None and name in borrowed[2]:
        return 'borrowed wasm32 byte-buffer payload offset; lifetime spans the entire synchronous original-memory import'
    if name == 'offset' or name.endswith('_offset'):
        return 'private bounded wasm32 payload offset; synchronous same-instance memory borrow only'
    if name in {'start', 'index', 'byte'}:
        return ('byte value0..255' if name == 'byte' else
                'zero-based position in ' + symbol + '; original Owner bounds')
    if name == 'http_status' and symbol == 'actql_task_finish_model_request':
        return 'observed complete HTTP status 200..599, or 0 without response custody'
    if name in {'kind', 'ordinal', 'field', 'stage', 'binding_index', 'eof', 'mode'}:
        return 'closed selector/flag of ' + symbol + '; unknown refused by original Owner'
    if name in {'ticket', 'physical_ticket', 'publication_ticket', 'physical_input'} or (
            symbol.startswith('actql_host.') and name == 'input'):
        return 'original physical callback ticket; no authority or wire identity'
    if name in {
        'account_input', 'attempt', 'clock_input', 'compute', 'configuration',
        'current', 'current_configuration', 'current_handle', 'configuration_handle', 'environment',
        'first_handle', 'handle', 'input', 'material', 'materials', 'parent',
        'payload_record', 'preparation', 'publication', 'publisher', 'reader',
        'request', 'restoration_handle', 'result', 'run', 'source', 'step_handle', 'submission', 'task',
    }:
        return 'same-instance original handle of ' + symbol + '.' + name
    raise ValueError('Unclassified ABI parameter unit: ' + symbol + '.' + name)


def parameters(raw: str, *, borrowed: dict[str, str] | None = None) -> tuple[tuple[str, str], ...]:
    result, buffers = [], {}
    for part in raw.split(','):
        if not part.strip():
            continue
        match = re.fullmatch(r'\s*(\w+)\s*:\s*(Int|Int64|Bytes|FixedArray\s*\[\s*Byte\s*\])\s*', part)
        if match is None:
            raise ValueError('Unsupported scalar ABI parameter declaration')
        kind = re.sub(r'\s+', '', match[2])
        if kind not in SCALAR:
            if borrowed is None or borrowed.get(match[1]) != kind:
                raise ValueError('Unsupported borrowed ABI parameter declaration')
            buffers[match[1]] = kind
        result.append((match[1], SCALAR.get(kind, 'i32')))
    if buffers != (borrowed or {}):
        raise ValueError('Missing original borrowed ABI parameter declaration')
    if len({name for name, _ in result}) != len(result):
        raise ValueError('Duplicate scalar ABI parameter')
    return tuple(result)


def import_parameters(raw: str, prefix: str, path: str, local: str,
                      name: str) -> tuple[tuple[str, str], ...]:
    expected = BORROWED_IMPORTS.get(name)
    if expected is None:
        return parameters(raw)
    source, symbol, buffers = expected
    if path != source or local != symbol:
        raise ValueError('Foreign original borrowed ABI import declaration')
    # Prefix is already comment/literal-masked. Only real adjacent annotations
    # count, never documentation or a string that mentions the borrow contract.
    annotations = []
    for line in reversed(prefix.splitlines()):
        value = line.strip()
        if not value:
            continue
        if not value.startswith('#'):
            break
        annotations.append(value)
    if len(annotations) != 2 or annotations.count('#unsafe_skip_stub_check') != 1:
        raise ValueError('Missing original borrowed ABI import annotations')
    borrow = next((re.fullmatch(r'#borrow\(([^()]*)\)', item) for item in annotations
                   if item != '#unsafe_skip_stub_check'), None)
    if borrow is None:
        raise ValueError('Invalid original borrowed ABI import annotation')
    names = [item.strip() for item in borrow[1].split(',')]
    if len(names) != len(set(names)) or set(names) != set(buffers):
        raise ValueError('Incomplete original borrowed ABI import annotation')
    return parameters(raw, borrowed=buffers)


def declaration_source(text: str, *, mask_literals: bool = True) -> str:
    """Mask non-code bytes while preserving declaration offsets and newlines."""
    output = list(text)
    index = 0

    def hide(begin, end):
        for cursor in range(begin, end):
            if text[cursor] not in '\r\n':
                output[cursor] = ' '

    while index < len(text):
        begin = index
        if text.startswith('//', index):
            end = text.find('\n', index)
            index = len(text) if end < 0 else end
            hide(begin, index)
        elif text.startswith('/*', index):
            depth = 1
            index += 2
            while index < len(text) and depth:
                if text.startswith('/*', index):
                    depth += 1
                    index += 2
                elif text.startswith('*/', index):
                    depth -= 1
                    index += 2
                else:
                    index += 1
            if depth:
                raise ValueError('Unterminated ABI source comment')
            hide(begin, index)
        elif text.startswith(('#|', '$|'), index):
            prefix = text[text.rfind('\n', 0, index) + 1:index]
            if prefix.strip():
                raise ValueError('Ambiguous ABI source raw literal')
            end = text.find('\n', index)
            index = len(text) if end < 0 else end
            hide(begin, index)
        elif text[index] in ('"', "'"):
            quote = text[index]
            index += 1
            while index < len(text) and text[index] != quote:
                if text[index] in '\r\n':
                    raise ValueError('Unterminated ABI source literal')
                if text[index] == '\\':
                    index += 1
                index += 1
            if index >= len(text):
                raise ValueError('Unterminated ABI source literal')
            index += 1
            if mask_literals:
                hide(begin, index)
        else:
            index += 1
    return ''.join(output)


def package_wasm_exports(path: Path) -> dict[str, str]:
    """Read the literal link.wasm.exports map without evaluating Moon code."""
    text = path.read_text()
    tokens = []
    index = 0
    while index < len(text):
        if text[index].isspace():
            index += 1
        elif text.startswith('//', index):
            end = text.find('\n', index)
            index = len(text) if end < 0 else end + 1
        elif text.startswith('/*', index):
            depth = 1
            index += 2
            while index < len(text) and depth:
                if text.startswith('/*', index):
                    depth += 1
                    index += 2
                elif text.startswith('*/', index):
                    depth -= 1
                    index += 2
                else:
                    index += 1
            if depth:
                raise ValueError('Unterminated ABI package comment')
        elif text[index] == '"':
            value, length = json.JSONDecoder().raw_decode(text[index:])
            tokens.append(('string', value))
            index += length
        else:
            match = re.match(r'[A-Za-z_][A-Za-z_0-9]*|[0-9]+', text[index:])
            value = match[0] if match else text[index]
            tokens.append(('word' if match else 'punctuation', value))
            index += len(value)
    options, nesting = [], []
    for cursor, token in enumerate(tokens):
        if token == ('word', 'options') and not nesting:
            options.append(cursor)
        if token[0] == 'punctuation':
            if token[1] in ('(', '{', '['):
                nesting.append(token[1])
            elif token[1] in (')', '}', ']'):
                expected = {')': '(', '}': '{', ']': '['}[token[1]]
                if not nesting or nesting.pop() != expected:
                    raise ValueError('Unbalanced ABI package map')
    if nesting:
        raise ValueError('Unbalanced ABI package map')
    if len(options) != 1:
        raise ValueError('Expected one literal ABI package options map')
    index = options[0] + 1

    def take(value):
        nonlocal index
        if index >= len(tokens) or tokens[index] != ('punctuation', value):
            raise ValueError('Unsupported ABI package map syntax: expected ' + value)
        index += 1

    def fields(end):
        nonlocal index
        result = {}
        while index < len(tokens) and tokens[index][1] != end:
            kind, key = tokens[index]
            if kind not in ('word', 'string') or key in result:
                raise ValueError('Duplicate or invalid ABI package map key')
            index += 1
            take(':')
            result[key] = value()
            if index < len(tokens) and tokens[index][1] != end:
                take(',')
        take(end)
        return result

    def value():
        nonlocal index
        if index >= len(tokens):
            raise ValueError('Missing ABI package map value')
        kind, item = tokens[index]
        index += 1
        if kind == 'string':
            return item
        if kind == 'word' and item.isdecimal():
            return int(item)
        if kind == 'word' and item in ('true', 'false'):
            return item == 'true'
        if item == '{':
            return fields('}')
        if item == '[':
            result = []
            while index < len(tokens) and tokens[index][1] != ']':
                result.append(value())
                if index < len(tokens) and tokens[index][1] != ']':
                    take(',')
            take(']')
            return result
        raise ValueError('Non-literal ABI package map value')

    take('(')
    config = fields(')')
    try:
        exports = config['link']['wasm']['exports']
    except (KeyError, TypeError):
        raise ValueError('Missing literal Wasm ABI export map') from None
    if not isinstance(exports, list) or not exports:
        raise ValueError('Invalid Wasm ABI export list')
    result, symbols = {}, set()
    for entry in exports:
        match = re.fullmatch(r'([A-Za-z_][A-Za-z_0-9]*):([A-Za-z_][A-Za-z_0-9]*)', entry) if isinstance(entry, str) else None
        if match is None or match[1] in result or match[2] in symbols:
            raise ValueError('Duplicate or invalid Wasm ABI export mapping')
        result[match[1]] = match[2]
        symbols.add(match[2])
    return result


def declarations(root: Path = ROOT) -> dict:
    """Read the original ABI once, independently of any Host language binding."""
    export_map = package_wasm_exports(root / "src/client_host_wasm/moon.pkg")
    remaining = set(export_map)
    exports, imports, origins, names = {}, {}, {}, {}
    sources = sorted((root / 'src/client_host_wasm').glob('*.mbt'))
    sources += [root / 'src/physical_resources/imported_child_ledger_wasm.mbt',
                root / 'src/physical_resources/platform_vm_capacity_wasm.mbt']
    for path in sources:
        text = path.read_text()
        if '#export_name(' in text:
            raise ValueError('ABI export annotations must not root test artifacts')
        code = declaration_source(text)
        matches = list(PUBLIC.finditer(code)) if path.parent.name == 'client_host_wasm' else []
        for match in matches:
            prefix = code[:match.start()]
            if prefix.count('{') != prefix.count('}'):
                raise ValueError('Nested ABI export declaration')
            local, raw, result = match.groups()
            if local not in remaining or result not in SCALAR:
                raise ValueError('Duplicate, unmapped or unsupported ABI export declaration')
            remaining.remove(local)
            export = export_map[local]
            args = parameters(raw)
            exports[export] = (' '.join(kind for _, kind in args), SCALAR[result])
            names[export] = args
            origins[export] = (str(path.relative_to(root)), local)
        for match in IMPORT.finditer(declaration_source(text, mask_literals=False)):
            local, raw, result, name = match.groups()
            if name in imports or result not in SCALAR:
                raise ValueError('Duplicate or unsupported ABI import')
            args = import_parameters(raw, code[:match.start()],
                                     str(path.relative_to(root)), local, name)
            imports[name] = (' '.join(kind for _, kind in args), SCALAR[result])
            names['actql_host.' + name] = args
            origins['actql_host.' + name] = (str(path.relative_to(root)), local)
    if remaining:
        raise ValueError('Missing ABI export declarations: ' + ', '.join(sorted(remaining)))
    version_source = (root / 'src/client_host_wasm/version.mbt').read_text()
    version = re.search(r'^pub fn host_abi_version\(\) -> Int\s*\{\s*(\d+)\s*\}', declaration_source(version_source), re.M)
    if version is None:
        raise ValueError('Unsupported ABI version declaration')
    groups = {family: {} for family in FAMILIES}
    for name, signature in sorted(exports.items()):
        if name == 'actql_host_abi_version':
            continue
        family = next((f for f in sorted(FAMILIES, key=len, reverse=True)
                       if name.startswith('actql_' + f + '_')), None)
        if family is None:
            raise ValueError('Unclassified ABI export: ' + name)
        groups[family][name.removeprefix('actql_' + family + '_')] = signature
    units = {symbol: tuple((name, unit(symbol, name)) for name, _ in args)
             for symbol, args in names.items()}
    return {'version': int(version[1]), 'exports': dict(sorted(exports.items())),
            'imports': dict(sorted(imports.items())), 'groups': groups,
            'parameters': names, 'units': units, 'origins': origins}


def render(root: Path = ROOT) -> str:
    model = declarations(root)
    lines = ['"""Generated by scripts/generate-local-wasm-abi.py; do not edit."""',
             '', 'LOCAL_CORE_ABI = ' + str(model['version']), '']
    for family, values in [*model['groups'].items(), ('import', model['imports'])]:
        lines.append('_' + family.upper() + '_SIGNATURES = {')
        lines.extend('    ' + repr(k) + ': ' + repr(v) + ',' for k, v in values.items())
        lines.extend(['}', ''])
    for label, values in [('ABI_PARAMETERS', model['parameters']),
                          ('ABI_PARAMETER_UNITS', model['units']),
                          ('ABI_ORIGINS', model['origins'])]:
        lines.append(label + ' = {')
        lines.extend('    ' + repr(k) + ': ' + repr(v) + ',' for k, v in sorted(values.items()))
        lines.extend(['}', ''])
    return '\n'.join(lines)


def render_contract(root: Path = ROOT) -> str:
    """Share widths, argument roles and original declaration locations.

    This projection declares neither new authority nor runtime compatibility.
    A Host still validates the actual compiled module and owns all callbacks.
    """
    model = declarations(root)
    functions = {}
    for direction in ('imports', 'exports'):
        entries = []
        for name, (_, result) in model[direction].items():
            symbol = 'actql_host.' + name if direction == 'imports' else name
            units = dict(model['units'][symbol])
            source, local = model['origins'][symbol]
            entries.append({'name': name,
                'parameters': [{'name': parameter, 'type': kind, 'unit': units[parameter]}
                               for parameter, kind in model['parameters'][symbol]],
                'result': result, 'source': {'path': source, 'symbol': local}})
        functions[direction] = entries
    return json.dumps({'abi_version': model['version'], 'import_module': 'actql_host',
                       **functions}, ensure_ascii=False, indent=2) + '\n'


def render_rust(root: Path = ROOT) -> str:
    """Derive typed Wasmtime calls and imports without a second ABI list."""
    model = declarations(root)
    lines = ['// Generated by scripts/generate-local-wasm-abi.py; do not edit.',
             '#![allow(dead_code)]',
             'use wasmtime::{AsContextMut, Caller, Instance, Linker, TypedFunc};',
             'use super::abi::{Scalar, Signature, StoreState};',
             'pub(crate) const ABI_VERSION: i32 = ' + str(model['version']) + ';']
    for direction in ('imports', 'exports'):
        lines.append('pub(crate) const ' + direction.upper() + ': &[Signature] = &[')
        for name, (parameters, result) in model[direction].items():
            args = ', '.join('Scalar::' + value.upper() for value in parameters.split())
            lines.append('    Signature { name: ' + json.dumps(name) + ', parameters: &[' +
                         args + '], result: Scalar::' + result.upper() + ' },')
        lines.append('];')
    lines.append("pub(crate) trait Imports: Send + Sized + 'static {")
    for name, (_, result) in model['imports'].items():
        args = model['parameters']['actql_host.' + name]
        parameters = ', '.join(n + ': ' + t for n, t in args)
        values = ', '.join(n for n, _ in args)
        lines.extend(['    fn ' + name + "(caller: Caller<'_, StoreState<Self>>, " +
                      parameters + ') -> wasmtime::Result<' + result + '> {',
                      '        let _ = (caller, ' + values + ');',
                      '        anyhow::bail!("Unavailable physical Host import: ' + name + '")',
                      '    }'])
    lines.extend(['}', 'pub(crate) fn link_imports<H: Imports>(linker: &mut Linker<StoreState<H>>) -> wasmtime::Result<()> {'])
    for name in model['imports']:
        args = model['parameters']['actql_host.' + name]
        parameters = ', '.join(n + ': ' + t for n, t in args)
        values = ', '.join(n for n, _ in args)
        lines.extend(['    linker.func_wrap("actql_host", ' + json.dumps(name) +
                      ", |caller: Caller<'_, StoreState<H>>, " + parameters + '| {',
                      '        if !caller.data().admitted {',
                      '            anyhow::bail!("Physical Host import before Core admission");',
                      '        }', '        H::' + name + '(caller, ' + values + ')', '    })?;'])
    lines.extend(['    Ok(())', '}', 'pub(crate) struct CoreExports {'])
    for name, (parameters, result) in model['exports'].items():
        rust_tuple = '(' + ''.join(value + ', ' for value in parameters.split()) + ')'
        lines.append('    pub(crate) ' + name.removeprefix('actql_') + ': TypedFunc<' + rust_tuple + ', ' + result + '>,')
    lines.extend(['}', 'impl CoreExports {',
                  '    pub(crate) fn load<T>(instance: Instance, mut store: impl AsContextMut<Data = T>) -> wasmtime::Result<Self> {',
                  '        Ok(Self {'])
    for name in model['exports']:
        lines.append('            ' + name.removeprefix('actql_') + ': instance.get_typed_func(&mut store, ' + json.dumps(name) + ')?,')
    lines.extend(['        })', '    }', '}', ''])
    return '\n'.join(lines)


def render_compiler_header(root: Path = ROOT) -> str:
    """Project the same scalar declarations for the private image compiler.

    This is neither a module parser nor another signature authority. Keep the
    Python projection byte-identical; read the same language-neutral model.
    The actual C-API module imports/exports remain independently inspected.
    """
    model = declarations(root)
    lines = ['/* Generated by scripts/generate-local-wasm-abi.py; do not edit. */',
             '#ifndef ACTQL_COMPILER_CORE_ABI_H', '#define ACTQL_COMPILER_CORE_ABI_H',
             '#include <stddef.h>',
             'typedef struct { const char *name; const char *parameters; const char *result; } actql_compiler_signature;',
             '#define ACTQL_COMPILER_CORE_ABI ' + str(model['version'])]
    for label, values in [('imports', model['imports']), ('exports', model['exports'])]:
        lines.append('static const actql_compiler_signature actql_compiler_' + label + '[] = {')
        for name, (parameters, result) in sorted(values.items()):
            lines.append('    {' + ', '.join(json.dumps(value) for value in (name, parameters, result)) + '},')
        lines.append('};')
        lines.append('#define ACTQL_COMPILER_' + label.upper() + '_COUNT ' + str(len(values)))
    lines.extend(['#endif', ''])
    return '\n'.join(lines)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    parser.add_argument('--rust', action='store_true',
                        help='also select the existing frozen Rust projection')
    args = parser.parse_args()
    rendered = render()
    outputs = [
        (OUTPUT, rendered, 'Local Wasm ABI binding is stale'),
        (COMPILER_OUTPUT, render_compiler_header(), 'Local image compiler ABI binding is stale'),
        (CONTRACT_OUTPUT, render_contract(), 'Common Core Wasm ABI contract is stale'),
    ]
    if args.rust:
        outputs.append((RUST_OUTPUT, render_rust(), 'Rust Core Wasm ABI binding is stale'))
    if args.check:
        for path, body, issue in outputs:
            if not path.is_file() or path.read_text() != body:
                raise SystemExit(issue)
    else:
        for path, body, _ in outputs:
            path.write_text(body)
    print('Local Wasm ABI binding SHA256 ' + hashlib.sha256(rendered.encode()).hexdigest())
