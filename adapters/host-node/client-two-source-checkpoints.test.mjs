import assert from 'node:assert/strict';
import test from 'node:test';
import * as moon from '../../_build/js/release/build/checkpoint_runtime_node/checkpoint_runtime_node.js';
import {withCombinedEffectDecision} from './client-checkpoints.mjs';
import {canonicalJson, contentCid} from './local-account-config.mjs';

const cid = digit => `sha256:${digit.repeat(64)}`;
const configuration = (account, outcome, operation) => canonicalJson({
  version: 'actql-execution-account-config/0.1', account_id: account,
  entries: [{entry_id: account, outcome, principal: {all: true}, connection: {all: true},
    resource: {all: true}, operation: {any_of: [operation]}, exclusions: []}],
});
const source = (name, outcome = 'delegate') => ({
  sourceRef: `connector://fixture/${name}/r#v`,
  accountConfiguration: configuration(`${name}-account`, outcome, 'read'),
  context: {principal: 'owner', contextCid: contentCid({source: name})},
});
const occurrence = (name, input) => ({stage: 0, input, task: 0,
  checkedSource: {sourceRef: source(name).sourceRef, requirementCid: cid('1')},
  readTuple: {connection: 'table', resource: 'shared', operation: 'read'},
  physicalBinding: {table: name},
});
const unexpected = () => assert.fail('The Source gate must not write an approval answer');
const authorities = new Map([['reviewer-key', {keyId: 'reviewer-key', reviewerId: 'reviewer'}]]);

function exerciseSources(options, use) {
  const writes = [];
  const journal = {submitResolution: unexpected, persistCheckpoint({body, configurationCid}) {
    const sealed = JSON.parse(moon.checkpointSealBody(JSON.stringify(body)));
    assert.equal(sealed.ok, true, JSON.stringify(sealed));
    writes.push({body, configurationCid});
    return {checkpointCid: JSON.parse(sealed.checkpoint_wire).checkpoint_cid,
      checkpointId: body.checkpoint_id, runId: body.run_id};
  }};
  return withCombinedEffectDecision({ownerPrincipal: 'owner', authorityScopeCid: cid('5'),
    siteKey: 'site', realizationKey: 'realization', environmentCid: cid('6'),
    ...options,
    authorization: {accountConfiguration: configuration('host', 'allow', 'write'),
      ...options.authorization},
  }, authorities, async owner => use({
    writes,
    async decide(occurrence, runId = 'source-run') {
      const gate = await owner.openSourceRead({runId, runDefinitionCid: cid('3'),
        unitId: 'capture', occurrence, declaredResults: ['joined'], continuation: () => '{}', beforeDefer() {}},
      journal, async (_run, _definition, review, continuation) => [
        contentCid(JSON.parse(review)), contentCid(JSON.parse(continuation)),
      ], '2099-01-01T00:00:00.000Z');
      try {return await gate.authorize();}
      finally {gate.close();}
    },
  }));
}

test('distinct occurrences of the same installed Source require distinct Checkpoints on the same Run', async () => {
  await exerciseSources({source: source('shared')}, async ({decide, writes}) => {
    const [left, right] = [occurrence('shared', 0), occurrence('shared', 1)];
    const first = await decide(left), second = await decide(right);
    assert.equal(first.action, 'waiting');
    assert.equal(second.action, 'waiting');
    assert.notEqual(first.checkpoint.checkpointId, second.checkpoint.checkpointId);
    assert.notEqual(first.checkpoint.requiredArtifactCid, second.checkpoint.requiredArtifactCid);
    assert.deepEqual(writes.map(({body}) => [body.run_id, body.kind, body.subject.unit_id]), [
      ['source-run', 'read_access', 'capture'], ['source-run', 'read_access', 'capture'],
    ]);
  });
});

test('the Source gate selects each exact installed account and ignores unused declarations', async () => {
  const decisions = [];
  await exerciseSources({sources: [source('unused', 'deny'), source('right'), source('left')],
    authorization: {answeringAuthorities: ['policy'], decide({subject}) {
      decisions.push([subject.account_id, subject.context_cid]);
      return {decision: 'permit', subject, authority: 'policy'};
    }}}, async ({decide, writes}) => {
    assert.equal((await decide(occurrence('left', 0))).action, 'dispatch');
    assert.equal((await decide(occurrence('right', 1))).action, 'dispatch');
    await assert.rejects(decide(occurrence('unknown', 1)), {code: 'HeldAcquisitionChanged'});
    assert.deepEqual(decisions, ['left', 'right'].map(name => [
      `${name}-account`, source(name).context.contextCid,
    ]));
    assert.deepEqual(writes, []);
  });
});

test('Source Checkpoint identifiers remain bounded for long original Run identifiers', async () => {
  await exerciseSources({source: source('shared')}, async ({decide}) => {
    const selected = occurrence('shared', 0);
    const ids = [];
    for (const suffix of ['a', 'b']) {
      const runId = 'r'.repeat(120) + suffix;
      const decision = await decide(selected, runId);
      assert.equal(decision.action, 'waiting');
      assert.equal(decision.checkpoint.runId, runId);
      assert.match(decision.checkpoint.checkpointId, /^[A-Za-z0-9._:-]{1,128}$/u);
      ids.push(decision.checkpoint.checkpointId);
    }
    assert.notEqual(...ids);
  });
});
