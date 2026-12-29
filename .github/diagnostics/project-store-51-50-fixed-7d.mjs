import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, readFile, writeFile} from 'node:fs/promises';
import {isAbsolute, join} from 'node:path';
import {checkInstalledProjectFileStore} from '../../scripts/fixtures/installed-project-file-store.mjs';
import {projectFileStoreInventoryAcceptance} from '../../scripts/fixtures/project-file-store-inventory-cases.mjs';
import {admitInstalledNativeArtifact} from '../../scripts/native-cli-artifact-reader.mjs';
import {checkoutState} from '../../scripts/packed-client-packages.mjs';

const source = '7d935cd8272e51b7939cabb12db5fc495acca65a';
const binary = '726fa5d43412b6f0f374a850480aa8c9f6369969cd645fee17a9394c4f51cc60';
const runtime = 'fd458d02be7c083c5455b0c9ad7ed70742de827c80aadf8509c65de3afa84eba';
const abi = 'cf46a7fa7b12c2fcfe333afffe5a1911dbfb365eacf27b91557a832e9164e663';
const [consumer, output, entry] = process.argv.slice(2);
assert(consumer && isAbsolute(consumer) && output && isAbsolute(output));
assert(entry === 'cli' || entry === 'sdk');
assert.equal(process.platform + '/' + process.arch + '/' + process.version, 'linux/x64/v22.22.0');
const checkout = checkoutState(process.cwd());
assert(checkout.clean && checkout.revision === process.env.GITHUB_SHA);
assert.equal(projectFileStoreInventoryAcceptance.budgetBytes, 536870912);
assert.equal(projectFileStoreInventoryAcceptance.captureTimeoutMs, 90000);

const platformPackage = join(consumer, 'node_modules/@actql/cli-linux-x64-gnu');
const artifact = await admitInstalledNativeArtifact(platformPackage, source);
assert.equal(artifact.binarySha256, binary);
assert.equal(artifact.localRuntime?.sha256, runtime);
const localNode = join(consumer, 'node_modules/@actql/local-node');
const sdkArtifact = JSON.parse(await readFile(join(localNode, '_build/local-runtime/artifact.json'), 'utf8'));
assert.equal(sdkArtifact.sourceSha, source);
assert.equal(sdkArtifact.localRuntime?.sha256, runtime);
const host = await readFile(join(localNode, '_build/js/release/build/client_values_host_abi/client_values_host_abi.js'));
assert.equal(createHash('sha256').update(host).digest('hex'), abi);

function stateEvidence(stdout) {
  if (!stdout) return null;
  try {
    const parsed = JSON.parse(stdout);
    const state = parsed.state ?? parsed;
    if (!/^sha256:[0-9a-f]{64}$/u.test(state.run_id ?? '')) return null;
    return {runId: state.run_id, status: state.status, revision: state.revision,
      stop: state.control?.physical_stop, controlRevision: state.control?.revision,
      resultAvailable: state.result_available, code: state.terminal_error?.code};
  } catch {
    return null;
  }
}

const root = await mkdtemp(join(process.env.RUNNER_TEMP, 'split-store-' + entry + '-'));
const report = [];
let passed = false;
try {
  await checkInstalledProjectFileStore({artifact, consumer, platformPackage,
    cli: join(consumer, 'node_modules/actql/bin/actql.mjs'), report, root, splitListingEntry: entry});
  passed = true;
} finally {
  const evidence = {entry, source, testSource: checkout.revision, binary, runtime, abi, passed,
    commands: report.filter(row => row.label).map(row => ({
      phase: row.label, pid: row.pid, status: row.status, signal: row.signal ?? null,
      refusal: row.stderr?.match(/^actql-native-client: ((?:Local|ACTQL_E_)[A-Za-z0-9_]+)/mu)?.[1] ?? null,
      state: stateEvidence(row.stdout),
    })),
    initialFailure: report.find(row => row.stage === 'initial-failure') ?? null,
    review: report.filter(row => row.stage === 'before-approval'),
    outcomes: report.filter(row => row.additionalWrites !== undefined).map(row => ({
      runId: row.runId, resultRows: row.resultRows, successfulStores: row.successfulStores,
      additionalWrites: row.additionalWrites, additionalAttempts: row.additionalAttempts,
    })),
  };
  await writeFile(join(output, entry + '.json'), JSON.stringify(evidence, null, 2) + '\n', {flag: 'wx'});
  console.log(JSON.stringify({entry, passed, initialFailure: evidence.initialFailure?.phase ?? null}));
}
