import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';
import {parse} from 'yaml';
import {parse as parseJavaScript} from 'acorn';
import {validatePackedPublicQueryArguments} from './packed-public-query-options.mjs';
import {tablePublicTestGroups} from './table-public-acceptance-cases.mjs';
import './packed-public-query-profile.test.mjs';

type WorkflowStep = {
  name?: string; id?: string; uses?: string; if?: string; run?: string;
  with?: Record<string, string>; env?: Record<string, string>;
  'timeout-minutes'?: number; 'continue-on-error'?: boolean;
};
type WorkflowJob = {needs: string[]; steps: WorkflowStep[]};
type PackedJob = WorkflowJob & {'timeout-minutes': number; 'continue-on-error'?: boolean;
  strategy: {'fail-fast': boolean; matrix: {group: string[]; include: Record<string, string>[]}}};
const workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')) as {jobs: {'client-packed': PackedJob; 'client-packed-query-native': WorkflowJob; client: WorkflowJob}};
const job = workflow.jobs['client-packed'];
const condition = (expression: string | undefined, group: string, ready = true): boolean => {
  assert.ok(expression);
  return runInNewContext(
  expression.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/\.([a-z]+(?:-[a-z]+)+)/gu, "['$1']"), {
    matrix: {group}, cancelled: () => false, always: () => true,
    steps: new Proxy({}, {get: () => ({outcome: ready ? 'success' : 'failure',
      outputs: {'evidence-directory': '/owned'}})}),
  }, {timeout: 100});
};

test('packed Table Source inventory requires private locked Python and the same-run packages', () => {
  const prepare = job.steps.find(step => step.id === 'table-python');
  const accept = job.steps.find(step => step.id === 'packed-table-source');
  const report = job.steps.find(step => step.id === 'packed-table-source-summary');
  assert.ok(prepare); assert.ok(accept); assert.ok(report);
  for (const step of [prepare, accept, report]) {
    assert.equal(step['continue-on-error'], undefined);
    assert.equal(step['timeout-minutes'], undefined);
  }
  const evaluate = (step: WorkflowStep, {group = 'connectors', inputs = 'success', python = 'success',
    accepted = 'success', cancelled = false} = {}): boolean => {
    assert.ok(step.if);
    return runInNewContext(
    step.if.replace(/^\$\{\{\s*|\s*\}\}$/gu, '').replace(/\.([a-z]+(?:-[a-z]+)+)/gu, "['$1']"), {
      matrix: {group}, cancelled: () => cancelled, always: () => true, success: () => false,
      steps: {'client-inputs': {outcome: inputs}, 'table-python': {outcome: python},
        'packed-table-source': {outcome: accepted}, unrelated: {outcome: 'failure'}},
    }, {timeout: 100});
  };
  assert.equal(evaluate(prepare), true); assert.equal(evaluate(accept), true);
  for (const group of job.strategy.matrix.group.filter(group => group !== 'connectors')) {
    assert.equal(evaluate(prepare, {group}), false);
    assert.equal(evaluate(accept, {group}), false);
    assert.equal(evaluate(report, {group, accepted: 'failure'}), false);
  }
  for (const inputs of ['failure', 'cancelled', 'skipped', undefined]) {
    assert.equal(evaluate(prepare, {inputs: inputs ?? 'missing'}), false);
    assert.equal(evaluate(accept, {inputs: inputs ?? 'missing'}), false);
  }
  for (const python of ['failure', 'cancelled', 'skipped', 'missing'])
    assert.equal(evaluate(accept, {python}), false);
  assert.equal(evaluate(prepare, {cancelled: true}), false);
  assert.equal(evaluate(accept, {cancelled: true}), false);
  assert.equal(evaluate(report), false);
  assert.equal(evaluate(report, {python: 'failure', accepted: 'skipped'}), true);
  assert.equal(evaluate(report, {accepted: 'failure'}), true);
  const groups = tablePublicTestGroups(accept.env!.ACTQL_TABLE_CASE_GROUP);
  assert.equal(groups.length, 1); assert.equal(groups[0].expected, 1);
  const syntax = parseJavaScript(readFileSync(new URL('../adapters/host-node/table-public-commit.test.mjs',
    import.meta.url), 'utf8'), {ecmaVersion: 'latest', sourceType: 'module'});
  const names = syntax.body.flatMap(node => {
    if (node.type !== 'ExpressionStatement' || node.expression.type !== 'CallExpression' ||
        node.expression.callee.type !== 'Identifier' || node.expression.callee.name !== 'test') return [];
    const [first] = node.expression.arguments;
    return first?.type === 'Literal' && typeof first.value === 'string' ? [first.value] : [];
  });
  assert.deepEqual(names.filter(name => new RegExp(groups[0].pattern, 'u').test(name)),
    ['Table public129 Source views read real rows and retain SAME Saved after cold first-close']);
});

