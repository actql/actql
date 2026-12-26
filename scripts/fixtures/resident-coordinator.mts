import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {closeSync, existsSync, fsyncSync, mkdirSync, openSync, readFileSync, renameSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';

type Observation = Readonly<{body: string; binding: Readonly<{siteKey: string; siteGeneration: number}>}>;
type Output = Readonly<{intentCid: string; expectedResultDefinitionCid: string}>;
const limits = {maxChunks: 8, maxManifestBytes: 65_536, maxReferencedBytes: 1_048_576n};

type DispatchPort<Request, Durable, Journal, Record, Admission, Response, Transition> = {
  dispatchCid(request: Request): string;
  dispatchJson(request: Request): string;
  dispatchRoute(request: Request): readonly string[];
  createJournal(authority: string): Journal;
  prepareIntent(journal: Journal, request: Request): Admission;
  deliveryEnvelopeJson(request: Request, body: string): string;
  admissionDurableJson(admission: Admission): string;
  admitDurableJson(body: string): Durable;
  durableDispatchCid(durable: Durable): string;
  durableRequest(durable: Durable): Request;
  restoreDurable(journal: Journal, durable: Durable): Record;
  admitResponseJson(body: string, request: Request, status: boolean): Response;
  prepareResponseObservation(record: Record, response: Response): Transition;
  transitionIsReplay(transition: Transition): boolean;
  responseDurableJson(durable: Durable, transition: Transition, response: Response): string;
  canRetireCancellationDelivery(record: Record): boolean;
  canRetireReleaseDelivery(record: Record): boolean;
};

type OutputPort<Durable, Journal, Plan, OutputDurable, OutputRecord, OutputTransition, Payload> = {
  admitCheckedOutputPlan(durable: Durable, poll: string, plan: string, result: string, bounds: typeof limits): Plan;
  checkedOutputIntentCid(plan: Plan): string;
  outputAdmissionDurableJson(plan: Plan): string;
  admitDurableOutputJson(wire: string, durable: Durable, result: string, bounds: typeof limits): OutputDurable;
  restoreDurableOutput(journal: Journal, durable: OutputDurable): OutputRecord;
  outputTransferRequestCid(durable: OutputDurable): string;
  payloadRequestFromOutput(durable: OutputDurable): Payload;
  payloadRequestCid(payload: Payload): string;
  outputRecordStatus(record: OutputRecord): readonly string[];
  prepareOutputSuccessJson(record: OutputRecord, body: string): OutputTransition;
  outputTransitionDurableJson(durable: OutputDurable, transition: OutputTransition): string;
  outputReportAckJson(record: OutputRecord, body: string): string;
};

// Persist exact wires only. The caller supplies the same common protocol
// owner when admitting an initial dispatch and restoring it after a restart.
export function residentCoordinator<Request, Durable, Journal, Record, Admission, Response, Transition,
  Plan, OutputDurable, OutputRecord, OutputTransition, Payload>(
  core: DispatchPort<Request, Durable, Journal, Record, Admission, Response, Transition> &
    (OutputPort<Durable, Journal, Plan, OutputDurable, OutputRecord, OutputTransition, Payload> | {admitDurableOutputJson?: never}),
  directory: string, authority: string,
) {
  const outputOwner = () => {
    assert(core.admitDurableOutputJson, 'resident output owner required');
    return core;
  };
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
    const owner = outputOwner();
    const current = dispatch(cid);
    const path = file(expected.intentCid);
    const wire = readFileSync(path, 'utf8');
    const durable = owner.admitDurableOutputJson(wire, current.durable, expected.expectedResultDefinitionCid, limits);
    const record = owner.restoreDurableOutput(current.journal, durable);
    return {path, wire, durable, record};
  };
  return Object.freeze({
    accept(request: Request, offered?: string) {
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
      const owner = outputOwner();
      const current = dispatch(cid);
      const original = owner.admitCheckedOutputPlan(current.durable, poll, plan, expectedResultDefinitionCid, limits);
      const intentCid = owner.checkedOutputIntentCid(original);
      const expected = {intentCid, expectedResultDefinitionCid};
      const wire = owner.outputAdmissionDurableJson(original);
      const admitted = owner.admitDurableOutputJson(wire, current.durable, expectedResultDefinitionCid, limits);
      if (!existsSync(file(intentCid))) save(file(intentCid), wire);
      else {
        const prior = output(cid, expected).durable;
        assert.equal(owner.outputTransferRequestCid(prior), owner.outputTransferRequestCid(admitted));
        assert.equal(owner.payloadRequestCid(owner.payloadRequestFromOutput(prior)),
          owner.payloadRequestCid(owner.payloadRequestFromOutput(admitted)));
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
        const owner = outputOwner();
        assert.equal(hint.intent_cid, expected.intentCid);
        const saved = output(cid, expected);
        let current = saved.record;
        if (owner.outputRecordStatus(current)[1] !== '2') {
          const transition = owner.prepareOutputSuccessJson(current, body);
          const next = owner.outputTransitionDurableJson(saved.durable, transition);
          save(saved.path, next);
          current = output(cid, expected).record;
        }
        return {outputAckWire: owner.outputReportAckJson(current, body)};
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
        canRetireReleaseDelivery: () => core.canRetireReleaseDelivery(dispatch(cid).record),
      };
    },
  });
}
