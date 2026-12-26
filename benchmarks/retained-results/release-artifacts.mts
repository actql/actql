import {createHash} from 'node:crypto';
import {createReadStream} from 'node:fs';
import {join} from 'node:path';
import assert from 'node:assert/strict';

// Release module identities for both measured legs, including the shared Host,
// parent/child process and retained-store bridges. Build outputs are ignored
// by Git, so a clean checkout does not establish their identity.
const modules = Object.freeze([
  'benchmark_obligations/benchmark_obligations.js',
  'connectors/duckdb/host_node/host_node.js',
  'client_values_host_abi/client_values_host_abi.js',
  'physical_strategy_example/physical_strategy_example.js',
  'physical_task_manifest_example/physical_task_manifest_example.js',
  'process_host_bridge/process_host_bridge.js',
  'retained_host_bridge/retained_host_bridge.js',
]);

export function nativeRetainedProbeArtifact(checkout: string) {
  const profile = process.env.ACTQL_NATIVE_PROBE_PROFILE === 'debug' ? 'debug' : 'release';
  return process.env.ACTQL_NATIVE_RETAINED_PROBE ?? join(checkout, '_build/native', profile,
    'build/actql/actql/cmd/native_retained_case_probe/native_retained_case_probe.exe');
}

// Read every byte on every invocation. A bounded 1 MiB stream reduces the
// per-chunk asynchronous overhead for the Native binary without caching an
// earlier identity or loading the entire binary into the parent heap.
export async function sha256File(path: string, chunkBytes = 1024 * 1024) {
  // Only the previous and current bounded read sizes are experimental controls.
  // This input cannot substitute a supplied digest or skip reading an artifact.
  assert([64 * 1024, 1024 * 1024].includes(chunkBytes), 'InvalidArtifactReadChunkBytes');
  const hash = createHash('sha256');
  for await (const bytes of createReadStream(path, {highWaterMark: chunkBytes})) {
    hash.update(bytes);
  }
  return hash.digest('hex');
}

export async function releaseArtifactDigest(checkout: string, chunkBytes?: number) {
  const manifest: [path: string, sha256: string][] = [];
  for (const name of modules) {
    const path = join(checkout, '_build/js/release/build', name);
    try {
      manifest.push([name, await sha256File(path, chunkBytes)]);
    } catch (error) {
      throw new Error(`MissingOrUnreadableReleaseArtifact:${name}`, {cause: error});
    }
  }
  return createHash('sha256').update(JSON.stringify(manifest)).digest('hex');
}
