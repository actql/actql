// Request codec tests intentionally exercise the actual debug Common module.
// The clean ordinary TypeScript build runs before that JS artifact exists.
declare module '*_build/js/debug/build/connectors_builtin_node/connectors_builtin_node.js' {
  type Release = typeof import('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
  export const clientProgramKintoneDeclarationLimits: Release['clientProgramKintoneDeclarationLimits'];
  export const clientProgramKintoneDeclareRecords: Release['clientProgramKintoneDeclareRecords'];
  export const clientProgramKintoneFormLimits: Release['clientProgramKintoneFormLimits'];
  export const clientProgramKintonePrepareDeleteMapping: Release['clientProgramKintonePrepareDeleteMapping'];
  export const clientProgramKintoneProjectForm: Release['clientProgramKintoneProjectForm'];
  export const clientProgramKintoneValueLimits: Release['clientProgramKintoneValueLimits'];
  export function clientProgramKintonePrepareUpdateMapping(declaration: unknown, resource: string,
    targetFields: readonly {target: string; field: string; null_behavior: string}[],
    approval: string, limits: unknown): unknown;
  export const clientProgramSerializationCapacityBytes: Release['clientProgramSerializationCapacityBytes'];
  export function clientProgramKintoneKeyUpsertMappingConstructionCapacity(declaration: unknown, field: string,
    fields: number, units: bigint, limits: unknown): unknown;
  export function clientProgramKintonePrepareKeyUpsertMapping(declaration: unknown, resource: string, key: string,
    fields: readonly {target: string; field: string; null_behavior: string}[], limits: unknown): unknown;
  export function clientProgramKintoneLookupResponse(lookup: unknown, status: number, observed: Uint8Array, limits: unknown): unknown;
  export function clientProgramKintoneRestoreKeyUpsertExecution(mapping: unknown, identity: string, input: Uint8Array,
    observed: Uint8Array, branch: 'create' | 'update', body: string, maxBytes: number, lookup: unknown,
    pages: unknown, values: unknown, write: unknown, request: unknown, before: unknown): unknown;
  export function clientProgramKintoneUpdateBody(request: unknown): string;
  export function clientProgramKintoneDeleteBody(request: unknown): string;
}
