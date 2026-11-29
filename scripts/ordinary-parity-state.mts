import {mkdir} from 'node:fs/promises';
import {join} from 'node:path';

export async function createOrdinaryParityState(root: string, runtime: string) {
  const state = join(root, runtime);
  await mkdir(state, {mode: 0o700});
  return {state, originalFile: join(root, runtime + '-original.json')};
}
