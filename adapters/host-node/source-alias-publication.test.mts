import assert from 'node:assert/strict';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test, {type TestContext} from 'node:test';
import {canonicalText} from '../../scripts/check-canonical-json.mjs';
import {createNodeAuthorizationGate} from './authorization.mjs';
import {createInstalledConnectorTable} from './installed-connectors.mjs';
import type {InventoryMember, LoadOptions} from './installed-source-inventory.mjs';

const {loadInstalledSource, installedSourceIdentity, installedSourcePublicationFacts} = await import(
  process.env.ACTQL_TEST_NAMESPACE_INSTALLED_SOURCE_MODULE ?? new URL('./installed-source.mjs', import.meta.url).href) as typeof import('./installed-source.mjs');
const {observeSourceAliasNamespace, sourceAliasNamespaceObservationFacts,
  observeSourceSelectorNamespace, sourceSelectorNamespaceObservationFacts,
  sourceAliasPublication} = await import(process.env.ACTQL_TEST_NAMESPACE_PUBLICATION_MODULE ??
    new URL('./source-alias-publication.mjs', import.meta.url).href) as typeof import('./source-alias-publication.mjs');

type PublicationRuntime = Parameters<typeof sourceAliasPublication>[0];
type Runtime = LoadOptions['moon'] & PublicationRuntime &
  Required<Pick<PublicationRuntime, 'clientProgramCheckEnvironment'>> & {
    clientProgramCheckSourceSelectorRange(environment: unknown, registrations: readonly unknown[]): unknown;
  };
type EnvironmentFixture = {
  evidence_bundle_cid: string;
  source_views: readonly {contract_cid: string; output: {schema: {cid: string}}}[];
};
type AuthorizationOptions = NonNullable<Parameters<typeof createNodeAuthorizationGate>[0]>;
type DisclosureOptions = Pick<AuthorizationOptions, 'decide'> & {
  name?: string;
  operation?: string;
  outcome?: string;
  principal?: string;
  deferral?: object;
};
type InstallationOptions = {
  names?: string[];
  generation?: number;
  changeDuringLoad?: boolean;
  changeAliasesDuringLoad?: string[];
  identityFailure?: boolean;
  environmentWire?: string;
};

const moon = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href) as Runtime;
const wire = JSON.parse(await readFile(new URL('./fixtures/query-amount-environment.json', import.meta.url), 'utf8')) as EnvironmentFixture;
const environment = moon.clientProgramCheckEnvironment(canonicalText(wire),
  wire.evidence_bundle_cid, false, false, true, true, false, false, false);
const alias = (name: string) => ({name, sourceRef: 'connector://crm/main/r#v',
  sourceViewContractCid: wire.source_views[0].contract_cid,
  schemaContractCid: wire.source_views[0].output.schema.cid});
const binding = (digit = '1', principalId = 'reader') => Object.freeze({principalId,
  contextCid: `sha256:${digit.repeat(64)}`,
  inputs: Object.freeze([Object.freeze({document_id: 'source', kind: 'text' as const,
    revision: `rev:${digit.repeat(64)}`, byte_length: 3})])});

async function authorization(t: TestContext, {name = 'queries', operation = 'inspect_absence',
  outcome = 'allow', principal = 'reader', decide, deferral}: DisclosureOptions = {}) {
  const gate = await createNodeAuthorizationGate({
    configuration: canonicalText({version: 'actql-execution-account-config/0.1',
      account_id: 'source-namespace', entries: [{entry_id: 'namespace-disclosure',
        outcome, principal: {any_of: [principal]},
        connection: {any_of: ['actql-source-namespace']}, resource: {any_of: [name]},
        operation: {any_of: [operation]}, exclusions: []}]}),
    context: {principal, contextCid: `sha256:${'a'.repeat(64)}`},
    ...(decide === undefined ? {} : {decide, answeringAuthorities: ['reviewer']}),
    ...(deferral === undefined ? {} : {deferral: deferral as AuthorizationOptions['deferral']})});
  t.after(() => gate.close());
  return gate;
}

