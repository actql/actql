import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';
import {isDeepStrictEqual} from 'node:util';
import pythonCases from './fixtures/python-ordinary-operation-cases.json' with {type: 'json'};
import {pythonRunReference} from './operation-performance-python-boundaries.mjs';
import {digest, integer, requireValue} from './operation-performance-sample-summary.mjs';

const hash = (value: string | Buffer) => createHash('sha256').update(value).digest('hex');
const fixture = (name: string) => readFileSync(new URL(`./fixtures/${name}.json`, import.meta.url));
const deliveryRoles = ['client_local_read_evidence', 'delivery_attempt', 'delivery_record_head', 'result_read_grant_usage'];
const peerCounts = {
  tcp: 0, tls: 0, trust_alerts: 0, ambiguous_handshake_failures: 0, application_connections: 0,
  posts: 0, partial_responses: 0, request_hashes: [], rejected: [],
};

function record(input: unknown): Record<string, unknown> {
  requireValue(input !== null && typeof input === 'object' && !Array.isArray(input), 'Missing Account policy observation');
  return input as Record<string, unknown>;
}

function canonical(value: unknown): string {
  return JSON.stringify(value, (_key, item: unknown) => (
    item !== null && typeof item === 'object' && !Array.isArray(item)
      ? Object.fromEntries(Object.entries(item).sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0))
      : item
  ));
}

function readPolicyInputs(original: string, kind: string, label: 'Result' | 'Run status', source: unknown, platform: string,
  cohort: unknown, interpreter: unknown) {
  const receipt = record(JSON.parse(original) as unknown);
  const accountFixture = fixture('python-portable-model-source-case');
  requireValue(receipt.kind === kind && receipt.formalAcceptance === false &&
    typeof source === 'string' && /^[a-f0-9]{40}$/u.test(source) && receipt.source === source &&
    receipt.platform === platform && digest(cohort) && receipt.cohortSha256 === cohort &&
    typeof interpreter === 'string' && interpreter.length > 0 && receipt.interpreter === interpreter &&
    receipt.packageVersion === '0.0.3' && receipt.fixtureSha256 === hash(accountFixture) &&
    receipt.workloadSha256 === hash(fixture('python-ordinary-operation-cases')),
  `Foreign installed Python ${label} policy control`);
  const account = record(record(record(JSON.parse(accountFixture.toString('utf8'))).deployment)['account.json']);
  requireValue(Array.isArray(account.entries), 'Missing installed Python Account policy fixture');
  const entries = (account.entries as unknown[]).map(record);
  return {receipt, account, entries};
}

function waitedPolicyPhase(selected: Record<string, unknown>, phase: string, policy: string, pids: Set<number>,
  label: 'Result' | 'Run status') {
  const child = record(selected[phase]);
  requireValue(child.phase === phase && child.policy === policy && child.firstClose === true &&
    integer(child.pid) && child.pid > 0 && !pids.has(child.pid) &&
    isDeepStrictEqual(child.wait, {pid: child.pid, code: 0}), `Missing original ${label} policy process and first close`);
  pids.add(child.pid);
  return child;
}

function pairedPolicyStores(child: Record<string, unknown>, aggregate: 'storeSha256' | 'closedDatabaseSha256') {
  const pair = record(child.closedStores);
  requireValue(Object.keys(pair).sort().join(',') === 'journal,publication', 'Missing both original policy SQLite files');
  const selected = (['journal','publication'] as const).map(role => {
    const store = record(pair[role]);
    requireValue(typeof store.device === 'string' && /^(0|[1-9][0-9]*)$/u.test(store.device) &&
      typeof store.inode === 'string' && /^[1-9][0-9]*$/u.test(store.inode) &&
      digest(store.fileSha256) && digest(store.durableSha256), 'Invalid physical policy SQLite evidence');
    return store;
  });
  const identities = selected.map(store => [store.device,store.inode]);
  const before = record(child.beforeStoreDurableSha256);
  const writes = record(child.writesByStore);
  const after = {journal:selected[0]!.durableSha256,publication:selected[1]!.durableSha256};
  requireValue(Object.keys(before).sort().join(',') === 'journal,publication' &&
    Object.keys(writes).sort().join(',') === 'journal,publication' &&
    (['journal','publication'] as const).every(role => digest(before[role]) && integer(writes[role])) &&
    Number(writes.journal) + Number(writes.publication) === (aggregate === 'storeSha256' ? 0 : child.writes) &&
    (aggregate !== 'storeSha256' && child.writes !== 0 || isDeepStrictEqual(before,after)) &&
    !isDeepStrictEqual(identities[0],identities[1]) && child[aggregate] === hash(canonical(pair)) &&
    child.beforeDurableSha256 === hash(canonical(before)) && child.afterDurableSha256 === hash(canonical(after)),
  'Original policy SQLite pair or durable readback digest differs');
  return identities;
}

