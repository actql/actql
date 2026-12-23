import type {IncomingMessage, ServerResponse} from 'node:http';
import type {createAuthorizationGate} from '../../../host-common/authorization-gate.mjs';

type AccountRuntime = NonNullable<NonNullable<Parameters<typeof createAuthorizationGate>[0]>['runtime']>;

// Only the existing Common methods used by the Calendar RowRun fixture.
// Nominal results go back through the original Common checks.
export type CalendarRowRuntime = AccountRuntime & Readonly<{
  clientProgramRowSourceRestoreRelationDeclaration(connectorId: string, registration: string,
    revision: string, declaration: string, mappings: undefined): unknown;
  clientProgramRowSourceDeclarationJson(original: unknown): string;
  clientProgramCheckEnvironment(wire: string, evidenceCid: string, sourceMap: boolean,
    graph: boolean, rel: boolean, worker: boolean, partial: boolean, model: boolean, effects: boolean): unknown;
  clientProgramPrepareEffectFreeWithParameters(wire: string, format: string, environment: unknown, parameters: undefined): unknown;
  clientProgramPreparationReady(original: unknown): unknown;
  clientProgramPreparationIssueCode(original: unknown): string;
  clientPrepareInstalledSequenceContracts(registry: string, values: string, fragment: string, ordered: string): unknown;
  clientProgramPrepareLocalQueryRequirement(program: unknown, stage: number, input: number,
    contracts: unknown, values: string, fragment: string, ordered: string): unknown;
  clientProgramRowSourcePrepareAcquisition(declaration: unknown, requirement: unknown, query: string, evidence: string): unknown;
  clientProgramAcquisitionLedger(sources: number, tasks: number, transfer: bigint,
    retention: bigint, execution: bigint, attempts: number): unknown;
  clientProgramRowSourceStartAccounted(acquisition: unknown, id: string, verify: () => boolean,
    ledger: unknown, transfer: bigint, execution: bigint): unknown;
  clientProgramRowSourceBegin(run: unknown, bytes: number, pageRows: number, rows: number, cursor: undefined): unknown;
  clientProgramRowSourceChargePage(run: unknown, body: ArrayBufferView): unknown;
  clientProgramRowSourceAcceptChargedPage(run: unknown, charge: unknown, wire: Uint8Array): unknown;
  clientProgramRowSourceFinish(run: unknown): unknown;
  clientProgramRowSourceCaptureBegin(run: unknown): unknown;
  clientProgramRowSourceCaptureAdvance(run: unknown, work: number): unknown;
  clientProgramRowSourceCapture(run: unknown): unknown;
  clientProgramRowSourceCaptureSource(capture: unknown): unknown;
  clientProgramIdentifyCapturedSourceRelation(source: unknown): unknown;
  clientProgramCapturedSourceRowCount(source: unknown): number;
  clientProgramMultiCapturedLedgerUsage(ledger: unknown): unknown;
  clientProgramRowSourceCloseAccounted(run: unknown): unknown;
}>;

export type CalendarTestContext = Readonly<{
  after(close: () => Promise<void>): unknown;
  diagnostic(message: string): unknown;
}>;
export type CalendarTestRequest = {
  path: string | undefined; authorization: string | undefined; method: string | undefined;
};
export type CalendarTestState<Row, Request extends CalendarTestRequest = CalendarTestRequest> = {
  pages: string[]; requests: Request[]; charges: number; resolutions: number; rows: Row[];
  status: number; secret: string;
  beforeResponse?: (request: IncomingMessage, response: ServerResponse) => unknown;
  resolved?: () => unknown;
};
