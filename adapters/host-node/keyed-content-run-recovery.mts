import {canonicalJson as canonicalValueJson} from '../../packages/sdk/host-port.mjs';

import type {installRunKeyedContentCapture} from './installed-keyed-content-capture.mjs';
import type {createInstalledRowSource} from './installed-row-source.mjs';

type CaptureSetup = Parameters<typeof installRunKeyedContentCapture>[0];
type CaptureOptions = Pick<CaptureSetup, 'preparedProgram' | 'plan' | 'acquisition' | 'ledger' |
  'maxBytes' | 'maxWork' | 'store' | 'principalId' | 'signal' | 'inputAvailable' | 'sourceBinding' | 'retainExecution'>;
type CaptureFrame = ReturnType<typeof installRunKeyedContentCapture>;
type Execution = Parameters<CaptureSetup['retainExecution']>[0];
type Source = Awaited<ReturnType<typeof createInstalledRowSource>>;
type Adapter = Required<Pick<Source, 'verifyKeyedRead' | 'keyedRecoveryBinding'>> & Readonly<{
  keyedLedgerCapacity(acquisition: unknown): Readonly<{maxBytes: number; maxWork: number}>;
}>;
type VerifyRead = Parameters<Adapter['verifyKeyedRead']>[0];
type Binding = CaptureSetup['sourceBinding'];
type VerifySource = () => Promise<void>;
export type KeyedContentRecoveryMoon = Readonly<{
  clientRecoverNodeKeyedContent(ports: Readonly<{
    read_inventory(): unknown;
    can_verify_source(): boolean;
    read_binding(): Binding;
    current_binding(): Binding;
    encode_binding(binding: Binding): string;
    assert_not_aborted(): void;
    verify_source: VerifySource;
    receive(binding: Binding, inputAvailable: () => boolean,
      recoveryFrame: () => CaptureFrame | undefined, retryRecovery: VerifySource): CaptureFrame;
    restore_inventory(frame: CaptureFrame, inventory: unknown, verifyRead: VerifySource): Promise<void>;
  }>): Promise<CaptureFrame>;
}>;
type RecoveryPorts = Readonly<{
  moon: KeyedContentRecoveryMoon;
  publications: Pick<CaptureSetup['publications'], 'checkClientCompiledRunOwner'>;
  run: Readonly<{captureKeyed(options: CaptureOptions): CaptureFrame}>;
}>;
type RecoveryInputs = Pick<CaptureSetup, 'preparedProgram' | 'plan' | 'store' | 'principalId' |
  'signal' | 'ledger'> & Readonly<{
  modelController: Readonly<{
    capturedContent(token: unknown, runDefinitionCid: string): unknown;
    capturedContentBinding(token: unknown, runDefinitionCid: string): CaptureSetup['sourceBinding'];
  }>;
  inputToken: unknown;
  keyedSource: Readonly<{
    adapter: Adapter;
    acquisition: VerifyRead['keyedAcquisition'];
    prepared: VerifyRead['preparedKeyed'];
    sourceAccess: VerifyRead['sourceAccess'];
  }>;
  retainExecution(execution: Execution & Readonly<{
    recoveryFrame: CaptureFrame | undefined;
    retryRecovery(): Promise<void>;
  }>): unknown;
}>;

// The caller retains this original frame on its existing Model/input owner
// before allocation. Authentication supplies metadata only; the original
// Source gate and physical Store must independently confirm current access
// and every holding. This never opens a Source request or a payload writer.
export function createKeyedContentRunRecovery({moon, publications, run}: RecoveryPorts) {
  return async ({preparedProgram, plan, store, principalId, signal, ledger,
    modelController, inputToken, keyedSource, retainExecution}: RecoveryInputs) => {
    publications.checkClientCompiledRunOwner(plan.compiled, preparedProgram);
    return moon.clientRecoverNodeKeyedContent({
      read_inventory: () => modelController.capturedContent(inputToken, plan.runDefinition.identity),
      can_verify_source: () => typeof keyedSource?.adapter?.verifyKeyedRead === 'function',
      read_binding: () => modelController.capturedContentBinding(inputToken, plan.runDefinition.identity),
      current_binding: () => keyedSource.adapter.keyedRecoveryBinding(keyedSource.prepared),
      encode_binding: canonicalValueJson,
      assert_not_aborted: () => signal?.throwIfAborted(),
      verify_source: async () => { await keyedSource.adapter.verifyKeyedRead({preparedProgram,
        keyedAcquisition: keyedSource.acquisition, preparedKeyed: keyedSource.prepared,
        sourceAccess: keyedSource.sourceAccess, signal}); },
      receive(sourceBinding, inputAvailable, recoveryFrame, retryRecovery) {
        const {maxBytes, maxWork} = keyedSource.adapter.keyedLedgerCapacity(keyedSource.acquisition);
        return run.captureKeyed({preparedProgram, plan, acquisition: keyedSource.acquisition,
          ledger, maxBytes, maxWork, store, principalId, signal, inputAvailable, sourceBinding,
          retainExecution: child => retainExecution(Object.freeze({...child,
            get recoveryFrame() { return recoveryFrame(); }, retryRecovery}))});
      },
      restore_inventory: (frame, inventory, verifyRead) => frame.recoverInventory({
        keyedAcquisition: keyedSource.acquisition, inventory, verifyRead}),
    });
  };
}
