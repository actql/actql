import test, {describe} from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { createHash, type BinaryLike } from 'node:crypto';
import { checkVocabulary } from './generate-aql-text-vocabulary.mjs';
import {machineCid} from './actql-spec-family.mjs';
import {canonicalText, verifyIdentity} from './check-canonical-json.mjs';

type ProfileFeature = {
  feature_id: string;
  adoption: string;
  implementation_status: string;
  surface_forms: string[];
  preconditions: string[];
  delivery_unit: string;
  acceptance_case_ids: string[];
  additional_fixture_requirements: string[];
  execution_evidence_ids: string[];
  canonical_lowering: unknown;
};
type Profile = {
  retired_public_profiles: string[];
  frontend_profiles: string[];
  program_semantics: string;
  status: string;
  features: ProfileFeature[];
  structured_total_coverage: {operation: string; surface: string[]; runtime_support: string}[];
  implementation_evidence: Record<string, string>;
};
type BaselineFixture = {path: string; sha256: string; execution_status?: string};
type FrontendBaseline = {
  frontend_runtime_cases_executed: number;
  base_sha: string;
  toolchain: unknown;
  fixtures: BaselineFixture[];
  existing_identity_oracles: BaselineFixture[];
  adopted_source: {files: {name: string; sha256: string}[]};
};
type AcceptanceIndex = {
  case_count: number;
  cases: {id: string; required: boolean; status: string; evidence: unknown[];
    expectation: string; imported_requirement_sha256: string; delivery_unit: string;
    superseded_imported_expectation: string; feature_ids: string[]}[];
};
type GrammarManifest = {
  version: string;
  operations: string[];
  grammar_manifest_cid: string;
  structural_text_grammar_sha256: string;
  structural_text_rules_sha256: string;
  query_text_grammar_sha256: string;
  query_text_rules_sha256: string;
  expression_text_grammar_sha256: string;
  expression_text_rules_sha256: string;
  expression_contract_cid: string;
  source_grammar_cid: string;
};
type ProgramProtocol = {
  artifact_schemas: {executable_plan: {properties: {
    execution_material: {properties: {program: unknown}}
  }}};
};
type ParameterIdentities = {
  version: string;
  cases: {id: string; expected_canonical_json: string; expected_cid: string}[];
};
type CompilerField = {nullable: boolean; type: string; fields?: Record<string, CompilerField>};
type CompilerRecord = {fields: Record<string, CompilerField>};
type CompilerFixture = {
  sql?: string;
  environment: CompilerEnvironment;
  declarations: Record<string, {carrier: string; primary_key: string[]; schema: Record<string, CompilerField>}>;
  expected_environment_cid: string;
  expected_input_fields: string[];
  expected_visible_keep: string[];
  expected_input_key: string[];
  expected_public_results?: string[];
};
type ConnectorIdentity = {connector: string; connector_id: string; connector_version: string};
type CompilerEnvironment = {
  evidence_bundle_cid: string;
  connector_manifest: {connectors: ConnectorIdentity[]};
  connector_catalogs: (Pick<ConnectorIdentity, 'connector_id' | 'connector_version'> & {catalog_cid: string})[];
  mapping_contracts: {mapping_contract_cid: string; target_schema: CompilerRecord;
    target_schema_identity: string; connector_manifest_cid: string}[];
  model_task_contracts: {contract_cid: string; input_contract: CompilerRecord;
    input_schema_cid: string; output_contract: CompilerRecord; output_schema_cid: string}[];
};

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url));
const json = <T,>(path: string): T => JSON.parse(read(path).toString('utf8'));
const profile = json<Profile>('spec/frontend/frontend-profile-r1.json');
const baseline = json<FrontendBaseline>('spec/frontend/baseline.json');
const index = json<AcceptanceIndex>('spec/frontend/acceptance-index.json');
const hash = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');

test('public source closure has no legacy parser or formatter dependency', () => {
  assert.equal(existsSync('src/aql_text/moon.pkg'), false);
  const pending = ['source_frontend', 'connectors_builtin_node'];
  const visited = new Set();
  while (pending.length) {
    const name = pending.pop()!;
    if (visited.has(name)) continue;
    visited.add(name);
    assert.notEqual(name, 'internal_structural_fixture');
    const manifest = read(`src/${name}/moon.pkg`).toString();
    for (const section of manifest.matchAll(/import\s*\{([\s\S]*?)\}(\s*for\s*"test")?/gu)) {
      if (section[2]) continue;
      for (const entry of section[1]!.matchAll(/"actql\/actql\/([^"]+)"/gu)) {
        pending.push(entry[1]!);
      }
    }
  }
  assert.ok(visited.has('query_syntax'));
  assert.ok(visited.has('query_program'));
  assert.ok(visited.has('stage_syntax'));
});

