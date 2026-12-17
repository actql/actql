import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import type {TestContext} from 'node:test';

export function workflowCommands(t: TestContext, programs: readonly string[]) {
  const root = mkdtempSync(join(tmpdir(), 'actql-workflow-command-'));
  t.after(() => rmSync(root, {recursive: true, force: true}));
  const bin = join(root, 'bin');
  const log = join(root, 'calls.jsonl');
  mkdirSync(bin);
  const environment = {...process.env};
  delete environment.NODE_TEST_CONTEXT;
  const install = (name: string, script: string) => writeFileSync(join(bin, name), script, {mode: 0o755});
  for (const program of programs) {
    install(program, '#!/bin/sh\nexec "$ACTQL_FIXTURE_NODE" --input-type=module - "$0" "$@" <<\'NODE\'\n' +
      'import {appendFileSync} from "node:fs";\n' +
      'import {basename} from "node:path";\n' +
      'const [file, ...argv] = process.argv.slice(2), command = basename(file);\n' +
      'appendFileSync(process.env.ACTQL_FIXTURE_CALLS, JSON.stringify({command, argv, env: Object.fromEntries(' +
      'process.env.ACTQL_FIXTURE_KEYS.split(" ").filter(key => key in process.env).map(key=>[key, process.env[key]]))}) + "\\n");\n' +
      'process.stdout.write(JSON.parse(process.env.ACTQL_FIXTURE_STDOUT)[command] ?? "");\n' +
      'if (process.env.ACTQL_FIXTURE_FAIL === [command, ...argv].join(" ")) process.exitCode = 7;\nNODE\n');
  }
  const run = (script: string, {env = {}, keys = [], refuse = '', stdout = {}}: {
    env?: NodeJS.ProcessEnv; keys?: string[]; refuse?: string; stdout?: Record<string, string>;
  } = {}) => {
    writeFileSync(log, '');
    const result = spawnSync('bash', ['-eo', 'pipefail', '-c', script], {
      cwd: root, encoding: 'utf8', timeout: 10000,
      env: {...environment, PATH: bin + ':' + environment.PATH, RUNNER_TEMP: root, ...env,
        ACTQL_FIXTURE_NODE: process.execPath, ACTQL_FIXTURE_CALLS: log,
        ACTQL_FIXTURE_KEYS: keys.join(' '), ACTQL_FIXTURE_FAIL: refuse,
        ACTQL_FIXTURE_STDOUT: JSON.stringify(stdout)},
    });
    assert.ifError(result.error);
    assert.equal(result.signal, null);
    const calls: {command: string; argv: string[]; env: Record<string, string>}[] =
      readFileSync(log, 'utf8').trim().split('\n').filter(Boolean).map(line => JSON.parse(line));
    return {status: result.status, stdout: result.stdout, stderr: result.stderr, calls};
  };
  return {root, install, run};
}
