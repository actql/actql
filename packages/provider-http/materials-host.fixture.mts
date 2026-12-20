import assert from 'node:assert/strict';
import {mkdtemp, readdir, rm} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {openInstalledRemoteHttpHost} from '../local-node/http-host.mjs';
import {httpMaterialsConfiguration} from './original-materials.fixture.mjs';
import {createInstalledHttpChatRegistration} from './index.mjs';

let providerCalls = 0;
const register = createInstalledHttpChatRegistration({
  ...httpMaterialsConfiguration(),
  async fetch() {
    providerCalls++;
    throw new Error('Registration must not send a provider request');
  },
});
const moon: Parameters<typeof register>[0] = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);
const root = await mkdtemp(join(tmpdir(), 'actql-http-materials-host-'));
let hostCallbacks = 0;
try {
  const obsolete = {directory: root, authenticate: () => 'operator',
    authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
      currentAccount: () => undefined},
    llm: {transport(runtime: Parameters<typeof register>[0]) {
      hostCallbacks++;
      return register(runtime);
    }}};
  await assert.rejects(openInstalledRemoteHttpHost(obsolete),
    {name: 'TypeError', message: 'InvalidInstalledRemoteHost'});
  assert.equal(hostCallbacks, 0);
  assert.deepEqual(await readdir(root), []);

  const providers = register(moon);
  assert.deepEqual(providers.map(provider => provider.providerId), ['models/http-materials']);
  assert.throws(() => register(moon), /HTTPOriginalInstallationReused/u);
  assert.equal(providerCalls, 0);
  console.log(JSON.stringify({hostCallbacks, providerCalls, registrations: providers.length}));
} finally {
  await rm(root, {recursive: true, force: true});
}
