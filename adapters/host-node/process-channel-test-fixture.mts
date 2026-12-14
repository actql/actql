import {startManagedExecution as start} from './process-channel.mjs';
import type {ProcessLifecycleRuntime} from './process-channel.mjs';

const runtimeUrl = new URL('../../_build/js/release/build/process_host_bridge/process_host_bridge.js', import.meta.url);
export const processRuntime: ProcessLifecycleRuntime = await import(runtimeUrl.href);

export function startManagedExecution(configuration: Parameters<typeof start>[1],
  signal?: AbortSignal, beforeSpawn?: () => undefined): ReturnType<typeof start> {
  return start(processRuntime, configuration, signal, beforeSpawn);
}
