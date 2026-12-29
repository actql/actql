export const failureMember = (value: unknown, name: PropertyKey) => {
  try {
    return value !== null &&
      (typeof value === 'object' || typeof value === 'function')
      ? (value as Record<PropertyKey, unknown>)[name] : undefined;
  } catch { return undefined; }
};
