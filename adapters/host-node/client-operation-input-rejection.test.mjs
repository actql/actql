import assert from 'node:assert/strict';
import test from 'node:test';
import {createInstalledReadScratch, observeInstalledRead} from './fixtures/installed-read-observation.mjs';

const program = (steps, parameter, result = {from: 'seed', fields: ['id']}) => ({version: 'actql/0.1', id: 'operation-input-rejection',
  params: {n: parameter}, stages: [{id: 'source', inputs: {}, steps,
    results: {rows: result}}],
  results: {answer: {from: {stage: 'source', result: 'rows'}}}});
const vectorProgram = program([
  {values: {schema: {id: {type: 'number', nullable: false},
    embedding: {type: 'vector', dimensions: 2, nullable: false}}, rows: [{id: 1, embedding: [1, 0]}]}, as: 'seed'},
  {to_vectors: {id: 'id', vector: 'embedding'}},
  {score_vectors: {query: {$param: 'n'}, metric: 'dot'}},
], {type: 'array', items: {type: 'number'}});
const rangeProgram = program([
  {time_series: {start: {$param: 'n'}, end: '2000-01-01T00:00:00.000Z', step: 1}, as: 'grid'},
  {select: [{id: 'time'}, {value: 'time'}], as: 'selected'},
], {type: 'timestamp'}, {from: 'selected', fields: ['id', 'value']});
const cases = [
  ['reversed bound range', rangeProgram, {n: '2000-01-02T00:00:00.000Z'}],
  ['empty bound vector query', vectorProgram, {n: []}],
  ['short bound vector query', vectorProgram, {n: [1]}],
  ['long bound vector query', vectorProgram, {n: [1, 2, 3]}],
];
for (const entrance of ['local', 'https']) {
  for (const [name, input, parameters] of cases) {
    test(`${entrance}: ${name} is rejected before admission or Compute`, {timeout: 20000}, async () => {
      const scratch = await createInstalledReadScratch('actql-operation-input-rejection-', `${entrance} ${name}`);
      const saved = await observeInstalledRead(scratch.path, {
        entrance, invalidOperationInput: {name, program: input, parameters,
          validParameters: {n: input === rangeProgram ? '2000-01-01T00:00:00.000Z' : [1, 0]}},
      }, 'rejected-input.json');
      assert.equal(saved.clientError, true);
      assert.equal(saved.code, 'SubmissionNotAccepted', '[check-mutation:operation-input-public]');
      assert.equal(saved.outcome.kind, 'not_accepted');
      assert.equal(saved.outcome.problem.code, 'ClientProgramInvalidInput', '[check-mutation:operation-input-public]');
      assert.deepEqual(saved.retained, saved.outcome);
      assert.deepEqual({counts: saved.counts, runs: saved.runs},
        {counts: {admissions: 0, readers: 0, physicalStarts: 0, interruptions: 0}, runs: 0},
        '[check-mutation:operation-input-no-execution]');
      assert.equal(saved.accepted.status, 'succeeded');
      assert.equal(saved.acceptedRuns, 1);
      assert.equal(saved.after.physicalStarts, 1);
      scratch.passed();
    });
  }
}
