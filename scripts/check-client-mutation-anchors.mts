import {spawnSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {parse} from 'yaml';

const workflow = parse(readFileSync('.github/workflows/ci.yml', 'utf8'));
const mutations = workflow.jobs['client-distribution-mutations'].strategy.matrix.include;
if (!Array.isArray(mutations) || mutations.length === 0) {
  throw new Error('No scheduled Client mutation scripts configured');
}
for (const {script} of mutations) {
  if (typeof script !== 'string' || !/^check-[a-z-]+-mutations\.mjs$/u.test(script)) {
    throw new Error(`Invalid scheduled Client mutation script: ${script}`);
  }
}

for (const {script} of mutations) {
  const result = spawnSync(process.execPath, [`scripts/${script}`, '--check-anchors'],
    {stdio: 'inherit', timeout: 10000});
  if (result.error !== undefined) throw result.error;
  if (result.status !== 0) {
    console.error(`Mutation anchor check failed: ${script}`);
    process.exitCode = 1;
  }
}
