// Exercise the managed prefix and the common encoder against a retained file.
// The Native Store checks durable publication and recovery separately.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {mkdtemp, readFile, readdir, rename, rmdir, unlink, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import * as moon from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import {ledgerUsageSnapshot, runtimeCore} from '../host-common/runtime-core.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {createLocalRetainedStore} from '../store-local/files.mjs';
import {runGeneratedContentPrefix, identifyGeneratedContentInput} from './generated-content-write.mjs';

const runtime = runtimeCore(moon);
const control = runtime.contentGenerationControl;

function writeOriginalContent({input, writer, remainingWork, chargeWork, signal}) {
  return control.writeInput(input, remainingWork(), chargeWork, signal, {append: writer.appendBytes});
}

const token = byte => `sha256:${byte.repeat(64)}`;
const hash = bytes => `sha256:${createHash('sha256').update(bytes).digest('hex')}`;
const environmentWire = (await readFile(new URL('../../spec/local-check-environment.json',
  import.meta.url), 'utf8')).trim();
const environment = moon.clientProgramCheckEnvironment(environmentWire,
  JSON.parse(environmentWire).evidence_bundle_cid, false, false, true, false, false, false, false);
const registry = await readFile(new URL('../../spec/dependencies/aoa-pipeline-registry.json',
  import.meta.url), 'utf8');
const aoa = JSON.parse(await readFile(new URL('../../spec/contracts/actql-aoa.json',
  import.meta.url), 'utf8'));
const values = JSON.stringify(aoa.execution_contracts['REL.values']);
const fragment = JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']);
const ordered = JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
const bodies = {
  registry: checked(moon.clientPrepareInstalledSequenceContracts(registry, values, fragment, ordered)),
  values, fragment, ordered,
};
const prefixLimits = {maxRows: 3, maxWork: 100000, maxEntries: 1000,
  maxValueBytes: 4096, maxValueNodes: 1000, maxValueDepth: 16, maxFrames: 100};
const generationLimits = {maxRows: 3, maxBytes: 128, maxValueNodes: 1000,
  maxValueDepth: 16, maxFrames: 100};
const referenceLimits = {maxBytes: 4096, maxNodes: 100, maxDepth: 8, maxTextUnits: 4096};
const outputLimits = {maxNodes: 100, maxTextBytes: 4096, maxDepth: 8,
  maxWork: 10000, maxNameBytes: 512};
const resultLimits = {maxResultFields: 5, maxResultMappingWork: 10000,
  maxResultOrderWork: 10000, maxResultWorkspaceEntries: 1000, maxRows: 1,
  maxValueNodes: 1000, maxValueTextBytes: 10000, maxValueDepth: 16, maxValueWork: 100000,
  maxWireBytes: 10000, maxWireNodes: 1000, maxWireDepth: 16, maxColumns: 5,
  maxOrderWork: 10000, maxLogicalWireBytes: 10000, maxLogicalWireNodes: 1000,
  maxLogicalWireDepth: 16, maxSchemaFields: 5, maxSchemaBytes: 100000,
  maxSchemaNodes: 10000, maxSchemaDepth: 32, maxBatchBytes: 10000};

// Independently constructed ASCII fixture preimages and Node SHA-256. Neither
// the expected envelopes nor these identity vectors use the product candidate.
const referenceIdentities = {
  'jsonl/false': ['087e420a9dc750b221ec0c267c3ca19687b0983f802246cc9677108a85065217',
    '54fdf88b716581e647ae2dccc93f7a958ab20cc8a4bfb20cf2aa6fb3584358d3'],
  'jsonl/true': ['2a4d3820a33234b966fdcee9c32aab5049e9be58cd3abeea6253ab38cb57684f',
    '0d11df98e30db97f20f9154bccd2ed9141238afcbd09ac0dde74104dd8809df8'],
  'csv/false': ['44aaafe6b069957953c1237bd3f39eadfac3e8eb7171f2e97811221a90d9f141',
    '22afef4bdddd947db9540b952e35a8a2e846a643edd7a66ca18cd4eb298b98c8'],
  'csv/true': ['b181e714c63068ab2e047580493ad759831c8ed9be695aeb8929b0f661221009',
    'b17c98a0d78e2b87d44e6d890d2557abe2ecdc740925f9eeb3f8615565aeb627'],
};

