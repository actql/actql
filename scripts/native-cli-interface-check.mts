// Compose the original Native artifact and installed/source interface readers.
// Header/member checks are not execution or a new compiler provenance issuer.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {lstatSync, readFileSync} from 'node:fs';
import {join} from 'node:path';
import {checkInterfaceOwners, checkedOriginalInterface} from './check-interface-owners.mjs';
import {installedInterfaceInventory} from './installed-interface-inventory.mjs';
import {installedInterfaceCorrespondence, assertInstalledDependencyClosure} from './installed-interface-correspondence.mjs';
import {admitInstalledNativeArtifactMaterial, requireNativePackageVersion} from './native-cli-artifact-reader.mjs';
import {nativeCliPackageInputs, nativeCliPlatforms} from './native-cli-package-inputs.mjs';
import {admitInstalledLocalRuntime} from '../packages/native-cli/lib/local-runtime.mjs';

type ArtifactMaterial = Awaited<ReturnType<typeof admitInstalledNativeArtifactMaterial>>;
type StagedOptions = {repository: string; directory: string; source: string;
  checkedSource: Awaited<ReturnType<typeof checkInterfaceOwners>>; artifact?: unknown};
type Correspondence = Parameters<typeof installedInterfaceCorrespondence>[0];
type Artifacts = ReturnType<typeof installedInterfaceInventory>['artifacts'];

function runtimeInterfaces(directory: string, {artifact: original, localRuntime: local}: ArtifactMaterial) {
  const artifacts: Artifacts = [], source = original.sourceSha;
  if (original.localRuntime !== undefined) {
    assert(local);
    // These are the same-call original runtime records, not inline candidate
    // libraries or a replacement admission supplied by this caller.
    const runtimeVerification = {reader: 'packages/native-cli/lib/local-runtime.mjs#admitInstalledLocalRuntime',
      manifest: original.localRuntime,
      qualification: 'Original selected runtime material; not compiled by the MoonBit CLI build or runtime ABI acceptance'};
    for (const library of local.libraries) {
      artifacts.push({sourceSha: source, target: 'native-runtime-library',
        module: library.path, sha256: library.sha256,
        verification: {...runtimeVerification, role: library.role,
          dependencies: library.dependencies, abi: library.abi}});
    }
    for (const license of local.licenses.filter(item => item.path.endsWith('.h'))) {
      // SQLite's original blessing is its public header. This is one exact
      // manifest-selected, hash-verified source original, never a directory
      // exemption for headers, scripts or other authored package members.
      assert.equal(lstatSync(join(directory, license.path)).mode & 0o111, 0,
        'Executable runtime license header');
      artifacts.push({sourceSha: source, target: 'native-runtime-original-header',
        module: license.path, sha256: license.sha256,
        verification: {...runtimeVerification, role: 'original-license-header',
          libraryRoles: local.libraries.filter(library => library.license === license.path)
            .map(library => library.role)}});
    }
  }
  return artifacts;
}

// The joint Node package carries the two verified Local closures without the
// CLI executables. Bind every installed path to its own original descriptor.
export function checkNodeLocalRuntimeInterfaces(directory: string, source: string, version: string, members: string[]) {
  const root = '_build/local-runtime/';
  const expected: string[] = [], result: Artifacts = [];
  for (const platform of Object.keys(nativeCliPlatforms)) {
    const prefix = root + platform + '/', path = join(directory, prefix);
    const artifact: ArtifactMaterial['artifact'] = JSON.parse(readFileSync(join(path, 'artifact.json'), 'utf8'));
    assert.equal(artifact.version, 'actql-native-cli-artifact/0.1');
    assert.equal(artifact.sourceSha, source);
    assert.equal(artifact.platform, platform);
    assert.equal(artifact.compilerBackend, undefined);
    requireNativePackageVersion(artifact, version);
    assert(artifact.localRuntime);
    const localRuntime = admitInstalledLocalRuntime({root: path, metadata: artifact.localRuntime,
      expected: {sourceSha: source, platform, localRuntimeSha256: artifact.localRuntime.sha256}});
    expected.push(prefix + 'artifact.json', prefix + artifact.localRuntime.path);
    for (const member of [...localRuntime.libraries, ...localRuntime.assets, ...localRuntime.licenses]) {
      expected.push(prefix + member.path);
    }
    for (const item of runtimeInterfaces(path, {artifact, localRuntime})) {
      result.push({...item, module: prefix + item.module});
    }
  }
  assert.deepEqual(members.filter(path => path.startsWith(root)).sort(), expected.sort(),
    'Changed Node Local runtime members');
  return result;
}

export async function checkStagedNativeCliInterfaces({repository, directory, source, checkedSource, artifact}: StagedOptions) {
  assert.match(source, /^[a-f0-9]{40}$/u);
  execFileSync('git', ['cat-file', '-e', `${source}^{commit}`], {cwd: repository});
  const checkedHead = execFileSync('git', ['rev-parse', 'HEAD'], {cwd: repository, encoding: 'utf8'}).trim();
  const metadata = JSON.parse(readFileSync(join(directory, 'package.json'), 'utf8')) as {name: unknown};
  // Validate the existing checker instance before reading its candidate list.
  // DATA or a foreign-root report cannot request a replacement qualification.
  checkedOriginalInterface(repository, 'packages/native-cli/bin/actql.mjs', checkedSource);
  const artifacts: Artifacts = [];
  let bindings: Correspondence['bindings'], artifactMaterial: ArtifactMaterial | undefined;
  if (artifact === undefined) {
    assert.equal(metadata.name, 'actql');
    bindings = nativeCliPackageInputs(repository)!.copies;
  } else {
    artifactMaterial = await admitInstalledNativeArtifactMaterial(directory, source);
    const {artifact: original} = artifactMaterial;
    assert.deepEqual(original, artifact, 'Changed original CLI artifact admission');
    assert.equal(metadata.name, `@actql/cli-${original.platform}`);
    const proof = {sourceSha: source, target: 'native', verification: {
      build: 'scripts/native-cli-artifact.mjs', generatedCSha256: original.generatedCSha256,
      toolchainPinSha256: original.toolchainPinSha256}};
    artifacts.push({...proof, module: 'bin/actql-native-client', sha256: original.binarySha256});
    artifacts.push(...runtimeInterfaces(directory, artifactMaterial));
    bindings = [];
  }
  const installed = installedInterfaceInventory(directory, {artifacts});
  const originalByMember = new Map(bindings.map(value => [value.member, value.source]));
  const authoredEntrances = installed.modules.map(value => {
    const original = originalByMember.get(value.module);
    assert(original, `Unbound installed authored interface: ${value.module}`);
    return original;
  });
  if (authoredEntrances.some(path => !checkedSource.modules.some(value => value.module === path))) {
    // A valid original entry check does not cover a dormant distributed helper.
    // Resolve those actual staged inputs with the same mandatory source checker.
    checkedSource = await checkInterfaceOwners(repository, {
      manifests: ['packages/native-cli/package.json'], authoredEntrances});
  }
  const correspondence = installedInterfaceCorrespondence({repository, directory, source,
    bindings, artifacts, checkedSource});
  const dependencies = await assertInstalledDependencyClosure({directory,
    modules: installed.modules, artifacts});
  assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], {cwd: repository, encoding: 'utf8'}).trim(), checkedHead);
  return {qualification: 'ordinary CLI member/source/reference correspondence; not Native execution or compiler provenance',
    artifactSource: source, checkedSource: checkedHead, correspondence, dependencies,
    ...(artifactMaterial === undefined ? {} : {artifactMaterial})};
}
