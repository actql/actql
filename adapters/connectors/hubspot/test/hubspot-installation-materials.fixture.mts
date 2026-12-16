// Actual provider decoders with explicit parent construction ports. These
// cases establish shared material/ordering, not whole-initialization funding.
import assert from 'node:assert/strict';
import test from 'node:test';
import {createHash, Hash} from 'node:crypto';
import {loadInstalledHubSpotSource, prepareInstalledHubSpotMaterials, installedHubSpotSiteBinding} from '../host/installed-hubspot-source.mjs';
import {checked} from '../../../host-common/runtime-result.mjs';

type MaterialInput = Parameters<typeof prepareInstalledHubSpotMaterials>[1];
type LoadInput = Parameters<typeof loadInstalledHubSpotSource>[1];
type Construction = NonNullable<LoadInput['construction']>;
type Provider = MaterialInput['providerMoon'];
type CapacityMethod = 'clientProgramHubSpotMetadataIdentityCapacity' | 'clientProgramHubSpotReadTargetCapacity';
type Common = Pick<typeof import('../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js'),
  CapacityMethod | 'clientProgramHubSpotReadSequenceBounds'>;
type NativeInput<Value> = Readonly<{capacity(): unknown; project(): Value}>;
type View = Parameters<Construction['prepareDeclaration']>[0][number];
type Declared = Readonly<{
  originalViews: readonly View[];
  views?: readonly Readonly<{resource: string; fields: readonly string[]}>[];
}>;
type Implementation = ReturnType<Construction['sourceReaderImplementation']>;
type ReaderOptions = Parameters<Construction['createSourceReader']>[0];
type Target = Readonly<{metadataCid: string; fields: readonly string[]}>;
type RowSourceOptions = Readonly<{physicalTarget: readonly Target[]; bindingCid: string}>;
type AdmitTarget = (target: object, resource: string) => boolean;
type SiteOptions = Readonly<{connection: string; runAcquisitionLimits: unknown; admitsApprovalTarget: AdmitTarget}>;
type ReaderConstructionInput = Readonly<{
  limits: Readonly<Record<string, number>>;
  columnCount: number;
  readSequenceConstruction: Readonly<{capacity: unknown; sequence: unknown}>;
}>;
type FixtureConstruction = {
  configurationReader: Construction['configurationReader'];
  prepareNativeInput<Value>(input: NativeInput<Value>): Value;
  prepareDeclaration(views: readonly View[]): Readonly<{declared: Declared}>;
  prepareReadTarget<Value>(input: NativeInput<Value>): Value;
  sourceReaderImplementation(options: ReaderConstructionInput): Implementation;
  createSourceReader(options: ReaderOptions): unknown;
  openRowSite?(options: SiteOptions): Promise<unknown>;
  createRowSource?(options: RowSourceOptions): unknown;
};
type FixtureState = {
  events: string[];
  reads: string[];
  quotes: {name: string; args: unknown[]; capacity: unknown}[];
  retained: {capacity: unknown; output: unknown}[];
  active: boolean;
  nativeCalls: string[];
  declaration: Declared | undefined;
  targets?: readonly Target[];
  implementation?: Implementation;
};

