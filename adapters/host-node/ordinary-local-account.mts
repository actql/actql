// The ordinary Journal owns persistence and the Common runtime admits this policy.
import {randomUUID} from 'node:crypto';
import {contentCid} from './local-account-config.mjs';
import {checked} from '../host-common/runtime-result.mjs';
import {isAccountConstruction} from './account-construction.mjs';
import {runtimeField, runtimeTupleFromFields} from '../host-common/compiler-binding.generated.mjs';

import type {createAccountConstruction} from './account-construction.mjs';
import type {loadExecutionAuthorizationRuntime} from './authorization.mjs';

type Construction = ReturnType<typeof createAccountConstruction>;
type Frame = ReturnType<Construction['begin']>;
type AuthorizationRuntime = Awaited<ReturnType<typeof loadExecutionAuthorizationRuntime>>;
type Runtime = Pick<AuthorizationRuntime, 'executionAuthorizationAdmit' | 'executionAuthorizationAccountJson'> &
  Readonly<{
    clientProgramLocalStandardAccountProfile(): unknown;
    clientProgramLocalStandardAccountConfiguration(...args: AccountArguments): unknown;
    clientProgramLocalStandardAccountConfigurationPrepared(...args: [...AccountArguments, Frame['core']]): unknown;
  }>;
type AccountArguments = [string, string, string, readonly string[], readonly Record<string, unknown>[],
  Record<string, unknown> | undefined, string | undefined];
type SubjectPair = readonly [string, string];
type TupleFields = Pick<SubjectPair, 0 | 1>;
type Subjects = Readonly<{
  controlConnection: string;
  configuredConnections: readonly string[];
  modelTasks: readonly SubjectPair[];
  requestTarget?: SubjectPair;
  signingKeyResource?: string;
}>;
const fail: (code: string) => never = code => { throw Object.assign(new Error(code), {code}); };

function materializeStandardAccount(moon: Runtime, accountId: string, principal: string, subjects: Subjects,
  parse: (wire: string) => unknown, frame?: Frame) {
  frame?.record(1024n, 48n, 4n);
  const profile = moon.clientProgramLocalStandardAccountProfile();
  const identity = {profile_id: runtimeField(profile, 0), profile_version: runtimeField(profile, 1),
    profile_cid: runtimeField(profile, 2)};
  if (identity.profile_id !== 'actql-local-standard' || identity.profile_version !== '0.1' ||
      typeof runtimeField(profile, 3) !== 'string' ||
      contentCid(parse(runtimeField(profile, 3) as string)) !== identity.profile_cid) {
    fail('LocalAccountProfileUnavailable');
  }
  if (frame !== undefined) {
    let units = BigInt(accountId.length + principal.length + subjects.controlConnection.length);
    for (const connection of subjects.configuredConnections) units += BigInt(connection.length);
    for (const task of subjects.modelTasks) units += BigInt(task[0].length + task[1].length);
    if (subjects.requestTarget !== undefined) units += BigInt(subjects.requestTarget[0].length + subjects.requestTarget[1].length);
    if (subjects.signingKeyResource !== undefined) units += BigInt(subjects.signingKeyResource.length);
    frame.record(units + 512n, 48n + 8n * BigInt(subjects.configuredConnections.length + subjects.modelTasks.length), 6n);
  }
  const materialize = frame === undefined ? moon.clientProgramLocalStandardAccountConfiguration
    : moon.clientProgramLocalStandardAccountConfigurationPrepared;
  // Selection and the final reservation argument use the same frame test.
  const generated = Reflect.apply(materialize as (...args: [...AccountArguments, Frame['core']?]) => unknown, moon, [
    accountId, principal, subjects.controlConnection, subjects.configuredConnections,
    subjects.modelTasks.map(runtimeTupleFromFields as (fields: TupleFields) => Record<string, unknown>),
    subjects.requestTarget === undefined ? undefined : runtimeTupleFromFields(subjects.requestTarget as TupleFields),
    subjects.signingKeyResource, ...(frame === undefined ? [] : [frame.core])]);
  frame?.assert();
  if (generated === undefined) fail('LocalAccountConstructionUnavailable');
  const configuration = checked(generated);
  if (typeof configuration !== 'string') fail('InvalidHostRuntimeResult');
  return configuration;
}

export function prepareCanonicalStandardAccount(moon: Runtime, principal: string, subjects: Subjects,
  construction?: Construction) {
  if (construction !== undefined && !isAccountConstruction(construction)) fail('ForeignAccountConstruction');
  const accountId = 'local-' + randomUUID();
  const frame = construction?.begin();
  const parse = (wire: string) => {
    frame?.nativeJson(wire);
    return JSON.parse(wire);
  };
  try {
    const configuration = materializeStandardAccount(moon, accountId, principal, subjects, parse, frame);
    const account = frame === undefined ? moon.executionAuthorizationAdmit(configuration) : frame.admit(moon, configuration);
    const admitted = parse(moon.executionAuthorizationAccountJson(account));
    if (admitted.state !== 'admitted' || admitted.account_id !== accountId) fail('LocalAccountConfigurationRejected');
    frame?.hold();
    frame?.finish(true);
    return Object.freeze({account, accountOriginal: configuration});
  } catch (cause) {frame?.failure(cause); frame?.finish(false); throw cause;}
}