function expectedReference(bytes, mediaType, storeCid) {
  const contentCid = hash(bytes);
  const issuer = {version: 'actql-content-issuer-evidence/0.1',
    issuer_kind: 'content_derivation', issuer_contract_cid: token('5'),
    content_store_cid: storeCid, workspace_scope_cid: token('2'),
    content_cid: contentCid, effective_data_policy_cid: token('4'),
    capture_authority_cid: token('6')};
  const reference = {$actql_ref: 'content', version: 'actql-content-ref/0.1', media_type: mediaType,
    metadata: {content_store_id: 'fixture', content_cid: contentCid,
      media_type: mediaType, storage_scope: 'workspace', retention_class: 'fixture',
      availability_evidence_cid: token('3'), capture_authority: 'read_content',
      data_classification: 'internal', effective_data_policy_cid: token('4'),
      size_bytes: Buffer.byteLength(bytes), truncated: false,
      issuer_evidence: {...issuer, evidence_cid: hash(canonicalText(issuer))}}};
  return {...reference, content_ref_cid: hash(canonicalText(reference))};
}

function contentProgram({empty = false, detour = false, format = 'jsonl'} = {}) {
  return {version: 'actql/0.1', id: 'local-content-input',
    stages: [{id: 'main', inputs: {}, steps: [
      {values: {schema: {id: {type: 'number', nullable: false},
        p: {type: 'number', nullable: true}},
      rows: empty ? [] : [{id: 2, p: null}, {id: 9, p: 90}, {id: 1, p: 7}]}, as: 'seed'},
      {filter: 'id < 3', as: 'selected'},
      ...(detour ? [{values: {schema: {id: {type: 'number', nullable: false}},
        rows: [{id: 99}]}, as: 'detour'}] : []),
      {from: 'selected', serialize: {format, fields: ['id', 'p'],
        name: `selected.${format}`, preserve_order: true,
        ...(format === 'csv' ? {header: true, null_marker: '\\N', line_ending: 'crlf'} : {}),
        bounds: {max_rows: 3, max_bytes: 128}}, as: 'file'},
    ], results: {file: {from: 'file', fields: ['name', 'content', 'media_type',
      'size_bytes', 'row_count']}}}],
    results: {file: {from: {stage: 'main', result: 'file'}}}};
}

function preparation(options) {
  const prepared = moon.clientProgramPrepareEffectFreeWithParameters(
    JSON.stringify(contentProgram(options)), 'json', environment, undefined);
  const value = moon.clientProgramPreparationReady(prepared);
  assert.ok(value, moon.clientProgramPreparationIssueCode(prepared));
  return value;
}

async function fixture(t, options = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-content-write-'));
  const store = await createLocalRetainedStore({
    parentDirectory: directory, capacityBytes: 128, maxFrameBytes: 128,
  });
  let prefix;
  t.after(async () => {
    if (prefix) {
      control.prefixCancel(prefix);
      assert.equal(control.prefixCleanup(prefix), true);
    }
    store.close();
    assert.equal(await store.cleanup(), true);
    await rmdir(directory);
  });
  const prepared = preparation(options);
  const barrier = control.prepare(prepared, 0, 2, 3);
  const capacity = control.prefixCapacity(prepared, 0, 2, bodies, prefixLimits);
  const ledger = checked(moon.clientProgramAcquisitionLedger(1, 0, 0n,
    capacity.retainedBytes, capacity.executionBytes, 0));
  prefix = control.prefix(prepared, 0, 2, bodies, prefixLimits, ledger);
  const before = moon.clientProgramMultiCapturedLedgerUsage(ledger);
  assert.equal(ledgerUsageSnapshot(before).reservedRetentionBytes, capacity.retainedBytes);
  assert.equal(ledgerUsageSnapshot(before).reservedExecutionBytes, capacity.executionBytes);
  let prefixWork = 0;
  const output = await runGeneratedContentPrefix({control, prefix, quantum: 7,
    remainingWork: () => prefixLimits.maxWork - prefixWork,
    chargeWork: work => { prefixWork += work; return prefixWork <= prefixLimits.maxWork; }});
  assert.ok(output, 'original managed prefix must complete');
  assert.ok(prefixWork > 0);
  assert.equal(control.prefixWork(prefix), BigInt(prefixWork));
  const encoder = control.encoder(barrier, options.generationLimits ?? generationLimits);
  const input = control.bindInput(barrier, output, encoder);
  const writer = store.reserve(128);
  await writer.start();
  return {directory, store, input, encoder, writer, prefix, prepared, ledger, capacity};
}

