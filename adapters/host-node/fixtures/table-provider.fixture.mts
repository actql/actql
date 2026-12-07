// An independent fixture provider for the common Table owners. These bytes
// represent a synthetic backend with no process, filesystem or Catalog.
import {createHash} from 'node:crypto';
import {canonicalText} from '../../../scripts/check-canonical-json.mjs';
import {expectedLogicalTableReceipt} from './table-logical-receipt.mjs';

const identity = (body: object) => 'sha256:' + createHash('sha256').update(canonicalText(body)).digest('hex');
const refusal = () => Object.assign(new Error('Fixture Table provider rejected its input'), {code: 'MoonBitHostFailure'});
const mappingVersion = 'fixture-table-mapping/0.1';

export function issueFixtureTableMapping({artifact}: {artifact: unknown}) {
  const value = artifact as {wire: string};
  const {result_schema_cid: schemaCid} = JSON.parse(value.wire);
  const body = {version: mappingVersion, schema_cid: schemaCid};
  const mappingCid = identity(body);
  return {wire: canonicalText({...body, mapping_cid: mappingCid}), identity: mappingCid};
}

export function admitFixtureTableMapping({mappingWire}: {mappingWire: string}) {
  const {mapping_cid: mappingCid, ...body} = JSON.parse(mappingWire);
  if (body.version !== mappingVersion || identity(body) !== mappingCid) throw refusal();
  return {wire: canonicalText({...body, mapping_cid: mappingCid}), identity: mappingCid as string};
}

export function projectFixtureTableResponse({responseWire, statusCode}: {responseWire: string; statusCode: number}) {
  const response = JSON.parse(responseWire);
  if (statusCode === 409 && response.ok === false && Object.hasOwn(response, 'result') &&
      Object.keys(response).length === 2) return responseWire;
  if (statusCode !== 200 || response.ok !== true || Object.keys(response).length !== 2 ||
      response.result === null || typeof response.result !== 'object') throw refusal();
  const {receipt_cid: physicalCid, ...facts} = response.result;
  if (identity(facts) !== physicalCid) throw refusal();
  return canonicalText({ok: true, result: expectedLogicalTableReceipt(response.result)});
}

export function supportsFixtureTableOperation({action, kind}: {action: string; kind: unknown}) {
  return (action === 'create' || action === 'replace') && kind === 'relation';
}
