import assert from 'node:assert/strict';
import test from 'node:test';
import {validateObligationReads, validateProfileObligationCoverage} from './check-obligation-reads.mjs';

const complete = [
  'pub fn pending_validations(Checked) -> Array[Obligation]',
  'pub fn pending_validation_count(Checked) -> Int32',
  'pub fn pending_validation_at(Checked, Int32) -> Obligation?',
].join('\n');
test('indexed obligation coverage checks count, item type and input owner', () => {
  assert.equal(validateObligationReads(complete, 'fixture'), 1);
  for (const broken of [
    complete.split('\n').filter(l => !l.includes('_count(')).join('\n'),
    complete.split('\n').filter(l => !l.includes('_at(')).join('\n'),
    complete.replace('-> Obligation?', '-> Other?'),
    complete.replace('_at(Checked, Int32)', '_at(Foreign, Int32)'),
  ]) assert.throws(() => validateObligationReads(broken, 'fixture'));
});
test('new obligation arrays cannot silently omit indexed reads', () => {
  assert.throws(() => validateObligationReads(`${complete}\npub fn new_pending(Other) -> Array[@owner.Obligation]`, 'fixture'));
  assert.equal(validateObligationReads('pub fn fields(Checked) -> Array[String]', 'fixture'), 0);
});

test('new and repeated profile obligations require explicit resolution mappings', () => {
  const api = 'pub(all) enum Obligation {\n  ResolveSgaProfile\n  AdmitValues\n}';
  const source = 'ResolveSgaProfile => Some(SGA)';
  assert.equal(validateProfileObligationCoverage([api], source), 1);
  assert.throws(() => validateProfileObligationCoverage([api], 'ResolveSgaProfile => None'));
  assert.throws(() => validateProfileObligationCoverage([api, api], source));
  assert.equal(validateProfileObligationCoverage([api, api], source + '\n' + source), 2);
  assert.throws(() => validateProfileObligationCoverage([api.replace('AdmitValues', 'NewProfile(String)')], source));
  assert.throws(() => validateProfileObligationCoverage([api], source + '\nUnexpectedProfile => Some(TEA)'));
  assert.equal(validateProfileObligationCoverage([api.replace('AdmitValues', 'NewProfile(String)')], source + '\nNewProfile(_, ..) => Some(TEA)'), 2);
});

test('nested profile obligations retain exact coverage and reject omissions', () => {
  const api = 'pub(all) enum Obligation {\n  ResolveShortestProfile\n  NewProfile(String)\n}';
  const source = 'ShortestRequirement(ResolveShortestProfile) => Some(GraphProfile)\n' +
    'Outer(Inner(NewProfile(_, ..))) => Some(TEA)';
  assert.equal(validateProfileObligationCoverage([api], source), 2);
  assert.throws(() => validateProfileObligationCoverage([api],
    source.replace('Some(GraphProfile)', 'None')));
  assert.throws(() => validateProfileObligationCoverage([api],
    source.replace('NewProfile', 'ForeignProfile')));
  assert.throws(() => validateProfileObligationCoverage([api], source + '\n' + source));
});
