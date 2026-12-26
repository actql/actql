import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {publicationAction} from '../adapters/host-common/publication-action.mjs';
import {actionBoundaries} from './js-action-boundaries.mjs';

type ActionRow = readonly ['publication', Parameters<typeof publicationAction>[0], string, string, string] |
  readonly ['strategy', string, string, string, string];
type OwnerActionProbe = Readonly<{
  bindingActionCodes(): readonly ActionRow[];
  bindingHoldingPendingClose(): number;
  bindingHoldingConfirmedClose(): number;
  bindingPublicationCommitUnknown(): number;
}>;
const probePath = '../_build/js/release/build/interface_action_probe/interface_action_probe.js';
const owner: OwnerActionProbe = await import(probePath);

test('generated publication names agree with the actual compiled Owner action projection', () => {
  const rows = owner.bindingActionCodes().filter(row => row[0] === 'publication');
  const kinds = new Set();
  for (const [family,kind,variant,name,rawCode] of rows) {
    const code = Number(rawCode);
    assert.equal(String(code), rawCode);
    const actual = publicationAction(kind,code);
    assert.equal(actual,name,`${family}/${kind}/${variant}`);
    kinds.add(`${family}/${kind}`);
  }
  assert.equal(kinds.size,actionBoundaries.filter(boundary => boundary.family === 'publication').length);
  console.log(`ACTQL_ACTUAL_OWNER_ACTION_VARIANTS ${rows.length}`);
});

test('real Owner pending close does not become release; confirmed close does', () => {
  const holdings = owner.bindingActionCodes().filter(([family,kind]) => family === 'strategy' && kind === 'holding');
  const name = (value: number) => holdings.find(row => row[4] === String(value))?.[3];
  assert.equal(name(owner.bindingHoldingPendingClose()),'RetainedSiteAwaitClose');
  assert.equal(name(owner.bindingHoldingConfirmedClose()),'RetainedSiteReleaseHolding');
  assert.equal(publicationAction('commitFailure',owner.bindingPublicationCommitUnknown()),'append_unknown');
});

const swappedModule = async (path: string, first: string, second: string) => {
  const original = readFileSync(new URL(path,import.meta.url),'utf8');
  const a = JSON.stringify(first), b = JSON.stringify(second);
  assert.equal(original.split(a).length,2);
  assert.equal(original.split(b).length,2);
  const mutated = original.replace(a,'"__ACTQL_SWAP__"').replace(b,a).replace('"__ACTQL_SWAP__"',b);
  assert.notEqual(mutated,original);
  return import('data:text/javascript;base64,'+Buffer.from(mutated).toString('base64'));
};

test('action-number swap cannot turn lost commit into adoption', async () => {
  const mutant = await swappedModule('../adapters/host-common/publication-action.mjs',
    'append_unknown','adopt_committed_index');
  assert.throws(() => assert.equal(mutant.publicationAction('commitFailure',
    owner.bindingPublicationCommitUnknown()),'append_unknown'),{code:'ERR_ASSERTION'});
});
