// Audited pinned runtime inventory, including implicit prelude/builtin edges.
// Package membership alone never licenses arbitrary FFI: emitted JS is separately
// checked and the physical seed is adapted through an exact declaration pin.
import {readFileSync, readdirSync, writeFileSync, mkdirSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {createHash, type BinaryLike} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import {inspectCore, tokens} from './portable-core.mjs';

const groups: readonly [reason: string, names: readonly string[]][] = [
  ['In-memory collection/value operations; no environment authority granted.',
    ['array','buffer','hashmap','hashset','immut/sorted_map','lazy','list','option','ref','set','sorted_set','tuple']],
  ['Exact/in-memory arithmetic or representation conversion; generated target intrinsics are audited.',
    ['bigint','char','double','float','int','int16','int64','uint','uint16','uint64','v128','internal/strconv']],
  ['In-memory parsing/encoding; test-only imports are not production edges.',
    ['encoding/base64','encoding/utf8','json','string','string/internal/regex_engine','string/internal/regex_engine/ast',
      'string/internal/regex_engine/symbol_map','string/internal/regex_parser',
      'internal/regex_engine/automata','internal/regex_engine/shared_types','internal/regex_engine/shared_types/rechar_set']],
  ['Implicit compiler/runtime dependency. Printing is not permitted in product Core; generated JS must contain no console/I/O. Physical hash entropy requires the explicit Host-seed adapter.',
    ['prelude','builtin','abort','debug','error','test']],
];
export const auditedPackages = Object.fromEntries(groups.flatMap(([reason,names]) => names.map(name => [name,reason])));
const hash = (value: BinaryLike) => createHash('sha256').update(value).digest('hex');

const rc1Prelude = {
  version: '1.0.0-rc1+3c0520448',
  core: 'a3f7d82f1195e28ad9aad7b9b8b4cbca490cbf8146b306a376ea3beba4173751',
  sources: '783b718123b5d5e0515bcd51be9f45c6be36806706407c3ba7f6f9711cd6cc8d',
  dependencies: new Set([
    'async', 'async/aqueue', 'async/cond_var', 'async/external_loop_integration',
    'async/internal/c_buffer', 'async/internal/cancellable_queue', 'async/internal/coroutine',
    'async/internal/env_util', 'async/internal/errno_util', 'async/internal/event_loop',
    'async/internal/fd_util', 'async/io', 'async/os_error', 'async/runtime_internal',
    'async/semaphore', 'async/stdio', 'async/types', 'bytes', 'bytes/internal/regex_engine',
    'bytes/internal/regex_engine/ast', 'bytes/internal/regex_engine/shared_types',
    'bytes/internal/regex_engine/shared_types/byte_set', 'bytes/internal/regex_engine/symbol_map',
    'bytes/internal/regex_parser', 'cmp', 'deque', 'env', 'internal/os_string', 'lexbuf', 'simd',
    'string/internal/regex_engine/shared_types', 'string/internal/regex_engine/shared_types/rechar_set',
  ]),
};

// Only used after the entire manifest has matched its audited source digest.
// Tokenization avoids reading commented imports and quoted descriptions as edges.
export function auditedImports(source: string) {
  const ts = tokens(source), result = [];
  for (let i = 0; i < ts.length; i++) {
    if (ts[i].kind !== 'word' || ts[i].value !== 'import') continue;
    if (ts[++i]?.value !== '{') throw new Error('UnauditedStdlibImport');
    const paths = [];
    while (ts[++i] && ts[i].value !== '}') {
      if (ts[i].kind === 'string') paths.push(ts[i].value);
    }
    if (!ts[i]) throw new Error('UnauditedStdlibImport');
    if (ts[i+1]?.value === 'for') {
      if (!['test','wbtest'].includes(ts[i+2]?.value)) throw new Error('UnauditedStdlibScope');
      i += 2;
    } else result.push(...paths);
  }
  return result;
}

type StdlibPackage = {digest: string; reason: string; dependencies: string[]; files: number};
type StdlibInventory = {version: string; core: string; packages: Record<string, StdlibPackage>};

export function inspectStdlib(
  root: string, home: string | undefined, recorded: StdlibInventory | undefined, record = false,
) {
  if (!home) throw new Error('PinnedMoonHomeRequired');
  const pin: {version: string; core: {sha256: string}} = JSON.parse(readFileSync(join(root,'toolchain.json'),'utf8'));
  if (recorded && (recorded.version !== pin.version || recorded.core !== pin.core.sha256)) {
    throw new Error('UnauditedStdlibVersion');
  }
  const pinnedRc1 = pin.version === rc1Prelude.version && pin.core.sha256 === rc1Prelude.core;
  const external = Object.keys(inspectCore(root).external).map(path => path.slice('moonbitlang/core/'.length));
  const pending = ['prelude','builtin',...external], entries: Record<string, StdlibPackage> = {};
  while (pending.length) {
    const name = pending.pop()!;
    if (Object.hasOwn(entries,name)) continue;
    let reason = Object.hasOwn(auditedPackages,name) ? auditedPackages[name] : undefined;
    if (reason === undefined && pinnedRc1 && rc1Prelude.dependencies.has(name)) {
      reason = 'Transitive dependency of the pinned official RC1 Core sources. Core imports and generated artifacts have separate checks.';
    }
    if (reason === undefined) throw new Error(`UnreviewedStdlibPackage: ${name}`);
    const directory = join(home,'lib/core',name);
    const files = readdirSync(directory,{withFileTypes:true})
      .filter(entry => entry.isFile() && !/_(?:wb)?test\.mbt$/.test(entry.name) &&
        entry.name !== 'pkg.generated.mbti' && !/\.md$/.test(entry.name))
      .map(entry => entry.name).sort();
    const digests = files.map(file => [file,hash(readFileSync(join(directory,file)))]);
    const digest = hash(JSON.stringify(digests));
    if (!record && recorded?.packages[name]?.digest !== digest) {
      throw new Error(`UnauditedStdlibSource: ${name}`);
    }
    const dependencies = auditedImports(readFileSync(join(directory,'moon.pkg'),'utf8'));
    for (const path of dependencies) {
      if (!path.startsWith('moonbitlang/core/')) throw new Error(`UnreviewedStdlibExternal: ${path}`);
      const dependency = path.slice('moonbitlang/core/'.length);
      if (dependency === 'env' && (!pinnedRc1 || name !== 'async/internal/event_loop')) {
        throw new Error('UnreviewedStdlibPackage: env');
      }
      pending.push(dependency);
    }
    entries[name] = {digest, reason, dependencies, files:files.length};
  }
  const names = Object.keys(entries).sort();
  // The package digests include the original manifests and their exact import
  // edges. Recording with the RC1 pin uses the same closed-source check.
  if (pinnedRc1 && hash(JSON.stringify(names.map(name => [name, entries[name].digest]))) !== rc1Prelude.sources) {
    throw new Error('UnauditedStdlibSource: RC1 official closure');
  }
  return {version:pin.version,core:pin.core.sha256,packages:Object.fromEntries(names.map(name => [name, entries[name]]))};
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = fileURLToPath(new URL('../',import.meta.url));
  const path = join(root,'scripts/fixtures/portable-stdlib.json');
  const record = process.argv.includes('--record-reviewed-sources');
  const recorded: StdlibInventory | undefined = record ? undefined : JSON.parse(readFileSync(path,'utf8'));
  const result = inspectStdlib(root,process.env.MOON_HOME,recorded,record);
  if (record) {
    mkdirSync(join(root,'scripts/fixtures'),{recursive:true});
    writeFileSync(path,JSON.stringify(result,null,2)+'\n');
  }
  else if (JSON.stringify(recorded) !== JSON.stringify(result)) throw new Error('StdlibInventoryMismatch');
  console.log(JSON.stringify({version:result.version,packages:Object.keys(result.packages).length,
    note:'Pinned runtime inventory; generated-runtime portability checks remain mandatory.'}));
}
