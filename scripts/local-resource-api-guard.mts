import path from 'node:path';
import type {AccountingSources} from './local-resource-accounting-sources.mjs';

type CodeToken = {kind: 'code'; value: string};
type LiteralToken = {kind: 'literal'; value?: string};
type Token = CodeToken | LiteralToken;

const sorterPackage = 'actql/actql/bounded_tuple_sort';

// A small lexical guard for these APIs, not a MoonBit type checker. Literal
// text is opaque; interpolation expressions remain code. Retain punctuation
// so whitespace cannot hide references. This regression check does not prove
// language semantics or replace compilation and bounded execution tests.
function tokens(source: string): Token[] {
  const result: Token[] = [];
  const identifier = /[A-Za-z_][A-Za-z_0-9]*/y;
  let index = 0;
  const literal = () => result.push({kind: 'literal'});
  const interpolation = () => {
    result.push({kind: 'code', value: '{'});
    index += 2;
    scan(true);
    literal();
  };
  const scan = (untilBrace = false) => {
    let depth = 0;
    while (index < source.length) {
      const start = index;
      const pair = source.slice(index, index + 2);
      if (/\s/u.test(source[index])) {
        index++;
      } else if (pair === '//' || pair === '#|') {
        const end = source.indexOf('\n', index);
        index = end < 0 ? source.length : end;
      } else if (pair === '$|') {
        literal();
        index += 2;
        while (index < source.length && source[index] !== '\n') {
          if (source.slice(index, index + 2) === '\\{') interpolation();
          else index += source[index] === '\\' ? 2 : 1;
        }
      } else if (pair === '/*') {
        let nesting = 1;
        index += 2;
        while (index < source.length && nesting > 0) {
          const next = source.slice(index, index + 2);
          if (next === '/*') nesting++;
          if (next === '*/') nesting--;
          index += next === '/*' || next === '*/' ? 2 : 1;
        }
      } else if (source[index] === '"' || source[index] === "'") {
        const quote = source[index++];
        const token: LiteralToken = {kind: 'literal'};
        result.push(token);
        while (index < source.length) {
          if (source[index] === quote) { index++; break; }
          if (quote === '"' && source.slice(index, index + 2) === '\\{') interpolation();
          else index += source[index] === '\\' ? 2 : 1;
        }
        if (quote === '"') {
          try { token.value = JSON.parse(source.slice(start, index)); } catch { /* Not an import string. */ }
        }
      } else {
        identifier.lastIndex = index;
        const word = identifier.exec(source);
        const value = word ? word[0] : source[index];
        result.push({kind: 'code', value});
        index += value.length;
        if (value === '{') depth++;
        if (value === '}') {
          if (untilBrace && depth === 0) return;
          depth--;
        }
      }
    }
  };
  scan();
  return result;
}

// Reuse lexical work only for the exact immutable captured text value. A weak
// key follows that snapshot's lifetime; mutable/accessor inputs are always read
// afresh. Validation, alias Sets and error collections still run on every call.
const capturedTokens = new WeakMap<object, readonly Token[]>();
function capturedSourceTokens(source: string, snapshot: unknown): readonly Token[] {
  if (!snapshot || typeof snapshot !== 'object') return tokens(source);
  const field = Object.getOwnPropertyDescriptor(snapshot, 'text');
  if (!field || typeof field.value !== 'string' || field.value !== source ||
      !Object.isFrozen(snapshot)) return tokens(source);
  let items = capturedTokens.get(snapshot);
  if (items === undefined) {
    items = tokens(source);
    capturedTokens.set(snapshot, items);
  }
  return items;
}

function is(token: Token | undefined, value: string) {
  return token?.kind === 'code' && token.value === value;
}

function closingBrace(items: readonly Token[], start: number) {
  let depth = 1;
  let end = start + 1;
  for (; end < items.length && depth > 0; end++) {
    if (is(items[end], '{')) depth++;
    if (is(items[end], '}')) depth--;
  }
  return end;
}

