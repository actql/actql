import assert from 'node:assert/strict';
import {build} from 'esbuild';
import test from 'node:test';
import {buildFiniteRuntime} from './build.mjs';
import {checkWorkersArtifact} from './artifact.mjs';
import {createTestRuntime} from './runtime.mjs';
import {finiteOriginalMaterials} from './finite-runtime-fixture.mjs';
import type {createWorkersFiniteRuntime} from './finite-runtime.mjs';
import type {runtimeCore} from '../host-common/runtime-core.mjs';
import {finiteExpressionConfiguration, finiteExpressionInput, finiteCountDocument,
  finiteNumericProfileCid} from '../../packages/run-host-core/fixtures/finite-expression.mjs';
import {admitEnvironment, compileTasks, issueAllowedTaskRun, issueTaskRunDefinition,
  issueTaskRunMaterials, prepare, privateRunDefinition, taskExecutionShape} from '../../packages/run-host-core/index.mjs';
import {crossJoinDocument, crossJoinLogicalResultCid, crossJoinRows,
  groupedJoinDocument, groupedJoinLogicalResultCid, groupedJoinRows,
  valuesDeriveDocument, valuesDeriveLogicalResultCid, valuesDeriveRows} from '../../scripts/fixtures/native-workerd-relations.mjs';

type RuntimeFactory = typeof createWorkersFiniteRuntime;
type OriginalMaterials = ReturnType<typeof finiteOriginalMaterials>;
type ExportControl = ReturnType<typeof runtimeCore>['outputExportControl'];
const limits = {
  maxResultFields: 10, maxResultMappingWork: 10000, maxResultOrderWork: 10000,
  maxResultWorkspaceEntries: 1000, maxRows: 100, maxValueNodes: 10000,
  maxValueTextBytes: 100000, maxValueDepth: 100, maxValueWork: 100000,
  maxWireBytes: 100000, maxWireNodes: 10000, maxWireDepth: 100, maxColumns: 100,
  maxOrderWork: 10000, maxLogicalWireBytes: 100000, maxLogicalWireNodes: 10000,
  maxLogicalWireDepth: 100, maxSchemaFields: 100, maxSchemaBytes: 10000,
  maxSchemaNodes: 1000, maxSchemaDepth: 100, maxBatchBytes: 32,
};

type ExportLimits = typeof limits;

// This test crosses a serialized boundary from a separate original request
// Owner into the production artifact; no fixture handle enters the installation.
async function consumeOriginal(createRuntime: RuntimeFactory, input: OriginalMaterials, limits: ExportLimits) {
  const {host, core, createAuthorizationGate} = createRuntime(19, input.configuration);
  if (host.core !== core) throw new Error('SplitRuntimeCore');
  const exportControl = core.outputExportControl as ExportControl;
  const gate = createAuthorizationGate({configuration: JSON.stringify({
    version: 'actql-execution-account-config/0.1', account_id: 'production-test',
    entries: [{entry_id: 'finite', outcome: 'allow', principal: {any_of: ['tester']},
      connection: {any_of: ['in-process-default']}, resource: {all: true},
      operation: {any_of: ['write']}, exclusions: []}],
  }), context: {principal: 'tester', contextCid: 'sha256:' + 'a'.repeat(64)},
  protectedSites: ['in-process-default']});
  try {
    const restored = host.admitMaterials(input.wire, input.runDefinitionCid);
    const setup = host.open(restored.preparation,
      {...restored, ledger: host.createLedger()}, gate);
    return await host.withExecution(setup, gate, async execution => {
      const exported = await exportControl.beginResult(setup, 0, limits);
      try {
        let wire = '';
        while (true) {
          const next = exportControl.advance(exported, 8);
          if (next.issue !== undefined) throw new Error(next.issue as string);
          if (next.batch !== undefined) wire += next.batch;
          if (next.complete) break;
        }
        wire += exportControl.finish(exported);
        return {rows: JSON.parse(wire), identity: exportControl.identity(exported),
          measurement: exportControl.measurement(exported),
          completedTasks: execution.completed.map(task => task.task)};
      } finally { exportControl.cancel(exported); }
    });
  } finally { gate.close(); }
}