async function releaseSink({writer, store}) {
  writer.cancel();
  assert.equal(await writer.cleanupHandle.retry(), true);
  assert.equal(writer.cleanupHandle.status().pending, false);
  assert.equal(store.status().reservedBytes, 0);
}

test('prefix transport charges reported failed work before rejecting without releasing its owner', async () => {
  const prefix = {};
  const issue = new Error('ActualProviderFailure');
  let total = 0n;
  let charged = 0;
  let polls = 0;
  const observed = [];
  const bridge = {
    prefixWork: owner => { assert.equal(owner, prefix); return total; },
    prefixAdvance: (owner, quantum) => {
      assert.equal(owner, prefix);
      assert.equal(quantum, 1);
      polls++;
      total++;
      return {work: 1n, stopped: polls === 2, ...(polls === 2 ? {issue} : {})};
    },
    prefixCleanup: () => assert.fail('transport does not own prefix cleanup'),
    prefixCancel: () => assert.fail('transport does not replace dispatch stopping'),
  };
  await assert.rejects(runGeneratedContentPrefix({control: bridge, prefix, quantum: 1,
    remainingWork: () => 3 - charged,
    chargeWork: delta => { observed.push(delta); charged += delta; return true; }}),
  {code: 'GeneratedContentPrefixFailed', cause: issue});
  assert.deepEqual(observed, [1, 1]);
  assert.equal(charged, 2);
  assert.equal(total, 2n);
  assert.equal(polls, 2);
});

test('prefix transport preserves work and original advance error across a throwing bridge', async () => {
  let total = 0n;
  let charged = 0;
  const issue = new Error('BridgeReplyFailure');
  const bridge = {prefixWork: () => total,
    prefixAdvance: () => { total = 1n; throw issue; }};
  await assert.rejects(runGeneratedContentPrefix({control: bridge, prefix: {}, quantum: 1,
    remainingWork: () => 1,
    chargeWork: delta => { charged += delta; return true; }}), error => error === issue);
  assert.equal(charged, 1);
  total = 0n;
  await assert.rejects(runGeneratedContentPrefix({control: bridge, prefix: {}, quantum: 1,
    remainingWork: () => 1, chargeWork: () => false}), error =>
    error.code === 'GeneratedContentWorkLimit' && error.executionFailure === issue);
  assert.equal(total, 1n, 'refused charge never rewinds the original work observation');
});

test('prefix transport refuses zero budget and partly advanced input without entering Compute', async () => {
  let total = 0n;
  let polls = 0;
  const bridge = {prefixWork: () => total,
    prefixAdvance: () => { polls++; assert.fail('must not enter Compute'); }};
  await assert.rejects(runGeneratedContentPrefix({control: bridge, prefix: {},
    remainingWork: () => 0, chargeWork: () => assert.fail('no fictitious work')}),
  {code: 'GeneratedContentWorkLimit'});
  total = 1n;
  await assert.rejects(runGeneratedContentPrefix({control: bridge, prefix: {},
    remainingWork: () => 10, chargeWork: () => assert.fail('no replayed charge')}),
  {code: 'GeneratedContentPrefixAlreadyAdvanced'});
  assert.equal(polls, 0);
});

test('prefix transport refuses rollback or overflowing work instead of returning a smaller total', async () => {
  for (const [total, code] of [[-1n, 'InvalidGeneratedContentAdvance'],
    [2147483648n, 'GeneratedContentWorkOverflow']]) {
    let polls = 0;
    const bridge = {prefixWork: () => polls === 0 ? 0n : total,
      prefixAdvance: () => { polls++; return {work: total, stopped: true}; }};
    await assert.rejects(runGeneratedContentPrefix({control: bridge, prefix: {},
      remainingWork: () => 10, chargeWork: () => assert.fail('invalid total is not billable')}),
    {code});
    assert.equal(polls, 1);
  }
});


