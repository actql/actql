import {checked} from './runtime-result.mjs';
import {DuckDBTransportError, withCurrentSourceEvidenceRead} from './session.mjs';

export type SourceEvidenceOptions = Readonly<{
  context: unknown;
  identity: unknown;
  logicalInput: unknown;
  authorityScopeCid: string;
  effectiveDataPolicyCid: string;
  signal?: AbortSignal;
}>;

export type EvidenceBinding = (capture: unknown, context: unknown, identity: unknown,
  logicalInput: unknown, authorityScopeCid: string, effectiveDataPolicyCid: string, observedAt: string) => unknown;

export type OwnedSourceCapture = Readonly<{
  prepare(options: SourceEvidenceOptions): Promise<void>;
  issue(options: SourceEvidenceOptions): Promise<string>;
  matches(identity: unknown): boolean;
}>;

// The same nominal registry serves direct connector clients and Common captures.
export const ownedSourceCaptures = new WeakMap<object, OwnedSourceCapture>();

// The existing physical capture retains this original typed evidence through
// preparation and one synchronous transfer. This is payload custody only;
// current authorization and issuance remain with that capture's original issuer.
export function sourceEvidenceOriginalAccess(grant: object, current: () => void, openCapture: () => unknown,
  sourceRefOf: (capture: unknown) => string | undefined, bindOriginal: EvidenceBinding, bindWire: EvidenceBinding) {
  const observedAt = new Date().toISOString();
  let heldCapture: unknown;
  const capture = () => {
    current();
    return heldCapture ??= openCapture();
  };
  const issue = async (bind: EvidenceBinding, {context, identity, logicalInput, authorityScopeCid,
    effectiveDataPolicyCid, signal}: SourceEvidenceOptions) => {
    const held = capture();
    const sourceRef = sourceRefOf(held);
    if (sourceRef === undefined) throw new DuckDBTransportError('ClosedSourceCapture');
    return withCurrentSourceEvidenceRead(grant, sourceRef, () => {
      current();
      return checked(bind(held, context, identity, logicalInput, authorityScopeCid, effectiveDataPolicyCid, observedAt));
    }, signal);
  };
  let evidence: unknown, preparing = false;
  return Object.freeze({
    capture,
    async prepare(options: SourceEvidenceOptions) {
      current();
      if (preparing || evidence !== undefined) {
        throw new DuckDBTransportError('SourceEvidencePending');
      }
      preparing = true;
      try {
        const original = await issue(bindOriginal, options);
        current();
        if (original === undefined) throw new DuckDBTransportError('SourceEvidenceUnavailable');
        evidence = original;
      } finally {preparing = false;}
    },
    issue: (options: SourceEvidenceOptions) => issue(bindWire, options) as Promise<string>,
    take() {
      current();
      if (evidence === undefined) throw new DuckDBTransportError('SourceEvidenceUnavailable');
      const original = evidence;
      evidence = undefined;
      return original;
    },
    pending: () => preparing,
    retire() {
      if (preparing) throw new DuckDBTransportError('SourceEvidencePending');
      evidence = undefined;
      heldCapture = undefined;
    },
  });
}
