// Exercise only installed public exports in a directory outside the checkout.
import {spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {createRequire} from 'node:module';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {assertTestExecution, nodeTestArguments} from './test-execution.mjs';
import {withPackedQueryEvidence} from './packed-query-evidence.mjs';
import {packClientPackages, packedClientPackage, packedNpmCache, pinnedDuckDBPackage} from './packed-client-packages.mjs';
import {stagePackedModelDiagnostic} from './packed-fixture-support.mjs';
import {selectInstalledLocalMaterializationEnvironment} from '../adapters/host-node/installed-host-policy.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const approvalOnly = process.argv.includes('--approval-only');
const recoveryOnly = process.argv.includes('--recovery-only');
const cancellationOnly = process.argv.includes('--cancellation-only');
assert.ok([approvalOnly, recoveryOnly, cancellationOnly].filter(Boolean).length <= 1,
  'Select one packed INFER filter');
const withAcquired = !approvalOnly && !recoveryOnly && !cancellationOnly;
const revision = spawnSync('git', ['rev-parse', 'HEAD'], {cwd: repository,
  encoding: 'utf8'});
if (revision.status !== 0) throw new Error('PackedInferRevisionUnavailable');
await withPackedQueryEvidence({scratch: join(repository, '..', '.codex-scratch'),
  revision: revision.stdout.trim(),
  githubOutput: process.env.GITHUB_OUTPUT,
  keepArtifacts: process.argv.includes('--keep-artifacts')},
async ({root, directory, run, recordTarball}) => {
  console.log(`Packed single INFER evidence: ${directory}`);
  const env = {...process.env, npm_config_cache: packedNpmCache(root)};
  const packages = ['client-wire', 'sdk', 'run-host-core', 'local-node', 'node'];
  await packClientPackages({repository, destination: root, names: packages,
    pack: async name => {
    await packedClientPackage({repository, name, destination: root,
      pack: () => run('npm', ['pack', '--pack-destination', root, '--json'],
        {cwd: join(repository, 'packages', name), env, timeout: 600000})});
    recordTarball(join(root, `actql-${name}-0.0.0-development.tgz`));
  }});
  await writeFile(join(root, 'package.json'), '{"private":true,"type":"module"}\n');
  run('npm', ['install', '--ignore-scripts', '--no-save',
    ...(!approvalOnly && !cancellationOnly ? [await pinnedDuckDBPackage(repository)] : []), ...packages.map(name =>
    join(root, `actql-${name}-0.0.0-development.tgz`))],
  {cwd: root, env, timeout: 240000});
  for (const name of ['installed-infer-fixture.mjs', 'installed-acquired-infer-fixture.mjs', 'model-provider-binding-fixture.mjs',
    'model-custody-fixture.mjs', 'packed-adopted-source-free.mjs', 'release-sourcefree-io.mjs',
    'packed-infer-http-peer.mjs', 'committed-model-settlement.fixture.mjs',
    'packed-single-infer-adopted.mjs', 'graph-original-carrier-cleanup.mjs',
    'graph-graft-source-input.mjs', 'graph-union-source-input.mjs']) {
    await writeFile(join(root, name),
      await readFile(join(repository, 'scripts', 'fixtures', name)));
  }
  await stagePackedModelDiagnostic({repository, destination: root});
  // Fixture publication must use the SAME Local selector as its installed
  // Host. Read the policy original from this exact normal installation's
  // public runtime export; no checkout Common or copied numerical profile.
  const installedRequire = createRequire(join(root, 'package.json'));
  const installedRuntime = await import(pathToFileURL(
    installedRequire.resolve('@actql/local-node/runtime')).href);
  const baseEnvironment = (await readFile(join(repository,
    'spec/local-check-environment.json'), 'utf8')).trimEnd();
  const hostCapacityPolicy = JSON.parse(baseEnvironment).host_policy_profile.capacity;
  await writeFile(join(root, 'base-environment.json'),
    selectInstalledLocalMaterializationEnvironment(installedRuntime,
      baseEnvironment, hostCapacityPolicy));
  if (withAcquired) {
    await writeFile(join(root, 'source-environment.json'), await readFile(join(repository,
      'adapters/host-node/fixtures/query-amount-environment.json')));
  }
  const runtimeEnv: NodeJS.ProcessEnv = {...env, PATH: `${dirname(process.execPath)}:/usr/bin:/bin`,
    ACTQL_TEST_INFER_SOURCE_ADOPTER: join(repository, 'scripts/fixtures/native-source-infer-adoption.mjs')};
  for (const name of ['MOON_HOME', 'ACTQL_LOCAL_SOURCE_PROFILE',
    'ACTQL_LOCAL_EFFECT_PROFILE', 'ACTQL_LOCAL_STATE_DIR']) delete runtimeEnv[name];
  const modeFailures: Error[] = [];
  for (const transport of ['local', 'http']) {
    const modes = recoveryOnly ? [] : cancellationOnly
      ? ['cancel', 'approval-stop-wait', 'approval-stop-cancel', 'approval-stop-replay'] : approvalOnly
      ? ['approval-wait', 'approval-approve', 'approval-replay',
        'approval-stop-wait', 'approval-stop-cancel', 'approval-stop-replay']
      : ['success', 'cancel', 'failure', 'metadata-poll', 'capture', 'replay',
        'approval-wait', 'approval-approve', 'approval-replay',
        'approval-stop-wait', 'approval-stop-cancel', 'approval-stop-replay'];
    if (!recoveryOnly && !approvalOnly) {
      modes.push('settled-cancel', 'settled-cancel-replay');
    }
    if (withAcquired) modes.push('capture-multi', 'replay-multi', 'capture-partial', 'replay-partial',
      'capture-unstarted', 'replay-unstarted',
      'decision-allow', 'decision-permit', 'decision-defer', 'decision-reject', 'decision-foreign', 'concurrent-capacity');
    if (transport === 'http' && (withAcquired || cancellationOnly)) {
      modes.push('concurrent-admission', 'concurrent-admission-replay',
        'concurrent-carrier-return', 'concurrent-carrier-replay');
    }
    const cases = modes.map(mode => [mode]);
    if (withAcquired) cases.push(['settled-cancel', 'duckdb'], ['settled-cancel-replay', 'duckdb']);
    for (const [mode, ...input] of cases) {
      try {
        console.log(run(process.execPath, ['packed-single-infer-adopted.mjs', mode, transport, ...input],
          {cwd: root, env: runtimeEnv, timeout: 120000}).trimEnd());
      } catch (cause) {
        modeFailures.push(new Error([transport, mode, ...input].join(' '), {cause}));
      }
    }
  }
  if (modeFailures.length !== 0) throw new AggregateError(modeFailures, 'Packed single INFER modes failed');
  if (!recoveryOnly) {
    const calls = (await readFile(join(root, 'provider-calls.jsonl'), 'utf8'))
      .trim().split('\n').map(line => JSON.parse(line));
    const expectedCalls = ['local', 'http'].flatMap(transport => {
      const modes = cancellationOnly ? ['cancel', 'approval-stop-cancel'] :
        approvalOnly ? ['approval-approve', 'approval-stop-cancel'] :
        ['success', 'cancel', 'failure', ...Array<string>(26).fill('metadata-poll'),
          'capture', 'approval-approve', 'approval-stop-cancel'];
      if (!approvalOnly) modes.push('settled-cancel');
      if (withAcquired) modes.push('capture-multi', 'capture-multi', 'capture-multi', 'capture-partial', 'replay-unstarted',
        'decision-allow', 'decision-permit', 'concurrent-capacity', 'concurrent-capacity');
      if (transport === 'http' && (withAcquired || cancellationOnly)) {
        modes.push('concurrent-admission', 'concurrent-carrier-return');
      }
      const expected = modes.map(mode => ({mode, transport}));
      // The DuckDB case records the verified provider input in the ledger.
      return withAcquired ? [...expected, {mode: 'settled-cancel', transport, input: 'urgent'}] : expected;
    });
    if (JSON.stringify(calls.map(({mode, transport, input}) => ({mode, transport, input}))) !==
        JSON.stringify(expectedCalls)) {
      throw new Error(`Unexpected provider dispatches: ${JSON.stringify(calls)}`);
    }
    for (const transport of ['local', 'http']) {
      if (approvalOnly || cancellationOnly) continue;
      for (const [mode, slots] of [['capture', 1], ['capture-multi', 3], ['capture-partial', 1]] as const) {
        const boundary = JSON.parse(await readFile(join(root,
          `${mode}-boundary-${transport}.json`), 'utf8'));
        if (boundary.calls !== slots || boundary.boundary !== 'infer_model_settlement_committed') {
          throw new Error(`${transport} ${mode}: capture process did not stop at its accepted boundary`);
        }
      }
    }
  }
  {
    // Reuse the source recovery harness unchanged. Every child imports only
    // this fresh installation's public exports; no checkout runtime can help.
    const files = [
      'adapters/host-node/model-resume-public.test.mjs',
      'scripts/fixtures/model-resume-public-process.mjs',
      'scripts/fixtures/packed-infer-http-peer.mjs',
      'scripts/fixtures/committed-model-settlement.fixture.mjs',
      'scripts/fixtures/model-custody-fixture.mjs',
      'scripts/fixtures/model-resource-cut.fixture.mjs',
      'scripts/fixtures/installed-infer-fixture.mjs',
      'scripts/fixtures/installed-acquired-infer-fixture.mjs',
      'scripts/test-execution-reporter.mjs',
      ...(!approvalOnly && !cancellationOnly ? [
        'scripts/fixtures/public-query-input.mjs',
        'scripts/fixtures/two-source-public-query.mjs',
        'scripts/fixtures/packed-query-journal.mjs',
        'adapters/host-node/fixtures/query-amount-environment.json',
      ] : []),
    ];
    for (const name of files) {
      await mkdir(dirname(join(root, name)), {recursive: true});
      await writeFile(join(root, name), await readFile(join(repository, name)));
    }
    const inputs = join(root, 'packed-model-recovery-inputs.json');
    await writeFile(inputs, JSON.stringify({scratch: root, preserveArtifacts: true,
      runtime: {client: '@actql/node', httpHost: '@actql/local-node/http-host',
        inferFixture: pathToFileURL(join(root, 'installed-infer-fixture.mjs')).href,
        providerFixture: pathToFileURL(join(root, 'model-provider-binding-fixture.mjs')).href,
        environment: join(root, 'base-environment.json'),
        sourceObserver: pathToFileURL(join(root, 'scripts/fixtures/two-source-public-query.mjs')).href,
        journalObserver: pathToFileURL(join(root, 'scripts/fixtures/packed-query-journal.mjs')).href,
        sourceEnvironment: join(root, 'adapters/host-node/fixtures/query-amount-environment.json'),
        duckdbPackage: join(root, 'node_modules/@actql/local-node/package.json')}}));
    const recoveryGroups = cancellationOnly ? [{name: 'cancellation',
      pattern: '^(?:public Model (local|https): (?:ordinary Local lets the owner cancel without run/cancel|cancelled preparation closes after the Host stops during cleanup|cancellation of a waiting Run fences all sends across restart|(?:before|after) COMMIT reply loss separates original cancellation from physical stop|original cancellation survives (?:before|after) final COMMIT reply loss|sent unknown retains original cancellation after (?:before|after) final COMMIT reply loss|cancellation retains a sent unknown across restart|cancellation after one saved response retains it and prevents later sends)|public Model: (?:cancellation cannot take over an unexpired Model resume lease|exactly one expired Model cancellation takeover can record reconciliation))$'}]
      : approvalOnly ? [{name: 'approval',
        pattern: '^public Model (local|https): cancellation retains a sent unknown across restart$'}]
      : [{name: 'Local and shared', pattern: '^public Model(?: local)?:'},
        {name: 'HTTPS', pattern: '^public Model https:'},
        {name: 'Source and Model', pattern: '^public Source and Model (local|https):'}];
    for (const {name, pattern} of recoveryGroups) {
      const args = nodeTestArguments(['--test-name-pattern', pattern,
        'adapters/host-node/model-resume-public.test.mjs']);
      // The external consumer owns its own copied reporter, not a source link.
      args[1] = '--test-reporter=' + pathToFileURL(join(root,
        'scripts/test-execution-reporter.mjs')).href;
      const start = performance.now();
      const stdout = run(process.execPath, args, {cwd: root,
        env: {...runtimeEnv, ACTQL_MODEL_ACCEPTANCE_INPUTS: inputs}, timeout: 360000});
      const checked = assertTestExecution('node', process.execPath, args,
        {status: 0, stdout});
      const {tests, passed} = checked.counts!;
      assert.equal(passed, tests, `${name}: all selected cases must pass without skipping`);
      console.log(stdout.trimEnd());
      console.log(`Packed Model recovery (${name}): ${passed} passed in ${((performance.now() - start) / 1000).toFixed(3)} s`);
    }
  }
  if (!recoveryOnly && !cancellationOnly) {
    // Reuse the existing independent approval fixture and the exact producer.
    // The child owns a separate external installation and verifies the same
    // clean revision and tarball digests; it never rebuilds or reads a runtime
    // from this checkout.
    console.log(run(process.execPath, ['scripts/test-packed-salesforce-source.mjs',
      '--model-approval-only', '--keep-artifacts'], {cwd: repository,
      env: {...env, ACTQL_PACKED_CLIENT_PACKAGES: root,
        ACTQL_TEST_NPM_CACHE: packedNpmCache(root)}, timeout: 360000}).trimEnd());
  }
});
