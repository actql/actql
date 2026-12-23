// Drives the real MoonBit export ports for the retained-input and Notion tests.
// This fixture does not construct a publication, preview or write grant.
import {setImmediate as yieldEventLoop} from 'node:timers/promises';
import {types} from 'node:util';
import {runtimeField} from '../../host-common/compiler-binding.generated.mjs';
import {checked} from '../../host-common/runtime-result.mjs';
import type {withManagedOutputRows} from '../../store-local/managed-memory-representations.mjs';

type Awaitable<Value> = Value | PromiseLike<Value>;
type Runtime = Readonly<{
  clientProgramEffectInputAt(inputs: unknown, memberIndex: number): unknown;
  clientProgramEffectInputTask(input: unknown): number;
  clientProgramEffectTableInputAt?(inputs: unknown, memberIndex: number): unknown;
  clientProgramEffectTableInputTask(input: unknown): number;
  clientProgramEffectLocalResultAt(inputs: unknown, resultIndex: number): unknown;
  clientProgramEffectLocalResultTask(input: unknown): number;
  clientProgramEffectLocalResultExportStart(inputs: unknown, resultIndex: number, limits: unknown): unknown;
  clientProgramEffectLocalResultExportPreparation(owner: unknown): unknown;
  clientProgramEffectLocalResultExportMatchesReceipt(inputs: unknown, owner: unknown, receipt: unknown): boolean;
  clientProgramEffectLocalManagedInputBegin(inputs: unknown, resultIndex: number,
    completed: unknown, material: unknown, limits: unknown): unknown;
  clientProgramEffectManagedInputBegin(input: unknown, completed: unknown, material: unknown, limits: unknown): unknown;
  clientProgramEffectTableManagedInputBegin(input: unknown, completed: unknown, material: unknown, limits: unknown): unknown;
  clientProgramEffectManagedInputAppend(importing: unknown, row: string): unknown;
  clientProgramEffectManagedInputFinish(importing: unknown): unknown;
  clientProgramEffectTableManagedInputFinish(importing: unknown): unknown;
  clientProgramEffectLocalManagedExportOwner(inputs: unknown, resultIndex: number, importing: unknown): unknown;
  clientProgramEffectInputExportAdvance(preparation: unknown, quantum: number): unknown;
  clientProgramEffectTableInputExportAdvance(preparation: unknown, quantum: number): unknown;
  clientProgramEffectInputExportReady(preparation: unknown): unknown;
  clientProgramEffectTableInputExportReady(preparation: unknown): unknown;
  clientProgramEffectInputExportNext(stream: unknown): unknown;
  clientProgramEffectInputExportFinish(stream: unknown): unknown;
  clientProgramEffectInputExportFields(receipt: unknown): readonly string[];
  clientProgramEffectInputExportRowCount(receipt: unknown): number;
  clientProgramEffectInputExportReleaseReceipt(receipt: unknown): void;
  clientProgramEffectInputExportCancel(stream: unknown): void;
  clientProgramEffectTableInputExportCancelPreparation(preparation: unknown): boolean;
  clientProgramEffectInputExportCancelPreparation(preparation: unknown): boolean;
  clientProgramEffectManagedInputCancel(importing: unknown): void;
}>;
type OriginalRowPorts = Readonly<{
  clientProgramEffectInputExportNextOriginalRow(stream: unknown, nodes: number, depth: number, units: number): unknown;
  clientProgramEffectOriginalRowAvailable(inputs: unknown, owner: unknown, original: unknown): boolean;
  clientProgramEffectOriginalRowRetire(original: unknown): void;
}>;
type PhysicalSource = Readonly<{
  completed: unknown; material: unknown;
  withRows<Value>(emit: (row: string) => unknown, signal: AbortSignal | undefined,
    commit: () => Value): ReturnType<typeof withManagedOutputRows<Value>>;
}>;
type RowLimits = Readonly<{maxNodes: number; maxDepth: number; maxUtf16Units: number}>;

