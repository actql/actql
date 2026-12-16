import type {createSdkStructuredModelPreflight} from '../../packages/provider-ai-sdk/_internal/model-port.mjs';
import type {createHttpChatPreflight} from '../../packages/provider-http/_internal/model-port.mjs';

type SdkOwner = Parameters<typeof createSdkStructuredModelPreflight>[0]['moon']['clientProgramOwnNodeModelRawResponse'];
type HttpOwner = Parameters<typeof createHttpChatPreflight>[0]['moon']['clientProgramOwnNodeModelRawResponse'];

// Keep the Model plan and transport doubles while running the actual raw response owner.
const moon = await import(new URL(
  '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);
export const clientProgramOwnNodeModelRawResponse: SdkOwner & HttpOwner = moon.clientProgramOwnNodeModelRawResponse;