test('retired text is distinct from retained machine input and migration completion', () => {
  assert.deepEqual(profile.retired_public_profiles, ['actql-text/0.1']);
  assert.ok(!profile.frontend_profiles.includes('actql-text/0.1'));
  const grammar = read('spec/grammar/actql-text-0.1.ebnf').toString();
  assert.match(grammar, /no accepted public structural text document/u);
  assert.doesNotMatch(grammar, /^\s*(program|stage|step|native_op)\s*=/mu);
  const effect = profile.features.find(f => f.feature_id === 'effect.declaration')!;
  assert.equal(effect.adoption, 'supported');
  assert.equal(effect.implementation_status, 'partial');
  assert.ok(effect.surface_forms.includes('|> EFFECT [name] UPDATE TARGET string MAPPING identifier [FROM RESULT name] ID field SET (assignments)'));
  assert.ok(effect.surface_forms.includes('|> EFFECT [name] UPDATE qualified.path [MAPPING identifier] [FROM RESULT name] ID field SET (assignments)'));
  assert.ok(profile.features.find(f => f.feature_id === 'query.pipe')!
    .surface_forms.includes('|> ASSERT UNIQUE BY (fields)'));
  assert.ok(effect.surface_forms.includes('|> EFFECT name ...'));
  assert.ok(!profile.features.find(f => f.feature_id === 'effect.hidden')!
    .surface_forms.includes('|> EFFECT'));
  assert.match(read('docs/design/frontend-language-migration.md').toString(),
    /Keeping machine Programs[\s\S]*not completion/u);
});

test('machine Program vocabulary matches the current closed inventory', () => {
  checkVocabulary();
  const manifest = json<GrammarManifest>('spec/manifests/actql-grammar-0.1.json');
  const operations = profile.structured_total_coverage.map(x => x.operation);
  assert.equal(new Set(operations).size, 72);
  // The adopted frontend matrix is a frozen baseline, not a claim that the
  // separately selected keyed machine constructor has a frontend spelling.
  assert.deepEqual([...operations].sort(), [...manifest.operations].sort());
  assert.equal(manifest.version, 'actql-grammar-manifest/0.1');
  assert.deepEqual(Object.keys(manifest).sort(), [
    'version', 'source_grammar_cid', 'operations', 'expression_contract_cid',
    'expression_text_grammar_sha256', 'expression_text_rules_sha256',
    'structural_text_grammar_sha256', 'structural_text_rules_sha256',
    'query_text_grammar_sha256', 'query_text_rules_sha256', 'grammar_manifest_cid',
  ].sort());
  const {grammar_manifest_cid: manifestCid, ...manifestBody} = manifest;
  assert.equal(machineCid(manifestBody), manifestCid);
  const {structural_text_grammar_sha256: grammar,
    structural_text_rules_sha256: rules,
    query_text_grammar_sha256: queryGrammar,
    query_text_rules_sha256: queryRules,
    expression_text_grammar_sha256: expressionGrammar,
    expression_text_rules_sha256: expressionRules} = manifest;
  const expressions = json<{grammar: string; grammar_sha256: string}>('spec/contracts/actql-expressions.json');
  assert.equal(manifest.expression_contract_cid, machineCid(expressions));
  assert.equal(expressionGrammar, hash(read(expressions.grammar)));
  assert.equal(expressionGrammar, expressions.grammar_sha256);
  const currentProgram = json<ProgramProtocol>('spec/contracts/actql-protocol-schemas.json')
    .artifact_schemas.executable_plan.properties.execution_material.properties.program;
  assert.equal(machineCid(currentProgram), manifest.source_grammar_cid);
  assert.equal(expressionRules, hash(read('docs/spec/language.md').toString()
    .split('<a id="expression-text"></a>')[1]!.split('<a id="predicates"></a>')[0]
    .replace(/^/, '<a id="expression-text"></a>')));
  assert.equal(grammar, hash(read('spec/grammar/actql-text-0.1.ebnf')));
  assert.equal(rules, hash(read('docs/spec/structural-text.md')));
  assert.equal(queryGrammar, hash(read('spec/grammar/actql-query-0.1.ebnf')));
  assert.equal(queryRules, hash(read('docs/spec/query-text.md')));
  for (const op of profile.structured_total_coverage) {
    assert.deepEqual(op.surface, ['Program JSON', 'Program YAML']);
    assert.equal(op.runtime_support,
      'determined_by_existing_contract_checker_and_host');
  }
});

