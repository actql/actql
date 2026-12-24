// Actual portable Sheets codecs with pure provider callbacks. No credential,
// physical send, charge, RowRun, Account, normal installation or Saved scope.
import assert from 'node:assert/strict';
import test from 'node:test';
import {prepareSheetsTargetRequest,projectSheetsTarget} from '../site/sheets-exchange.mjs';
import {isEffectPreparationRefusal} from '../../../host-common/effect-preparation-result.mjs';
import {columns,sheetsRoutes} from './sheets-api.fixture.mjs';
type Provider = Parameters<typeof projectSheetsTarget>[0]['moon'];
type ContractFailure = Readonly<{code?: string; cause: Readonly<{kind?: string}>}>;
const moon=(await import(process.env.ACTQL_TEST_SHEETS_PROVIDER_MODULE??
  new URL('../../../../_build/js/release/build/connectors/sheets/host_node/host_node.js',import.meta.url).href)) as Provider;
const range={sheetId:0,startRow:0,endRow:4,startColumn:0,endColumn:3};
test('actual Sheets metadata projection preserves original target refusal separately from transport rejection',()=>{
  const request=prepareSheetsTargetRequest(moon,'book');assert.equal(request.method,'GET');
  assert.equal(Object.hasOwn(request,'body'),false);
  assert.equal(new URL(request.path,'https://fixture.invalid').searchParams.get('fields'),
    'spreadsheetId,sheets(properties(sheetId,sheetType,gridProperties(rowCount,columnCount)))');
  const body=Buffer.from(JSON.stringify(sheetsRoutes({}).find(route=>route.method==='GET')!.handle().body));
  const selected={moon,spreadsheetId:'book',columns,range,appendSheetId:7};
  assert.equal(projectSheetsTarget({...selected,response:{accepted:true,statusCode:200,body}}),undefined);
  assert.throws(()=>projectSheetsTarget({...selected,response:{accepted:false,statusCode:200,body}}),
    error=>(error as ContractFailure).code==='SheetsTargetUnverified'&&!isEffectPreparationRefusal(error));
  const foreign=Buffer.from(body.toString().replace('"book"','"foreign"'));
  assert.throws(()=>projectSheetsTarget({...selected,response:{accepted:true,statusCode:200,body:foreign}}),
    error=>(error as ContractFailure).code==='SheetsContractRefused'&&(error as ContractFailure).cause.kind==='ForeignSpreadsheet'&&isEffectPreparationRefusal(error));
});
