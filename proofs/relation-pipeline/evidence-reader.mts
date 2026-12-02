import assert from 'node:assert/strict';
import {lstatSync, readFileSync, type BigIntStats} from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { canonicalJson, fileDigest, maxCapacityReportBytes, noLinks, safePath } from './ci-artifacts.mjs';
import { hash } from './inventory.mjs';
import {capacityPartIds} from './proof-parts.mjs';
type DigestWork = {requests: number; fullHashes: number; hashedBytes: number; reused: number};
type EvidenceRead = ((path: string) => Buffer) & Readonly<{
  resolveArtifact(path: string): string;
  artifactDigest(path: string): string;
  artifactDigestWork(): Readonly<DigestWork>;
}>;
type EvidenceReader = {local(path: string): string; read: EvidenceRead; report(path: string): unknown};
type ArtifactIdentity = Pick<BigIntStats, 'dev' | 'ino' | 'mode' | 'size' | 'mtimeNs' | 'ctimeNs' | 'nlink'>;

const prefix = '.artifacts/relation-pipeline/';
export function pipelineEvidenceReader(
  directory: string, sourceRoot: string = fileURLToPath(new URL('../../', import.meta.url)),
): EvidenceReader {
  const local = (path: string) => {
    assert(path.startsWith(prefix), 'Non-local evidence reference');
    return join(directory, safePath(path.slice(prefix.length)));
  };
  const read = ((path: string) => readFileSync(path.startsWith(prefix) ? local(path) : join(sourceRoot, safePath(path)))) as EvidenceRead;
  // Native inspection tools need the SAME verified physical input that this
  // reader opens, including before relocated parts have been joined.
  Object.defineProperty(read,'resolveArtifact',{value:local});
  const digests = new Map<string, {digest: string; identity: ArtifactIdentity}>(),
    work: DigestWork = {requests: 0, fullHashes: 0, hashedBytes: 0, reused: 0};
  const identity = (stat: BigIntStats) => Object.fromEntries(
    (['dev', 'ino', 'mode', 'size', 'mtimeNs', 'ctimeNs', 'nlink'] as const)
      .map(key => [key, stat[key]])) as ArtifactIdentity;
  const fullDigest = (path: string) => {
    const bytes = read(path), digest = hash(bytes);
    work.fullHashes++; work.hashedBytes += Buffer.byteLength(bytes);
    return digest;
  };
  Object.defineProperty(read, 'artifactDigest', {value(path: string) {
    work.requests++;
    const file = local(path);
    // Only the original content-addressed capacity binaries use this scope.
    // Writable/virtual inputs keep their ordinary complete read/hash path.
    if (!/^\.artifacts\/relation-pipeline\/capacity\/binaries\/(js|wasm|native)\/[0-9a-f]{64}$/u.test(path)) return fullDigest(path);
    const before = lstatSync(file, { bigint: true }), prior = digests.get(path);
    if (prior) {
      noLinks(file);
      assert.deepEqual(identity(before), prior.identity, 'Immutable capacity artifact identity changed');
      work.reused++;
      return prior.digest;
    }
    if (!before.isFile() || before.nlink !== 1n || (before.mode & 0o222n) !== 0n) return fullDigest(path);
    try { noLinks(file); } catch { return fullDigest(path); }
    const digest = fileDigest(file);
    assert.deepEqual(identity(lstatSync(file, { bigint: true })), identity(before),
      'Capacity artifact identity changed while hashing');
    work.fullHashes++; work.hashedBytes += Number(before.size);
    // Keep digest/stat DATA only, never artifact bytes or a validation result.
    digests.set(path, { digest, identity: identity(before) });
    return digest;
  } });
  Object.defineProperty(read, 'artifactDigestWork', { value: () => Object.freeze({ ...work }) });
  const report = (path: string) => canonicalJson(join(directory, safePath(path)),
    capacityPartIds.some(id => path === `capacity/parts/${id}.json`) ? maxCapacityReportBytes : 32 * 1024 ** 2);
  return {local, read, report};
}
