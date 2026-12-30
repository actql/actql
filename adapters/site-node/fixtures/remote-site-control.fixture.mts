import {remoteSiteControl} from '../../host-common/remote-site-control.mjs';
import {remoteTransferControl} from '../../host-common/remote-transfer-control.mjs';

declare const coreBrand: unique symbol;
type CoreHandle<Kind extends string> = Readonly<{[coreBrand]: Kind}>;
type SiteHandle = CoreHandle<'Site'>;
type HoldingHandle = CoreHandle<'SiteHolding'>;
type SiteHoldingRestoration = CoreHandle<'SiteHoldingRestoration'>;
type Optional<Value> = Value | null | undefined;

type SiteConfiguration = Readonly<{
  key: string;
  generation: number;
  runtimeRevision: string;
  maxConcurrentOperations: number;
  maxConcurrentTransfers: number;
  maxRetainedBytes: bigint;
  maxExecutionBytes: bigint;
}>;

export type SiteBindings = {
  strategySiteCreate(key: string, generation: number, runtimeRevision: string,
    maxConcurrentOperations: number, maxConcurrentTransfers: number,
    maxRetainedBytes: bigint, maxExecutionBytes: bigint): Optional<SiteHandle>;
  strategySitePrepareHoldingRestoration(site: SiteHandle, bytes: bigint): Optional<SiteHoldingRestoration>;
  strategySiteAcquireRestoredHolding(restoration: SiteHoldingRestoration): Optional<HoldingHandle>;
  strategySiteRetainHolding(site: SiteHandle, bytes: bigint): Optional<HoldingHandle>;
  strategySiteReleaseHolding(holding: HoldingHandle): boolean;
  strategySiteRevoke(site: SiteHandle): void;
  strategySiteStatus(site: SiteHandle): readonly bigint[];
};

type Bindings = Parameters<typeof remoteSiteControl>[0] & Parameters<typeof remoteTransferControl>[0] &
  Pick<SiteBindings, 'strategySiteCreate'>;

const moon: Bindings = await import(new URL(
  '../../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
  import.meta.url,
).href);

function createSite(configuration: SiteConfiguration) {
  return moon.strategySiteCreate(configuration.key, configuration.generation,
    configuration.runtimeRevision, configuration.maxConcurrentOperations,
    configuration.maxConcurrentTransfers, configuration.maxRetainedBytes, configuration.maxExecutionBytes);
}

export const remoteSiteFixtureControl: Readonly<{
  remoteSiteControl: ReturnType<typeof remoteSiteControl>;
  remoteTransferControl: ReturnType<typeof remoteTransferControl>;
  siteControl: Readonly<{create: typeof createSite}>;
}> = {
  remoteSiteControl: remoteSiteControl(moon),
  remoteTransferControl: remoteTransferControl(moon),
  siteControl: {create: createSite},
};
