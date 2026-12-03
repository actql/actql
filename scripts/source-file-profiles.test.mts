import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {fileListingProfile, fileContentProfile} from './source-file-profiles.mjs';

const contract = JSON.parse(readFileSync('spec/contracts/actql-check-environment.json', 'utf8'));

test('the authoritative Catalog generator retains both distinct closed file profiles', () => {
  const profiles = contract.contract_bodies.carrier_facts.properties;
  assert.deepEqual(profiles.file_listing, fileListingProfile());
  assert.deepEqual(profiles.file_content, fileContentProfile());
  assert.equal(profiles.file_listing.additionalProperties, false);
  assert.equal(profiles.file_content.additionalProperties, false);
  assert.equal(profiles.file_listing.properties.version.const, 'actql-file-list/0.1');
  assert.equal(profiles.file_content.properties.version.const, 'actql-file-content/0.1');
});
