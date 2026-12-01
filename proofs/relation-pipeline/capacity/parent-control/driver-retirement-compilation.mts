// Local diagnostic compilation only. Retain the referenced helper declarations
// verbatim; this projection neither deletes repository tests nor authorizes reuse.
import assert from 'node:assert/strict';
import {hash} from '../../inventory.mjs';

import type {ConstructionSourceReader} from './provider-construction-source-review.mjs';

type Range = {begin: number; end: number};
type Token = Range & {value: string};
type DigestRange = Range & {digest: string};
type NamedDigestRange = DigestRange & {name: string};
type DeclarationHead = {index: number; begin: number; end?: number; name?: string};
type Declaration = Range & {text: string; name: string; names: Set<string>; identifiers: Set<string>};
type Input = {
  offsetUnit?: string; sourceDigest?: string; originalDigest?: string; observedDigest?: string; projectedDigest: string;
  compilerTarget?: string; selectedTarget?: string; preservedOriginalBytes?: boolean;
  omittedTests: DigestRange[]; keptDeclarations: NamedDigestRange[]; omittedDeclarations: NamedDigestRange[];
};
type SourceInventory = {sources?: Readonly<Record<string, string>>};
type Import = {path: string; alias: string};
type ImportLists = {kept: Import[]; omitted: Import[]};
type Compilation = {scope: string; inputs: Record<string, Input>; imports: ImportLists; omittedTests: number;
  repositoryTestsRemoved: false; reuseAuthorized: false};
export const retirementJsOnlyFixtures: readonly string[]=Object.freeze([
  'src/query_integration/strategy_cleanup_current_js_wbtest.mbt',
  'src/query_integration/row_stream_current_js_wbtest.mbt',
]);
const originalTargetClause=`  targets: {
    "strategy_cleanup_current_js_wbtest.mbt": [ "js" ],
    "row_stream_current_js_wbtest.mbt": [ "js" ],
  },`;
export function retirementPackageTargets(pkg: string): string {
  // Preserve both existing compiler-owned JS selections and native link block.
  // This diagnostic adds only its one Native fixture to the same target map;
  // it does not interpret target expressions or admit foreign declarations.
  assert.equal(pkg.split(originalTargetClause).length,2,'Changed reviewed query fixture targets');
  return pkg.replace(originalTargetClause,originalTargetClause.replace('  },',
    '    "driver_retirement_native_wbtest.mbt": [ "native" ],\n  },'));
}

function tokens(source: string): Token[] {
  const result: Token[] = [];
  let i = 0;
  const comment = () => {
    if (source.startsWith('//', i)) {
      const end = source.indexOf('\n', i); i = end < 0 ? source.length : end; return true;
    }
    if (!source.startsWith('/*', i)) return false;
    i += 2; let depth = 1;
    while (i < source.length && depth) {
      if (source.startsWith('/*', i)) { depth++; i += 2; }
      else if (source.startsWith('*/', i)) { depth--; i += 2; }
      else i++;
    }
    assert.equal(depth, 0, 'Unterminated compilation-input comment'); return true;
  };
  const rawLine = () => {
    assert(!source.startsWith('$|', i), 'Unsupported interpolated raw line');
    if (!source.startsWith('#|', i)) return false;
    assert.match(source.slice(source.lastIndexOf('\n', i - 1) + 1, i), /^\s*$/, 'Ambiguous raw line');
    const end = source.indexOf('\n', i); i = end < 0 ? source.length : end; return true;
  };
  const quoted = (quote: string) => {
    assert.equal(source[i++], quote);
    while (i < source.length) {
      if (source[i] === quote) { i++; return; }
      assert(source[i] !== '\n' && source[i] !== '\r', 'Unterminated compilation-input literal');
      if (source[i++] === '\\') {
        assert(i < source.length, 'Unterminated compilation-input escape');
        if (quote === '"' && source[i] === '{') interpolation();
        else i++;
      }
    }
    assert.fail('Unterminated compilation-input literal');
  };
  const interpolation = () => {
    assert.equal(source[i++], '{'); let depth = 1;
    while (i < source.length && depth) {
      if (comment() || rawLine()) continue;
      if (source[i] === '"' || source[i] === "'") { quoted(source[i]); continue; }
      if (source[i] === '{') depth++;
      else if (source[i] === '}') depth--;
      i++;
    }
    assert.equal(depth, 0, 'Unterminated compilation-input interpolation');
  };
  while (i < source.length) {
    if (/\s/.test(source[i]) || comment() || rawLine()) { if (/\s/.test(source[i] ?? '')) i++; continue; }
    const begin = i;
    if (source[i] === '"' || source[i] === "'") {
      quoted(source[i]); result.push({value: 'literal', begin, end: i}); continue;
    }
    if (/[A-Za-z_]/.test(source[i])) {
      while (i < source.length && /[A-Za-z0-9_]/.test(source[i])) i++;
    } else i++;
    result.push({value: source.slice(begin, i), begin, end: i});
  }
  return result;
}