test('adoption decisions retain conditions and explicit case or fixture gaps', () => {
  assert.equal(profile.program_semantics, 'actql/0.1');
  assert.equal(profile.status, 'adopted_design_not_runtime_evidence');
  assert.equal(new Set(profile.features.map(f => f.feature_id)).size, 36);
  const ids = new Set(index.cases.map(c => c.id));
  for (const feature of profile.features) {
    assert.ok(['supported', 'restricted', 'rejected'].includes(feature.adoption));
    assert.ok(feature.preconditions.length > 0, feature.feature_id);
    assert.match(feature.delivery_unit, /^PR-[1-8]$/u);
    assert.ok(feature.acceptance_case_ids.length > 0 ||
      feature.additional_fixture_requirements.length > 0, feature.feature_id);
    for (const id of feature.acceptance_case_ids) assert.ok(ids.has(id), id);
    const retired = ['text.envelope', 'text.total'].includes(feature.feature_id);
    assert.equal(feature.implementation_status, retired ? 'retired' :
      (['acquisition.infer', 'vector.scalar', 'vector.nearest', 'effect.hidden', 'effect.declaration', 'query.set', 'query.pipe', 'query.cte', 'graph.labels'].includes(feature.feature_id) ? 'partial' : 'not_implemented'));
    assert.deepEqual(feature.execution_evidence_ids,
      []);
    for (const evidence of feature.execution_evidence_ids) {
      assert.ok(read(profile.implementation_evidence[evidence]!).length > 0);
    }
    if (feature.adoption === 'rejected') assert.equal(feature.canonical_lowering, null);
  }
  for (const item of index.cases) {
    assert.deepEqual(item.feature_ids, profile.features
      .filter(f => f.acceptance_case_ids.includes(item.id)).map(f => f.feature_id));
  }
});

test('frozen imported requirements retain their baseline, not document-check passes', () => {
  assert.equal(index.case_count, 140);
  assert.equal(index.cases.length, 140);
  assert.equal(new Set(index.cases.map(c => c.id)).size, 140);
  for (const [prefix, count] of Object.entries({
    STR: 10, LEX: 12, SQL: 34, GRF: 25, VEC: 10, EVT: 20, FX: 13, SYS: 16,
  })) {
    for (let i = 1; i <= count; i++) {
      const id = `${prefix}-${String(i).padStart(2, '0')}`;
      const item = index.cases.find(c => c.id === id);
      assert.ok(item, id);
      assert.equal(item.required, true);
      assert.equal(item.status, 'not_run');
      assert.deepEqual(item.evidence, []);
      assert.ok(item.expectation.length > 20, id);
      assert.match(item.imported_requirement_sha256, /^[a-f0-9]{64}$/u);
      assert.match(item.delivery_unit, /^PR-[1-8]$/u);
    }
  }
  assert.equal(baseline.frontend_runtime_cases_executed, 0);
});

test('INFER and NEAREST source lowering do not claim executed KEEP outcomes', () => {
  const infer = profile.features.find(f => f.feature_id === 'acquisition.infer')!;
  const nearest = profile.features.find(f => f.feature_id === 'vector.nearest')!;
  for (const feature of [infer, nearest]) {
    assert.equal(feature.implementation_status,
      'partial');
    assert.deepEqual(feature.execution_evidence_ids, []);
    assert.ok(feature.surface_forms.some(form => form.includes('KEEP')));
    assert.ok(feature.preconditions.some(rule => rule.includes('new output scope')));
  }
  assert.ok(nearest.preconditions.includes(
    'pipe input supplies queries; named candidate source supplies corpus'));
  const fx03 = index.cases.find(c => c.id === 'FX-03')!;
  assert.equal(fx03.imported_requirement_sha256,
    '79cd901d3319e2cb4512884d19dd4d9d016cf4f5469ac3393ddd0318f67e0ed2');
  assert.match(fx03.superseded_imported_expectation, /^Reject non-success/u);
  assert.match(fx03.expectation, /typed NULL/u);
  assert.match(fx03.expectation, /reject unknown fields/u);
});

