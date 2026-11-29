import {checked} from '../../../host-common/runtime-result.mjs';
import {sendRawKintoneDelete} from './kintone-record-delete.mjs';

const fail: (code: string) => never = code => {throw Object.assign(new Error(code), {code});};
const positive = (value: number) => Number.isSafeInteger(value) && value > 0 && value <= 2147483647;

type MappingRuntime = Readonly<{
  clientProgramKintoneDeleteMappingMatchesDeclaration(mapping: unknown, declaration: unknown): boolean;
  clientProgramKintoneDeleteMappingMatchesRequest(mapping: unknown, request: unknown): boolean;
}>;
type OutcomeRuntime = MappingRuntime & Readonly<{
  clientProgramKintoneDeletePreviewOutcome(mapping: unknown, request: unknown,
    response: unknown, preview: unknown, memberIndex: number, rowIndex: number,
    values: unknown, bounds: unknown): unknown;
  clientProgramKintoneDeletePreviewOutcomeMatches(projected: unknown, mapping: unknown,
    request: unknown, preview: unknown, memberIndex: number, rowIndex: number): boolean;
  clientProgramKintoneDeletePreviewOutcomeWire(projected: unknown): string;
  clientProgramKintoneDeletePreviewOutcomeRowCid(projected: unknown): string;
  clientProgramKintoneDeletePreviewOutcomeResponseSha256(projected: unknown): string;
  clientProgramKintoneValueLimits(columns: number, names: number, nodes: number,
    depth: number, text: number): unknown;
  clientProgramKintoneMutationLimits(rows: number, identity: number, comparison: number,
    bytes: number, nodes: number, depth: number): unknown;
  clientProgramKintoneDeleteBody(request: unknown): string;
}>;
type Mapping = Readonly<{mapping: unknown; declaration: unknown}>;
type Send = Mapping & Omit<Parameters<typeof sendRawKintoneDelete>[0], 'moon'> &
  Readonly<{moon: Parameters<typeof sendRawKintoneDelete>[0]['moon'] & MappingRuntime}>;
type OutcomeLimits = Readonly<Record<'maxRequestBytes' | 'maxResponseBytes' | 'maxNodes' |
  'maxDepth' | 'maxRows' | 'maxIdentityBytes' | 'maxComparisonWork' | 'maxColumns' |
  'maxNameUnits' | 'maxValueNodes' | 'maxValueDepth' | 'maxValueTextBytes', number>>;
type Outcome = Mapping & Readonly<{moon: OutcomeRuntime; request: unknown; response: unknown;
  preview: unknown; memberIndex: number; rowIndex: number; limits: OutcomeLimits}>;

function originalMapping(moon: MappingRuntime, mapping: unknown, declaration: unknown) {
  if (typeof moon?.clientProgramKintoneDeleteMappingMatchesDeclaration !== 'function' ||
      typeof moon?.clientProgramKintoneDeleteMappingMatchesRequest !== 'function') {
    fail('KintoneDeleteExecutionRuntimeUnavailable');
  }
  if (!mapping || !declaration ||
      !moon.clientProgramKintoneDeleteMappingMatchesDeclaration(mapping, declaration)) {
    fail('ForeignKintoneDeleteMapping');
  }
}

// The original Effect Owner must already hold its durable claim. This adds
// only the selected Mapping correspondence, never a claim, retry or cleanup.
export async function sendMappedKintoneDelete({moon, mapping, declaration, request, ...options}: Send) {
  originalMapping(moon, mapping, declaration);
  if (!moon.clientProgramKintoneDeleteMappingMatchesRequest(mapping, request)) {
    fail('ForeignKintoneDeleteRequest');
  }
  return sendRawKintoneDelete({...options, moon, request});
}

// Classify one typed response against one exact admitted Preview row. Physical
// custody, authority, approval, saved-response receipt and Ledger settlement
// remain independent obligations of the original Effect and Credential owners.
export function projectMappedKintoneDeleteOutcome({moon, mapping, declaration,
  request, response, preview, memberIndex, rowIndex, limits}: Outcome) {
  originalMapping(moon, mapping, declaration);
  const names = ['clientProgramKintoneDeletePreviewOutcome',
    'clientProgramKintoneDeletePreviewOutcomeWire', 'clientProgramKintoneDeletePreviewOutcomeRowCid',
    'clientProgramKintoneDeletePreviewOutcomeResponseSha256', 'clientProgramKintoneDeletePreviewOutcomeMatches',
    'clientProgramKintoneValueLimits', 'clientProgramKintoneMutationLimits',
    'clientProgramKintoneDeleteBody'] as const;
  if (names.some(name => typeof moon?.[name] !== 'function')) {
    fail('KintoneDeleteOutcomeRuntimeUnavailable');
  }
  if (!Number.isSafeInteger(memberIndex) || memberIndex < 0 ||
      !Number.isSafeInteger(rowIndex) || rowIndex < 0 ||
      !(['maxRequestBytes', 'maxResponseBytes', 'maxNodes', 'maxDepth', 'maxRows',
        'maxIdentityBytes', 'maxComparisonWork', 'maxColumns', 'maxNameUnits',
        'maxValueNodes', 'maxValueDepth', 'maxValueTextBytes'] as const)
        .every(name => positive(limits?.[name]))) fail('InvalidKintoneDeleteOutcome');
  if (Buffer.byteLength(moon.clientProgramKintoneDeleteBody(request)) > limits.maxRequestBytes) {
    fail('InvalidKintoneDeleteOutcome');
  }
  const values = moon.clientProgramKintoneValueLimits(limits.maxColumns, limits.maxNameUnits,
    limits.maxValueNodes, limits.maxValueDepth, limits.maxValueTextBytes);
  const bounds = moon.clientProgramKintoneMutationLimits(limits.maxRows,
    limits.maxIdentityBytes, limits.maxComparisonWork, limits.maxResponseBytes,
    limits.maxNodes, limits.maxDepth);
  const projected = checked(moon.clientProgramKintoneDeletePreviewOutcome(mapping,
    request, response, preview, memberIndex, rowIndex, values, bounds));
  if (!moon.clientProgramKintoneDeletePreviewOutcomeMatches(projected,
    mapping, request, preview, memberIndex, rowIndex)) fail('ForeignKintoneDeleteOutcome');
  const outcome: unknown = JSON.parse(moon.clientProgramKintoneDeletePreviewOutcomeWire(projected));
  return Object.freeze({kind: 'typed-success-response', projected, outcome,
    rowPreviewCid: moon.clientProgramKintoneDeletePreviewOutcomeRowCid(projected),
    responseSha256: moon.clientProgramKintoneDeletePreviewOutcomeResponseSha256(projected)});
}
