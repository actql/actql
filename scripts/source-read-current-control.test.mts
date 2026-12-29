import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';
import {tokens} from './portable-core.mjs';

test('managed Source current keeps its Run owner and allocation-free current guards', () => {
  const source = readFileSync(new URL('../src/client_local_host/installed_source_read.mbt', import.meta.url), 'utf8');
  const start = source.indexOf('fn require_installed_source_read_current(');
  assert(start >= 0);
  const body = source.slice(source.indexOf('{', start), source.indexOf('\n///|', start));
  const syntax = tokens(body, true).map(token => token.value).join(' ');
  const current = syntax.indexOf('match require_installed_managed_run ( run )');
  const occurrence = syntax.indexOf('run . reads . get ( occurrence )');
  assert(current > 0 && occurrence > current);
  const beforeCurrent = syntax.slice(0, current);
  const afterCurrent = syntax.slice(current);
  assert(beforeCurrent.includes('match require_installed_source_read_original ( value )'));
  assert(beforeCurrent.includes('guard value . managed_run is Some ( ( run , occurrence ) )'));
  assert(afterCurrent.includes('physical_equal ( original , ledger ) & & run . reads . get ( occurrence ) ' +
    'is Some ( Some ( selected ) ) & & physical_equal ( selected , value )'));
  assert(afterCurrent.includes('guard value . ledger is Some ( retained_ledger ) else { return Err ( Retired ) }'));
  assert(afterCurrent.includes('guard value . original is Some ( retained ) & & physical_equal ( retained , value )'));
  assert(afterCurrent.includes('physical_equal ( retained_ledger , ledger ) & & ' +
    'value . managed_run is Some ( ( retained_run , retained_occurrence ) ) & & ' +
    'physical_equal ( retained_run , run ) & & retained_occurrence = = occurrence'));

  // One original check, one parent current check, and one occurrence lookup.
  // The post-current fence uses scalar guards without another helper, lookup,
  // closure, or success wrapper at this funded control boundary.
  const calls = Array.from(syntax.matchAll(/\b([a-z_]\w*) (?=\()/gu), match => match[1]);
  assert.deepEqual(calls.filter(name => name !== 'physical_equal'), [
    'require_installed_source_read_original', 'require_installed_managed_run', 'get',
  ]);
  // The two Result matches handle two original and three parent outcomes.
  assert.equal((syntax.match(/= >/gu) ?? []).length, 5);
  assert.equal((syntax.match(/\bOk \(/gu) ?? []).length, 3);
  assert.match(syntax, /Ok \( ledger \) \}$/u);
  assert(!syntax.includes('['));
});

test('hosted lint runs the Source current controls for code profiles without weakening failure handling', async () => {
  const {parse} = await import('yaml');
  type WorkflowStep = {name?: string; run?: string; if?: string; 'continue-on-error'?: unknown};
  const workflow: {jobs: {lint: {steps: WorkflowStep[]}}} =
    parse(readFileSync(new URL('../.github/workflows/ci.yml', import.meta.url), 'utf8'));
  const step = workflow.jobs.lint.steps.find(value => value.name === 'Test original Source current control ownership');
  assert(step);
  const condition = (step.if ?? 'true').replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`);
  // No status override: Actions must still require earlier steps to succeed.
  assert(!/\b(?:always|failure|cancelled)\s*\(/u.test(condition));
  for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused', 'documentation'])
    assert.equal(runInNewContext(condition, {needs: {'select-targets': {outputs: {profile}}}}, {timeout: 100}),
      profile !== 'documentation', profile);
});
