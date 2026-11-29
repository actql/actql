import * as original from '../result-schema.mjs';

export * from '../result-schema.mjs';

export const captures: string[] = [];

export function captureResultRead(...args: Parameters<typeof original.captureResultRead>) {
  captures.push('captureResultRead');
  return original.captureResultRead(...args);
}

export function captureReadOptions(...args: Parameters<typeof original.captureReadOptions>) {
  captures.push('captureReadOptions');
  return original.captureReadOptions(...args);
}
