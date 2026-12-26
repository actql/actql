import assert from 'node:assert/strict';
import test from 'node:test';
import {installAdoptedSalesforceUpdate, salesforceValuesUpdateDocument}
  from './adopted-salesforce-update.fixture.mjs';

test('a published Salesforce Update checks its original Mapping without provider I/O', async t => {
  const fixture = await installAdoptedSalesforceUpdate(t, {});
  const {mapping, org} = fixture;
  const before = org.seen.length;
  const {client, close} = await fixture.open('local');
  try {
    const original = salesforceValuesUpdateDocument(mapping.mappingRef, ['a00000000000001AAA']);
    const outcome = await client.check(JSON.parse(original), {kind: 'program', scope: 'bound_input'});
    assert.equal(outcome.outcome, 'completed');
    assert.equal(outcome.report.verdict, 'verified', JSON.stringify(outcome.report));
    const foreign = original.replace(mapping.mappingRef, 'mapping:crm-main/foreign.v1');
    const refused = await client.check(JSON.parse(foreign), {kind: 'program', scope: 'bound_input'});
    assert.equal(refused.outcome, 'completed');
    assert.notEqual(refused.report.verdict, 'verified');
    assert.equal(org.seen.length, before);
  } finally {
    await close();
  }
});
