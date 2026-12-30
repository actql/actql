import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import type {SiteBindings} from '../adapters/site-node/fixtures/remote-site-control.fixture.mjs';

test('the common Site ABI restores the original holding after revocation with exact bytes', async () => {
  const {instantiate} = await import(new URL('../_build/workers/modules/bridge.mjs', import.meta.url).href);
  const abi: SiteBindings = instantiate({hashSeed: 1});
  const site = abi.strategySiteCreate('site-a', 7, 'original-runtime', 1, 1, 100n, 100n);
  assert.ok(site);
  const restoration = abi.strategySitePrepareHoldingRestoration(site, 31n);
  const occupied = abi.strategySiteRetainHolding(site, 75n);
  assert.ok(restoration);
  assert.ok(occupied);
  assert.ok(abi.strategySiteAcquireRestoredHolding(restoration) == null);

  abi.strategySiteRevoke(site);
  assert.ok(abi.strategySiteRetainHolding(site, 31n) == null);
  assert.equal(abi.strategySiteReleaseHolding(occupied), true);
  const holding = abi.strategySiteAcquireRestoredHolding(restoration);
  assert.ok(holding);
  assert.equal(abi.strategySiteStatus(site)[6], 31n);
  assert.ok(abi.strategySiteAcquireRestoredHolding(restoration) == null);
  assert.equal(abi.strategySiteReleaseHolding(holding), true);
  assert.equal(abi.strategySiteStatus(site)[6], 0n);
});

const sources = [
  'scripts/templates/strategy-node.mbt',
  'src/client_values_host_abi/bridge.generated.mbt',
  'src/connectors_workers_async_bridge/bridge.generated.mbt',
];

for (const path of sources) {
  const source = readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
  const declaration = (name: string) => {
    const block = source.split('///|').find(value =>
      value.includes(`pub fn ${name}(`));
    assert.ok(block, `Missing ${name} in ${path}`);
    return block;
  };

  test(`${path}: completion includes the checked source-free root`, () => {
    const body = declaration('strategy_host_finished');
    assert.match(body, /let first = @strategy\.captured_compute_first_task\(run\)/);
    assert.match(body, /for task in first\.\.<strategy_host_count\(host\)/);
  });

  test(`${path}: cleanup closes all Compute outputs and preserves captures`, () => {
    const body = declaration('strategy_host_close_outputs');
    assert.match(body, /let first = @strategy\.captured_compute_first_task\(run\)/);
    assert.match(body,
      /for task = strategy_host_count\(host\) - 1; task >= first; task = task - 1/);
    assert.match(body, /@strategy\.close_captured_task_output\(run, task\)/);
  });
}
