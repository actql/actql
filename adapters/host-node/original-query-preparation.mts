import {checked} from '../host-common/runtime-result.mjs';
import type {SynchronousRuntimeData} from '../host-common/runtime-result.mjs';

type InstalledContracts = Extract<SynchronousRuntimeData, object>;
type Acquire = (owner: unknown, stage: number, input: number) => unknown;
type AcquireAtQueryTime = (owner: unknown, stage: number, input: number,
  original: unknown, request: unknown) => unknown;
export type RegisteredQueryRows = Readonly<{source_ref: string; max_rows: number}>;
type Require = (owner: unknown, stage: number, input: number, installedContracts: InstalledContracts,
  values: string, fragment: string | undefined, ordered: string | undefined, registeredRows?: RegisteredQueryRows) => unknown;
type RequireAtQueryTime = (owner: unknown, stage: number, input: number,
  original: unknown, request: unknown, installedContracts: InstalledContracts,
  values: string, fragment: string | undefined, ordered: string | undefined, registeredRows?: RegisteredQueryRows) => unknown;
type QueryPreparationRuntime = Readonly<{
  clientProgramEffectPrepareQueryAcquisitionAtQueryTime?: AcquireAtQueryTime;
  clientProgramPrepareQueryAcquisitionAtQueryTime?: AcquireAtQueryTime;
  clientProgramEffectPrepareLocalQueryRequirementAtQueryTime?: RequireAtQueryTime;
  clientProgramPrepareLocalQueryRequirementAtQueryTime?: RequireAtQueryTime;
  clientProgramEffectPrepareQueryAcquisition?: Acquire;
  clientProgramPrepareQueryAcquisition?: Acquire;
  clientProgramEffectPrepareLocalQueryRequirement?: Require;
  clientProgramPrepareLocalQueryRequirement?: Require;
}>;
type QueryPreparationOptions = Readonly<{
  moon: QueryPreparationRuntime; preparedProgram?: unknown; preparedEffect?: unknown;
  stage: number; input: number; registry: InstalledContracts; values: string; fragment?: string; ordered?: string;
  queryTimePreparation?: unknown; requestIdentity?: unknown; registeredRows?: RegisteredQueryRows;
}>;

// Select existing Common preparation ports, never evaluate or rewrite an
// authored expression in JavaScript. Common owns nominal request/Run checks.
export function prepareOriginalSourceQuery({moon, preparedProgram, preparedEffect,
  stage, input, registry, values, fragment, ordered,
  queryTimePreparation, requestIdentity, registeredRows}: QueryPreparationOptions) {
  const effectful = preparedEffect !== undefined;
  if ((preparedProgram === undefined) === (preparedEffect === undefined)) {
    throw new TypeError('InvalidOriginalQueryOwner');
  }
  const owner = preparedEffect ?? preparedProgram;
  const contractArgs = [registry, values, fragment, ordered,
    ...(registeredRows === undefined ? [] : [registeredRows])] as const;
  let acquisition, requirement;
  if (queryTimePreparation !== undefined) {
    const acquire = effectful ? moon.clientProgramEffectPrepareQueryAcquisitionAtQueryTime
      : moon.clientProgramPrepareQueryAcquisitionAtQueryTime;
    const require = effectful ? moon.clientProgramEffectPrepareLocalQueryRequirementAtQueryTime
      : moon.clientProgramPrepareLocalQueryRequirementAtQueryTime;
    if (requestIdentity === undefined || typeof acquire !== 'function' ||
        typeof require !== 'function') throw new Error('OriginalQueryTimeUnavailable');
    acquisition = checked(Reflect.apply(acquire, moon,
      [owner, stage, input, queryTimePreparation, requestIdentity]));
    requirement = checked(Reflect.apply(require, moon,
      [owner, stage, input, queryTimePreparation, requestIdentity,
        ...contractArgs]));
  } else {
    acquisition = checked(effectful
      ? moon.clientProgramEffectPrepareQueryAcquisition!(owner, stage, input)
      : moon.clientProgramPrepareQueryAcquisition!(owner, stage, input));
    requirement = checked(effectful
      ? moon.clientProgramEffectPrepareLocalQueryRequirement!(owner,
        stage, input, ...contractArgs)
      : moon.clientProgramPrepareLocalQueryRequirement!(owner,
        stage, input, ...contractArgs));
  }
  return Object.freeze({acquisition, requirement});
}
