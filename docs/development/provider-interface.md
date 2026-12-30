# Provider compiler interface references

The private compiler representation belongs to the single template and generator
in `scripts/templates/js-compiler-binding.mts` and
`scripts/generate-js-compiler-bindings.mjs`. The independently installed AI SDK
adapter uses a byte-identical local copy. The interface freshness check verifies
those copies. The installed Model HTTP path uses Common's adopted Model request
and the Host's physical transport.

The Provider consumers retain their own error codes, failure causes and original
cleanup handles. A pair constructor replaces one existing pair object with one
pair object; this unit adds no sparse-field temporary record. Reference Option
and Unit Option are not generalized to diagnostic enum tags.

| Attribute | Existing authority and executable reference |
| --- | --- |
| Responsibility | `src/model_execution/physical_call_request.mbt`; `src/client_values_host_abi/installed_local_model_http.mbt`; SDK `_internal/shared-registered-call.mts`: `prepareSharedRegisteredSdkCall` |
| Inputs/outputs | `src/model_execution/http_chat_request_original.mbt`; Node `original-model-http-transport.mts`: `prepareInstalledModelHttp`; registered SDK `shared-registered-call.mts`: `prepareSharedRegisteredSdkCall` |
| Identity | `src/platform_native/client_host/model_http_installation_wbtest.mbt`; `packages/provider-ai-sdk/request-preparation.test.mjs`: registered route and installed credential checks |
| Ownership | `src/model_execution/raw_capture_save.mbt`; `adapters/host-node/infer-evaluation-public.test.mjs`: two fixed calls and cold settlement; SDK `shared-registered-call.mts`: `confirmSaved`, `readDecoded` |
| Synchronization | `src/platform_native/client_host/model_http_cooperative.mbt`; SDK `_internal/shared-registered-call.mts`: `poll`, `retireUnentered` |
| Failure | `src/platform_native/client_host/model_http_unknown_state.mbt`; SDK `saved-raw-ownership.test.mjs`: foreign and unconfirmed Raw refusal |
| Cancellation | `adapters/host-common/model-response-reader.mts`; SDK `shared-registered-call.mts`: `cancel`, `retireUnentered` |
| Resources | `src/model_execution/http_chat_preflight_capacity.mbt`; SDK `shared-registered-call.mts`: `request` and `response` limits |
| Extension | `scripts/generate-js-compiler-bindings.mjs`: `generateCompilerBindings`; `scripts/provider-entrypoints.test.mjs` |
| Verification | `scripts/js-compiler-binding-runtime.test.mjs`; `scripts/model-response-reader.test.mjs`; `adapters/workers/model-http-transport.test.mjs`; SDK `original-body-decode-boundary.test.mjs`, `saved-raw-ownership.test.mjs`, `shared-registration.test.mjs` |

These references are review/discovery inputs, not a second operation contract or
an execution receipt. Actual Common/Host tests, controlled SDK/HTTP fixtures,
compiler probes and public Provider execution have separate qualifications.
No new capability, authority, numerical profile or public Provider acceptance is
established by moving compiler access into the generated binding.