test('independent fixtures and historical CID oracles retain their baseline bytes', () => {
  assert.equal(baseline.base_sha, '07edcbb60f9e2eb994b7233dc24c93231f1a84e7');
  // Canonical digest of toolchain.json at the recorded baseline commit.
  verifyIdentity(baseline.toolchain,
    'sha256:74d5d5cb74415fabdc7d8004a54162f8218360aa9e9c0d0af75d7925d20d528b');
  for (const fixture of [...baseline.fixtures, ...baseline.existing_identity_oracles]) {
    // PR-0 remains byte-for-byte available. Active identities follow the
    // adopted String-value, common membership and typed JSON laws, not Frontend output.
    const historical = ({
      'portability/corpus/parameter-identities.json': 'parameter-identities-pr0.json',
      'portability/corpus/stage-definition.json': 'stage-definition-pr0.json',
      'portability/corpus/local-unit-stage-body.json': 'local-unit-stage-body-pr0.json',
    } as Record<string, string | undefined>)[fixture.path];
    const path = historical ? `spec/frontend/historical/${historical}` : fixture.path;
    assert.equal(hash(read(path)), fixture.sha256, fixture.path);
  }
  for (const fixture of baseline.fixtures) {
    const imported = baseline.adopted_source.files.find(
      file => file.name === fixture.path.replace('spec/frontend/fixtures/', 'examples/'))!;
    assert.equal(fixture.sha256, imported.sha256);
    assert.equal(fixture.execution_status, 'not_run');
  }
});

test('exact String parameter vectors preserve every unrelated historical expectation', () => {
  const old = json<ParameterIdentities>('spec/frontend/historical/parameter-identities-pr0.json');
  const current = json<ParameterIdentities>('portability/corpus/parameter-identities.json');
  assert.equal(current.version, old.version);
  const revised = new Set(['ordinary-values', 'utf16-field-order']);
  for (const [i, original] of old.cases.entries()) {
    const actual = current.cases[i]!;
    if (!revised.has(original.id)) {
      assert.deepEqual(actual, original, original.id);
      continue;
    }
    const {expected_canonical_json: oldBytes, expected_cid: _oldCid, ...input} = original;
    const {expected_canonical_json: bytes, expected_cid: cid, ...actualInput} = actual;
    assert.deepEqual(actualInput, input);
    // Independently selected CRLF values were formerly converted to LF.
    assert.equal(bytes, oldBytes.replaceAll('\\n', '\\r\\n'));
    assert.equal(cid, 'sha256:' + hash(Buffer.from(bytes, 'utf8')));
  }
  const strings = [
    ['CR', '\r'], ['LF', '\n'], ['CRLF', '\r\n'],
    ['composed', '\u00e9'], ['decomposed', 'e\u0301'], ['backslash-n', '\\n'],
  ];
  assert.equal(current.cases.length, old.cases.length + strings.length);
  for (const [i, [name, value]] of strings.entries()) {
    const bytes = JSON.stringify({values: {s: value}, version: 'actql-parameter-values/0.1'});
    assert.deepEqual(current.cases[old.cases.length + i], {
      id: `preserved-string-${name}`, declarations: {s: {type: 'string'}},
      supplied: {s: value}, expected_canonical_json: bytes,
      expected_cid: 'sha256:' + hash(Buffer.from(bytes, 'utf8')),
    });
  }
});

