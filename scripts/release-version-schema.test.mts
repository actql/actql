import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';
import {parse} from 'yaml';
import {releaseVersion} from './release-version.mjs';
import {admitReleaseChannel} from './release-policy.mjs';

interface WorkflowStep {
  name?: string;
  if?: string;
  run?: string;
  uses?: string;
  with?: Record<string, string>;
  'continue-on-error'?: boolean;
}
interface WorkflowJob {
  steps: WorkflowStep[];
  needs: string[];
  if: string;
  environment?: string;
  permissions?: {'id-token'?: string};
}
interface Workflow {jobs: Record<string, WorkflowJob>}
interface ReleaseSchema {
  properties: {
    version: {pattern: string};
    targets: {items: {properties: {channels: {items: {pattern: string}}}}};
  };
}

function assertReadyLintProfiles(step: WorkflowStep) {
  const condition = (step.if ?? 'true').replace(/^\$\{\{\s*|\s*\}\}$/gu, '')
    .replace(/needs\.([a-z][a-z0-9-]*)/gu, (_, name) => `needs[${JSON.stringify(name)}]`);
  assert(!/\b(?:always|failure|cancelled)\s*\(/u.test(condition), 'Keep the implicit success prerequisite');
  assert.equal(step['continue-on-error'], undefined);
  for (const profile of ['full', 'maintenance', 'focused-tests', 'draft', 'draft-focused', 'documentation'])
    assert.equal(runInNewContext(condition, {needs: {'select-targets': {outputs: {profile}}},
      startsWith: (value: string, prefix: string) => value.startsWith(prefix)}, {timeout: 100}),
    ['full', 'maintenance', 'focused-tests'].includes(profile), profile);
}

test('actual schema version regex and shared parser match independent literal version oracles', () => {
  const schema = JSON.parse(readFileSync(new URL('../release/release-request.schema.json', import.meta.url), 'utf8')) as ReleaseSchema;
  const pattern = new RegExp(schema.properties.version.pattern, 'u');
  // Syntax acceptance is independent of the separately enforced allowed line.
  const supported = ['0.0.0', '0.0.7', '0.0.19-alpha.0', '0.0.19-alpha.12',
    '0.0.19-beta.1', '0.0.19-rc.3', '0.1.0', '0.1.0-alpha.1', '1.2.3'];
  const invalid = ['patch', 'v0.0.7', '0.0', '0x0x7', '00.0.7', '0.00.7', '0.0.07',
    '0.0.7-alpha', '0.0.7-alpha.01', '0.0.7-rc.-1', '0.0.7-preview.1', '0.0.7+build.1',
    '0.0.7a1', ' 0.0.7', '0.0.7 ', '0.0.7\n', '0.0.7\r\n', '0.0.7\u0000'];
  for (const version of supported) {
    assert.equal(pattern.test(version), true, `schema ${JSON.stringify(version)}`);
    assert.equal(releaseVersion(version).version, version);
  }
  for (const version of invalid) {
    assert.equal(pattern.test(version), false, `schema ${JSON.stringify(version)}`);
    assert.throws(() => releaseVersion(version), `shared ${JSON.stringify(version)}`);
  }
  assert.equal(supported.length + invalid.length, 27);
});

test('dotted channel schema and shared owner match independent literal channel oracles', () => {
  const schema = JSON.parse(readFileSync(new URL('../release/release-request.schema.json', import.meta.url), 'utf8')) as ReleaseSchema;
  const pattern = new RegExp(schema.properties.targets.items.properties.channels.items.pattern, 'u');
  for (const channel of ['latest', 'next', 'candidate-fixed', 'release-0.0', 'release-0.1']) {
    assert.equal(pattern.test(channel), true); assert.equal(admitReleaseChannel(channel), channel);
  }
  for (const channel of ['', '0.1', ' release-0.1', 'x/y', 'release-0.1' + String.fromCharCode(10),
    'release-0.1' + String.fromCharCode(0)]) {
    assert.equal(pattern.test(channel), false); assert.throws(() => admitReleaseChannel(channel));
  }
});
