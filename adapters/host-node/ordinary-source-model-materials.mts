// Preserve the original funded Request through Model material construction.
// Recovery has the same current checks and no new provider or compiler path.
import type {checkedRequestProgramPreparation as checkProgram} from './client-program-preparation.mjs';
import {runtimeField, runtimeIsError} from '../host-common/compiler-binding.generated.mjs';

type WireAt = (index: number) => string;
type Definition = Readonly<{wire: string}>;
type SavedOriginal = Readonly<{materialsWire: string; resultPolicyOriginal: Readonly<{wire: string}>}>;
type Restored = Readonly<{prepared: object; compiled: object; graph: object; runDefinition: Definition}>;
type Runtime = Parameters<typeof checkProgram>[0] & Readonly<{
  clientReserveNodeModelRecoveryMaterials?(reservation: RecoveryReservation, fence: RecoveryFence): void;
  clientRestoreNodeModelMaterialsOriginal?(restoration: RecoveryRestoration, fence: RecoveryFence): Restored;
  clientProgramPreparationBorrowRead?(holder: unknown): unknown;
  clientProgramRequestProgramModuleIssueCode?: Parameters<typeof checkProgram>[2];
  clientProgramPrepareRequestModelContractMaterials?(parent: unknown, receipt: object,
    count: number, wireAt: WireAt, containers: number): unknown;
  clientProgramPrepareRequestModelProviderBinding?(parent: unknown, receipt: object,
    providerId: string, installation: string, contract: string, configuration: string): unknown;
  clientProgramModelProviderBinding?(providerId: string, installation: string, contract: string, configuration: string): unknown;
}>;
type RecoveryControl = Readonly<{
  reserveCheckedClientRequestModelRecoveryMaterials?(parent: unknown, receipt: object,
    request: object, definition: Definition, count: number, wireAt: WireAt, containers: number): unknown;
  verifyNodeModelRecoveryPolicies?(parent: unknown, receipt: object, request: object,
    definition: Definition, prepared: object, binding: string | undefined,
    verify: (wire: string) => Promise<string | undefined>): Promise<unknown>;
}>;
type Recovery = {
  request: object; definition: Definition; restored?: Restored; original?: SavedOriginal;
  assertCurrent(): void; model?: Readonly<{control: RecoveryControl}>;
};
type DomainState = {preparing?: boolean; preparationFailed?: boolean; preparationFailure?: unknown};
export type OrdinaryModelMaterialsState = DomainState & {
  parent?: unknown; context: Readonly<{runtime: Runtime}>; recovery?: Recovery;
  prepared?: object; compilationKind?: string; compilationFamily?: string;
  holder?: unknown; inventoryHolder?: unknown; adopting?: boolean; modelCompilation?: unknown;
  modelProviderBinding?: unknown; modelGraph?: unknown;
  effectBorrowMethods?: Readonly<{clientProgramEffectPreparationInputRead?(holder: unknown): unknown}>;
};
type RecoveryFence = Readonly<{
  host_current(): void;
  producer_current(): boolean;
  original_current(): void;
  refuse(code: string): never;
  remember_failure(cause: unknown): void;
}>;
type RecoveryReservation = Readonly<{
  has_original(): boolean;
  producer_finished(): boolean;
  preparing(): boolean;
  adopting(): boolean;
  has_wire: boolean;
  select_reservation(): boolean;
  reserve(): void;
}>;
type RecoveryRestoration = Readonly<{
  prior_failure(): void;
  original_available(): boolean;
  restored(): boolean;
  same_request(): boolean;
  same_definition(): boolean;
  has_constructor: boolean;
  reserve_original(count: number, wireAt: WireAt, containers: number): void;
  material_wire(): string;
  policy_wire(): string;
  definition_wire(): string;
  retain_original(): void;
  set_preparing(value: boolean): void;
  construct(): Restored;
  restored_definition_matches(value: Restored): boolean;
  retain_restored(value: Restored): void;
}>;
type State = OrdinaryModelMaterialsState;
type Producer = Readonly<{receipt: object; finished?: boolean; preparation?: State}>;
type Ports = Readonly<{
  current(): void; producerForRequest(request: object): Producer | undefined;
  fail(code: string): never; checked(value: unknown): unknown;
  checkedRequestProgramPreparation: typeof checkProgram;
  runtimeCore(runtime: Runtime): Readonly<{publicationControl: RecoveryControl}>;
}>;

export function constructRequestDomain<Value>(state: DomainState, construct: () => Value) {
  state.preparing = true;
  try {return construct();}
  catch (cause) {
    state.preparationFailed = true; state.preparationFailure = cause;
    throw cause;
  } finally {state.preparing = false;}
}

