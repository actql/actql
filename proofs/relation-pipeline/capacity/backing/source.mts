import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
type ArchivedInput = {url: string; sha256: string};
type CoreProfile = {
  version: string; compiler: string; coreArchive: ArchivedInput; sources: Record<string, string>;
  capacityMeaning: Record<string, string>; clearMeaning: Record<string, string>; excluded: string[];
};
type NativeTarget = 'darwin-arm64' | 'linux-x64';
type NativeProfile = {
  version: string; compiler: string; archives: Record<NativeTarget, ArchivedInput>;
  sources: Record<string, string>; supported: NativeTarget[]; units: string;
  derived: Record<string, number>; excluded: string[];
  declaredFieldLayouts: Record<string, {kinds: string[]; offsets: number[]; payloadBytes: number}>;
  platformBinaries: Record<NativeTarget, Record<string, string>>;
  arrayElements: Record<string, {kind: number; bytes: number}>;
};
type ReadBytes = (path: string) => Buffer;
type Toolchain = {version: string; moon: string; moonc: string; core: ArchivedInput;
  archives: Record<NativeTarget, ArchivedInput>};
type NativeSourceReport = {
  platform: NativeTarget; sources: Record<string, string>; archive: ArchivedInput; profileDigest: string;
};

export const toolchain: Toolchain = JSON.parse(readFileSync(new URL('../../../../toolchain.json', import.meta.url), 'utf8'));
const coreReview: Omit<CoreProfile, 'compiler' | 'coreArchive'> =
  JSON.parse(readFileSync(new URL('./core-profile.json', import.meta.url), 'utf8'));
export const coreProfile: CoreProfile = { ...coreReview, compiler: toolchain.moonc, coreArchive: toolchain.core };
const nativeReview: Omit<NativeProfile, 'compiler' | 'archives'> =
  JSON.parse(readFileSync(new URL('./native-profile.json', import.meta.url), 'utf8'));
export const nativeProfile: NativeProfile = { ...nativeReview, compiler: toolchain.moonc, archives: toolchain.archives };

export function checkCompiler(home: string): string {
  const compiler = spawnSync(join(home, 'bin/moonc'), ['-v'], { encoding: 'utf8' });
  assert.equal(compiler.status, 0);
  const version = compiler.stdout.trim();
  assert.equal(version, toolchain.moonc);
  return version;
}

export function checkNativeRuntime(home: string, read: ReadBytes = readFileSync): NativeSourceReport {
  const platform = process.platform + '-' + process.arch;
  assert(platform === 'darwin-arm64' || platform === 'linux-x64', 'Unreviewed native ABI target');
  const sources = { ...nativeProfile.sources, ...nativeProfile.platformBinaries[platform] };
  for (const [path, digest] of Object.entries(sources)) {
    assert.equal(createHash('sha256').update(read(join(home, path))).digest('hex'), digest,
      'Installed native runtime differs from verified archive: ' + path);
  }
  return { platform, sources, archive: toolchain.archives[platform],
    profileDigest: createHash('sha256').update(JSON.stringify(nativeProfile)).digest('hex') };
}
export function checkCore(core: string, read: ReadBytes = readFileSync): CoreProfile {
  for (const [path, digest] of Object.entries(coreProfile.sources)) {
    const bytes = read(join(core, path));
    assert.equal(createHash('sha256').update(bytes).digest('hex'), digest,
      'Installed core differs from verified archive: ' + path);
  }
  return coreProfile;
}
