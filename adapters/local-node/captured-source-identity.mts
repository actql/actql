// On-demand identity for an already captured file representation. This adapter
// supplies I/O and real event-loop yields; exact admission and identity belong
// to the existing MoonBit storage verifier and acquisition owner.
import {setImmediate as yieldEventLoop} from 'node:timers/promises';
import {checked} from '../host-common/runtime-result.mjs';
import {retainedStorageBody, retainedStorageContract} from
  '../store-local/representations.mjs';
import {createMoonBitRetainedRowFrames} from
  '../store-local/moonbit-row-frames.mjs';
import type {readLocalRetainedInput} from './retained-input.mjs';

type ScanBindings = Parameters<typeof readLocalRetainedInput>[0] & Readonly<{
  clientProgramPrepareCapturedSourceIdentityScan(source: unknown): unknown;
  clientProgramCapturedSourceIdentityScanMaterial(scan: unknown): object | null | undefined;
  clientProgramAppendCapturedSourceIdentityScan(scan: unknown, row: string): unknown;
  clientProgramFinishCapturedSourceIdentityScan(scan: unknown): unknown;
  clientProgramCancelCapturedSourceIdentityScan(scan: unknown): boolean;
}>;

export async function identifyRetainedCapturedSource(moon: ScanBindings, source: unknown, signal?: AbortSignal) {
  signal?.throwIfAborted();
  const scan = checked(moon.clientProgramPrepareCapturedSourceIdentityScan(source));
  let frames: ReturnType<typeof createMoonBitRetainedRowFrames> | undefined;
  try {
    const material = moon.clientProgramCapturedSourceIdentityScanMaterial(scan);
    if (material == null) throw new Error('CapturedSourceStorageUnavailable');
    const contract = retainedStorageContract(material);
    if (!Number.isSafeInteger(contract.maxFrameBytes) ||
        contract.maxFrameBytes < 1 || contract.maxFrameBytes > 65536) {
      throw new RangeError('CapturedSourceIdentityFrameLimit');
    }
    // Every row frame consumes bytes. The scan verifies the exact original
    // row count when it observes the complete representation.
    const maxBytes = 10_000_000;
    frames = createMoonBitRetainedRowFrames({
      retainedFramesPrepare: moon.strategyPrepareDurableResultRowFrames,
      retainedFramesFeed: moon.strategyFeedDurableResultRowFrames,
      retainedFramesFinish: moon.strategyFinishDurableResultRowFrames,
      retainedFramesCancel: moon.strategyCancelDurableResultRowFrames,
    }, {maxBytes, maxRows: maxBytes, maxRowBytes: 65536,
      maxDepth: 64, maxFrameBytes: contract.maxFrameBytes}, async row => {
      signal?.throwIfAborted();
      checked(moon.clientProgramAppendCapturedSourceIdentityScan(scan, row));
      await yieldEventLoop(undefined, {signal});
      signal?.throwIfAborted();
    });
    await retainedStorageBody(material).consume(
      chunk => frames!.feed(chunk, signal), signal);
    signal?.throwIfAborted();
    frames.finish();
    return checked(moon.clientProgramFinishCapturedSourceIdentityScan(scan));
  } finally {
    frames?.cancel();
    // Dispose only this pass, not the captured source or its Store custody.
    moon.clientProgramCancelCapturedSourceIdentityScan(scan);
  }
}
