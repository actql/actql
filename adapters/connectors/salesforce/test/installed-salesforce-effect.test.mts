import assert from 'node:assert/strict';
import test from 'node:test';
import './effect-target-read-inventory.test.mjs';
import '../../../host-node/installed-row-json.test.mjs';
import {openSalesforceValuesHost} from './installed-salesforce-effect.fixture.mjs';
import {accountConfiguration, installedEffect, installedSalesforceValues, recordEntry,
  updateProgram} from './installed-salesforce-provider.fixture.mjs';

type Installation = Awaited<ReturnType<typeof installedEffect>>;
type Org = Installation['org'];
const writesOf = (org: Org) => org.seen.filter(item => item.method === 'PATCH' ||
  item.method === 'POST');
const recordReads = (org: Org) => org.seen.filter(item => item.method === 'GET' &&
  /\/sobjects\/[A-Za-z_]+\/[^/]+$/u.test(item.path!) &&
  !item.path!.endsWith('/describe'));
const update = {resource: 'Test_Record__c', kind: 'update', fields: ['Name']};

test('a denied check read writes nothing', async t => {
  const installation = await installedSalesforceValues(t, {writes: [update]});
  const {orgId} = installation.org;
  const defaultRead = recordEntry(orgId, 'read');
  const defaultWrite = recordEntry(orgId, 'effect');
  const account = JSON.parse(installation.profile.accountConfigurationWire) as
    {entries: Parameters<typeof accountConfiguration>[0]};
  // Remove only the Salesforce read grant. The submitter can still read its Run.
  const accountConfigurationWire = accountConfiguration([defaultWrite,
    ...account.entries.filter(entry => entry.entry_id !== defaultRead.entry_id &&
      entry.entry_id !== defaultWrite.entry_id),
  ]);
  const host = await openSalesforceValuesHost({...installation,
    profile: {...installation.profile, accountConfigurationWire},
    load: () => installation.load({accountConfigurationWire}),
  });
  const run = await host.start(updateProgram(host.installed.mappings), 'denied-check read');
  const result = await run.wait({signal: AbortSignal.timeout(12_000)});
  assert.equal(result.status, 'failed');
  assert.equal(result.result_available, false);
  assert.equal(result.terminal_error?.code, 'ACTQL_E_UNPUBLISHED_RUN');
  assert.equal(writesOf(installation.org).length, 0);
  assert.equal(recordReads(installation.org).length, 0);
  assert.deepEqual((host.dispatchFailures as {code: string}[]).map(({code}) => code),
    ['ExecutionAuthorizationDenied']);
  await host.close();
});
