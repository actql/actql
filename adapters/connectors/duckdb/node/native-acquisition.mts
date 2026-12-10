// Host-private orchestration of the two distinct row receipts. The port owns
// MoonBit schema/value/guard checks; this module never substitutes SQL typing
// or row-count equality for those checks and does not issue capture evidence.
import { DuckDBTransportError } from './session.mjs';
import {receiveSourceMetadata, receiveSourceRows, withSourceAcquisition} from './source-acquisition.mjs';
import {runSettledQuery, type PrepareQuery} from './settled-query.mjs';
import type {
  SourceAccounting, SourceChunk, SourceFields, SourceLimits, SourceParameters, SourceReceiptPort,
} from './source-acquisition.mjs';

type ReceiptRole = 'validation_scan' | 'native_result';
export type NativeAcquisitionPort = SourceReceiptPort & Readonly<{
  validationSql(): string;
  nativeSql(): string;
  nativeParameters(): SourceParameters;
  beginReceipt(role: ReceiptRole, fields: SourceFields, readView: object): unknown;
  acceptChunk(role: ReceiptRole, chunk: SourceChunk, readView: object): unknown;
  finishReceipt(role: ReceiptRole, readView: object): unknown;
}>;

export async function runNativeAcquisition(grant: object, port: NativeAcquisitionPort, limits: SourceLimits,
  signal?: AbortSignal, accounting?: SourceAccounting) {
  limits = Object.freeze({...limits});
  return await withSourceAcquisition(grant, port, limits, signal, async (session, readView) => {
    const started = performance.now();
    // The trusted adapter supplies catalog-only SQL, not a source-row query.
    // Metadata transport remains in the session ledger, outside both receipts.
    await receiveSourceMetadata(session, port, readView);
    const metadataMilliseconds = performance.now() - started;
    const receive = (role: ReceiptRole, sql: string, parameters: SourceParameters, maxRows?: number) =>
      receiveSourceRows(session, sql, parameters, {
        begin: fields => port.beginReceipt(role, fields, readView),
        accept: chunk => port.acceptChunk(role, chunk, readView),
        finish: () => port.finishReceipt(role, readView),
      }, maxRows);
    const validation = await receive('validation_scan', port.validationSql(), [], limits.maxSourceRows);
    // Await complete pinned validation before starting native filtering.
    if (signal?.aborted) throw new DuckDBTransportError('Cancelled');
    const native = await receive('native_result', port.nativeSql(), port.nativeParameters());
    // These wall-clock phases include receiver work (validation, encoding and
    // storage where installed), not just SQL execution. Session command/callback
    // timers are nested within them and must not be added to these totals.
    // Opening/settling/closing the source session is outside this body timer.
    return Object.freeze({ readView, validation, native,
      diagnostics: Object.freeze({
        metadataMilliseconds,
        validationMilliseconds: validation.milliseconds,
        nativeResultMilliseconds: native.milliseconds,
        bodyMilliseconds: performance.now() - started,
      }) });
  }, accounting);
}

export function runNativeQuery<Attempt, Observation, InputArgs extends unknown[], BoundInput>(
  grant: object, prepare: PrepareQuery<NativeAcquisitionPort, Attempt, Observation, InputArgs, BoundInput>,
  limits: SourceLimits, signal?: AbortSignal, accounting?: SourceAccounting,
) {
  return runSettledQuery(grant, prepare, limits, signal, runNativeAcquisition,
    (value, attempt) => value.validation.accepted === attempt
      && value.native.accepted === attempt, accounting);
}
