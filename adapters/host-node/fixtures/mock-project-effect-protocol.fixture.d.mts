import type {DatabaseSync} from 'node:sqlite';

type Template = 'churn-risk-mock' | 'deal-review-mock';
type Variant = 'readme' | 'multiple-targets' | 'two-models' | 'two-models-whole' | 'two-models-mixed' | 'two-models-joined-whole' | 'two-models-joined-inputs';
type ExpectedAnswer = {changed: boolean; stage: string; next_step: string} | {level: string; reason: string};
type CustodyRun = Readonly<{namespaceId: string; authorityScopeCid: string; runDefinitionCid: string}>;
type CustodyStamp = {key: string; revision: number; bodySha: string};
type SealedInput = CustodyStamp & {payloadRevision: number; payloadSha: string; bytes: number; objects: number;
  requestCid: string; requestSha: string; physicalDigest: string; resultDefinition: string; logicalResult: string;
  schema: string; ref: CustodyRun; checkpointCid: string};

export function mockEffectInputCustody(db: DatabaseSync, directory: string, ref: CustodyRun,
  checkpointCid: string): SealedInput[];
export function mockEffectInputCustody(db: DatabaseSync, directory: string, ref: CustodyRun, checkpointCid: string,
  before: readonly SealedInput[]): {owner: CustodyStamp; payload: CustodyStamp; head: CustodyStamp; result: CustodyStamp; generation: string};

export function mockProjectWorkflowChecks(options?: {template?: Template; variant?: Variant}): Promise<{
  expected: Readonly<Record<string, ExpectedAnswer>>;
  checkRows(rows: readonly object[]): void;
  checkReview(review: object, summary: object, ref: object): void;
  expectedBytes(before: string): string;
}>;

export function checkMixedApplyOutcome(value: unknown): void;

export function startMockProjectSource<Execution extends {ref: unknown}>(options: {
  client: {check?(program: object, options: {kind: 'program'; scope: 'bound_input'}): Promise<unknown>;
    startSource(document: string, options: {format: 'json' | 'aql'; stopBefore: 'commit'}): Promise<Execution>};
  template: Template;
  variant: Variant;
  handoffPath: string;
  step<T>(name: string, operation: () => T): Promise<T>;
  readProgram?(path: string, encoding: 'utf8'): Promise<string>;
  writeHandoff?(path: string, body: string, options: {encoding: 'utf8'; mode: number; flag: 'wx'}): Promise<void>;
  save?(path: string, record: {ref: Execution['ref']; template: Template; variant: Variant}): unknown;
}): Promise<Execution>;
