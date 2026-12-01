import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {hash} from '../../inventory.mjs';
import {historicalConstructionSource, currentConstructionReview, type ConstructionSourceDelta} from './provider-construction-current-review.mjs';

type AdoptedConstructionReview = {
  previousRevision: string;
  sources: readonly ConstructionSourceDelta[];
};
export const adoptedConstructionReview = JSON.parse(readFileSync(
  new URL('./provider-construction-adopted-review.json', import.meta.url), 'utf8')) as AdoptedConstructionReview;

// Exact immutable source correspondence only. Reconstructed text is never
// executed and cannot authenticate an observation from a different layout.
export function beforeAdoptedConstructionSource(source: string, path: string): string {
  const entry = adoptedConstructionReview.sources.find(entry => entry.path === path);
  if (!entry) return source;
  assert.equal(hash(source), entry.currentSha256, `Unreviewed adopted constructor source ${path}`);
  let previous = source;
  for (const {before, after} of entry.hunks) {
    assert(before && after && before !== after);
    assert.equal(previous.split(after).length, 2, 'Missing unique adopted constructor delta');
    previous = previous.replace(after, before);
  }
  assert.equal(hash(previous), entry.previousSha256, `Changed adopted constructor preimage ${path}`);
  return previous;
}

export function retainedConstructionRead(read: (path: string) => Buffer): (path: string) => Buffer {
  return (path: string) => {
    const entry = currentConstructionReview.sources.find(entry => entry.path === path);
    return entry ? Buffer.from(historicalConstructionSource(beforeAdoptedConstructionSource(read(path).toString(), path), entry))
      : read(path);
  };
}
