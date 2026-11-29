// Independent fixture oracle: rehash the retained complete Values preimages
// after the two authored query-text inputs change. No product compiler,
// canonicalizer, manifest generator or execution output is imported.
import assert from 'node:assert/strict';
import {createHash, type BinaryLike} from 'node:crypto';
import {readFileSync, writeFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';

type RetainedFixture = {
  source_revision: string;
  aoa_contract_cid: string;
  barrier_contract_manifest_cid: string;
  prepared: boolean;
  values_dependencies: Record<string, unknown>;
  program_identity: Record<string, unknown>;
  grammar: Record<string, unknown> & {grammar_manifest_cid: string};
  run_preimages: {
    template: Record<string, unknown>;
    executable: Record<string, unknown> & {execution_material: Record<string, unknown>};
    compiled: Record<string, unknown>;
    run: Record<string, unknown>;
  };
};
function record(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}
function retainedFixture(value: unknown): value is RetainedFixture {
  if (!record(value) || !record(value.grammar) || !record(value.run_preimages)) return false;
  const {grammar, run_preimages: preimages} = value;
  return typeof value.source_revision === 'string' && typeof value.prepared === 'boolean' &&
    typeof value.aoa_contract_cid === 'string' && typeof value.barrier_contract_manifest_cid === 'string' &&
    record(value.values_dependencies) &&
    record(value.program_identity) && typeof grammar.grammar_manifest_cid === 'string' &&
    record(preimages.template) && record(preimages.executable) && record(preimages.executable.execution_material) &&
    record(preimages.compiled) && record(preimages.run);
}
export function readRetainedValuesIdentity(path: string) {
  const value: unknown = JSON.parse(readFileSync(path, 'utf8'));
  assert(retainedFixture(value), 'Malformed retained Values identity');
  return value;
}
const sha = (bytes: BinaryLike) => createHash('sha256').update(bytes).digest('hex');
const canonical = (value: unknown): string => {
  if (Array.isArray(value)) return `[${value.map(canonical).join(',')}]`;
  if (value !== null && typeof value === 'object') return `{${Object.keys(value)
    .sort().map(key => `${JSON.stringify(key)}:${canonical((value as Record<string, unknown>)[key])}`).join(',')}}`;
  return JSON.stringify(value);
};
export const signatureRoleCid = (body: unknown) => `sha256:${sha(Buffer.from(canonical(body), 'utf8'))}`;
const reseal = <Body extends Record<string, unknown>, Field extends string, Changes extends object>(
  value: Body, field: Field, changes: Changes,
) => {
  const {[field]: previous, ...body} = value;
  assert.equal(signatureRoleCid(body), previous, `Invalid retained ${field}`);
  const next = {...body, ...changes};
  return {...next, [field]: signatureRoleCid(next)} as Omit<Body, Field> & Changes & Record<Field, string>;
};

export function signatureRoleIdentityOracle({
  beforePath = 'scripts/fixtures/pre-sga-signature-role-values-identities.json',
  grammarPath = 'spec/grammar/actql-query-0.1.ebnf',
  rulesPath = 'docs/spec/query-text.md',
  sourceRevision = 'authored-sga-signature-roles',
} = {}): RetainedFixture {
  const before = readRetainedValuesIdentity(beforePath);
  const {grammar_manifest_cid: beforeCid, ...oldGrammar} = before.grammar;
  assert.equal(signatureRoleCid(oldGrammar), beforeCid);
  // The operation/Program/expression contracts and all Values dependencies are
  // unchanged in this frontend-only unit. Only the two source grammar inputs
  // are rehashed from authored bytes, before consulting any generated pin.
  const grammarBody = {...oldGrammar,
    query_text_grammar_sha256: sha(readFileSync(grammarPath)),
    query_text_rules_sha256: sha(readFileSync(rulesPath))};
  const grammar = {...grammarBody, grammar_manifest_cid: signatureRoleCid(grammarBody)};
  const old = before.run_preimages;
  const template = reseal(old.template, 'bound_invocation_template_cid', {
    grammar_manifest_cid: grammar.grammar_manifest_cid});
  const executable = reseal(old.executable, 'executable_plan_cid', {
    execution_material: {...old.executable.execution_material,
      grammar_manifest_cid: grammar.grammar_manifest_cid,
      invocation_template_cid: template.bound_invocation_template_cid}});
  const compiled = reseal(old.compiled, 'compiled_plan_cid', {
    executable_plan_cid: executable.executable_plan_cid});
  const run = reseal(old.run, 'run_definition_cid', {
    compiled_plan_cid: compiled.compiled_plan_cid,
    invocation_template_cid: template.bound_invocation_template_cid});
  return {...before, source_revision: sourceRevision, prepared: false,
    grammar, run_preimages: {template, executable, compiled, run}};
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  assert.deepEqual(process.argv.slice(2), ['--write']);
  const expected = signatureRoleIdentityOracle();
  writeFileSync('scripts/fixtures/submitted-sga-signature-role-values-identities.json',
    JSON.stringify(expected, null, 2) + '\n');
  console.log(JSON.stringify({grammar: expected.grammar.grammar_manifest_cid,
    template: expected.run_preimages.template.bound_invocation_template_cid,
    executable: expected.run_preimages.executable.executable_plan_cid,
    compiled: expected.run_preimages.compiled.compiled_plan_cid,
    run: expected.run_preimages.run.run_definition_cid}));
}
