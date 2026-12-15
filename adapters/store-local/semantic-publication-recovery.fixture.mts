import assert from 'node:assert/strict';
import fs from 'node:fs/promises';
import {syncBuiltinESMExports} from 'node:module';
import {join} from 'node:path';
import {openCombinedWorkspaceContent} from '../host-node/fixtures/workspace-combined-content-store.fixture.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

type Selection = Parameters<typeof openCombinedWorkspaceContent>[0];
type Input = {selection: Selection} & (
  {cut: 'unsealed-quota'} |
  {cut: 'sealed-preparation'; payload: string} |
  {cut: 'before-publish' | 'after-alias-sync'; identity: string; wire: string}
);

const input: Input = JSON.parse(process.argv[2]);
const control = createPublicationContractControlFixture();
if (input.cut === 'unsealed-quota') {
  const store = await openCombinedWorkspaceContent(input.selection);
  for (let i = 0; i < 3; i++) {
    const value = control.seal('run_invocation', JSON.stringify({version: 'actql-run-invocation/0.1',
      invocation_template_cid: 'sha256:' + String(i + 1).repeat(64),
      observation_set_cid: 'sha256:' + '4'.repeat(64)}));
    await store.putSemantic(value.wire, value.identity);
  }
  process.stdout.write(JSON.stringify(store.status()));
  process.exit(0); // Exercise recovery before Store close acknowledges the quota snapshot.
}

if (input.cut === 'sealed-preparation') {
  const store = await openCombinedWorkspaceContent(input.selection);
  const writer = store.createPreparedObjectWriter(Buffer.byteLength(input.payload));
  await writer.append(input.payload);
  const sealed = await writer.seal();
  assert.equal(sealed.prepared.status().pending, true);
  process.stdout.write(sealed.cid);
  process.exit(0);
}

assert(input.cut === 'before-publish' || input.cut === 'after-alias-sync');
const store = await openCombinedWorkspaceContent(input.selection);
const directory = join(input.selection.directory, 'publication',
  input.cut === 'before-publish' ? 'objects' : 'contracts');
const open = fs.open;
fs.open = async (...args) => {
  const handle = await open(...args);
  if (args[0] === directory) {
    const sync = handle.sync;
    handle.sync = async function() {
      await Reflect.apply(sync, this, []);
      process.stdout.write(input.cut === 'before-publish'
        ? 'ORIGINAL_OBJECT_DURABLE' : 'ORIGINAL_ALIAS_DURABLE');
      process.exit(0);
    };
  }
  return handle;
};
syncBuiltinESMExports();
await store.putSemantic(input.wire, input.identity);
throw Error('missing selected crash point');
