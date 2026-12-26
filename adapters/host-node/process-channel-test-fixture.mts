import {startManagedExecution as start} from './process-channel.mjs';
import {createManagedProcessHost as createHost} from './process-capacity.mjs';
import type {ProcessCapacityRuntime} from './process-capacity.mjs';

const runtimeUrl = new URL('../../_build/js/release/build/process_host_bridge/process_host_bridge.js', import.meta.url);
export const processRuntime: ProcessCapacityRuntime = await import(runtimeUrl.href);
export const createManagedProcessHost = createHost.bind(undefined, processRuntime);

export function startManagedExecution(configuration: Parameters<typeof start>[1],
  signal?: AbortSignal, beforeSpawn?: () => undefined): ReturnType<typeof start> {
  return start(processRuntime, configuration, signal, beforeSpawn);
}
