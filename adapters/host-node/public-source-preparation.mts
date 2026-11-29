// Carry one installed, generation-bound query name publication into the
// in-process Frontend. MoonBit checks its members against the admitted
// Check Environment before lowering or preparing a Program.
import {sourceAliasPublicationOriginal} from './source-alias-publication.mjs';
import {aliasRequestGeometry} from './source-alias-request.mjs';
type AliasRuntime = Parameters<typeof sourceAliasPublicationOriginal>[0];
type EffectEvidence = readonly unknown[];
type SourceDocument = Readonly<{document: string; format: string; supplied?: string}>;
type PreparedDocument = SourceDocument & Readonly<{declarations?: string}>;
export type PublicSourceRuntime<Outcome = unknown, Pure = unknown, Effect = unknown, PreparedEffect = unknown> =
  AliasRuntime & Readonly<{
    clientProgramPublicSourceEnvironmentMatches?(prepared: unknown, environment: unknown): boolean;
    clientProgramPrepareEffectComputationInPublicEnvironment?(document: string, format: string,
      environment: unknown, prepared: unknown, supplied: string | undefined,
      evidence: EffectEvidence | undefined): PreparedEffect;
    clientProgramPrepareSourceComputationInPublicEnvironment?(document: string, format: string,
      environment: unknown, prepared: unknown, declarations: string | undefined,
      supplied: string | undefined, allowEffects: boolean, evidence: EffectEvidence | undefined): Outcome;
    clientProgramSourceComputationPure?(outcome: Outcome): Pure | undefined;
    clientProgramSourceComputationEffect?(outcome: Outcome): Effect | undefined;
  }>;
type Installation<Outcome, Pure, Effect, PreparedEffect> = {
  moon: PublicSourceRuntime<Outcome, Pure, Effect, PreparedEffect>;
  environment: unknown;
  publication?: object | null;
  allowEffects?: boolean;
  effectEvidence?: EffectEvidence;
  getPreparedSourceEnvironment?: () => unknown;
};
const cidPattern = /^sha256:[0-9a-f]{64}$/u;
const aliasKeys = ['name', 'schemaContractCid', 'sourceRef',
  'sourceViewContractCid'];
const maxAliases = 1024;
const maxPublicationBytes = 1024 * 1024;

const exact = (value: unknown, keys: readonly string[]): value is Record<string, unknown> => value !== null &&
  typeof value === 'object' && !Array.isArray(value) &&
  Object.keys(value).sort().join('\0') === [...keys].sort().join('\0');

function checkedPublication(moon: AliasRuntime, environment: unknown, publication: object | null | undefined) {
  const environmentCid = moon.clientProgramCheckingEnvironmentCid(environment);
  if (!cidPattern.test(environmentCid)) {
    throw new TypeError('InvalidPublicSourceEnvironment');
  }
  const selected: object = publication ?? {environmentCid, aliases: []};
  const hasWrites = Object.hasOwn(selected, 'tableWrites');
  const hasUpdates = Object.hasOwn(selected, 'updateTargets');
  const hasStores = Object.hasOwn(selected, 'storeTargets');
  if (!exact(selected, ['environmentCid', 'aliases', ...(hasWrites ? ['tableWrites'] : []),
    ...(hasUpdates ? ['updateTargets'] : []), ...(hasStores ? ['storeTargets'] : [])]) ||
      selected.environmentCid !== environmentCid ||
      !Array.isArray(selected.aliases) ||
      selected.aliases.length > maxAliases ||
      !selected.aliases.every((alias: unknown) => exact(alias, [...aliasKeys,
        ...(alias !== null && typeof alias === 'object' && Object.hasOwn(alias, 'request') ? ['request'] : [])]) &&
        typeof alias.name === 'string' && alias.name.length > 0 &&
        alias.name.length <= 1024 &&
        typeof alias.sourceRef === 'string' &&
        alias.sourceRef.length > 0 && alias.sourceRef.length <= 4096 &&
        cidPattern.test(alias.sourceViewContractCid as string) &&
        cidPattern.test(alias.schemaContractCid as string))) {
    throw new TypeError('InvalidPublicSourcePublication');
  }
  const aliases: readonly object[] = selected.aliases;
  for (const alias of aliases) {
    if (!Object.hasOwn(alias, 'request')) continue;
    const request = Object.getOwnPropertyDescriptor(alias, 'request');
    if (!request || !Object.hasOwn(request, 'value')) throw new TypeError('InvalidPublicSourcePublication');
    aliasRequestGeometry(request.value);
  }
  const wire = JSON.stringify(selected);
  if (Buffer.byteLength(wire) > maxPublicationBytes ||
      hasWrites && (!Array.isArray(selected.tableWrites) || selected.tableWrites.length > maxAliases) ||
      hasUpdates && (!Array.isArray(selected.updateTargets) || selected.updateTargets.length > maxAliases) ||
      hasStores && (!Array.isArray(selected.storeTargets) || selected.storeTargets.length > maxAliases)) {
    throw new TypeError('InvalidPublicSourcePublication');
  }
  return wire;
}

