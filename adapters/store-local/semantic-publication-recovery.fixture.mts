import assert from 'node:assert/strict';
import {open} from 'node:fs/promises';
import {join} from 'node:path';
import {openLocalPublicationStore} from './publication-store.mjs';
import {createPublicationContractControlFixture} from '../host-common/publication-contract-control.fixture.mjs';

type Selection = {directory: string} & Record<string, unknown>;
type Input = {selection: Selection} & (
  {cut: 'unsealed-quota'} |
  {cut: 'before-publish'; name: string; wire: string}
);

const input: Input = JSON.parse(process.argv[2]);
const control = createPublicationContractControlFixture();
if (input.cut === 'unsealed-quota') {
  const store = await openLocalPublicationStore(input.selection, control);
  for (let i = 0; i < 3; i++) {
    const value = control.seal('run_invocation', JSON.stringify({version: 'actql-run-invocation/0.1',
      invocation_template_cid: 'sha256:' + String(i + 1).repeat(64),
      observation_set_cid: 'sha256:' + '4'.repeat(64)}));
    await store.putPublicationContract(value.name, value.wire);
  }
  process.stdout.write(JSON.stringify(store.status()));
  process.exit(0); // Exercise recovery before Store close acknowledges the quota snapshot.
}

assert(input.cut === 'before-publish');
let armed = false;
const store = await openLocalPublicationStore(input.selection, control, {
  async syncDirectory(path: string) {
    const fd = await open(path, 'r');
    try { await fd.sync(); } finally { await fd.close(); }
    if (armed && path === join(input.selection.directory, 'objects')) {
      process.stdout.write('ORIGINAL_OBJECT_DURABLE');
      process.exit(0);
    }
  },
});
armed = true;
await store.putPublicationContract(input.name, input.wire);
throw Error('missing selected crash point');
