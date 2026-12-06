import type {WireClientProfile} from '../../packages/client-wire/index.js';
import type {HostInstallation} from './in-process-client.mjs';

type Negotiation = Parameters<HostInstallation['negotiate']>[0];
type ProfileRuntime = Readonly<{
  clientNodeInstalledHostProfile(remote: boolean, scopeRef: string, workspace: string,
    debugOperations: boolean): string;
}>;

export function bindNodeHostNegotiation(moon: unknown, scopeRef: string, mode: 'local' | 'remote',
    debugOperations: boolean, limits: WireClientProfile['limits'],
    issueEpoch: (request: Negotiation) => Promise<WireClientProfile['submissionEpoch']>) {
  const runtime = moon as ProfileRuntime;
  return async (request: Negotiation): Promise<WireClientProfile> => {
    const submissionEpoch = await issueEpoch(request);
    const profile = JSON.parse(runtime.clientNodeInstalledHostProfile(mode === 'remote', scopeRef,
      request.connection.workspaceId ?? '', debugOperations)) as object;
    return {...profile, limits, ...(submissionEpoch === undefined ? {} : {submissionEpoch})} as WireClientProfile;
  };
}
