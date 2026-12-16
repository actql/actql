import assert from 'node:assert/strict';
import test from 'node:test';
import {prepareSheetsGridPages, prepareSheetsRangeTargetPages, prepareSheetsTargetRequest} from '../site/sheets-grid-pages.mjs';
import {columns, errorGridRows, expectedRows, sheetsRoutes} from './sheets-api.fixture.mjs';

type CodecRefusal = Readonly<{code: string; cause: {kind: string}}>;
type Provider = Parameters<typeof prepareSheetsGridPages>[0]['moon'] &
  Parameters<typeof prepareSheetsRangeTargetPages>[0]['moon'] & Parameters<typeof prepareSheetsTargetRequest>[0];
const native = await import(process.env.ACTQL_TEST_SHEETS_PROVIDER_MODULE ??
  new URL('../../../../_build/js/release/build/connectors/sheets/host_node/host_node.js', import.meta.url).href) as Provider;

const range = {sheetId: 0, startRow: 0, endRow: 4, startColumn: 0, endColumn: 3};
const limits = {maxRequestBytes: 4096, maxResponseBytes: 8192, maxNodes: 256, maxDepth: 16, maxCells: 12, maxRows: 4};
const frame = {pageIndex: 0, rowCount: 0};
const project = Reflect.apply;
const commonOptions = () => ({spreadsheetId: 'book', columns: structuredClone(columns),
  range: {...range}, limits: {...limits}});
const gridBody = (request: {body: string}, gridRows?: typeof errorGridRows) =>
  Buffer.from(JSON.stringify(sheetsRoutes({gridRows})[1].handle(request).body));
const targetBody = Buffer.from(JSON.stringify(sheetsRoutes({})[0].handle().body));

function gridFixture() {
  const calls: unknown[][] = [];
  const moon = {
    ...native,
    sheetsOpenSourcePage(...args: Parameters<Provider['sheetsOpenSourcePage']>) {
      assert.equal(this, moon);
      calls.push(['open', ...args]);
      return native.sheetsOpenSourcePage(...args);
    },
    sheetsSourceGridResponse(...args: Parameters<Provider['sheetsSourceGridResponse']>) {
      assert.equal(this, moon);
      calls.push(['decode', ...args]);
      return native.sheetsSourceGridResponse(...args);
    },
  };
  const options = {...commonOptions(), moon, names: ['text']};
  return {provider: prepareSheetsGridPages(options, project), options, calls, moon};
}

test('Sheets pure grid callbacks capture original codec receiver configuration and complete columns', () => {
  const f = gridFixture();
  f.options.columns[0].name = 'changed';
  f.options.range.sheetId = 99;
  f.options.limits.maxResponseBytes = 1;
  f.moon.sheetsSourceGridResponse = () => assert.fail('original method is retained');
  const request = f.provider.fetchPage(frame);
  assert.equal(request.method, 'POST');
  assert.equal(request.path, '/v4/spreadsheets/book:getByDataFilter');
  assert.deepEqual(JSON.parse(request.body), {dataFilters: [{gridRange: {sheetId: 0, startRowIndex: 0,
    endRowIndex: 4, startColumnIndex: 0, endColumnIndex: 3}}], includeGridData: true});
  assert.deepEqual(request.headers, [['accept', 'application/json']]);
  assert.equal(request.query[0][0], 'fields');
  assert.match(request.query[0][1], /effectiveValue,userEnteredValue/);
  const body = gridBody(request);
  const page = f.provider.decodePage({accepted: true, statusCode: 200, body}, frame);
  assert.equal(page.done, true);
  assert.equal(page.rowCount, expectedRows.length);
  assert.deepEqual(JSON.parse(page.rowsWire), expectedRows);
  assert.equal((f.calls[1].at(-1) as () => Buffer)(), body);
  assert.deepEqual(f.calls[0].slice(1), ['book', JSON.stringify(columns), [0, 0, 4, 0, 3], ['text'],
    [4096, 8192, 256, 16, 12, 4], false]);
});

test('Sheets pure grid callbacks reject foreign selection repeated frames bad response and codec refusal', () => {
  const f = gridFixture();
  assert.throws(() => prepareSheetsGridPages({...f.options, names: ['foreign']}, project), {code: 'InvalidSheetsGridPages'});
  assert.throws(() => prepareSheetsGridPages({...f.options, names: ['text', 'text']}, project), {code: 'InvalidSheetsGridPages'});
  assert.throws(() => f.provider.fetchPage({pageIndex: 1, rowCount: 0}), {code: 'InvalidSheetsGridFrame'});
  const request = f.provider.fetchPage(frame);
  const body = gridBody(request, errorGridRows);
  assert.throws(() => f.provider.decodePage({accepted: false, get statusCode(): number {
    return assert.fail('rejected response never reads status');
  }, get body(): Buffer {return assert.fail('rejected response never reads body');}}, frame), {code: 'SheetsReadRejected'});
  assert.throws(() => f.provider.decodePage({accepted: true, statusCode: 200, body}, frame),
    (error: CodecRefusal) => error.code === 'SheetsContractRefused' && error.cause.kind === 'CellError');
  const cause = new Error('original callback failure');
  assert.equal(f.provider.onError(cause).cause, cause);
});

