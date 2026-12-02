import { join } from 'node:path';
import { isMainThread, parentPort, workerData } from 'node:worker_threads';
import { unionCapacityParts } from './parts.mjs';
import { validate, type CapacityAuditReport } from './audit.mjs';
import { readCapacityRegressionText } from './regression-fixtures.mjs';
import { pipelineEvidenceReader } from '../evidence-reader.mjs';
import { hash, type snapshot } from '../inventory.mjs';

type EvidenceRead = ReturnType<typeof pipelineEvidenceReader>['read'];
type RegressionRead = ((path: string) => string | Buffer) & Pick<EvidenceRead, 'artifactDigest' | 'artifactDigestWork'>;
type RegressionCase = {root: string; parts: {path: string; archive: Parameters<typeof readCapacityRegressionText>[0]}[];
  current: ReturnType<typeof snapshot>};
type Timings = {loadPartsMs?: number; unionMs?: number; validateMs?: number; artifactDigests?: ReturnType<EvidenceRead['artifactDigestWork']>};
type Result = {status: number; stdout: string; stderr: string | undefined; timings: Timings};

export function capacityRegressionReader(root: string, overrides: ReadonlyMap<string, string | Buffer>): RegressionRead {
  const { read: original } = pipelineEvidenceReader(join(root, '.artifacts/relation-pipeline'), root);
  const read = (path: string) => overrides.get(path) ?? original(path);
  // An independent mutation/virtual original is always fully read and hashed.
  Object.defineProperty(read, 'artifactDigest', { value: (path: string) => overrides.has(path)
    ? hash(read(path)) : original.artifactDigest(path) });
  Object.defineProperty(read, 'artifactDigestWork', { value: original.artifactDigestWork });
  return read as RegressionRead;
}

export function auditCapacityRegressionCase({ root, parts, current }: RegressionCase): Result {
  const timings: Timings = {};
  try {
    let started = performance.now();
    const overrides = new Map(parts.map(({ path, archive }) => [path, readCapacityRegressionText(archive)]));
    const originals = parts.map(({ path }) => ({ path, report: JSON.parse(overrides.get(path)!) }));
    timings.loadPartsMs = performance.now() - started;
    const read = capacityRegressionReader(root, overrides);
    started = performance.now();
    const union = unionCapacityParts(originals, read);
    timings.unionMs = performance.now() - started;
    started = performance.now();
    try { validate(union as unknown as CapacityAuditReport, current, ['js', 'wasm', 'native'], read); }
    finally {
      timings.validateMs = performance.now() - started;
      timings.artifactDigests = read.artifactDigestWork();
    }
    return { status: 0, stdout: '', stderr: '', timings };
  } catch (error) {
    return { status: 1, stdout: '', stderr: (error as Error).stack, timings };
  }
}

if (!isMainThread) {
  parentPort!.postMessage({ slot: workerData.slot, result: auditCapacityRegressionCase(workerData) });
}