export function createOrdinarySourceModelMaterials({current, producerForRequest, fail, checked, checkedRequestProgramPreparation, runtimeCore}: Ports) {
  function recoveryFence(producer: Producer, state: State, recovery: Recovery | undefined): RecoveryFence {
    return {
      host_current: current,
      producer_current: () => !producer.finished && producer.preparation === state && state.recovery === recovery,
      original_current: () => recovery!.assertCurrent(),
      refuse: fail,
      remember_failure: cause => {state.preparationFailed = true; state.preparationFailure = cause;},
    };
  }
  function reserveModelRecovery(producer: Producer, state: State, count: number, wireAt: WireAt, containers: number) {
    const moon = state.context.runtime, recovery = state.recovery;
    let control: RecoveryControl, reserve: RecoveryControl['reserveCheckedClientRequestModelRecoveryMaterials'];
    moon.clientReserveNodeModelRecoveryMaterials!({
      has_original: () => recovery !== undefined,
      producer_finished: () => !!producer.finished,
      preparing: () => !!state.preparing,
      adopting: () => !!state.adopting,
      has_wire: typeof wireAt === 'function',
      select_reservation: () => {
        control = recovery!.model?.control ?? runtimeCore(moon).publicationControl;
        reserve = control.reserveCheckedClientRequestModelRecoveryMaterials;
        return typeof reserve === 'function';
      },
      reserve: () => {
        Reflect.apply(reserve!, control, [state.parent, producer.receipt, recovery!.request,
          recovery!.definition, count, wireAt, containers]);
      },
    }, recoveryFence(producer, state, recovery));
  }
  function restoreModelOriginal(request: object, original: SavedOriginal, definition: Definition, identity: object,
      construct: (parent: unknown, receipt: object) => Restored) {
    current();
    const producer = producerForRequest(request), state = producer?.preparation;
    if (producer === undefined || state === undefined) return fail('ForeignInstalledSourceProducer');
    const recovery = state.recovery;
    return state.context.runtime.clientRestoreNodeModelMaterialsOriginal!({
      prior_failure: () => {if (state.preparationFailed) throw state.preparationFailure;},
      original_available: () => recovery !== undefined,
      restored: () => recovery?.restored !== undefined,
      same_request: () => recovery?.request === identity,
      same_definition: () => recovery?.definition === definition,
      has_constructor: typeof construct === 'function',
      reserve_original: (count, wireAt, containers) => reserveModelRecovery(producer, state, count, wireAt, containers),
      material_wire: () => original.materialsWire,
      policy_wire: () => original.resultPolicyOriginal.wire,
      definition_wire: () => definition.wire,
      retain_original: () => {recovery!.original = original;},
      set_preparing: value => {state.preparing = value;},
      construct: () => construct(state.parent, producer.receipt),
      restored_definition_matches: value => value?.runDefinition === definition && value.prepared !== undefined &&
        value.compiled !== undefined && value.graph !== undefined,
      retain_restored: value => {recovery!.restored = value; state.prepared = value.prepared;},
    }, recoveryFence(producer, state, recovery));
  }
  return {reserveModelRecovery, restoreModelOriginal, modelMaterials: {
    async verifyModelRecoveryPolicies(prepared: object, request: object, binding: string | undefined,
        verify: (wire: string) => Promise<string | undefined>) {
      current();
      const producer = producerForRequest(request), state = producer?.preparation, recovery = state?.recovery;
      if (state?.preparationFailed) throw state.preparationFailure;
      if (state === undefined || recovery?.restored?.prepared !== prepared ||
          state.preparing || state.adopting) fail('ForeignInstalledSourceProducer');
      const control = runtimeCore(state!.context.runtime).publicationControl;
      const bind = control.verifyNodeModelRecoveryPolicies;
      if (bind === undefined) fail('InstalledModelRecoveryPreparationUnavailable');
      state!.preparing = true;
      try {
        const result = await bind!(state!.parent, producer!.receipt, recovery!.request,
          recovery!.definition, prepared, binding, verify);
        current();
        recovery!.assertCurrent();
        if (producer!.finished || producer!.preparation !== state || state!.recovery !== recovery) {
          fail('ForeignInstalledSourceProducer');
        }
        if (runtimeIsError(result)) fail(runtimeField(result, 0) as string);
        return checked(result);
      } finally {state!.preparing = false;}
    },
    prepareModelMaterials(prepared: object, request: object, count: number, wireAt: WireAt, containerCount: number) {
      current();
      const producer = producerForRequest(request), state = producer?.preparation;
      if (state?.preparationFailed) throw state.preparationFailure;
      if (state?.recovery !== undefined) {
        if (state.recovery.restored?.prepared !== prepared || state.prepared !== prepared) fail('ForeignInstalledSourceProducer');
        try {return reserveModelRecovery(producer!, state!, count, wireAt, containerCount);}
        catch (cause) {state.preparationFailed = true; state.preparationFailure = cause; throw cause;}
      }
      const effectful = state?.compilationKind === 'effectful' && state.effectBorrowMethods !== undefined;
      if (state === undefined || state.prepared !== prepared || !effectful && state.compilationFamily !== 'model' ||
          state.holder === undefined || state.inventoryHolder !== undefined || state.adopting ||
          state.preparing || state.modelCompilation !== undefined || typeof wireAt !== 'function') fail('ForeignInstalledSourceProducer');
      const moon = state!.context.runtime;
      const readOriginal = effectful ? state!.effectBorrowMethods!.clientProgramEffectPreparationInputRead
        : moon.clientProgramPreparationBorrowRead;
      if (typeof readOriginal !== 'function' || Reflect.apply(readOriginal!, moon, [state!.holder]) !== prepared) {
        fail('ForeignInstalledSourceProducer');
      }
      const prepare = moon.clientProgramPrepareRequestModelContractMaterials;
      const issue = moon.clientProgramRequestProgramModuleIssueCode;
      if (typeof prepare !== 'function' || typeof issue !== 'function') fail('NodeManagedRunRuntimeUnavailable');
      return constructRequestDomain(state!, () => {
        checkedRequestProgramPreparation(moon, Reflect.apply(prepare!, moon,
          [state!.parent, producer!.receipt, count, wireAt, containerCount]), issue);
        current();
        if (producer!.finished || producer!.preparation !== state || state!.prepared !== prepared ||
            Reflect.apply(readOriginal!, moon, [state!.holder]) !== prepared) fail('ForeignInstalledSourceProducer');
      });
    },
    prepareModelBinding(prepared: object, request: object, providerId: string, installation: string,
      contract: string, configuration: string) {
      current();
      const producer = producerForRequest(request), state = producer?.preparation;
      if (state?.preparationFailed) throw state.preparationFailure;
      if (state?.recovery !== undefined) {
        if (state.recovery.restored?.prepared !== prepared || state.prepared !== prepared) {
          fail('ForeignInstalledSourceProducer');
        }
        // A restored Program can contain several original Model occurrences.
        // Each binding reserves its own materials on this same recovery parent;
        // an earlier occurrence's binding is not a foreign preparation.
        const recovery = state.recovery;
        reserveModelRecovery(producer!, state!, 3,
          index => index === 0 ? installation : index === 1 ? contract : configuration, 3);
        return constructRequestDomain(state!, () => {
          state.modelProviderBinding = checked(state.context.runtime.clientProgramModelProviderBinding!(
            providerId, installation, contract, configuration));
          current();
          if (producer!.finished || producer!.preparation !== state || state.recovery !== recovery) fail('ForeignInstalledSourceProducer');
          recovery.assertCurrent();
          if (producer!.finished || producer!.preparation !== state || state.recovery !== recovery) fail('ForeignInstalledSourceProducer');
          return state!.modelProviderBinding;
        });
      }
      const effectful = state?.compilationKind === 'effectful' && state.effectBorrowMethods !== undefined;
      if (state === undefined || state.prepared !== prepared || !effectful && state.compilationFamily !== 'model' ||
          state.holder === undefined || state.inventoryHolder !== undefined || state.adopting ||
          state.preparing || state.modelCompilation !== undefined ||
          state.modelProviderBinding !== undefined && state.modelGraph === undefined) fail('ForeignInstalledSourceProducer');
      const moon = state!.context.runtime;
      const readOriginal = effectful ? state!.effectBorrowMethods!.clientProgramEffectPreparationInputRead
        : moon.clientProgramPreparationBorrowRead;
      if (typeof readOriginal !== 'function' || Reflect.apply(readOriginal!, moon, [state!.holder]) !== prepared) {
        fail('ForeignInstalledSourceProducer');
      }
      const prepare = moon.clientProgramPrepareRequestModelProviderBinding;
      const issue = moon.clientProgramRequestProgramModuleIssueCode;
      if (typeof prepare !== 'function' || typeof issue !== 'function') fail('NodeManagedRunRuntimeUnavailable');
      return constructRequestDomain(state!, () => {
        state!.modelProviderBinding = checkedRequestProgramPreparation(moon, Reflect.apply(prepare!, moon,
          [state!.parent, producer!.receipt, providerId, installation, contract, configuration]), issue);
        current();
        if (producer!.finished || producer!.preparation !== state || state!.prepared !== prepared ||
            Reflect.apply(readOriginal!, moon, [state!.holder]) !== prepared) fail('ForeignInstalledSourceProducer');
        return state!.modelProviderBinding;
      });
    },
  }};
}
