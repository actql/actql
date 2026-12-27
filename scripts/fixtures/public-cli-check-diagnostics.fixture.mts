import assert from 'node:assert/strict';
import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import type {CheckOutcome, ProgramCheckOptions, TextCheckOptions} from '@actql/sdk';
import {exercisePublicCheckDiagnostics} from './public-check-diagnostic-cases.mjs';

type CheckFixture = {
  cli: string;
  root: string;
  sourceDirectory: string;
  journal: string;
  env: NodeJS.ProcessEnv;
};

type Invoke = (args: string[], cwd: string, env: NodeJS.ProcessEnv, label: string, status: number) =>
  {stdout: string};

function journalRevisions(path: string) {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    return database.prepare('SELECT namespace, record_key, revision FROM actql_records ORDER BY namespace, record_key').all();
  } finally {
    database.close();
  }
}

export async function checkPublicCliDiagnostics({cli, root, sourceDirectory, journal, env}: CheckFixture, invoke: Invoke) {
  const before = journalRevisions(journal);
  assert(before.every(row => row.namespace !== 'client_runs' && row.namespace !== 'public_index'));
  let sequence = 0;
  async function check(input: string | Record<string, unknown>, options: TextCheckOptions | ProgramCheckOptions,
    status = 1): Promise<CheckOutcome> {
    const format = options.kind === 'text' ? 'sql' : 'json';
    const label = 'check-diagnostic-' + ++sequence;
    const name = label + '.' + format;
    await writeFile(join(root, name), typeof input === 'string' ? input : JSON.stringify(input));
    const args = [cli, '--mode', 'local', '--config-root', sourceDirectory, '--config-file', 'config.json',
      '--input-root', root, 'check', name, '--format', format, '--json'];
    if (options.kind === 'text' && options.parameters && options.parameterDeclarations) {
      const parameters = label + '-parameters.json';
      const declarations = label + '-declarations.json';
      await writeFile(join(root, parameters), JSON.stringify(options.parameters));
      await writeFile(join(root, declarations), JSON.stringify(options.parameterDeclarations));
      args.push('--parameters-file', parameters, '--parameter-declarations-file', declarations);
    }
    return JSON.parse(invoke(args, root, env, label, status).stdout);
  }

  await exercisePublicCheckDiagnostics({check}, (outcome, documentId) =>
    outcome.outcome === 'completed' ? outcome.report.inputs.find(input => input.document_id === documentId) : undefined);

  for (const [positive, negative] of [
    ["SELECT CAST('1.25' AS NUMBER) AS n", 'SELECT CAST(TRUE AS NUMBER) AS n'],
    ["SELECT TO_TIMESTAMP('2026-10-19T00:00:00.000Z') AS value", 'SELECT TO_TIMESTAMP(TRUE) AS value'],
  ]) {
    const options = {kind: 'text', scope: 'bound_input', format: 'sql'} as const;
    const accepted = await check(positive, options, 0);
    assert.equal(accepted.outcome, 'completed', positive);
    assert.equal(accepted.report.verdict, 'verified', positive);
    assert.deepEqual(accepted.report.reasons, [], positive);
    const rejected = await check(negative, options);
    assert.equal(rejected.outcome, 'completed', negative);
    assert.equal(rejected.report.verdict, 'invalid', negative);
    assert.deepEqual(rejected.report.reasons, [{code: 'program_invalid'}], negative);
  }
  assert.deepEqual(journalRevisions(journal), before);
}