test('Content transport writes the actual filtered completion with exact bytes and work', async t => {
  const invariantWork = new Map();
  for (const {quantum, format, empty, expected} of [
    ...[1, 7, 64].map(quantum => ({quantum, format: 'jsonl', empty: false,
      expected: '{"id":2,"p":null}\n{"id":1,"p":7}\n'})),
    {quantum: 7, format: 'jsonl', empty: true, expected: ''},
    {quantum: 7, format: 'csv', empty: false, expected: 'id,p\r\n2,\\N\r\n1,7\r\n'},
    {quantum: 7, format: 'csv', empty: true, expected: 'id,p\r\n'},
  ]) {
    await t.test(`${format} ${empty ? 'empty' : 'filtered'} export quantum ${quantum}`, async t => {
      const value = await fixture(t, {format, empty});
      const rowCount = empty ? 0 : 2;
      const mediaType = format === 'csv' ? 'text/csv' : 'application/x-ndjson';
      let used = 0;
      const completed = await writeOriginalContent({...value,
        remainingWork: () => 10000 - used,
        chargeWork: delta => { used += delta; return used <= 10000; }});
      assert.deepEqual(completed, {name: `selected.${format}`, mediaType,
        sizeBytes: Buffer.byteLength(expected), rowCount, contentCid: hash(expected)});
      assert.ok(used > 0);
      const workCase = `${format}/${empty}`;
      if (!invariantWork.has(workCase)) invariantWork.set(workCase, used);
      else assert.equal(used, invariantWork.get(workCase));
      const binding = {content_store_id: 'fixture', content_store_cid: token('1'),
        workspace_scope_cid: token('2'), storage_scope: 'workspace', retention_class: 'fixture',
        availability_evidence_cid: token('3'), effective_data_policy_cid: token('4'),
        data_classification: 'internal', issuer_contract_cid: token('5'), capture_authority_cid: token('6')};
      const candidate = control.candidate(value.encoder, binding, referenceLimits);
      const expectedContent = expectedReference(expected, mediaType, token('1'));
      assert.deepEqual([expectedContent.metadata.issuer_evidence.evidence_cid, expectedContent.content_ref_cid],
        referenceIdentities[workCase].map(value => `sha256:${value}`));
      assert.equal(control.inspect(candidate).identity, expectedContent.content_ref_cid);
      assert.deepEqual(JSON.parse(control.inspect(candidate).wire), expectedContent);
      const physical = await value.writer.seal({cid: hash(expected), bytes: Buffer.byteLength(expected)});
      try {
        const expectedWire = canonicalText(expectedContent);
        const issuer = control.issuer(
          (type, wire) => physical.available() && (type === undefined || type === mediaType) &&
            wire === expectedWire,
          wire => physical.available() && wire === expectedWire);
        const content = control.issue(candidate, issuer, referenceLimits);
        assert.ok(content);
        let outputLive = true;
        const output = control.output(value.input, candidate, content, () => outputLive, outputLimits);
        assert.equal(control.outputAvailable(output), true);
        const row = JSON.parse(control.outputRowWire(output, referenceLimits));
        assert.deepEqual(Object.keys(row), ['content', 'media_type', 'name', 'row_count', 'size_bytes']);
        assert.deepEqual(row, {content: expectedContent,
          media_type: mediaType, name: `selected.${format}`,
          row_count: rowCount, size_bytes: Buffer.byteLength(expected)});
        if (format === 'jsonl' && !empty && quantum === 1) {
          const foreign = await fixture(t);
          await writeOriginalContent({...foreign,
            remainingWork: () => 10000, chargeWork: () => true});
          const equalCandidate = control.candidate(foreign.encoder, binding, referenceLimits);
          assert.equal(control.inspect(equalCandidate).identity, control.inspect(candidate).identity);
          assert.throws(() => control.output(value.input, equalCandidate, content,
            () => true, outputLimits), {code: 'MoonBitHostFailure', causeCode: 'GenerationIncomplete'},
          'equal bytes and Ref CID cannot substitute another generation occurrence');
        }
        assert.throws(() => control.resultStart(preparation(), 0, output, resultLimits),
          {code: 'MoonBitHostFailure'}, 'equal Program text cannot replace the exact producer owner');
        const selected = control.resultStart(value.prepared, 0, output, resultLimits);
        let resultWork = 0;
        try {
          let done = false;
          for (let polls = 0; polls < 10000; polls++) {
            const next = control.resultAdvance(selected, quantum);
            assert.ok(next.work >= 0 && next.work <= quantum);
            resultWork += next.work;
            if (next.ready) { done = true; break; }
          }
          assert.equal(done, true);
          assert.ok(resultWork > 0);
          const exported = control.resultFinish(selected);
          try {
            const chunks = [];
            for (let polls = 0; polls < 10000; polls++) {
              const next = runtime.outputExportControl.next(exported);
              if (next === undefined) break;
              chunks.push(next);
            }
            chunks.push(runtime.outputExportControl.finish(exported));
            const published = JSON.parse(chunks.join(''));
            assert.deepEqual(published, [row]);
            assert.deepEqual(runtime.outputExportControl.identity(exported).resultFields,
              ['name', 'content', 'media_type', 'size_bytes', 'row_count']);
          } finally { runtime.outputExportControl.cancel(exported); }
        } finally { control.resultCancel(selected); }
        assert.throws(() => control.output(value.input, candidate, {}, () => true, outputLimits),
          /Foreign issued Content/u);
        assert.throws(() => control.output(value.input, candidate, content, () => false, outputLimits),
          {code: 'MoonBitHostFailure'});
        assert.throws(() => control.output(value.input, candidate, content, () => true,
          {...outputLimits, maxWork: 1}), {code: 'MoonBitHostFailure'});
        // A completed generated reference no longer borrows input rows. Its
        // own existing output/byte lifetime still revokes all subsequent reads.
        control.prefixCancel(value.prefix);
        assert.equal(control.prefixCleanup(value.prefix), true);
        assert.equal(control.outputAvailable(output), true);
        outputLive = false;
        assert.equal(control.outputAvailable(output), false);
        assert.throws(() => control.outputRowWire(output, referenceLimits),
          {code: 'MoonBitHostFailure'});
        const pieces = [];
        await physical.consume(bytes => pieces.push(Buffer.from(bytes)));
        assert.equal(Buffer.concat(pieces).toString('utf8'), expected);
      } finally {
        physical.close();
        assert.equal(await physical.cleanupHandle.retry(), true);
      }
      assert.equal(value.store.status().reservedBytes, 0);
    });
  }
});