export function omitUnselectedTests(source: string): {text: string; omitted: DigestRange[]; originalDigest: string; projectedDigest: string} {
  const ts = tokens(source), omitted = [];
  let depth = 0;
  for (let i = 0; i < ts.length; i++) {
    const t = ts[i];
    assert(!(depth === 0 && t.value === '#' && ts[i+1]?.value === '['), 'Unsupported declaration attribute');
    if (t.value === 'test' && depth === 0) {
      assert.match(source.slice(source.lastIndexOf('\n', t.begin - 1) + 1, t.begin), /^\s*$/, 'Ambiguous test declaration');
      let open = i + 1;
      if (ts[open]?.value === 'literal') open++;
      assert.equal(ts[open]?.value, '{', 'Unsupported test declaration');
      let d = 1, close = open + 1;
      for (; close < ts.length && d; close++) {
        if (ts[close].value === '{') d++;
        else if (ts[close].value === '}') d--;
      }
      assert.equal(d, 0, 'Unterminated test declaration');
      const end = ts[close - 1].end;
      // A compiler-selected test's attribute belongs to that same omitted
      // test, not to the next retained helper. Accept only the closed literal
      // target form immediately adjacent to this test; declaration attributes,
      // expressions and foreign helpers remain unsupported below.
      let begin=t.begin;
      const attribute=ts.slice(Math.max(0,i-7),i);
      if(attribute.map(token=>token.value).join(' ')==='# cfg ( target = literal )' &&
        /^#cfg\(\s*target\s*=\s*"(?:js|wasm|native)"\s*\)\s*$/u.test(source.slice(attribute[0].begin,t.begin))) {
        begin=attribute[0].begin;
      }
      omitted.push({begin, end, digest: hash(source.slice(begin, end))});
      i = close - 1;
    } else {
      if (t.value === '{') depth++;
      else if (t.value === '}') depth--;
      assert(depth >= 0, 'Unbalanced compilation input');
    }
  }
  assert.equal(depth, 0, 'Unbalanced compilation input');
  // Preserve offsets, newlines and every byte outside an omitted test range.
  let text = '', end = 0;
  for (const range of omitted) {
    text += source.slice(end, range.begin) + source.slice(range.begin, range.end).replace(/[^\r\n]/g, ' ');
    end = range.end;
  }
  text += source.slice(end);
  return {text, omitted, originalDigest: hash(source), projectedDigest: hash(text)};
}