test('packed CI parts refuse narrowing, duplicate parts and ambient selective campaigns', () => {
  for (const part of ['portable', 'portable-1', 'portable-2', 'portable-3', 'native']) {
    assert.doesNotThrow(() => validatePackedPublicQueryArguments([`--ci-part=${part}`], {}));
    for (const extra of ['--quickstart-only', '--graph-native-only', '--ci-part=portable'])
      assert.throws(() => validatePackedPublicQueryArguments([`--ci-part=${part}`, extra], {}));
    assert.throws(() => validatePackedPublicQueryArguments([`--ci-part=${part}`], {ACTQL_TEST_ABS_ONLY: '1'}));
  }
  assert.throws(() => validatePackedPublicQueryArguments(['--ci-part=missing'], {}));
  const portable = job.steps.find(step => step.id === 'packed-query');
  const native = workflow.jobs['client-packed-query-native'].steps.find(step => step.id === 'packed-query-native');
  assert.ok(native);
});

test('portable and Native packed parts preserve both original complete campaigns', async () => {
  const source = readFileSync(new URL('./test-packed-public-query.mjs', import.meta.url), 'utf8');
  const syntax = parseJavaScript(source, {ecmaVersion: 'latest', sourceType: 'module'});
  const selectionNames = ['unionBudgetOnly', 'ciPart', 'portablePart', 'portableExtras'];
  const selection = syntax.body.flatMap(node => {
    if (node.type !== 'VariableDeclaration' || node.declarations.length !== 1) return [];
    const id = node.declarations[0].id;
    return id.type === 'Identifier' && selectionNames.includes(id.name) ? [{node, name: id.name}] : [];
  });
  assert.deepEqual(selection.map(value => value.name), selectionNames);
  const [campaign] = syntax.body.flatMap(node => {
    if (node.type !== 'ExpressionStatement' || node.expression.type !== 'AwaitExpression') return [];
    const call = node.expression.argument;
    return call.type === 'CallExpression' && call.callee.type === 'Identifier' &&
      call.callee.name === 'withPackedQueryEvidence' ? [call] : [];
  });
  assert(campaign);
  const callback = campaign.arguments.at(-1);
  assert.ok(callback?.type === 'ArrowFunctionExpression' && callback.body.type === 'BlockStatement');
  const controls = callback.body.body.filter(node =>
    node.type === 'IfStatement' && source.slice(node.start, node.end)
      .includes('scripts/analytic-offset-profiles.test.mjs'));
  assert.equal(controls.length, 1);
  const controlSource = [...selection.map(value => value.node), controls[0]].map(node => source.slice(node.start, node.end)).join('\n');
  const expectedControls = ['--test', 'scripts/analytic-offset-profiles.test.mjs',
    'scripts/boolean-cast-source-input.test.mjs', 'scripts/analytic-output-scope-source-input.test.mjs',
    'scripts/optional-output-as-source-input.test.mjs',
    'scripts/distinct-join-order-source-input.test.mjs', 'scripts/graph-difference-source-input.test.mjs',
    'scripts/graph-relation-join-source-input.test.mjs', 'scripts/public-query-profiles.test.mjs',
    'scripts/packed-query-transports.test.mjs', 'scripts/graph-argument-check.test.mjs',
    'scripts/graph-argument-origin-literals.test.mjs'];
  for (const [args, selected] of ([
    [[], true], [['--ci-part=portable'], true], [['--ci-part=portable-1'], true],
    [['--ci-part=portable-2'], false], [['--ci-part=portable-3'], false],
    [['--ci-part=native'], false], [['--union-budget-only'], false],
  ] as const)) {
    validatePackedPublicQueryArguments(args, {});
    const calls: {command: string; files: string[]; directory: string}[] = [];
    runInNewContext(controlSource, {
      process: {argv: ['node', 'driver.mjs', ...args], execPath: '/pinned/node'},
      repository: '/original-source', console: {log() {}},
      run: (command: string, files: readonly string[], directory: string) => {
        calls.push({command, files: Array.from(files), directory}); return '';
      },
    }, {timeout: 100});
    assert.deepEqual(calls, selected ? [{command: '/pinned/node', files: expectedControls,
      directory: '/original-source'}] : [], `Portable control ownership: ${JSON.stringify(args)}`);
  }
  const authored = readFileSync(new URL('./test-packed-public-query.mts', import.meta.url), 'utf8');
  const portableStart = authored.indexOf("if (ciPart !== 'native' && portableExtras) {\nconsole.log(run('bash'");
  const portableEnd = authored.indexOf('\nasync function exerciseNativeGraphSource', portableStart);
  assert(portableStart > 0 && portableEnd > portableStart);
  const portableOnly = authored.slice(portableStart, portableEnd);
  assert(portableOnly.includes('quickstart.run'));
  assert(portableOnly.includes("['readme-acceptance.mjs']"));
  assert(portableOnly.includes("'missing-generated-asset.json'"));
  const start = source.indexOf("if (process.argv.includes('--graph-native-only')");
  const end = source.indexOf("if (process.argv.includes('--quickstart-only'))", start);
  assert(start > 0 && end > start);
  for (const [ciPart, args, expected] of ([
    ['native', [], ['install', 'prepare', false]], ['portable', [], []],
    [undefined, [], []], [undefined, ['--graph-native-only'], ['install', true]],
  ] as const)) {
    const calls: (string | boolean)[] = [];
    await runInNewContext(`(async () => { ${source.slice(start, end)} })()`, {
      process: {argv: args}, ciPart,
      installDuckDB: async () => calls.push('install'),
      console: {log() {}}, root: '/original-install', runtimeEnvironment: {original: 'environment'},
      run: (_command: string, args: readonly string[], directory: string, environment: {original?: string}) => {
        assert.deepEqual(Array.from(args), ['acceptance.mjs', '--prepare-native-graph-fixture']);
        assert.equal(directory, '/original-install'); assert.equal(environment.original, 'environment');
        calls.push('prepare'); return '';
      },
      exerciseNativeGraphSource: async (value: boolean) => calls.push(value),
    });
    assert.deepEqual(calls, expected);
  }
  const tail = source.slice(source.lastIndexOf("if (!portableCi)"), source.lastIndexOf('});'));
  for (const [ciPart, expected] of [['portable', 0], ['native', 1], [undefined, 1]]) {
    let calls = 0;
    await runInNewContext(`(async () => { ${tail} })()`, {ciPart, portableCi: ciPart === 'portable', exerciseNativeGraphSource: async () => calls++});
    assert.equal(calls, expected);
  }
  assert(source.includes("ACTQL_TEST_QUERY_EXPECT_FULL_CORPUS: process.argv.some(flag => flag.endsWith('-only')) ? '0' : '1'"));
});
