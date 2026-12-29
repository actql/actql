# Provider compiler interface references

The private compiler representation belongs to the single template and generator
in `scripts/templates/js-compiler-binding.mts` and
`scripts/generate-js-compiler-bindings.mjs`. Independently installed Providers use
byte-identical local copies. Their original-materials generator checks those
copies before checking its own generated consumers. No opaque value is rebuilt
by serialization, and no public wire field is interpreted by these helpers.

The Provider consumers retain their own error codes, failure causes and original
cleanup handles. A pair constructor replaces one existing pair object with one
pair object; this unit adds no sparse-field temporary record. Reference Option
and Unit Option are not generalized to diagnostic enum tags.

| Attribute | Existing authority and executable reference |
| --- | --- |
| Responsibility | `src/model_execution/physical_call_request.mbt`; HTTP `_internal/model-port.mjs`: `start`, `poll`, `cleanup`; SDK `_internal/shared-registered-call.mts`: `prepareSharedRegisteredSdkCall` |
| Inputs/outputs | `adapters/host-common/model-original-materials.mts.in`: `admitHTTPOriginalMaterials`; HTTP `original-chat-request.mjs`: `prepareOriginalHttpChatRequest`; registered SDK `shared-registered-call.mts`: `prepareSharedRegisteredSdkCall` |
| Identity | `packages/provider-http/original-materials.test.mjs`: `actual HTTP Common readers`; `packages/provider-ai-sdk/request-preparation.test.mjs`: registered route and installed credential checks |
| Ownership | `src/model_execution/raw_capture_save.mbt`; `adapters/host-node/infer-evaluation-public.test.mjs`: two fixed calls and cold settlement; SDK `shared-registered-call.mts`: `confirmSaved`, `readDecoded` |
| Synchronization | `packages/provider-http/model-port.test.mjs`; `packages/provider-ai-sdk/request-preparation.test.mjs`; SDK `_internal/shared-registered-call.mts`: `poll`, `retireUnentered` |
| Failure | HTTP `_internal/model-port.mjs`: `failure`, `reconcileRaw`; SDK `saved-raw-ownership.test.mjs`: foreign and unconfirmed Raw refusal |
| Cancellation | HTTP `_internal/model-port.mjs`: `abort`, `cleanup`; SDK `shared-registered-call.mts`: `cancel`, `retireUnentered` |
| Resources | HTTP `_internal/model-port.mjs`: `requestLimits`, `responseLimits`; SDK `shared-registered-call.mts`: `request` and `response` limits |
| Extension | `scripts/generate-js-compiler-bindings.mjs`: `generateCompilerBindings`; `scripts/generate-model-original-materials.mjs`; `scripts/provider-entrypoints.test.mjs` |
| Verification | `scripts/js-compiler-binding-runtime.test.mjs`; `scripts/model-original-materials.test.mjs`; HTTP `original-materials.test.mts`, `model-port.test.mts`; SDK `original-body-decode-boundary.test.mjs`, `saved-raw-ownership.test.mjs`, `shared-registration.test.mjs` |

These references are review/discovery inputs, not a second operation contract or
an execution receipt. Actual Common/Host tests, controlled SDK/HTTP fixtures,
compiler probes and public Provider execution have separate qualifications.
No new capability, authority, numerical profile or public Provider acceptance is
established by moving compiler access into the generated binding.
