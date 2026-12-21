import assert from 'node:assert/strict';
import {readFile, writeFile} from 'node:fs/promises';
import {dirname, join} from 'node:path';
import test from 'node:test';
import * as generatedCommon from '../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';
import * as generatedSalesforce from '../../../../_build/js/release/build/connectors/salesforce/host_node/host_node.js';
import {createInstalledLoaderParent} from '../../../host-node/fixtures/installed-loader-parent.fixture.mjs';
import {loadInstalledEffect, publishInstalledEffectProfile} from '../../../host-node/installed-effect.mjs';
import {installedRowEffectAdoptedMappingAccess, installedRowEffectMappingAccess} from
  '../../../host-node/installed-row-effect.mjs';
import {INSTALLED_SALESFORCE_EFFECT_VERSION} from '../host/installed-salesforce-effect.mjs';
import {openSalesforceEffectSiteFixture, salesforceSiteAccountConfiguration} from './salesforce-effect-site.fixture.mjs';

type SiteFixture = Parameters<typeof openSalesforceEffectSiteFixture>[1];
const moon = generatedCommon as typeof generatedCommon & SiteFixture['commonMoon'] &
  Parameters<typeof createInstalledLoaderParent>[0]['moon'] &
  Parameters<typeof publishInstalledEffectProfile>[1]['moon'];
const salesforceMoon = generatedSalesforce as typeof generatedSalesforce & SiteFixture['salesforceMoon'];

test('a published Salesforce Update restores its original Mapping while the adopted execution loan stays unavailable',
  async t => {
    const org = await openSalesforceEffectSiteFixture(t, {commonMoon: moon, salesforceMoon,
      runInvocationCid: 'sha256:' + '1'.repeat(64), dispatchRequestCid: 'sha256:' + '2'.repeat(64)});
    const root = dirname(org.profilePath);
    const siteProfilePath = join(root, 'update-site.json');
    const effectProfilePath = join(root, 'update-effect.json');
    const publicationPath = join(root, 'update-publication.json');
    const baseEnvironmentWire = (await readFile(new URL('../../../../spec/local-check-environment.json',
      import.meta.url), 'utf8')).trimEnd();
    const runtimeUrl = new URL('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
      import.meta.url);
    const site = JSON.parse(await readFile(org.profilePath, 'utf8'));
    await writeFile(siteProfilePath, JSON.stringify({...site, journalRoot: join(root, 'update-credential-journal')}));
    await writeFile(effectProfilePath, JSON.stringify({
      version: INSTALLED_SALESFORCE_EFFECT_VERSION, siteProfilePath, publicationPath, connectorId: 'crm-main',
      accountConfigurationWire: salesforceSiteAccountConfiguration([org.orgId]),
      writes: [{resource: 'Test_Record__c', kind: 'update', fields: ['Name']}],
    }));
    const options = {root, principalId: 'principal-a', moon, runtimeUrl, baseEnvironmentWire,
      resolveSecret: async () => 'test-only-secret'};
    const published = await publishInstalledEffectProfile(effectProfilePath, options) as
      {mappings: readonly {resource: string; mappingRef: string; mappingCid: string}[]};
    const observed = org.seen.length;
    const parent = createInstalledLoaderParent(options);
    parent.open();
    try {
      const effect = await parent.load(loadInstalledEffect, effectProfilePath, options);
      assert.ok(effect);
      assert.deepEqual(effect.mappings, published.mappings.map(({resource, mappingRef, mappingCid}) =>
        ({resource, kind: 'update', target: `connector://crm-main/${resource}`, mappingRef, mappingCid})));
      assert.deepEqual(installedRowEffectMappingAccess(effect),
        {connection: `salesforce:${org.orgId}`, resources: ['Test_Record__c']});
      assert.equal(installedRowEffectAdoptedMappingAccess(effect), undefined);
      assert.equal(org.seen.length, observed, 'installed startup performs no provider I/O');
    } finally {
      await parent.close();
    }
  });
