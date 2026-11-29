// Project independent application originals into portable test inputs.
// Never regenerate expected request output from the product implementation.
import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {execFileSync} from 'node:child_process';
import {join} from 'node:path';
import {program, configuration} from './fixtures/first-m1-common-materials.mjs';
const environment = JSON.parse(readFileSync('spec/local-check-environment.json', 'utf8')) as Record<string, unknown>;
const installation = configuration(environment);
const {evidence_bundle_cid: environmentCid} = JSON.parse(installation.environmentWire) as {evidence_bundle_cid: string};
const dependencyNames = ['first_m1_current_prompt', 'first_m1_current_retry', 'first_m1_current_backoff'];
assert.equal(installation.dependencyBodies.length, dependencyNames.length);
const inputs: readonly (readonly [name: string, wire: string])[] = [
  ['first_m1_current_environment',installation.environmentWire],
  ['first_m1_current_environment_cid',environmentCid],
  ['first_m1_current_program',JSON.stringify(program)],
  ['first_m1_current_execution',installation.executionContracts[0].bodyWire],
  ['first_m1_current_execution_cid',installation.executionContracts[0].cid],
  ...installation.dependencyBodies.map((entry, index) => [dependencyNames[index], entry.bodyWire] as const),
];
let source='// Generated independent first-M1 application originals; static DATA only.\n';
for(const [name,wire] of inputs)source+=`\n///|\nlet ${name} : String =\n  #|${wire}\n`;
assert.ok(process.env.MOON_HOME,'Pinned MoonBit formatter required');
source=execFileSync(join(process.env.MOON_HOME,'bin/moonfmt'),['-'],{input:source,encoding:'utf8'});
const target='src/client_infer_host/first_m1_original_request.generated_wbtest.mbt';
if(process.argv.includes('--write'))writeFileSync(target,source);
assert.equal(readFileSync(target,'utf8'),source,'Stale first-M1 original request inputs');
console.log('First-M1 originals match the independent application fixture.');
