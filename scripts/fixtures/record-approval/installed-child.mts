import assert from 'node:assert/strict';
import fs from 'node:fs';
import {syncBuiltinESMExports} from 'node:module';
import {setTimeout} from 'node:timers/promises';
import {writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {connect} from '@actql/node';
import type {EmbeddedLocalOptions, RunReference} from '@actql/node';
import {runRecordApprovalCommand} from './command.mjs';
import type {ConnectorPhaseOptions} from './command.mjs';
import {salesforceUpdateCase, hubspotUpdateCase, kintoneUpdateCase} from './cases.mjs';
import {observeRecordApprovalDescriptors} from './scoped-fds.fixture.mjs';
import {runRecordUpdateApprovalPhase, recordApprovalReplyLossExpectationFromEnvironment} from './workflow.mjs';
import {workflowWorkObservation, assertRecordWorkflowWork, assertRecordWorkflowSourceWork}
  from '../../../adapters/host-node/fixtures/work-observation.fixture.mjs';

type WorkSelection = NonNullable<Parameters<typeof assertRecordWorkflowWork>[1]>;

const [connectorId, phase, configuration, prefix, state, credential] = process.argv.slice(2);
const signedMock = process.env.ACTQL_RECORD_APPROVAL_SIGNED_MOCK === '1';
const kintoneMock = signedMock && connectorId === 'kintone';
const variant = process.env.ACTQL_RECORD_APPROVAL_MOCK_VARIANT || undefined;
const mockIo = {opens: 0, replacements: 0};
if (signedMock) {
  assert(kintoneMock || connectorId === 'salesforce' || connectorId === 'hubspot');
  // This child observes the actual Mock backing, including the independent
  // before/after query. Only cold Saved read must open no payload at all.
  const target = resolve('mock/data.json');
  const isTarget = (path: fs.PathLike) => resolve(path instanceof URL ? fileURLToPath(path) : path.toString()) === target;
  const {openSync, renameSync} = fs;
  fs.openSync = (path, flags, mode) => {
    const fd = openSync(path, flags, mode);
    if (isTarget(path)) mockIo.opens++;
    return fd;
  };
  fs.renameSync = (from, to) => {
    renameSync(from, to);
    if (isTarget(to)) mockIo.replacements++;
  };
  if (kintoneMock) syncBuiltinESMExports();
}
const replyLossExpectation = recordApprovalReplyLossExpectationFromEnvironment();
const sourceSchemaWire = process.env.ACTQL_RECORD_APPROVAL_SOURCE_SCHEMA;
const createDefinition = {salesforce: salesforceUpdateCase,
  hubspot: hubspotUpdateCase, kintone: kintoneUpdateCase}[connectorId as 'salesforce' | 'hubspot' | 'kintone'];
assert.equal(typeof createDefinition, 'function');
const observation = process.env.ACTQL_RECORD_APPROVAL_MOCK_CONNECTOR === connectorId
  ? workflowWorkObservation({trackOriginal: true}) : undefined;
let originalRef: RunReference | undefined;
let approvedWrites: number | undefined;
let originalCaptureOpens: number | undefined;
const runPhase = ({programs, selection, load, save, ...selected}: ConnectorPhaseOptions<Parameters<typeof createDefinition>[1]>) => {
  approvedWrites = selected.definition?.collection?.expectedWrites;
  const opensBeforeRun = mockIo.opens;
  return runRecordUpdateApprovalPhase({...selected,
    replyLossExpectation,
    requireSignedApproval: signedMock && phase !== 'reject',
    createDefinition: selected.definition === undefined ? () => createDefinition(programs!, selection!) : undefined,
    async load(name) {
      const value = await load(name);
      if (name === 'captured') originalRef = (value as {ref: RunReference}).ref;
      return value;
    },
    async save(name, value) {
      if (name === 'submitted') originalRef = value.ref as RunReference;
      if (kintoneMock && name === 'capture-wait') {
        assert(originalRef);
        assert.deepEqual(value.ref, originalRef);
        assert.equal(value.status, 'waiting_checkpoint');
        // The independent Before query starts after the original Run's Review.
        originalCaptureOpens = mockIo.opens - opensBeforeRun;
        assert(originalCaptureOpens > 0);
      }
      await save(name, value);
    },
    observeClose: observation === undefined && replyLossExpectation === undefined && selected.decision !== 'rejected' ? undefined
      : value => writeFile(`${prefix}.${phase}.close-${value.stage}.json`,
        JSON.stringify({...value, ...(observation === undefined ? {}
          : {workObservation: observation.forOriginal(originalRef!)})}) + '\n', {mode: 0o600, flag: 'wx'}),
  });
};
let outcome: Record<string, unknown> | undefined;
await runRecordApprovalCommand({argv: [phase, configuration, prefix],
  retainProgramInputs: process.env.ACTQL_RECORD_APPROVAL_REMOVE_PROGRAMS === '1',
  fixtureReplyLossExpectation: replyLossExpectation,
  fixtureSourceSchema: sourceSchemaWire === undefined ? undefined : JSON.parse(sourceSchemaWire),
  programDirectory: new URL(`../${connectorId}-approval/`, import.meta.url),
  connect: options => connect(observation === undefined ? options
    : {...(options as EmbeddedLocalOptions), installation: {
      ...(options as EmbeddedLocalOptions).installation, observation: observation.connection}}),
  runPhase, createDefinition,
  log(value) {assert.equal(outcome, undefined); outcome = value;}});
assert.equal(outcome!.publicClientClose, 'returned');
const work = observation?.forOriginal(originalRef!);
if (signedMock) {
  assert(work?.complete);
  assert.equal(work.totals.modelCallStarts, 0);
  assert.equal(mockIo.replacements, phase === 'approve' ? 1 : 0);
  if (phase === 'recover') assert.equal(mockIo.opens, 0);
  if (variant !== undefined) assertRecordWorkflowSourceWork(work, {phase, variant} as WorkSelection);
} else if (work !== undefined) {
  assertRecordWorkflowWork(work, {phase, approvedWrites, variant} as WorkSelection);
}
const roots = credential === undefined ? [state] : [state, credential];
const before = await observeRecordApprovalDescriptors(roots);
assert.deepEqual(before.openPaths, []);
await setTimeout(2000);
const after = await observeRecordApprovalDescriptors(roots);
assert.deepEqual(after.openPaths, []);
console.log(JSON.stringify({...outcome, ...(replyLossExpectation === undefined ? {} : {replyLossExpectation}),
  pid: process.pid, workObservation: work,
  ...(signedMock ? {mockIo, originalCaptureOpens} : {}), descriptors: {before, after}}));