async function installed(t: TestContext, {names = ['records'], generation = 1, changeDuringLoad, changeAliasesDuringLoad,
  identityFailure = false, environmentWire}: InstallationOptions = {}) {
  const directory = await mkdtemp(join(tmpdir(), 'actql-namespace-'));
  t.after(() => rm(directory, {recursive: true, force: true}));
  const path = join(directory, 'source.json');
  const profile = {version: 'actql-installed-namespace-fixture/0.1', generation,
    queryAliases: names.map(alias)};
  await writeFile(path, JSON.stringify(profile));
  const counts = {loads: 0, source: 0, model: 0, effect: 0, credential: 0};
  const connectorTable = createInstalledConnectorTable([{
    name: 'namespace_fixture', registration: 'namespace_fixture', revision: 'namespace_fixture/0.1',
    source: {profileVersion: profile.version, load: async () => ({
      check: (value: unknown) => value,
      identityParts: (value: unknown) => {
        if (identityFailure) throw new Error('MetadataUnavailable');
        return [value];
      },
      async load() {
        counts.loads++;
        if (changeDuringLoad) await writeFile(path, JSON.stringify({...profile, generation: generation + 1}));
        if (changeAliasesDuringLoad) await writeFile(path,
          JSON.stringify({...profile, queryAliases: changeAliasesDuringLoad.map(alias)}));
        return Object.freeze({connectorRegistration: 'namespace_fixture', connectorRevision: 'namespace_fixture/0.1',
          ...(environmentWire === undefined ? {} : {environmentWire}),
          open() { counts.source++; assert.fail('Checking must not acquire a Source'); },
          close() {}});
      },
    })},
  }]);
  const source = await loadInstalledSource(path, {root: directory, principalId: 'reader', moon, baseEnvironmentWire: canonicalText(wire),
    connectorTable, resolveSecret() { counts.credential++; assert.fail('Checking must not resolve credentials'); }});
  t.after(async () => {await source.close();});
  return {source, path, counts, connectorTable};
}

function publication(sources: readonly InventoryMember[], paths: readonly string[], {name = 'queries', aliases = sources.flatMap(source => source.queryAliases)} = {}) {
  return sourceAliasPublication(moon, environment, aliases, [], {
    namespace: {name, profilePaths: paths}, installedSources: sources});
}

test('complete empty namespace requires explicit closure and its own disclosure grant', async t => {
  const gate = await authorization(t);
  const original = binding();
  const empty = publication([], []);
  const observation = await observeSourceAliasNamespace(empty, gate, original);
  assert.equal(observation.state, 'complete');
  const facts = sourceAliasNamespaceObservationFacts(empty, observation, original);
  assert.ok(facts);
  assert.equal(facts.namespace, 'queries');
  assert.deepEqual(facts.aliases, []);
  assert.equal(facts.authority.principal, 'reader');
  assert.equal(facts.authority.configurationCid, gate.configurationCid);
  assert.equal(gate.resourceUsage().retainedDecisions, 0);
  // An empty positive publication is not an empty-namespace certificate.
  const open = sourceAliasPublication(moon, environment);
  assert.deepEqual(await observeSourceAliasNamespace(open, gate, original), {state: 'unresolved'});
  assert.equal(JSON.stringify(empty), JSON.stringify(open), 'Private completeness evidence must not be serialized');
});

test('namespace evidence uses every original unfiltered installed registration', async t => {
  const {source, path, counts} = await installed(t, {names: ['hidden']});
  assert.ok(installedSourcePublicationFacts(source));
  assert.equal(installedSourcePublicationFacts({...source}), undefined);
  const gate = await authorization(t), original = binding();
  const complete = publication([source], [path]);
  const observation = await observeSourceAliasNamespace(complete, gate, original);
  assert.equal(observation.state, 'complete');
  const facts = sourceAliasNamespaceObservationFacts(complete, observation, original);
  assert.ok(facts);
  assert.deepEqual(facts.aliases, [alias('hidden')]);
  // The caller's filtered aliases cannot replace the pre-authorization range.
  for (const incomplete of [publication([source], [path], {aliases: []}),
    publication([], [path]), publication([{...source}], [path]), publication([source], []),
    publication([source], [path, join(path, 'missing')])]) {
    const result = await observeSourceAliasNamespace(incomplete, gate, original);
    assert.deepEqual(result, {state: 'unresolved'}, '[check-mutation:namespace-completeness]');
    assert.equal(sourceAliasNamespaceObservationFacts(incomplete, result, original), undefined);
  }
  assert.deepEqual(counts, {loads: 1, source: 0, model: 0, effect: 0, credential: 0});
});