test('Content input identity work shortage and cancellation retain the original input', async t => {
  const limits = {...resultLimits, maxRows: 3};
  const identityLimits = {maxWireBytes: 16384, maxNodes: 256, maxDepth: 16};
  const policy = {kind: 'data_policy',
    cid: 'sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563',
    wire: '{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}'};
  // Two names measured once, two rows with two short scalar cells, and EOF.
  const exact = 2 + 2 * (2 + 2 * 3) + 1;
  for (const quantum of [1, 7, 64]) {
    const value = await fixture(t);
    const publications = runtime.publicationControl;
    const graph = publications.prepareCheckedClientSerializationGraph(value.prepared,
      {task: 0, step: 2, maxRows: 3, maxBytes: 128, resultDataPolicy: policy});
    const compiled = publications.prepareCheckedClientCompiledRun(value.prepared, 'serialization',
      {executionContextCid: token('a'), hostPolicyCid: token('b'), expiresAt: '2099-01-01T00:00:00.000Z'}, graph);
    const scan = {control, compiled, input: value.input, limits, identityLimits, maxWorkspaceSlots: 10000};
    let used = 0;
    await assert.rejects(identifyGeneratedContentInput({...scan, quantum,
      remainingWork: () => exact - 1 - used,
      chargeWork: delta => { used += delta; return used < exact; }}),
    {code: 'GeneratedContentWorkLimit'});
    assert.equal(used, exact - 1);
    const abort = new AbortController();
    used = 0;
    await assert.rejects(identifyGeneratedContentInput({...scan,
      quantum: 1, signal: abort.signal, remainingWork: () => 10000 - used,
      chargeWork: delta => { used += delta; abort.abort(); return true; }}),
    {name: 'AbortError'});
    assert.equal(used, 1);
    used = 0;
    const evidence = await identifyGeneratedContentInput({...scan, quantum,
      remainingWork: () => exact - used,
      chargeWork: delta => { used += delta; return used <= exact; }});
    assert.equal(used, exact);
    const body = JSON.parse(evidence.wire);
    assert.equal(body.row_count, 2);
    assert.equal(body.ordered_rows_cid, hash('[{"id":2,"p":null},{"id":1,"p":7}]'));
    const generated = await writeOriginalContent({...value,
      remainingWork: () => 10000 - used,
      chargeWork: delta => { used += delta; return used <= 10000; }});
    assert.equal(generated.rowCount, 2);
    assert.equal(generated.contentCid, hash('{"id":2,"p":null}\n{"id":1,"p":7}\n'));
  }
});

