import {remoteBundleControl} from '../../host-common/remote-bundle-control.mjs';
import {remoteCredentialControl} from '../../host-common/remote-credential-control.mjs';
import {remoteSiteControl} from '../../host-common/remote-site-control.mjs';
import {remoteTransferControl} from '../../host-common/remote-transfer-control.mjs';
import {siteControl} from '../../host-common/site-control.mjs';

type Bindings = Parameters<typeof remoteBundleControl>[0] &
  Parameters<typeof remoteCredentialControl>[0] &
  Parameters<typeof remoteSiteControl>[0] & Parameters<typeof remoteTransferControl>[0] &
  Parameters<typeof siteControl>[0];

const moon: Bindings = await import(new URL(
  '../../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
  import.meta.url,
).href);

export const remoteSiteFixtureControl: Readonly<{
  remoteBundleControl: ReturnType<typeof remoteBundleControl>;
  remoteCredentialControl: ReturnType<typeof remoteCredentialControl>;
  remoteSiteControl: ReturnType<typeof remoteSiteControl>;
  remoteTransferControl: ReturnType<typeof remoteTransferControl>;
  siteControl: ReturnType<typeof siteControl>;
}> = {
  remoteBundleControl: remoteBundleControl(moon),
  remoteCredentialControl: remoteCredentialControl(moon),
  remoteSiteControl: remoteSiteControl(moon),
  remoteTransferControl: remoteTransferControl(moon),
  siteControl: siteControl(moon),
};