export function verifyPythonResultPolicy(
  original: string, source: unknown, platform: string, cohort: unknown, interpreter: unknown, paired = false,
) {
  const kind = paired ? 'ordinary-python-result-policy-control/2' : 'ordinary-python-result-policy-control/1';
  const {receipt, account, entries} = readPolicyInputs(original, kind, 'Result',
    source, platform, cohort, interpreter);
  requireValue(receipt.query === pythonCases.seed.text && receipt.resultName === pythonCases.resultName,
    'Foreign Result policy SQL fixture');
  const originalRead = entries.find(entry => entry.entry_id === 'local-result-original-read');
  requireValue(originalRead?.outcome === 'allow' && isDeepStrictEqual(originalRead.resource, {any_of: ['result']}) &&
    isDeepStrictEqual(originalRead.operation, {any_of: ['read']}), 'Foreign generic Result read authority');
  const denyEntries = [...entries, {...originalRead, entry_id: 'deny-selected-sql-answer', outcome: 'deny',
    resource: {any_of: [`result/${pythonCases.resultName}`]}}]
    .sort((a, b) => String(a.entry_id) < String(b.entry_id) ? -1 : String(a.entry_id) > String(b.entry_id) ? 1 : 0);
  const allowedRows = canonical(pythonCases.seed.expected);
  const rowsSha256 = hash(allowedRows);
  const pids = new Set<number>();
  const runCids: unknown[] = [];
  const policies = record(receipt.policies);
  requireValue(Object.keys(policies).sort().join(',') === 'allow,deny', 'Missing paired Result policy controls');

  for (const policy of ['allow', 'deny'] as const) {
    const allowed = policy === 'allow';
    const selected = record(policies[policy]);
    const accountSha256 = hash(canonical(allowed ? account : {...account, entries: denyEntries}));
    requireValue(selected.accountSha256 === accountSha256 && selected.coldPeerUnchanged === true &&
      isDeepStrictEqual(selected.peer, peerCounts), 'Foreign Account or work performed by source-free Result policy control');

    const bootstrap = waitedPolicyPhase(selected, 'bootstrap', policy, pids, 'Result');
    const warm = waitedPolicyPhase(selected, 'warm', policy, pids, 'Result');
    const cold = waitedPolicyPhase(selected, 'cold', policy, pids, 'Result');
    requireValue(bootstrap.zeroInitialRunAndDelivery === true && bootstrap.accountSha256 === accountSha256 &&
      digest(bootstrap.storeSha256), 'Foreign Result policy bootstrap state');
    requireValue(pythonRunReference(warm.ref) && isDeepStrictEqual(warm.ref, cold.ref) &&
      !runCids.includes(warm.ref.runDefinitionCid) && integer(warm.revision) && warm.revision === cold.revision &&
      isDeepStrictEqual(warm.sealed, cold.sealed), 'Foreign original Run or retained Result policy payload');
    runCids.push(warm.ref.runDefinitionCid);
    const firstStores = paired ? pairedPolicyStores(bootstrap,'storeSha256') : undefined;

    for (const [index, child] of [warm, cold].entries()) {
      const sealed = record(child.sealed);
      if (paired) {
        requireValue(isDeepStrictEqual(pairedPolicyStores(child,'closedDatabaseSha256'),firstStores) &&
          child.accountSha256 === accountSha256 && integer(sealed.physicalBytes) && sealed.physicalBytes > 0 &&
          digest(sealed.physicalSha256) && digest(sealed.sealedRecordSha256) &&
          typeof sealed.artifactCid === 'string' && /^sha256:[a-f0-9]{64}$/u.test(sealed.artifactCid) &&
          typeof sealed.manifestCid === 'string' && /^sha256:[a-f0-9]{64}$/u.test(sealed.manifestCid),
        'Foreign original policy Result carrier or SQLite files');
      } else requireValue(sealed.name === pythonCases.resultName && sealed.bytes === Buffer.byteLength(allowedRows) &&
        sealed.sha256 === rowsSha256 && integer(sealed.inode) && sealed.inode > 0, 'Invalid legacy Result policy payload');
      const beforeCount = allowed ? index : 0;
      const afterCount = allowed ? index + 1 : 0;
      const counts = (count: number) => Object.fromEntries(deliveryRoles.map(role => [role, count]));
      requireValue(child.status === 'succeeded' && child.sourceOpens === 0 &&
        child.writes === (allowed ? 10 : 0) && digest(child.closedDatabaseSha256) &&
        digest(child.beforeDurableSha256) && digest(child.afterDurableSha256) &&
        (child.beforeDurableSha256 !== child.afterDurableSha256) === allowed &&
        isDeepStrictEqual(child.beforeCounts, counts(beforeCount)) && isDeepStrictEqual(child.afterCounts, counts(afterCount)),
      'Invalid retained or durable SQLite Result policy observation');

      const result = record(child.delivery);
      if (allowed) {
        requireValue(isDeepStrictEqual(result, {rows: pythonCases.seed.expected.length, rowsSha256}),
          'Result policy Allow did not return the original named rows');
      } else {
        requireValue(result.code === 'ClientTransportUnknown' && (result.rowsYielded === 0 || result.rowsYielded === null) &&
          !Object.hasOwn(result, 'rows') && Array.isArray(result.chain) && result.chain.some((cause: unknown) =>
            isDeepStrictEqual(cause, {type: 'LocalCoreError',
              operation: paired ? 'begin_saved_result' : 'produce_submission_lookup', code: -32})),
        'Result policy Deny did not refuse the original named rows');
      }
    }
  }
  return {receiptSha256: hash(original), processCount: pids.size, formalAcceptance: false as const};
}

