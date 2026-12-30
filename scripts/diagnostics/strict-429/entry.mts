import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {registerHooks} from 'node:module';

import {pathToFileURL} from 'node:url';
import {resolve} from 'node:path';

const entry = resolve('scripts/test-packed-salesforce-source.mjs');
const fixture = pathToFileURL(entry).href;
const child = new URL('./observed-child.mts', import.meta.url).href;
const timeout = "modelResponseTimeout ? ['infer-timeout-pure', 'infer-timeout-effect', ...settledFailures]";
const transports = "ordinaryLocalOnly || graphRawCapacityOnly || modelApprovalCliOnly ? ['local']\n            : admissionHttpsOnly || siteModelWriteRevoked ? ['https'] : ['local', 'https']";

export function selectLocalCases(source) {
  assert.equal(createHash('sha256').update(source).digest('hex'),
    '3ccb5793a772839346ab3da12f2f0a83ed283abf3e927afa57813b26033cc190');
  assert.equal(source.split(timeout).length, 2);
  assert.equal(source.split(transports).length, 2);
  return source.replace(timeout, "modelResponseTimeout ? ['infer-rate-limit-pure']").replace(transports, "['local']");
}

if (process.argv[1] && resolve(process.argv[1]) === entry) {
  assert(process.argv.includes('--model-approval-response-timeout') || process.argv.includes('--model-approval-store-capacity'));
  registerHooks({
    resolve(specifier, context, next) {
      if (context.parentURL === fixture && specifier === './packed-composition-child.mjs') {
        return {url: child, shortCircuit: true};
      }
      return next(specifier, context);
    },
    load(url, context, next) {
      const loaded = next(url, context);
      if (url !== fixture) return loaded;
      const source = typeof loaded.source === 'string' ? loaded.source : Buffer.from(loaded.source).toString('utf8');
      return {...loaded, source: selectLocalCases(source)};
    },
  });
}