function declarations(source: string): Declaration[] {
  const ts = tokens(source), starts: DeclarationHead[] = [];
  let depth = 0, parens = 0, brackets = 0;
  for (let i=0;i<ts.length;i++) {
    const t=ts[i], prefix=source.slice(source.lastIndexOf('\n',t.begin-1)+1,t.begin);
    if (depth===0 && parens===0 && brackets===0 && /^\s*$/.test(prefix)) {
      const keyword=t.value==='priv'?ts[i+1]?.value:t.value;
      if (keyword==='let') {
        // The admitted fixture form has no initializer evaluation, calls or
        // interpolation: only immutable, explicitly typed raw or quoted String literals.
        // Raw lines are omitted by the brace lexer, so their complete range
        // must be recorded explicitly rather than ending at the '=' token.
        const raw=/^(?:priv[ \t]+)?let[ \t]+([A-Za-z_]\w*)[ \t]*:[ \t]*String[ \t]*=[ \t]*\r?\n(?:[ \t]*#\|[^\r\n]*(?:\r?\n|$))+/.exec(source.slice(t.begin));
        const quoted=/^(?:priv[ \t]+)?let[ \t]+([A-Za-z_]\w*)[ \t]*:[ \t]*String[ \t]*=[ \t]*("(?:[^"\\\r\n]|\\[^\r\n])*")[ \t]*(?:\r?\n|$)/.exec(source.slice(t.begin));
        if (quoted) {
          // JSON-style escapes are a conservative literal subset: MoonBit
          // interpolation (\\{...}) and executable suffixes are not admitted.
          assert.doesNotThrow(() => JSON.parse(quoted[2]), 'Unsupported helper quoted String escape');
        }
        const literal=raw??quoted;
        assert(literal,'Unsupported helper constant initializer');
        const end=t.begin+literal[0].length;
        starts.push({index:i,begin:t.begin,end,name:literal[1]});
        while(ts[i+1] && ts[i+1].begin<end) i++;
        continue;
      }
      assert(['fn','struct','enum','suberror'].includes(keyword), 'Unsupported helper declaration '+t.value);
      starts.push({index:i,begin:t.begin});
    }
    if(t.value==='{')depth++; else if(t.value==='}')depth--;
    if(t.value==='(')parens++; else if(t.value===')')parens--;
    if(t.value==='[')brackets++; else if(t.value===']')brackets--;
    assert(depth>=0&&parens>=0&&brackets>=0,'Unbalanced helper declaration');
  }
  assert.equal(depth+parens+brackets,0);
  return starts.map((s,i)=>{
    const last=ts[(starts[i+1]?.index ?? ts.length)-1];
    const end=s.end??last.end;
    const text=source.slice(s.begin,end);
    const name=s.name??/^(?:priv\s+)?(?:fn(?:\[[^\]]+\])?|struct|enum|suberror)\s+([A-Za-z_]\w*)/.exec(text)?.[1];
    assert(name,'Unsupported helper header');
    // Count every textual identifier, including literals/comments. This can
    // over-include declarations but cannot hide a reference in interpolation.
    const names=new Set([name]);
    // Constructor spellings such as Complete/Stopped are shared by unrelated
    // imported enums. Retain a fixture enum by its named type, not by confusing
    // those spellings with a reference to this type. Actual compilation must
    // still resolve every selected constructor under the retained signatures.
    return {begin:s.begin,end,text,name,names,identifiers:new Set(text.match(/[A-Za-z_]\w*/g)??[])};
  });
}

export function helperCompilation(sources: Readonly<Record<string, string>>, selected: string): {
  overlay: Record<string, string>; inputs: Record<string, Input>; referencedText: string;
} {
  const units=Object.entries(sources).map(([path,source])=>({path,source,...omitUnselectedTests(source)}));
  const all=units.flatMap(u=>declarations(u.text).map(d=>({...d,path:u.path})));
  const byName=new Map<string, Declaration & {path: string}>();
  for(const d of all)for(const name of d.names) {
    assert(!byName.has(name),'Ambiguous helper identity '+name); byName.set(name,d);
  }
  const wanted=new Set<Declaration>(),pending=[...selected.matchAll(/[A-Za-z_]\w*/g)].map(m=>m[0]);
  for(let i=0;i<pending.length;i++) {
    const d=byName.get(pending[i]); if(!d||wanted.has(d))continue;
    wanted.add(d); pending.push(...d.identifiers);
  }
  assert([...wanted].some(d=>d.name==='run_current_host_graph_relation_path'),'Missing selected Host helper');
  const overlay: Record<string, string>={}, inputs: Record<string, Input>={};
  for(const unit of units) {
    const kept=all.filter(d=>d.path===unit.path&&wanted.has(d));
    const omitted=all.filter(d=>d.path===unit.path&&!wanted.has(d));
    let text=unit.text;
    for(const d of omitted) text=text.slice(0,d.begin)+text.slice(d.begin,d.end).replace(/[^\r\n]/g,' ')+text.slice(d.end);
    for(const d of kept) assert.equal(text.slice(d.begin,d.end),d.text,'Selected helper changed');
    overlay[unit.path]=text;
    inputs[unit.path]={offsetUnit:'utf16-code-unit',observedDigest:hash(unit.source),projectedDigest:hash(text),
      omittedTests:unit.omitted,
      keptDeclarations:kept.map(d=>({name:d.name,begin:d.begin,end:d.end,digest:hash(d.text)})),
      omittedDeclarations:omitted.map(d=>({name:d.name,begin:d.begin,end:d.end,digest:hash(d.text)}))};
  }
  return {overlay,inputs,referencedText:[selected,...[...wanted].map(d=>d.text)].join('\n')};
}

