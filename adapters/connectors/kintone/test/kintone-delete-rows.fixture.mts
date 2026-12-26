// The two approved rows arrive in descending order. The independent HTTPS
// provider admits each original revision once in canonical target order.
import assert from 'node:assert/strict';
import {kintoneApprovalInstallation} from '../../../../scripts/fixtures/kintone-approval/installed.fixture.mjs';
import {createRecordApprovalProviderState} from '../../../../scripts/fixtures/record-approval/provider-state.mjs';

export const token = 'loopback-only-record-approval-token';
export const recordPath = '/k/v1/records.json';
const first = {id: '9007199254740992', revision: '19', name: 'Archive early'};
const second = {id: '9007199254740993', revision: '9007199254740994', name: 'Archive late'};
export const control = {id: '9007199254740995', revision: '23', name: 'Keep'};
export const ordered = [first, second], displayed = [second, first];
export const program = [
  'SELECT r.`$id` AS id, r.Subject AS previous_name FROM kintone.inquiries AS r',
  "WHERE r.`$id` <> '9007199254740995' ORDER BY id DESC",
  '|> ASSERT UNIQUE BY (id) |> RESULT deleted |> EFFECT DELETE kintone.inquiries ID id;',
].join('\n');

export function kintoneDeleteRowsProvider() {
  const installation = kintoneApprovalInstallation({recordId: first.id, previousName: first.name,
    controlId: control.id, controlName: control.name}, 'delete');
  const state = createRecordApprovalProviderState({
    targets: ordered.map(row => [row.id, row] as const), control, keyOf: row => row.id,
    writes: ordered.map(row => ({key: row.id, operation: 'delete'})),
  });
  const form = installation.provider.routes.find(route => route.pathname.endsWith('/app/form/fields.json'));
  assert(form);
  const record = ({id, revision, name}: typeof first) => ({
    $id: {type: '__ID__', value: id}, $revision: {type: '__REVISION__', value: revision},
    Subject: {type: 'SINGLE_LINE_TEXT', value: name}, Tags: {type: 'MULTI_SELECT', value: ['red']},
    Computed: {type: 'SINGLE_LINE_TEXT', value: 'server'},
  });
  const records = state.route('POST', recordPath, request => {
    const body = JSON.parse(request.body);
    if (request.headers['x-http-method-override'] === 'DELETE') {
      const target = ordered[state.snapshot().writes];
      assert(target, 'Unexpected additional DELETE');
      assert.deepEqual(body, {app: '12', ids: [target.id], revisions: [target.revision]});
      state.apply('delete', target.id, null);
      return {};
    }
    assert.equal(request.headers['x-http-method-override'], 'GET');
    assert.deepEqual(Object.keys(body).sort(), ['app', 'fields', 'query']);
    assert.deepEqual(body.fields, ['$id', '$revision', 'Computed', 'Subject', 'Tags']);
    assert.equal(body.app, '12');
    if (body.query === 'order by $id asc limit 2') return {records: ordered.map(record), totalCount: null};
    if (body.query === `$id > ${second.id} order by $id asc limit 2`) return {records: [record(control)], totalCount: null};
    const target = ordered.find(row => body.query === `$id in (${row.id}) order by $id asc limit 1`);
    assert(target);
    const held = state.target(target.id);
    return {records: held ? [record(held)] : [], totalCount: null};
  });
  return {installation, routes: [form, records], snapshot: state.snapshot};
}
