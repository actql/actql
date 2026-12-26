// The public-check fixture adds Source facts to the supplied Host policy.
// This is fixture DATA, never a runtime admission or permission replacement.
import {contentCid} from '../../../scripts/fixtures/configuration-wire.mjs';

type FixtureEnvironment = Record<string, unknown> & {evidence_bundle_cid?: string};

export function clientCheckSourceEnvironment(original: FixtureEnvironment, hostEnvironmentWire: string) {
  const base: Readonly<{host_policy_profile?: unknown}> = JSON.parse(hostEnvironmentWire);
  const environment: FixtureEnvironment = {...original, host_policy_profile:base.host_policy_profile};
  delete environment.evidence_bundle_cid;
  environment.evidence_bundle_cid = contentCid(environment);
  return environment;
}
