// Host-private orchestration of one selected row receipt. The port owns
// MoonBit schema/value/guard checks; this module never substitutes SQL typing
// or row-count equality for those checks and does not issue capture evidence.
import {receiveSourceMetadata, receiveSourceRows, withSourceAcquisition} from './source-acquisition.mjs';
import {runSettledQuery, type PrepareQuery} from './settled-query.mjs';
import type {
  SourceAccounting, SourceChunk, SourceFields, SourceLimits, SourceReceiptPort, SourceStatement,
} from './source-acquisition.mjs';

export type NativeAcquisitionPort = SourceReceiptPort & Readonly<{
  sourceStatement(): SourceStatement;
  beginReceipt(fields: SourceFields, readView: object): unknown;
  acceptChunk(chunk: SourceChunk, readView: object): unknown;
  finishReceipt(readView: object): unknown;
}>;

export async function runNativeAcquisition(grant: object, port: NativeAcquisitionPort, limits: SourceLimits,
  signal?: AbortSignal, accounting?: SourceAccounting) {
  limits = Object.freeze({...limits});
  return await withSourceAcquisition(grant, port, limits, signal, async (session, readView) => {
    const started = performance.now();
    // The trusted adapter supplies catalog-only SQL, not a source-row query.
    // Metadata transport remains in the session ledger, outside the row receipt.
    await receiveSourceMetadata(session, port, readView);
    const metadataMilliseconds = performance.now() - started;
    const {sql, parameters} = port.sourceStatement();
    const native = await receiveSourceRows(session, sql, parameters, {
      begin: fields => port.beginReceipt(fields, readView),
      accept: chunk => port.acceptChunk(chunk, readView),
      finish: () => port.finishReceipt(readView),
    }, limits.maxSourceRows);
    // These wall-clock phases include receiver work (validation, encoding and
    // storage where installed), not just SQL execution. Session command/callback
    // timers are nested within them and must not be added to these totals.
    // Opening/settling/closing the source session is outside this body timer.
    return Object.freeze({ readView, native,
      diagnostics: Object.freeze({
        metadataMilliseconds,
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
    (value, attempt) => value.native.accepted === attempt, accounting);
}