export function verifyPythonStatusPolicy(
  original: string, source: unknown, platform: string, cohort: unknown, interpreter: unknown, paired = false,
) {
  const kind = paired ? 'ordinary-python-status-policy-control/2' : 'ordinary-python-status-policy-control/1';
  const {receipt, account, entries} = readPolicyInputs(original, kind, 'Run status',
    source, platform, cohort, interpreter);
  const candidate = 'sha256:' + hash('unissued-status-control');
  requireValue(receipt.request === 'run/read' && receipt.candidateDefinitionCid === candidate,
    'Foreign status policy candidate or Run read purpose');
  const control = entries.find(entry => entry.entry_id === 'control');
  requireValue(control?.outcome === 'allow' && isDeepStrictEqual(control.resource, {any_of: ['run']}) &&
    isDeepStrictEqual(control.operation, {any_of: ['cancel', 'publish', 'read', 'submit']}),
  'Foreign original Run read authority');
  const denyEntries = [...entries.map(entry => entry === control ?
    {...entry, operation: {any_of: ['cancel', 'publish', 'submit']}} : entry),
  {...control, entry_id: 'deny-original-run-read', outcome: 'deny', operation: {any_of: ['read']}}]
    .sort((a, b) => String(a.entry_id) < String(b.entry_id) ? -1 : String(a.entry_id) > String(b.entry_id) ? 1 : 0);
  const policies = record(receipt.policies);
  requireValue(Object.keys(policies).sort().join(',') === 'allow,deny', 'Missing paired Run status policy controls');
  const pids = new Set<number>(), scopes = new Set<string>();
  for (const policy of ['allow', 'deny'] as const) {
    const selected = record(policies[policy]);
    const accountSha256 = hash(canonical(policy === 'allow' ? account : {...account, entries: denyEntries}));
    const bootstrap = waitedPolicyPhase(selected, 'bootstrap', policy, pids, 'Run status');
    const status = waitedPolicyPhase(selected, 'status', policy, pids, 'Run status');
    requireValue(selected.accountSha256 === accountSha256 && bootstrap.accountSha256 === accountSha256 &&
      status.accountSha256 === accountSha256 && bootstrap.zeroInitialRunAndDelivery === true &&
      digest(bootstrap.storeSha256) && isDeepStrictEqual(selected.peer, peerCounts),
    'Foreign Account or observed egress in Run status policy control');
    requireValue(pythonRunReference(status.ref) && status.ref.namespaceId === 'local' &&
      status.ref.runDefinitionCid === candidate && !scopes.has(status.ref.authorityScopeCid) &&
      status.scopedCandidateAbsent === true && status.writes === 0 && status.sourceOpens === 0 &&
      digest(status.closedDatabaseSha256) && digest(status.beforeDurableSha256) &&
      status.beforeDurableSha256 === status.afterDurableSha256,
    'Run status policy did not preserve the unissued scope and original Store');
    if (paired) requireValue(isDeepStrictEqual(pairedPolicyStores(bootstrap,'storeSha256'),
      pairedPolicyStores(status,'closedDatabaseSha256')), 'Run status policy reopened different SQLite files');
    scopes.add(status.ref.authorityScopeCid);
    const outcome = record(status.outcome);
    requireValue(outcome.code === 'ClientTransportUnknown' && Array.isArray(outcome.chain) &&
      outcome.chain.some((cause: unknown) => isDeepStrictEqual(cause, {type: 'LocalCoreError',
        operation: 'produce_submission_lookup', code: policy === 'allow' ? -31 : -32})),
    'Run status policy did not distinguish missing from explicit read refusal');
  }
  return {receiptSha256: hash(original), processCount: pids.size, formalAcceptance: false as const};
}
