import {createHash} from 'node:crypto';
import {isDeepStrictEqual} from 'node:util';
import {pythonProcessChildren} from './operation-performance-python-input.mjs';
import {integer, outcome} from './operation-performance-sample-summary.mjs';

type JsonRecord = Record<string, unknown>;
type ChildFiles = {sample?: Buffer; wait?: Buffer};
type Child = {pid?: unknown; route?: {stateId?: unknown}; samples?: readonly unknown[]};
type Report = JsonRecord & {sourceSha?: unknown; observations?: readonly Child[]; failedObservation?: Child};
type WarmSeries = {cohortSha256?: unknown; fixtureSha256?: unknown; environmentSha256?: unknown;
  historyProtocolSha256?: unknown; operation?: unknown; mode?: unknown; samples: readonly {stateId?: unknown}[]};

const hash = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
function isRecord(value: unknown): value is JsonRecord {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

export function assessPythonWarmSampleStream(report: Report, series: WarmSeries, retained: Buffer | undefined) {
  if (retained === undefined) return outcome([], ['original warm JSONL sample stream']);
  const failures = [], missing = [];
  const end = retained.lastIndexOf(0x0a) + 1;
  const streamSha256 = hash(retained);
  if (end !== retained.length) missing.push('warm JSONL ends in an incomplete row');

  let lines: string[];
  try {
    const complete = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true}).decode(retained.subarray(0, end));
    lines = complete ? complete.slice(0, -1).split('\n') : [];
  } catch {
    return outcome(['warm JSONL contains invalid UTF-8'], missing, {streamSha256});
  }
  const child = report.observations?.[0] ?? report.failedObservation;
  const {cohortSha256, fixtureSha256, environmentSha256, historyProtocolSha256, operation, mode} = series;
  const binding = {cohortSha256, fixtureSha256, environmentSha256, historyProtocolSha256};
  const ingress = {...binding, operation, mode, sourceSha: report.sourceSha};
  if (!lines.length || lines.length < series.samples.length || lines.length < (child?.samples?.length ?? 0)) {
    missing.push('complete warm JSONL sample stream');
  }
  if (lines.length && !Array.isArray(child?.samples)) missing.push('original child receipt for the warm JSONL samples');
  let pid = child?.pid;
  let previousEndNs: number | undefined;
  for (const [index, line] of lines.entries()) {
    let row: unknown;
    try {
      row = JSON.parse(line);
    } catch {
      failures.push(`warm JSONL row ${index}: invalid JSON`);
      continue;
    }
    if (!isRecord(row) || !Object.entries(ingress).every(([key, value]) => row[key] === value)) {
      failures.push(`warm JSONL row ${index}: foreign sample provenance`);
      continue;
    }
    const observation = Object.fromEntries(Object.entries(row).filter(([key]) => !Object.hasOwn(ingress, key)));
    if (observation.iteration !== index || !integer(observation.pid) || observation.pid === 0 ||
        (pid !== undefined && observation.pid !== pid)) {
      failures.push(`warm JSONL row ${index}: invalid sample order or process`);
      continue;
    }
    pid ??= observation.pid;
    if (!integer(observation.wallNs) || !integer(observation.cpuUserUs) || !integer(observation.cpuSystemUs)) {
      failures.push(`warm JSONL row ${index}: invalid wall/CPU observation`);
      continue;
    }
    const clock = observation.publicTiming as {startNs?: unknown; endNs?: unknown} | undefined;
    if (!integer(clock?.startNs) || !integer(clock.endNs) || clock.endNs - clock.startNs !== observation.wallNs) {
      failures.push(`warm JSONL row ${index}: invalid public timing interval`);
    } else {
      if (previousEndNs !== undefined && clock.startNs < previousEndNs) {
        failures.push(`warm JSONL row ${index}: public timing overlaps an earlier operation`);
      }
      previousEndNs = Math.max(previousEndNs ?? 0, clock.endNs);
    }
    if (Array.isArray(child?.samples) && (!isDeepStrictEqual(observation, child.samples[index]) ||
        !isDeepStrictEqual({...binding, ...observation, stateId: child.route?.stateId ?? series.samples[index]?.stateId,
          hostId: String(child.pid)},
          series.samples[index]))) {
      failures.push(`warm JSONL row ${index}: differs from the collected observation`);
    }
  }
  return outcome(failures, missing, {streamSha256, completeRows: lines.length});
}

export function assessPythonOriginalReceipts(name: string, report: Report, retained: ReadonlyMap<string, ChildFiles> | undefined, exactProcessInterval = false) {
  const failures: string[] = [], missing: string[] = [];
  const receipts: Record<string, {sampleSha256: string; waitSha256: string}> = {};
  const children = pythonProcessChildren(name, report);
  const route = name.startsWith('warm-') ? 'warm' : 'cold';
  if (!children.size) missing.push(`original ${route} child and wait receipts`);
  const decoder = new TextDecoder('utf-8', {fatal: true, ignoreBOM: true});
  for (const [label, child] of children) {
    const files = retained?.get(label);
    if (!files?.sample || !files?.wait) {
      missing.push(`${route} child ${label}: original child and wait receipts`);
      continue;
    }
    receipts[label] = {sampleSha256: hash(files.sample), waitSha256: hash(files.wait)};
    let sample: unknown, wait: unknown;
    try {
      sample = JSON.parse(decoder.decode(files.sample));
      wait = JSON.parse(decoder.decode(files.wait));
    } catch {
      failures.push(`${route} child ${label}: invalid receipt JSON or encoding`);
      continue;
    }
    if (!child) {
      missing.push(`${route} child ${label}: collected observation`);
      continue;
    }
    if (!isRecord(child)) {
      failures.push(`${route} child ${label}: invalid collected observation`);
      continue;
    }
    // These are the parent fields added after reading the child's own JSON.
    const {command, wallNs, cpuUserUs, cpuSystemUs, cpuScope, peakRssBytes, rssScope, ...original} = child;
    if (!isDeepStrictEqual(sample, original)) failures.push(`${route} child ${label}: differs from the original child receipt`);
    const clockMatches = isRecord(wait) && integer(wallNs) && integer(wait.wallNs) && (exactProcessInterval
      ? integer(wait.processStartedNs) && integer(wait.processEndedNs) && wait.processStartedNs < wait.processEndedNs &&
        wallNs === wait.processEndedNs - wait.processStartedNs
      : wallNs >= wait.wallNs);
    if (!isRecord(wait) || !isDeepStrictEqual(wait, command) || !clockMatches ||
        cpuUserUs !== wait.cpuUserUs || cpuSystemUs !== wait.cpuSystemUs || cpuScope !== wait.cpuScope ||
        peakRssBytes !== wait.childReportedMaximumRssBytes || rssScope !== wait.memoryScope) {
      failures.push(`${route} child ${label}: differs from the original wait receipt`);
    }
  }
  const unreportedReceipts = [];
  for (const [label, files] of retained ?? []) {
    if (children.has(label)) continue;
    failures.push(`${route} child ${label}: unreported original receipt`);
    unreportedReceipts.push({label, ...(files.sample ? {sampleSha256: hash(files.sample)} : {}),
      ...(files.wait ? {waitSha256: hash(files.wait)} : {})});
  }
  return outcome(failures, missing, {receipts, ...(unreportedReceipts.length ? {unreportedReceipts} : {})});
}
