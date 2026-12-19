import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {closeSync, existsSync, fsyncSync, mkdirSync, openSync, readFileSync, renameSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
import type * as Coordinator from '../../packages/coordinator-core/index.mjs';

type Observation = Readonly<{body: string; binding: Readonly<{siteKey: string; siteGeneration: number}>}>;
type Output = Readonly<{intentCid: string; expectedResultDefinitionCid: string}>;
const limits = {maxChunks: 8, maxManifestBytes: 65_536, maxReferencedBytes: 1_048_576n};

// A process fixture for the existing common Coordinator. The files contain
// only its exact admitted wires. All restoration and transitions go through
// the same ABI as the packed Coordinator.
export function residentCoordinator(core: typeof Coordinator, directory: string, authority: string) {
  mkdirSync(directory, {recursive: true});
  const file = (cid: string) => {
    assert.match(cid, /^sha256:[a-f0-9]{64}$/u);
    return join(directory, cid.slice(7));
  };
  const save = (destination: string, wire: string) => {
    const candidate = `${destination}.${randomUUID()}.next`;
    const fd = openSync(candidate, 'wx', 0o600);
    try {
      writeFileSync(fd, wire);
      fsyncSync(fd);
    } finally {
      closeSync(fd);
    }
    renameSync(candidate, destination);
    const directoryFd = openSync(directory, 'r');
    try { fsyncSync(directoryFd); } finally { closeSync(directoryFd); }
  };
  type DispatchFixture = {wire: string; delivery?: string};
  const readDispatch = (cid: string): DispatchFixture => JSON.parse(readFileSync(file(cid), 'utf8'));
  const saveDispatch = (cid: string, value: DispatchFixture) => save(file(cid), JSON.stringify(value));
  const dispatchWire = (cid: string) => readDispatch(cid).wire;
  const dispatch = (cid: string) => {
    const durable = core.admitDurableJson(dispatchWire(cid));
    assert.equal(core.durableDispatchCid(durable), cid);
    const request = core.durableRequest(durable);
    const journal = core.createJournal(authority);
    const record = core.restoreDurable(journal, durable);
    return {durable, request, journal, record};
  };
  const output = (cid: string, expected: Output) => {
    const current = dispatch(cid);
    const path = file(expected.intentCid);
    const wire = readFileSync(path, 'utf8');
    const durable = core.admitDurableOutputJson(wire, current.durable, expected.expectedResultDefinitionCid, limits);
    const record = core.restoreDurableOutput(current.journal, durable);
    return {path, wire, durable, record};
  };
  return Object.freeze({
    accept(request: Coordinator.DispatchRequest, offered?: string) {
      const cid = core.dispatchCid(request);
      const delivery = offered === undefined ? undefined : core.deliveryEnvelopeJson(request, offered);
      if (existsSync(file(cid))) {
        assert.equal(core.dispatchJson(dispatch(cid).request), core.dispatchJson(request));
        if (delivery !== undefined) {
          const original = readDispatch(cid);
          if (original.delivery === undefined) saveDispatch(cid, {...original, delivery});
          else assert.equal(original.delivery, delivery);
        }
        return;
      }
      const admission = core.prepareIntent(core.createJournal(authority), request);
      const wire = core.admissionDurableJson(admission);
      assert.equal(core.durableDispatchCid(core.admitDurableJson(wire)), cid);
      saveDispatch(cid, {wire, delivery});
    },
    delivery: (cid: string) => readDispatch(cid).delivery,
    readAcceptedDelivery: readDispatch,
    acceptOutput(cid: string, poll: string, plan: string, expectedResultDefinitionCid: string): Output {
      const current = dispatch(cid);
      const original = core.admitCheckedOutputPlan(current.durable, poll, plan, expectedResultDefinitionCid, limits);
      const intentCid = core.checkedOutputIntentCid(original);
      const expected = {intentCid, expectedResultDefinitionCid};
      const wire = core.outputAdmissionDurableJson(original);
      const admitted = core.admitDurableOutputJson(wire, current.durable, expectedResultDefinitionCid, limits);
      if (!existsSync(file(intentCid))) save(file(intentCid), wire);
      else {
        const prior = output(cid, expected).durable;
        assert.equal(core.outputTransferRequestCid(prior), core.outputTransferRequestCid(admitted));
        assert.equal(core.payloadRequestCid(core.payloadRequestFromOutput(prior)),
          core.payloadRequestCid(core.payloadRequestFromOutput(admitted)));
      }
      return expected;
    },
    dispatchWire,
    dispatch,
    outputWire(cid: string, expected: Output) { return output(cid, expected).wire; },
    observe({body, binding}: Observation, expected?: Output) {
      const hint = JSON.parse(body);
      const cid: string = hint.dispatch_request_cid;
      const original = dispatch(cid);
      const [, siteKey, generation] = core.dispatchRoute(original.request);
      assert.equal(siteKey, binding.siteKey);
      assert.equal(Number(generation), binding.siteGeneration);
      if (expected !== undefined) {
        assert.equal(hint.intent_cid, expected.intentCid);
        const saved = output(cid, expected);
        let current = saved.record;
        if (core.outputRecordStatus(current)[1] !== '2') {
          const transition = core.prepareOutputSuccessJson(current, body);
          const next = core.outputTransitionDurableJson(saved.durable, transition);
          save(saved.path, next);
          current = output(cid, expected).record;
        }
        return {outputAckWire: core.outputReportAckJson(current, body)};
      }
      const response = core.admitResponseJson(body, original.request,
        hint.version === 'actql-remote-dispatch-status/0.1');
      const transition = core.prepareResponseObservation(original.record, response);
      if (!core.transitionIsReplay(transition)) {
        const next = core.responseDurableJson(original.durable, transition, response);
        core.admitDurableJson(next);
        saveDispatch(cid, {...readDispatch(cid), wire: next});
      }
      return {
        canRetireCancellationDelivery: () => core.canRetireCancellationDelivery(dispatch(cid).record),
        canRetireReleaseDelivery() {
          const state = core.recordStateCodes(dispatch(cid).record);
          return state[5] === '2' && state[6] === '0' && state[7] === '0';
        },
      };
    },
  });
}
