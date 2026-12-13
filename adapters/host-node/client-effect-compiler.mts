import {randomUUID} from 'node:crypto';
import {checked} from '../host-common/runtime-result.mjs';
import {sampleOriginalQueryTime} from './query-evaluation-clock.mjs';

import type {WireRunRef} from '../../packages/client-wire/index.js';
import type {EffectCompilerInstallation, ResultPolicy, RunDefinition, Policy, QueryTime} from './client-effect-run.mjs';

export const effectCompilerLimits = Object.freeze({maxWireBytes: 1000000, maxNodes: 100000,
  maxDepth: 100});
export const effectRunDenied = (): Error => Object.assign(new Error('ClientEffectRunDenied'),
  {code: 'ClientEffectRunDenied'});
export const effectRunExpired = (ref?: WireRunRef) => Object.assign(new Error('ClientEffectRunExpired'),
  {code: 'ClientEffectRunExpired', ref});
const unsupported = () => Object.assign(new Error('ClientProgramUnsupported'),
  {code: 'ClientProgramUnsupported'});

export function installNodeEffectCompiler({moon, control, validateInstallation, updateTargetOriginals,
  inferPlanFor, resultPolicyOriginalFor, now}: EffectCompilerInstallation) {
  const queryTimeNames = ['clientProgramEffectRequiresQueryTime',
    'clientProgramPrepareEffectQueryTime', 'clientProgramQueryTimeCreatedAt',
    'clientProgramBindEffectQueryTime', 'clientProgramRestoreEffectQueryTimePreparation',
    'clientProgramQueryTimeContext'];
  const queryTimePorts = queryTimeNames.map(name => Object.getOwnPropertyDescriptor(moon, name)?.value);
  const hasQueryTime = queryTimePorts.some(value => value !== undefined);
  if (hasQueryTime && queryTimePorts.some(value => typeof value !== 'function')) {
    throw new TypeError('InvalidClientEffectRunInstallation');
  }
  const queryTimeCall = (index: number, args: readonly unknown[]): unknown => Reflect.apply(queryTimePorts[index], moon, args);
  const queryTimeRequired = (prepared: unknown) => {
    if (!hasQueryTime) return false;
    const required = checked(queryTimeCall(0, [prepared, effectCompilerLimits.maxNodes, effectCompilerLimits.maxNodes]));
    if (typeof required !== 'boolean') throw effectRunDenied();
    return required;
  };
  const restoreQueryTime = (required: boolean, prepared: unknown, allowed: unknown, definition: unknown,
    identity: unknown, retainedPreparation?: unknown): QueryTime => {
    if (!required) return {};
    const queryTimePreparation = retainedPreparation ?? checked(queryTimeCall(4,
      [prepared, allowed, definition, identity]));
    const queryTime = retainedPreparation === undefined
      ? queryTimeCall(5, [queryTimePreparation])
      : checked(queryTimeCall(3, [queryTimePreparation, prepared, allowed, definition, identity]));
    if (queryTime === undefined) throw effectRunDenied();
    return {queryTimePreparation, queryTime};
  };
  const compilations = new WeakMap<object, unknown>();
  const contentPolicies = new WeakMap<object, ResultPolicy>();
  const compile = (prepared: unknown, policyFor = resultPolicyOriginalFor) => {
    if (prepared === null || typeof prepared !== 'object') throw effectRunDenied();
    let compilation = compilations.get(prepared) ?? updateTargetOriginals?.compilationFor(prepared);
    if (compilation !== undefined) {
      validateInstallation?.({prepared, compilation});
      return compilation;
    }
    const infer = inferPlanFor?.(prepared);
    let contentPolicy;
    if (infer === undefined && typeof moon.clientProgramEffectSerializationOccurrences === 'function' &&
        moon.clientProgramEffectAcquisitionCount(prepared) === 0 &&
        moon.clientProgramEffectSerializationOccurrences(prepared).length > 0) {
      contentPolicy = policyFor?.(prepared);
    }
    let outcome;
    if (contentPolicy !== undefined) {
      if (contentPolicy?.kind !== 'data_policy' || typeof contentPolicy.cid !== 'string' ||
          typeof contentPolicy.wire !== 'string' ||
          typeof moon.clientProgramCompileLocalEffectsWithSourceFreePolicyBody !== 'function') {
        throw new TypeError('InvalidHostResultDataPolicy');
      }
      outcome = moon.clientProgramCompileLocalEffectsWithSourceFreePolicyBody(prepared,
        contentPolicy.cid, contentPolicy.wire, effectCompilerLimits.maxWireBytes, effectCompilerLimits.maxNodes, effectCompilerLimits.maxDepth);
    } else outcome = infer === undefined
      ? moon.clientProgramCompileLocalEffects(prepared)
      : Array.isArray(infer)
        ? moon.clientProgramCompileLocalEffectsWithInfers(prepared, infer)
        : moon.clientProgramCompileLocalEffectsWithInfer(prepared, infer);
    if (moon.clientProgramEffectCompilationIssueCode(outcome) ===
        'unsupported_program') throw unsupported();
    compilation = checked(outcome);
    if (contentPolicy !== undefined) contentPolicies.set(prepared, contentPolicy);
    validateInstallation?.({prepared, compilation});
    compilations.set(prepared, compilation);
    return compilation;
  };
  const issue = (prepared: unknown, namespaceId: string, identity: unknown, policy: Policy,
      requiresQueryTime: boolean, compiled: () => unknown) => {
    const queryTimePreparation = requiresQueryTime
      ? checked(queryTimeCall(1, [prepared, identity, sampleOriginalQueryTime()]))
      : undefined;
    const createdAt = queryTimePreparation === undefined ? policy.createdAt
      : queryTimeCall(2, [queryTimePreparation]) as string;
    const resultPolicyOriginal = contentPolicies.get(prepared as object) ?? resultPolicyOriginalFor?.(prepared);
    const compilation = compiled();
    const allowed = checked(moon.clientProgramIssueAllowedEffectRun(
      compilation, policy.executionContextCid, policy.hostPolicyCid, policy.expiresAt));
    const definition = checked(moon.clientProgramIssueEffectRunDefinition(
      allowed, namespaceId, randomUUID(), createdAt, policy.expiresAt));
    const queryTime = queryTimePreparation === undefined ? undefined
      : checked(queryTimeCall(3, [queryTimePreparation, prepared, allowed, definition, identity]));
    if (!moon.clientProgramEffectRunStartCurrent(allowed, definition, now())) throw effectRunExpired();
    const runDefinition = control.originalCheckedClientEffectPublication(allowed, definition, effectCompilerLimits)
      .runDefinition as RunDefinition;
    return {queryTimePreparation, queryTime, resultPolicyOriginal, compilation, allowed, definition, runDefinition};
  };
  return Object.freeze({compile, issue, queryTimeRequired, restoreQueryTime});
}
