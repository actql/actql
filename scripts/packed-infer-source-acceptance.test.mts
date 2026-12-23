// Orchestration controls only: no packages, Host, compiler or Provider execute.
import assert from 'node:assert/strict';
import {appendFileSync} from 'node:fs';
import {mkdir, mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {expectedColumns, sourceCases} from './fixtures/infer-source-expectation.mjs';
import {exercisePackedInferSource} from './packed-infer-source-acceptance.mjs';

// Independent literal inventories, never read from the selected fixture map.
const fullPositiveCases = [
  'default-keep', 'wildcard-keep', 'omitted-item-key', 'historical-key',
  'historical-key-frozen', 'historical-key-original-rename',
  'historical-key-composite', 'literal-input', 'expression-input', 'minimal',
  'folded-input', 'quoted-input', 'keep', 'keep-filter', 'folded-filter',
  'folded-projection', 'folded-key', 'folded-empty', 'nullable-keep', 'empty',
  'provider-error', 'provider-error-folded', 'provider-error-projection',
  'guard-distinct', 'guard-nonnull',
];
const fullRefusalCases = [
  'historical-key-hidden-lookup', 'historical-key-label-collision',
  'omitted-key-unproven', 'omitted-key-ambiguous', 'unknown-input',
  'duplicate-input', 'unknown-member', 'folded-unproven-key', 'dropped-input',
  'old-alias', 'unproven-key', 'name-collision',
];
const fullRuntimeRefusalCases = ['guard-duplicate', 'guard-null'];
const fullCaptureCases = ['minimal', 'historical-key-frozen'];
const sourceSha = '1111111111111111111111111111111111111111';
const commonConnectionSha = 'f9e6dbe36d263ef7baf4799646a1c53ebca47df9';

function expectedSelection(inputFieldsOnly: boolean) {
  return inputFieldsOnly ? {
    positiveCases: ['minimal', 'folded-input', 'quoted-input'],
    refusalCases: ['unknown-input', 'duplicate-input'],
    runtimeRefusalCases: [],
    terminalFailureCases: [],
    captureCases: ['minimal'],
  } : {
    positiveCases: fullPositiveCases,
    refusalCases: fullRefusalCases,
    runtimeRefusalCases: fullRuntimeRefusalCases,
    terminalFailureCases: ['provider-error', 'host-infer-items', 'token-budget', 'file-token-budget'],
    captureCases: fullCaptureCases,
  };
}

type Selection = ReturnType<typeof expectedSelection>;

function expectedCommands(selection: Selection, inputFieldsOnly: boolean) {
  return ['local', 'remote'].flatMap(transport => [
    ...selection.positiveCases.map(name => [transport, 'success', name]),
    ...selection.refusalCases.map(name => [transport, 'refusal', name]),
    ...selection.runtimeRefusalCases.map(name => [transport, 'runtime-refusal', name]),
    ...selection.terminalFailureCases.flatMap(name => [
      [transport, 'terminal-failure', name], [transport, 'terminal-reread', name],
    ]),
    ...(inputFieldsOnly ? [] : [
      ...['success', 'file-reread', 'cancel', 'cancel-reread'].map(phase => [transport, phase, 'file-minimal']),
      ...(transport === 'local' ? [
        ['local', 'settled-cancel', 'file-minimal'],
        ['local', 'settled-cancel-reread', 'file-minimal'],
      ] : []),
    ]),
    ...selection.captureCases.flatMap(name => [
      [transport, 'capture', name], [transport, 'replay', name],
    ]),
  ]);
}

function expectedProviderCalls(selection: Selection, inputFieldsOnly: boolean) {
  return ['local', 'remote'].flatMap(transport => [
    ...selection.positiveCases
      .filter(name => !['empty', 'folded-empty'].includes(name))
      .map(name => `${transport}:success:${name}`),
    ...(inputFieldsOnly ? [] : [
      `${transport}:terminal-failure:provider-error`, `${transport}:terminal-failure:token-budget`,
      `${transport}:terminal-failure:file-token-budget`,
      `${transport}:success:file-minimal`, `${transport}:cancel:file-minimal`,
      ...(transport === 'local' ? ['local:settled-cancel:file-minimal'] : []),
    ]),
    ...selection.captureCases.map(name => `${transport}:capture:${name}`),
  ]);
}

async function fixture(t: TestContext, inputFieldsOnly: boolean, failAt?: string) {
  const base = await mkdtemp(join(tmpdir(), 'actql-infer-orchestration-'));
  t.after(() => rm(base, {recursive: true, force: true}));
  const root = join(base, 'installed');
  const directory = join(base, 'evidence');
  await mkdir(root);
  await mkdir(directory);
  const callPath = join(root, 'source-provider-calls.jsonl');
  await writeFile(callPath, '');
  const environment = Object.freeze({ACTQL_ORCHESTRATION_CONTROL: 'not-runtime'});
  const selection = expectedSelection(inputFieldsOnly);
  const commands = expectedCommands(selection, inputFieldsOnly);
  const providerCalls = expectedProviderCalls(selection, inputFieldsOnly);
  const calls: string[][] = [];
  const messages: string[] = [];
  t.mock.method(console, 'log', (value: string) => messages.push(value));
  const failure = new Error('IndependentlyAuthoredInferCommandFailure');
  const options: Parameters<typeof exercisePackedInferSource>[0] = {
    root, directory, environment, sourceSha, inputFieldsOnly,
    run(command, args, cwd, env, timeout) {
      assert.equal(command, process.execPath);
      assert.deepEqual(args, ['packed-infer-source.mjs', ...commands[calls.length]]);
      assert.equal(cwd, root);
      assert.equal(env, environment, 'pass the original selected environment');
      assert.equal(timeout, 120_000, 'retain the existing per-process bound');
      const selected = args.slice(1);
      calls.push(selected);
      if (failAt !== undefined && selected.join(':') === failAt) throw failure;
      const [transport, phase, caseName] = selected;
      if (providerCalls.includes(selected.join(':'))) {
        appendFileSync(callPath, JSON.stringify({transport, phase, caseName}) + '\n');
      }
      return 'orchestration-only control\n';
    },
  };
  return {options, selection, commands, providerCalls, calls, messages, failure,
    provenance: async () => JSON.parse(await readFile(
      join(directory, 'infer-source-provenance.json'), 'utf8'))};
}

for (const inputFieldsOnly of [false, true]) {
  test(`INFER orchestration pins the ${inputFieldsOnly ? 'input-fields' : 'full'} cohort without runtime execution`, async t => {
    const f = await fixture(t, inputFieldsOnly);
    await exercisePackedInferSource(f.options);
    assert.deepEqual(f.calls, f.commands);
    assert.equal(f.calls.length, inputFieldsOnly ? 14 : 112);
    assert.equal(f.providerCalls.length, inputFieldsOnly ? 8 : 61);
    assert.deepEqual(await f.provenance(), {
      sourceSha, commonConnectionSha, ...f.selection,
    });
    assert.equal(f.messages.length, f.commands.length + 1);
    assert.deepEqual(JSON.parse(f.messages.at(-1)!), {
      sourceSha, acceptance: 'source-infer', transports: ['local', 'remote'],
      ...f.selection, calls: f.providerCalls,
    });
  });
}

for (const failAt of [
  'local:refusal:historical-key-hidden-lookup',
  'local:runtime-refusal:guard-duplicate',
  'local:terminal-reread:provider-error',
  'local:capture:historical-key-frozen',
  'local:replay:historical-key-frozen',
]) {
  test(`INFER orchestration preserves command failure at ${failAt}`, async t => {
    const f = await fixture(t, false, failAt);
    await assert.rejects(exercisePackedInferSource(f.options), error => error === f.failure);
    const failedIndex = f.commands.findIndex(command => command.join(':') === failAt);
    assert.notEqual(failedIndex, -1);
    assert.deepEqual(f.calls, f.commands.slice(0, failedIndex + 1));
    assert.equal(f.messages.length, failedIndex, 'no success summary or later command after failure');
    assert.deepEqual(await f.provenance(), {
      sourceSha, commonConnectionSha, ...f.selection,
    });
  });
}

test('Source INFER strict property filters refine only the compared original receiver', () => {
  // A TRUE equality on value.risk excludes a NULL value receiver; it proves
  // nothing about the unrelated nullable reason member. This is the same
  // Object-path rule exercised by relation_typing/property_filter_refinement_test.
  const filteredColumns = [
    {name: 'id', contract: {type: 'string', nullable: false, max_utf8_bytes: 8}},
    {name: 'note', contract: {type: 'string', nullable: false, max_utf8_bytes: 6}},
    {name: 'assessment', contract: {
      type: 'object', nullable: false, additional_properties: false, fields: {
        input_key: {type: 'object', nullable: false,
          additional_properties: false, fields: {
            id: {type: 'string', nullable: false, max_utf8_bytes: 8},
          }},
        outcome: {type: 'string', nullable: false},
        value: {type: 'object', nullable: false, additional_properties: false,
          fields: {reason: {type: 'string', nullable: true},
            risk: {type: 'string', nullable: false}}},
      },
    }},
  ];
  for (const name of ['keep-filter', 'folded-filter'] as const) {
    assert.match(sourceCases[name].source,
      /WHERE assessment\.outcome = 'ok' AND assessment\.value\.risk = 'high'$/iu);
    assert.deepEqual(sourceCases[name].columns, filteredColumns);
    assert.deepEqual(sourceCases[name].rows, sourceCases.keep.rows);
    assert.equal(sourceCases[name].calls, 1);
  }
  // The proof belongs to those predicates, not the ModelTask's output type.
  for (const name of ['keep', 'default-keep', 'nullable-keep', 'empty'] as const) {
    const assessment = sourceCases[name].columns.find(column =>
      column.name === 'assessment') as (typeof expectedColumns)[number];
    const value = assessment.contract.fields.value;
    assert.equal(value.nullable, true);
    assert.equal(value.fields.reason.nullable, true);
  }
});