// Until seal, the sink owns its full reservation through any failed write.
test('Content transport requires the actual typed empty completion', async t => {
  const value = await fixture(t, {empty: true});
  let used = 0;
  const completed = await writeOriginalContent({...value,
    remainingWork: () => 100 - used, chargeWork: delta => { used += delta; return true; }});
  assert.equal(used, 1);
  assert.equal(completed.rowCount, 0);
  assert.equal(completed.sizeBytes, 0);
  assert.equal(completed.contentCid, hash(''));
  await releaseSink(value);
  await assert.rejects(control.writeInput({}, 100, () => assert.fail('work charged'),
    undefined, {append: () => assert.fail('bytes offered')}), /Foreign Content input/u);
});

test('Content transport retains the original sink reservation after cancellation', async t => {
  const value = await fixture(t);
  const abort = new AbortController();
  let used = 0;
  let appended = 0;
  const writer = {async appendBytes(piece) {
    await value.writer.appendBytes(piece);
    appended += Buffer.byteLength(piece);
    abort.abort(new Error('cancel after a real sink append'));
  }};
  await assert.rejects(writeOriginalContent({...value, writer,
    remainingWork: () => 10000 - used,
    chargeWork: delta => { used += delta; return true; }, signal: abort.signal}),
  /cancel after a real sink append/u);
  assert.ok(used > 0);
  assert.ok(appended > 0);
  assert.equal(value.store.status().reservedBytes, 128);
  await assert.rejects(control.writeInput(value.input, 100, () => true, undefined,
    {append: () => assert.fail('a closed encoder cannot write')}), {code: 'GeneratedContentEncodingFailed'});
  await releaseSink(value);
});

test('Content transport refuses an exhausted allowance without refunding work', async t => {
  const value = await fixture(t);
  let used = 0;
  await assert.rejects(writeOriginalContent({...value,
    remainingWork: () => 2 - used,
    chargeWork: delta => { used += delta; return used <= 2; }}),
  {code: 'GeneratedContentWorkLimit'});
  assert.equal(used, 2);
  assert.equal(value.store.status().reservedBytes, 128);
  await assert.rejects(control.writeInput(value.input, 100, () => true, undefined,
    {append: () => assert.fail('a closed encoder cannot write')}), {code: 'GeneratedContentEncodingFailed'});
  await releaseSink(value);
});

test('Content transport charges a failed encoder poll before refusing completion', async t => {
  const value = await fixture(t, {generationLimits: {...generationLimits, maxBytes: 2}});
  let used = 0;
  await assert.rejects(writeOriginalContent({...value,
    remainingWork: () => 10000 - used,
    chargeWork: delta => { used += delta; return true; }}),
  {code: 'GeneratedContentEncodingFailed'});
  assert.ok(used > 0, 'the failing poll itself reports consumed work');
  assert.equal(value.store.status().reservedBytes, 128);
  await assert.rejects(control.writeInput(value.input, 100, () => true, undefined,
    {append: () => assert.fail('a closed encoder cannot write')}), {code: 'GeneratedContentEncodingFailed'});
  await releaseSink(value);
});

