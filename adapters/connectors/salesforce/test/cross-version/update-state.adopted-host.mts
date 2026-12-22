import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {salesforceSourceRealization} from '../adopted-salesforce-source.fixture.mjs';
import {accountConfiguration, owner, secret, serveHost, tokens, type HostInput} from './update-state.mjs';

export async function openAdoptedHost({installation, orgId, tlsRoot}: HostInput & {tlsRoot: string}) {
  const account = Buffer.from(accountConfiguration(orgId));
  const principals = new Set(tokens.values());
  const host = await openInstalledRemoteHttpHost({directory: installation.directory,
    authenticate: header => tokens.get(header?.replace(/^Bearer /u, '') ?? ''),
    resolveSourceSecret: secret,
    resolveEffectSecret: secret,
    authorization: {principal: owner, connection: 'cli', realization: salesforceSourceRealization,
      currentAccount: principal => principals.has(principal) ? account : undefined}});
  return serveHost(host, tlsRoot);
}
