// In-memory test-only parent substitution. No installed file, environment,
// Native argument, preparation receipt, or product branch is changed.
import type {LoadHook} from 'node:module';
import {rewriteResidentControlSpawn} from '../diagnose-native-resident-functions.mjs';

type LoaderOriginal = Parameters<typeof rewriteResidentControlSpawn>[1] & {sourceUrl: string};
let original: LoaderOriginal;
export function initialize(data: LoaderOriginal) { original = data; }
export async function load(url: Parameters<LoadHook>[0], context: Parameters<LoadHook>[1],
  nextLoad: Parameters<LoadHook>[2]): Promise<Awaited<ReturnType<LoadHook>>> {
  const result = await nextLoad(url, context);
  if (url !== original.sourceUrl) return result;
  return {...result, source: rewriteResidentControlSpawn(
    Buffer.from(result.source as Uint8Array).toString('utf8'), original)};
}