// Machine controls omit absent declarations: the Program grammar rejects an
// explicitly empty params map before membership typing or execution can run.
import {groupedInSuccesses, groupedInRefusals} from './fixtures/grouped-in-source-input.mjs';
test('grouped signed zero keeps its original rows and canonical membership result', () => {
  const item = groupedInSuccesses.find(value => value.name === 'grouped-in-negative-zero')!;
  assert.equal(item.text, 'SELECT id FROM records WHERE id IN (-(0))');
  assert.deepEqual(item.sourceRows, [{id: 3, amount: 30}, {id: 1, amount: null},
    {id: -2, amount: -2}, {id: 3, amount: 30}, {id: 2, amount: 20}]);
  assert.deepEqual(item.expected, []);
  assert.deepEqual(item.columns, [{name: 'id', contract: {type: 'number', nullable: false}}]);
  assert.equal(item.sourceReadSessionCount, 1);
  assert(!groupedInRefusals.some(value => value.name === item.name));
  for (const name of ['dynamic-column', 'dynamic-expression', 'wrong-type'])
    assert(groupedInRefusals.some(value => value.name === 'grouped-in-' + name));
});
test('membership machine controls never emit empty parameter declarations', () => {
  const driver = read('scripts/test-packed-public-query.mts');
  const narrowSelection = driver.slice(driver.indexOf('const narrowPublicQuery'),
    driver.indexOf('try {', driver.indexOf('const narrowPublicQuery')));
  assert.ok(narrowSelection.includes("'--grouped-in-only'"));
  const completedSelection = driver.slice(
    driver.indexOf('if (plannerSelectionOnly || twoSourceExampleOnly'),
    driver.indexOf('// The first Host process has exited'));
  assert.ok(completedSelection.includes("'--grouped-in-only'"));
  const controls = groupedInSuccesses.filter(item => item.format === 'json');
  assert.ok(controls.length >= 6);
  for (const item of controls) {
    const program: {params?: Record<string, unknown>; stages: {steps: {derive?: Record<string, unknown>}[]}[]} = JSON.parse(item.text);
    if (Object.hasOwn(program, 'params'))
      assert.ok(Object.keys(program.params!).length > 0, item.name);
    for (const step of program.stages.flatMap(stage => stage.steps))
      if (Object.hasOwn(step, 'derive')) {
        assert.equal(Array.isArray(step.derive), false, item.name);
        assert.deepEqual(Object.keys(step.derive!).sort(), ['excluded', 'included']);
      }
  }
  assert.ok(controls.some(item => !Object.hasOwn(JSON.parse(item.text), 'params')));
  assert.ok(controls.some(item => Object.hasOwn(JSON.parse(item.text), 'params')));
});


