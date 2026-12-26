import assert from 'node:assert/strict';
import {checked} from '../../adapters/host-common/runtime-result.mjs';
import type {declaredSourceFixtureEnvironment} from './declared-source-environment.mjs';

// The test compiler and the Native issuing fixture borrow opaque values from
// one loaded MoonBit module. No packaged Host or public SDK handles are involved.
declare const handle: unique symbol;
export type Handle<K extends string> = {readonly [handle]: K};
type Result<T> = {readonly $tag: 1; readonly _0: T} | {readonly $tag: 0; readonly _0: unknown};
type CheckEnvironment = Handle<'environment'>;
type Program = Handle<'program'>;
type Tasks = Handle<'tasks'>;
type Effect = Handle<'effect'>;
type Prepare<T> = (document: string, format: string, environment: CheckEnvironment,
  parameters: string | undefined, publication: undefined) => Result<T>;

interface TaskCompiler {
  clientValuesHostEnvironment(wire: string, cid: string, textTime: boolean, veca: boolean,
    rela: boolean, sga: boolean, tea: boolean, calendar: boolean, textRank: boolean,
    numericProfileCid: string | undefined): CheckEnvironment | undefined;
  clientValuesHostPrepare: Prepare<Program>;
  clientValuesHostCompileTasks(program: Program): Result<Tasks>;
}

export interface FixtureTaskIssuer extends TaskCompiler {
  clientValuesHostIssueAllowedTaskRun(program: Program, tasks: Tasks, contextCid: string,
    policyCid: string, expiresAt: string): Result<Handle<'allowed'>>;
  clientValuesHostAllowedRunAdmission(run: Handle<'allowed'>): Handle<'admission'>;
  clientValuesHostIssueTaskRunDefinition(program: Program, tasks: Tasks, admission: Handle<'admission'>,
    scope: string, run: string, created: string, until: string): Result<Handle<'definition'>>;
  clientValuesHostTaskCompiledPlanWire(tasks: Tasks): string;
  clientValuesHostTaskTemplateWire(tasks: Tasks): string;
  clientValuesHostRunDefinitionCid(definition: Handle<'definition'>): string;
  clientValuesHostRunDefinitionWire(definition: Handle<'definition'>): string;
  clientValuesHostAllowedRunPreparedWire(run: Handle<'allowed'>): string;
  clientValuesHostAllowedRunAuthorizationWire(run: Handle<'allowed'>): string;
}

interface FixtureCompiler extends TaskCompiler {
  clientValuesHostTaskPlanWire(tasks: Tasks): string;
  clientValuesHostTaskResultNames(tasks: Tasks): string[];
  clientValuesHostTaskResultSchema(program: Program, index: number): Result<string[]>;
  clientValuesHostSubmittedIntent(wire: string, bytes: number, nodes: number, depth: number): Handle<'intent'> | undefined;
  clientValuesHostPrepareSourceProgram(intent: Handle<'intent'>, environment: CheckEnvironment,
    publication: string, prepared: undefined): Result<Handle<'source'>>;
  clientValuesHostPrepareEffect: Prepare<Effect>;
  clientValuesHostEffectRequestIdentity(effect: Effect, authority: string, request: string): Result<Handle<'request'>>;
  clientValuesHostRequestProgramCid(request: Handle<'request'>): string;
  clientValuesHostCompileEffect(effect: Effect, normalize: boolean): Result<Handle<'compiled-effect'>>;
  clientValuesHostEffectResultNames(compiled: Handle<'compiled-effect'>): string[];
}

export const host: FixtureCompiler =
  await import(new URL('../../_build/js/release/build/client_values_host_abi/client_values_host_abi.js',
    import.meta.url).href);

export function admitFixtureEnvironment({wire, evidenceCid}: ReturnType<typeof declaredSourceFixtureEnvironment>) {
  const environment = host.clientValuesHostEnvironment(
    wire, evidenceCid, false, false, true, false, false, false, false, undefined);
  assert.ok(environment, 'Common must admit the complete Source environment');
  return environment;
}

export function assertPublishedSourceProgram(text: string, format: string, environment: CheckEnvironment,
  publication: string) {
  const wire = JSON.stringify({kind: 'aql', input: {text, format}, parameters: null});
  const intent = host.clientValuesHostSubmittedIntent(wire, 65536, 8192, 64);
  assert.ok(intent, format);
  assert.ok(checked(host.clientValuesHostPrepareSourceProgram(intent, environment, publication, undefined)), format);
}
