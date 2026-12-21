import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import test from 'node:test';
import type {BlockStatement, Expression, IfStatement, Statement} from 'acorn';
import {openNativeGraphSourceHost} from './fixtures/native-graph-source-host.mjs';
import {graphRemainingOperationInputs, graphRemainingOperationCohortInputs}
  from './fixtures/graph-remaining-operation-inputs.mjs';
import {graphGraftSourceSuccesses, graphGraftSourceRefusals,
  graphGraftSourceExecutionFailures} from './fixtures/graph-graft-source-input.mjs';
import {graphReachSourceSuccesses, graphReachSourceRefusals}
  from './fixtures/graph-reach-source-input.mjs';
import {graphShortestSourceSuccesses, graphShortestSourceRefusals}
  from './fixtures/graph-shortest-source-input.mjs';
import {graphMeanSourceOracles, graphMeanSourceRefusals}
  from './fixtures/graph-mean-source-input.mjs';

test('combined Graph selection retains all original independent oracles exactly once', () => {
  for (const [kind, families, expectedCount] of [
    ['successes', [graphGraftSourceSuccesses, graphReachSourceSuccesses,
      graphShortestSourceSuccesses, graphMeanSourceOracles], 27],
    ['refusals', [graphGraftSourceRefusals, graphReachSourceRefusals,
      graphShortestSourceRefusals, graphMeanSourceRefusals], 16],
    ['executionFailures', [graphGraftSourceExecutionFailures], 1],
  ] as const) {
    const actual = graphRemainingOperationInputs[kind];
    assert.equal(actual.length, expectedCount);
    assert.equal(new Set(actual.map(item => item.name)).size, expectedCount);
    for (const [index, expected] of families.flat().entries()) {
      assert.equal(actual[index], expected, `${kind} retains the authored oracle`);
    }
  }
});

test('each Graph operation has independent JSON and AQL fresh-process boundaries', () => {
  const groups = graphRemainingOperationCohortInputs(graphRemainingOperationInputs);
  assert.deepEqual(groups.map(group => [group.successes.length,
    group.executionFailures.length, group.refusals.length]),
  [[5, 1, 4], [9, 0, 4], [7, 0, 5], [6, 0, 3]]);
  assert.deepEqual(groups.map(group => {
    const first = group.successes[0], last = group.successes.at(-1);
    assert.ok(first && last);
    return [first.name, last.name];
  }), [
    ['graph-graft-independent-json-two-consumers', 'graph-graft-terminal-query'],
    ['graph-reach-json-raw-identity-two-consumers', 'graph-reach-aql-connected-in'],
    ['graph-shortest-json-zero-hop-two-consumers', 'graph-shortest-aql-weighted-parallel-edges'],
    ['graph-mean-json-explicit-repeated-samples-two-consumers', 'graph-mean-aql-asymmetric-ordered-samples'],
  ]);
  for (const kind of ['successes', 'executionFailures', 'refusals'] as const) {
    const flattened = groups.flatMap(group => group[kind]);
    for (const [index, expected] of graphRemainingOperationInputs[kind].entries()) {
      assert.equal(flattened[index], expected, 'cohort grouping retains oracle identity');
    }
  }
});

test('Graph operation cohorts cannot silently drop unknown fixtures or a family', () => {
  assert.throws(() => graphRemainingOperationCohortInputs({
    ...graphRemainingOperationInputs,
    refusals: [...graphRemainingOperationInputs.refusals, {name: 'unknown-operation'}],
  }), /preserve every refusals fixture/);
  assert.throws(() => graphRemainingOperationCohortInputs({
    ...graphRemainingOperationInputs,
    successes: graphRemainingOperationInputs.successes.filter(item =>
      !item.name.startsWith('graph-mean-')),
  }), /Every Graph operation/);
});

