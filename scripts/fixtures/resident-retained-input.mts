import assert from 'node:assert/strict';
import type {startAdoptedHttpsOutboundSiteGateway} from '../../adapters/host-node/outbound-site-gateway.mjs';

type Gateway = Awaited<ReturnType<typeof startAdoptedHttpsOutboundSiteGateway>>;
type Dispatch = Parameters<Gateway['retainedPlan']>[0]['dispatch'];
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

// Keep handles in the issuing Run Host. Only exact poll and report wires
// cross the transport, and a failed durable write must leave the poll pending.
export function residentRetainedInput(owner: Owner,
  gateway: () => Pick<Gateway, 'retainedPlan' | 'retainedTransfer' | 'retainedCurrent'>,
  identity: (dispatch: Dispatch) => string,
  save: (operation: string, saved: Saved) => void): RetainedInput {
  const check = (dispatch: Dispatch, original: Saved) => {
    assert.equal(JSON.parse(original.wire).dispatch_request_cid, identity(dispatch),
      'OutboundRetainedInputDispatchMismatch');
  };
  return {
    plan({dispatch, intent, current, limits}) {
      check(dispatch, owner.retainedInputIntentFacts(intent));
      return gateway().retainedPlan({dispatch, original: {
        envelope: owner.retainedInputPlanEnvelope(intent),
        admit: saved => owner.admitRetainedInputPlan(intent, saved, current, limits),
        receive(plan, saved) { save('retained-plan', saved); return plan; },
      }});
    },
    transfer({dispatch, plan}) {
      check(dispatch, owner.retainedInputPlanFacts(plan));
      return gateway().retainedTransfer({dispatch, original: {
        envelope: owner.retainedInputTransferEnvelope(plan),
        admit: saved => owner.admitRetainedInputResult(plan, saved),
        receive(result, saved) { save('retained-transfer', saved); return result; },
      }});
    },
    current({dispatch, plan, queryId, limits}) {
      check(dispatch, owner.retainedInputPlanFacts(plan));
      const query = owner.prepareRetainedInputCurrentQuery(plan, queryId);
      return gateway().retainedCurrent({dispatch, original: {
        envelope: owner.retainedInputCurrentEnvelope(query),
        transferEnvelope: owner.retainedInputTransferEnvelope(plan),
        admit: saved => owner.admitRetainedInputCurrentReply(query, saved, limits),
        receive(reply, saved) { save('retained-current', saved); return reply; },
      }});
    },
  };
}
