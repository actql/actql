import {ownRuntimeRequestValidation} from '../node-http-request-validation.mjs';
import {registerCredentialHttpAdmission} from '../remote-credential-control.mjs';

const common = await import(new URL('../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href);
export {common as fixtureCommonRuntime};

export const fixtureHttpControl = registerCredentialHttpAdmission(Object.freeze({}), common);
export const fixtureHttpCredential = Object.freeze({control: fixtureHttpControl});
export const fixtureHttpValidation = ownRuntimeRequestValidation(common)!;
export const fixtureHttpRuntime = {
  clientCredentialHttpDraftBody: common.clientCredentialHttpDraftBody,
  clientCredentialHttpMediaType: common.clientCredentialHttpMediaType,
  clientCredentialHttpRequestHeaders: common.clientCredentialHttpRequestHeaders,
  clientCredentialHttpObserveResponseHeaders: common.clientCredentialHttpObserveResponseHeaders,
};
