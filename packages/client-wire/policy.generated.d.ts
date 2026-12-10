import type {WireRunView} from './interactive-control.generated.js';
import type {WireAttachedRun, WireConnection, WireRunRef} from './index.js';
export declare function validWaitWireFields(until: unknown, since: unknown): boolean;
export declare function admitAttachReference(ref: unknown, check: (ref: unknown) => boolean): WireRunRef | undefined;
export declare function admitAttachedRun(value: unknown, selected: WireConnection, requested: WireRunRef,
  check: (value: unknown, selected: WireConnection) => boolean): WireAttachedRun;
export declare function validInspectHostInput(validRef: boolean, validLimits: () => boolean): boolean;
export declare function readBoundedInspectWire(wire: unknown, maxBytes: number,
  measure: (text: string) => number, parse: (text: string) => unknown): unknown;
export declare function validRunInspectView(view: unknown, expected: WireRunRef | undefined,
  shape: (view: unknown) => boolean): view is WireRunView;
export declare function validInspectLegacyState(view: WireRunView): boolean;
export declare function inspectHasPark<T>(pause: T | undefined): pause is T;
