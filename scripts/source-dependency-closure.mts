// Test-only production dependency selection. The existing manifest reader
// validates import syntax/scopes; target/options policy remains with its owners.
import assert from 'node:assert/strict';
import {packageImports, tokens} from './portable-core.mjs';

export function scopedPackageImports(source: string, target?: 'js' | 'native') {
  const ts = tokens(source), imports: ReturnType<typeof packageImports> = [];
  let depth = 0;
  for (let i = 0; i < ts.length; i++) {
    const token = ts[i];
    if (depth === 0 && token.kind === 'word' && token.value === 'import') {
      const start = i;
      const cfg = ts.slice(Math.max(0, start - 7), start);
      // Skip only a compiler-recognized literal target on this import block.
      // Keep unrecognized attributes in the conservative dependency closure.
      const selectedTarget = cfg.length === 7 &&
        cfg.slice(0, 5).map(token => token.value).join(' ') === '# cfg ( target =' &&
        cfg[5].kind === 'string' && cfg[6].value === ')' ? cfg[5].value : undefined;
      assert.equal(ts[++i]?.value, '{', 'Malformed import block');
      while (i < ts.length && ts[i].value !== '}') i++;
      assert(i < ts.length, 'Unclosed import block');
      if (ts[i + 1]?.kind === 'word' && ts[i + 1].value === 'for') i += 2;
      const block = ts.slice(start, i + 1).map(t =>
        t.kind === 'string' ? JSON.stringify(t.value) : t.value).join(' ');
      const entries = packageImports(block);
      if (target === undefined || selectedTarget === undefined || selectedTarget === target) {
        imports.push(...entries);
      }
    } else if (token.kind === 'symbol') {
      if (['{', '(', '['].includes(token.value)) depth++;
      else if (['}', ')', ']'].includes(token.value)) depth--;
    }
  }
  return imports;
}

export function productionPackageImports(source: string, target?: 'js' | 'native') {
  return scopedPackageImports(source, target).filter(entry =>
    entry.scope === 'production' && entry.path.startsWith('actql/actql/'))
    .map(entry => entry.path.slice('actql/actql/'.length));
}

export function productionDependencyClosure(name: string, readManifest: (name: string) => string,
  target?: 'js' | 'native') {
  const seen = new Set<string>(), pending = productionPackageImports(readManifest(name), target);
  while (pending.length) {
    const dependency = pending.pop()!;
    if (seen.has(dependency)) continue;
    seen.add(dependency);
    pending.push(...productionPackageImports(readManifest(dependency), target));
  }
  return [...seen];
}
