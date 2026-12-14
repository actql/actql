// Connector-private physical transport. This does not grant completion, own
// resource cleanup or replace MoonBit value/guard admission.
import {bindPhysicalValue, physicalType, PhysicalValueError} from './physical-values.mjs';
import {DuckDBDataChunk} from '@duckdb/node-api';
import {duckdbOperationAppendBatch, duckdbOperationAppendPolicy} from './operation-runtime.mjs';
import type {DuckDBAppender, DuckDBValue} from '@duckdb/node-api';
import type {PhysicalBinder, PhysicalParameter} from './physical-values.mjs';

type BatchLimits = Readonly<{rows: number; bytes: number}>;
type BeforeWrite = (bytes: number) => void;
type StagedValue = DuckDBValue | undefined;
type StagingBinder = {[Method in keyof PhysicalBinder]: (index: number, value?: DuckDBValue) => void};

const suffixes = ['Null', 'Boolean', 'Varchar', 'Float', 'Double', 'Date', 'Decimal',
  'TinyInt', 'SmallInt', 'Integer', 'BigInt', 'HugeInt',
  'UTinyInt', 'USmallInt', 'UInteger', 'UBigInt', 'UHugeInt',
  'Timestamp', 'TimestampTZ', 'TimestampSeconds', 'TimestampMilliseconds', 'TimestampNanoseconds'] as const;
type AppendMethod = `append${typeof suffixes[number]}`;