export function boundedSorterAliases(packageSource: string, snapshot?: unknown) {
  const aliases = new Set<string | undefined>();
  const items = capturedSourceTokens(packageSource, snapshot);
  for (let index = 0; index < items.length; index++) {
    if (!is(items[index], 'import') || !is(items[index + 1], '{')) continue;
    const end = closingBrace(items, index + 1);
    const testKind = items[end + 1]?.value;
    const testOnly = is(items[end], 'for') && (testKind === 'test' || testKind === 'wbtest');
    if (!testOnly) {
      for (let entry = index + 2; entry < end - 1; entry++) {
        if (items[entry].kind !== 'literal' || items[entry].value !== sorterPackage) continue;
        aliases.add(is(items[entry + 1], '@')
          ? items[entry + 2]?.value : 'bounded_tuple_sort');
      }
    }
    index = end - 1;
  }
  return aliases;
}

export function isProductionMoonSource(file: string) {
  return file.endsWith('.mbt') && !/_(?:wb|bb)?test\.mbt$/u.test(file);
}

function productionTokens(source: string, snapshot: unknown) {
  const items = capturedSourceTokens(source, snapshot);
  const result = [];
  let depth = 0;
  for (let index = 0; index < items.length; index++) {
    if (depth === 0 && is(items[index], 'test')) {
      const body = items[index + 1]?.kind === 'literal' ? index + 2 : index + 1;
      if (is(items[body], '{')) {
        index = closingBrace(items, body) - 1;
        continue;
      }
    }
    if (is(items[index], '{')) depth++;
    if (is(items[index], '}')) depth--;
    result.push(items[index]);
  }
  return result;
}

function hasRequiredWorkspace(source: string, name: string, snapshot: unknown) {
  const items = productionTokens(source, snapshot);
  const start = items.findIndex((item, index) => is(item, 'pub') &&
    is(items[index + 1], 'fn') && is(items[index + 2], name) && is(items[index + 3], '('));
  if (start < 0) return false;
  let depth = 0;
  let parameter: Token[] = [];
  for (let index = start + 4; index < items.length; index++) {
    const item = items[index];
    if (depth === 0 && (is(item, ',') || is(item, ')'))) {
      if (is(parameter[0], 'external_workspace_slots')) {
        return parameter.length === 4 && is(parameter[1], '~') &&
          is(parameter[2], ':') && is(parameter[3], 'Int');
      }
      if (is(item, ')')) return false;
      parameter = [];
      continue;
    }
    if (item.kind === 'code' && ['(', '[', '{'].includes(item.value)) depth++;
    if (item.kind === 'code' && [')', ']', '}'].includes(item.value)) depth--;
    parameter.push(item);
  }
  return false;
}

// Consumes only caller-owned snapshot bytes. Discovery and filesystem reads
// belong to loadResourceAccountingSources, never to this validator helper.
export function localResourceApiIssues({root, sources}: {root: string; sources: AccountingSources}) {
  const issues = [];
  for (const [relative, name] of [
    ['src/managed_record_storage/append_steps.mbt', 'start_append'],
    ['src/managed_record_runtime/output.mbt', 'start_record_append'],
  ]) {
    const source = sources[path.resolve(root, relative)];
    if (!hasRequiredWorkspace(source?.text ?? '', name, source)) {
      issues.push(`${relative}: ${name} must require external_workspace_slots~ : Int without a default`);
    }
  }
  const packages = new Map<string, ReturnType<typeof boundedSorterAliases>>();
  for (const [file, source] of Object.entries(sources)) {
    if (path.basename(file) !== 'moon.pkg' || !source.exists || !source.text) continue;
    const aliases = boundedSorterAliases(source.text, source);
    if (aliases.size) packages.set(path.dirname(file), aliases);
  }
  for (const [file, source] of Object.entries(sources)) {
    const aliases = packages.get(path.dirname(file));
    if (!aliases || !source.exists || !isProductionMoonSource(file)) continue;
    const items = productionTokens(source.text!, source);
    for (let index = 0; index < items.length - 3; index++) {
      if (is(items[index], '@') && aliases.has(items[index + 1]?.value) &&
          is(items[index + 2], '.') && is(items[index + 3], 'prepare')) {
        issues.push(`${path.relative(root, file)}: eager bounded_tuple_sort.prepare reference; bounded consumers must use prepare_deferred`);
        break;
      }
    }
  }
  return issues;
}