function fixture(native: Provider, common: Common) {
  const site = {version: 'actql-installed-hubspot-site/0.1', apiOrigin: 'https://api.hubapi.com',
    credentialAuthorityId: 'fixture', credentialKeyId: 'key', credentialPrivateKeyPath: '/unused/key',
    environment: 'fixture', journalRoot: '/unused/journal', namespaceId: 'fixture',
    siteGeneration: 1, siteKey: 'fixture', tokenEnvironment: 'ACTQL_HUBSPOT_FIXTURE'};
  const limits = {maxResponseBytes: 8192, maxNodes: 2000, maxDepth: 24, maxProperties: 20,
    maxNameUnits: 256, maxPages: 2, maxRows: 10, maxRequests: 8, perPage: 2, maxColumns: 10,
    maxCursorUnits: 256, maxValueNodes: 2000, maxValueTextBytes: 8192,
    maxRowsWireBytes: 8192, maxRowsWireNodes: 2000, maxRowsWireDepth: 24,
    maxObjects: 2, maxDeclarationBytes: 8192, maxDeclarationNodes: 2000, maxSecretBytes: 128};
  const profile = {version: 'actql-installed-hubspot-source/0.1', connectorId: 'fixture', portalId: '7',
    resources: [{resource: 'companies', objectType: 'companies'}, {resource: 'contacts', objectType: 'contacts'}],
    metadataPath: '/unused/metadata.json', siteProfilePath: '/unused/site.json',
    metadataResources: {account: 'account', properties: 'properties'}, accountConfigurationWire: '{}', limits};
  const encode = (value: unknown) => Buffer.from(JSON.stringify(value)).toString('base64');
  const properties = {results: [
    {name: 'amount', type: 'number', fieldType: 'number', calculated: false, modificationMetadata: {readOnlyValue: false}},
    {name: 'readonly_note', type: 'string', fieldType: 'text', calculated: false, modificationMetadata: {readOnlyValue: true}},
  ]};
  const metadata = {version: 'actql-hubspot-read-metadata/0.1', connectorId: 'fixture', portalId: '7',
    apiOrigin: site.apiOrigin, accountBody: encode({portalId: 7}), objects: profile.resources.map(value =>
      ({...value, propertiesBody: encode(properties)}))};
  const state: FixtureState = {events: [], reads: [], quotes: [], retained: [], active: false, nativeCalls: [], declaration: undefined};
  const provider = Object.freeze(Object.fromEntries(Object.entries(native).map(([name, value]) =>
    [name, typeof value !== 'function' ? value : (...args: unknown[]) => {
      assert.equal(state.active, true, `provider ${name} outside original constructor`);
      state.nativeCalls.push(name); return Reflect.apply(value, native, args);
    }]))) as Provider;
  const quote = (name: string) => (...args: unknown[]) => {
    const capacity = Object.freeze({originalQuote: state.quotes.length + 1});
    state.quotes.push({name, args, capacity}); return capacity;
  };
  const originalQuote = <Method extends CapacityMethod>(name: string, method: Method) => (...args: Parameters<Common[Method]>) => {
    const result = (common[method] as (...input: Parameters<Common[Method]>) => unknown)(...args);
    state.quotes.push({name, args, capacity: checked(result)});
    return result;
  };
  const moon = Object.freeze({clientProgramHubSpotAccountConstructionCapacity: quote('account'),
    clientProgramHubSpotObjectConstructionCapacity: quote('object'),
    clientProgramHubSpotMetadataIdentityCapacity: originalQuote('metadata-identity', 'clientProgramHubSpotMetadataIdentityCapacity'),
    clientProgramHubSpotReadTargetCapacity: originalQuote('target', 'clientProgramHubSpotReadTargetCapacity'),
    clientProgramHubSpotReadSequenceBounds: common.clientProgramHubSpotReadSequenceBounds,
    clientProgramHubSpotSourceReaderObservedCapacity: quote('source-reader')});
  const construction: FixtureConstruction = {
    configurationReader: {async readJson(path) {
      state.reads.push(path);
      if (path === profile.siteProfilePath) return site;
      assert.equal(path, profile.metadataPath); return metadata;
    }},
    prepareNativeInput(original) {
      assert(Object.isFrozen(original)); const capacity = original.capacity();
      state.events.push(`reserve:${state.quotes.at(-1)!.name}`); state.active = true;
      let output;
      try {output = original.project();} finally {state.active = false;}
      assert(Object.isFrozen(output)); state.retained.push({capacity, output});
      state.events.push('retained'); return output;
    },
    prepareDeclaration(views) {
      state.events.push('declaration');
      state.declaration = Object.freeze({originalViews: views}); return {declared: state.declaration};
    },
    prepareReadTarget(projection) {
      const capacity = projection.capacity();
      assert.strictEqual(capacity, state.quotes.at(-1)!.capacity);
      assert.deepEqual(state.quotes.at(-1)!.args, [2, 6n]);
      state.targets = projection.project() as readonly Target[];
      assert.equal(state.targets[0].metadataCid, (state.retained.at(-1)!.output as {metadataCid: string}).metadataCid);
      assert(Object.isFrozen(state.targets));
      assert(state.targets.every(value => Object.isFrozen(value) && Object.isFrozen(value.fields)));
      state.events.push('read-target'); return state.targets as unknown as ReturnType<typeof projection.project>;
    },
    sourceReaderImplementation(options) {
      assert(['declaration', 'read-target'].includes(state.events.at(-1)!));
      const original = state.quotes.at(-1)!;
      assert.equal(original.name, 'source-reader');
      assert.equal(original.args.length, 7);
      assert.deepEqual(original.args[6], []);
      assert(Object.isFrozen(original.args[6]));
      assert.strictEqual(options.readSequenceConstruction.capacity, original.capacity);
      assert.equal(options.columnCount, 3);
      assert.equal(options.limits.maxTotalResponseBytes, 65536);
      assert.equal(options.limits.maxTargetBytes, 1342);
      assert.equal(options.limits.maxRows, 2); assert.equal(options.limits.maxTotalRows, 10);
      assert.deepEqual(options.readSequenceConstruction.sequence, {
        operation: 'hubspot:objects:list', maxUses: 2, children: [
          {operation: 'hubspot:account:details', resource: 'account', maxUses: 8},
          {operation: 'hubspot:properties:read', resource: 'properties', maxUses: 8},
        ]});
      state.events.push('reader-implementation');
      state.implementation = Object.freeze({capacity: original.capacity,
        runAcquisitionLimits: Object.freeze({originalImplementation: true})});
      return state.implementation;
    },
    createSourceReader() {assert.fail('no Source reader after failed Site');},
  };
  return {profile, site, metadata, state, construction, moon, provider, encode,
    prepare: () => prepareInstalledHubSpotMaterials(profile, {moon, providerMoon: provider, construction} as MaterialInput)};
}

