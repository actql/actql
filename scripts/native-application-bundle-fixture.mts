// Install and activate the original Native HTTP application bundle during the campaign.
import assert from 'node:assert/strict';
import {readFile,writeFile} from 'node:fs/promises';
import {existsSync} from 'node:fs';
import {join} from 'node:path';
import {createHash, type KeyObject} from 'node:crypto';
import {prepareNativeRuntimeBundle,prepareNativeRuntimeBundleLibraries} from './native-runtime-bundle-fixture.mjs';
import type {remoteBundleControl} from '../adapters/host-common/remote-bundle-control.mjs';
import {signRemoteRuntimeBundle} from '../adapters/site-node/remote-bundle-signature.mjs';

type OriginalBundleInput = {
  repositoryRoot: string;
  root: string;
  applicationExecutable: string;
  applicationRuntimeRoot: string;
  applicationBundleInputRoot: string;
  runtimeControl: Pick<ReturnType<typeof remoteBundleControl>, 'prepare'> &
    Parameters<typeof signRemoteRuntimeBundle>[1];
  runtimeKeys: {privateKey: KeyObject};
  publicKey: string | Uint8Array;
  targetTriple: string;
  runCaptured: (executable: string, args: string[]) => {
    completed: Promise<{code: number | string | null; stdout: string; stderr: string}>;
  };
};
const physicalCid=(value: Uint8Array) => `sha256:${createHash('sha256').update(value).digest('hex')}`;

export async function installNativeApplicationBundle({repositoryRoot,root,applicationExecutable,
  applicationRuntimeRoot,applicationBundleInputRoot,runtimeControl,runtimeKeys,publicKey,targetTriple,runCaptured
}: OriginalBundleInput) {
  const runtimeBundleExecutable = prepareNativeRuntimeBundle(repositoryRoot,
    join(root, 'runtime-bundle-producer'));
  const runtimeBundleLibraries = prepareNativeRuntimeBundleLibraries(repositoryRoot,
    join(root, 'runtime-bundle-components'));
  const applicationComponent = await readFile(applicationExecutable);
  const applicationComponentCid = physicalCid(applicationComponent);
  const duckdbLibrary = join(
    repositoryRoot,
    `adapters/connectors/duckdb/node/node_modules/@duckdb/` +
      `node-bindings-${process.platform}-${process.arch}/` +
      (process.platform === 'darwin' ? 'libduckdb.dylib' : 'libduckdb.so'),
  );
  assert.equal(existsSync(duckdbLibrary), true, duckdbLibrary);
  const duckdbComponent = await readFile(duckdbLibrary);
  const bundleBytes = applicationComponent.byteLength + duckdbComponent.byteLength;
  const materializedBytes = bundleBytes + duckdbComponent.byteLength;
  const sizes = {
    executableBytes: applicationComponent.byteLength, duckdbBytes: duckdbComponent.byteLength,
    bundleBytes, materializedBytes,
  };
  const applicationRuntimeManifest = runtimeControl.prepare({
    issuerAuthority: 'bundle-authority-a',
    bundleName: 'native-application-site',
    revision: 'native-application/1',
    targetTriple,
    components: [
      {
        role: 'duckdb_library',
        cid: physicalCid(duckdbComponent),
        bytes: BigInt(duckdbComponent.byteLength),
      },
      {
        role: 'runtime_executable',
        cid: applicationComponentCid,
        bytes: BigInt(applicationComponent.byteLength),
      },
    ],
    connectorRegistration: 'local',
    connectorRevision: 'local/1',
    strategyRevision: 'strategy/1',
  });
  const applicationRuntimeEnvelope = signRemoteRuntimeBundle(
    applicationRuntimeManifest,
    runtimeControl,
    {keyId: 'key-a', privateKey: runtimeKeys.privateKey},
  );
  await Promise.all([
    writeFile(
      join(applicationBundleInputRoot, 'runtime-public.pem'),
      publicKey,
      {mode: 0o600},
    ),
    writeFile(
      join(applicationBundleInputRoot, 'trust.json'),
      JSON.stringify({
        authorities: [{
          admit_new_bundles: true,
          issuer_authority: 'bundle-authority-a',
          key_id: 'key-a',
          public_key_name: 'runtime-public.pem',
        }],
        version: 'actql-native-runtime-bundle-trust/0.1',
      }),
      {mode: 0o600},
    ),
    writeFile(
      join(applicationBundleInputRoot, 'manifest.json'),
      applicationRuntimeEnvelope.body,
      {mode: 0o600},
    ),
    writeFile(
      join(applicationBundleInputRoot, 'signature.txt'),
      applicationRuntimeEnvelope.signature,
      {mode: 0o600},
    ),
    writeFile(
      join(applicationBundleInputRoot, 'component.bin'),
      applicationComponent,
      {mode: 0o700},
    ),
    writeFile(
      join(applicationBundleInputRoot, 'duckdb.bin'),
      duckdbComponent,
      {mode: 0o600},
    ),
  ]);
  const applicationBundleCommon = [
    '--store-root', applicationRuntimeRoot,
    '--sqlite-library', runtimeBundleLibraries.sqliteLibrary,
    '--crypto-library', runtimeBundleLibraries.cryptoLibrary,
    '--target-triple', targetTriple,
    '--authority-root', applicationBundleInputRoot,
    '--trust-config-name', 'trust.json',
    '--max-bundles', '4',
    '--max-owners', '8',
    '--max-record-bytes', '1048576',
  ];
  const installCapacity = ['--capacity-bytes', '268435456'];
  const installedApplicationBundle = await runCaptured(
    runtimeBundleExecutable,
    [
      ...applicationBundleCommon,
      ...installCapacity,
      'install',
      '--install-id', 'native-application-install',
      '--signature-key-id', 'key-a',
      '--bundle-cid', applicationRuntimeEnvelope.runtimeBundleCid,
      '--input-root', applicationBundleInputRoot,
      '--manifest-name', 'manifest.json',
      '--signature-name', 'signature.txt',
      '--component-file', 'duckdb_library=duckdb.bin',
      '--component-file', 'runtime_executable=component.bin',
    ],
  ).completed;
  assert.equal(
    installedApplicationBundle.code,
    0,
    installedApplicationBundle.stderr,
  );
  const activatedApplicationBundle = await runCaptured(
    runtimeBundleExecutable,
    [
      ...applicationBundleCommon,
      ...installCapacity,
      'activate',
      '--bundle-cid', applicationRuntimeEnvelope.runtimeBundleCid,
    ],
  ).completed;
  assert.equal(
    activatedApplicationBundle.code,
    0,
    activatedApplicationBundle.stderr,
  );

  async function readReservedBytes(): Promise<number> {
    const capacity = await runCaptured(runtimeBundleExecutable, [
      ...applicationBundleCommon, 'capacity',
    ]).completed;
    assert.equal(capacity.code, 0, capacity.stderr);
    const reservedBytes = Number(JSON.parse(capacity.stdout).reserved_bytes);
    assert(Number.isSafeInteger(reservedBytes) && reservedBytes >= 0, capacity.stdout);
    return reservedBytes;
  }

  return {applicationRuntimeEnvelope,applicationComponentCid,sizes,readReservedBytes};
}