test('combined Graph selection stays narrow and rereads after both producers exit', async () => {
  const driver = await readFile(new URL('./test-packed-public-query.mjs', import.meta.url), 'utf8');
  const flag = "'--graph-remaining-operations-only'";
  const narrow = driver.slice(driver.indexOf('const narrowPublicQuery ='),
    driver.indexOf('.includes(flag));', driver.indexOf('const narrowPublicQuery =')));
  assert.ok(narrow.includes(flag));
  assert.ok(driver.includes("runtimeEnvironment.ACTQL_TEST_GRAPH_REMAINING_OPERATIONS_ONLY = '1'"));
  assert.ok(driver.includes("['scripts/fixtures/graph-remaining-operation-inputs.mjs', 'graph-remaining-operation-inputs.mjs']"));
  const source = driver.indexOf("['packed-query-transports.mjs']");
  const {parse} = await import('acorn');
  const syntax = parse(driver, {sourceType: 'module', ecmaVersion: 'latest'});
  const branches: (IfStatement & {consequent: BlockStatement})[] = [];
  const isRetainedReread = (statement: Statement) => {
    if (statement.type !== 'ExpressionStatement' || statement.expression.type !== 'AwaitExpression') return false;
    const call = statement.expression.argument;
    if (call.type !== 'CallExpression' || call.callee.type !== 'Identifier' ||
        call.callee.name !== 'exerciseRetainedQueryRestart' || call.arguments.length !== 1) return false;
    const environment = call.arguments[0];
    if (environment.type !== 'ObjectExpression' || environment.properties.length !== 1) return false;
    const setting = environment.properties[0];
    return setting.type === 'Property' && !setting.computed && setting.kind === 'init' &&
      setting.key.type === 'Identifier' && setting.key.name === 'ACTQL_TEST_RETAINED_COHORT_ONLY' &&
      setting.value.type === 'Literal' && setting.value.value === '1';
  };
  const visit = (node: unknown) => {
    if (node === null || typeof node !== 'object') return;
    if ('type' in node && node.type === 'IfStatement') {
      const candidate = node as IfStatement;
      if (candidate.consequent.type === 'BlockStatement' &&
          driver.slice(candidate.test.start, candidate.test.end).includes(flag) &&
          candidate.consequent.body.some(isRetainedReread)) {
        branches.push(candidate as IfStatement & {consequent: BlockStatement});
      }
    }
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(visit);
      else if (value !== null && typeof value === 'object') visit(value);
    }
  };
  visit(syntax);
  assert.equal(branches.length, 1, 'one combined branch owns the cold Graph reread');
  const [branch] = branches;
  const modes: unknown[] = [];
  const readModes = (node: Expression) => {
    if (node.type === 'LogicalExpression') {
      assert.equal(node.operator, '||', 'each selected narrow mode independently reaches restart');
      readModes(node.left); readModes(node.right);
      return;
    }
    assert.equal(node.type, 'CallExpression');
    assert.equal(driver.slice(node.callee.start, node.callee.end), 'process.argv.includes');
    assert.equal(node.arguments.length, 1);
    assert.equal(node.arguments[0].type, 'Literal');
    modes.push(node.arguments[0].value);
  };
  readModes(branch.test);
  assert.ok(modes.includes('--graph-graft-only'));
  assert.ok(modes.includes('--graph-remaining-operations-only'));
  assert.ok(modes.includes('--calendar-only'));
  const end = driver.indexOf("if (process.argv.includes('--source-graph-member-only'))", branch.end);
  assert.ok(source >= 0 && branch.start > source && end >= branch.end);
  const first = branch.consequent.body[0];
  assert.equal(first.type, 'ExpressionStatement');
  assert.equal(first.expression.type, 'AwaitExpression');
  assert.ok(isRetainedReread(first), 'the first action rereads this retained cohort');
  const last = branch.consequent.body.at(-1);
  assert.ok(last);
  assert.equal(last.type, 'ReturnStatement');
  assert.equal(last.argument, null, 'cold reread completes before returning from this narrow mode');
  const corpus = await readFile(new URL('./fixtures/packed-public-query.mjs', import.meta.url), 'utf8');
  assert.ok(corpus.includes('graphRemainingOperationsOnly ? graphRemainingOperationInputs'));
  assert.match(corpus, /graphRemainingOperationCohortInputs\(profile.inputs\)\.flatMap\(\(?publicQueryCohorts\)?\)/u);
  assert.ok(corpus.includes('expectedSampleNames, acceptedRuns: cohortRunCount(cohort), guardSourceIo, samples: []'));
  assert.ok(corpus.includes('cohort.samples.map(sample => sample.source.name), cohort.expectedSampleNames'));
  const reader = await readFile(new URL('./fixtures/string-values-restart.mts', import.meta.url), 'utf8');
  assert.ok(reader.includes('cohort.samples.map(sample => sample.source.name), cohort.expectedSampleNames'));
  assert.ok(corpus.includes('index === 0 || index === cohort.successes.length - 1 || sourceFreeColdNames.has(item.name)'));
  assert.ok(corpus.includes('inputStageResultOnly || typedSubscriptOnly || graphRemainingOperationsOnly'));
  assert.ok(corpus.includes('assert.equal(starts.length, cohortRunCount(cohort)'));
  assert.ok(reader.includes('withPackedAdoptedQueryHost(cohort.mode, cohort.directory, cohort.realization'));
  assert.ok(reader.includes("if (event === 'physical_start_reserved') physicalDispatches.push(event)"));
  assert.ok(reader.includes('assert.equal(physicalDispatches.length, beforePhysical'));
});

test('adopted Graph cohorts lend the same scoped Account and physical observer', async () => {
  const observeDispatch = () => {};
  let saved: Uint8Array | undefined;
  await openNativeGraphSourceHost({
    sourceOnly: true, installation: 'installation', stateDirectory: 'recorded-state',
    cases: [{results: {nodes: {}, answer: {}}}], observeDispatch,
  }, async ({directory, authorization, authenticate}) => {
    assert.equal(directory, 'recorded-state');
    assert.ok(saved);
    assert.deepEqual(authorization.currentAccount('operator'), saved);
    assert.equal(authorization.currentAccount('foreign'), undefined);
    assert.equal(await authenticate('Bearer fixture-token'), 'operator');
    assert.equal(await authenticate('Bearer foreign'), undefined);
    assert.equal(authorization.observe, observeDispatch);
  }, {
    async adopt(installation, directory, _capacity, names, accountBytes) {
      assert.equal(installation, 'installation');
      assert.equal(directory, 'recorded-state');
      assert.deepEqual(names, ['answer', 'nodes']);
      saved = accountBytes;
      const account = JSON.parse(Buffer.from(accountBytes).toString('utf8'));
      const scope = {outcome: 'allow', principal: {any_of: ['operator']},
        connection: {any_of: ['cli']}, exclusions: []};
      assert.deepEqual(account.entries, [
        {...scope, entry_id: 'publish', resource: {any_of: ['run']}, operation: {any_of: ['publish', 'submit']}},
        {...scope, entry_id: 'read-original', resource: {any_of: ['result/answer', 'result/nodes', 'run']},
          operation: {any_of: ['read']}},
        {...scope, entry_id: 'request-original', resource: {any_of: ['source-free-values']}, operation: {any_of: ['write']}},
      ]);
    },
  });
});
