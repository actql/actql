// Locate actual JS linker surfaces before traversing generated type shapes.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {basename, dirname, resolve} from 'node:path';
import {repositoryFiles} from './distribution-interface-roots.mjs';
import {moonApiInterface} from './moon-interface-inventory.mjs';
import {readPackageTargetOptions, tokens} from './portable-core.mjs';

type Operation = {line: number; signature: string};
type LayoutKind = 'tuple' | 'record-field' | 'tuple-struct' | 'enum-payload';
type Layout = {kind: LayoutKind; owner: string; witness: string; shape: string; interface: string; arity: number; type: string};
type Member = {label: string; ts: string[]; line: number; layout?: LayoutKind};
type Definition = {params: string[]; parts: Member[]; line: number; forward?: readonly [string, string]};
type MoonPackage = {
  identifier: string; path: string; imports: Map<string, string>;
  importAliases: Readonly<Record<string, string>>;
  defs: Map<string, Definition>; functions: Map<string, Operation>;
};
type ExportIdentity = {path: string; line: number; name: string; fn: string};
type SourceExport = ExportIdentity & {origin: 'attribute' | 'link'};
type Joined = SourceExport & {pkg: MoonPackage; operation: Operation};
type BoundaryOwner = {key: string; interface: string; line: number; kind: 'signature' | 'alias' | LayoutKind};
type BoundaryFlow = {
  owner: BoundaryOwner;
  definitionOwner?: string;
  direction: 'JS to Moon' | 'Moon to JS';
  errorData: boolean;
};
type TypeVariable = {ts: string[]; pkg: MoonPackage; vars: Map<string, TypeVariable>; owner?: BoundaryOwner};
type Finding = BoundaryFlow & {type: string; direct: boolean};
type Manifest = {target?: string; files: Map<string, string[]>; links: ExportIdentity[]};
type Token = ReturnType<typeof tokens>[number];
const word = /^[A-Z][A-Za-z0-9_]*$/u;
const unsafeNames = new Set(['Array', 'ArrayView']);
const openers = new Map([['(', ')'], ['[', ']'], ['{', '}']]);
const closers = new Set(openers.values());
const values = (text: string) => tokens(text).map(t => t.value);
function closeAt(list: readonly string[], start: number) {
  const expected = [openers.get(list[start])];
  assert(expected[0], 'Expected a bracket');
  for (let i = start + 1; i < list.length; i++) {
    const token = list[i];
    if (openers.has(token)) expected.push(openers.get(token));
    if (closers.has(token)) {
      assert.equal(expected.pop(), token, 'Unbalanced interface header');
      if (!expected.length) return i;
    }
  }
  assert.fail('Unclosed MoonBit signature delimiter');
}
function pieces(list: readonly string[], separator = ',') {
  const result: string[][] = [];
  let start = 0;
  for (let i = 0; i < list.length; i++) {
    if (openers.has(list[i])) i = closeAt(list, i);
    else if (list[i] === separator) {
      result.push(list.slice(start, i));
      start = i + 1;
    }
  }
  if (start < list.length) result.push(list.slice(start));
  return result;
}
function topLevelMarker(list: readonly string[], text: string) {
  for (let index = 0; index < list.length; index++) {
    if (list[index] === text) return index;
    if (openers.has(list[index])) index = closeAt(list, index);
  }
  return -1;
}

function typeParams(list: readonly string[], start: number) {
  if (list[start] !== '[') return {names: [], end: start};
  const end = closeAt(list, start);
  return {names: pieces(list.slice(start + 1, end)).map(part => part[0]), end: end + 1};
}