test('production finite artifact admits original materials from a separate link unit on Node and workerd', async () => {
  const artifact = await buildFiniteRuntime();
  const url = new URL('../../_build/workers/finite-runtime.mjs', import.meta.url);
  const {createWorkersFiniteRuntime} = await import(url.href) as {createWorkersFiniteRuntime: RuntimeFactory};
  const input = finiteOriginalMaterials({rows: [{id: 8}, {id: null}, {id: 3}], nullable: true});
  const node = await consumeOriginal(createWorkersFiniteRuntime, input, limits);
  assert.deepEqual(node.rows, [{id: 8}, {id: null}, {id: 3}]);
  assert.equal(node.measurement.rowCount, 3);
  assert.deepEqual(node.measurement.columnNullRows, [1]);
  const root = new URL('../../', import.meta.url).pathname;
  const wrapper = await build({stdin: {contents:
    `import {createWorkersFiniteRuntime} from './_build/workers/finite-runtime.mjs';\n` +
    `const consume = ${consumeOriginal.toString()};\n` +
    `export default {async fetch(request) {\n` +
    ` const input = JSON.parse(await request.text(), (_, value) => value && typeof value === 'object' && Object.keys(value).length === 1 && typeof value.bigint === 'string' ? BigInt(value.bigint) : value);\n` +
    ` return Response.json(await consume(createWorkersFiniteRuntime, input, ${JSON.stringify(limits)}));\n` +
    `}};`, resolveDir: root, sourcefile: 'production-roundtrip.mjs'},
    absWorkingDir: root, bundle: true, platform: 'browser', format: 'esm',
    target: 'es2022', write: false, metafile: true});
  const source = wrapper.outputFiles[0].text;
  checkWorkersArtifact(wrapper.metafile, source,
    ['_build/workers/finite-runtime.mjs', 'production-roundtrip.mjs']);
  const runtime = createTestRuntime(source);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/', {method: 'POST',
      body: JSON.stringify(input, (_, value) => typeof value === 'bigint' ? {bigint: String(value)} : value)});
    assert.equal(response.status, 200, await response.clone().text());
    assert.deepEqual(await response.json(), node);
  } finally { await runtime.dispose(); }
  assert.ok(artifact.bytes > 0);
});


test('production finite artifact executes the explicitly selected numeric expression pipeline on workerd', async () => {
  await buildFiniteRuntime();
  const configuration: ReturnType<typeof finiteExpressionConfiguration> & {environment: {numeric_profile_cid?: string}} = finiteExpressionConfiguration();
  configuration.environment.numeric_profile_cid = finiteNumericProfileCid;
  const document: {stages: {steps: {group: {aggregates: Record<string, unknown>}}[];
    results: {rows: {fields: string[]}}}[]} = JSON.parse(finiteCountDocument());
  document.stages[0].steps[3].group.aggregates.total = {fn: 'sum', field: 'net'};
  document.stages[0].results.rows.fields.push('total');
  const input = finiteExpressionInput(JSON.stringify(document), configuration);
  const root = new URL('../../', import.meta.url).pathname;
  const selectedLimits = {...limits, maxBatchBytes: 128};
  const wrapper = await build({stdin: {contents:
    `import {createWorkersFiniteRuntime} from './_build/workers/finite-runtime.mjs';\n` +
    `const consume = ${consumeOriginal.toString()};\n` +
    `export default {async fetch(request) {\n` +
    ` const input = JSON.parse(await request.text(), (_, value) => value && typeof value === 'object' && Object.keys(value).length === 1 && typeof value.bigint === 'string' ? BigInt(value.bigint) : value);\n` +
    ` return Response.json(await consume(createWorkersFiniteRuntime, input, ${JSON.stringify(selectedLimits)}));\n` +
    `}};`, resolveDir: root, sourcefile: 'production-expression.mjs'},
    absWorkingDir: root, bundle: true, platform: 'browser', format: 'esm',
    target: 'es2022', write: false, metafile: true});
  const source = wrapper.outputFiles[0].text;
  checkWorkersArtifact(wrapper.metafile, source,
    ['_build/workers/finite-runtime.mjs', 'production-expression.mjs']);
  const runtime = createTestRuntime(source);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/', {method: 'POST',
      body: JSON.stringify(input, (_, value) => typeof value === 'bigint' ? {bigint: String(value)} : value)});
    assert.equal(response.status, 200, await response.clone().text());
    const result = await response.json() as Awaited<ReturnType<typeof consumeOriginal>>;
    assert.deepEqual(result.rows, [{region: 'east', order_count: 2, total: 100},
      {region: 'west', order_count: 1, total: 60}]);
    assert.equal(result.measurement.rowCount, 2);
    assert.equal(runtime.outboundAttempts, 0);
  } finally { await runtime.dispose(); }
});

