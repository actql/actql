import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {createReadStream} from 'node:fs';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {isAbsolute, join} from 'node:path';
import {pathToFileURL} from 'node:url';

const [checkout, consumer, cohortReceipt, evidence, ...extra] = process.argv.slice(2);
assert.equal(extra.length, 0);
assert([checkout, consumer, cohortReceipt, evidence].every(path => path && isAbsolute(path)),
  'Pass absolute paths for the prepared tooling checkout, installed consumer, cohort receipt and new evidence directory.');
assert.equal(process.platform, 'linux');
assert.equal(process.arch, 'x64');

const sourceSha = '435cc5245dddb9fedceebcef423e403eaa30fd0e';
const selectionSha = 'dd07edb9fd85f820ea977dba982cd6e58aaf3acb';
const receipt = JSON.parse(await readFile(cohortReceipt, 'utf8'));
assert.equal(receipt.source, sourceSha);
assert.equal(receipt.run, 52488194800);
assert.equal(receipt.attempt, 1);
assert.deepEqual(receipt.archives, {native: 18129909100, runtime: 18131236471, node: 18130688340});

async function sha256(path) {
  const hash = createHash('sha256');
  for await (const bytes of createReadStream(path)) hash.update(bytes);
  return hash.digest('hex');
}

const platformPackage = join(consumer, 'node_modules/@actql/cli-linux-x64-gnu');
const abi = join(consumer, 'node_modules/@actql/local-node',
  '_build/js/release/build/client_values_host_abi/client_values_host_abi.js');
assert.equal(await sha256(abi), receipt.node_component);
const fixture = join(checkout, 'scripts/fixtures/table12-second-lease-receipt-diagnostic.mjs');
const fixtureSha256 = await sha256(fixture);
assert.equal(fixtureSha256, '1eb24fb5f4a2100760521d86cf88133db17d1b53cc8f00faab5a5d8b8c3aeb8b');
const importTool = path => import(pathToFileURL(join(checkout, 'scripts', path)).href);
const {admitInstalledNativeArtifact} = await importTool('native-cli-artifact-reader.mjs');
const {createOwnedScratch} = await importTool('owned-scratch.mjs');
const {checkJoinedHttpsSecondLease} = await import(pathToFileURL(fixture).href);
const artifact = await admitInstalledNativeArtifact(platformPackage, sourceSha);
assert.equal(artifact.binarySha256, receipt.native_cli);
assert.equal(artifact.localRuntime.sha256, receipt.local_runtime);

await mkdir(evidence, {mode: 0o700});
const scratch = await createOwnedScratch({parent: evidence, prefix: 'joined-https-', label: 'Joined HTTPS second Model lease',
  preserve: true});
const report = [];
let outcome;
try {
  await checkJoinedHttpsSecondLease({artifact, platformPackage, consumer, sourceSha, scratch, report});
  assert.equal(report.length, 1);
  scratch.passed();
  scratch.close();
  outcome = {status: 'passed'};
} catch (error) {
  outcome = {status: 'failed', name: error.name, ...(typeof error.code === 'string' ? {code: error.code} : {})};
  await writeFile(join(evidence, 'error.log'), String(error.stack ?? error), {mode: 0o600});
  process.exitCode = 1;
} finally {
  await writeFile(join(evidence, 'details.json'), JSON.stringify(report, null, 2) + '\n', {mode: 0o600});
  const verdict = {sourceSha, selectionSha, fixtureSha256, producer: {run: receipt.run, attempt: receipt.attempt,
    archives: receipt.archives}, ...outcome};
  await writeFile(join(evidence, 'verdict.json'), JSON.stringify(verdict, null, 2) + '\n', {mode: 0o600});
  console.log(JSON.stringify(verdict));
}
