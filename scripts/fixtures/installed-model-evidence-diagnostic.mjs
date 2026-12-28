// Select existing acceptance tests against the already installed Linux cohort.
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {copyFileSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {fileURLToPath} from 'node:url';
import {assertAllTestsPassed, nodeTestArguments} from '../test-execution.mjs';

const selections = {
  ev234: {
    pattern: [
      '^public (local|https) (restores original approval materials for the second Source-backed INFER|resumes the original two-INFER Run after the first response set is saved)$',
      '^public Local preserves original Model recovery at the (entry|settlement|successor) cut with optional Evidence$',
      '^public Local records a selected settled predecessor once when only its sibling starts$',
      '^public Local keeps the settled predecessor within its originally authorized Evidence bytes$',
    ].join('|'),
    testCount:9, timeout:750_000,
  },
};
const [group, rawConsumer, rawEvidence] = process.argv.slice(2);
const selection = selections[group];
assert(selection);
const consumer = resolve(rawConsumer);
const evidence = resolve(rawEvidence);
const repository = fileURLToPath(new URL('../../', import.meta.url));
const scratch = mkdtempSync(join(process.env.RUNNER_TEMP ?? dirname(evidence), group+'-originals-'));
const evidenceFile = join(consumer, 'evaluation-acceptance-inputs.json');
const inputs = JSON.parse(readFileSync(evidenceFile, 'utf8'));
assert.equal(inputs.revision, process.env.GITHUB_SHA);
assert.equal(inputs.evidenceDirectory, evidence);
assert.equal(inputs.preserveArtifacts, true);
const nativeRoot = join(consumer, 'node_modules/@actql/cli-linux-x64-gnu');
const localRoot = join(consumer, 'node_modules/@actql/local-node');
const cli = join(nativeRoot, 'bin/actql-native-client');
const native = JSON.parse(readFileSync(join(nativeRoot,'artifact.json'), 'utf8'));
const node = JSON.parse(readFileSync(join(localRoot,'_build/local-runtime/artifact.json'), 'utf8'));
assert.equal(process.platform,'linux');
assert.equal(process.arch,'x64');
assert.equal(process.version,'v22.22.0');
assert.equal(native.platform, 'linux-x64-gnu');
assert.deepEqual(node, native);
assert.equal(native.sourceSha, inputs.revision);
const sha = path => createHash('sha256').update(readFileSync(path)).digest('hex');
assert.equal(sha(cli), native.binarySha256);
const abi = join(localRoot, '_build/js/release/build/client_values_host_abi/client_values_host_abi.js');
writeFileSync(join(evidence, group+'-cohort.json'), JSON.stringify({
  revision:inputs.revision, native:sha(cli), abi:sha(abi), runtime:native.localRuntime.sha256, scratch,
})+'\n');
const env = {...process.env, PATH:dirname(process.execPath)+':/usr/bin:/bin', TMPDIR:scratch,
  ACTQL_INFER_EVIDENCE_ACCEPTANCE_INPUTS:evidenceFile, ACTQL_TEST_NATIVE_LOCAL_CLI:cli,
  ACTQL_TEST_MULTI_INFER_SOURCE_ADOPTER:join(repository,'scripts/fixtures/native-source-multi-infer-adoption.mjs')};
for (const name of ['NODE_PATH','NODE_OPTIONS','MOON_HOME','ACTQL_LOCAL_SOURCE_PROFILE',
  'ACTQL_LOCAL_EFFECT_PROFILE','ACTQL_LOCAL_STATE_DIR']) delete env[name];

const file = join(consumer,'adapters/host-node/source-multi-infer-evidence-public.test.mjs');
const args = nodeTestArguments(['--test-name-pattern='+selection.pattern, file]);
args[1] = '--test-reporter='+join(consumer,'scripts/test-execution-reporter.mjs');
const result = spawnSync(process.execPath,args,{cwd:consumer, env, encoding:'utf8',
  timeout:selection.timeout, maxBuffer:8*1024*1024});
writeFileSync(join(evidence,group+'.log'),[result.stdout,result.stderr].filter(Boolean).join('\n'));
process.stdout.write(result.stdout ?? '');
process.stderr.write(result.stderr ?? '');
writeFileSync(join(evidence,group+'-process.json'),JSON.stringify({
  revision:inputs.revision, group, status:result.status, signal:result.signal, error:result.error?.code,
})+'\n');

// Preserve public test receipts and counts, excluding local keys and raw journals.
const recorded = ['run-ref.json','submission-ref.json','stop.json','recovery.json','failed-recovery.json',
  'first-saved-cold.json','preflight-recovery.json'];
const casePrefixes = ['actql-source-', 'actql-preflight-model-recovery-', 'actql-settled-predecessor-evidence-'];
for (const name of readdirSync(scratch).filter(name => casePrefixes.some(prefix => name.startsWith(prefix)))) {
  const root = join(scratch,name);
  const target = join(evidence,group+'-originals',name);
  mkdirSync(target,{recursive:true});
  for (const file of recorded) if (existsSync(join(root,file))) copyFileSync(join(root,file),join(target,file));
  const providerLog = join(root, 'provider-calls.jsonl');
  const providerSends = existsSync(providerLog)
    ? readFileSync(providerLog, 'utf8').split('\n').filter(Boolean).length : 0;
  writeFileSync(join(target, 'physical-counts.json'), JSON.stringify({providerSends})+'\n');
  const journal = join(root,'host/state/client.sqlite3');
  if (!existsSync(journal)) continue;
  const db = new DatabaseSync(journal,{readOnly:true});
  try {
    const counters = db.prepare("SELECT namespace,count(*) AS records,max(revision) AS revision FROM actql_records WHERE namespace LIKE 'client_model_call_%' OR namespace IN ('client_runs','public_index') GROUP BY namespace ORDER BY namespace").all();
    writeFileSync(join(target,'journal-counts.json'),JSON.stringify(counters)+'\n');
  } finally {db.close();}
}
const {counts} = assertAllTestsPassed('node',process.execPath,args,result);
assert.equal(counts.passed,selection.testCount);
for (const transport of ['local','https']) for (const boundary of ['first-saved','second-approval']) {
  const report = JSON.parse(readFileSync(join(evidence,`source-recovery-${transport}-${boundary}.json`),'utf8'));
  assert.equal(report.revision,inputs.revision);
  assert.equal(report.complete,true);
  assert.equal(report.status,'succeeded');
  assert.equal(report.sourceCalls,1);
  assert.equal(report.providerCalls,4);
  assert.notEqual(report.firstPid,report.restoredPid);
}