export function installNodePublicSourcePreparation<Outcome, Pure, Effect, PreparedEffect>({moon, environment,
  publication, allowEffects = false, effectEvidence, getPreparedSourceEnvironment}:
  Installation<Outcome, Pure, Effect, PreparedEffect>) {
  if (effectEvidence === undefined) effectEvidence = [];
  if (moon === null || typeof moon !== 'object' ||
      typeof moon.clientProgramCheckingEnvironmentCid !== 'function' ||
      environment === undefined || typeof allowEffects !== 'boolean' ||
      !Array.isArray(effectEvidence) || effectEvidence.length > 1024 ||
      (getPreparedSourceEnvironment !== undefined && typeof getPreparedSourceEnvironment !== 'function')) {
    throw new TypeError('InvalidPublicSourcePreparationInstallation');
  }
  let original = publication == null ? undefined : sourceAliasPublicationOriginal(moon, environment, publication);
  if (getPreparedSourceEnvironment !== undefined && original === undefined) {
    throw new TypeError('InvalidPublicSourcePublication');
  }
  let preparedEnvironment = original === undefined
    ? (typeof moon.clientProgramPreparePublicSourceEnvironment !== 'function' ? undefined
      : moon.clientProgramPreparePublicSourceEnvironment(environment,
        checkedPublication(moon, environment, publication)))
    : original.preparedEnvironment;
  if (preparedEnvironment === undefined ||
      typeof moon.clientProgramPublicSourceEnvironmentMatches !== 'function' ||
      !moon.clientProgramPublicSourceEnvironmentMatches(preparedEnvironment, environment) ||
      (getPreparedSourceEnvironment !== undefined &&
        getPreparedSourceEnvironment() !== preparedEnvironment)) {
    throw new TypeError('InvalidPublicSourcePublication');
  }
  const currentEnvironment = () => {
    if (preparedEnvironment === undefined) {
      throw new TypeError('InvalidPublicSourcePreparationEnvironment');
    }
    if (getPreparedSourceEnvironment !== undefined &&
        getPreparedSourceEnvironment() !== preparedEnvironment) {
      throw new TypeError('InvalidPublicSourcePreparationEnvironment');
    }
    return preparedEnvironment;
  };
  let evidence: EffectEvidence | undefined = Object.isFrozen(effectEvidence) ? effectEvidence : Object.freeze([...effectEvidence]);
  // The active holder needs only the admitted value, not a second path through
  // the association or the constructor's publication and evidence arguments.
  original = publication = effectEvidence = undefined;
  return Object.freeze({
    // Called only by the owning Host's final successful retirement. This cuts
    // managed aliases; it neither retires another holder nor acknowledges I/O.
    retireSourceEnvironment() {
      preparedEnvironment = environment = evidence = getPreparedSourceEnvironment = undefined;
    },
    // JSON has already selected its Program syntax; it must not be lowered as
    // text. Carry the same snapshotted installation into the existing Effect
    // preparation Owner instead of dropping its original target selections.
    prepareEffect({document, format, supplied}: SourceDocument) {
      if (!allowEffects || typeof moon.clientProgramPrepareEffectComputationInPublicEnvironment !== 'function') {
        throw Object.assign(new Error('ClientProgramUnsupported'), {code: 'ClientProgramUnsupported'});
      }
      return moon.clientProgramPrepareEffectComputationInPublicEnvironment(
        document, format, environment, currentEnvironment(), supplied, evidence);
    },
    prepare({document, format, declarations, supplied}: PreparedDocument) {
      if (typeof moon.clientProgramPrepareSourceComputationInPublicEnvironment !== 'function' ||
          typeof moon.clientProgramSourceComputationPure !== 'function' ||
          typeof moon.clientProgramSourceComputationEffect !== 'function') {
        throw Object.assign(new Error('ClientProgramUnsupported'),
          {code: 'ClientProgramUnsupported'});
      }
      const outcome = moon.clientProgramPrepareSourceComputationInPublicEnvironment(
        document, format, environment, currentEnvironment(), declarations, supplied,
        allowEffects, evidence);
      const pure = moon.clientProgramSourceComputationPure(outcome);
      const effect = moon.clientProgramSourceComputationEffect(outcome);
      if ((pure === undefined) === (effect === undefined) ||
          (effect !== undefined && !allowEffects)) {
        throw new TypeError('InvalidClientSourceComputationOutcome');
      }
      return pure !== undefined ? {kind: 'effect_free' as const, outcome: pure}
        : {kind: 'effectful' as const, outcome: effect!};
    },
  });
}
