import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {checked} from '../../../host-common/runtime-result.mjs';
import {prepareSheetsAppend} from '../site/sheets-exchange.mjs';
import {sheetsRangeReference} from '../host/sheets-range-command.mjs';
import {contentCid} from '../../../../scripts/fixtures/configuration-wire.mjs';
type AppendInput = Parameters<typeof prepareSheetsAppend>[0];
type Provider = AppendInput['moon'] & Parameters<typeof sheetsRangeReference>[0]['moon'];
type AppendBaseline = Omit<AppendInput, 'moon'> & Readonly<{body: string; path: string; requestCid: string}>;
const moon = await import(new URL('../../../../_build/js/release/build/connectors/sheets/host_node/host_node.js', import.meta.url).href) as Provider;
const original = JSON.parse(readFileSync(new URL('./fixtures/append-owned-baseline.json', import.meta.url), 'utf8')) as AppendBaseline;

test('append shares the portable request preimage owner and original fixed bytes', () => {
  const request = prepareSheetsAppend({...original, moon});
  assert.equal(request.body, original.body);
  assert.equal(request.path, original.path);
  assert.equal(request.requestCid, original.requestCid);
  const hash = createHash('sha256');
  for (const value of ['actql-sheets-append-request/0.1', original.origin,
    'POST', original.path, original.body]) {
    const bytes = Buffer.from(value);
    hash.update(`${bytes.length}:`); hash.update(bytes);
  }
  assert.equal(request.requestCid, `sha256:${hash.digest('hex')}`);
  for (const [origin, path, body] of [
    ['https://foreign.example.test', original.path, original.body],
    [original.origin, original.path + '?foreign=1', original.body],
    [original.origin, original.path, original.body.normalize('NFC')],
    [original.origin, original.path, original.body + '\n'],
  ]) assert.notEqual(checked(moon.sheetsAppendRequestIdentity(origin, path, body)), original.requestCid);
});

test('append retains original pre-request refusal and literal value rules', () => {
  assert.throws(() => prepareSheetsAppend({...original, moon, spreadsheetId: '../foreign'}),
    {code: 'InvalidSheetsSpreadsheetId'});
  for (const value of [{...original.value, text: ''}, {...original.value, text: null},
    {...original.value, flag: null}, {...original.value, number: []}]) {
    assert.throws(() => prepareSheetsAppend({...original, moon, value}),
      {code: 'SheetsContractRefused'});
  }
});

test('the original vector detects a same-typed path/body role swap at the real provider boundary', () => {
  const mutant = {...moon, sheetsAppendRequestIdentity: (origin: string, path: string, body: string) =>
    moon.sheetsAppendRequestIdentity(origin, body, path)};
  const request = prepareSheetsAppend({...original, moon: mutant});
  assert.equal(request.body, original.body, 'fixture and real body codec remain valid');
  assert.throws(() => assert.equal(request.requestCid, original.requestCid),
    {code: 'ERR_ASSERTION'}, 'the unchanged identity oracle catches the role mutation, not setup');
});

test('range identity rejects negative zero before scalar ABI erasure, like the original identity preimage', () => {
  const token = `sha256:${'a'.repeat(64)}`;
  const range = {sheetId: 7, startRow: 0, endRow: 2, startColumn: 0, endColumn: 3};
  for (const field of Object.keys(range)) {
    const invalid = {...range, [field]: -0};
    assert.throws(() => contentCid({version: 'actql-sheets-range/0.1', range: invalid}),
      {code: 'InvalidCanonicalNumber'});
    assert.throws(() => sheetsRangeReference({moon,
      site: {apiOrigin: original.origin, spreadsheetId: original.spreadsheetId, gridRange: invalid},
      catalogCid: token, bindingCid: token}), {code: 'InvalidCanonicalNumber'});
  }
});