export function projectMoonJsArrayBoundaries(sources: ReadonlyMap<string, string>, exportPaths: readonly string[], collectLayouts = false) {
  const problems = new Set<string>();
  const packages = new Map<string, MoonPackage>();
  const packageByDirectory = new Map<string, MoonPackage>();
  for (const [path, source] of sources) {
    if (!path.endsWith('.mbti')) continue;
    const {operations} = moonApiInterface(source);
    const operationByLine = new Map(operations.map(item => [item.declaration, item]));
    const imports = new Map<string, string>();
    const identifier = /^package "([^"]+)"/mu.exec(source)?.[1];
    if (!identifier) { problems.add(path + ': missing package identifier'); continue; }
    const input = tokens(source);
    if (input[2]?.value === 'import') {
      assert.equal(input[3]?.value, '{');
      let i = 4;
      while (input[i]?.value !== '}') {
        const target = input[i++];
        assert.equal(target?.kind, 'string', path);
        const alias = input[i]?.value === '@' ? (i++, input[i++].value) : basename(target.value);
        if (imports.has(alias) && imports.get(alias) !== target.value) problems.add(path + ': duplicate import ' + alias);
        imports.set(alias, target.value);
        if (input[i]?.value === ',') i++;
      }
    }
    const defs = new Map<string, Definition>(), lines = source.split('\n');
    const functions = new Map<string, Operation>();
    for (const [index, line] of lines.entries()) {
      const functionEntry = operationByLine.get(line);
      if (functionEntry) functions.set(functionEntry.name, {line: index + 1, signature: line});
      const decl = /^(?:(?:pub(?:\([^)]*\))?|priv) )?(struct|enum|suberror|type|typealias|trait) ([A-Z]\w*)\b/u.exec(line);
      if (decl) {
        const [, kind, name] = decl;
        let declaration = line;
        if (line.endsWith('{')) {
          let end = index + 1;
          while (end < lines.length && !lines[end].startsWith('}')) end++;
          assert(end < lines.length, path + ':' + (index + 1) + ' missing closing brace');
          declaration = lines.slice(index, end + 1).join('\n');
        }
        const ts = values(declaration);
        const param = typeParams(ts, ts.indexOf(name) + 1);
        const marker = ts[param.end];
        const parts: Member[] = [];
        if (kind === 'type' && marker === '=' || kind === 'typealias') {
          parts.push({label: 'alias', ts: ts.slice(param.end + Number(marker === '=')), line: index + 1});
        } else if (kind === 'struct' && marker === '(') {
          parts.push({label: 'tuple fields', ts: ts.slice(param.end + 1, closeAt(ts, param.end)), line: index + 1, layout: 'tuple-struct'});
        } else if (marker === '{' && ['struct','enum','suberror'].includes(kind)) {
          for (const [offset, member] of declaration.split('\n').slice(1, -1).entries()) {
            const ts = values(member);
            if (!ts.length) continue;
            const separator = ts.indexOf(':');
            if (kind === 'struct' && separator >= 0) parts.push({label: ts[separator - 1], ts: ts.slice(separator + 1), line: index + offset + 2, layout: 'record-field'});
            if (kind !== 'struct' && ts[1] === '(') parts.push({label: ts[0], ts: ts.slice(2, closeAt(ts, 1)), line: index + offset + 2, layout: 'enum-payload'});
          }
        } else if (kind === 'suberror' && marker && marker !== 'derive') {
          parts.push({label: 'payload', ts: ts.slice(param.end), line: index + 1, layout: 'enum-payload'});
        }
        defs.set(name, {params: param.names, parts, line: index + 1});
      }
      const using = /^pub(?:\([^)]*\))? using @([a-zA-Z0-9_]+) \{(.*)\}$/u.exec(line);
      if (using) for (const part of pieces(values(using[2]))) {
        if (part[0] === 'type') defs.set(part.at(-1)!, {params: [], parts: [], forward: [using[1], part[1]], line: index + 1});
      }
    }
    const pkg = {identifier, path, imports, importAliases: Object.freeze(Object.fromEntries(imports)), defs, functions};
    packages.set(identifier, pkg);
    packageByDirectory.set(dirname(path), pkg);
  }



  function allowsJs(expression: string) {
    return expression === 'js' || expression === 'all' || expression === 'release' ||
      expression === 'debug' || expression.includes('+js') ||
      (expression.startsWith('-') && !expression.includes('-js'));
  }
  function configurationEntries(ts: readonly string[]) {
    return new Map(pieces(ts).map(part => [part[0], part.slice(2)]));
  }
  const manifests = new Map<string, Manifest>();
  for (const [path, text] of sources) {
    if (!/(?:^moon\.mod$|\/moon\.pkg(?:\.json)?$)/u.test(path)) continue;
    const all = tokens(text);
    const ts = all.map(token => token.value);
    const opts: Manifest = {target: undefined, files: new Map(), links: []};
    for (let i = 0; i < ts.length; i++) {
      if (ts[i] === 'supported_targets') opts.target = ts[i + 2];
      if (ts[i] !== 'options' || ts[i + 1] !== '(') continue;
      const end = closeAt(ts, i + 1);
      const options = configurationEntries(ts.slice(i + 2, end));
      if (options.has('targets')) {
        const at = all.findIndex((token, index) => index > i + 1 && index < end && token.value === 'targets');
        const last = closeAt(ts, at + 2);
        const segment = [{value: '(', kind: 'symbol'}, ...all.slice(at, last + 1), {value: ')', kind: 'symbol'}];
        let next = 0;
        const read = {
          take(kind: Token['kind'], value?: string) { const t = segment[next++]; assert(t?.kind === kind && (value === undefined || t.value === value)); return t.value; },
          peek(value: string) { return segment[next]?.value === value; },
        };
        for (const [name, targets] of readPackageTargetOptions(read)) opts.files.set(name, targets);
      }
      if (options.has('link')) {
        const link = options.get('link')!;
        const js = configurationEntries(link.slice(1, -1)).get('js');
        if (js) {
          const jsOptions = configurationEntries(js.slice(1, -1));
          const explicit = jsOptions.get('exports');
          if (explicit) for (const piece of pieces(explicit.slice(1, -1))) {
            if (piece.length !== 1 || !/^[\w:]+$/u.test(piece[0])) problems.add(path + ': unrecognized JS link export');
            else {
              const [fn, exportName = fn] = piece[0].split(':');
              opts.links.push({fn, name: exportName, path, line: text.split('\n').findIndex(line => /\bexports\b/u.test(line)) + 1});
            }
          }
          for (const field of jsOptions.keys()) if (/export/iu.test(field) && field !== 'exports') problems.add(path + ': unresolved JS linker setting ' + field);
        }
      }
      const flags = options.get('link-flags') ?? [];
      if (flags.some(flag => /(?:^|-)exports?(?:$|=)/u.test(flag))) problems.add(path + ': unresolved JS explicit linker flag');
      i = end;
    }
    manifests.set(dirname(path), opts);
  }
  function isJsSource(path: string) {
    const manifest = manifests.get(dirname(path));
    if (!manifest) { problems.add(path + ': missing Moon package settings'); return false; }
    const targets = manifest.files.get(basename(path));
    return (!manifest.target || allowsJs(manifest.target)) && (!targets || targets.some(allowsJs));
  }
  function cfgAllowsJs(ts: readonly string[]) {
    let cursor = 0;
    function expression(): boolean {
      const name = ts[cursor++];
      if (name === 'target') {
        assert.equal(ts[cursor++], '=');
        return ts[cursor++] === 'js';
      }
      assert(['and', 'or', 'not'].includes(name));
      assert.equal(ts[cursor++], '(');
      const result: boolean[] = [];
      do { result.push(expression()); } while (ts[cursor] === ',' && ++cursor);
      assert.equal(ts[cursor++], ')');
      if (name === 'not') { assert.equal(result.length, 1); return !result[0]; }
      return name === 'or' ? result.some(Boolean) : result.every(Boolean);
    }
    const yes = expression();
    assert.equal(cursor, ts.length);
    return yes;
  }

  const exports: Joined[] = [];
  function projectExport({path, line, name, fn, origin}: SourceExport) {
    const pkg = packageByDirectory.get(dirname(path));
    const operation = pkg?.functions.get(fn);
    if (!pkg || !operation) {
      problems.add(path + ':' + line + ': missing generated signature for ' + name + '=' + fn);
      return;
    }
    exports.push({path, line, name, fn, pkg, operation, origin});
  }
  for (const path of exportPaths) {
    if (!isJsSource(path)) continue;
    const source = sources.get(path)!;
    const input = tokens(source, true, true), ts = input.map(t => t.value);
    const breaks = [0];
    for (let at = source.indexOf('\n'); at >= 0; at = source.indexOf('\n', at+1)) breaks.push(at+1);
    const lineAt = (offset: number) => {
      let left = 0, right = breaks.length;
      while (left + 1 < right) {
        const mid = (left+right)>>1;
        if (breaks[mid] <= offset) left = mid;
        else right = mid;
      }
      return left+1;
    };
    for (let i = 0; i < input.length; i++) {
      if (input[i].kind !== 'symbol' || ts[i] !== '#') continue;
      const attributes = [];
      while (input[i]?.kind === 'symbol' && ts[i] === '#') {
        const entry = {name: ts[i + 1], line: lineAt(input[i].begin!), args: [] as Token[]};
        i += 2;
        if (ts[i] === '(') {
          const end = closeAt(ts, i);
          entry.args = input.slice(i + 1, end);
          i = end + 1;
        }
        attributes.push(entry);
      }
      const first = attributes.find(attribute => ['export_name','export'].includes(attribute.name));
      if (!first) { i--; continue; }
      const name = first.args.length === 1 && first.args[0].kind === 'string' && first.args[0].value;
      if (!name) { problems.add(path + ':' + first.line + ': unrecognized export attribute'); continue; }
      try {
        if (!attributes.filter(x => x.name === 'cfg').every(x => cfgAllowsJs(x.args.map(t => t.value)))) continue;
      } catch {
        problems.add(path + ':' + first.line + ': unresolved export condition');
        continue;
      }
      let j = i;
      if (ts[j] === 'pub') {
        j++;
        if (ts[j] === '(') j = closeAt(ts, j) + 1;
      }
      if (ts[j] === 'async') j++;
      if (ts[j] !== 'fn') { problems.add(path + ':' + first.line + ': no function for ' + name); continue; }
      const fnStart = typeParams(ts, j + 1).end;
      const opening = ts.indexOf('(', fnStart);
      assert(opening >= fnStart);
      const fn = ts.slice(fnStart, opening).join('');
      projectExport({path, line: first.line, name, fn, origin: 'attribute'});
    }
  }
  for (const manifest of manifests.values()) for (const exported of manifest.links) {
    projectExport({...exported, origin: 'link'});
  }
  exports.sort((a, b) => a.path.localeCompare(b.path) || a.line - b.line || a.name.localeCompare(b.name));
  const findings = new Map<Joined, Map<string, Finding>>();
  const layouts = new Map<string, Layout>();
  let currentLayout: Joined | undefined;
  function noteLayout(kind: LayoutKind, shape: string, ts: readonly string[], location?: string, owner?: string) {
    if (!currentLayout) return;
    const path = shape.split(' > ');
    const named = path.findLastIndex(part => part.includes('/') && part.split('.').length >= 3);
    const id = owner ?? (named >= 0 ? path.slice(named).join(' > ') :
      currentLayout.pkg.identifier + '::' + currentLayout.fn + ' > ' + shape);
    const key = kind + ':' + id;
    if (layouts.has(key)) return;
    layouts.set(key, {
      kind, owner: id, shape, witness: currentLayout.path + ':' + currentLayout.line + '#' + currentLayout.name,
      interface: location ?? (currentLayout.pkg.path + ':' + currentLayout.operation.line),
      arity: kind === 'record-field' ? 1 : pieces(ts).length,
      type: ts.join(' '),
    });
  }
  function argKey(ts: readonly string[], pkg: MoonPackage, vars: Map<string, TypeVariable>): string {
    return pkg.identifier + ':' + ts.map(token => {
      const resolved = vars.get(token);
      return resolved ? argKey(resolved.ts, resolved.pkg, resolved.vars) : token;
    }).join(' ');
  }

  function scanShape(
    ts: readonly string[], pkg: MoonPackage, here: string,
    valuesByVariable: Map<string, TypeVariable>, active: Set<string>,
    found: Map<string, Finding>, seen: Set<string>, flow: BoundaryFlow, direct = true,
  ) {
    for (let i = 0; i < ts.length; i++) {
      if (ts[i] === '(') {
        const end = closeAt(ts, i);
        const callback = ts[end + 1] === '-' && ts[end + 2] === '>';
        if (currentLayout && !callback && pieces(ts.slice(i + 1, end)).length > 1) {
          noteLayout('tuple', here, ts.slice(i + 1, end));
        }
        const parameterFlow: BoundaryFlow = callback ? {
          ...flow, direction: flow.direction === 'JS to Moon' ? 'Moon to JS' : 'JS to Moon',
        } : flow;
        for (const [index, part] of pieces(ts.slice(i + 1, end)).entries()) {
          const key = callback ? 'callback.param' : 'tuple';
          scanShape(part, pkg, here + ' > ' + key + '[' + (index + 1) + ']', valuesByVariable,
            active, found, seen, parameterFlow, direct);
        }
        if (callback) {
          const result = ts.slice(end + 3);
          const raises = topLevelMarker(result, 'raise');
          scanShape(raises < 0 ? result : result.slice(0, raises), pkg,
            here + ' > callback.result', valuesByVariable, active, found, seen, flow, direct);
          if (raises >= 0) scanShape(result.slice(raises + 1), pkg,
            here + ' > callback.raise', valuesByVariable, active, found, seen, {...flow, errorData: true}, direct);
          return;
        }
        i = end;
        continue;
      }
      let name = ts[i], owner: MoonPackage | undefined = pkg, qualifier: string | undefined;
      if (name === '@') {
        let dot = i + 2;
        while (ts[dot] === '/') dot += 2;
        if (ts[dot] !== '.') continue;
        qualifier = ts.slice(i + 1, dot).join('');
        name = ts[dot + 1];
        owner = packages.get(qualifier.includes('/') ? qualifier : (pkg.imports.get(qualifier) ?? ''));
        i = dot + 1;
      }
      if (!word.test(name ?? '') || ts[i+1] === ':') continue;
      const hasArgs = ts[i+1] === '[';
      const end = hasArgs ? closeAt(ts, i+1) : i;
      const args = hasArgs ? pieces(ts.slice(i+2, end)) : [];
      i = end;
      const child = (key: string) => here + ' > ' + key;
      const variable = !qualifier ? valuesByVariable.get(name) : undefined;
      const targetPackage = qualifier?.includes('/') ? qualifier : qualifier ? pkg.imports.get(qualifier) : undefined;
      const builtin = !qualifier ? !pkg.defs.has(name) && !variable :
        targetPackage === 'moonbitlang/core/array' || targetPackage === 'moonbitlang/core/builtin';
      if (builtin && unsafeNames.has(name)) found.set(child(name), {...flow, type: name, direct});
      if (variable) {
        scanShape(variable.ts, variable.pkg, child(name), variable.vars, active, found, seen,
          variable.owner ? {...flow, owner: variable.owner} : flow, direct);
        continue;
      }
      const resultType = name === 'Result' && (!qualifier ? !pkg.defs.has(name) :
        targetPackage === 'moonbitlang/core/result' || targetPackage === 'moonbitlang/core/builtin');
      for (const [index, arg] of args.entries()) {
        const argumentFlow = resultType && index === 1 && !flow.errorData ? {...flow, errorData: true} : flow;
        scanShape(arg, pkg, child(name + '[' + index + ']'), valuesByVariable, active, found, seen, argumentFlow, direct);
      }
      let def = owner?.defs.get(name);
      const forwarded = new Set();
      while (owner && def?.forward) {
        const link = owner.identifier + '.' + name;
        if (forwarded.has(link)) { problems.add(pkg.path + ': cyclic re-export ' + name); break; }
        forwarded.add(link);
        owner = packages.get(owner.imports.get(def.forward[0]) ?? '');
        const alias = def.forward[1];
        def = owner?.defs.get(alias);
        if (!def) problems.add(pkg.path + ': unresolved re-export ' + name);
        name = alias;
      }
      if (owner && def) {
        const key = owner.identifier + '.' + name;
        // Walk a recursive owner once per ABI route. A callback can reverse
        // direction, but recursive generic substitutions must remain bounded.
        const directAlias = direct && def.parts.some(part => part.layout === undefined);
        const route = key + '/' + flow.direction + '/' + flow.errorData + '/' + directAlias;
        if (active.has(route)) continue;
        const instance = route + '[' + args.map(arg => argKey(arg, pkg, valuesByVariable)).join(',') + ']';
        if (seen.has(instance)) continue;
        seen.add(instance);
        const stack = new Set(active).add(route);
        const frame = new Map(def.params.map((param, a) => [param, {
          ts: args[a] ?? [], pkg, vars: valuesByVariable, owner: flow.owner,
        }]));
        for (const part of def.parts) {
          const field = key + '.' + part.label;
          if (part.layout) noteLayout(part.layout, child(field), part.ts, owner.path + ':' + part.line, field);
          const memberFlow = part.layout ? {
            ...flow, definitionOwner: key,
            owner: {key: field, interface: owner.path, line: part.line, kind: part.layout},
          } : flow;
          scanShape(part.ts, owner, child(field), frame, stack, found, seen, memberFlow, directAlias);
        }
        continue;
      }
      if (qualifier && !owner && (targetPackage ?? '').startsWith('actql/')) {
        problems.add(pkg.path + ': missing package ' + qualifier + ' for ' + name);
      }
      if (qualifier && owner && !owner.defs.has(name)) {
        problems.add(pkg.path + ': missing generated ' + owner.identifier + '.' + name);
      }

    }
  }

  const joinedExports = [];
  for (const entry of exports) {
    currentLayout = collectLayouts ? entry : undefined;
    const {operation, pkg} = entry;
    const ts = values(operation.signature);
    const typeParam = typeParams(ts, ts.indexOf('fn')+1);
    const start = ts.indexOf('(',typeParam.end), end = closeAt(ts,start);
    const params = new Map<string, TypeVariable>(typeParam.names.map(name => [name,{ts: [], pkg, vars: new Map()}]));
    const here = new Map<string, Finding>();
    const arguments_: readonly (readonly string[])[] = pieces(ts.slice(start+1,end));
    const signatureOwner: BoundaryOwner = {
      key: pkg.identifier + '::' + entry.fn, interface: pkg.path, line: operation.line, kind: 'signature',
    };
    for (const [index, arg] of arguments_.entries()) {
      scanShape(arg, pkg, 'arg[' + (index + 1) + ']', params, new Set(), here, new Set(), {
        owner: signatureOwner, direction: 'JS to Moon', errorData: false,
      });
    }
    const result = ts.slice(end+1);
    const raise = topLevelMarker(result, 'raise');
    const success = raise < 0 ? result : result.slice(0, raise);
    const raised = raise >= 0 ? result.slice(raise + 1) : undefined;
    joinedExports.push({
      jsExport: entry.name,
      source: entry.path,
      sourceLine: entry.line,
      packageName: pkg.identifier,
      moonFunction: entry.fn,
      interface: pkg.path,
      interfaceLine: operation.line,
      signature: operation.signature,
      origin: entry.origin,
      importAliases: pkg.importAliases,
      argumentTypeTokens: arguments_,
      successTypeTokens: success[0] === '-' && success[1] === '>' ? success.slice(2) : ['Unit'],
      ...(raised && {raiseTypeTokens: raised}),
    });
    scanShape(success, pkg, 'result', params, new Set(), here, new Set(), {
      owner: signatureOwner, direction: 'Moon to JS', errorData: false,
    });
    if (raised) scanShape(raised, pkg, 'raise', params, new Set(), here, new Set(), {
      owner: signatureOwner, direction: 'Moon to JS', errorData: true,
    });
    if (here.size) findings.set(entry, here);
  }


  return {
    exports: exports.length,
    joinedExports,
    visibleLayouts: [...layouts.values()],
    findings: [...findings].flatMap(([entry, matches]) =>
      [...matches].map(([shape, finding]) => ({
        ...finding, source: entry.path + ':' + entry.line, jsExport: entry.name,
        moonFunction: entry.pkg.identifier + '::' + entry.fn,
        interface: entry.pkg.path + ':' + entry.operation.line, shape,
      }))),
    unresolved: [...problems].filter(issue => !issue.startsWith('scripts/fixtures/')),
    unresolvedExternalFixtures: [...problems].filter(issue => issue.startsWith('scripts/fixtures/')),
  };

}

