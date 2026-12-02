import assert from 'node:assert/strict';
import {createRequire} from 'node:module';

// Source-only consumer entry in the actual package self-reference scope.
// Not in the package files allowlist. No SDK/Provider call or secret read.
if (process.argv[2] === 'ambient-sdk-refused') {
  const require = createRequire(import.meta.url);
  const provider = require.resolve('@actql/provider-ai-sdk');
  assert.equal(require.cache[provider], undefined, 'startup refuses before loading the SDK');
  const preload = require('../../adapters/host-node/infer-trusted-node-preload.cjs') as {
    check(view: object, originals: {host: object; generation: object}): void;
  };
  preload.check({}, {host: {}, generation: {}});
  assert.fail('Expected the retained original startup refusal');
} else if (process.argv[2]?.startsWith('eager-')) {
  await import('../../adapters/host-node/infer-trusted-sdk-eager.fixture.mjs');
} else {
  if (process.argv[2] === 'import-window') {
    // An isolated synthetic child, never the operator's ambient environment.
    // A late import rejects this empty setting before bind/current could
    // observe restored absence. The real preload must initialize first.
    process.env.OPENAI_BASE_URL = '';
    try { await import('./_internal/openai-chat.mjs'); }
    finally { delete process.env.OPENAI_BASE_URL; }
  }
  await import('../../adapters/host-node/infer-trusted-sdk-static.fixture.mjs');
}

export {};
