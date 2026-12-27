// V8 code cache only. It never caches ActQL checking, authority, or material.
// Node may decline this optional optimization; execution remains unchanged.
import * as nodeModule from 'node:module';

export function nodeCompileCacheAllowed() {
  return !process.env.NODE_V8_COVERAGE &&
    !process.execArgv.includes('--experimental-test-coverage');
}

export function enableNodeCompileCache() {
  if (nodeCompileCacheAllowed()) return nodeModule.enableCompileCache?.();
}