export function worktreeMoonJsArrayBoundaries(root: string, files: readonly string[] = repositoryFiles(root), collectLayouts = false) {
  const sources = new Map<string, string>();
  const paths: string[] = [];
  for (const path of files) {
    if (!path.startsWith('src/') && !path.startsWith('scripts/fixtures/') && path !== 'moon.mod') continue;
    if (!/(?:^|\/)moon\.(?:mod|pkg)(?:\.json)?$|\.mbti?$/.test(path)) continue;
    const text = readFileSync(resolve(root, path), 'utf8');
    if (path.endsWith('.mbt')) {
      if (!/#export\b|#export_name\b/.test(text)) continue;
      paths.push(path);
    }
    sources.set(path, text);
  }
  return projectMoonJsArrayBoundaries(sources, paths, collectLayouts);
}

export function assertMoonJsArrayBoundaries(result: ReturnType<typeof worktreeMoonJsArrayBoundaries>) {
  assert.deepEqual(result.unresolved, [], 'Unresolved MoonBit JavaScript boundary');
  const array = result.findings.find(finding => finding.direct && finding.type === 'Array');
  const arrayView = result.findings.find(finding => finding.direct && finding.type === 'ArrayView');
  assert(!array && !arrayView, 'MoonBit JavaScript signature contains mutable Array/ArrayView: ' +
    JSON.stringify({array, arrayView}));
  assert.deepEqual(result.unresolvedExternalFixtures, [], 'Missing generated MoonBit JavaScript fixture interfaces');
  return new Set(result.findings.flatMap(({direct, definitionOwner}) =>
    !direct && definitionOwner ? [definitionOwner] : [])).size;
}
