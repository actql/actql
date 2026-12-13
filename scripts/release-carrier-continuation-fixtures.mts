// Test-only modules. Installed product files come exclusively from the RC.
export {releaseVectorScalarEnvironment as releaseCarrierContinuationEnvironment}
  from './release-vector-scalar-fixtures.mjs';
export const releaseCarrierContinuationFixturePaths = Object.freeze([
  'scripts/fixtures/release-carrier-continuation-worker.mjs',
  'scripts/fixtures/packed-carrier-continuation.mjs',
  'scripts/fixtures/packed-query-journal.mjs',
  'scripts/fixtures/carrier-continuation-installed-source.mjs',
  'scripts/release-carrier-continuation-query-cases.mjs',
  'scripts/fixtures/carrier-continuation-source-input.mjs',
  'scripts/fixtures/public-query-input.mjs',
  'scripts/fixtures/cte-value-table-receipts.mjs',
  'scripts/fixtures/retained-fixture-values.mjs',
  'scripts/fixtures/packed-query-transport-owner.mjs',
]);
