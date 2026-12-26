// Independent response DATA and row oracle only. The existing HTTPS fixture
// owns server/auth/transport and the actual Host owns every read lifecycle.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

type RestRequest = Readonly<{method: string; target: string}>;

const original = JSON.parse(readFileSync(new URL('./connector.json', import.meta.url), 'utf8')) as Record<string, unknown>;
const rows = Object.freeze([
  Object.freeze({id: 'alpha', amount: 7, note: 'e\u0301'}),
  Object.freeze({id: 'beta', amount: 2, note: '東京'}),
  Object.freeze({id: 'gamma', amount: 11, note: ''}),
]);
const reply = (value: unknown, statusCode = 200) => ({statusCode, body: JSON.stringify(value)});

export function externalRestDefinition(origin: string) {
  const definition = structuredClone(original);
  definition.origin = origin;
  return definition;
}

export function externalRestProgram(connectorId: string) {
  return {version: 'actql/0.1', id: 'external-rest-read', stages: [{id: 'read',
    inputs: {customers: {connector: connectorId, resource: 'customers'} as {connector: string; resource: string; view?: string}},
    steps: [{select: ['id', 'amount', 'note'], as: 'selected'}],
    results: {rows: {from: 'selected', fields: ['id', 'amount', 'note']}}}],
    results: {rows: {from: {stage: 'read', result: 'rows'}}}};
}

export function projectCustomersQuery(connection: string, timed = false) {
  const observed = timed ? ', CURRENT_TIMESTAMP() AS observed' : '';
  return `SELECT id, amount, note${observed} FROM ${connection}.customers |> RESULT rows`;
}

export function externalRestProvider({mode = 'paged', pageSize}: Readonly<{mode?: string; pageSize?: number}> = {}) {
  if (!['empty', 'one', 'paged', 'provider-error', 'cursor-cycle', 'oversized'].includes(mode)) {
    throw new Error('UnknownExternalRestFixtureMode');
  }
  const requests: RestRequest[] = [];
  const firstPage = pageSize === undefined ? '/v1/customers' : `/v1/customers?limit=${pageSize}`;
  const secondPage = firstPage + (pageSize === undefined ? '?' : '&') + 'after=page-2';
  return Object.freeze({
    handle({method, target}: RestRequest) {
      assert.equal(method, 'GET');
      assert(target === firstPage || target === secondPage);
      requests.push({method, target});
      if (mode === 'provider-error') return reply({error: 'unavailable'}, 503);
      if (mode === 'empty') return reply({data: [], next_cursor: null});
      if (mode === 'one') return reply({data: [rows[0]], next_cursor: null});
      if (mode === 'oversized') return {statusCode: 200, body: ' '.repeat(257)};
      if (target === secondPage) return reply({data: [rows[2]],
        next_cursor: mode === 'cursor-cycle' ? 'page-2' : null});
      return reply({data: rows.slice(0, 2), next_cursor: 'page-2'});
    },
    requests() { return requests.map(value => ({...value})); },
    assertRequests() {
      assert.deepEqual(requests, [
        {method: 'GET', target: firstPage},
        ...(['paged', 'cursor-cycle'].includes(mode)
          ? [{method: 'GET', target: secondPage}] : []),
      ]);
    },
    assertRows(actual: unknown) {
      assert(!['provider-error', 'cursor-cycle', 'oversized'].includes(mode),
        'Refusal/failure fixtures have no success-row oracle');
      assert.deepEqual(actual, mode === 'empty' ? [] : mode === 'one' ? [rows[0]] : rows);
    },
  });
}
