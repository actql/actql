// Fixed observation driver. Only the recorded input data varies between polls
// of the shrinker; it contains no expected rows or operation-specific branches.
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { hash } from './inventory.mjs';
import type { ExecutionBoundary } from './execute.mjs';

export type ExecutionTarget = 'js' | 'wasm' | 'native';
export type PipelineProgram = { source: string; steps: string };

export const fixturePath = 'src/query_integration/relation_pipeline_batch_wbtest.mbt';
export const fixturePackage = 'actql/actql/query_integration';
export const fixtureArtifactPrefix = (target: ExecutionTarget): string =>
  `_build/${target}/debug/test/${fixturePackage}/`;
export const executionCommand = (target: ExecutionTarget, jobs?: number): string[] => {
  assert(jobs === undefined || (Number.isSafeInteger(jobs) && jobs > 0), 'Invalid execution jobs');
  return ['moon', 'test', fixturePath, '--target', target,
    ...(jobs === undefined ? [] : ['--jobs', String(jobs)]), '--deny-warn'];
};
export const inputVariable = 'ACTQL_RELATION_PIPELINE_CASES';
export const body: string = `${readFileSync(new URL('./harness.mbt', import.meta.url), 'utf8')}
// Fixed generated observation driver; no expected semantics.
///|
fn relation_pipeline_input_string(value : Json) -> String {
  match value {
    String(s) => s
    _ => abort("pipeline fixture expected string")
  }
}
///|
test "Relation pipeline generated observation batch" {
  let cases = match @json.parse(@env.get_env_var("${inputVariable}").unwrap()) {
    Array(values) => values
    _ => abort("pipeline fixture expected array")
  }
  for item in cases {
    let fields = match item {
      Object(values) => values
      _ => abort("pipeline fixture expected object")
    }
    relation_pipeline_observe(
      relation_pipeline_input_string(fields.get("id").unwrap()),
      relation_pipeline_input_string(fields.get("source").unwrap()),
      relation_pipeline_input_string(fields.get("steps").unwrap()),
      match fields.get("correspondence").unwrap() {
        True => true
        False => false
        _ => abort("pipeline fixture expected boolean")
      },
    )
  }
}
`;
export const payload = (entries: ReadonlyArray<{ id: string; program: PipelineProgram }>, correspondence: boolean): string =>
  JSON.stringify(entries.map(({ id, program }) => ({
  id, source: program.source, steps: program.steps, correspondence,
})));

// This constant is compiled into the actual test binary, not read from its
// runtime input environment. A stale or other-workspace binary fails closed.
export function boundFixture(boundary: ExecutionBoundary, {jobs}: {jobs?: number} = {}): string {
  const marker = 'test "Relation pipeline generated observation batch" {\n';
  if (body.split(marker).length !== 2) throw new Error('Ambiguous observation fixture');
  const bindings = (['js', 'wasm', 'native'] as const).map(target => {
    const identity = hash(JSON.stringify({ ...boundary, target, command: executionCommand(target, jobs) }));
    return `///|\n#cfg(target="${target}")\nfn relation_pipeline_build_identity() -> String {\n  "ACTQL_PIPELINE_BUILD:${identity}"\n}\n`;
  }).join('\n');
  return bindings + '\n' + body.replace(marker, `${marker}  println(relation_pipeline_build_identity())\n`);
}
