// Verify that a named assertion detected a mutation in its selected test.
import type {SpawnSyncReturns} from 'node:child_process';
import {realpathSync} from 'node:fs';
import {parseTestExecution} from './test-execution.mjs';

export type MutationCase = {name: string; assertions: readonly {id: string; operator: string}[]};
type ReportedCase = {
  name: string; file?: unknown; passed?: unknown; skipped?: unknown; todo?: unknown;
  failureType?: unknown; errorCode?: unknown; errorMessage?: unknown; operator?: unknown;
};

// Reuse the common reporter and nonzero-execution evidence. A process failure
// alone never establishes that an intended acceptance assertion detected a fault.
export function mutationAcceptance(result: SpawnSyncReturns<string>, expected: readonly MutationCase[], file: string) {
  const fault = (): never => { throw new Error('Mutation verification infrastructure failure: ' +
    `${(result.error as NodeJS.ErrnoException | undefined)?.code ?? result.signal ?? result.status}\n${result.stdout ?? ''}\n${result.stderr ?? ''}`); };
  if (result.error || result.signal || ![0, 1].includes(result.status ?? -1)) fault();
  if (!Array.isArray(expected) || expected.length === 0) fault();
  if (/Local check stopped:|evidence write failed/iu.test(result.stderr ?? '')) fault();
  // Selected acceptance cases have no diagnostic events. Reject any such
  // event, including asynchronous exceptions after an assertion has failed.
  if ((result.stdout ?? '').split(/\r?\n/u)
    .some(line => line.startsWith('ACTQL_TEST_DIAGNOSTIC '))) fault();
  let evidence: ReturnType<typeof parseTestExecution>, cases: ReportedCase[];
  try {
    evidence = parseTestExecution('node', result.stdout ?? '');
    cases = (result.stdout ?? '').split(/\r?\n/u)
      .filter(line => line.startsWith('ACTQL_TEST_CASE '))
      .map(line => JSON.parse(line.slice('ACTQL_TEST_CASE '.length)));
  } catch { return fault(); }
  const counts = evidence.counts;
  if (counts.tests !== expected.length || counts.cancelled || counts.skipped || counts.todo ||
      cases.length !== expected.length || counts.passed + counts.failed !== expected.length) fault();
  const seen = new Set();
  for (const entry of cases) {
    const target = expected.find(value => value.name === entry.name);
    let sameFile = false;
    try { sameFile = typeof entry.file === 'string' && realpathSync(entry.file) === realpathSync(file); }
    catch { /* Unavailable files cannot establish target execution. */ }
    if (!target || seen.has(entry.name) || typeof entry.file !== 'string' ||
        !sameFile || typeof entry.passed !== 'boolean' ||
        entry.skipped || entry.todo) return fault();
    seen.add(entry.name);
    const message = entry.errorMessage;
    if (!entry.passed && (entry.failureType !== 'testCodeFailure' ||
        entry.errorCode !== 'ERR_ASSERTION' ||
        typeof message !== 'string' ||
        !target.assertions.some(({id, operator}) => entry.operator === operator &&
          message.startsWith(`[check-mutation:${id}]`)))) fault();
  }
  const failed = cases.filter(entry => !entry.passed).length;
  if (failed !== counts.failed || (result.status === 0
    ? failed !== 0 || !evidence.success : failed === 0 || evidence.success)) fault();
  return result.status === 0;
}
