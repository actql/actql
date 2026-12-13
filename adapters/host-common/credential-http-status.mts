import {acceptedCredentialHttpStatus} from '@actql/client-wire';

export function acceptedCredentialResponse(
  response: Readonly<{accepted: boolean; statusCode: number | undefined}>,
  requestedRange = false,
): boolean {
  return acceptedCredentialHttpStatus(response.accepted, () => response.statusCode, requestedRange);
}
