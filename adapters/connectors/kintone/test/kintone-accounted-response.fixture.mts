// Test-only original Accounted RowRun assembly, not a normal funding quote.
import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {checked} from '../../../host-common/runtime-result.mjs';
import {rowSourceCheckEnvironment} from '../../../host-node/installed-row-source.mjs';
type Runtime = Readonly<{
  clientProgramKintoneDeclareRecords(catalog: unknown, prior: unknown, fields: readonly string[],
    registration: string, connectorRevision: string, resource: string, values: unknown, limits: unknown): unknown;
  clientProgramKintoneValueLimits(columns: number, names: number, nodes: number, depth: number, bytes: number): unknown;
  clientProgramKintoneDeclarationLimits(bytes: number, nodes: number, depth: number, views: number, fields: number): unknown;
  clientProgramKintoneRecordDeclaration(original: unknown): unknown;
  clientProgramRowSourceDeclarationJson(declaration: unknown): string;
  clientProgramCheckEnvironment(wire: string, cid: string, untrusted: boolean, image: boolean,
    files: boolean, effects: boolean, native: boolean, model: boolean, extra: boolean): unknown;
  clientProgramPrepareEffectFreeWithParameters(program: string, format: string, environment: unknown, parameters: unknown): unknown;
  clientProgramPreparationReady(outcome: unknown): unknown;
  clientPrepareInstalledSequenceContracts(registry: string, values: string, fragment: string, ordered: string): unknown;
  clientProgramPrepareLocalQueryRequirement(program: unknown, stage: number, task: number,
    contracts: unknown, values: string, fragment: string, ordered: string): unknown;
  clientProgramKintonePrepareRead(original: unknown, requirement: unknown, query: string, evidence: string): unknown;
  clientProgramAcquisitionLedger(tasks: number, acquisitions: number, transfer: bigint, retention: bigint,
    execution: bigint, attempts: number): unknown;
  clientProgramKintoneReadAcquisition(prepared: unknown): unknown;
  clientProgramRowSourceStartAccounted(acquisition: unknown, requestId: string, stopped: () => boolean,
    ledger: unknown, response: bigint, retained: bigint): unknown;
  clientProgramRowSourceBegin(run: unknown, bytes: number, pages: number, requests: number, budget: unknown): unknown;
  clientProgramRowSourceBorrowResponses(run: unknown, acquisition: unknown): unknown;
  clientProgramRowSourceBindResponseCleanup(reader: unknown, stopped: () => boolean): unknown;
  clientProgramRowSourceChargePage(run: unknown, body: Uint8Array): unknown;
  clientProgramRowSourceConsumeObservationCharge(run: unknown, charge: unknown): unknown;
  clientProgramMultiCapturedLedgerUsage(ledger: unknown): unknown;
  clientProgramRowSourceCloseAccounted(run: unknown): unknown;
  clientProgramRowSourceCapture(run: unknown): unknown;
}>;
const common = await import(new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href) as Runtime;

const repo = new URL('../../../../', import.meta.url);
const read = (name: string) => readFile(new URL(name, repo), 'utf8');

export async function accountedKintoneResponses(catalog: unknown, stopped: () => boolean,
  {fields, programId}: Readonly<{fields: readonly string[]; programId: string}>) {
  const original = checked(common.clientProgramKintoneDeclareRecords(catalog,
    undefined, fields, 'kintone', 'kintone/0.1', 'inquiries',
    common.clientProgramKintoneValueLimits(8, 512, 1000, 16, 8192),
    common.clientProgramKintoneDeclarationLimits(200000, 20000, 20, 16, 16)));
  const declaration = common.clientProgramKintoneRecordDeclaration(original);
  const declared = JSON.parse(common.clientProgramRowSourceDeclarationJson(declaration));
  const environment = rowSourceCheckEnvironment(await read('spec/local-check-environment.json'), declared);
  const check = common.clientProgramCheckEnvironment(environment.wire,
    environment.evidenceCid, false, false, true, false, false, false, false);
  assert.ok(check);
  const outcome = common.clientProgramPrepareEffectFreeWithParameters(JSON.stringify({
    version: 'actql/0.1', id: programId, stages: [{id: 'scan',
      inputs: {remote: {connector: 'kintone', resource: 'inquiries', view: 'records'}},
      steps: [{filter: 'true', as: 'all_rows'}, {select: ['$id'], as: 'output'}],
      results: {r: {from: 'output', fields: ['$id']}}}],
    results: {r: {from: {stage: 'scan', result: 'r'}}}}), 'json', check, undefined);
  const program = common.clientProgramPreparationReady(outcome);
  assert.ok(program);
  const [registry, aoa, query, evidence] = await Promise.all([
    read('spec/dependencies/aoa-pipeline-registry.json'), read('spec/contracts/actql-aoa.json')
      .then((text): {execution_contracts: Readonly<Record<string, unknown>>} => JSON.parse(text)),
    read('spec/contracts/actql-query-acquisition.json'), read('spec/contracts/actql-query-process-evidence.json')]);
  const values = JSON.stringify(aoa.execution_contracts['REL.values']);
  const fragment = JSON.stringify(aoa.execution_contracts['ACTQL.expression_fragment/0.1']);
  const ordered = JSON.stringify(aoa.execution_contracts['REL.derive.ordered']);
  const sequenceContracts = checked(common.clientPrepareInstalledSequenceContracts(registry, values, fragment, ordered));
  const requirement = checked(common.clientProgramPrepareLocalQueryRequirement(program, 0, 0,
    sequenceContracts, values, fragment, ordered));
  const prepared = checked(common.clientProgramKintonePrepareRead(original, requirement, query, evidence));
  // Explicit independent fixture units, never a normal physical funding quote.
  const ledger = checked(common.clientProgramAcquisitionLedger(1, 1, 65536n, 100000000n, 100000000n, 0));
  const acquisition = common.clientProgramKintoneReadAcquisition(prepared);
  const run = checked(common.clientProgramRowSourceStartAccounted(
    acquisition, randomUUID(), stopped, ledger, 65536n, 32768n));
  checked(common.clientProgramRowSourceBegin(run, 8192, 2, 2, undefined));
  const borrow = checked(common.clientProgramRowSourceBorrowResponses(run, acquisition));
  checked(common.clientProgramRowSourceBindResponseCleanup(borrow, stopped));
  return {
    charge: (body: Uint8Array) => checked(common.clientProgramRowSourceChargePage(run, body)),
    consume: (charge: unknown) => checked(common.clientProgramRowSourceConsumeObservationCharge(run, charge)),
    usage: () => common.clientProgramMultiCapturedLedgerUsage(ledger),
    close: () => checked(common.clientProgramRowSourceCloseAccounted(run)),
    assertNoCapture: () => assert.throws(() => checked(common.clientProgramRowSourceCapture(run)),
      {code: 'MoonBitHostFailure'}),
  };
}