export function createPhysicalAppender(appender: DuckDBAppender, maxColumns: number, batch?: BatchLimits) {
  if (!Number.isSafeInteger(maxColumns) || maxColumns < 1 ||
      !Number.isSafeInteger(appender.columnCount) || appender.columnCount < 1 ||
      appender.columnCount > maxColumns) throw new PhysicalValueError('ImportColumns');
  const nativeTypes = Array.from({length: appender.columnCount}, (_, i) => appender.columnType(i));
  const types = Object.freeze(nativeTypes.map(physicalType));
  if (batch !== undefined && (!Number.isSafeInteger(batch.rows) || batch.rows < 1 ||
      batch.rows > 2048 || !Number.isSafeInteger(batch.bytes) || batch.bytes < 1 ||
      typeof appender.appendDataChunk !== 'function')) {
    throw new PhysicalValueError('InvalidAppenderBatch');
  }
  const columns = batch && Array.from({length: types.length}, (): StagedValue[] => []);
  const scalarColumnCount = columns && types.every(({id}) => id === 'DOUBLE' || id === 'BOOLEAN' || id === 'VARCHAR')
    ? types.length : undefined;
  const buffering = duckdbOperationAppendBatch(batch?.rows ?? 0, batch?.bytes ?? -1);
  const lifecycle = duckdbOperationAppendPolicy();
  const methods = new Array<AppendMethod>(types.length);
  const values = new Array<StagedValue>(types.length);
  // Reuse the same conversion/range rules as prepared-parameter binding. Stage
  // the complete row first so a bad later cell cannot partially append a row.
  const staging = Object.freeze(Object.fromEntries(suffixes.map(suffix => {
    const method = `append${suffix}` as const;
    return [`bind${suffix}`, (index: number, value?: DuckDBValue) => {
      methods[index - 1] = method;
      values[index - 1] = value;
    }];
  }))) as StagingBinder;
  const flushBuffered = () => {
    const bufferedRows = buffering.rows();
    if (!bufferedRows) return;
    try {
      const chunk = DuckDBDataChunk.create(nativeTypes, bufferedRows);
      for (let i = 0; i < columns!.length; i++) chunk.setColumnValues(i, columns![i] as DuckDBValue[]);
      appender.appendDataChunk(chunk);
      for (const column of columns!) column.length = 0;
      buffering.flushed();
    } catch (error) {
      lifecycle.invalidate();
      throw error;
    }
  };
  return Object.freeze({
    scalarColumnCount,
    invalidate() {
      lifecycle.invalidate();
      if (columns) for (const column of columns) column.length = 0;
    },
    flush() {
      if (!lifecycle.available()) throw new PhysicalValueError('AppenderUnavailable');
      lifecycle.begin();
      try { flushBuffered(); } finally { lifecycle.end(); }
    },
    appendScalarRows(rows: readonly unknown[], names: readonly string[],
      beforeRow: () => void, beforeWrite: BeforeWrite, afterRow: () => void) {
      if (!lifecycle.available() || !columns || scalarColumnCount !== names.length) {
        throw new PhysicalValueError('InvalidScalarImport');
      }
      lifecycle.begin();
      try {
        for (const source of rows) {
          beforeRow();
          if (source === null || typeof source !== 'object' || Array.isArray(source) ||
              Object.keys(source).length !== types.length) {
            throw new PhysicalValueError('InvalidScalarImportRow');
          }
          let bytes = 16;
          let invalidValue = false;
          for (let i = 0; i < types.length; i++) {
            const name = names[i];
            if (!Object.hasOwn(source, name)) throw new PhysicalValueError('InvalidScalarImportRow');
            const value = (source as Record<string, unknown>)[name];
            const id = types[i].id;
            if (value !== null && !((id === 'DOUBLE' && typeof value === 'number' && Number.isFinite(value)) ||
                (id === 'BOOLEAN' && typeof value === 'boolean') ||
                (id === 'VARCHAR' && typeof value === 'string'))) {
              invalidValue = true;
              continue;
            }
            values[i] = value;
            bytes += 8 + (typeof value === 'string' ? Buffer.byteLength(value, 'utf8') : 1);
          }
          if (invalidValue) throw new PhysicalValueError('InvalidScalarImport');
          // Check and charge the entire row before changing any column buffer.
          beforeWrite(bytes);
          if (buffering.beforeRow(bytes)) flushBuffered();
          for (let i = 0; i < columns.length; i++) columns[i].push(values[i]);
          buffering.staged(bytes);
          afterRow();
        }
      } finally {
        values.fill(undefined);
        lifecycle.end();
      }
    },
    append(parameters: readonly PhysicalParameter[], beforeWrite?: BeforeWrite) {
      if (!lifecycle.available()) throw new PhysicalValueError('AppenderUnavailable');
      if (!Array.isArray(parameters) || parameters.length !== types.length) {
        throw new PhysicalValueError('ImportColumns');
      }
      lifecycle.begin();
      try {
        let bytes = 16;
        for (let i = 0; i < types.length; i++) {
          const parameter = parameters[i];
          const expected = types[i];
          if (!parameter?.type || parameter.type.id !== expected.id ||
              parameter.type.precision !== expected.precision || parameter.type.scale !== expected.scale) {
            throw new PhysicalValueError('ImportPhysicalType');
          }
          const value = parameter.value;
          if (value !== null && typeof value !== 'string' && typeof value !== 'boolean') {
            throw new PhysicalValueError('InvalidPhysicalValue');
          }
          bytes += 8 + (typeof value === 'string' ? Buffer.byteLength(value, 'utf8') : 1);
          bindPhysicalValue(staging, i + 1, parameter);
        }
        beforeWrite?.(bytes);
        if (columns) {
          // Flush before staging the next complete row. The buffer is bounded
          // independently of DuckDB's native vector capacity.
          if (buffering.beforeRow(bytes)) {
            flushBuffered();
          }
          for (let i = 0; i < columns.length; i++) columns[i].push(values[i]);
          buffering.staged(bytes);
        } else {
          try {
            for (let i = 0; i < methods.length; i++) (appender[methods[i]] as (value: StagedValue) => void)(values[i]);
            appender.endRow();
          } catch (error) {
            // A partial native row is not correctable by resending another row.
            // The owning attempt must stop and reclaim its native resources.
            lifecycle.invalidate();
            throw error;
          }
        }
      } finally {
        values.fill(undefined);
        lifecycle.end();
      }
    },
  });
}