test('WITH cutover grammar and current guidance have one producer surface', () => {
  const grammar = read('spec/grammar/actql-query-0.1.ebnf').toString();
  assert.match(grammar, /with_binding\s*=\s*identifier, "AS", "\(", producer_body/u);
  assert.match(grammar, /graph_constructor\s*=\s*"GRAPH", "\("/u);
  assert.doesNotMatch(grammar, /data_declaration|data_graph_match|graph_labels|json_text/u);
  assert.doesNotMatch(grammar, /"DATA"|"PROPERTY", "GRAPH"|"LABELS"/u);
  const api = read('src/query_syntax/pkg.generated.mbti').toString();
  assert.doesNotMatch(api, /annotation_compatible|label_field|data_count|data_declaration/u);
  const labels = profile.features.find(f => f.feature_id === 'graph.labels')!;
  assert.equal(labels.canonical_lowering, 'common Graph-owned label membership');
  assert.ok(!labels.surface_forms.some(form => form.includes('LABELS')));
  const bindings = profile.features.find(f => f.feature_id === 'query.cte')!;
  assert.equal(bindings.implementation_status, 'partial');
  assert.deepEqual(bindings.execution_evidence_ids, []);
  for (const operation of ['to_vectors', 'normalize_vectors', 'score_vectors', 'pool_vectors',
    'vectors', 'to_events', 'row_window', 'window_events', 'watermark_events', 'session', 'events', 'lag']) {
    assert.ok(bindings.surface_forms.some(form => form.startsWith(`|> ${operation}(`)));
    assert.ok(grammar.includes(`"${operation}"`));
  }
  assert.match(api, /FieldReference\(Array\[NamePart\]\)/u);
  for (const path of ['docs/spec/query-text.md',
    'docs/design/frontend-standard-profiles.md', 'docs/design/frontend-sga-surface.md']) {
    const source = read(path).toString();
    assert.doesNotMatch(source, /^DATA\s+[^\n]*=/mu, path);
    assert.doesNotMatch(source, /`DATA g = PROPERTY GRAPH/u, path);
  }
});

// The existing test:docs entry executes the exact README and independent preimage fences.
describe('retained churn-risk compiler inputs', () => {
  const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), 'utf8');
  const fixture: CompilerFixture = JSON.parse(read('scripts/fixtures/readme-hero/compiler-inputs.json'));
  const moon = read('src/query_program/readme_hero_test.mbt');
  const hash = (value: unknown) => `sha256:${createHash('sha256').update(canonicalText(value)).digest('hex')}`;
  const without = (value: object, field: string) => Object.fromEntries(Object.entries(value).filter(([key]) => key !== field));
  const literals: unknown[] = moon.split('\n').filter(line => /^\s*#\|\{/.test(line)).map(line => JSON.parse(line.split('#|')[1]!));

  test('the retained compiler control matches its exact authored SQL, including defaults', () => {
    const authored = read('scripts/fixtures/readme-hero/churn-risk.sql').trimEnd();
    const body = moon.split('fn readme_hero_text() -> String {')[1]!.split('\n}\n')[0];
    const compiled = body.split('\n').filter(line => /^\s*#\|/.test(line)).map(line => line.split('#|')[1]).join('\n');
    assert.equal(compiled, authored);
  });

  test('independent complete environment and member preimages match the compiler literals', () => {
    const environment = fixture.environment;
    assert.deepEqual(literals[0], environment);
    verifyIdentity(without(environment, 'evidence_bundle_cid'), fixture.expected_environment_cid);
    assert.equal(environment.evidence_bundle_cid, fixture.expected_environment_cid);
    const entries = environment.connector_manifest.connectors;
    assert.deepEqual(entries.map(hash), entries.map(hash).toSorted());
    for (const entry of entries) {
      assert.equal(environment.connector_catalogs.filter(catalog => catalog.connector_id === entry.connector_id && catalog.connector_version === entry.connector_version).length, 1);
    }
    const catalogs = environment.connector_catalogs;
    assert.deepEqual(catalogs.map(hash), catalogs.map(hash).toSorted());
    for (const catalog of catalogs) verifyIdentity(without(catalog, 'catalog_cid'), catalog.catalog_cid);
    for (const mapping of environment.mapping_contracts) {
      verifyIdentity(without(mapping, 'mapping_contract_cid'), mapping.mapping_contract_cid);
      verifyIdentity(mapping.target_schema, mapping.target_schema_identity);
      assert.equal(mapping.connector_manifest_cid, hash(entries.find(entry => entry.connector === 'salesforce')));
      assert.notEqual(mapping.connector_manifest_cid, hash(environment.connector_manifest));
    }
    for (const task of environment.model_task_contracts) {
      verifyIdentity(without(task, 'contract_cid'), task.contract_cid);
      verifyIdentity(task.input_contract, task.input_schema_cid);
      verifyIdentity(task.output_contract, task.output_schema_cid);
    }
  });

  test('captured-input declarations retain independent schemas and original key evidence', () => {
    assert.deepEqual(literals.slice(1), Object.values(fixture.declarations));
    assert.deepEqual(fixture.expected_input_fields, ['notes', 'active_users', 'trend']);
    assert.deepEqual(fixture.expected_visible_keep, ['id', 'notes', 'active_users', 'trend']);
    assert.deepEqual(fixture.expected_input_key, ['id']);
    assert.deepEqual(fixture.expected_public_results, ['updates']);
    for (const declaration of literals.slice(1) as CompilerFixture['declarations'][string][]) {
      assert.equal(declaration.carrier, 'relation');
      assert.equal(Object.hasOwn(declaration, 'rows'), false);
      assert.equal(declaration.primary_key.length, 1);
      assert.equal(declaration.schema[declaration.primary_key[0]!]!.nullable, false);
    }
  });
});

describe('current README deal-review compiler inputs', () => {
  const fixture = json<CompilerFixture>('scripts/fixtures/readme-hero/deal-review-compiler-inputs.json');
  const moon = read('src/query_program/readme_deal_review_test.mbt').toString('utf8');
  const identity = (value: unknown) => `sha256:${createHash('sha256').update(canonicalText(value)).digest('hex')}`;
  const without = (value: object, field: string) => Object.fromEntries(Object.entries(value).filter(([key]) => key !== field));
  const literals: unknown[] = moon.split('\n').filter(line => /^\s*#\|\{/.test(line)).map(line => JSON.parse(line.split('#|')[1]!));

  test('current compiler input is the exact first README SQL with an honest uniqueness assertion', () => {
    const authored = read('README.md').toString('utf8').split('```sql\n')[1]!.split('\n```')[0];
    const body = moon.split('fn readme_deal_review_text() -> String {')[1]!.split('\n}\n')[0];
    const compiled = body.split('\n').filter(line => /^\s*#\|/.test(line)).map(line => line.split('#|')[1]).join('\n');
    assert.equal(compiled, authored);
    assert.equal(fixture.sql, authored);
    assert.equal(authored.split('|> ASSERT UNIQUE BY (id)').length, 2);
    assert.ok(authored.indexOf('|> ASSERT UNIQUE BY (id)') < authored.indexOf('|> INFER'));
  });

  test('current complete ModelTask Mapping and environment preimages remain independently pinned', () => {
    const environment = fixture.environment;
    assert.deepEqual(literals[0], environment);
    verifyIdentity(without(environment, 'evidence_bundle_cid'), fixture.expected_environment_cid);
    assert.equal(environment.evidence_bundle_cid, fixture.expected_environment_cid);
    for (const members of [environment.connector_manifest.connectors, environment.connector_catalogs]) {
      assert.deepEqual(members.map(identity), members.map(identity).toSorted());
    }
    for (const catalog of environment.connector_catalogs) verifyIdentity(without(catalog, 'catalog_cid'), catalog.catalog_cid);
    for (const mapping of environment.mapping_contracts) {
      verifyIdentity(without(mapping, 'mapping_contract_cid'), mapping.mapping_contract_cid);
      verifyIdentity(mapping.target_schema, mapping.target_schema_identity);
      assert.equal(mapping.connector_manifest_cid, identity(environment.connector_manifest.connectors.find(entry => entry.connector === 'salesforce')));
      assert.equal(mapping.target_schema.fields.StageName!.nullable, false);
    }
    for (const task of environment.model_task_contracts) {
      verifyIdentity(without(task, 'contract_cid'), task.contract_cid);
      verifyIdentity(task.input_contract, task.input_schema_cid);
      verifyIdentity(task.output_contract, task.output_schema_cid);
      assert.equal(task.input_contract.fields.notes!.type, 'content_ref');
      assert.equal(task.input_contract.fields.NextStep!.nullable, true);
      assert.equal(task.output_contract.fields.stage!.nullable, false);
    }
  });

  test('file names never provide a key and duplicate matching files remain an observable ambiguity', () => {
    assert.deepEqual(literals.slice(1), Object.values(fixture.declarations));
    assert.deepEqual(fixture.declarations['drive.files']!.primary_key, ['id']);
    assert.deepEqual(fixture.declarations['drive.contents']!.primary_key, ['resource', 'version']);
    assert.deepEqual(fixture.expected_input_fields, ['StageName', 'NextStep', 'notes']);
    assert.deepEqual(fixture.expected_visible_keep, ['id', 'StageName', 'NextStep', 'notes']);
    assert.deepEqual(fixture.expected_input_key, ['id']);
    const opportunities = [{id: 'deal-1', name: 'Renewal'}];
    const files = [{id: 'file-1', name: 'Renewal'}, {id: 'file-2', name: 'Renewal'}];
    assert.equal(new Set(files.map(file => file.id)).size, files.length);
    const joined = opportunities.flatMap(deal => files.filter(file => file.name === deal.name).map(file => ({id: deal.id, file_id: file.id})));
    assert.equal(joined.length, 2);
    assert.notEqual(new Set(joined.map(row => row.id)).size, joined.length);
    for (const declaration of Object.values(fixture.declarations)) assert.equal(Object.hasOwn(declaration, 'rows'), false);
  });
});

test('nullable success regression retains complete independent task and environment preimages', () => {
  const environment = json<CompilerEnvironment>('scripts/fixtures/infer-success/nullable-success-environment.json');
  const moon = read('src/query_program/infer_nullable_success_fixture_test.mbt').toString('utf8');
  const literal = moon.split('\n').find(line => /^\s*#\|\{/.test(line));
  assert.deepEqual(JSON.parse(literal!.split('#|')[1]!), environment);
  const without = (value: object, field: string) => Object.fromEntries(Object.entries(value).filter(([key]) => key !== field));
  verifyIdentity(without(environment, 'evidence_bundle_cid'), environment.evidence_bundle_cid);
  const task = environment.model_task_contracts[0]!;
  verifyIdentity(without(task, 'contract_cid'), task.contract_cid);
  verifyIdentity(task.input_contract, task.input_schema_cid);
  verifyIdentity(task.output_contract, task.output_schema_cid);
  assert.equal(task.output_contract.fields.details!.nullable, true);
  assert.equal(task.output_contract.fields.details!.fields!.risk!.nullable, false);
  assert.equal(task.output_contract.fields.reason!.nullable, true);
});
