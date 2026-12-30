// Read-only static compiler projection through the existing wire validator.
import type {Client} from '../index.mjs';
import type {WireConnection, WireStaticExplanationView} from '@actql/client-wire';

interface StaticProducer {
  readonly receipt: unknown;
  body?: unknown;
}
interface StaticPreparation {
  assertSourceSnapshotCurrent(receipt: unknown): void;
  captureSourceSnapshot(receipt: unknown, original: unknown,
    snapshot: (value: unknown, observe?: Parameters<typeof snapshotClientRequest>[1]) => unknown): unknown;
  bindSourceSnapshot(receipt: unknown, body: unknown): unknown;
}
import {planIdentityMatches} from './client-observation.generated.mjs';
import {captureResponse, freezeInput} from './data.mjs';
import {fail} from './errors.mjs';
import {snapshotClientRequest, validClientBody, validWireEffectfulStaticPlanViewShape,
  validWirePlanViewShape, validWireStaticExplanationViewShape, validStaticExplanationBinding,
  withinResultDescriptionLimits} from '@actql/client-wire';

export function createStaticExplanation(connection: WireConnection,
  exchange: (operation: 'static-explanation', body: Record<string, unknown>, signal?: AbortSignal,
    submitContext?: undefined, cancellationContext?: undefined, producer?: StaticProducer) => Promise<unknown>,
  responseValue: (response: unknown) => unknown | Promise<unknown>,
  withStaticPreparation: <T>(kind: 'aql' | 'program', input: unknown, options: unknown,
    read: (producer?: StaticProducer) => Promise<T>) => Promise<T>,
  sourcePreparation?: StaticPreparation): Client['explain'] {
  return (input, originalOptions) => withStaticPreparation(
      typeof input === 'string' ? 'aql' : 'program', input, originalOptions, async producer => {
      const options = originalOptions === undefined ? {} : originalOptions;
      const kind = options.kind ?? (typeof input === 'string' ? 'aql' : 'program');
      const original = {kind,
        input: kind === 'aql' ? {text: input, format: options.format ?? 'aql-text',
          ...(options.parameterDeclarations === undefined ? {} :
            {parameterDeclarations: options.parameterDeclarations})} : input,
        parameters: options.parameters ?? null,
        maxWireBytes: options.maxWireBytes ?? 65536,
        maxNodes: options.maxNodes ?? 10000, maxDepth: options.maxDepth ?? 64};
      let captured: unknown;
      const snapshot = (value: unknown, observe?: Parameters<typeof snapshotClientRequest>[1]) => {
        if (value !== original || captured !== undefined) fail('InvalidHostSourceSnapshot');
        return captured = snapshotClientRequest(value, observe);
      };
      if (producer !== undefined) sourcePreparation!.assertSourceSnapshotCurrent(producer.receipt);
      const value = producer === undefined ? snapshot(original)
        : sourcePreparation!.captureSourceSnapshot(producer.receipt, original, snapshot);
      if (captured === undefined || value !== captured) fail('InvalidHostSourceSnapshot');
      if (producer !== undefined) sourcePreparation!.assertSourceSnapshotCurrent(producer.receipt);
      // This is the original unchecked JSON snapshot; the wire guard below
      // still admits the complete actual body before any exchange.
      const body = freezeInput(captured) as Record<string, unknown> & Parameters<typeof withinResultDescriptionLimits>[1];
      if (producer !== undefined) {
        sourcePreparation!.bindSourceSnapshot(producer.receipt, body);
        producer.body = body;
      }
      if (!validClientBody('static-explanation', {connection, ...body})) {
        fail('InvalidClientStaticExplanationRequest');
      }
      const response = await exchange('static-explanation', body, options.signal, undefined, undefined, producer);
      const view: unknown = captureResponse(await responseValue(response));
      if (!withinResultDescriptionLimits(view, body) || !validWireStaticExplanationViewShape(view)) {
        fail('InvalidClientHostStaticExplanationView');
      }
      const plan = (view as WireStaticExplanationView).plan;
      const effectful = validWireEffectfulStaticPlanViewShape(plan);
      if (!effectful && !validWirePlanViewShape(plan)) fail('InvalidClientHostPlanView');
      if (!planIdentityMatches(plan)) fail('InvalidClientHostPlanView');
      if (!validStaticExplanationBinding(view as WireStaticExplanationView)) {
        fail('InvalidClientHostStaticExplanationView');
      }
      return freezeInput(view) as WireStaticExplanationView;
    });
}
