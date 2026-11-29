import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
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
type NativeToolchain = {moonc: string; archives: Record<NativeTarget, ArchivedInput>};
type CoreToolchain = {moonc: string; core: ArchivedInput};
type NativeSourceReport = {
  platform: NativeTarget; sources: Record<string, string>; archive: ArchivedInput; profileDigest: string;
};

const profile: CoreProfile = JSON.parse(readFileSync(new URL('./core-profile.json', import.meta.url), 'utf8'));
export const nativeProfile: NativeProfile = JSON.parse(readFileSync(new URL('./native-profile.json', import.meta.url), 'utf8'));
export function checkNativeRuntime(home: string, toolchain: NativeToolchain,
  read: ReadBytes = readFileSync,
): NativeSourceReport {
  assert.equal(toolchain.moonc, nativeProfile.compiler);
  assert.deepEqual(toolchain.archives, nativeProfile.archives, 'Unreviewed native runtime archive');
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
export function checkCore(core: string, toolchain: CoreToolchain, read: ReadBytes = readFileSync): CoreProfile {
  assert.equal(toolchain.moonc, profile.compiler);
  assert.deepEqual(toolchain.core, profile.coreArchive, 'Unreviewed core archive');
  for (const [path, digest] of Object.entries(profile.sources)) {
    const bytes = read(join(core, path));
    assert.equal(createHash('sha256').update(bytes).digest('hex'), digest,
      'Installed core differs from verified archive: ' + path);
  }
  return profile;
}
