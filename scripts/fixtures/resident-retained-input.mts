import assert from 'node:assert/strict';
import type {startAdoptedHttpsOutboundSiteGateway} from '../../adapters/host-node/outbound-site-gateway.mjs';

type Gateway = Awaited<ReturnType<typeof startAdoptedHttpsOutboundSiteGateway>>;
type Dispatch = Parameters<Gateway['query']>[0]['dispatch'];
type Owner = ReturnType<typeof import('./resident-retained-issuer.mjs')['residentRetainedIssuer']>;
type Admission = Parameters<Owner['admitRetainedInputPlan']>;
type Plan = ReturnType<Owner['admitRetainedInputPlan']>;
type Saved = Admission[1];
type PlanInput = {dispatch: Dispatch; intent: Admission[0]; current: Admission[2]; limits: Admission[3]};
type TransferInput = {dispatch: Dispatch; plan: Plan};
type CurrentInput = TransferInput & {queryId: string; limits: Admission[3]};
type RetainedInput = {
  plan(input: PlanInput): Promise<Plan>;
  transfer(input: TransferInput): Promise<ReturnType<Owner['admitRetainedInputResult']>>;
  current(input: CurrentInput): Promise<ReturnType<Owner['admitRetainedInputCurrentReply']>>;
};

type Read<Report> = {
  envelope: string;
  admit(saved: Saved): Report;
  receive?(report: Report, saved: Saved): Report | Promise<Report>;
};
type Request = {dispatch: Dispatch; signal?: AbortSignal};
type Exchange = Pick<Gateway, 'exchange'>;
export function exchangeRetainedInput<T>(gateway: Exchange, options: Request &
  ({kind: 'read'; original: Read<T>} | {kind: 'current'; original: Read<T> & {transferEnvelope: string}})): Promise<T>;
export function exchangeRetainedInput<T, U>(gateway: Exchange, options: Request &
  {kind: 'transfer'; original: Omit<Read<T>, 'receive'> & {receive(report: T, saved: Saved): U | Promise<U>}}): Promise<U>;
export function exchangeRetainedInput<T, U>(gateway: Exchange, {kind, dispatch, signal, original}: Request & {
  kind: 'read' | 'current' | 'transfer';
  original: Omit<Read<T>, 'receive'> & {transferEnvelope?: string; receive?(report: T, saved: Saved): U | Promise<U>};
}): Promise<T | U> {
  const text = (s: unknown) => typeof s === 'string' && s.length > 0;
  if (dispatch === undefined || !text(original?.envelope) || typeof original.admit !== 'function' ||
      (kind === 'current' && !text(original.transferEnvelope)) ||
      ((kind === 'transfer' || original.receive !== undefined) && typeof original.receive !== 'function')) {
    const code = 'InvalidOutboundRetainedInput' + ({read: 'Plan', transfer: 'Transfer', current: 'Current'})[kind];
    throw Object.assign(new Error(code), {code});
  }
  const {admit, receive, envelope, transferEnvelope} = original;
  return gateway.exchange<T | U>({dispatch, signal}, () => ({
    kind, envelope, transfer: transferEnvelope, admission: admit, receiveOriginalOutput: receive,
    admit(_body, save, borrow) {
      const saved = save();
      const report = admit(saved);
      return async () => {
        if (receive === undefined) return {answer: report};
        const release = borrow(saved.cid);
        if (release === undefined) throw new Error('OutboundObservationRetry');
        try { return {answer: await receive(report, saved)}; }
        finally { release(); }
      };
    },
  }));
}

// Keep handles in the issuing Run Host. Only exact poll and report wires
// cross the transport, and a failed durable write must leave the poll pending.
export function residentRetainedInput(owner: Owner,
  gateway: () => Pick<Gateway, 'exchange'>,
  identity: (dispatch: Dispatch) => string,
  save: (operation: string, saved: Saved) => void): RetainedInput {
  const check = (dispatch: Dispatch, original: Saved) => {
    assert.equal(JSON.parse(original.wire).dispatch_request_cid, identity(dispatch),
      'OutboundRetainedInputDispatchMismatch');
  };
  return {
    plan({dispatch, intent, current, limits}) {
      check(dispatch, owner.retainedInputIntentFacts(intent));
      return exchangeRetainedInput(gateway(), {kind: 'read', dispatch, original: {
        envelope: owner.retainedInputPlanEnvelope(intent),
        admit: saved => owner.admitRetainedInputPlan(intent, saved, current, limits),
        receive(plan, saved) { save('retained-plan', saved); return plan; },
      }});
    },
    transfer({dispatch, plan}) {
      check(dispatch, owner.retainedInputPlanFacts(plan));
      return exchangeRetainedInput(gateway(), {kind: 'transfer', dispatch, original: {
        envelope: owner.retainedInputTransferEnvelope(plan),
        admit: saved => owner.admitRetainedInputResult(plan, saved),
        receive(result, saved) { save('retained-transfer', saved); return result; },
      }});
    },
    current({dispatch, plan, queryId, limits}) {
      check(dispatch, owner.retainedInputPlanFacts(plan));
      const query = owner.prepareRetainedInputCurrentQuery(plan, queryId);
      return exchangeRetainedInput(gateway(), {kind: 'current', dispatch, original: {
        envelope: owner.retainedInputCurrentEnvelope(query),
        transferEnvelope: owner.retainedInputTransferEnvelope(plan),
        admit: saved => owner.admitRetainedInputCurrentReply(query, saved, limits),
        receive(reply, saved) { save('retained-current', saved); return reply; },
      }});
    },
  };
}
