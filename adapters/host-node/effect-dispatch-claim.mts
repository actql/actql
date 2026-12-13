export type EffectDispatchClaim = Readonly<{
  scope: unknown; locator: unknown; key: unknown; basis: unknown;
  intentFingerprintCid?: string; canonicalRequestCid?: string;
}>;
type ClaimInput = Partial<EffectDispatchClaim> | null | undefined;

// Own the JS wrapper across the physical await. The MoonBit values remain
// opaque, exact objects; cloning or serializing them would lose their owner.
export const snapshotEffectDispatchClaim = (claim: ClaimInput) => Object.freeze({
  scope: claim?.scope,
  locator: claim?.locator,
  key: claim?.key,
  basis: claim?.basis,
  intentFingerprintCid: claim?.intentFingerprintCid,
  canonicalRequestCid: claim?.canonicalRequestCid,
});

export const snapshotEffectDispatchClaims = (claims: readonly ClaimInput[]) => Object.freeze(
  claims.map(snapshotEffectDispatchClaim));
