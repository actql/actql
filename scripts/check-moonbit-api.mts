import { execFileSync } from 'node:child_process';
import type { SpawnSyncReturns } from 'node:child_process';
import { existsSync, readFileSync, realpathSync } from 'node:fs';
import { isAbsolute, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';
import { assertMoonJsArrayBoundaries, worktreeMoonJsArrayBoundaries } from './moon-js-array-boundaries.mjs';

const divergence = /^#\n# Package ([^ ]+) (?:has diverging interfaces across backends:|has requested interfaces different from canonical backend)[\s\S]*?^# ------\n?/gm;

// Opaque type binders have no public representation. Their spelling is alpha
// equivalent (including a phantom wildcard), while arity and every other API
// token remain significant. Constrained/structured declarations are untouched.
export function normalizeOpaqueTypeBinders(text: string) {
  return text.replace(/^type ([A-Za-z_][A-Za-z_0-9]*)\[([A-Za-z_][A-Za-z_0-9]*(?:, [A-Za-z_][A-Za-z_0-9]*)*)\]$/gm,
    (_line, name: string, binders: string) => {
      const parts = binders.split(', ');
      if (!parts.every(part => part === '_' || /^[A-Z][A-Za-z_0-9]*$/.test(part))) return _line;
      return `type ${name}[${parts.map((_, index) => `T${index}`).join(', ')}]`;
    });
}

const backends = ['js', 'wasm', 'native'] as const;
type Backend = typeof backends[number];

function workspaceModuleManifests(root: string) {
  const modules = [root];
  const workspace = join(root, 'moon.work');
  if (existsSync(workspace)) {
    const members = /^members\s*=\s*\[([^\]]*)\]/m.exec(readFileSync(workspace, 'utf8'))?.[1] ?? '';
    for (const entry of members.matchAll(/^\s*"([^"]+)"\s*,?\s*$/gm)) {
      const member = resolve(root, entry[1]);
      if (member !== root) modules.push(member);
    }
  }
  return modules.flatMap(directory => {
    const file = join(directory, 'moon.mod');
    if (!existsSync(file)) return [];
    const content = readFileSync(file, 'utf8');
    const name = /^name\s*=\s*"([^"]+)"/m.exec(content)?.[1];
    const source = /^source\s*=\s*"([^"]+)"/m.exec(content)?.[1] ?? 'src';
    return name ? [{name, source: join(directory, source), content}] : [];
  }).sort((left, right) => right.name.length - left.name.length);
}

function declaredTargets(manifest: string) {
  const value = /^[ \t]*supported_targets[ \t]*=[ \t]*"([^"]+)"[ \t]*(?:\/\/[^\r\n]*)?$/m.exec(manifest)?.[1];
  if (value === undefined) return undefined;
  const targets = value.replace(/^\+/, '').split('+');
  return targets.every(target => backends.includes(target as Backend)) ? targets as Backend[] : backends;
}

function withoutEquivalentInterfaces(root: string, report: string) {
  const modules = workspaceModuleManifests(root);
  return report.replace(divergence, (block, packageName: string) => {
    const buildRoot = realpathSync(join(root, '_build'));
    const module = modules.find(({name}) => packageName === name || packageName.startsWith(name + '/'));
    if (!module) return block;
    const manifestPath = join(module.source, packageName.slice(module.name.length), 'moon.pkg');
    if (!existsSync(manifestPath)) return block;
    const manifest = readFileSync(manifestPath, 'utf8');
    const expected = declaredTargets(manifest) ?? declaredTargets(module.content) ?? backends;
    const projections = new Map<Backend, string>();
    let projectionSuffix: string[] = [];
    for (const line of block.matchAll(/^(?:---|\+\+\+) (\S+) (Js|Wasm|Native) \((.+)\)$/gm)) {
      if (line[1] !== packageName) return block;
      const target = line[2].toLowerCase() as Backend;
      if (line[3] === 'no generated interface') {
        if (expected.includes(target)) return block;
        continue;
      }
      const path = resolve(root, line[3]);
      if (!expected.includes(target) || !existsSync(path)) return block;
      const fromBuild = relative(buildRoot, realpathSync(path));
      if (isAbsolute(fromBuild) || fromBuild.startsWith('..')) return block;
      const [reportedTarget, ...suffix] = fromBuild.split(sep);
      if (reportedTarget !== target || suffix.length === 0) return block;
      if (projectionSuffix.length && projectionSuffix.join(sep) !== suffix.join(sep)) return block;
      projectionSuffix = suffix;
      const projection = normalizeOpaqueTypeBinders(readFileSync(path, 'utf8'));
      if (projections.has(target) && projections.get(target) !== projection) return block;
      projections.set(target, projection);
    }
    if (projectionSuffix.length === 0) return block;
    for (const target of expected) {
      if (projections.has(target)) continue;
      // The diff omits backends whose interface matches the canonical one.
      const path = join(buildRoot, target, ...projectionSuffix);
      if (!existsSync(path)) return block;
      projections.set(target, normalizeOpaqueTypeBinders(readFileSync(path, 'utf8')));
    }
    // The compiler may choose a canonical target the package does not
    // support. Compare the actual projections for every supported backend.
    return new Set(projections.values()).size === 1 ? '' : block;
  });
}

export function checkInterfaces(root: string) {
  const report = execFileSync('moon', ['info', '--target', 'js,wasm,native'], {
    cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
  });
  const relevantReport = withoutEquivalentInterfaces(root, report);
  // Moon can report interface divergence with exit code zero.
  // The live-tool regression test must accompany toolchain upgrades.
  if (/^# Package .* (?:has diverging interfaces across backends:|has requested interfaces different from canonical backend)/m.test(relevantReport)) {
    throw new Error(
      `Common-core interfaces differ across targets.\n${relevantReport}`,
    );
  }
  const paths = ['src/**/pkg.generated.mbti', 'src/pkg.generated.mbti'];
  try {
    execFileSync('git', ['diff', '--exit-code', '--', ...paths], {
      cwd: root, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
    });
  } catch (error) {
    const failure = error as Partial<Pick<SpawnSyncReturns<string | Buffer>, 'stdout' | 'stderr'>>;
    const stdout = failure.stdout?.toString?.() ?? '';
    const stderr = failure.stderr?.toString?.() ?? '';
    throw new Error(
      `Generated public interfaces differ from tracked files.\n${stdout}${stderr}`,
    );
  }
  const untracked = execFileSync('git', ['ls-files', '--others', '--exclude-standard', '--', ...paths], {
    cwd: root, encoding: 'utf8',
  }).trim();
  if (untracked) throw new Error(`Untracked public interfaces:\n${untracked}`);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const root = process.cwd();
  checkInterfaces(root);
  const layoutTypes = assertMoonJsArrayBoundaries(worktreeMoonJsArrayBoundaries(root));
  console.log('Public interfaces match the tracked files and the JavaScript boundary contract.');
  if (layoutTypes) console.log(`Named types with Array/ArrayView layouts for review: ${layoutTypes}`);
}
