// Exercise active installed Target authorization and selection independently
// of physical reads. Public Effect scenarios own the durable approval path.
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {installedHostDeciderOptions, withCombinedEffectDecision} from './client-checkpoints.mjs';
import {canonicalJson} from './local-account-config.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
const configuration = canonicalJson({version: 'actql-execution-account-config/0.1',
  account_id: 'target-account', entries: [{entry_id: 'target-read', outcome: 'delegate',
    principal: {all: true}, connection: {any_of: ['crm']}, resource: {all: true},
    operation: {any_of: ['read']}, exclusions: []}]});
const inventory = ['Account', 'Contact'].map((resource, index) => ({
  readTuple: {connection: 'crm', resource, operation: 'read'},
  physicalBinding: {version: 'fixture-target/0.1', resource, mapping: cid(String(index + 1))},
}));
function fixture(t, decisionOptions = {}) {
  const services = new Set();
  const unexpected = () => assert.fail('Unexpected approval or physical Target read');
  const journalPort = {submitResolution: unexpected, persistCheckpoint: unexpected};
  const authorization = {accountConfiguration: configuration, ...decisionOptions};
  const decider = decisionOptions.decide === undefined ? undefined
    : installedHostDeciderOptions(authorization, ['reviewer']);
  const open = async (overrides = {}) => {
    const ready = Promise.withResolvers(), release = Promise.withResolvers();
    const gates = new Set();
    const original = withCombinedEffectDecision({authorityScopeCid: cid('3'),
      ownerPrincipal: 'owner', siteKey: 'local', realizationKey: 'source-free-values',
      environmentCid: cid('4'), authorization, decider,
      effectTarget: {accountConfiguration: configuration,
        context: {principal: 'owner', contextCid: cid('5')}}, ...overrides},
    undefined, async authority => {
      ready.resolve(authority);
      await release.promise;
    });
    original.catch(ready.reject);
    const authority = await ready.promise;
    const checkpoints = {
      journal: journalPort,
      binding: authority.binding,
      inspectEffectTargetApprovals: async () => [],
      async effectTargetAuthorization(input) {
        const gate = await authority.openTargetRead(input, journalPort, unexpected, '2098-01-01T00:00:00.000Z');
        gates.add(gate);
        return gate;
      },
      async close() {
        for (const gate of gates) gate.close();
        release.resolve();
        await original;
      },
    };
    services.add(checkpoints);
    return checkpoints;
  };
  const close = async checkpoints => {await checkpoints.close(); services.delete(checkpoints);};
  t.after(async () => {
    for (const checkpoints of services) await close(checkpoints);
    decider?.decisionBudget.close();
  });

  return {open, close};
}

const effectProfile = (name, digit, outcome = 'delegate') => ({
  selectors: [{kind: 'update', target: `connector://crm/${name}`,
    mappingRef: `mapping:${name}`, mappingCid: cid(digit)}],
  authorization: {accountConfiguration: canonicalJson({
    version: 'actql-execution-account-config/0.1', account_id: name,
    entries: [{entry_id: 'read', outcome, principal: {all: true},
      connection: {any_of: ['crm']}, resource: {all: true},
      operation: {any_of: ['read']}, exclusions: []}]}),
  context: {principal: 'owner', contextCid: cid(digit)}},
});
const profileOptions = profile => ({effectTargetAuthority: profile.authorization,
  inventory: [{readTuple: inventory[0].readTuple, physicalBinding: {
    version: 'fixture-target/0.1', mapping: profile.selectors[0].mappingCid,
    resource: profile.selectors[0].target}}]});
const pluralOptions = profiles => ({effectTarget: undefined, effectTargets: profiles});

test('leaving the combined Target decision closes every plural current authority and target scope', async t => {
  let decisions = 0;
  const f = await fixture(t, {decide() { decisions++; assert.fail('No decision after close'); }});
  const profiles = [effectProfile('first', 'a'), effectProfile('second', 'b'),
    effectProfile('third', 'c')];
  const checkpoints = await f.open(pluralOptions(profiles));
  const gates = [];
  for (const profile of profiles) gates.push(await checkpoints.effectTargetAuthorization({
    runId: 'target-run', runDefinitionCid: cid('6'), unitId: 'effect',
    inventoryCid: cid('7'), declaredResults: ['answer'],
    target: {index: 0, readTuple: inventory[0].readTuple,
      physicalBindings: [profileOptions(profile).inventory[0].physicalBinding]},
    effectTargetAuthority: profile.authorization, continuation: () => '{}',
    beforeDefer() { assert.fail('No deferral after close'); }}));
  await f.close(checkpoints);
  for (const gate of gates) {
    await assert.rejects(gate.current(), {code: 'AuthorizationDecisionScopeClosed'});
    await assert.rejects(gate.authorize(), {code: 'AuthorizationDecisionScopeClosed'});
    assert.equal(gate.cleanupPending(), false);
    assert.equal(gate.close(), true);
  }
  assert.equal(decisions, 0);
});

test('plural target installation rejects ambiguous and unbound Mapping ownership', async t => {
  const f = await fixture(t);
  const first = effectProfile('first', 'a');
  const second = effectProfile('second', 'b');
  for (const profiles of [[null], [{...first, selectors: []}],
    [first, {...second, authorization: first.authorization}],
    [first, {...second, selectors: first.selectors}],
    [first, {...second, selectors: [{...second.selectors[0], mappingCid: cid('a')}]}],
    [first, {...second, selectors: [{...second.selectors[0], mappingRef: 'mapping:first'}]}]]) {
    await assert.rejects(f.open(pluralOptions(profiles)), {code: 'InvalidRemoteHostEffectTargets'});
  }
  await assert.rejects(f.open({effectTargets: [first, second]}),
    {code: 'InvalidRemoteHostEffectTargets'});
});

test('multiple kinds and effect IDs for one owned Mapping retain one stable authority binding', async t => {
  const f = await fixture(t);
  const first = effectProfile('first', 'a');
  const second = effectProfile('second', 'b');
  let checkpoints = await f.open(pluralOptions([first, second]));
  const binding = checkpoints.binding.authorizationContextCid;
  await f.close(checkpoints);
  first.selectors.push({...first.selectors[0], kind: 'upsert'},
    {...first.selectors[0], effectId: 'save'}, {...first.selectors[0], effectId: 'save-again'});
  checkpoints = await f.open(pluralOptions([second, first]));
  assert.equal(checkpoints.binding.authorizationContextCid, binding);
});

test('singular target authorization preserves its original CID preimage', async t => {
  const f = await fixture(t);
  const checkpoints = await f.open();
  const hash = text => `sha256:${createHash('sha256').update(text).digest('hex')}`;
  const configurationCid = hash(configuration);
  // Independently ordered legacy envelope; no plural member is present.
  const preimage = JSON.stringify({account_id: 'target-account',
    configuration_cid: configurationCid, effect_target_authorization_binding: {
      configuration_cid: configurationCid, context_cid: cid('5')},
    principal: 'owner', source_configuration_cid: null});
  assert.equal(checkpoints.binding.authorizationContextCid, hash(preimage));
});
