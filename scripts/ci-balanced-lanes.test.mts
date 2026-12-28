import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';
import {parse} from 'yaml';
import {parse as parseJavaScript} from 'acorn';
import {validatePackedPublicQueryArguments} from './packed-public-query-options.mjs';
import {portablePublicQueryPartCount} from './fixtures/public-query-cases.mjs';
import './packed-public-query-profile.test.mjs';

type WorkflowStep = {
  name?: string; id?: string; uses?: string; if?: string; run?: string;
  with?: Record<string, string>; env?: Record<string, string>;
  'timeout-minutes'?: number; 'continue-on-error'?: boolean;
};
type WorkflowJob = {needs: string[]; steps: WorkflowStep[]};
type PackedMatrix = {group: string[]; include?: Record<string, string>[]};
type PackedJob = WorkflowJob & {'timeout-minutes': number; 'continue-on-error'?: boolean;
  strategy: {'fail-fast': boolean; matrix: string}};
const workflow = parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8')) as {jobs: {'client-packed': PackedJob; 'client-packed-query-native': WorkflowJob; client: WorkflowJob}};
const job = workflow.jobs['client-packed'];
const matrixFor = (diagnosticJob = ''): PackedMatrix => runInNewContext(
  job.strategy.matrix.replace(/^\$\{\{\s*|\s*\}\}$/gu, ''),
  {inputs: {diagnostic_job: diagnosticJob}, fromJSON: JSON.parse}, {timeout: 100});
const ordinaryMatrix = matrixFor();
const condition = (expression: string | undefined, group: string, ready = true, diagnosticJob = ''): boolean => {
  assert.ok(expression);
  return runInNewContext(
  expression.replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/\.([a-z]+(?:-[a-z]+)+)/gu, "['$1']"), {
    inputs: {diagnostic_job: diagnosticJob},
    matrix: {group, ...matrixFor(diagnosticJob).include?.find(row => row.group === group)},
    cancelled: () => false, always: () => true,
    steps: new Proxy({}, {get: () => ({outcome: ready ? 'success' : 'failure',
      outputs: {'evidence-directory': '/owned'}})}),
  }, {timeout: 100});
};

test('packed CI parts refuse narrowing, duplicate parts and ambient selective campaigns', () => {
  const parts = Array.from({length: portablePublicQueryPartCount}, (_, index) => `portable-${index + 1}`);
  for (const part of ['portable', ...parts, 'native']) {
    assert.doesNotThrow(() => validatePackedPublicQueryArguments([`--ci-part=${part}`], {}));
    for (const extra of ['--quickstart-only', '--graph-native-only', '--ci-part=portable'])
      assert.throws(() => validatePackedPublicQueryArguments([`--ci-part=${part}`, extra], {}));
    assert.throws(() => validatePackedPublicQueryArguments([`--ci-part=${part}`], {ACTQL_TEST_ABS_ONLY: '1'}));
  }
  assert.throws(() => validatePackedPublicQueryArguments(['--ci-part=missing'], {}));
  const portable = job.steps.find(step => step.id === 'packed-query');
  const native = workflow.jobs['client-packed-query-native'].steps.find(step => step.id === 'packed-query-native');
  assert.ok(portable && native);
  assert.deepEqual(ordinaryMatrix.group, ['infer-single', 'infer', ...parts.map(part => `query-${part}`)]);
  assert.deepEqual(ordinaryMatrix.include?.map(row => row['query-part']), parts);
  assert.deepEqual(matrixFor('client-packed-infer'), {group: ['infer']});
  for (const part of parts) {
    assert.equal(condition(portable.if, `query-${part}`), true);
    assert.equal(condition(portable.if, `query-${part}`, false), false);
  }
  assert.ok(!condition(portable.if, 'infer'));
  assert.ok(!condition(portable.if, 'infer-single'));
});

test('each packed INFER check and its evidence run once in ordinary and diagnostic CI', () => {
  const checks = ['packed-infer', 'packed-infer-evaluation', 'packed-acquired-infer', 'packed-registered-external-provider'];
  for (const diagnostic of ['', 'client-packed-infer']) {
    const groups = matrixFor(diagnostic).group;
    for (const id of checks) {
      const index = job.steps.findIndex(step => step.id === id);
      const run = job.steps[index], upload = job.steps[index + 1];
      assert(run?.run && upload?.with?.name && upload.if?.includes('always()'), id);
      const owner = !diagnostic && id === 'packed-infer' ? 'infer-single' : 'infer';
      for (const step of [run, upload]) {
        assert.deepEqual(groups.filter(group => condition(step.if, group, true, diagnostic)), [owner], step.name);
      }
      assert.ok(!condition(run.if, owner, false, diagnostic), id);
    }
  }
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
    [['--ci-part=portable-4'], false], [['--ci-part=portable-5'], false], [['--ci-part=portable-6'], false],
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
  const portableStart = authored.indexOf("if (ciPart !== 'native' && portableExtras) {");
  const portableEnd = authored.indexOf('\nasync function exerciseNativeGraphSource', portableStart);
  assert(portableStart > 0 && portableEnd > portableStart);
  const portableOnly = authored.slice(portableStart, portableEnd);
  assert(portableOnly.includes("'missing-generated-asset.json'"));
  const start = source.indexOf("if (process.argv.includes('--graph-native-only')");
  const end = source.indexOf("if (process.argv.includes('--quickstart-only'))", start);
  assert(start > 0 && end > start);
  for (const [ciPart, args, expected] of ([
    ['native', [], ['install', 'prepare', false, 'native-model-capacity']], ['portable', [], []],
    [undefined, [], []], [undefined, ['--graph-native-only'], ['install', true]],
  ] as const)) {
    const calls: (string | boolean)[] = [];
    await runInNewContext(`(async () => { ${source.slice(start, end)} })()`, {
      process: {argv: args}, ciPart, assert,
      installDuckDB: async () => calls.push('install'),
      console: {log() {}}, root: '/original-install', runtimeEnvironment: {original: 'environment'},
      run: (_command: string, args: readonly string[], directory: string, environment: {original?: string}) => {
        assert.deepEqual(Array.from(args), ['acceptance.mjs', '--prepare-native-graph-fixture']);
        assert.equal(directory, '/original-install'); assert.equal(environment.original, 'environment');
        calls.push('prepare'); return '';
      },
      exerciseNativeGraphSource: async (value: boolean) => {
        calls.push(value);
        return '/admitted-native-remote';
      },
      exerciseNativeModelCapacity: async (binary: string) => {
        assert.equal(binary, '/admitted-native-remote');
        calls.push('native-model-capacity');
      },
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
