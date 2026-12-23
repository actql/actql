import test from 'node:test';
import assert from 'node:assert/strict';
import {localFilesLookupExecutionPolicy} from './installed-host-policy.mjs';
const limits = Object.freeze({maxFiles: 2, maxPages: 3,
  maxPageBytes: 128, maxDurationMs: 1000});

test('Local lookup folds every declared bound beyond128 and preserves the last invalid-field refusal', () => {
  const many = Array(128).fill(limits);
  const last = Object.freeze({...limits, maxPageBytes: 256, maxDurationMs: 2000});
  const policy = localFilesLookupExecutionPolicy([...many, last]);
  assert.deepEqual(policy, localFilesLookupExecutionPolicy([last]));
  for (const invalid of [{...last, maxFiles: 0}, {...last, maxPages: -1},
    {...last, maxFiles: 2147483647, maxPages: 2147483647, maxPageBytes: 2147483647}]) {
    assert.throws(() => localFilesLookupExecutionPolicy([...many, invalid]),
      /InvalidLocalFilesLookupExecutionPolicy/u);
  }
  assert.throws(() => localFilesLookupExecutionPolicy([]),
    /InvalidLocalFilesLookupExecutionPolicy/u);
});
