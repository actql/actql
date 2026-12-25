import assert from 'node:assert/strict';
import type {bindInstalledSourceConstruction} from '../../../host-node/installed-host-services.mjs';
import test from 'node:test';
import {createInstalledRowSourceAcquisition} from '../../../host-node/installed-row-source-acquisition.mjs';
import {boundConstructionActualFixture} from
  '../../../host-node/fixtures/bound-construction-actual.fixture.mjs';
import {installedConnectors} from
  '../../../connectors-builtin/installations.generated.mjs';
import {createInstalledConnectorTable} from
  '../../../host-node/installed-connectors.mjs';

type AcquisitionPorts = Parameters<typeof createInstalledRowSourceAcquisition>[0];
type AcquisitionOpen = Parameters<ReturnType<typeof createInstalledRowSourceAcquisition>['open']>[0];
type Construction = ReturnType<typeof bindInstalledSourceConstruction>;
type PreparedSite = Awaited<ReturnType<Construction['openSpecializedSite']>> &
  {authorization: {assertConfigurationCurrent(): unknown}};

test('actual Salesforce discovery retains its original Site without a Run reader', async t => {
  const fixture = await boundConstructionActualFixture(t);
  const selected = await fixture.salesforceProfile();
  const original = installedConnectors.find(entry => entry.registration === 'salesforce')!;
  const module = await original.source!.load() as {load(profile: unknown, options: {construction: Construction}): Promise<unknown>};
  let opened!: PreparedSite;
  const connectorTable = createInstalledConnectorTable([{...original, source: {...original.source,
    async load() {return {...module, async load(profile: unknown, options: {construction: Construction}) {
      const bound = options.construction;
      const construction = Object.freeze({...bound,
        async openSpecializedSite(input: Parameters<Construction['openSpecializedSite']>[0]) {
          opened = await bound.openSpecializedSite(input) as PreparedSite;
          return opened;
        },
        createResourceDiscovery(input: Parameters<Construction['createResourceDiscovery']>[0]) {
          assert.ok(opened?.site);
          assert.doesNotThrow(() => opened.authorization.assertConfigurationCurrent());
          return bound.createResourceDiscovery(input);
        }});
      return module.load(profile, {...options, construction});
    }};}}}]);
  const source = await fixture.load(selected, {connectorTable});
  assert.equal(fixture.sources[0], source);
  assert.equal('openPhysicalCapture' in source, false);
  assert.ok('discoveryOnly' in source && source.discoveryOnly === true);
  assert.equal(typeof ('discovery' in source && source.discovery), 'function');
  assert.equal(fixture.retire(), false, 'the actual Source retains its original initialization parent');
  assert.doesNotThrow(() => opened.authorization.assertConfigurationCurrent());
  await source.close();
  assert.throws(() => opened.authorization.assertConfigurationCurrent(),
    {code: 'AuthorizationDecisionScopeClosed'});
  await fixture.close();
  assert.equal(fixture.retire(), true);
});

for (const refused of [true, false]) {
  test(`actual native read facts ${refused ? 'never precede refused Run backing' : 'keep failed preparation in the same admitted Run cleanup'}`, async () => {
    const prepared = Object.freeze({checkedSource: Object.freeze({requirementCid: 'original-requirement'})});
    const program = Object.freeze({}), access = Object.freeze({});
    const acquisition = Object.freeze({}), ledger = Object.freeze({}), run = Object.freeze({});
    const originalRead = Object.freeze({}), provider = Object.freeze({});
    const transport = Object.freeze({transferBytes: 12n, executionBytes: 4n});
    const preparingSourceReads = new Set([originalRead]);
    const failure = Object.freeze({originalFailure: true}), events: string[] = [];
    const owner = {checkedOwner: program, effectful: false, access, occurrence: {stage: 0, input: 0, task: 0},
      acquisition, originalRead, resource: 'Account', wholeInput: false};
    const ports = {preparations: new WeakMap([[prepared, owner]]), originalReader: {capacity: provider},
      sourceAccess: access, captureCapacity(actual: unknown) {assert.equal(actual, owner);events.push('quote');},
      currentRead: async () => ({basis: 'policy'}), directReadIdentity: undefined,
      moon: {clientProgramRowSourceColumns(actual: unknown) {assert.equal(actual, acquisition);return ['Id'];}},
      cid: () => 'original-cid',
      resourceTransport(resource: string) {assert.equal(resource, 'Account');events.push('transport');return transport;},
      limits: {maxPageBytes: 4}, readerDemand: undefined, listingReportCapacity: undefined, preparingSourceReads,
      closeSourceRead: undefined,
      async prepareRead(input: {prepared: unknown; acquisition: unknown; resource: string}) {
        assert.equal(input.prepared, prepared);assert.equal(input.acquisition, acquisition);
        assert.equal(input.resource, 'Account');
        events.push('facts');throw failure;
      },
      startInstalledRowRun(input: {ledger: unknown; acquisition: unknown; originalRead: unknown; capacity: {provider: unknown}}) {
        assert.equal(input.ledger, ledger);assert.equal(input.acquisition, acquisition);
        assert.strictEqual(input.originalRead, originalRead);
        assert.deepEqual(input.capacity, {...transport, provider});
        assert.strictEqual(input.capacity.provider, provider);
        events.push('reserve');if (refused) throw failure;
        return {run, closeAfterFailure(actual: {started: boolean}) {assert.equal(actual.started, false);events.push('original-cleanup');}};
      },
    };
    const {open} = createInstalledRowSourceAcquisition(ports as unknown as AcquisitionPorts);
    await assert.rejects(open({preparedProgram: program, sourceAccess: access,
      preparedSource: prepared, ledger} as unknown as AcquisitionOpen), error =>
      (error as {cause?: unknown; outcome?: string}).cause === failure && (error as {outcome?: string}).outcome === 'not_started');
    assert.deepEqual(events, refused ? ['quote', 'transport', 'reserve']
      : ['quote', 'transport', 'reserve', 'facts', 'original-cleanup']);
    assert.equal(preparingSourceReads.has(originalRead), refused);
  });
}
