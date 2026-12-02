import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {machineCid} from './actql-spec-family.mjs';
import type {ProtocolSchema} from './interactive-run-control-schema.mjs';

const read = <T,>(path: string): T => JSON.parse(readFileSync(path, 'utf8'));

test('INT64 has a closed cast target in original source, machine and containing Program schemas', () => {
  const expressions = read<{schemas: Record<string, ProtocolSchema>}>('spec/contracts/actql-expressions.json');
  const protocol = read<{artifact_schemas: Record<string, ProtocolSchema>}>('spec/contracts/actql-protocol-schemas.json');
  const scopes: [ProtocolSchema, 'source' | 'node'][] = [
    [expressions.schemas.expression!.$defs!.expression!, 'source'],
    [expressions.schemas.expression_node!.$defs!.expression!, 'node'],
    [expressions.schemas.fragment!.$defs!.source_expression!, 'source'],
    [expressions.schemas.fragment!.$defs!.machine_expression!, 'node'],
    [expressions.schemas.predicate_consumer!.$defs!.source_expression!, 'source'],
    [expressions.schemas.predicate_consumer!.$defs!.machine_expression!, 'node'],
    ...['executable_plan', 'plan_document'].flatMap(name => {
      const artifact = protocol.artifact_schemas[name]!;
      const program = (name === 'plan_document' ? artifact.properties!.plan! : artifact)
        .properties!.execution_material!.properties!.program!;
      return [program.$defs!.predicate!, program.$defs!.value_expression!].map<[ProtocolSchema, 'source']>(scope => [scope, 'source']);
    }),
  ];
  for (const [scope, kind] of scopes) {
    const casts = scope.oneOf!.filter(shape => kind === 'source'
      ? shape.properties?.cast : shape.properties?.op?.const === 'cast');
    assert.equal(casts.length, 1);
    const body = kind === 'source' ? casts[0]!.properties!.cast! : casts[0]!.properties!.body!;
    const target = body.properties!.target!.oneOf!.find(shape => shape.properties?.type?.enum?.includes('int64'));
    assert(target);
    assert.equal(target.additionalProperties, false);
    assert.deepEqual(target.required, ['type']);
    assert.deepEqual(Object.keys(target.properties!), ['type']);
  }
});

test('the full-range SQL cast input retains its independent source identity without a Number intermediary', () => {
  const expected = {cast: {target: {type: 'int64'}, value: {literal: '9007199254740993'}}};
  assert.equal(machineCid(expected),
    'sha256:1695a6f276898281dd683d703c5decddb8d92bc214ae5a63f29a396e32e4e3d6');
  const fixture = read<{positive: {source: string; tree: unknown}[]}>('portability/corpus/actql-expression-text-v0.1.json').positive
    .find(value => value.source === "CAST('9007199254740993' AS INT64)");
  assert(fixture);
  assert.deepEqual(fixture.tree, expected);
});
