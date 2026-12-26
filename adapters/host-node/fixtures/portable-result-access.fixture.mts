import {createHash} from 'node:crypto';
import {deliverAuthorizedResult, describeAuthorizedResult, inspectAuthorizedDeliveryAttempt,
  installResultAccessAuthority, installResultAccessService} from '../../host-common/result-access.mjs';
import type {Handler} from '../in-process-client.fixture.mjs';
import type {NodeResultDelivery} from '../in-process-result.mjs';

export {deliverAuthorizedResult, installResultAccessAuthority};

const exactKeys = (value: unknown, keys: readonly string[]) => value !== null &&
  typeof value === 'object' && !Array.isArray(value) &&
  Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');

export function installNodeResultAccessService(
  configuration: Omit<Parameters<typeof installResultAccessService>[0], 'createDigest'>,
) {
  if (!exactKeys(configuration, [
    'store', 'control', 'authority', 'now', 'limits', 'frameLimits',
    ...(Object.hasOwn(configuration ?? {}, 'readWorkspace') ? ['readWorkspace'] : []),
  ])) {
    throw new TypeError('InvalidNodeResultAccessService');
  }
  return installResultAccessService({
    ...configuration,
    createDigest() {
      const hash = createHash('sha256');
      return Object.freeze({
        update: bytes => hash.update(bytes),
        finish: () => hash.digest('hex'),
      });
    },
  });
}

export function bindNodeResultDelivery(service: Parameters<typeof deliverAuthorizedResult>[0]): NodeResultDelivery {
  return (request, sink, signal) => deliverAuthorizedResult(service, request, sink, signal);
}

export function bindNodeResultAccess(service: Parameters<typeof deliverAuthorizedResult>[0]) {
  const deliveryAttempt: Handler<'delivery-attempt'> = ({ref, principalId, resultName, attemptId}) =>
    inspectAuthorizedDeliveryAttempt(service, {indexKey: ref, principalId, purpose: 'download',
      resultName, attemptId});
  const describeResult: (request: Parameters<typeof describeAuthorizedResult>[1],
    signal?: AbortSignal) => ReturnType<typeof describeAuthorizedResult> =
    (request, signal) => describeAuthorizedResult(service, request, signal);
  return Object.freeze({deliveryAttempt, describeResult, deliverResult: bindNodeResultDelivery(service)});
}