test('registration failure or revision change cannot issue a namespace certificate', async t => {
  const gate = await authorization(t), original = binding();
  for (const options of [{changeDuringLoad: true}, {identityFailure: true}]) {
    const {source, path} = await installed(t, options);
    assert.equal(installedSourcePublicationFacts(source), undefined);
    const selected = publication([source], [path]);
    assert.deepEqual(await observeSourceAliasNamespace(selected, gate, original), {state: 'unresolved'});
  }
});

test('exact Unicode alias changes during installation cannot close a namespace', async t => {
  const {source, path} = await installed(t,
    {names: ['`cafe\u0301`'], changeAliasesDuringLoad: ['`caf\u00e9`']});
  assert.equal(installedSourcePublicationFacts(source), undefined,
    '[check-mutation:namespace-exact-generation]');
  const gate = await authorization(t), original = binding();
  const selected = publication([source], [path]);
  assert.deepEqual(await observeSourceAliasNamespace(selected, gate, original), {state: 'unresolved'});
});

test('installed Source identity preserves exact query alias metadata', async t => {
  const {path, connectorTable} = await installed(t, {names: ['`cafe\u0301`']});
  const original = await installedSourceIdentity(path, {connectorTable});
  const profile = JSON.parse(await readFile(path, 'utf8')) as {queryAliases?: ReturnType<typeof alias>[]};
  await writeFile(path, JSON.stringify({...profile, queryAliases: [alias('`caf\u00e9`')]}));
  assert.notEqual(await installedSourceIdentity(path, {connectorTable}), original,
    '[check-mutation:namespace-exact-identity]');
});

test('installed Source generations match independent fixed preimages', async t => {
  // Independently hashed UTF-8 length-framed canonical metadata, followed by
  // the exact ordered alias row domain for a nonempty publication.
  const vectors = [
    [undefined, 'sha256:6e87cb5138d32798aace9e139de1dbe03acca54be20fd852f1c5fbfb1d18bfdd'],
    ['records', 'sha256:350499593d9325deb802c7df9a0194e0c11d84aef7d361fcd999fd49fa5bcbf1'],
    ['`caf\u00e9`', 'sha256:bf609554608439509cf60b8c1ad69bf4d8becbd784b37c86eed043a824090dc6'],
    ['`cafe\u0301`', 'sha256:f21c531d230b22f67bb6029a46d7eaf5028482ef99c7d40f787e94507de5952a'],
  ] as const;
  for (const [name, expected] of vectors) {
    const {path, connectorTable} = await installed(t, {names: name === undefined ? [] : [name]});
    assert.equal(await installedSourceIdentity(path, {connectorTable}), expected);
    const profile = JSON.parse(await readFile(path, 'utf8')) as {queryAliases?: ReturnType<typeof alias>[]};
    if (name === undefined) delete profile.queryAliases;
    else {
      const entry = alias(name);
      profile.queryAliases = [{schemaContractCid: entry.schemaContractCid,
        sourceViewContractCid: entry.sourceViewContractCid, sourceRef: entry.sourceRef, name: entry.name}];
    }
    await writeFile(path, JSON.stringify(profile, null, 2));
    assert.equal(await installedSourceIdentity(path, {connectorTable}), expected,
      'Object property order, whitespace and an omitted empty publication preserve the generation');
  }
});

test('ordinary read and check grants do not disclose namespace absence', async t => {
  const selected = publication([], []), original = binding();
  for (const options of [{operation: 'read'}, {operation: 'check'}, {outcome: 'deny'},
    {name: 'other'}, {principal: 'another'}]) {
    const gate = await authorization(t, options);
    const observation = await observeSourceAliasNamespace(selected, gate, original);
    assert.deepEqual(observation, {state: 'unresolved'}, '[check-mutation:namespace-disclosure]');
    assert.equal(sourceAliasNamespaceObservationFacts(selected, observation, original), undefined);
    assert.equal(gate.resourceUsage().retainedDecisions, 0);
  }
  const fabricated = {withContext: () => ({configurationCid: `sha256:${'a'.repeat(64)}`,
    authorize: () => ({action: 'dispatch'}), close() {}})};
  assert.deepEqual(await Reflect.apply(observeSourceAliasNamespace, undefined, [selected, fabricated, original]), {state: 'unresolved'});
});

