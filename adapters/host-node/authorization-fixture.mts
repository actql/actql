// Test and example installation helpers for the execution-authorization gate.
// Every grant here is an explicit admitted account configuration; nothing is
// inferred from a missing configuration.
import {execFileSync} from 'node:child_process';
import {existsSync} from 'node:fs';
import {join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {createNodeAuthorizationGate} from './authorization.mjs';

// Tests build the JS release bundles they load, as other release-bundle tests
// do; product loaders never build. Each package is built at most once per
// process, synchronously, because `fixtureSourceAccess` below installs a gate
// while this module is evaluated. An isolated tree without MoonBit sources
// (scripts/check-node-without-duckdb.mjs) carries the compiled bundles it
// copied and is not rebuilt.
type GateOptions = NonNullable<Parameters<typeof createNodeAuthorizationGate>[0]>;
type Deferral = NonNullable<GateOptions['deferral']>;
type FixtureSelectors = Readonly<Partial<Record<
  'principal' | 'connection' | 'resource' | 'operation', string | readonly string[]
>>>;
type FixtureEntryOptions = FixtureSelectors & Readonly<{exclusions?: readonly FixtureSelectors[]}>;

const repositoryRoot = fileURLToPath(new URL('../../', import.meta.url));
const hasMoonBitSources = existsSync(join(repositoryRoot, 'moon.mod'));
const builtRuntimes = new Set<string>();
function ensureReleaseBundle(pkg: string) {
  if (!hasMoonBitSources || builtRuntimes.has(pkg)) return;
  execFileSync('moon', ['build', '--target', 'js', '--release', `src/${pkg}`],
    {cwd: repositoryRoot, stdio: ['ignore', 'ignore', 'pipe']});
  builtRuntimes.add(pkg);
}

// The gate shares the standard strategy runtime (`connectors_builtin_node`).
export function ensureAuthorizationRuntime() {
  ensureReleaseBundle('connectors_builtin_node');
}

// The SQLite Checkpoint journal loads `checkpoint_runtime_node`.
export function ensureCheckpointRuntime() {
  ensureReleaseBundle('checkpoint_runtime_node');
}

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

export function fixtureAuthorization(entries: readonly ReturnType<typeof accountEntry>[], options: GateOptions = {}) {
  ensureAuthorizationRuntime();
  return createNodeAuthorizationGate({
    // The gate takes the admitted configuration's own CID, so fixtures with
    // different entries are different configurations.
    configuration: accountConfiguration(entries),
    context: FIXTURE_CONTEXT,
    ...options,
  });
}

// Explicit Local profile used by tests and examples that exercise execution,
// not authorization: allow every tuple for this account.
export function allowAllAuthorization(options: GateOptions = {}) {
  return fixtureAuthorization([accountEntry('allow-all', 'allow')], options);
}

export const fixtureSourceAccess = Object.freeze({
  authorization: await allowAllAuthorization(),
});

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
