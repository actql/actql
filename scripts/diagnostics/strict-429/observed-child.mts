import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {basename, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

const {runPackedCompositionChild: runOriginal} =
  await import(pathToFileURL(resolve('scripts/packed-composition-child.mjs')));
const observer = fileURLToPath(new URL('./observe.mts', import.meta.url));
const plan = fileURLToPath(new URL('./plan.json', import.meta.url));
let childChecked = false;

export function runPackedCompositionChild(input) {
  if (basename(input.script) !== 'effect-run.mjs' || input.args?.length !== 1 ||
      input.args[0] !== 'model-answer' || input.protocol !== 'local') {
    return runOriginal(input);
  }
  if (!childChecked) {
    const syntax = spawnSync(process.execPath, ['--check', input.script], {cwd: input.cwd, env: input.env});
    assert.equal(syntax.status, 0, 'The emitted approval child must parse with the pinned Node version');
    childChecked = true;
  }
  if (input.source !== 'infer-rate-limit-pure' ||
      input.env.PACKED_MODEL_RESPONSE_TERMINAL !== input.source || input.env.PACKED_MODEL_RATE_LIMIT !== '1') {
    return runOriginal(input);
  }
  return runOriginal({...input, env: {...input.env,
    NODE_OPTIONS: [input.env.NODE_OPTIONS, '--import ' + observer].filter(Boolean).join(' '),
    ACTQL_MODEL_TERMINAL_PLAN: plan,
    ACTQL_MODEL_TERMINAL_OUTPUT: process.env.ACTQL_K429_CLOSED,
  }});
}
