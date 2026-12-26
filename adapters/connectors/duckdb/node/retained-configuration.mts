import {DuckDBTransportError, validateLimits} from './configuration.mjs';

type LimitInput = Parameters<typeof validateLimits>[0];

type RetainedConfiguration = Readonly<{parentDirectory: string; maxFrameBytes: number;
  wire: Readonly<Record<string, number>>}>;
type UncheckedConfiguration = {parentDirectory?: unknown; maxFrameBytes?: number;
  wire?: Readonly<Record<string, number | undefined>>};

const prepared = new WeakSet<object>();

// Pure operator configuration: never accepts a Store, runtime or verifier.
export function retainedConfiguration(input: unknown): RetainedConfiguration {
  if (prepared.has(input as object)) return input as RetainedConfiguration;
  const keys = ['max_bytes', 'max_nodes', 'max_depth', 'max_columns', 'max_order_work'];
  const wire = Object.fromEntries(keys.map(key => [key, (input as UncheckedConfiguration | null | undefined)?.wire?.[key]]));
  const parentDirectory = (input as UncheckedConfiguration | null | undefined)?.parentDirectory;
  const maxFrameBytes = (input as UncheckedConfiguration | null | undefined)?.maxFrameBytes;
  if (typeof parentDirectory !== 'string' || !parentDirectory.length ||
      !Number.isSafeInteger(maxFrameBytes) || maxFrameBytes! < 1 || maxFrameBytes! > 16 * 1024 * 1024 ||
      Object.values(wire).some(value => !Number.isSafeInteger(value) || value! < 0 || value! > 2147483647)) {
    throw new DuckDBTransportError('InvalidRetainedConfiguration');
  }
  const result = Object.freeze({ parentDirectory, maxFrameBytes, wire: Object.freeze(wire) });
  prepared.add(result);
  return result as RetainedConfiguration;
}

type PreparedConfiguration = Readonly<{
  transportLimits: LimitInput; importLimits: Readonly<{maxRows: number | undefined; maxCells: number | undefined}>;
  retainedOutput: ReturnType<typeof retainedConfiguration> | undefined;
  managedOutput: ReturnType<typeof retainedConfiguration> | undefined;
}>;
declare const strategyConfigurationBrand: unique symbol;
type StrategyConfiguration = Readonly<{[strategyConfigurationBrand]: true}>;

const configurations = new WeakMap<object, PreparedConfiguration>();

export function prepareDuckDBStrategyConfiguration({
  transportLimits, importLimits, retainedOutput, managedOutput,
}: {transportLimits: LimitInput; importLimits?: {maxRows?: number; maxCells?: number};
  retainedOutput?: unknown; managedOutput?: unknown}) {
  const validated = validateLimits(transportLimits);
  if (validated.maxContainerBytes !== undefined) throw new DuckDBTransportError('InvalidLimits');
  const transport = Object.freeze(Object.fromEntries<number | undefined>([
    'maxRows', 'maxCells', 'maxTransportBytes', 'maxSqlBytes', 'maxParameters',
    'maxColumns', 'memoryBytes', 'threads', 'cancelWaitMs', 'maxChunkRows', 'maxChunkBytes', 'maxSourceRows',
  ].map(key => [key, validated[key]])));
  const imports = Object.freeze({maxRows: importLimits?.maxRows, maxCells: importLimits?.maxCells});
  for (const value of Object.values(imports)) {
    if (!Number.isSafeInteger(value) || value! < 0) throw new DuckDBTransportError('InvalidImportLimits');
  }
  const retained = retainedOutput === undefined ? undefined : retainedConfiguration(retainedOutput);
  const managed = managedOutput === undefined ? undefined : retainedConfiguration(managedOutput);
  if (retained && managed) throw new DuckDBTransportError('ConflictingOutputProfiles');
  if (retained && (retained.wire.max_bytes < 1 || retained.maxFrameBytes > transport.maxTransportBytes!)) {
    throw new DuckDBTransportError('InvalidRetainedConfiguration');
  }
  if (managed && (managed.wire.max_bytes < 1 || managed.maxFrameBytes > transport.maxTransportBytes!)) {
    throw new DuckDBTransportError('InvalidRetainedConfiguration');
  }
  const handle = Object.freeze({}) as StrategyConfiguration;
  configurations.set(handle, Object.freeze({
    transportLimits: transport,
    importLimits: imports,
    retainedOutput: retained,
    managedOutput: managed,
  }));
  return handle;
}

// Connector-internal interpretation, never a generic Host configuration reader.
export function preparedStrategyConfiguration(handle: unknown) {
  const configuration = configurations.get(handle as object);
  if (!configuration) throw new DuckDBTransportError('UnpreparedStrategyConfiguration');
  return configuration;
}
