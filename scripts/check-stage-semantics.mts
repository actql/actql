import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {canonicalText, verifyIdentity} from './check-canonical-json.mjs';
import {machineCid} from './actql-spec-family.mjs';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const args = process.argv.slice(2);
let root = fileURLToPath(new URL('../', import.meta.url));
const rootIndex = args.indexOf('--root');
if (rootIndex !== -1) {
  assert(args[rootIndex + 1], 'Missing Stage generator input root');
  root = resolve(args[rootIndex + 1]);
  args.splice(rootIndex, 2);
}
assert.ok(args.length === 0 || (args.length === 1 && ['--write', '--check'].includes(args[0])));
type Identity = {expected_cid: string};
type Reference = Record<string, unknown> & {path: string};
type Declarations = Record<string, Record<string, unknown>>;
type StageEnvelope = {version: string; expression_contract_cid: string; parameters: Declarations;
  bindings: unknown; parameter_references: Reference[]; binding_references: Reference[];
  local_body: {inputs: Record<string, unknown>}};
type StageCase = Identity & {name: string; empty: boolean; stage: number; envelope: StageEnvelope};
type StageDefinition = Identity & {stage_case: string; id: string};
type StageDeclarations = Identity & {name: string; stage_case: string;
  parameters?: Declarations; expected_declarations: Declarations};
type UnitBody = Identity & {name: string; index: number; empty: boolean; envelope: StageEnvelope};
type ProgramCase = Identity & {import_mode: number; accepted: boolean};
type ProgramDefinition = ProgramCase & {id: string};
type Vectors<Case> = {version: string; cases: Case[]};
type StageHistory = Vectors<Identity & {id: string; source: string; envelope: StageEnvelope;
  expected_canonical_bytes: string}> & {source_commit: string; expression_contract_cid: string};
type Corpora = {
  'stage-semantics': Vectors<StageCase>;
  'stage-definition': Vectors<StageDefinition>;
  'stage-parameter-declarations': Vectors<StageDeclarations>;
  'local-unit-stage-body': Vectors<UnitBody>;
  'program-semantics': Vectors<ProgramCase>;
  'program-definition': Vectors<ProgramDefinition>;
};
type SignedHistory = {version: string; source_commit: string; expression_contract: unknown;
  expression_contract_cid: string; original_vectors: {
    [Name in keyof Corpora as `portability/corpus/${Name}.json`]: Corpora[Name];
  }};

const read = <Value,>(path: string): Value => JSON.parse(readFileSync(resolve(root, path), 'utf8'));
// The STRPOS adoption changes current expression-dependent source identities,
// not the canonical bytes or validity of their retained predecessor bodies.
const history = read<StageHistory>('portability/corpus/historical/pre-strpos-stage-identities.json');
assert.equal(history.version, 'actql-historical-stage-identity-vectors/0.1');
assert.equal(history.source_commit, '30d0b1cb0250aeb57a60c748fd0e5dc9d7d6a525');
assert.equal(history.expression_contract_cid,
  'sha256:f9a2ed26d8bf19e399fc94c64737ce2f1c76b890e173d51f8584b0fd9253b47a');
verifyIdentity(history,
  'sha256:72b6fb0614b57bd63d360c4d1f7f1ea9573650167169401b3df9dec3d4167882');
assert.equal(history.cases.length, 116);
assert.equal(new Set(history.cases.map(c => c.id)).size, history.cases.length);
for (const c of history.cases) {
  assert.equal(typeof c.source, 'string');
  verifyIdentity(c.envelope, c.expected_cid, c.expected_canonical_bytes);
  if (Object.hasOwn(c.envelope, 'expression_contract_cid')) {
    assert.equal(c.envelope.expression_contract_cid, history.expression_contract_cid);
  }
}

// The same declared composition is checked for current and complete retained
// predecessor inputs; neither expected CID is derived from compiler output.
function programEnvelope(stages: Vectors<StageCase>, cid: string, mode: number, accepted: boolean) {
  const [a, b] = stages.cases.slice(0, 2).map(c => structuredClone(c.envelope));
  const port = mode === 1 ? {result: {stage: 'a', result: 'r'}}
    : mode === 2 ? {receipt: {stage: 'a', effect: 'd'}} : null;
  if (port) b.local_body.inputs.rows = port;
  return {
    version: 'actql-program-semantics/0.1', actql_version: 'actql/0.1',
    expression_contract_cid: cid,
    parameters: a.parameters, bindings: a.bindings,
    parameter_references: [a, b].flatMap((s, i) => s.parameter_references.map(r => ({...r, path: `/stages/${i}${r.path}`}))),
    binding_references: a.binding_references.map(r => ({...r, path: `/stages/0${r.path}`})),
    program_template: {
      stages: [
        {id: 'a', after: 'initial', imports: {}, stage_semantics_cid: machineCid(a)},
        {id: 'b', after: accepted ? 'accepted' : 'completed', imports: port ? {rows: port} : {}, stage_semantics_cid: machineCid(b)},
      ],
      exports: {out: {from: {stage: 'b', result: 'r'}}},
    },
  };
}

