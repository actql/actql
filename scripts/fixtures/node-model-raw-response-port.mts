import type {createHttpChatPreflight} from '../../packages/provider-http/_internal/model-port.mjs';

type HttpOwner = Parameters<typeof createHttpChatPreflight>[0]['moon']['clientProgramOwnNodeModelRawResponse'];

// Keep the Model plan and transport doubles while running the actual raw response owner.
const moon = await import(new URL(
  '../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js', import.meta.url).href);
export const clientProgramOwnNodeModelRawResponse: HttpOwner = moon.clientProgramOwnNodeModelRawResponse;