test('observation custody rejects copies and a different input or namespace', async t => {
  const gate = await authorization(t), original = binding(), selected = publication([], []);
  const observation = await observeSourceAliasNamespace(selected, gate, original);
  assert.ok(sourceAliasNamespaceObservationFacts(selected, observation, original));
  for (const [owner, result, input] of [[{...selected}, observation, original],
    [selected, {...observation}, original], [selected, observation, {...original}],
    [selected, observation, binding('2')], [publication([], [], {name: 'other'}), observation, original],
    [publication([], []), observation, original]] as const) {
    assert.equal(sourceAliasNamespaceObservationFacts(owner, result, input), undefined,
      '[check-mutation:namespace-custody]');
  }
});

test('each observation rechecks disclosure and releases its authorization scope', async t => {
  let permit = true, calls = 0;
  const gate = await authorization(t, {outcome: 'delegate', decide(view) {
    calls++;
    return {decision: permit ? 'permit' : 'reject', subject: view.subject, authority: 'reviewer', claims: []};
  }});
  const selected = publication([], []), original = binding();
  const first = await observeSourceAliasNamespace(selected, gate, original);
  assert.equal(first.state, 'complete');
  permit = false;
  const next = binding();
  const denied = await observeSourceAliasNamespace(selected, gate, next);
  assert.deepEqual(denied, {state: 'unresolved'});
  assert.equal(sourceAliasNamespaceObservationFacts(selected, first, next), undefined);
  assert.equal(calls, 2, 'A later check must not reuse a prior disclosure decision');
  assert.equal(gate.resourceUsage().retainedDecisions, 0);
});

test('namespace revision includes exact alias spelling and admitted configuration', async t => {
  const gate = await authorization(t);
  const revisions = [];
  for (const options of [{names: ['`caf\u00e9`']}, {names: ['`cafe\u0301`']},
    {names: ['`caf\u00e9`'], generation: 2}]) {
    const {source, path} = await installed(t, options);
    const selected = publication([source], [path]), original = binding();
    const observation = await observeSourceAliasNamespace(selected, gate, original);
    const facts = sourceAliasNamespaceObservationFacts(selected, observation, original);
    assert.ok(facts);
    assert.deepEqual(facts.aliases, source.queryAliases);
    revisions.push(facts.revision);
  }
  assert.equal(new Set(revisions).size, 3);
});

test('namespace declarations remain bounded and cannot accept a completeness boolean', () => {
  for (const namespace of [{name: 'queries', profilePaths: [], complete: true},
    {name: 'queries', profilePaths: Array(129).fill('/source')},
    {name: 'queries', profilePaths: ['/source', '/source']},
    {name: 'queries', profilePaths: ['relative']},
    {name: '\ud800', profilePaths: []},
    {name: 'x'.repeat(257), profilePaths: []}]) {
    assert.throws(() => sourceAliasPublication(moon, environment, [], [], {namespace}),
      {message: 'InvalidSourceNamespaceDeclaration'});
  }
});

test('namespace inspection cannot create a deferred approval or execute a Source', async t => {
  let described = 0, persisted = 0;
  const gate = await authorization(t, {outcome: 'delegate',
    decide: view => ({decision: 'defer', subject: view.subject}),
    deferral: {describe() { described++; throw new Error('UnexpectedApproval'); },
      journal: {persistCheckpoint() { persisted++; throw new Error('UnexpectedCheckpoint'); },
        submitResolution() { assert.fail('No approval is submitted by checking'); }},
      authorities: [{reviewerId: 'reviewer'}], binding: {}},
  });
  const selected = publication([], []), original = binding();
  assert.deepEqual(await observeSourceAliasNamespace(selected, gate, original), {state: 'unresolved'});
  assert.equal(described, 0, '[check-mutation:namespace-no-approval] Namespace inspection must not prepare a review');
  assert.equal(persisted, 0, 'Namespace inspection must not persist a Checkpoint');
  assert.equal(gate.resourceUsage().retainedDecisions, 0);
});

test('namespace observations require immutable original document revision bindings', async t => {
  const gate = await authorization(t), selected = publication([], []), original = binding();
  const invalid = [Object.freeze({principalId: 'reader', contextCid: original.contextCid}),
    Object.freeze({...original, inputs: [...original.inputs]}),
    Object.freeze({...original, inputs: Object.freeze([{...original.inputs[0]}])}),
    Object.freeze({...original, inputs: Object.freeze([null])}),
    Object.freeze({...original, inputs: Object.freeze([Object.freeze({...original.inputs[0], revision: 'old'})])}),
    Object.freeze({...original, inputs: Object.freeze([...original.inputs, ...original.inputs])})];
  const evaluations = gate.counters().evaluations;
  for (const input of invalid) {
    assert.deepEqual(await Reflect.apply(observeSourceAliasNamespace, undefined, [selected, gate, input]), {state: 'unresolved'});
  }
  assert.equal(gate.counters().evaluations, evaluations);
});

