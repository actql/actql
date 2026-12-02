// Acceptance maintenance only; this does not execute a Provider or Host.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';
import test from 'node:test';
import {parse} from 'acorn';
const read = (path: string) => readFile(new URL('../' + path, import.meta.url), 'utf8');
const executableSyntax = (source: string) => JSON.stringify(parse(source, {ecmaVersion: 'latest', sourceType: 'module'}),
  (key, value) => key === 'start' || key === 'end' ? undefined : typeof value === 'bigint' ? String(value) : value);

test('ordinary installed HubSpot keeps both original public assertion bodies with only owned child paths adapted', async () => {
  const original = await read('adapters/connectors/hubspot/test/hubspot-public-client.integration.test.mts');
  const installed = await read('scripts/fixtures/packed-hubspot-public.mjs');
  const anchor = /for \(const entrance of \['Local', 'HTTPS'\]\)\s*test\(/u;
  const originalStart = original.search(anchor), installedStart = installed.search(anchor);
  assert(originalStart >= 0 && installedStart >= 0);
  const expected = original.slice(originalStart)
    .replaceAll('adapters/connectors/hubspot/test/hubspot-client-restart.fixture.mjs',
      'scripts/fixtures/packed-hubspot-restart.mjs')
    .replaceAll("new URL('../../../../', import.meta.url)", "new URL('../../', import.meta.url)");
  assert.equal(executableSyntax(installed.slice(installedStart)),
    executableSyntax(stripTypeScriptTypes(expected)));
});

test('ordinary fresh-process HubSpot restoration only changes to the normal public package entrance', async () => {
  const original = await read('adapters/connectors/hubspot/test/hubspot-client-restart.fixture.mjs');
  const installed = await read('scripts/fixtures/packed-hubspot-restart.mjs');
  assert.equal(installed, original
    .replace("import { connectEmbeddedLocal } from '../../../host-node/embedded-local.mjs';", "import { connect } from '@actql/node';")
    .replace('await connectEmbeddedLocal(', 'await connect('));
});
