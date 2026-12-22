import assert from 'node:assert/strict';
import test from 'node:test';
import './effect-cleanup-composition.test.mjs';
import './effect-authorization-cleanup.test.mjs';
import {createInstalledRowEffect} from './installed-row-effect.mjs';

// A write driver is checked when the installed row Effect is created: a
// composition whose recovery would need a hook it lacks is refused then, as
// InvalidInstalledRowEffectDriver, never later as a TypeError.
{
  const hook = () => {};
  const createWithRecovery = {kinds: ['create'], prepareRequest: hook,
    requestFacts: hook, writeOperation: hook, send: hook, project: hook,
    footprint: hook, recoveryEntry: hook, recoverRequests: hook,
    requestCid: hook};
  const update = {...createWithRecovery, kinds: ['update'],
    targetRead: {operation: 'read'}, observeTargets: hook};
  const drivers = {'a create driver with its own recovery':
    createWithRecovery, 'an update driver': update};
  const refusedCode = async driver => createInstalledRowEffect({driver})
    .then(() => 'created', error => error?.code ?? String(error));
  for (const [label, complete] of Object.entries(drivers)) {
    test(`${label} missing any required hook is refused at registration`,
      async () => {
        // The complete driver passes the driver check; creation then fails
        // only on the other (absent) arguments.
        assert.notEqual(await refusedCode(complete),
          'InvalidInstalledRowEffectDriver');
        const required = ['prepareRequest', 'requestFacts', 'writeOperation',
          'send', 'project', 'footprint', 'recoveryEntry', 'recoverRequests',
          'requestCid',
          ...(complete === update ? ['targetRead', 'observeTargets'] : [])];
        for (const name of required) {
          const {[name]: _omitted, ...driver} = complete;
          assert.equal(await refusedCode(driver),
            'InvalidInstalledRowEffectDriver', `without ${name}`);
        }
      });
  }
}

test('declared UPDATE requires a pure write preparation and an installed credential recipe', async () => {
  const never = () => assert.fail('Rejected declaration ran a provider callback');
  const write = Object.freeze({kind: 'update', operation: 'records.update',
    prepareRequest: never, requestFacts: never, prepareUpdateWrite: never,
    project: never, footprint: never, recoveryEntry: never, recoverRequests: never, requestCid: never,
    targetRead: Object.freeze({operation: 'read'}), observeTargets: never});
  await assert.rejects(createInstalledRowEffect({write}), {code: 'InvalidInstalledEffectPlanRecipe'});
  await assert.rejects(createInstalledRowEffect({write, managedPlanRecipe: Object.freeze({})}),
    {code: 'InvalidInstalledEffectPlanRecipe'});
  await assert.rejects(createInstalledRowEffect({write, managedPlanRecipes: Object.freeze({update: {}})}),
    {code: 'InvalidInstalledEffectPlanRecipe'});
  for (const invalid of [
    Object.freeze({...write, send: never}),
    Object.freeze({...write, async prepareUpdateWrite() {never();}}),
    Object.freeze({...write, kinds: ['create', 'update']}),
    Object.freeze({...write, writeOperation: never}),
    Object.freeze({...write, get operation() {return never();}}),
  ]) {
    await assert.rejects(createInstalledRowEffect({write: invalid}), {code: 'InvalidInstalledRowEffectDriver'});
  }
  await assert.rejects(createInstalledRowEffect({driver: write}), {code: 'InvalidInstalledRowEffectDriver'});
});