export function helperImports(pkg: string, referencedText: string): {text: string} & ImportLists {
  const aliasNames=new Set([...referencedText.matchAll(/@([A-Za-z_]\w*)/g)].map(m=>m[1]));
  const blocks=[...pkg.matchAll(/import \{([\s\S]*?)\} for "wbtest"/g)];
  assert.equal(blocks.length,1,'Changed whitebox import layout');
  const kept: (Import & {line: string})[]=[],omitted: (Import & {line: string})[]=[];
  const lines=blocks[0][1].split('\n').filter(l=>l.trim());
  for(const line of lines) {
    const m=/^\s*"([^"]+)"(?:\s+@([A-Za-z_]\w*))?,\s*$/.exec(line);
    assert(m,'Unsupported whitebox import');
    const alias=m[2]??m[1].split('/').at(-1)!;
    (aliasNames.has(alias)?kept:omitted).push({path:m[1],alias,line});
  }
  return {text:pkg.replace(blocks[0][0],'import {\n'+kept.map(i=>i.line).join('\n')+'\n} for "wbtest"'),
    kept:kept.map(({path,alias})=>({path,alias})),omitted:omitted.map(({path,alias})=>({path,alias}))};
}

export function retirementCompilation(read: ConstructionSourceReader, source: SourceInventory,
  overlay: Record<string, string>): Compilation {
  assert(source.sources, 'Compilation requires the original directory inventory');
  const paths = Object.keys(source.sources).filter(p => /^src\/query_integration\/[^/]+_wbtest\.mbt$/.test(p)).sort();
  assert(paths.length > 0, 'Missing existing Host whitebox input inventory');
  const pkg='src/query_integration/moon.pkg';
  assert.equal(overlay[pkg],retirementPackageTargets(read(pkg).toString()),
    'Changed Native projection target or link metadata');
  const observedSources: Record<string, string> = {}, compilerExcludedInputs: Record<string, Input> = {};
  for (const path of paths) {
    const original = read(path).toString();
    assert.equal(hash(original), source.sources[path], 'Changed compilation source '+path);
    if (retirementJsOnlyFixtures.includes(path)) {
      // Keep the complete original file, including its foreign declarations.
      // The original compiler target excludes it from this Native build; the
      // helper projection must neither parse it as Native nor erase its bytes.
      assert.equal(overlay[path]??original,original,'Changed compiler-excluded JS fixture');
      compilerExcludedInputs[path]={originalDigest:hash(original),projectedDigest:hash(original),
        compilerTarget:'js',selectedTarget:'native',preservedOriginalBytes:true,
        omittedTests:[],keptDeclarations:[],omittedDeclarations:[]};
      overlay[path]=original;
      continue;
    }
    observedSources[path] = overlay[path] ?? original;
  }
  const fixture='src/query_integration/driver_retirement_native_wbtest.mbt';
  const {overlay:projected,inputs,referencedText}=helperCompilation(observedSources,overlay[fixture]);
  Object.assign(inputs,compilerExcludedInputs);
  const imports=helperImports(overlay[pkg],referencedText);
  Object.assign(overlay,projected);overlay[pkg]=imports.text;
  for(const path of paths)inputs[path].sourceDigest=source.sources[path];
  return {scope: 'one selected Native Host fixture; named-declaration closure, compiler resolves constructor bindings',
    inputs,imports:{kept:imports.kept,omitted:imports.omitted},
    omittedTests: Object.values(inputs).reduce((n, input) => n + input.omittedTests.length, 0),
    repositoryTestsRemoved: false, reuseAuthorized: false};
}
