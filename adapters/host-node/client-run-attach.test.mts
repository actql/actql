import assert from 'node:assert/strict';
import test from 'node:test';
import {installNodeClientRunAttach} from './client-run-attach.mjs';

const scope = `sha256:${'a'.repeat(64)}`;
const ref = {namespaceId: 'namespace-a', authorityScopeCid: scope,
  runDefinitionCid: `sha256:${'b'.repeat(64)}`};
const requestControl = {clientRequestAdmitRecord() {}};
const publicationControl = {admit() {}};
const request = {principalId: 'principal-a', connection: {mode: 'local'}, ref};

type Installation = Parameters<typeof installNodeClientRunAttach<typeof request.connection,
  typeof requestControl, typeof publicationControl, {identity: string}>>[0];

test('attach denies foreign scope, absent Run and current policy revocation',
  async () => {
    let reads = 0;
    const journal: Installation['journal'] = {lookupRunDefinition() {
      reads++;
      return {ref, durability: 'durable', revision: 0,
        runDefinition: {identity: ref.runDefinitionCid}};
    }};
    const install = (authorizedScope: Installation['authorizedScope'], authorizeRun: Installation['authorizeRun'] = () => true) =>
      installNodeClientRunAttach({journal, requestControl,
        publicationControl, authorizedScope, authorizeRun});
    await assert.rejects(install(() => ({namespaceId: 'namespace-b',
      authorityScopeCid: scope}))(request),
    {code: 'ClientRunAttachDenied'});
    assert.equal(reads, 0);
    await assert.rejects(install(() => ({namespaceId: 'namespace-a',
      authorityScopeCid: scope}), () => false)(request),
    {code: 'ClientRunAttachDenied'});
    assert.equal(reads, 1);
    const absent = installNodeClientRunAttach({
      journal: {lookupRunDefinition: () => undefined}, requestControl,
      publicationControl,
      authorizedScope: () => ({namespaceId: 'namespace-a',
        authorityScopeCid: scope}),
      authorizeRun: () => assert.fail('absent Run reached policy'),
    });
    await assert.rejects(absent(request), {code: 'ClientRunAttachDenied'});
  });

test('attach returns only the original Run reference and durability',
  async () => {
    const definition = {identity: ref.runDefinitionCid};
    const attached = installNodeClientRunAttach({
      journal: {lookupRunDefinition: () => ({ref,
        durability: 'durable', revision: 4, runDefinition: definition})},
      requestControl, publicationControl,
      authorizedScope: () => ({namespaceId: 'namespace-a',
        authorityScopeCid: scope}),
      authorizeRun: ({runDefinition}) => runDefinition === definition,
    });
    assert.deepEqual(await attached(request),
      {ref, durability: 'durable', revision: 4});
  });

test('attach reports an unsupported original only after Run authorization', async () => {
  const definition = {identity: ref.runDefinitionCid};
  let reads = 0;
  let authorized = false;
  const corrupt = Object.assign(new Error('ClientRequestJournalCorrupt'), {code: 'ClientRequestJournalCorrupt'});
  let readable = true;
  const decisions: string[] = [];
  const attached = installNodeClientRunAttach({
    journal: {lookupRunDefinition() {
      reads++;
      if (!readable) throw corrupt;
      return {ref, durability: 'durable', revision: 4, runDefinition: definition,
        operationUnavailable: true};
    }},
    requestControl, publicationControl,
    authorizedScope: () => ({namespaceId: ref.namespaceId, authorityScopeCid: scope}),
    async authorizeRun({runDefinition}) {
      assert.equal(runDefinition, definition);
      decisions.push(authorized ? 'allow' : 'deny');
      return authorized;
    },
  });
  await assert.rejects(attached(request), {code: 'ClientRunAttachDenied'});
  authorized = true;
  await assert.rejects(attached(request), {code: 'ClientOperationUnavailable'});
  readable = false;
  await assert.rejects(attached(request), {code: 'ClientRequestJournalCorrupt'});
  assert.equal(reads, 3);
  assert.deepEqual(decisions, ['deny', 'allow']);
});