type Options = Readonly<{
  moon: Runtime & Partial<OriginalRowPorts>;
  execution: Readonly<{effectPhysicalSource(task: number): PhysicalSource | undefined}>;
  inputs: unknown; memberIndex?: number; limits: unknown;
  onChunk(chunk: string): Awaitable<unknown>;
  onOriginalRow?(rowIndex: number, original: unknown, exportOwner: unknown): Awaitable<unknown>;
  originalRowLimits?: RowLimits;
}>;

/**
 * Stream one pinned Effect source through the shared checked Result view.
 * The installed Site owns physical reading; MoonBit owns generation matching,
 * row admission, projection, ordering, and logical identity. This is not an
 * Effect Preview or a mutation permit. The caller retains the input pin.
 */
export async function exportPinnedEffectInput(options: Options & Readonly<{memberIndex: number}>) {
  return exportPinnedResult({...options, localResultIndex: undefined});
}

// Upstream dependency Results use the same bounded exporter and physical
// import bridge. They are not fictitious Effect members or public Results.
export async function exportPinnedEffectLocalResult({resultIndex, ...options}: Options & Readonly<{resultIndex: number}>) {
  if (!Number.isSafeInteger(resultIndex) || resultIndex < 0) {
    throw new TypeError('InvalidEffectLocalResult');
  }
  return exportPinnedResult({...options, memberIndex: undefined, localResultIndex: resultIndex});
}

