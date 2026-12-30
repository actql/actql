// Exercise only installed public exports in a directory outside the checkout.
import {spawnSync} from 'node:child_process';
import assert from 'node:assert/strict';
import {mkdir, readFile, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {assertTestExecution, nodeTestArguments} from './test-execution.mjs';
import {withPackedQueryEvidence} from './packed-query-evidence.mjs';
import {packClientPackages, packedClientPackage, packedNpmCache, pinnedDuckDBPackage} from './packed-client-packages.mjs';
import {readPackedLocalRuntime, stagePackedInferSourceObserver, stagePackedQueryJournal, stagePackedSingleInferFixtures} from './packed-fixture-support.mjs';
import {runPackedSingleInferCases} from './packed-single-infer-cases.mjs';
import {nativeLocalAdoptionRuntimeForTest} from './fixtures/native-local-adoption.mjs';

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
  const packages = ['client-wire', 'sdk', 'local-node', 'node'];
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
  await stagePackedSingleInferFixtures({repository, destination: root});
  if (withAcquired) {
    await writeFile(join(root, 'source-environment.json'), await readFile(join(repository,
      'adapters/host-node/fixtures/query-amount-environment.json')));
  }
  const runtimeEnv: NodeJS.ProcessEnv = {...env, PATH: `${dirname(process.execPath)}:/usr/bin:/bin`,
    ACTQL_TEST_INFER_SOURCE_ADOPTER: join(repository, 'scripts/fixtures/native-source-infer-adoption.mjs')};
  for (const name of ['MOON_HOME', 'ACTQL_LOCAL_SOURCE_PROFILE',
    'ACTQL_LOCAL_EFFECT_PROFILE', 'ACTQL_LOCAL_STATE_DIR']) delete runtimeEnv[name];
  const nativeRuntime = withAcquired
    ? await nativeLocalAdoptionRuntimeForTest((await readPackedLocalRuntime(root)).runtime) : undefined;
  const failures: Error[] = [];
  try {
    runPackedSingleInferCases({approvalOnly, cancellationOnly, recoveryOnly}, (transport, mode, ...input) => {
      console.log(run(process.execPath, ['packed-single-infer-adopted.mjs', mode, transport, ...input],
        {cwd: root, env: mode === 'replay-cli' ? {...runtimeEnv, ACTQL_NATIVE_LOCAL_RUNTIME: nativeRuntime}
          : runtimeEnv, timeout: 120000}).trimEnd());
    });
    if (!recoveryOnly) {
      const calls = (await readFile(join(root, 'provider-calls.jsonl'), 'utf8'))
        .trim().split('\n').map(line => JSON.parse(line));
      const expectedCalls = ['local', 'http'].flatMap(transport => {
        const modes = cancellationOnly ? ['cancel', 'approval-stop-cancel'] :
          approvalOnly ? ['approval-approve', 'approval-stop-cancel'] :
          ['success', 'cancel', 'failure', ...Array<string>(26).fill('metadata-poll'),
            'capture', 'approval-approve', 'approval-stop-cancel'];
        if (!approvalOnly) modes.push('settled-cancel');
        if (withAcquired) modes.push('capture-multi', 'capture-multi', 'capture-multi', 'capture-partial', 'replay-partial',
          'capture-unknown', 'replay-unknown', 'capture-first-unknown', ...Array<string>(3).fill('complete-first-owner'),
          'replay-unstarted', 'decision-allow', 'decision-permit',
          'concurrent-capacity', 'concurrent-capacity');
        if (transport === 'local' && withAcquired) modes.push('capture-cli');
        if (transport === 'http' && (withAcquired || cancellationOnly)) {
          modes.push('concurrent-admission', 'concurrent-carrier-return');
        }
        if (transport === 'http' && withAcquired) modes.push('model-during-body-receive');
        const expected = modes.flatMap(mode => mode === 'replay-partial'
          ? [{mode, transport, input: 'routine'}, {mode, transport, input: 'moderate'}]
          : mode === 'capture-unknown'
            ? [{mode, transport, input: 'urgent'}, {mode, transport, input: 'routine'}]
            : mode === 'replay-unknown' ? [{mode, transport, input: 'moderate'}]
            : [{mode, transport, ...(mode === 'capture-partial' || mode === 'capture-first-unknown'
              ? {input: 'urgent'} : {})}]);
        // The DuckDB case records the verified provider input in the ledger.
        return withAcquired ? [...expected, {mode: 'settled-cancel', transport, input: 'urgent'}] : expected;
      });
      if (JSON.stringify(calls.map(({mode, transport, input}) => ({mode, transport, input}))) !==
          JSON.stringify(expectedCalls)) {
        throw new Error(`Unexpected provider dispatches: ${JSON.stringify(calls)}`);
      }
      for (const transport of ['local', 'http']) {
        if (approvalOnly || cancellationOnly) continue;
        for (const [mode, calls, cut] of [['capture', 1, 'infer_model_settlement_committed'],
          ['capture-multi', 3, 'infer_model_settlement_committed'], ['capture-partial', 1, 'infer_model_settlement_committed'],
          ['capture-unknown', 2, 'provider_response_lost'],
          ['capture-first-unknown', 1, 'first_provider_response_lost']] as const) {
          const boundary = JSON.parse(await readFile(join(root,
            `${mode}-boundary-${transport}.json`), 'utf8'));
          if (boundary.calls !== calls || boundary.boundary !== cut) {
            throw new Error(`${transport} ${mode}: capture process did not stop at its expected boundary`);
          }
        }
      }
    }
  } catch (cause) {
    failures.push(new Error('Packed single INFER modes or provider evidence failed', {cause}));
  }
  {
    // Reuse the source recovery harness unchanged. Every child imports only
    // this fresh installation's public exports; no checkout runtime can help.
    // Its cases own fresh scratch directories and can run after a mode failure.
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
        'scripts/fixtures/committed-effect-approval.fixture.mjs',
        'adapters/host-node/fixtures/query-amount-environment.json',
        'adapters/store-local/local-sqlite-format.generated.mjs',
      ] : []),
    ];
    for (const name of files) {
      await mkdir(dirname(join(root, name)), {recursive: true});
      await writeFile(join(root, name), await readFile(join(repository, name)));
    }
    if (!approvalOnly && !cancellationOnly) {
      const destination = join(root, 'scripts', 'fixtures');
      await stagePackedInferSourceObserver({repository, destination});
      await stagePackedQueryJournal({repository, destination});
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
    // Node matches both the leaf title and its suite-qualified name. Keep
    // the concurrent signed claims together and exclude their parent from
    // the other selections. New titles fall into the complement.
    const local = '^public Model(?: local)?:';
    const https = '^public Model https:';
    const claims = 'signed Model claim recovery';
    const resumeOrCancel = String.raw`.*\b(?:resume|resumes|restart|reopening|recovers|cancellation|cancelled)\b`;
    const localResume = local + resumeOrCancel;
    const resume = https + resumeOrCancel;
    const recoveryGroups: {name: string; pattern: string; skip?: string}[] = cancellationOnly ? [{name: 'cancellation',
      pattern: '^(?:public Model (local|https): (?:terminal cancellation checks current run/cancel before returning the original receipt|cancellation of a waiting Run fences all sends across restart|original cancellation survives (?:before|after) final COMMIT reply loss|sent unknown retains original cancellation after (?:before|after) final COMMIT reply loss|cancellation retains a sent unknown across restart|cancellation after (?:one saved response retains it|two saved responses retains both) and prevents later sends)|public Model: (?:cancellation cannot take over an unexpired Model resume lease|exactly one expired Model cancellation takeover can record reconciliation))$'}]
      : approvalOnly ? [{name: 'approval',
        pattern: '^public Model (local|https): cancellation retains a sent unknown across restart$'}]
      : [...(recoveryOnly ? [{name: 'Local and shared', pattern: local}] : [
          {name: 'Local and shared resume and cancellation', pattern: localResume},
          {name: 'Local and shared other', pattern: local, skip: localResume},
        ]),
        ...(recoveryOnly ? [{name: 'HTTPS', pattern: https}] : [
          {name: 'HTTPS signed claims', pattern: `^${claims} public Model https:`},
          {name: 'HTTPS resume and cancellation', pattern: resume, skip: `^${claims}$`},
          {name: 'HTTPS other', pattern: https, skip: `^${claims}$|${resume}`},
        ]),
        {name: 'Source and Model', pattern: '^public Source and Model (local|https):'}];
    for (const {name, pattern, skip} of recoveryGroups) {
      const start = performance.now();
      const elapsed = () => ((performance.now() - start) / 1000).toFixed(3);
      try {
        const args = nodeTestArguments(['--test-name-pattern', pattern,
          ...(skip ? ['--test-skip-pattern', skip] : []),
          'adapters/host-node/model-resume-public.test.mjs']);
        // The external consumer owns its own copied reporter, not a source link.
        args[1] = '--test-reporter=' + pathToFileURL(join(root,
          'scripts/test-execution-reporter.mjs')).href;
        const stdout = run(process.execPath, args, {cwd: root,
          env: {...runtimeEnv, ACTQL_MODEL_ACCEPTANCE_INPUTS: inputs}, timeout: 360000});
        const checked = assertTestExecution('node', process.execPath, args,
          {status: 0, stdout});
        const {tests, passed} = checked.counts!;
        assert.equal(passed, tests, `${name}: all selected cases must pass without skipping`);
        console.log(stdout.trimEnd());
        console.log(`Packed Model recovery (${name}): ${passed} passed in ${elapsed()} s`);
      } catch (cause) {
        const failure = new Error(`Packed Model recovery (${name}) failed after ${elapsed()} s`, {cause});
        failures.push(failure);
        console.error(failure);
      }
    }
  }
  if (failures.length > 0) {
    throw new AggregateError(failures, 'Packed single INFER failed');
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