// Independently computed with Python hashlib over the declared compact JSON
// preimages and the committed environment fixture CID, never product output.
const emptyNamespaceRevisions = [
  ['queries', 'sha256:75e9df802e0372c10d61683a27e2d5d3c3bf50c12ab5b2b99971fd1d3768a6f8'],
  ['other', 'sha256:5857947c10a2ce81b4ff2369c1f28ea513a4e6802395794fc7525b6486d53720'],
  ['queries:v2', 'sha256:ee7eb08edad281acaaf1daa901e2d74d876fbef24071375ce11125e22d3b1b6b'],
  ['queries/nested', 'sha256:7a3064bd6581726390875d16bf4068e41715626a6c6e6b48258d1f99e63e490d'],
];
test('empty namespace revisions match independent fixed preimages', async t => {
  assert.equal(wire.evidence_bundle_cid,
    'sha256:568fd3a3c1f9fcca36ebe0e5471efa2dc09c6d07ef75f7d54833f82426aa1447');
  for (const [name, expected] of emptyNamespaceRevisions) {
    const gate = await authorization(t, {name}), selected = publication([], [], {name}), original = binding();
    const observation = await observeSourceAliasNamespace(selected, gate, original);
    assert.equal(sourceAliasNamespaceObservationFacts(selected, observation, original)?.revision, expected);
  }
});


const programBinding = (digit = '1', principalId = 'reader') => Object.freeze({principalId,
  contextCid: `sha256:${digit.repeat(64)}`,
  inputs: Object.freeze([Object.freeze({document_id: 'program', kind: 'structured' as const,
    revision: `rev:${digit.repeat(64)}`, byte_length: 3})])});
const emptyWire = JSON.parse(await readFile(new URL('../../spec/local-check-environment.json', import.meta.url), 'utf8')) as Pick<EnvironmentFixture, 'evidence_bundle_cid'>;
const emptyEnvironment = moon.clientProgramCheckEnvironment(canonicalText(emptyWire),
  emptyWire.evidence_bundle_cid, false, false, true, true, false, false, false);
function selectorPublication(selected: unknown, sources: readonly InventoryMember[], paths: readonly string[], name = 'registrations') {
  return sourceAliasPublication(moon, selected, [], [], {
    selectorNamespace: {name, profilePaths: paths}, installedSources: sources});
}

test('selector registration completeness uses the entire admitted unfiltered Catalog', async t => {
  const gate = await authorization(t, {name: 'registrations'}), original = programBinding();
  const {source, path, counts} = await installed(t, {names: ['hidden'], environmentWire: canonicalText(wire)});
  const selected = selectorPublication(environment, [source], [path]);
  const observation = await observeSourceSelectorNamespace(selected, gate, original);
  assert.equal(observation.state, 'complete');
  const facts = sourceSelectorNamespaceObservationFacts(selected, observation, original);
  assert.ok(facts);
  assert.equal(facts.namespace, 'registrations');
  assert.ok(facts.range);
  assert.equal(sourceAliasNamespaceObservationFacts(selected, observation, original), undefined);
  // No positive alias is published, but the private registered selector remains
  // in the complete Catalog. Alias omission does not prove selector absence.
  assert.deepEqual(selected.aliases, []);
  assert.equal(JSON.stringify(selected).includes('registrations'), false);
  for (const incomplete of [selectorPublication(environment, [], []),
    selectorPublication(emptyEnvironment, [source], [path]),
    selectorPublication(environment, [], [path]),
    selectorPublication(environment, [{...source}], [path])]) {
    assert.deepEqual(await observeSourceSelectorNamespace(incomplete, gate, original), {state: 'unresolved'},
      '[check-mutation:selector-catalog-completeness]');
  }
  assert.deepEqual(counts, {loads: 1, source: 0, model: 0, effect: 0, credential: 0});
});

