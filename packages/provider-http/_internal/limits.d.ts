export type ProjectionLimits = Readonly<{
  maxBytes: number; maxNodes: number; maxDepth: number;
  maxFrames: number; maxWork: number;
}>;
export type RequestLimits = Readonly<{
  maxBytes: number; maxHeaderBytes: number; maxHeaders: number;
}>;
export type ResponseLimits = Readonly<{
  maxBytes: number; maxChunkBytes: number; maxChunks: number;
  maxHeaderBytes: number; observedHeaders?: readonly string[];
}>;
/** Borrowed existing Host selections. These DATA types issue no grants. */
export type QuantityCapacity = Readonly<{
  limits: Readonly<{tokens: bigint; costUnits: bigint; durationMs: bigint}>;
  perAttempt: Readonly<{tokens: bigint; costUnits: bigint; durationMs: bigint}>;
}>;
