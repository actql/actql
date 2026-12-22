// This module runs only in the pinned previous checkout created by
// run-cross-version. It uses the previous checkout's actual Host export.
import {execFile} from 'node:child_process';
import {fileURLToPath} from 'node:url';
import {accountConfiguration, owner, secret, serveHost, tokens, type HostInput} from './update-state.mjs';

// The Host's Checkpoint authorization over `keys`. Approvals do not expire
// within any test's lifetime. On Embedded Local (`local`), the reviewer is
// the local owner.
export const hostAuthorization = (orgId: string, keys: HostInput['keys'], {local = false} = {}) => ({
  accountConfiguration: accountConfiguration(orgId),
  reviewers: [{keyId: 'reviewer-key', reviewerId: 'reviewer',
    principalId: local ? owner : 'reviewer-principal',
    publicKey: keys.reviewerPublic}],
  reviewReaders: [local ? owner : 'reviewer-principal'],
  hostKey: {keyId: 'host-key', privateKey: keys.hostPrivate},
  leaseMs: 10_000, resumeAfterAnswer: false,
  checkpointTtlMs: 100 * 365 * 24 * 60 * 60 * 1000});

export async function openPreviousHost({installation, orgId, keys}: HostInput) {
  const entry = new URL('../../../../host-node/embedded-local.mjs', import.meta.url);
  const {openInstalledRemoteHttpHost} = await import(entry.href);
  if (typeof openInstalledRemoteHttpHost !== 'function') {
    throw new Error('Previous checkout is missing its installed HTTPS Host');
  }
  return openInstalledRemoteHttpHost({directory: installation.directory,
    authenticate: (header: string | undefined) => tokens.get(header?.replace(/^Bearer /u, '') ?? ''),
    sourceProfilePath: installation.sourceProfilePath,
    resolveSourceSecret: secret,
    effectProfilePath: installation.effectProfilePath,
    resolveEffectSecret: secret,
    authorization: hostAuthorization(orgId, keys)});
}

export async function openPreviousHttpsHost({tlsRoot, ...input}: HostInput & {tlsRoot: string}) {
  return serveHost(await openPreviousHost(input), tlsRoot);
}

// Start a Host in a child process over an installation. The child resumes
// approved Runs at start; the caller kills it.
export function startHostProcess({installation, orgId, keys}: HostInput) {
  const config = JSON.stringify({installation, orgId, keys});
  const child = execFile(process.execPath, [fileURLToPath(new URL(
    './update-state.host-child.mjs', import.meta.url))],
  {env: {...process.env, ACTQL_CROSS_VERSION_HOST: config}});
  child.stdout?.resume();
  child.stderr?.resume();
  return child;
}