test('Content sink failure retains capacity through failed cleanup and exact retry', async t => {
  const value = await fixture(t);
  const originalFailure = new Error('sink failed after actual append');
  let used = 0;
  const writer = {async appendBytes(piece) {
    await value.writer.appendBytes(piece);
    throw originalFailure;
  }};
  await assert.rejects(writeOriginalContent({...value, writer,
    remainingWork: () => 10000 - used,
    chargeWork: delta => { used += delta; return true; }}), error => error === originalFailure);
  assert.ok(used > 0);
  assert.ok(value.store.status().admittedWriteBytes > 0);
  assert.equal(value.store.status().reservedBytes, 128);
  await assert.rejects(control.writeInput(value.input, 100, () => true, undefined,
    {append: () => assert.fail('a closed encoder cannot write')}), {code: 'GeneratedContentEncodingFailed'});
  // An exchanged file cannot discharge the failed writer or be removed by it.
  const [root] = await readdir(value.directory);
  const [name] = await readdir(join(value.directory, root));
  const path = join(value.directory, root, name);
  const original = path + '-original';
  await rename(path, original);
  await writeFile(path, 'replacement', {flag: 'wx'});
  value.writer.cancel();
  const cleanup = value.writer.cleanupHandle;
  try {
    await assert.rejects(cleanup.retry(), {code: 'RetainedPathReplaced'});
    assert.equal(cleanup.status().pending, true);
    assert.equal(value.store.status().reservedBytes, 128);
    assert.equal(await readFile(path, 'utf8'), 'replacement');
  } finally {
    await unlink(path);
    await rename(original, path);
  }
  assert.equal(await cleanup.retry(), true);
  assert.equal(cleanup.status().pending, false);
  assert.equal(value.store.status().reservedBytes, 0);
  assert.equal(await cleanup.retry(), true);
  assert.equal(value.store.status().reservedBytes, 0);
});

test('Content prefix refuses earlier ports instead of pruning authored work', () => {
  const prepared = preparation({detour: true});
  assert.throws(() => control.prefix(prepared, 0, 3, bodies, prefixLimits),
    /Content prefix unavailable/u);
  assert.throws(() => control.prefix(prepared, 0, 3, bodies,
    {...prefixLimits, maxWork: 2147483648}), /Invalid Content prefix limits/u);
});

test('actual Content prefix reserves the Run ledger before start and holds it until cleanup', async t => {
  const value = await fixture(t);
  const {capacity, ledger} = value;
  assert.ok(capacity.retainedBytes > 0n && capacity.executionBytes > 0n);
  const usage = () => moon.clientProgramMultiCapturedLedgerUsage(ledger);
  assert.equal(ledgerUsageSnapshot(usage()).reservedRetentionBytes, capacity.retainedBytes,
    'Completed input remains reserved while serialization borrows it');
  for (const [retained, execution] of [
    [capacity.retainedBytes - 1n, capacity.executionBytes],
    [capacity.retainedBytes, capacity.executionBytes - 1n],
  ]) {
    const short = checked(moon.clientProgramAcquisitionLedger(1, 0, 0n,
      retained, execution, 0));
    assert.throws(() => control.prefix(value.prepared, 0, 2, bodies, prefixLimits, short),
      {code: 'MoonBitHostFailure'});
    assert.equal(ledgerUsageSnapshot(moon.clientProgramMultiCapturedLedgerUsage(short)).attempts, 0n,
      'Rejected reservation must not start or consume an attempt');
  }
  assert.throws(() => control.prefix(value.prepared, 0, 2, bodies, prefixLimits),
    /requires the Run ledger/u);
  assert.equal(control.prefixCleanup(value.prefix), true);
  assert.equal(ledgerUsageSnapshot(usage()).reservedRetentionBytes, 0n);
  assert.equal(ledgerUsageSnapshot(usage()).reservedExecutionBytes, 0n);
  assert.equal(control.prefixCleanup(value.prefix), true);
  assert.equal(control.prefixAdvance(value.prefix, 1).output, undefined);
  assert.equal(control.prefixAdvance(value.prefix, 1).work, 0n);
});