test('complete empty selector registration namespace is distinct from positive publication', async t => {
  const gate = await authorization(t, {name: 'registrations'}), original = programBinding();
  const selected = selectorPublication(emptyEnvironment, [], []);
  const observation = await observeSourceSelectorNamespace(selected, gate, original);
  assert.equal(observation.state, 'complete');
  assert.ok(sourceSelectorNamespaceObservationFacts(selected, observation, original));
  const open = sourceAliasPublication(moon, emptyEnvironment);
  assert.deepEqual(await observeSourceSelectorNamespace(open, gate, original), {state: 'unresolved'});
  assert.equal(JSON.stringify(selected), JSON.stringify(open));
  const prior = gate.counters().evaluations;
  assert.deepEqual(await observeSourceSelectorNamespace(selected, gate, binding()), {state: 'unresolved'});
  assert.equal(gate.counters().evaluations, prior, 'Text inputs cannot borrow selector registration disclosure');
});

test('missing unstable or malformed selector registration evidence cannot close a namespace', async t => {
  const gate = await authorization(t, {name: 'registrations'}), original = programBinding();
  for (const options of [{}, {environmentWire: '{'},
    {environmentWire: canonicalText(wire), changeDuringLoad: true},
    {environmentWire: canonicalText(wire), identityFailure: true}]) {
    const {source, path, counts} = await installed(t, options);
    const selected = selectorPublication(environment, [source], [path]);
    assert.deepEqual(await observeSourceSelectorNamespace(selected, gate, original), {state: 'unresolved'});
    assert.equal(counts.source, 0);
    assert.equal(counts.credential, 0);
  }
  assert.equal(moon.clientProgramCheckSourceSelectorRange(emptyEnvironment,
    Array(129).fill(emptyEnvironment)), undefined);
});

test('selector registration observations reject foreign domains copies revisions and inputs', async t => {
  const gate = await authorization(t, {name: 'registrations'}), original = programBinding();
  const selected = selectorPublication(emptyEnvironment, [], []);
  const observation = await observeSourceSelectorNamespace(selected, gate, original);
  assert.ok(sourceSelectorNamespaceObservationFacts(selected, observation, original));
  for (const [owner, result, input] of [[{...selected}, observation, original],
    [selected, {...observation}, original], [selected, observation, {...original}],
    [selected, observation, programBinding('2')],
    [selectorPublication(emptyEnvironment, [], [], 'other'), observation, original],
    [selectorPublication(environment, [], []), observation, original]] as const) {
    assert.equal(sourceSelectorNamespaceObservationFacts(owner, result, input), undefined,
      '[check-mutation:selector-observation-custody]');
  }
  const aliasGate = await authorization(t), aliasInput = binding();
  const aliasOwner = publication([], []);
  const aliasObservation = await observeSourceAliasNamespace(aliasOwner, aliasGate, aliasInput);
  assert.equal(sourceSelectorNamespaceObservationFacts(aliasOwner, aliasObservation, aliasInput), undefined);
});

test('selector registration disclosure requires a current namespace grant and does not defer', async t => {
  const selected = selectorPublication(emptyEnvironment, [], []), original = programBinding();
  for (const options of [{operation: 'read'}, {operation: 'check'}, {outcome: 'deny'},
    {name: 'other'}, {principal: 'another'}]) {
    const gate = await authorization(t, {...options, name: options.name ?? 'registrations'});
    assert.deepEqual(await observeSourceSelectorNamespace(selected, gate, original), {state: 'unresolved'},
      '[check-mutation:selector-disclosure]');
    assert.equal(gate.resourceUsage().retainedDecisions, 0);
  }
  let permit = true, calls = 0, described = 0, persisted = 0;
  const gate = await authorization(t, {name: 'registrations', outcome: 'delegate',
    decide(view) { calls++; return permit ?
      {decision: 'permit', subject: view.subject, authority: 'reviewer', claims: []} :
      {decision: 'defer', subject: view.subject}; },
    deferral: {describe() { described++; throw new Error('UnexpectedApproval'); },
      journal: {persistCheckpoint() { persisted++; throw new Error('UnexpectedCheckpoint'); },
        submitResolution() { assert.fail('Checking must not submit approval'); }},
      authorities: [{reviewerId: 'reviewer'}], binding: {}},
  });
  const first = await observeSourceSelectorNamespace(selected, gate, original);
  assert.equal(first.state, 'complete');
  permit = false;
  const next = programBinding();
  assert.deepEqual(await observeSourceSelectorNamespace(selected, gate, next), {state: 'unresolved'});
  assert.equal(sourceSelectorNamespaceObservationFacts(selected, first, next), undefined);
  assert.equal(calls, 2);
  assert.equal(described, 0);
  assert.equal(persisted, 0);
  assert.equal(gate.resourceUsage().retainedDecisions, 0);
});