async function exportPinnedResult({
  moon, execution, inputs, memberIndex, limits, onChunk,
  onOriginalRow, originalRowLimits: rowLimits, localResultIndex,
}: Options & Readonly<{localResultIndex: number | undefined}>) {
  if (onOriginalRow !== undefined && (localResultIndex === undefined || rowLimits === undefined)) {
    throw new TypeError('InvalidEffectInputExport');
  }
  let originalPorts: OriginalRowPorts | undefined;
  if (onOriginalRow !== undefined) {
    if (moon === null || typeof moon !== 'object' || types.isProxy(moon)) {
      throw new TypeError('OriginalEffectRowRuntimeUnavailable');
    }
    originalPorts = Object.freeze(Object.fromEntries([
      'clientProgramEffectInputExportNextOriginalRow',
      'clientProgramEffectOriginalRowAvailable',
      'clientProgramEffectOriginalRowRetire',
    ].map(name => {
      const descriptor = Object.getOwnPropertyDescriptor(moon, name);
      if (descriptor === undefined || !Object.hasOwn(descriptor, 'value') ||
          typeof descriptor.value !== 'function') {
        throw new TypeError('OriginalEffectRowRuntimeUnavailable');
      }
      return [name, descriptor.value];
    }))) as OriginalRowPorts;
  }
  const local = localResultIndex !== undefined;
  const tableInput = local ? undefined :
    moon.clientProgramEffectTableInputAt?.(inputs, memberIndex!);
  const table = tableInput !== undefined;
  const input = local
    ? moon.clientProgramEffectLocalResultAt(inputs, localResultIndex)
    : table ? tableInput : moon.clientProgramEffectInputAt(inputs, memberIndex!);
  if (input === undefined) {
    throw new TypeError('MissingEffectInput');
  }
  const task = local ? moon.clientProgramEffectLocalResultTask(input)
    : table ? moon.clientProgramEffectTableInputTask(input)
    : moon.clientProgramEffectInputTask(input);
  const physical = execution.effectPhysicalSource(task);
  if (physical === undefined && !local) {
    throw new TypeError('MissingEffectPhysicalSource');
  }
  let importing: unknown, preparation: unknown, stream: unknown, receipt: unknown, exportOwner: unknown;
  try {
    if (physical === undefined) {
      exportOwner = checked(moon.clientProgramEffectLocalResultExportStart(
        inputs, localResultIndex!, limits));
      preparation = moon.clientProgramEffectLocalResultExportPreparation(
        exportOwner);
    } else {
      importing = checked(local
        ? moon.clientProgramEffectLocalManagedInputBegin(inputs,
          localResultIndex, physical.completed, physical.material, limits)
        : table ? moon.clientProgramEffectTableManagedInputBegin(input,
          physical.completed, physical.material, limits)
        : moon.clientProgramEffectManagedInputBegin(input,
          physical.completed, physical.material, limits));
      preparation = await physical.withRows(
        row => checked(moon.clientProgramEffectManagedInputAppend(
          importing, row)), undefined,
        () => checked(table ? moon.clientProgramEffectTableManagedInputFinish(importing)
          : moon.clientProgramEffectManagedInputFinish(importing)),
      );
      if (local) {
        exportOwner = checked(moon.clientProgramEffectLocalManagedExportOwner(
          inputs, localResultIndex, importing));
      }
    }
    for (;;) {
      const progress = checked(table
        ? moon.clientProgramEffectTableInputExportAdvance(preparation, 256)
        : moon.clientProgramEffectInputExportAdvance(preparation, 256));
      if (runtimeField(progress, 0)) break;
      if ((runtimeField(progress, 1) as number) <= 0) {
        throw new Error('EffectInputExportDidNotAdvance');
      }
      await yieldEventLoop();
    }
    stream = checked(table ? moon.clientProgramEffectTableInputExportReady(preparation)
      : moon.clientProgramEffectInputExportReady(preparation));
    for (;;) {
      if (onOriginalRow !== undefined) {
        const row = checked(Reflect.apply(
          originalPorts!.clientProgramEffectInputExportNextOriginalRow, moon,
          [stream, rowLimits!.maxNodes, rowLimits!.maxDepth, rowLimits!.maxUtf16Units]));
        if (row === undefined) break;
        const original = runtimeField(row, 2);
        const assertOriginal = () => {
          if (Reflect.apply(originalPorts!.clientProgramEffectOriginalRowAvailable,
            moon, [inputs, exportOwner, original]) !== true) {
            throw new TypeError('UnavailableEffectOriginalRow');
          }
        };
        try {
          assertOriginal();
          await onOriginalRow(runtimeField(row, 0) as number, original, exportOwner);
          // The callback can await or revoke the original preparation. Do not
          // publish its row bytes after that original is no longer current.
          assertOriginal();
          await onChunk(runtimeField(row, 1) as string);
        } finally {
          Reflect.apply(originalPorts!.clientProgramEffectOriginalRowRetire,
            moon, [original]);
        }
      } else {
        const chunk = checked(moon.clientProgramEffectInputExportNext(stream));
        if (chunk === undefined) break;
        await onChunk(chunk as string);
      }
    }
    const finished = checked(moon.clientProgramEffectInputExportFinish(stream));
    receipt = runtimeField(finished, 0);
    await onChunk(runtimeField(finished, 1) as string);
    if (local && moon.clientProgramEffectLocalResultExportMatchesReceipt(
      inputs, exportOwner, receipt) !== true) {
      throw new TypeError('ForeignEffectLocalResultReceipt');
    }
    return Object.freeze({
      fields: moon.clientProgramEffectInputExportFields(receipt),
      rowCount: moon.clientProgramEffectInputExportRowCount(receipt),
    });
  } finally {
    if (receipt !== undefined) moon.clientProgramEffectInputExportReleaseReceipt(receipt);
    if (stream !== undefined) {
      moon.clientProgramEffectInputExportCancel(stream);
    } else if (preparation !== undefined) {
      if (table) moon.clientProgramEffectTableInputExportCancelPreparation(preparation);
      else moon.clientProgramEffectInputExportCancelPreparation(preparation);
    }
    if (importing !== undefined) moon.clientProgramEffectManagedInputCancel(importing);
  }
}