async function consumeProductionTasks(name: string, document: string, taskCount: number) {
  const installation = finiteExpressionConfiguration();
  const {wire: environmentWire, cid} = installation.environment;
  const environment = admitEnvironment(environmentWire, cid, {rela: true});
  const prepared = prepare(document, 'json', environment);
  const compilation = compileTasks(prepared);
  const shape = taskExecutionShape(prepared, compilation);
  assert.deepEqual(shape, {taskCount, acquisitionCount: 0});
  // The installation funds one planning revision for each ready task.
  const configuration = {...installation, search: {...installation.search, max_revisions: shape.taskCount}};
  const {admission} = issueAllowedTaskRun(prepared, compilation, {
    executionContextCid: 'sha256:' + 'a'.repeat(64), hostPolicyCid: 'sha256:' + 'b'.repeat(64),
    expiresAt: '2099-01-01T00:00:00.000Z',
  });
  const definition = issueTaskRunDefinition(prepared, compilation, admission,
    name, 'original', '2026-10-01T00:00:00.000Z', '2098-01-01T00:00:00.000Z');
  const input = {configuration, document, runDefinitionCid: privateRunDefinition(definition).cid,
    wire: issueTaskRunMaterials(prepared, compilation, admission, definition,
      {document, format: 'json', environment, environmentWire})};
  return consumeProductionInput(name, input);
}

async function consumeProductionInput(name: string,
  input: OriginalMaterials & Readonly<{document: string}>) {
  const root = new URL('../../', import.meta.url).pathname;
  const packageRoot = new URL('../../packages/run-host-core/', import.meta.url).pathname;
  const sourcefile = `production-${name}.mjs`;
  const wrapper = await build({stdin: {contents: `
    import {createWorkersFiniteRuntime} from '@actql/run-host-core/workers-finite';
    const consume = ${consumeOriginal.toString()};
    export default { async fetch(request) {
      const input = JSON.parse(await request.text(), (_, value) =>
        value && typeof value === 'object' && Object.keys(value).length === 1 && typeof value.bigint === 'string'
          ? BigInt(value.bigint) : value);
      const runtime = createWorkersFiniteRuntime(19, input.configuration);
      runtime.host.prepare(input.document);
      const result = await consume(() => runtime, input, ${JSON.stringify(limits)});
      return Response.json({rows: result.rows, logicalResultCid: result.identity.logicalRelationCid,
        completedTasks: result.completedTasks});
    }};
  `, resolveDir: packageRoot, sourcefile},
    absWorkingDir: root, bundle: true, platform: 'browser', format: 'esm',
    target: 'es2022', write: false, metafile: true});
  const source = wrapper.outputFiles[0].text;
  checkWorkersArtifact(wrapper.metafile, source, [
    'packages/run-host-core/dist/workers_finite.js',
    'packages/run-host-core/dist/workers_finite_payload.js',
    `packages/run-host-core/${sourcefile}`,
  ]);
  const runtime = createTestRuntime(source);
  try {
    const response = await runtime.dispatchFetch('http://worker.test/', {method: 'POST',
      body: JSON.stringify(input, (_, value) => typeof value === 'bigint' ? {bigint: String(value)} : value)});
    assert.equal(response.status, 200, await response.clone().text());
    assert.equal(runtime.outboundAttempts, 0);
    return await response.json();
  } finally { await runtime.dispose(); }
}

test('Native and workerd agree on VALUES derivation and its logical Result CID', async () => {
  const input = finiteExpressionInput(valuesDeriveDocument);
  assert.deepEqual(await consumeProductionInput('values-derive', {...input, document: valuesDeriveDocument}), {
    rows: valuesDeriveRows, logicalResultCid: valuesDeriveLogicalResultCid, completedTasks: [0],
  });
});

test('Native and workerd agree on ordered rows and logical Result CID for a multi-task CROSS JOIN', async () => {
  assert.deepEqual(await consumeProductionTasks('cross-join', crossJoinDocument, 4), {
    rows: crossJoinRows, logicalResultCid: crossJoinLogicalResultCid,
    completedTasks: [0, 1, 2, 3],
  });
});

test('Native and workerd agree on ordered rows and logical Result CID for a filtered, grouped equijoin', async () => {
  assert.deepEqual(await consumeProductionTasks('grouped-join', groupedJoinDocument, 6), {
    rows: groupedJoinRows, logicalResultCid: groupedJoinLogicalResultCid,
    completedTasks: [0, 1, 2, 3, 4, 5],
  });
});
