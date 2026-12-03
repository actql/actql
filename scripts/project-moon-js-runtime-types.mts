// Project the known JavaScript representations from the joined MoonBit ABI.
import assert from 'node:assert/strict';
import type {worktreeMoonJsArrayBoundaries} from './moon-js-array-boundaries.mjs';

type Boundaries = ReturnType<typeof worktreeMoonJsArrayBoundaries>;
type Export = Boundaries['joinedExports'][number];
type Field = Boundaries['visibleLayouts'][number];
type Context = {packageName: string; importAliases: Export['importAliases']};
type Representation = {path: string; reason: string; moonType: string};
type TypeProjection = {name: string; declaration: string; unverified: Representation[]};

const brackets = new Map([['(', ')'], ['[', ']'], ['{', '}']]);
const primitives = new Map([
  ['Bool', 'boolean'], ['Int', 'number'], ['Int32', 'number'], ['Double', 'number'],
  ['String', 'string'], ['Int64', 'bigint'], ['Unit', 'void'],
]);

function split(tokens: readonly string[], separator: string) {
  const groups: string[][] = [[]];
  const closers: string[] = [];
  for (const token of tokens) {
    if (!closers.length && token === separator) {
      groups.push([]);
      continue;
    }
    const closing = brackets.get(token);
    if (closing) closers.push(closing);
    else if (token === closers.at(-1)) closers.pop();
    groups.at(-1)!.push(token);
  }
  return groups;
}

function groupEnd(tokens: readonly string[]) {
  const closers: string[] = [];
  for (const [index, token] of tokens.entries()) {
    const closing = brackets.get(token);
    if (closing) closers.push(closing);
    else if (token === closers.at(-1)) {
      closers.pop();
      if (!closers.length) return index;
    }
  }
  return -1;
}

const identifiers = (value: string) => value.replace(/[^A-Za-z0-9_$]/gu, '_');
const moduleType = (owner: string) => 'MoonJsModule_' + identifiers(owner);
const recordType = (owner: string) => 'MoonJsRecord_' + identifiers(owner);
const position = (outer: string, inner: string) => outer + '.' + inner;

