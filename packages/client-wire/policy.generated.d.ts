import type {WireAttachedRun, WireConnection, WireRunRef} from './index.js';
export declare function validWaitWireFields(until: unknown, since: unknown): boolean;
export declare function admitAttachReference(ref: unknown, check: (ref: unknown) => boolean): WireRunRef | undefined;
export declare function admitAttachedRun(value: unknown, selected: WireConnection, requested: WireRunRef,
  check: (value: unknown, selected: WireConnection) => boolean): WireAttachedRun;
