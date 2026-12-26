import assert from 'node:assert/strict';
import test from 'node:test';
import {effectProgram, installAdoptedSalesforceUpdate} from './adopted-salesforce-update.fixture.mjs';

const target = 'connector://crm-main/Test_Record__c';
const rows = [{id: 'a00000000000001AAA', label: 'one', key: 'key-1'}];
const schema = {
  id: {type: 'string', nullable: false},
  label: {type: 'string', nullable: false},
  key: {type: 'string', nullable: false},
};

function programs(mapping: string) {
  const write = {target, mapping, from: {result: 'rows'}};
  return {
    update: {update: {...write, id: 'id', set: {Name: {field: 'label'}}}},
    upsert: {upsert: {...write, key: 'key', set: {Name: {field: 'label'}}}},
    create: {create: write},
  };
}

test('published Salesforce mappings verify only their original write shape', async t => {
  for (const kind of ['update', 'upsert', 'create'] as const) {
    await t.test(kind, async operation => {
      const fixture = await installAdoptedSalesforceUpdate(operation,
        {create: kind === 'create', upsert: kind === 'upsert'});
      const {mapping, org} = fixture;
      const {client, close} = await fixture.open('local');
      const before = org.seen.length;
      const selected = programs(mapping.mappingRef);
      const check = async (effect: unknown) => {
        const outcome = await client.check(effectProgram({save: effect}, rows, schema),
          {kind: 'program', scope: 'bound_input'});
        assert.equal(outcome.outcome, 'completed');
        return outcome.report;
      };
      try {
        const original = await check(selected[kind]);
        assert.equal(original.verdict, 'verified', JSON.stringify(original));
        for (const other of ['update', 'upsert', 'create'] as const) {
          if (other === kind) continue;
          const foreign = await check(selected[other]);
          assert.notEqual(foreign.verdict, 'verified', JSON.stringify(foreign));
        }
        if (kind === 'update') {
          const broader = await check({update: {...selected.update.update,
            set: {Name: {field: 'label'}, External_Key__c: {field: 'key'}}}});
          assert.notEqual(broader.verdict, 'verified', JSON.stringify(broader));
        }
        assert.equal(org.seen.length, before);
      } finally {
        await close();
      }
    });
  }
});