export function projectMoonJsRuntimeTypes(boundaries: Boundaries, operations: readonly Export[]) {
  const fields = new Map<string, Field[]>();
  for (const field of boundaries.visibleLayouts) {
    if (field.kind !== 'record-field') continue;
    const owner = field.owner.slice(0, field.owner.lastIndexOf('.'));
    const record = fields.get(owner) ?? [];
    record.push(field);
    fields.set(owner, record);
  }
  const contexts = new Map(boundaries.joinedExports.map(entry => [entry.packageName, entry.importAliases]));
  const records = new Map<string, {members: string[]; unverified: Representation[]}>();
  const modules = new Map<string, TypeProjection[]>();

  function project(tokens: readonly string[], context: Context, location: string, unverified: Representation[]): string {
    const unknown = (reason: string) => {
      unverified.push({path: location, reason, moonType: tokens.join(' ')});
      return 'unknown';
    };
    if (!tokens.length) return unknown('Missing type');
    if (tokens[0] === '(') {
      const end = groupEnd(tokens);
      if (end < 0) return unknown('Incomplete grouped type');
      const inside = tokens.slice(1, end);
      const parts = split(inside, ',').filter(item => item.length);
      if (tokens[end + 1] === '-' && tokens[end + 2] === '>') {
        const returnParts = split(tokens.slice(end + 3), 'raise');
        if (returnParts.length !== 1) return unknown('Raising callback layout needs compiled evidence');
        const args = parts.map((part, i) => 'arg' + i + ': ' +
          project(part, context, position(location, 'parameter' + i), unverified));
        return '(' + args.join(', ') + ') => ' +
          project(returnParts[0], context, position(location, 'return'), unverified);
      }
      if (tokens[end + 1] === '?') return unknown('Option layout needs compiled evidence');
      if (end !== tokens.length - 1) return unknown('Unsupported grouped type');
      if (parts.length === 0) return 'void';
      if (parts.length === 1) return project(parts[0], context, location, unverified);
      const items = parts.map((part, i) => '_' + i + ': ' +
        project(part, context, position(location, String(i)), unverified));
      return 'Readonly<{' + items.join('; ') + '}>';
    }
    if (tokens.at(-1) === '?' || tokens[0] === 'Option') return unknown('Option layout needs compiled evidence');
    const bracket = tokens.indexOf('[');
    const head = bracket < 0 ? tokens : tokens.slice(0, bracket);
    const parameters = bracket < 0 ? [] : split(tokens.slice(bracket + 1, -1), ',');
    if (bracket >= 0 && tokens.at(-1) !== ']') return unknown('Unsupported generic type');
    if (head.length === 1) {
      const form = head[0];
      if (parameters.length === 0 && primitives.has(form)) return primitives.get(form)!;
      if (form === 'Array' || form === 'ArrayView' || form === 'FixedArray') {
        if (parameters.length !== 1) return unknown('Invalid array element declaration');
        const inner = project(parameters[0], context, position(location, 'element'), unverified);
        const kind = form === 'FixedArray' ? 'ReadonlyArray' : 'Moon' + form;
        return kind + '<' + inner + '>';
      }
      if (form === 'Result' && parameters.length === 2) {
        unverified.push({path: position(location, 'error'), reason: 'Error payload layout needs compiled evidence',
          moonType: parameters[1].join(' ')});
        return 'MoonJsResult<' + project(parameters[0], context, position(location, 'success'), unverified) + '>';
      }
    }
    const dot = head.lastIndexOf('.');
    const qualifier = head.slice(1, dot).join('');
    const owner = head.length === 1 ? context.packageName :
      head[0] === '@' && dot > 1 ? (context.importAliases[qualifier] ??
        (qualifier.includes('/') ? qualifier : undefined)) : undefined;
    const record = owner && owner + '.' + head.at(-1);
    const members = record ? fields.get(record) : undefined;
    if (!record || !members || members.length < 2 || parameters.length) {
      return unknown('Opaque, specialized, or unverified named type');
    }
    if (!records.has(record)) {
      const output = {members: [] as string[], unverified: [] as Representation[]};
      records.set(record, output);
      const packageName = record.slice(0, record.lastIndexOf('.'));
      const memberContext = {packageName, importAliases: contexts.get(packageName) ?? {}};
      for (const item of members) {
        const name = item.owner.slice(record.length + 1);
        const type = project(item.type.split(' '), memberContext, name, output.unverified);
        output.members.push('  readonly ' + JSON.stringify(name) + ': ' + type + ';');
      }
    }
    return recordType(record);
  }

  for (const operation of operations) {
    const {packageName, importAliases} = operation;
    const context = {packageName, importAliases};
    const unverified: Representation[] = [];
    const args = operation.argumentTypeTokens.map((tokens, index) => {
      const path = 'arg' + index;
      if (split(tokens, ':').length !== 1 || split(tokens, '~').length !== 1 ||
          split(tokens, '=').length !== 1) {
        unverified.push({path, reason: 'Labelled argument layout needs compiled evidence', moonType: tokens.join(' ')});
        return path + ': unknown';
      }
      return path + ': ' + project(tokens, context, path, unverified);
    });
    const success = project(operation.successTypeTokens, context, 'result', unverified);
    if (operation.raiseTypeTokens) {
      unverified.push({path: 'raise', reason: 'Raised payload layout needs compiled evidence',
        moonType: operation.raiseTypeTokens.join(' ')});
    }
    const declaration = '  ' + JSON.stringify(operation.jsExport) + '(' + args.join(', ') + '): ' +
      (operation.raiseTypeTokens ? 'MoonJsResult<' + success + '>' : success) + ';';
    const list = modules.get(packageName) ?? [];
    assert(!list.some(entry => entry.name === operation.jsExport), packageName + '::' + operation.jsExport);
    list.push({name: operation.jsExport, declaration, unverified});
    modules.set(packageName, list);
  }
  const declarations = [
    '// Generated from joined MoonBit declarations for distributed JS bindings.',
    'declare const moonArray: unique symbol;',
    'declare const moonArrayView: unique symbol;',
    'type MoonArray<T> = Readonly<{[moonArray]: T}>;',
    'type MoonArrayView<T> = Readonly<{[moonArrayView]: T}>;',
    'type MoonJsResult<T> = Readonly<{$tag: 1; _0: T}> | Readonly<{$tag: 0; _0: unknown}>;',
    '',
  ];
  const usedNames = new Set<string>();
  for (const [owner, record] of [...records].sort()) {
    const name = recordType(owner);
    assert(!usedNames.has(name), name);
    usedNames.add(name);
    declarations.push('export interface ' + name + ' {', ...record.members.sort(), '}', '');
  }
  for (const [owner, exports] of [...modules].sort()) {
    const name = moduleType(owner);
    assert(!usedNames.has(name), name);
    usedNames.add(name);
    declarations.push('export interface ' + name + ' {', ...exports.map(item => item.declaration).sort(), '}', '');
  }
  return {declarations: declarations.join('\n'), modules, records};
}