const signedHistory = read<SignedHistory>('portability/corpus/historical/pre-signed64-stage-identities.json');
assert.equal(signedHistory.version, 'actql-historical-stage-identity-vectors/0.1');
assert.equal(signedHistory.source_commit, 'a4d37c4d08ff19e0689d98c75a485ae3cea45707');
verifyIdentity(signedHistory,
  'sha256:9d442845e98e7d289dc7a2780163475f99fff2b5a60f4f19bf685fc923922a94');
verifyIdentity(signedHistory.expression_contract, signedHistory.expression_contract_cid);
const retained = <Name extends keyof Corpora>(name: Name): Corpora[Name] =>
  signedHistory.original_vectors[`portability/corpus/${name}.json`] as Corpora[Name];
for (const name of ['stage-semantics', 'local-unit-stage-body'] as const) {
  for (const c of retained(name).cases) {
    assert.equal(c.envelope.expression_contract_cid, signedHistory.expression_contract_cid);
    verifyIdentity(c.envelope, c.expected_cid);
  }
}
for (const c of retained('stage-definition').cases) {
  const stage = retained('stage-semantics').cases.find(s => s.name === c.stage_case);
  assert(stage);
  verifyIdentity({version: 'actql-stage-definition/0.1', id: c.id,
    stage_semantics_cid: stage.expected_cid}, c.expected_cid);
}
for (const c of retained('program-semantics').cases) {
  verifyIdentity(programEnvelope(retained('stage-semantics'),
    signedHistory.expression_contract_cid, c.import_mode, c.accepted), c.expected_cid);
}
for (const c of retained('program-definition').cases) {
  const program = retained('program-semantics').cases.find(p =>
    p.import_mode === c.import_mode && p.accepted === c.accepted);
  assert(program);
  verifyIdentity({version: 'actql-program-definition/0.1', id: c.id,
    program_semantics_cid: program.expected_cid}, c.expected_cid);
}
for (const c of retained('stage-parameter-declarations').cases) {
  verifyIdentity(c.expected_declarations, c.expected_cid);
}
const cid = machineCid(read('spec/contracts/actql-expressions.json'));
assert.equal(read<{expression_contract_cid: string}>('spec/contracts/actql-aoa.json').expression_contract_cid, cid);
const vectors = read<Vectors<StageCase>>('portability/corpus/stage-semantics.json');
const stageDefinitions = read<Vectors<StageDefinition>>('portability/corpus/stage-definition.json');
const stageDeclarations = read<Vectors<StageDeclarations>>('portability/corpus/stage-parameter-declarations.json');
const unitBodies = read<Vectors<UnitBody>>('portability/corpus/local-unit-stage-body.json');
assert.equal(unitBodies.version, 'actql-local-unit-stage-body-vectors/0.1');
assert.equal(stageDeclarations.version, 'actql-stage-parameter-declaration-vectors/0.1');
assert.equal(stageDefinitions.version, 'actql-stage-definition-vectors/0.1');
assert.deepEqual(read<{schemas: {stage_definition: unknown}}>('spec/contracts/actql-stage-contracts.json').schemas.stage_definition, {
  type: 'object',
  properties: {
    version: {const: 'actql-stage-definition/0.1'},
    id: {type: 'string', minLength: 1},
    stage_semantics_cid: {type: 'string', pattern: '^sha256:[0-9a-f]{64}$'},
  },
  required: ['version', 'id', 'stage_semantics_cid'],
  additionalProperties: false,
});
assert.equal(vectors.version, 'actql-stage-semantics-vectors/0.1');
const header = '// Generated by scripts/check-stage-semantics.mjs --write. Do not edit.\n';
const pin = `${header}\n///|\nlet stage_expression_contract_cid : String = ${JSON.stringify(cid)}\n`;
let tests = header;
let programTests = header;
let unitBodyTests = header;
// These are composed from independently authored stage envelopes, never from
// MoonBit output. They exercise source projection, not executable admission.
const programs = read<Vectors<ProgramCase>>('portability/corpus/program-semantics.json');
assert.equal(programs.version, 'actql-program-semantics-vectors/0.1');
for (const {import_mode: mode, accepted, expected_cid} of programs.cases) {
  assert.ok([0, 1, 2].includes(mode));
  assert.equal(typeof accepted, 'boolean');
  const envelope = programEnvelope(vectors, cid, mode, accepted);
  verifyIdentity(envelope, expected_cid);
  programTests += `\n///|\ntest "program semantics: ${mode} ${accepted}" {\n  assert_program_semantics(${mode}, ${accepted}, ${JSON.stringify(canonicalText(envelope))}, ${JSON.stringify(expected_cid)})\n}\n`;
}
const definitions = read<Vectors<ProgramDefinition>>('portability/corpus/program-definition.json');
assert.equal(definitions.version, 'actql-program-definition-vectors/0.1');
let definitionTests = header;
for (const c of definitions.cases) {
  const matches = programs.cases.filter(p => p.import_mode === c.import_mode && p.accepted === c.accepted);
  assert.equal(matches.length, 1);
  const semanticsCid = matches[0].expected_cid;
  const envelope = {version: 'actql-program-definition/0.1', id: c.id, program_semantics_cid: semanticsCid};
  verifyIdentity(envelope, c.expected_cid);
  definitionTests += `\n///|\ntest ${JSON.stringify(`program definition: ${c.import_mode} ${c.accepted} ${c.id}`)} {\n  assert_program_definition(${c.import_mode}, ${c.accepted}, ${JSON.stringify(c.id)}, ${JSON.stringify(semanticsCid)}, ${JSON.stringify(canonicalText(envelope))}, ${JSON.stringify(c.expected_cid)})\n}\n`;
}
for (const c of vectors.cases) {
  assert.equal(c.envelope.expression_contract_cid, cid, 'stale vector expression pin');
  assert.equal(c.envelope.version, 'actql-stage-semantics/0.1');
  verifyIdentity(c.envelope, c.expected_cid);
  assert.deepEqual(Object.keys(c.envelope).sort(), ['binding_references', 'bindings', 'expression_contract_cid', 'local_body', 'parameter_references', 'parameters', 'version']);
  tests += `\n///|\ntest ${JSON.stringify('stage semantics: ' + c.name)} {\n  assert_stage_semantics(${c.empty}, ${c.stage}, ${JSON.stringify(canonicalText(c.envelope))}, ${JSON.stringify(c.expected_cid)}, ${JSON.stringify(c.envelope.expression_contract_cid)})\n}\n`;
}
for (const c of stageDefinitions.cases) {
  const matches = vectors.cases.filter(v => v.name === c.stage_case);
  assert.equal(matches.length, 1);
  const stage = matches[0];
  const envelope = {version: 'actql-stage-definition/0.1', id: c.id, stage_semantics_cid: stage.expected_cid};
  verifyIdentity(envelope, c.expected_cid);
  tests += `\n///|\ntest ${JSON.stringify('stage definition: ' + c.stage_case)} {\n  assert_stage_definition(${stage.empty}, ${stage.stage}, ${JSON.stringify(c.id)}, ${JSON.stringify(stage.expected_cid)}, ${JSON.stringify(canonicalText(envelope))}, ${JSON.stringify(c.expected_cid)})\n}\n`;
}
for (const c of stageDeclarations.cases) {
  const matches = vectors.cases.filter(v => v.name === c.stage_case);
  assert.equal(matches.length, 1);
  const stage = matches[0];
  // Fixture-specific independent selection, using the manually authored
  // semantic corpus rather than any product discovery or emitter output.
  const supplied = c.parameters ?? stage.envelope.parameters;
  const projected = Object.fromEntries(Object.keys(stage.envelope.parameters).map(name => [
    name, Object.fromEntries(Object.entries(supplied[name]).filter(([key]) => key !== 'meta')),
  ]));
  assert.deepEqual(projected, c.expected_declarations);
  verifyIdentity(c.expected_declarations, c.expected_cid);
  const params = c.parameters ? `Some(${JSON.stringify(JSON.stringify(c.parameters))})` : 'None';
  tests += `\n///|\ntest ${JSON.stringify('stage declarations: ' + c.name)} {\n  assert_stage_declarations(${stage.empty}, ${stage.stage}, ${params}, ${JSON.stringify(canonicalText(c.expected_declarations))}, ${JSON.stringify(c.expected_cid)})\n}\n`;
}
for (const c of unitBodies.cases) {
  assert.equal(c.envelope.version, 'actql-stage-semantics/0.1');
  assert.equal(c.envelope.expression_contract_cid, cid);
  verifyIdentity(c.envelope, c.expected_cid);
  // The Unit role references the complete existing envelope, not its child.
  assert.notEqual(machineCid(c.envelope.local_body), c.expected_cid);
  unitBodyTests += `\n///|\ntest ${JSON.stringify('local Unit body: ' + c.name)} {\n  assert_local_body_identity(${c.empty}, ${c.index}, ${JSON.stringify(canonicalText(c.envelope))}, ${JSON.stringify(c.expected_cid)})\n}\n`;
}
for (const [path, content] of [
  ['src/program_references/stage_expression_contract.generated.mbt', pin],
  ['src/program_references/stage_semantics.generated_test.mbt', tests],
  ['src/program_references/program_semantics.generated_test.mbt', programTests],
  ['src/program_references/program_definition.generated_test.mbt', definitionTests],
  ['src/pipeline_check_context/local_body_identity.generated_test.mbt', unitBodyTests],
]) {
  const url = resolve(root, path);
  if (args[0] === '--write') writeFileSync(url, content);
  else assert.equal(readFileSync(url, 'utf8'), content, `stale generated file: ${path}`);
}
console.log(`${vectors.cases.length} stage and ${programs.cases.length} Program semantics, ${stageDefinitions.cases.length} Stage and ${definitions.cases.length} Program Definition identities, ${stageDeclarations.cases.length} local declaration and ${unitBodies.cases.length} Unit body projections, and ${history.cases.length} retained pre-STRPOS identities and complete pre-Signed64 expression/vector originals verified; no executable conformance claim.`);