test('Sheets grid callbacks retain finite response and row bounds before delivery', () => {
  const f = gridFixture();
  for (const change of [{maxRows: 101}, {maxRows: 0}, {maxCells: 0}, {maxRequestBytes: 1}, {maxRows: 3}]) {
    assert.throws(() => prepareSheetsGridPages({...f.options, limits: {...limits, ...change}}, project));
  }
  const provider = prepareSheetsGridPages({...f.options, limits: {...limits, maxResponseBytes: 256}}, project);
  const body = gridBody(provider.fetchPage(frame));
  assert.ok(body.length > 256);
  assert.throws(() => provider.decodePage({accepted: true, statusCode: 200, body}, frame),
    (error: CodecRefusal) => error.code === 'SheetsContractRefused' && error.cause.kind === 'BudgetExceeded');
});

function rangeTargetFixture() {
  const calls: unknown[][] = [];
  const target = Object.freeze({original: 'provider-reference'});
  const moon = {
    ...native,
    sheetsSourceTargetResponse(...args: Parameters<Provider['sheetsSourceTargetResponse']>) {
      assert.equal(this, moon);
      calls.push(args);
      return native.sheetsSourceTargetResponse(...args);
    },
  };
  const options = {...commonOptions(), moon, names: ['target'], target};
  return {calls, target, moon, options, provider: prepareSheetsRangeTargetPages(options, project)};
}

test('Sheets range pages retain original metadata codec and original Reference without a transport or new issuer', () => {
  const f = rangeTargetFixture();
  f.options.columns[0].name = 'changed';
  f.options.range.sheetId = 999;
  f.options.limits.maxResponseBytes = 1;
  f.moon.sheetsSourceTargetResponse = () => assert.fail('same original codec is retained');
  const request = f.provider.fetchPage(frame);
  const original = prepareSheetsTargetRequest(f.moon, 'book');
  assert.equal(request.method, original.method);
  assert.equal(request.path, original.path);
  assert.equal(Object.hasOwn(request, 'body'), false);
  assert.deepEqual(request.query, []);
  assert.deepEqual(request.headers, [['accept', 'application/json']]);
  const page = f.provider.decodePage({accepted: true, statusCode: 200, body: targetBody}, frame);
  assert.equal(page.done, true);
  assert.equal(page.rows.length, 1);
  assert.equal(page.rows[0].target, f.target);
  assert.equal((f.calls[0].at(-1) as () => Buffer)(), targetBody);
});

test('Sheets range pages reject transport and original typed metadata refusal before delivery', () => {
  const f = rangeTargetFixture();
  assert.throws(() => f.provider.decodePage({accepted: false, get statusCode(): number {
    return assert.fail('rejected response never reads status');
  }, get body(): Buffer {return assert.fail('rejected response never reads body');}}, frame), {code: 'SheetsTargetUnverified'});
  const foreign = Buffer.from(targetBody.toString().replace('"book"', '"foreign"'));
  assert.throws(() => f.provider.decodePage({accepted: true, statusCode: 200, body: foreign}, frame),
    (error: CodecRefusal) => error.code === 'SheetsContractRefused' && error.cause.kind === 'ForeignSpreadsheet');
  const failure = new Error('OriginalNativeTargetFailure');
  const throwing = prepareSheetsRangeTargetPages({...f.options, moon: {...f.moon,
    sheetsSourceTargetResponse() {throw failure;}}}, project);
  assert.throws(() => throwing.decodePage({accepted: true, statusCode: 200, body: targetBody}, frame), error => error === failure);
  assert.equal(f.provider.onError(failure).cause, failure);
});

test('Sheets range pages preserve one original page and reject undeclared fields or coordinates', () => {
  const f = rangeTargetFixture();
  assert.throws(() => prepareSheetsRangeTargetPages({...f.options, names: ['foreign']}, project), {code: 'InvalidSheetsRangeTargetPages'});
  assert.throws(() => prepareSheetsRangeTargetPages({...f.options, range: {...range, sheetId: -0}}, project), {code: 'InvalidSheetsGridPages'});
  assert.throws(() => f.provider.fetchPage({pageIndex: 1, rowCount: 0}), {code: 'InvalidSheetsGridFrame'});
  assert.throws(() => f.provider.decodePage({accepted: true, statusCode: 200, body: targetBody},
    {pageIndex: 0, rowCount: 1}), {code: 'InvalidSheetsGridFrame'});
  const noColumns = prepareSheetsRangeTargetPages({...f.options, names: []}, project);
  assert.equal(noColumns.decodePage({accepted: true, statusCode: 200, body: targetBody}, frame).rows[0].target, f.target);
});
