import {createAuthorizationGate} from './authorization-gate.mjs';

type GateOptions = NonNullable<Parameters<typeof createAuthorizationGate>[0]>;
type Deferral = NonNullable<GateOptions['deferral']>;
const runtimeUrl = new URL('../../_build/js/release/build/actql/actql/client_values_host_abi/client_values_host_abi.js',
  import.meta.url);
type FixtureSelectors = Readonly<Partial<Record<
  'principal' | 'connection' | 'resource' | 'operation', string | readonly string[]
>>>;
type FixtureEntryOptions = FixtureSelectors & Readonly<{exclusions?: readonly FixtureSelectors[]}>;

export const FIXTURE_CONTEXT = Object.freeze({
  principal: 'local-user',
  contextCid: `sha256:${'d'.repeat(64)}`,
});

const every = Object.freeze({all: true});
const selector = (value: FixtureSelectors['principal']) => value === undefined ? every
  : Array.isArray(value) ? {any_of: [...value]} : {any_of: [value as string]};

// One entry over principal × connection × resource × operation. Omitted
// dimensions are all-target selectors.
export function accountEntry(entryId: string, outcome: 'allow' | 'deny' | 'delegate', {
  principal, connection, resource, operation, exclusions = [],
}: FixtureEntryOptions = {}) {
  return {
    entry_id: entryId,
    outcome,
    principal: selector(principal),
    connection: selector(connection),
    resource: selector(resource),
    operation: selector(operation),
    exclusions: exclusions.map(value => ({
      principal: selector(value.principal),
      connection: selector(value.connection),
      resource: selector(value.resource),
      operation: selector(value.operation),
    })),
  };
}

export function accountConfiguration(entries: readonly ReturnType<typeof accountEntry>[], accountId = 'local-account') {
  return JSON.stringify({
    version: 'actql-execution-account-config/0.1',
    account_id: accountId,
    entries,
  });
}

export async function fixtureAuthorization(entries: readonly ReturnType<typeof accountEntry>[],
  options: Omit<GateOptions, 'runtime'> = {}) {
  const runtime: NonNullable<GateOptions['runtime']> = await import(runtimeUrl.href);
  return createAuthorizationGate({configuration: accountConfiguration(entries), context: FIXTURE_CONTEXT,
    ...options, runtime});
}

const fixtureCid = (digit: string) => `sha256:${digit.repeat(64)}`;

type CheckpointWrite = Parameters<Deferral['journal']['persistCheckpoint']>[0];

function authorizationDescription(now: () => number): Deferral['describe'] {
  let sequence = 0;
  return view => {
  sequence += 1;
  const runId = `run-${sequence}`;
  const created = new Date(now()).toISOString();
  const expires = new Date(now() + 86_400_000).toISOString();
  return {
    priorStatus: 'running',
    declaredResults: ['result'],
    body: {
      checkpoint_id: `authorization-${sequence}`,
      run_id: runId,
      run_definition_cid: fixtureCid('1'),
      continuation_state_cid: fixtureCid('2'),
      subject: {kind: 'run_unit', run_id: runId, unit_id: 'unit-1',
        continuation: 'resume_unit'},
      review_projection_cid: fixtureCid('4'),
      human_summary: `${view.boundary} ${view.tuple.connection}`,
      created_at: created,
      expires_at: expires,
    },
  };
  };
}

// Captures the physical persistence boundary of the active gate. This fixture
// supplies a receipt only after the test's acknowledgment resolves. Recorded
// calls expose the actual gate's write proposal, never a reconstructed state.
export function captureCheckpointWrites(acknowledge?: () => Promise<void>) {
  const writes: CheckpointWrite[] = [];
  const deferral: Deferral = {
    authorities: [{reviewerId: 'reviewer'}],
    binding: {authorizationContextCid: FIXTURE_CONTEXT.contextCid,
      environmentBindingCid: fixtureCid('e')},
    describe: authorizationDescription(Date.now),
    journal: {
      async persistCheckpoint(input) {
        writes.push(input);
        await acknowledge?.();
        return {checkpointId: 'recorded-checkpoint', checkpointCid: fixtureCid('9'),
          runId: 'recorded-run'};
      },
      submitResolution() {
        throw new Error('UnexpectedResolutionSubmission');
      },
    },
  };
  return {deferral, writes};
}
