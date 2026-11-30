// Independently reseal authored query rules while retaining complete parent
// preimages. No product compiler, canonicalizer or runtime output is imported.
import assert from 'node:assert/strict';
import {writeFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {signatureRoleIdentityOracle} from './sga-signature-role-identity-oracle.mjs';
export const nearestContinuationIdentityOracle = (options: Parameters<typeof signatureRoleIdentityOracle>[0] = {}) => signatureRoleIdentityOracle({
  beforePath:'scripts/fixtures/pre-nearest-continuation-values-identities.json',
  sourceRevision:'authored-nearest-pipe-continuation',...options,
});
if(process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  assert.deepEqual(process.argv.slice(2),['--write']);
  const expected=nearestContinuationIdentityOracle();
  writeFileSync('scripts/fixtures/submitted-nearest-continuation-values-identities.json',JSON.stringify(expected,null,2)+'\n');
  console.log(JSON.stringify({grammar:expected.grammar.grammar_manifest_cid,
    run:expected.run_preimages.run.run_definition_cid}));
}
