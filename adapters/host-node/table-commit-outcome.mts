// Project only the original Catalog response through the selected Connector.
type Limits = Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
type Binding = Readonly<{operationWire: string; preview: unknown; memberIndex: number}>;
type Control = Readonly<{
  tablePreviewLedgerBinding(preview: object): Binding;
  tablePreviewCommitOutcome(preview: object, responseWire: unknown, statusCode: number, limits: Limits): string;
}>;
type StoredResponse = Readonly<{responseBytes: Uint8Array; statusCode: number}>;
type ProjectionOptions = Readonly<{
  control: Control; tablePreview: object; limits: Limits;
  bridge: Readonly<{projectCommitResponse?(input: Readonly<{
    control: Control; responseWire: string; statusCode: number; limits: Limits;
  }>): unknown}>;
}>;

export function projectOriginalTableCommitResponse(
  {control, tablePreview, bridge, limits}: ProjectionOptions, saved: StoredResponse,
) {
  if (!Number.isSafeInteger(limits?.maxWireBytes) || limits.maxWireBytes < 1 ||
      saved.responseBytes.byteLength > limits.maxWireBytes) {
    throw Object.assign(new Error('TableCommitResponseLimit'),
      {code: 'TableCommitResponseLimit'});
  }
  const wire = new TextDecoder('utf-8', {fatal: true}).decode(saved.responseBytes);
  if (typeof bridge?.projectCommitResponse !== 'function') {
    throw Object.assign(new Error('MissingTableCommitProjector'),
      {code: 'MissingTableCommitProjector'});
  }
  const logicalWire = bridge.projectCommitResponse({control, responseWire: wire,
    statusCode: saved.statusCode, limits});
  return control.tablePreviewCommitOutcome(tablePreview, logicalWire, saved.statusCode, limits);
}
