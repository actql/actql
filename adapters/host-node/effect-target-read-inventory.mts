export type ReadTuple = Readonly<{connection: string; resource: string; operation: 'read'}>;
type PhysicalBinding = Readonly<Record<string, unknown> & {version: string}>;
export type EffectTarget = Readonly<{
  index: number; readTuple: ReadTuple; physicalBindings: readonly PhysicalBinding[];
}>;

export const EFFECT_TARGET_CONTINUATION = 'actql-effect-target-read-continuation/0.1';
