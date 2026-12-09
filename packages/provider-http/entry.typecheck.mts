import {createInstalledHttpChatRegistration,
  type HttpChatRegistrationOptions, type HttpChatMaterialsRegistrationOptions,
  type ModelProviderRegistration} from '@actql/provider-http';
import type {HostInstallation} from '../local-node/index.js';

declare const options: HttpChatRegistrationOptions;
const registration: ModelProviderRegistration = createInstalledHttpChatRegistration(options);
const installed: NonNullable<HostInstallation['llm']>['transport'] = registration;
void installed;
declare const materials: HttpChatMaterialsRegistrationOptions;
const installedMaterials: NonNullable<HostInstallation['llm']>['transport'] =
  createInstalledHttpChatRegistration(materials);
void installedMaterials;
// @ts-expect-error The opaque and material selection paths are mutually exclusive.
createInstalledHttpChatRegistration({...materials, originalReadInstallation: {}});
// @ts-expect-error Independent HTTP installation does not fabricate an SDK identity.
const sdk: HttpChatMaterialsRegistrationOptions['originalMaterials']['installation']['sdk'] = {};
void sdk;

// @ts-expect-error Original Host selections are required; defaults cannot fund a Run.
createInstalledHttpChatRegistration({providerId: 'models/unfunded'});
// @ts-expect-error Headers are exact name/value pairs, not an endpoint capability.
const header: HttpChatRegistrationOptions['headers'] = [['authorization']];
void header;
// @ts-expect-error Low-level physical preflight is not a consumer operation.
import {createHttpChatPreflight} from '@actql/provider-http';
void createHttpChatPreflight;
