// One broad row receipt; filter/select are the acquisition's Local residual.
// The trusted MoonBit port owns catalog, value and retention validation.
import {receiveSourceMetadata, receiveSourceRows, withSourceAcquisition} from './source-acquisition.mjs';
import {runSettledQuery, type PrepareQuery} from './settled-query.mjs';
import type {
  SourceAccounting, SourceChunk, SourceFields, SourceLimits, SourceReceiptPort,
} from './source-acquisition.mjs';

export type BroadAcquisitionPort = SourceReceiptPort & Readonly<{
  scanSql(): string;
  beginReceipt(fields: SourceFields, readView: object): unknown;
  acceptChunk(chunk: SourceChunk, readView: object): unknown;
  finishReceipt(readView: object): unknown;
}>;

export async function runBroadAcquisition(grant: object, port: BroadAcquisitionPort, limits: SourceLimits,
  signal?: AbortSignal, accounting?: SourceAccounting) {
  return await withSourceAcquisition(grant, port, limits, signal, async (session, readView) => {
    await receiveSourceMetadata(session, port, readView);
    const {accepted, transport} = await receiveSourceRows(session, port.scanSql(), [], {
      begin: fields => port.beginReceipt(fields, readView),
      accept: chunk => port.acceptChunk(chunk, readView),
      finish: () => port.finishReceipt(readView),
    });
    return Object.freeze({readView, accepted, transport});
  }, accounting);
}

export function runBroadQuery<Attempt, Observation, InputArgs extends unknown[], BoundInput>(
  grant: object, prepare: PrepareQuery<BroadAcquisitionPort, Attempt, Observation, InputArgs, BoundInput>,
  limits: SourceLimits, signal?: AbortSignal, accounting?: SourceAccounting,
) {
  return runSettledQuery(grant, prepare, limits, signal, runBroadAcquisition,
    (value, attempt) => value.accepted === attempt, accounting);
}
