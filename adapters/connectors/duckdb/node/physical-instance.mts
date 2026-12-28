// Only selected physical sessions load the installed engine.
import {DuckDBInstance} from '@duckdb/node-api';
import environmentContract from '../environment-contract.json' with {type: 'json'};
import type {Limits} from './session.mjs';

export function createInstance(path: string, readonly: boolean, limits: Limits, inputFiles: readonly string[] = []) {
  return DuckDBInstance.create(path, {
    ...environmentContract.settings,
    access_mode: readonly ? 'READ_ONLY' : 'READ_WRITE',
    threads: String(limits.threads), memory_limit: `${limits.memoryBytes}B`,
    enable_external_access: inputFiles.length ? 'true' : 'false',
  });
}
