import type {TestContext} from 'node:test';
import type {Route, openHttpsExchangeFixture} from '../../site-node/https-exchange-fixture.mjs';

// The corresponding JS is a frozen support fixture from shared-fixture-source.json.
type ProviderRequest = Readonly<{method: string; target: string}>;
type ProviderResponse = Readonly<{statusCode: number; body: string}>;
type AccountScenario = Readonly<{id: string}>;
type Family<Scenario> = Readonly<{
  root: string;
  scenario: Scenario;
  paths: Readonly<{project: string; home: string; state: string; credentialJournal: string;
    accountPath: string; originalReference: string}>;
  keys: Readonly<{credentialAuthority: Readonly<{privateKeyPath: string; publicKeyPath: string; publicKeyPem: string}>}>;
  resourceHttps: Readonly<{origin: string; caPath: string; caPem: string}>;
  accountConfigurationWire: string;
  providerTokenPath: string;
  https: Pick<Awaited<ReturnType<typeof openHttpsExchangeFixture>>, 'close' | 'seen'>;
  writeProjectInput(name: string, bytes: string): Promise<string>;
}>;
export declare function createInstalledFamilyScenario<Scenario extends AccountScenario>(
  test: Pick<TestContext, 'after'> | undefined,
  options: Readonly<{scratchParent: string; scenario: Scenario; accountConfigurationWire: string; port?: number;
    } & ({maxRequestBytes: number;
      provider: Readonly<{handle(request: ProviderRequest): ProviderResponse | Promise<ProviderResponse>}>}
    | {provider?: never; routes?: readonly Route[]})>,
): Promise<Family<Scenario>>;

export declare function installedFamilyProviderRoute(
  provider: Readonly<{handle(request: ProviderRequest & {body: string; headers?: Record<string, string>}):
    (ProviderResponse & {dropAfterApply?: boolean}) | Promise<ProviderResponse & {dropAfterApply?: boolean}>}>,
  options?: Readonly<{secretPresentation?: 'bearer' | 'kintone-api-token'}>,
): Readonly<{handle(exchange: Readonly<{method: string; path: string; body: string; headers?: Record<string, string>}>):
  Promise<{status: number; body: string; dropAfterApply: boolean}>}>;