export function registerHubSpotInstallationMaterialTests(native: Provider, common: Common) {
  const makeFixture = () => fixture(native, common);
  test('HubSpot shared installation retains every original Catalog and complete read-only schema once', async () => {
    const f = makeFixture(), original = await f.prepare();
    assert.deepEqual(Object.keys(original).sort(), ['catalogs', 'declared', 'installed', 'metadata', 'objects', 'siteProfile']);
    assert(Object.isFrozen(original)); assert.strictEqual(original.metadata, f.metadata);
    assert.strictEqual(original.declared, f.state.declaration);
    assert.deepEqual(f.state.reads, [f.profile.siteProfilePath, f.profile.metadataPath]);
    assert.deepEqual(f.state.quotes.map(value => value.name), ['account', 'object', 'object']);
    assert.deepEqual(f.state.events, ['reserve:account', 'retained', 'reserve:object', 'retained',
      'reserve:object', 'retained', 'declaration']);
    assert.deepEqual([...original.catalogs.keys()], ['companies', 'contacts']);
    for (const [index, view] of (original.declared as Declared).originalViews.entries()) {
      assert.strictEqual(view, (f.state.retained[index + 1].output as {view: View}).view);
      assert.strictEqual(original.catalogs.get(view.resource), (f.state.retained[index + 1].output as {catalog: unknown}).catalog);
      const wire = JSON.parse(view.schema_wire);
      assert.deepEqual(wire, {id: {type: 'string', nullable: false},
        amount: {type: 'decimal', nullable: true, precision: 38, scale: 10},
        readonly_note: {type: 'string', nullable: true}});
    }
    assert.equal(f.state.nativeCalls.filter(name => name === 'hubspotProjectProperties').length, 2);
    assert.equal(f.state.nativeCalls.filter(name => name === 'hubspotRequireInstalledAccountIdentity').length, 1);
  });

  test('HubSpot standard Source consumes the same shared materials before opening its original Site', async () => {
    const f = makeFixture(), marker = new Error('original Site boundary');
    f.construction.openRowSite = async options => {
      assert.equal(options.connection, 'hubspot:fixture');
      assert.equal(f.state.retained.length, 4); assert.strictEqual(f.state.events.at(-1), 'reader-implementation');
      assert.strictEqual(options.runAcquisitionLimits, f.state.implementation!.runAcquisitionLimits);
      assert.equal(options.admitsApprovalTarget({version: 'actql-installed-hubspot-target/0.1',
        apiOrigin: f.site.apiOrigin, portalId: '7', resource: 'companies', objectType: 'companies',
        metadataCid: 'foreign', fields: ['amount']}, 'companies'), false);
      throw marker;
    };
    // Supply the existing public shape without entering a physical Source.
    f.state.declaration = undefined;
    const prepare = f.construction.prepareDeclaration;
    f.construction.prepareDeclaration = views => {
      const {declared} = prepare(views);
      return {declared: {...declared, views: views.map(view => ({resource: view.resource, fields: ['id', 'amount', 'readonly_note']}))}};
    };
    f.construction.createRowSource = () => assert.fail('no Source after failed Site');
    await assert.rejects(loadInstalledHubSpotSource(f.profile, {moon: f.moon, providerMoon: f.provider,
      construction: f.construction as unknown as Construction, runtimeBundleCid: 'unused', resolveSecret: () => assert.fail('no secret')}),
    error => error === marker);
    assert.deepEqual(f.state.reads, [f.profile.siteProfilePath, f.profile.metadataPath]);
    assert.deepEqual(f.state.quotes.map(value => value.name), ['account', 'object', 'object', 'metadata-identity', 'target', 'source-reader']);
    const [first, second] = f.metadata.objects;
    assert.deepEqual(f.state.quotes[3].args, [2,
      BigInt(f.metadata.accountBody.length + first.propertiesBody.length + second.propertiesBody.length),
      BigInt(f.metadata.version.length + f.metadata.connectorId.length + f.metadata.portalId.length +
        f.metadata.apiOrigin.length + first.resource.length + first.objectType.length +
        second.resource.length + second.objectType.length)]);
    assert.deepEqual(f.state.events, ['reserve:account', 'retained', 'reserve:object', 'retained',
      'reserve:object', 'retained', 'reserve:metadata-identity', 'retained', 'declaration', 'read-target', 'reader-implementation']);
  });

  test('HubSpot immutable target DATA preserves complete identity and the same real reader objectType across mutation', async () => {
    const f = makeFixture(), originalMetadata = JSON.stringify(f.metadata);
    const canonical = (value: unknown): string => value !== null && typeof value === 'object'
      ? Array.isArray(value) ? '[' + value.map(canonical).join(',') + ']'
        : '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' + canonical((value as Record<string, unknown>)[key])).join(',') + '}'
      : JSON.stringify(value);
    const digest = (value: unknown) => 'sha256:' + createHash('sha256').update(canonical(value)).digest('hex');
    const expected = {version: 'actql-installed-hubspot-target/0.1', apiOrigin: f.site.apiOrigin,
      portalId: '7', resource: 'companies', objectType: 'companies',
      metadataCid: digest(f.metadata), fields: ['amount']};
    let admission: AdmitTarget, reader: ReaderOptions, output: RowSourceOptions;
    const prepare = f.construction.prepareDeclaration;
    f.construction.prepareDeclaration = views => ({declared: {...prepare(views).declared,
      views: views.map(view => ({resource: view.resource, fields: ['id', 'amount', 'readonly_note']}))}});
    f.construction.openRowSite = async options => {
      admission = options.admitsApprovalTarget;
      assert(admission(expected, 'companies'));
      for (const change of [() => f.metadata.objects[0].objectType = 'contacts',
        () => f.metadata.objects[0].propertiesBody = 'e30=', () => f.metadata.objects.reverse(),
        () => f.metadata.objects = [], () => f.metadata.accountBody = 'e30=']) assert.throws(change, TypeError);
      f.profile.resources[0].objectType = 'contacts';
      return {site: {credential: {control: {}}, issueReadGrant: () => ({})},
        authorization: {context: {contextCid: 'original-context'}, authorize: async () => ({action: 'dispatch'})}};
    };
    f.construction.createSourceReader = options => {
      reader = options; return {capacity: options.implementation.capacity};
    };
    f.construction.createRowSource = options => {output = options; return options;};
    await loadInstalledHubSpotSource(f.profile, {moon: f.moon, providerMoon: native,
      construction: f.construction as unknown as Construction, runtimeBundleCid: 'original-runtime'});
    assert.strictEqual(output!.physicalTarget, f.state.targets);
    assert.deepEqual(output!.physicalTarget[0], {...expected, fields: ['id', 'amount', 'readonly_note']});
    assert.equal(output!.bindingCid, digest({version: 'actql-installed-hubspot-binding/0.1',
      contextCid: 'original-context', runtimeBundleCid: 'original-runtime', metadataCid: digest(JSON.parse(originalMetadata)), site: f.site}));
    assert.equal(output!.bindingCid, installedHubSpotSiteBinding({contextCid: 'original-context',
      runtimeBundleCid: 'original-runtime', metadata: f.metadata, site: f.site}));
    assert.equal(JSON.stringify(f.metadata), originalMetadata);
    for (const binding of [{...expected, objectType: 'contacts'}, {...expected, metadataCid: 'foreign'},
      {...expected, fields: ['amount', 'amount']}, {...expected, fields: ['foreign']},
      {...expected, portalId: '8'}, {...expected, extra: 'foreign'}]) assert.equal(admission!(binding, 'companies'), false);
    const sequence = reader!.prepareReadSequence({resource: 'companies', columns: ['id', 'amount'],
      responseBorrow: {}, originalAuthorization: {scope: {runInvocationCid: 'run', dispatchRequestCid: 'dispatch'}}});
    const marker = new Error('original properties request'), paths: string[] = [];
    await assert.rejects(sequence.read({signal: new AbortController().signal, consumeObservation() {}, async readChild({prepare}) {
      const child = prepare(); paths.push(child.request.path);
      if (paths.length === 1) return child.project({accepted: true, statusCode: 200, body: Buffer.from('{"portalId":7}')});
      assert.equal(child.request.path, '/crm/v3/properties/companies'); throw marker;
    }} as Parameters<typeof sequence.read>[0]), error => error === marker);
    assert.deepEqual(paths, ['/account-info/v3/details', '/crm/v3/properties/companies']);
    sequence.retire();
  });

  test('HubSpot immutable original metadata refuses accessors before provider or Site work', async () => {
    for (const kind of ['root', 'object', 'array']) {
      const f = makeFixture();
      const [owner, key] = kind === 'root' ? [f.metadata, 'accountBody']
        : kind === 'object' ? [f.metadata.objects[0], 'objectType'] : [f.metadata.objects, '0'];
      Object.defineProperty(owner, key, {enumerable: true, get() {assert.fail('no metadata getter');}});
      await assert.rejects(f.prepare(), {code: 'InvalidInstalledHubSpotMetadata'});
      assert.equal(f.state.nativeCalls.length, 0); assert.equal(f.state.quotes.length, 0);
    }
  });

  test('HubSpot metadata identity refuses before hashing when its original constructor is not admitted', async t => {
    const f = makeFixture(), refusal = new Error('original identity admission refused');
    let hashes = 0;
    const update = Hash.prototype.update;
    t.mock.method(Hash.prototype, 'update', function(this: Hash, value: string | NodeJS.ArrayBufferView, ...args: unknown[]) {
      if (typeof value === 'string' && value.includes('actql-hubspot-read-metadata/0.1')) hashes++;
      return Reflect.apply(update, this, [value, ...args]);
    });
    const prepare = f.construction.prepareNativeInput;
    f.construction.prepareNativeInput = projection => prepare(Object.freeze({
      capacity() {
        const capacity = projection.capacity();
        if (f.state.quotes.at(-1)!.name === 'metadata-identity') throw refusal;
        return capacity;
      }, project: projection.project,
    }));
    const declaration = f.construction.prepareDeclaration;
    f.construction.prepareDeclaration = views => ({declared: {...declaration(views).declared,
      views: views.map(view => ({resource: view.resource, fields: ['id', 'amount', 'readonly_note']}))}});
    f.construction.createRowSource = f.construction.openRowSite = () => assert.fail('no Site after refused identity');
    f.construction.prepareReadTarget = projection => {projection.capacity(); throw refusal;};
    await assert.rejects(loadInstalledHubSpotSource(f.profile, {moon: f.moon, providerMoon: native,
      construction: f.construction as unknown as Construction, runtimeBundleCid: 'unused'}), error => error === refusal);
    assert.equal(hashes, 0);
    assert.equal(f.state.retained.length, 3, 'the original earlier provider outputs remain retained');
  });

  test('HubSpot shared installation preserves account and Catalog refusal order without Site or later constructor', async () => {
    for (const failure of ['account', 'properties']) {
      const f = makeFixture();
      if (failure === 'account') f.metadata.accountBody = f.encode({portalId: 8});
      else f.metadata.objects[0].propertiesBody = f.encode({results: [{name: 'bad', type: 'unsupported', fieldType: 'unknown'}]});
      await assert.rejects(f.prepare());
      assert.deepEqual(f.state.quotes.map(value => value.name), failure === 'account' ? ['account'] : ['account', 'object']);
      assert.equal(f.state.retained.length, failure === 'account' ? 0 : 1);
      assert.equal(f.state.events.includes('declaration'), false);
    }
    const f = makeFixture();
    await assert.rejects(prepareInstalledHubSpotMaterials(f.profile,
      {moon: f.moon, providerMoon: f.provider} as unknown as MaterialInput),
      {code: 'HubSpotSourceConstructionUnavailable'});
    assert.equal(f.state.reads.length, 0); assert.equal(f.state.nativeCalls.length, 0);
  });
}
