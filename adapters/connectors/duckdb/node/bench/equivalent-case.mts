// One fresh diagnostic process. Never an accepted equivalent-obligation sample.
import {retainedCase} from '../../../../../benchmarks/retained-results/fixtures.mjs';
import {runEquivalentObligations} from './equivalent-obligations.mjs';
import {getCompileCacheDir} from 'node:module';

const [database, directory, workload, layout, rows, ...extra] = process.argv.slice(2);
if (!database || !directory || extra.length || !/^\d+$/.test(rows ?? '')) {
  throw new TypeError('InvalidEquivalentCaseArguments');
}
const fixture = retainedCase(workload, layout, Number(rows));
type ErrorDetails = {name?: string; message?: string; cause?: ErrorDetails; errors?: ErrorDetails[]};
function describe(error: unknown): ErrorDetails {
  const failure = error as ErrorDetails;
  return {name: failure.name, message: failure.message,
    cause: failure.cause && describe(failure.cause),
    errors: failure.errors?.map(describe)};
}
try {
  const report = await runEquivalentObligations(fixture, database, directory);
  console.log(JSON.stringify({...report,
    nodeCompileCacheDirectory: getCompileCacheDir?.()}));
} catch (error) {
  console.log(JSON.stringify({caseId: fixture.id, status: 'failed', acceptanceEligible: false,
    error: describe(error)}));
  process.exitCode = 1;
}
